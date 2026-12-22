#!/usr/bin/env bash
# register.sh rises: a missed report, or a pointer undecided in the inbox past its due, climbs one
# level up its parent chain per due missed, and stops at the person.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
R="$HERE/../lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state"

command -v jq >/dev/null || { skip 'no jq'; exit 0; }

reg() { bash "$R" "$@"; }
# rise <now> <id>: "level at goal why" for <id>, or "none" when it has not risen.
rise() {
  local r; r=$(HIGHNESS_NOW=$1 reg rises | jq -r --arg id "$2" 'select(.id == $id) | "\(.level) \(.at) \(.goal) \(.why | join(","))"')
  printf '%s\n' "${r:-none}"
}

echo '--- an empty register: nothing risen'
assert_eq 'nothing' '' "$(HIGHNESS_NOW=2026-03-01T00:00:00Z reg rises)"

# The inbox and a goal under the person, a ticket under the goal; created 2026-03-01, due 1d, so a
# report is owed 03-02 and one due is missed at 03-03.
reg add inbox '{"created_at":"2026-03-01T00:00:00Z"}'
reg add G '{"kind":"goal","parent":"person","done_criterion":"x","created_at":"2026-03-01T00:00:00Z"}'
reg add G-1 '{"kind":"pointer","parent":"G","title":"the ticket","created_at":"2026-03-01T00:00:00Z"}'
for e in inbox G G-1; do reg log append "{\"kind\":\"report\",\"entry\":\"$e\",\"at\":\"2026-03-01T00:00:00Z\"}"; done

echo '--- late by less than a due: no rise'
assert_eq 'owed, not yet a whole due missed' 'none' "$(rise 2026-03-02T23:00:00Z G-1)"

echo '--- one level'
assert_eq 'one due missed: at its parent' '1 G G missed' "$(rise 2026-03-03T00:00:00Z G-1)"
assert_eq 'not yet a pulse item' '' "$(HIGHNESS_NOW=2026-03-03T00:00:00Z reg rises --at person | jq -r 'select(.id == "G-1") | .id')"
assert_eq '--at G: what reached the goal' 'G-1' "$(HIGHNESS_NOW=2026-03-03T00:00:00Z reg rises --at G | jq -r .id)"

echo '--- two levels: reaching the person'
assert_eq 'two dues missed: past the goal, at the person' '2 person G missed' "$(rise 2026-03-04T00:00:00Z G-1)"
assert_eq 'a pulse item, under its goal' 'G-1 G the ticket' \
  "$(HIGHNESS_NOW=2026-03-04T00:00:00Z reg rises --at person | jq -r 'select(.id == "G-1") | "\(.id) \(.goal) \(.title)"')"
assert_eq 'more dues: still at the person, never past it' '5 person G missed' "$(rise 2026-03-07T00:00:00Z G-1)"
assert_eq 'a goal under the person: one due reaches it' '1 person G missed' "$(rise 2026-03-03T00:00:00Z G)"

echo '--- a report resets it'
reg log append '{"kind":"report","entry":"G-1","at":"2026-03-06T12:00:00Z","did":"step"}'
assert_eq 'reported: no rise' 'none' "$(rise 2026-03-07T00:00:00Z G-1)"

echo '--- a pointer undecided in the inbox'
reg add S-1 '{"kind":"pointer","parent":"inbox","created_at":"2026-03-01T00:00:00Z"}'
reg log append '{"kind":"report","entry":"S-1","at":"2026-03-02T23:00:00Z"}'
assert_eq 'reported, but no one decided for a due past its due: at the inbox' '1 inbox inbox undecided' "$(rise 2026-03-03T00:00:00Z S-1)"
reg log append '{"kind":"report","entry":"S-1","at":"2026-03-03T23:00:00Z"}'
assert_eq 'two dues undecided, reports or not: at the person, under the inbox' '2 person inbox undecided' "$(rise 2026-03-04T00:00:00Z S-1)"
assert_eq 'both facts: the larger level, both named' '4 person inbox missed,undecided' "$(rise 2026-03-06T00:00:00Z S-1)"
reg log append '{"kind":"decision","entry":"S-1","state":"open","at":"2026-03-05T12:00:00Z"}'
assert_eq 'a decision restarts its clock; the missed report still counts' '1 inbox inbox missed' "$(rise 2026-03-06T00:00:00Z S-1)"
reg add S-2 '{"kind":"pointer","parent":"G","created_at":"2026-03-01T00:00:00Z"}'
reg log append '{"kind":"report","entry":"S-2","at":"2026-03-03T23:00:00Z"}'
assert_eq 'joined to a goal: decided, no undecided rise' 'none' "$(rise 2026-03-04T00:00:00Z S-2)"

