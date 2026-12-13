#!/usr/bin/env bash
# goal.sh — a goal's life on the register: opened, driven, parked, done or dropped, each by the
# person's word. Writes only through register.sh (the entry with `add`, every transition as a
# `decision` record in the log); a goal's state stays computed from the log. A finished goal (done,
# dropped, closed) leaves the register: its last facts ride on the decision that finished it. The
# words and the rules are reference/goal.md.
#
#   goal.sh open <id> <json> [--drive]   a new goal: its fields (done_criterion and appetite, or bar
#                                        and budget; parent defaults to person); --drive drives it
#   goal.sh drive <id>                   one of the goals he works himself (at most two: a third warns)
#   goal.sh park <id>                    put aside where it stopped
#   goal.sh done <id> <result>           a goal with an end, its done criterion confirmed by <result>
#   goal.sh drop <id> <reason>           dropped (a standing goal: closed), the reason to the log
#   goal.sh list [--state S]             every live goal with its state and since, one JSON line each
#
# Exit: 0 done (a warning on stderr does not change it), 1 no such goal (a finished one included:
# it left the register), 2 refused.
set -uo pipefail
export LC_ALL=C

R="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/register.sh"
die() { printf 'goal: %s\n' "$*" >&2; exit 2; }
warn() { printf 'goal: warning: %s\n' "$*" >&2; }
reg() { bash "$R" "$@"; }

# The goal's entry, or exit 1 (no entry; a finished goal says so, from its last decision) / 2 (an
# entry that is not a goal).
goal_entry() {
  local e last
  e=$(reg get "$1") || {
    last=$(reg log read --entry "$1" --kind decision | jq -c 'select(has("state"))' | tail -1)
    case "$(printf '%s' "$last" | jq -r '.state // empty' 2>/dev/null)" in
      done|dropped|closed)
        printf 'goal: no goal %s: it is %s since %s and left the register (its last facts are in the log)\n' \
          "$1" "$(printf '%s' "$last" | jq -r .state)" "$(printf '%s' "$last" | jq -r .at)" >&2 ;;
      *) printf 'goal: no goal %s\n' "$1" >&2 ;;
    esac
    exit 1
  }
  [ "$(printf '%s' "$e" | jq -r .kind)" = goal ] || die "$1 is a $(printf '%s' "$e" | jq -r .kind), not a goal"
  printf '%s\n' "$e"
}
state_of() { reg state "$1" | jq -r .state; }

# decide <id> <state> [<json of more fields>]: the transition, as his decision in the log.
decide() {
  local more=${3:-'{}'}
  reg log append "$(printf '%s' "$more" | jq -c --arg id "$1" --arg s "$2" '{kind: "decision", entry: $id, state: $s} + .')" || exit 2
}

# The driven goals other than <id>, one id per line.
driven_others() {
  local id
  reg list --kind goal | jq -r .id | while IFS= read -r id; do
    [ "$id" != "$1" ] && [ "$(state_of "$id")" = driven ] && printf '%s\n' "$id"
  done
  return 0
}

# warn_if_third <id>: he drives at most two goals; driving a third still drives it, and says so.
warn_if_third() {
  local others n
  others=$(driven_others "$1")
  n=$(printf '%s' "$others" | grep -c .)
  [ "$n" -lt 2 ] || warn "$1 is a third driven goal: he drives at most two (driven: $(printf '%s' "$others" | tr '\n' ' ' | sed 's/ $//')); park one"
}

# finish <id> <entry> <state> <json of more fields>: the finishing decision, carrying the entry as
# its `facts`, then the entry leaves the register. Refused before anything is written while another
# entry names the goal as its parent: register.sh would refuse the removal.
finish() {
  local kids
  kids=$(reg list --parent "$1" | jq -r .id | tr '\n' ' ' | sed 's/ $//')
  [ -z "$kids" ] || die "$1 is the parent of $kids: finish or move them first"
  # Through stdin: the facts carry the goal's plan, which can outgrow an argument.
  printf '%s' "$4" | jq -c --arg id "$1" --arg s "$3" --argjson f "$2" \
    '{kind: "decision", entry: $id, state: $s} + . + {facts: $f}' | reg log append - || exit 2
  reg remove "$1" \
    || die "$1 is $3 in the log, but its entry is still in the register: run register.sh remove $1"
}

