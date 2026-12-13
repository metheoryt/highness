#!/usr/bin/env bash
# register.sh — the register (what is being done) and the log (what happened). The only reader
# and writer of both; the schema is reference/register.md.
#
#   register.sh add [--replace] <id> <json>   create the entry, or merge these fields into it
#                                          (--replace: the entry becomes these fields alone)
#   register.sh get <id>                   the entry as JSON; exit 1 when there is none
#   register.sh list [--kind K] [--parent P] [--state S]   every entry, one JSON line each, by id
#   register.sh state <id>                 {"id","state","since"}, computed from the entry and the log
#   register.sh log append <json>          append one record (report | decision | feedback)
#   register.sh log read [--entry ID] [--kind K]   the records, oldest first, one JSON line each
#
# Register: one file per entry, $STATE/register/<id>.json. Log: $STATE/log.jsonl, append-only.
# $STATE is ${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}, hi-crew's root too.
# An entry's state is never written: `add` refuses a `state` field, and `state` reads it from the
# entry's decisions in the log. Every first use creates the inbox, the standing goal `inbox`
# ("settle small items") whose parent is the person.
#
# Exit: 0 done, 1 not found (get, state), 2 refused (bad usage or a field the schema forbids).
set -uo pipefail

# `list` goes by id in byte order on every box, whatever the person's locale sorts by.
export LC_ALL=C

STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
REG="$STATE/register"
LOG="$STATE/log.jsonl"

die() { printf 'register: %s\n' "$*" >&2; exit 2; }
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# An id becomes a file name: letters, digits, dash, underscore, dot, no leading dot (the rule of
# hi-crew's ticket keys, so a key is an id unchanged). `person` is the top of every parent chain,
# never an entry.
check_id() {
  case "$1" in
    ''|*[!A-Za-z0-9._-]*|.*) die "bad id: '$1'" ;;
    person) die "'person' is the top of every parent chain, not an entry id" ;;
  esac
}
entry_file() { printf '%s/%s.json\n' "$REG" "$1"; }

# The schema an entry must meet once merged, as one line of reasons (empty when it holds).
ENTRY_RULES='
  def kinds: ["goal", "small-item", "recurring-job", "channel"];
  def limits_end: ["done_criterion", "appetite"];
  def limits_standing: ["bar", "budget"];
  [ (if (.kind | type) != "string" or ([kinds[] as $k | $k == .kind] | any | not)
       then "kind must be one of \(kinds | join(", "))" else empty end),
    (if (.parent | type) != "string" or .parent == ""
       then "parent is required: an entry id or person" else empty end),
    (if (.due | type) != "string" or (.due | test("^[1-9][0-9]*[hdw]$") | not)
       then "due must be a period such as 1d, 12h or 2w" else empty end),
    (if .kind == "goal" then
       # A goal with an end carries its done criterion, a standing goal its bar: exactly one.
       (if has("done_criterion") == has("bar")
          then "a goal carries exactly one of done_criterion (a goal with an end) or bar (a standing goal)"
        elif has("bar") then (limits_end[] as $f | select(has($f)) | "a standing goal has no \($f)")
        else (limits_standing[] as $f | select(has($f)) | "a goal with an end has no \($f)") end)
     else ((["plan"] + limits_end + limits_standing)[] as $f | select(has($f))
       | "only a goal has \($f)") end)
  ] | join("; ")'

# write_entry <id> <json>: the whole entry, checked, written atomically (tmp + mv).
write_entry() {
  local f tmp bad
  f=$(entry_file "$1")
  bad=$(printf '%s' "$2" | jq -r "$ENTRY_RULES") || die "add: could not check $1"
  [ -z "$bad" ] || die "add $1: $bad"
  mkdir -p "$REG" || die "could not create $REG"
  tmp="$f.tmp.$$"
  printf '%s\n' "$2" >"$tmp" && mv "$tmp" "$f" || { rm -f "$tmp"; die "could not write $f"; }
}

