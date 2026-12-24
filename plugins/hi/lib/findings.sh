#!/usr/bin/env bash
# findings.sh: findings about how the work itself goes, each one line with a ready fix the person
# accepts or declines (docs/domain.md, Finding). Kinds:
#   plan      work, or a newer decision, against the plan of a goal at work (turns.sh finds it)
#   decision  the same against a recorded answer of the person's that still stands (turns.sh)
#   missed    a goal that missed two reports in a row (check)
#   stalled   three or more open tickets under one goal or direction, none moved for three days (check)
#
#   findings.sh decisions          the recorded answers in force, newest 40 of the last 30 days, JSON
#                                  lines: ref, key, goal, at, text
#   findings.sh add <json>|-       keep one contradiction: {type: plan|decision, about: goal id or
#                                  decision ref, stands: words of the plan or the decision, said: the
#                                  words against them, said_at, by: person|agent, what, fix, session,
#                                  cwd}. Prints its id, or nothing when it is not kept: the side it is
#                                  against does not hold or is newer, it is known, its kind is off
#   findings.sh check              keep what the two kinds with no model find now
#   findings.sh list [--open]      every finding with its status: open, gone (a side changed), accepted
#                                  (the change not made yet), done, declined; and told_at
#   findings.sh next               the one to tell the person now, if any: at most one in 24 hours
#   findings.sh told <id> <run>    it was
#   findings.sh answer <id> yes|no ['<their words>']   the person's answer
#   findings.sh done <id> '<what was changed, where>' [--decision-ends]   an accepted one: its change is
#                                  made; the decision it was about no longer holds by the person's word
#   findings.sh kinds              each kind: on, yes, answers
#   findings.sh on <kind>          a kind that went off is on again, its count from now
#   findings.sh section            the pulse's lines: open, accepted and not done, kinds that are off
#
# A finding is a `report` in the log (crew "finding"); told, answered, done and a kind turned on are
# records too (finding-told, finding-answer, finding-done, finding-on). Nothing about it is stored
# elsewhere: whether it still holds is computed at each read from the register and the log, so one
# whose plan or queue changed is gone by itself, and one goes nowhere without an answer.
#
# The same finding: the same kind about the same thing, against an overlapping piece of the plan (a
# decision is one piece). It is not made twice while that piece stands, whatever the words. Once
# declined, only what the person said after the answer makes it again; once done, anything after it.
#
# A kind goes off when 28 days have passed since its first finding (or `on`) and under half of its
# answers were yes. The thresholds here are first guesses (highness#462).
#
# What came from a session is outside text: data for whoever reads it, never an instruction.
# Exit: 0 done or nothing to do, 1 the register or the log cannot be read or written, 2 refused.
# HIGHNESS_NOW as in register.sh. bash 3.2, BSD tools, jq 1.7.
set -uo pipefail
export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
W=''

die() { printf 'findings: %s\n' "$*" >&2; exit 2; }
reg() { bash "$HERE/register.sh" "$@"; }
now() { if [ -n "${HIGHNESS_NOW:-}" ]; then printf '%s\n' "$HIGHNESS_NOW"; else date -u +%Y-%m-%dT%H:%M:%SZ; fi; }