echo '--- a job whose runs fail: a failed run does not settle the due'
# last <now> <id>: the last failed run's result, as the rise gives it.
last() { HIGHNESS_NOW=$1 reg rises | jq -r --arg id "$2" 'select(.id == $id) | .last_exit // "-"'; }
reg add J '{"kind":"recurring-job","parent":"person","due":"1d","created_at":"2026-03-01T00:00:00Z"}'
reg log append '{"kind":"report","entry":"J","at":"2026-03-01T00:00:00Z","result":"exit 0","confirmed_by":"exit","exit":0}'
reg log append '{"kind":"report","entry":"J","at":"2026-03-02T00:00:00Z","result":"exit 1","confirmed_by":"exit","exit":1}'
assert_eq 'one failed run: not risen yet' 'none' "$(rise 2026-03-02T23:00:00Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-02T23:30:00Z","result":"exit 3","confirmed_by":"exit","exit":3}'
assert_eq 'it kept failing for a due: it rises' '1 person null missed' "$(rise 2026-03-03T00:00:00Z J)"
assert_eq 'with its last exit as the reason' 'exit 3' "$(last 2026-03-03T00:00:00Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-03T00:00:00Z","result":"killed by TERM","confirmed_by":"exit","signal":"TERM"}'
assert_eq 'a killed run does not settle it' '1 person null missed' "$(rise 2026-03-03T01:00:00Z J)"
assert_eq 'and the kill is the reason' 'killed by TERM' "$(last 2026-03-03T01:00:00Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-03T02:00:00Z","skipped":"not done: tries again at the next tick","result":"exit 75","confirmed_by":"exit","exit":75}'
assert_eq 'a run put off (exit 75) does not settle it' 'exit 75' "$(last 2026-03-03T03:00:00Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-03T04:00:00Z","result":"exit 0","confirmed_by":"exit","exit":0,"signal":"TERM"}'
assert_eq 'a run that ended well settles it, a signal noted or not' 'none' "$(rise 2026-03-03T05:00:00Z J)"
assert_eq 'a job that went quiet names no exit' '-' "$(last 2026-03-05T04:00:00Z J)"
reg add J2 '{"kind":"recurring-job","parent":"person","due":"1d","created_at":"2026-03-05T00:00:00Z"}'
reg log append '{"kind":"report","entry":"J2","at":"2026-03-04T00:00:00Z","result":"exit 9","exit":9}'
assert_eq 'a failure before the entry was made is not its reason' '-' "$(last 2026-03-07T00:00:00Z J2)"

echo '--- the edges'
reg add X-1 '{"kind":"pointer","parent":"inbox","created_at":"not a time"}'
assert_eq 'times that do not parse: no rise' 'none' "$(rise 2026-03-09T00:00:00Z X-1)"
assert_eq 'and the others still rise' 'G' "$(rise 2026-03-09T00:00:00Z G-1 | cut -d' ' -f2)"
reg add C-1 '{"kind":"pointer","parent":"G","created_at":"2026-03-01T00:00:00Z"}'
rm "$HIGHNESS_STATE/register/G.json"
assert_eq 'a parent gone from the register: the chain ends at the person' '1 person null missed' "$(rise 2026-03-03T00:00:00Z C-1)"
assert_eq 'nothing is written' 'false' "$(reg get C-1 | jq 'has("level") or has("at")')"
HIGHNESS_NOW=yesterday reg rises >/dev/null 2>&1; assert_status 'a clock that is no UTC time is refused' 2 $?
reg rises --at 2>/dev/null; assert_status 'usage' 2 $?

echo
printf '%d passed, %d failed\n' "$ASSERT_PASS" "$ASSERT_FAIL"
[ "$ASSERT_FAIL" -eq 0 ]