# A transition goes from a live state (open, driven, parked); done, dropped and closed are final
# (a goal left over in the register in one of them, from before finished goals left it, included).
require_live() {
  case "$2" in
    open|driven|parked) ;;
    *) die "$1 is $2: a goal $2 does not move again" ;;
  esac
}

cmd_open() {
  local id='' json='' drive=0 a
  for a in "$@"; do
    case "$a" in
      --drive) drive=1 ;;
      *) if [ -z "$id" ]; then id=$a; elif [ -z "$json" ]; then json=$a; else die 'usage: open <id> <json> [--drive]'; fi ;;
    esac
  done
  [ -n "$id" ] && [ -n "$json" ] || die 'usage: open <id> <json> [--drive]'
  if reg get "$id" >/dev/null 2>&1; then die "open $id: there is an entry $id already"; fi
  printf '%s' "$json" | jq -e 'type == "object"' >/dev/null 2>&1 || die 'open: the second argument must be a JSON object'
  printf '%s' "$json" | jq -e 'has("kind") and .kind != "goal"' >/dev/null && die "open $id: a goal's kind is goal"
  reg add "$id" "$(printf '%s' "$json" | jq -c '{parent: "person"} + . + {kind: "goal"}')" || exit 2
  decide "$id" open
  if [ "$drive" = 1 ]; then
    warn_if_third "$id"
    decide "$id" driven
  fi
}

# drive and park: a goal with an end only; a standing goal is held to its bar, not driven.
cmd_move() { # <drive|park> <id>
  local verb=$1 to e s; shift
  [ $# -eq 1 ] || die "usage: $verb <id>"
  e=$(goal_entry "$1") || exit $?
  printf '%s' "$e" | jq -e 'has("bar")' >/dev/null && die "$verb $1: a standing goal is held to its bar, not driven or parked"
  s=$(state_of "$1"); require_live "$1" "$s"
  if [ "$verb" = drive ]; then to=driven; else to=parked; fi
  [ "$s" != "$to" ] || die "$verb $1: it is $to already"
  [ "$to" = parked ] || warn_if_third "$1"
  decide "$1" "$to"
}

cmd_done() {
  [ $# -eq 2 ] && [ -n "$2" ] || die 'usage: done <id> <result>: the result that confirms the done criterion'
  local e
  e=$(goal_entry "$1") || exit $?
  printf '%s' "$e" | jq -e 'has("done_criterion")' >/dev/null || die "done $1: a standing goal has no done criterion; drop closes it"
  require_live "$1" "$(state_of "$1")"
  finish "$1" "$e" done "$(jq -cn --arg r "$2" '{result: $r}')"
}

cmd_drop() {
  [ $# -eq 2 ] && [ -n "$2" ] || die 'usage: drop <id> <reason>'
  [ "$1" != inbox ] || die 'drop inbox: the inbox is where small items land; it is never dropped'
  local e to=dropped
  e=$(goal_entry "$1") || exit $?
  require_live "$1" "$(state_of "$1")"
  # A standing goal has no end to give up: it is closed (domain.md's word for it).
  printf '%s' "$e" | jq -e 'has("bar")' >/dev/null && to=closed
  finish "$1" "$e" "$to" "$(jq -cn --arg r "$2" '{reason: $r}')"
}

cmd_list() {
  local want='' e id st
  case "$#:${1:-}" in
    0:) ;;
    2:--state) want=$2 ;;
    *) die 'usage: list [--state S]' ;;
  esac
  reg list --kind goal | while IFS= read -r e; do
    id=$(printf '%s' "$e" | jq -r .id)
    st=$(reg state "$id")
    printf '%s' "$e" | jq -c --argjson s "$st" --arg w "$want" '. + {state: $s.state, since: $s.since}
      | select($w == "" or .state == $w)'
  done
  return 0
}

command -v jq >/dev/null 2>&1 || die 'jq is required'
cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in
  open) cmd_open "$@" ;;
  drive|park) cmd_move "$cmd" "$@" ;;
  done) cmd_done "$@" ;;
  drop) cmd_drop "$@" ;;
  list) cmd_list "$@" ;;
  *) die 'usage: goal.sh open|drive|park|done|drop|list …' ;;
esac