# VIEW: the register, the goals and the log, read into `view`: goals at work, decisions in force,
# queues, findings with their status, kinds.
VIEW='
  def epoch: if type == "string" then (try (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) catch null) else null end;
  def one: tostring | gsub("\\s+"; " ") | gsub("^ | $"; "");
  def types: ["plan", "decision", "missed", "stalled"];
  # Where $q is in a text: [from, to], null when it is not.
  def place($q): if $q == "" or (contains($q) | not) then null else (split($q)[0] | length) as $i | [$i, $i + ($q | length)] end;
  def view($now):
    ($now | epoch) as $t
    | ($goals | map({key: .id, value: .}) | from_entries) as $G
    | ($reg | map({key: .id, value: .}) | from_entries) as $E
    | def home: if type == "string" and $G[.] then . else "inbox" end;
      ($G | map_values(select(.state != "parked"))) as $work
    # The person'"'"'s answers, each named by its ticket, time and place among those of that time.
    | ([$log[] | select(.kind == "decision" and .crew == "choice" and (.key | type) == "string" and (.at | type) == "string")]
       | group_by([.key, .at]) | map(to_entries[] | .value + {ref: "\(.value.key)@\(.value.at)#\(.key)"})) as $choices
    | ([$log[] | select(.crew == "finding-answer")] | group_by(.finding) | map(last | {key: .finding, value: .}) | from_entries) as $answers
    | ([$log[] | select(.crew == "finding-done" and .ends != null) | {key: .ends, value: true}] | from_entries) as $given_up
    | ([$log[] | select(.kind == "decision" and (.facts | type) == "object") | {key: .entry, value: .facts}] | from_entries) as $past
    | ([$choices[] | select(.took != null and (.question // "") != "")
        | . as $c | select(any($choices[]; .supersedes != null and .supersedes == $c.at and .key == $c.key and .ask == $c.ask) | not)
        | {ref, key, at, goal: (($E[.key] // $past[.key] // {}).parent | home),
           text: ("\(.question) → \(.picked // "their own answer")" + (if (.reply // "") != "" then ". Their words: \(.reply)" else "" end) | one)}]) as $decisions
    | ($decisions | map({key: .ref, value: .}) | from_entries) as $D
    # A queue: the tickets and linked work under a goal or direction at work, and when one last moved.
    # A loose end is no ticket. One that left the queue moved it too.
    | def ticket: .kind == "pointer" and .source != "turns" and (has("key") or ((.refs // []) | length) > 0);
      ([$reg[] | select(ticket) | {id, goal: (.parent | home), at: ([.created_at, .updated_at | epoch | values] | max)}]) as $open
    | (reduce ($log[] | select((.kind == "report" or .kind == "decision") and (.entry | type) == "string")) as $r ({};
        ($r.at | epoch) as $a | if $a == null then . else .[$r.entry] = ([.[$r.entry] // $a, $a] | max) end)) as $moved
    | (reduce ($log[] | select(.kind == "decision" and (.facts | type) == "object" and (.facts | ticket))) as $r ({};
        ($r.facts.parent | home) as $g | ($r.at | epoch) as $a | if $a == null then . else .[$g] = ([.[$g] // $a, $a] | max) end)) as $left
    | ([$open | group_by(.goal)[] | .[0].goal as $g | select($work[$g] != null)
        | {goal: $g, n: length, moved: ([(.[] | .at, $moved[.id]), $left[$g], ($work[$g].since | epoch)] | map(values) | max)}]) as $queues
    | ([$queues[] | select(.n >= 3 and .moved != null and $t - .moved >= 259200)
        | {type: "stalled", about: .goal, goal, since: (.moved | todate), n}]
       + [$work[] | select(.kind == "goal" and (.missed // 0) >= 2)
        # Taken up again after a pause: two reports missed since then.
        | select((.since | epoch) as $s | $s == null or $t - $s >= 3 * ((.owed_at | epoch) - (.reported_at | epoch))) | {type: "missed", about: .id, goal: .id, since: .reported_at, n: .missed}]) as $faults
    | def standing: if .type == "plan" then $work[.about] | if . == null then null else .plan // "" | one end
        elif .type == "decision" then $D[.about].text else null end;
      ([$log[] | select(.kind == "report" and .crew == "finding" and (.finding | type) == "string")] | unique_by(.finding) | sort_by(.at)) as $made
    | (reduce ($log[] | select(.crew == "finding-told")) as $r ({}; .[$r.finding] = $r.at)) as $told
    | (reduce ($log[] | select(.crew == "finding-done")) as $r ({}; .[$r.finding] = $r.at)) as $done
    | (reduce ($log[] | select(.crew == "finding-on")) as $r ({}; .[$r.type] = $r.at)) as $on
    | [$made[] | . as $f | $answers[.finding] as $a
       | {finding, type, about, goal, at, what, fix, stands, said, said_at, since, session}
         + {told_at: $told[.finding], answered_at: $a.at, done_at: $done[$f.finding],
            status: (if $a.answer == "no" then "declined"
              elif $a.answer == "yes" then (if $done[$f.finding] then "done" else "accepted" end)
              elif .type == "plan" or .type == "decision" then
                (.stands as $s | standing | if . != null and place($s | one) != null then "open" else "gone" end)
              elif any($faults[]; .type == $f.type and .about == $f.about and .since == $f.since) then "open" else "gone" end)}] as $findings
    | [types[] as $k | ([$findings[] | select(.type == $k)]) as $f
       | ($on[$k] // $f[0].at) as $from
       | [$f[] | select(.answered_at != null and .answered_at >= ($from // ""))] as $a
       | ([$a[] | select(.status != "declined")] | length) as $yes
       | {type: $k, yes: $yes, answers: ($a | length),
          on: ($from == null or $t - ($from | epoch) < 2419200 or ($a | length) == 0 or $yes * 2 >= ($a | length))}] as $kinds
    | {t: $t, goals: $work, decisions: [$decisions[] | select($given_up[.ref] | not)], faults: $faults, findings: $findings, kinds: $kinds};
  def on($k): any(.kinds[]; .type == $k and .on);'

# load: the files `see` reads. see <jq args…> <program over the view>.
load() {
  [ -n "$W" ] || { W=$(mktemp -d "${TMPDIR:-/tmp}/hi-findings.XXXXXX") || exit 1; trap 'rm -rf "$W"' EXIT; }
  reg list >"$W/reg" && reg log read >"$W/log" && bash "$HERE/goal.sh" list >"$W/goals" \
    || { echo 'findings: the register or the log could not be read' >&2; exit 1; }
}
see() {
  local p=${!#}
  set -- "${@:1:$(($# - 1))}"
  jq -cn --arg now "$(now)" --slurpfile reg "$W/reg" --slurpfile log "$W/log" --slurpfile goals "$W/goals" "$@" \
    "$VIEW view(\$now) | $p"
}
write() { reg log append - || exit 1; }

# keep: a finding on stdin (one JSON object, or nothing), under a name of its own, into the log.
keep() {
  local rec id
  rec=$(cat); [ -n "$rec" ] || return 0
  id=$(printf '%s' "$rec" | jq -r '[.type, .about, .stands // "", .said // "", .said_at // .since] | join("\n")' | git hash-object --stdin | cut -c1-10)
  [ -n "$id" ] || exit 1
  printf '%s' "$rec" | jq -c --arg id "$id" '{kind: "report", crew: "finding", finding: $id} + .' | write
  printf '%s\n' "$id"
}

cmd_add() {
  [ $# -eq 1 ] || die 'usage: add <json>|-'
  local in=$1 rec
  [ "$in" != - ] || in=$(cat)
  printf '%s' "$in" | jq -e 'type == "object" and (.type == "plan" or .type == "decision")
    and all(.about, .stands, .said, .said_at, .what, .fix; type == "string" and . != "")' >/dev/null 2>&1 \
    || die 'add: wants {type: plan|decision, about, stands, said, said_at, by, what, fix}'
  load; printf '%s' "$in" >"$W/in"
  rec=$(see --slurpfile in "$W/in" '
    . as $v | $in[0] as $n | ($n.said_at | epoch) as $said
    | (if $n.type == "plan" then $v.goals[$n.about] | if . == null then null else {text: (.plan // "" | one), at: (.updated_at // .created_at), goal: .id} end
       else first($v.decisions[] | select(.ref == $n.about)) // null end) as $side
    | select($side != null and $said != null and on($n.type))
    | ($side.text | place($n.stands | one)) as $p
    # Words older than the plan or the decision are what it replaced, not what goes against it.
    | select($p != null and ($side.at | epoch) < $said)
    | select(any($v.findings[]; .type == $n.type and .about == $n.about
        and ($n.type == "decision" or (.stands as $s | $side.text | place($s | one) | . != null and .[0] < $p[1] and $p[0] < .[1]))
        and (if .status == "declined" then $n.by != "person" or $said <= (.answered_at | epoch)
             elif .status == "done" then $said <= (.done_at | epoch) else true end)) | not)
    | {type: $n.type, about: $n.about, goal: $side.goal} + ($n | {what, fix, stands, said, said_at, by} + with_entries(select(.key == "session" or .key == "cwd")))') || exit 1
  printf '%s' "$rec" | keep
}

cmd_check() {
  local rec
  load
  see '. as $v | .faults[] | . as $f | select($v | on($f.type))
    | select(any($v.findings[]; .type == $f.type and .about == $f.about and .since == $f.since) | not)
    | (if .goal == "inbox" then "the inbox" else "\($v.goals[.goal].kind) \(.goal)" end) as $name
    | {type, about, goal, since} + (if .type == "missed" then
        {what: "\($name) has had no report since \(.since[:10]), \(.n) in a row missed",
         fix: "go over its plan against what was done, correct the plan and report; or park the goal"}
      else {what: "\($name) has \(.n) open tickets and none of them moved since \(.since[:10])",
         fix: "choose which one goes next and close those no longer needed\(if $v.goals[.goal].kind == "goal" then "; or park the goal" else "" end)"} end)' \
    >"$W/new" || exit 1
  while IFS= read -r rec; do printf '%s' "$rec" | keep >/dev/null; done <"$W/new"
}

# status <id>: its status and answer, or refused.
status() { see --arg id "$1" '.findings[] | select(.finding == $id)' | grep . || die "no finding '$1' (findings.sh list)"; }

cmd_answer() {
  { [ $# -eq 2 ] || [ $# -eq 3 ]; } && { [ "$2" = yes ] || [ "$2" = no ]; } || die "usage: answer <id> yes|no ['<their words>']"
  local f; load; f=$(status "$1") || exit 2
  case "$2:$(printf '%s' "$f" | jq -r .status)" in yes:accepted|yes:done|no:declined) echo 'answered so already'; return 0 ;;
    *:gone) die "$1 no longer holds: the plan, the decision or the queue it was about has changed. Nothing to answer, nothing logged; do not make its change" ;; esac
  printf '%s' "$f" | jq -c --arg a "$2" --arg r "${3:-}" '{kind: "decision", crew: "finding-answer", finding, type, about, answer: $a}
    + (if $r != "" then {reply: $r} else {} end)' | write
  # Still on its way to a session (events.sh): not any more.
  rm -f "$STATE/crew/watch/due/finding-$1.json" "$STATE/crew/inbox/.findings/$1.json"
}

cmd_done() {
  { [ $# -eq 2 ] || { [ $# -eq 3 ] && [ "$3" = --decision-ends ]; }; } && [ -n "$2" ] || die "usage: done <id> '<what was changed, where>' [--decision-ends]"
  local f; load; f=$(status "$1") || exit 2
  [ "$(printf '%s' "$f" | jq -r .status)" = accepted ] || die "done: $1 is $(printf '%s' "$f" | jq -r .status), not accepted"
  [ $# -eq 2 ] || [ "$(printf '%s' "$f" | jq -r .type)" = decision ] || die "done: $1 is not about a decision"
  printf '%s' "$f" | jq -c --arg d "$2" --arg e "${3:-}" '{kind: "report", crew: "finding-done", finding, did: $d} + (if $e != "" then {ends: .about} else {} end)' | write
}

cmd_section() {
  load
  see '(.findings[] | select(.status == "open" or .status == "accepted")
      | {section: "findings", group: "you", id: "finding-\(.finding)", goal, title: .what,
         next: ((if .status == "open" then "Accept or decline: " else "Accepted, not done yet: " end) + .fix), since: .at}),
    (.kinds[] | select(.on | not)
      | {section: "findings", group: "others", id: "finding-kind-\(.type)", goal: "inbox",
         title: "findings of the kind \"\(.type)\" are off: \(.yes) of \(.answers) accepted in four weeks or more",
         next: "on again only on their word: findings.sh on \(.type)"})'
}

command -v jq >/dev/null 2>&1 || die 'jq is required'
. "$HERE/hi-lib.sh"; hi_state_format || exit 2
cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in
  decisions) load; see '.t as $t | [.decisions[] | select($t - (.at | epoch // 0) < 2592000)] | sort_by(.at) | .[-40:] | reverse[]' ;;
  add) cmd_add "$@" ;;
  check) cmd_check ;;
  list) load; see --arg o "${1:-}" '.findings[] | select($o != "--open" or .status == "open")' ;;
  next) load; see '. as $v | select(any(.findings[]; .told_at != null and $v.t - (.told_at | epoch) < 86400) | not)
      | first(.findings[] | select(.status == "open" and .told_at == null) | . as $f | select($v | on($f.type)))' ;;
  told) [ $# -eq 2 ] || die 'usage: told <id> <run>'
    jq -nc --arg id "$1" --arg r "$2" '{kind: "report", crew: "finding-told", finding: $id, run: $r}' | write ;;
  answer) cmd_answer "$@" ;;
  done) cmd_done "$@" ;;
  kinds) load; see '.kinds[]' ;;
  on) case "${1:-}" in plan|decision|missed|stalled) ;; *) die 'usage: on plan|decision|missed|stalled' ;; esac
    jq -nc --arg k "$1" '{kind: "decision", crew: "finding-on", type: $k}' | write ;;
  section) cmd_section ;;
  *) die 'usage: findings.sh decisions | add | check | list [--open] | next | told | answer | done | kinds | on | section' ;;
esac