# The inbox exists from the first use on. Written only while absent; two first uses racing each
# write a whole file, so the one left is whole.
ensure_inbox() {
  local f; f=$(entry_file inbox)
  [ -f "$f" ] && return 0
  write_entry inbox "$(jq -cn --arg now "$(now)" '{id: "inbox", kind: "goal",
    bar: "settle small items", parent: "person", due: "1d", created_at: $now, updated_at: $now}')"
}

# check_parent <id> <parent>: the parent is the person, or an entry that is not <id> and has not
# <id> above it.
check_parent() {
  local id=$1 p=$2 n=0
  [ "$p" = person ] && return 0
  [ "$p" != "$id" ] || die "add $id: an entry cannot be its own parent"
  check_id "$p"
  while [ "$p" != person ]; do
    [ -f "$(entry_file "$p")" ] || die "add $id: no entry '$p' to be its parent"
    [ "$p" != "$id" ] || die "add $id: parent $2 would make a loop"
    p=$(jq -r '.parent' "$(entry_file "$p")") || die "add $id: could not read $p"
    n=$((n + 1)); [ "$n" -lt 10000 ] || die "add $id: the parent chain does not end"
  done
}

cmd_add() {
  # --replace: the entry becomes these fields alone, as if new (a ticket opened again under its
  # old key starts clean); without it they merge into the entry.
  local replace=''
  [ "${1:-}" != --replace ] || { replace=1; shift; }
  [ $# -eq 2 ] || die 'usage: add [--replace] <id> <json>|-'
  # `-`: the fields on stdin, for an object too big to pass as an argument (128 KiB).
  [ "$2" != - ] || set -- "$1" "$(cat)"
  local id=$1 f merged bad t
  check_id "$id"
  f=$(entry_file "$id")
  # The object goes to jq through a pipe, never as an argument (128 KiB argv limit).
  bad=$(printf '%s' "$2" | jq -r --arg id "$id" 'if type != "object" then "the second argument must be a JSON object"
      elif has("state") then "state is computed from the log, never written"
      elif has("id") and .id != $id then "its id is \(.id | tojson), not \($id)"
      else "" end' 2>/dev/null) || die 'add: the second argument must be JSON'
  [ -z "$bad" ] || die "add $id: $bad"
  t=$(now)
  if [ -f "$f" ] && [ -z "$replace" ]; then
    merged=$(printf '%s' "$2" | jq -c --slurpfile e "$f" --arg now "$t" '$e[0] + . + {updated_at: $now}') || die "add: could not read $f"
  else
    merged=$(printf '%s' "$2" | jq -c --arg id "$id" --arg now "$t" '{id: $id, due: "1d", created_at: $now} + . + {updated_at: $now}')
  fi
  check_parent "$id" "$(printf '%s' "$merged" | jq -r '.parent // "person"')"
  write_entry "$id" "$merged"
}

cmd_get() {
  [ $# -eq 1 ] || die 'usage: get <id>'
  check_id "$1"
  local f; f=$(entry_file "$1")
  [ -f "$f" ] || return 1
  jq -c . "$f"
}

cmd_list() {
  local kind='' parent='' state='' states='{}' f
  local usage='usage: list [--kind K] [--parent P] [--state S]'
  while [ $# -gt 0 ]; do
    case "$1" in
      --kind|--parent|--state) [ $# -ge 2 ] || die "$usage"
        case "$1" in --kind) kind=$2 ;; --parent) parent=$2 ;; *) state=$2 ;; esac; shift 2 ;;
      *) die "$usage" ;;
    esac
  done
  # --state: every entry's state from one pass over the log (the rule of `state`), not one per entry.
  if [ -n "$state" ] && [ -f "$LOG" ]; then
    states=$(jq -cn 'reduce (inputs | select(.kind == "decision" and (.entry | type) == "string" and has("state")))
      as $r ({}; .[$r.entry] = $r.state)' "$LOG") || die "list: could not read $LOG"
  fi
  for f in "$REG"/*.json; do
    [ -f "$f" ] || continue
    printf '%s' "$states" | jq -c --arg k "$kind" --arg p "$parent" --arg s "$state" --slurpfile st /dev/stdin \
      'select(($k == "" or .kind == $k) and ($p == "" or .parent == $p)
        and ($s == "" or ($st[0][.id] // "open") == $s))' "$f"
  done
  return 0
}

# A record's state is a word; it rides only on a decision about an entry (a goal opened, driven,
# parked, done or dropped is his word).
LOG_RULES='
  def kinds: ["report", "decision", "feedback"];
  if type != "object" then "a record must be a JSON object"
  elif (.kind | type) != "string" or ([kinds[] as $k | $k == .kind] | any | not) then "kind must be one of \(kinds | join(", "))"
  elif has("entry") and ((.entry | type) != "string" or (.entry | test("^[A-Za-z0-9_-][A-Za-z0-9._-]*$") | not) or .entry == "person")
    then "entry must be an entry id"
  elif has("state") and (.kind != "decision" or (has("entry") | not)) then "a state rides only on a decision about an entry"
  elif has("state") and ((.state | type) != "string" or (.state | test("^[a-z][a-z-]*$") | not)) then "state must be a lowercase word"
  elif has("at") and (.at | type) != "string" then "at must be a UTC time"
  else "" end'

cmd_log() {
  local sub=${1:-}; [ $# -eq 0 ] || shift
  case "$sub" in
    append)
      [ $# -eq 1 ] || die 'usage: log append <json>|-'
      local bad line rec
      # `-`: the record on stdin, for one too big to pass as an argument (128 KiB).
      if [ "$1" = - ]; then rec=$(cat); else rec=$1; fi
      bad=$(printf '%s' "$rec" | jq -r "$LOG_RULES" 2>/dev/null) || die 'log append: not JSON'
      [ -z "$bad" ] || die "log append: $bad"
      line=$(printf '%s' "$rec" | jq -c --arg now "$(now)" '{at: $now} + .') || die 'log append: could not read the record'
      mkdir -p "$STATE" || die "could not create $STATE"
      # One write per record, so concurrent appends do not interleave inside a line.
      printf '%s\n' "$line" >>"$LOG" || die "log append: could not write $LOG" ;;
    read)
      local entry='' kind=''
      while [ $# -gt 0 ]; do
        case "$1" in
          --entry|--kind) [ $# -ge 2 ] || die 'usage: log read [--entry ID] [--kind K]'
            if [ "$1" = --entry ]; then entry=$2; else kind=$2; fi; shift 2 ;;
          *) die 'usage: log read [--entry ID] [--kind K]' ;;
        esac
      done
      [ -f "$LOG" ] || return 0
      jq -c --arg e "$entry" --arg k "$kind" 'select(($e == "" or .entry == $e) and ($k == "" or .kind == $k))' "$LOG" ;;
    *) die 'usage: log append <json> | log read [--entry ID] [--kind K]' ;;
  esac
}

# state <id>: the state of the entry's last decision that names one, since that decision; with
# none, open since the entry was created.
cmd_state() {
  [ $# -eq 1 ] || die 'usage: state <id>'
  check_id "$1"
  local f last=''; f=$(entry_file "$1")
  [ -f "$f" ] || return 1
  [ -f "$LOG" ] && last=$(jq -c --arg id "$1" 'select(.kind == "decision" and .entry == $id and has("state"))
    | {state, since: .at}' "$LOG" | tail -1)
  [ -n "$last" ] || last=$(jq -c '{state: "open", since: .created_at}' "$f")
  printf '%s' "$last" | jq -c --arg id "$1" '{id: $id} + .'
}

command -v jq >/dev/null 2>&1 || die 'jq is required'
cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in
  add|get|list|state|log) ensure_inbox ;;
  *) die 'usage: register.sh add|get|list|state|log …' ;;
esac
case "$cmd" in
  add) cmd_add "$@" ;;
  get) cmd_get "$@" ;;
  list) cmd_list "$@" ;;
  state) cmd_state "$@" ;;
  log) cmd_log "$@" ;;
esac
