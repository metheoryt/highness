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
reg log append '{"kind":"decision","entry":"S-1","question":"q","picked":"A","at":"2026-03-05T12:00:00Z"}'
assert_eq 'an answer that decides no state does not restart its clock' '4 person inbox missed,undecided' "$(rise 2026-03-06T00:00:00Z S-1)"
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
assert_eq 'one failed run: at the person at once' '1 person null failed' "$(rise 2026-03-02T00:00:01Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-02T23:30:00Z","result":"exit 3","confirmed_by":"exit","exit":3}'
assert_eq 'it kept failing for a due: missed too' '1 person null missed,failed' "$(rise 2026-03-03T00:00:00Z J)"
assert_eq 'with its last exit as the reason' 'exit 3' "$(last 2026-03-03T00:00:00Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-03T00:00:00Z","result":"killed by TERM","confirmed_by":"exit","signal":"TERM"}'
assert_eq 'a killed run does not settle it' '1 person null missed,failed' "$(rise 2026-03-03T01:00:00Z J)"
assert_eq 'and the kill is the reason' 'killed by TERM' "$(last 2026-03-03T01:00:00Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-03T02:00:00Z","skipped":"not done: tries again at the next tick","result":"exit 75","confirmed_by":"exit","exit":75}'
assert_eq 'a run put off (exit 75) does not settle it' '1 person null missed,failed' "$(rise 2026-03-03T03:00:00Z J)"
assert_eq 'nor does it hide the failure before it' 'killed by TERM' "$(last 2026-03-03T03:00:00Z J)"
reg log append '{"kind":"report","entry":"J","at":"2026-03-03T04:00:00Z","result":"exit 0","confirmed_by":"exit","exit":0,"signal":"TERM"}'
assert_eq 'a run that ended well settles it, a signal noted or not' 'none' "$(rise 2026-03-03T05:00:00Z J)"
assert_eq 'a job that went quiet names no exit' '-' "$(last 2026-03-05T04:00:00Z J)"
reg add J2 '{"kind":"recurring-job","parent":"person","due":"1d","created_at":"2026-03-05T00:00:00Z"}'
reg log append '{"kind":"report","entry":"J2","at":"2026-03-04T00:00:00Z","result":"exit 9","exit":9}'
assert_eq 'a failure before the entry was made is not its reason' '-' "$(last 2026-03-07T00:00:00Z J2)"

echo '--- what a risen job carries: its last success and the failed run'
# job <now> <id> <jq>: the rise's own fields.
job() { HIGHNESS_NOW=$1 reg rises | jq -r --arg id "$2" "select(.id == \$id) | $3"; }
run() { reg log append "$(jq -cn --arg e "$1" --arg at "$2" --argjson x "$3" --argjson more "${4:-null}" \
  '{kind: "report", entry: $e, at: $at, result: "exit \($x)", confirmed_by: "exit", exit: $x} + $more')"; }
rj() { reg add "$1" "{\"kind\":\"recurring-job\",\"parent\":\"person\",\"due\":\"1d\",\"created_at\":\"2026-04-01T00:00:00Z\"}"; }
rj K; run K 2026-03-30T00:00:00Z 0
run K 2026-04-02T00:00:00Z 1 '{"stdout_tail":"first failure"}'
assert_eq 'never succeeded: said so, a success before the entry was made not counted' 'true null' \
  "$(job 2026-04-04T00:00:00Z K '"\(has("last_ok")) \(.last_ok)"')"
run K 2026-04-05T00:00:00Z 0
run K 2026-04-06T00:00:00Z 1 '{"stdout_tail":"older"}'
run K 2026-04-07T00:00:00Z 2 '{"stdout_tail":"out: no space","stderr_tail":"err: aborted"}'
run K 2026-04-07T01:00:00Z 75 '{"stdout_tail":"put off"}'
assert_eq 'when it last succeeded' '2026-04-05T00:00:00Z' "$(job 2026-04-07T02:00:00Z K .last_ok)"
assert_eq 'the last failure, its time and both tails, from one run' \
  'exit 2|2026-04-07T00:00:00Z|out: no space|err: aborted' \
  "$(job 2026-04-07T02:00:00Z K '[.last_exit, .failed_at, .stdout_tail, .stderr_tail] | join("|")')"
run K 2026-04-07T03:00:00Z 0
assert_eq 'a success clears it' 'none' "$(rise 2026-04-07T04:00:00Z K)"
assert_eq 'then it stops: the last success, and no old failure' '2026-04-07T03:00:00Z false false' \
  "$(job 2026-04-09T04:00:00Z K '"\(.last_ok) \(has("last_exit")) \(has("stdout_tail"))"')"
rj K2; run K2 2026-04-02T00:00:00Z 75
assert_eq 'a run put off is no failure: nothing at once' 'none' "$(rise 2026-04-02T01:00:00Z K2)"
assert_eq 'only ever put off: that is the reason, from the first due missed' 'exit 75' "$(last 2026-04-03T00:00:00Z K2)"
rj K3; run K3 2026-04-02T00:00:00Z 4
assert_eq 'a failure that kept no output has no tail' 'exit 4 false false' \
  "$(job 2026-04-04T00:00:00Z K3 '"\(.last_exit) \(has("stdout_tail")) \(has("stderr_tail"))"')"
rj K4; reg log append '{"kind":"report","entry":"K4","at":"2026-04-02T00:00:00Z","did":"handled"}'
assert_eq 'a job whose reports carry no exit: never called unsuccessful' 'false' "$(job 2026-04-05T00:00:00Z K4 'has("last_ok")')"
reg add P '{"kind":"direction","parent":"person","bar":"x","created_at":"2026-04-01T00:00:00Z"}'
reg add Q '{"kind":"goal","parent":"P","done_criterion":"x","created_at":"2026-04-01T00:00:00Z"}'
reg add K5 '{"kind":"recurring-job","parent":"Q","due":"1w","created_at":"2026-04-01T00:00:00Z"}'
run K5 2026-04-02T00:00:00Z 1
assert_eq 'a failed job deep under a goal: at the person at once, under its goal' '1 person Q failed' "$(rise 2026-04-02T00:00:01Z K5)"
reg log append '{"kind":"report","entry":"K5","at":"2026-04-02T01:00:00Z","did":"ran"}'
assert_eq 'a report with no exit does not clear it' '1 person Q failed' "$(rise 2026-04-02T02:00:00Z K5)"
run K5 2026-04-02T03:00:00Z 1; run K5 2026-04-02T03:00:00Z 0
assert_eq 'a success in the same second clears it' 'none' "$(rise 2026-04-02T03:00:01Z K5)"
run K5 2026-04-02T04:00:00Z 0; run K5 2026-04-02T04:00:00Z 1
assert_eq 'a failure after a success in the same second shows' '1 person Q failed' "$(rise 2026-04-02T04:00:01Z K5)"
run K5 2026-04-02T06:00:00Z 0; run K5 2026-04-02T05:00:00Z 1
assert_eq 'the time of a run counts, not its line: a failure filed late does not undo the success after it' 'none' "$(rise 2026-04-02T06:00:01Z K5)"
run K5 2026-04-02T08:00:00Z 2; run K5 2026-04-02T07:00:00Z 3
assert_eq 'of two failures the later run is told' 'exit 2' "$(last 2026-04-02T08:00:01Z K5)"
reg add T-9 '{"kind":"pointer","key":"T-9","parent":"Q","created_at":"2026-04-02T00:00:00Z"}'
run T-9 2026-04-02T01:00:00Z 1
assert_eq 'only a job: a ticket does not rise by a failed report' 'none' "$(rise 2026-04-02T02:00:00Z T-9)"
big=$(awk 'BEGIN { for (i = 0; i < 4000; i++) printf "x" }')
for i in $(awk 'BEGIN { for (i = 1; i <= 45; i++) print i }'); do
  rj "B$i"; run "B$i" 2026-04-02T00:00:00Z 1 "{\"stdout_tail\":\"$big\"}"
done
assert_eq 'many long tails: past what one argument holds' '45' \
  "$(HIGHNESS_NOW=2026-04-04T00:00:00Z reg rises | jq -r 'select((.stdout_tail // "" | length) == 4000) | .id' | grep -c '^B')"

echo '--- a job that never started (job.sh report --exit with an empty status)'
J_SH="$HERE/../lib/job.sh"
never() { HIGHNESS_NOW=$1 bash "$J_SH" report "$2" --exit '' 2>/dev/null; }
# HIGHNESS_NOW is the time the report is filed at.
reg add N '{"kind":"recurring-job","parent":"person","due":"1w","created_at":"2026-03-01T00:00:00Z"}'
never 2026-03-02T00:00:00Z N
assert_eq 'at the person at once, never succeeded' '1 person null failed' "$(rise 2026-03-02T00:00:01Z N)"
assert_eq 'it says so, with no exit code' 'never started, or its exit is unknown null' \
  "$(job 2026-03-02T00:00:01Z N '"\(.last_exit) \(.last_ok)"')"
never 2026-03-09T00:00:00Z N
assert_eq 'it settles no due' '1 person null missed,failed' "$(rise 2026-03-16T00:00:00Z N)"
reg log append '{"kind":"report","entry":"N","at":"2026-03-16T00:00:00Z","result":"exit 0","confirmed_by":"exit","exit":0}'
assert_eq 'a success clears it' 'none' "$(rise 2026-03-16T00:00:01Z N)"
# The shape filed before this rule: no result, no confirmed_by. It still counts.
reg add N2 '{"kind":"recurring-job","parent":"person","due":"1d","created_at":"2026-03-01T00:00:00Z"}'
reg log append '{"kind":"report","entry":"N2","at":"2026-03-10T00:00:00Z","did":"ran"}'
assert_eq 'an old report with no exit still settles the due' 'none' "$(rise 2026-03-11T00:00:00Z N2)"

echo '--- the edges'
reg add X-1 '{"kind":"pointer","parent":"inbox","created_at":"not a time"}'
assert_eq 'times that do not parse: no rise' 'none' "$(rise 2026-03-09T00:00:00Z X-1)"
assert_eq 'and the others still rise' 'G' "$(rise 2026-03-09T00:00:00Z G-1 | cut -d' ' -f2)"
# Entries are read by id: A-0 comes before the rest, so an error on it would cut them all off.
reg add A-0 '{"kind":"pointer","parent":"inbox","created_at":"not a time"}'
assert_eq 'one that does not parse and is read first: the others still rise' 'G' "$(rise 2026-03-09T00:00:00Z G-1 | cut -d' ' -f2)"
reg add C-1 '{"kind":"pointer","parent":"G","created_at":"2026-03-01T00:00:00Z"}'
rm "$HIGHNESS_STATE/register/G.json"
assert_eq 'a parent gone from the register: the chain ends at the person' '1 person null missed' "$(rise 2026-03-03T00:00:00Z C-1)"
assert_eq 'nothing is written' 'false' "$(reg get C-1 | jq 'has("level") or has("at")')"
HIGHNESS_NOW=yesterday reg rises >/dev/null 2>&1; assert_status 'a clock that is no UTC time is refused' 2 $?
reg rises --at 2>/dev/null; assert_status 'usage' 2 $?

echo
printf '%d passed, %d failed\n' "$ASSERT_PASS" "$ASSERT_FAIL"
[ "$ASSERT_FAIL" -eq 0 ]
