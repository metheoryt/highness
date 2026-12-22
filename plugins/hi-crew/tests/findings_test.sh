#!/usr/bin/env bash
# lib/findings.sh: findings about how the work goes. What is kept, what is open, what is said again,
# when a kind goes off: against the real register and log, with a clock of its own (HIGHNESS_NOW).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
L="$HERE/../lib"; F="$L/findings.sh"; R="$L/register.sh"; G="$L/goal.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/config.json" XDG_CONFIG_HOME="$T/xdg"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

day() { export HIGHNESS_NOW="2026-0$1T12:00:00Z"; }   # day 3-01
f() { bash "$F" "$@"; }
open_() { f list --open | jq -r "${1:-.what}" | tr '\n' ';'; }
only() { f list --open | jq -r .finding | sed -n 1p; }
clean() { rm -rf "$T/state"; }
report() { bash "$R" log append "{\"kind\":\"report\",\"entry\":\"$1\",\"did\":\"x\"}"; }
tkt() { bash "$R" add "$1" "{\"kind\":\"pointer\",\"parent\":\"$2\",\"key\":\"$1\"}"; }
# clash <said> <at> [<stands>] [<by>] [<about>]: a contradiction the reader found.
clash() { jq -nc --arg s "$1" --arg at "$2" --arg st "${3:-First the parser, then the editor}" --arg by "${4:-agent}" --arg a "${5:-build}" \
  '{type: "plan", about: $a, stands: $st, said: $s, said_at: $at, by: $by, what: ("clash: " + $s), fix: "write the new order into the plan", session: "s1"}' | f add - >/dev/null; }
plan='Steps.\nFirst the parser,  then the editor. Last the docs.'
goal() { bash "$G" open build "{\"title\":\"Build\",\"done_criterion\":\"works\",\"due\":\"9w\",\"plan\":\"$plan\"}"; }

echo '--- a contradiction with a plan'
day 3-01; goal
day 3-05
clash 'the editor goes first now' 2026-03-04T10:00:00Z
check 'kept, with the goal it is about' "$(open_ '[.type, .about, .goal, .what] | join("|")')" 'plan|build|build|clash: the editor goes first now;'
clash 'the editor goes first now' 2026-03-04T10:00:00Z
check 'the same one is kept once' "$(f list | jq -s length)" 1
clash 'we do the docs before all' 2026-03-04T11:00:00Z 'the docs come first, always'
check 'a quote the plan does not have: nothing' "$(f list | jq -s length)" 1
clash 'said before the plan was written' 2026-02-20T10:00:00Z 'Last the docs.'
check 'words older than the plan are not against it' "$(f list | jq -s length)" 1
clash 'still on the editor today' 2026-03-05T10:00:00Z 'then the editor. Last'
check 'other words for one already open: nothing' "$(f list | jq -s length)" 1
clash 'x' 2026-03-05T10:00:00Z 'First the parser' agent nogoal
check 'no such goal: nothing' "$(f list | jq -s length)" 1
bash "$R" add build '{"plan":"First the editor, then the parser."}'
check 'the plan changed: it is no longer open' "$(open_)" ''

echo '--- a declined one is not proposed again until a side changes'
clean; day 3-01; goal; day 3-05
clash 'the editor goes first now' 2026-03-04T10:00:00Z; id=$(only)
f answer "$id" no 'leave it, it is fine'
check 'answered: not open' "$(open_)" ''
check 'the answer is a decision in the log, in their words' "$(bash "$R" log read --kind decision | jq -r 'select(.crew == "finding-answer") | [.finding, .answer, .reply] | join("|")')" "$id|no|leave it, it is fine"
clash 'the work goes on with the editor' 2026-03-05T11:00:00Z 'then the editor'
check 'the same work goes on, in other words: nothing' "$(open_)" ''
clash 'we said editor before' 2026-03-05T11:00:00Z 'then the editor' person
check 'words the person said before they answered: nothing' "$(open_)" ''
day 3-07; clash 'the editor first, I decided' 2026-03-06T10:00:00Z 'then the editor' person
check 'the person decided anew since: proposed again' "$(open_)" 'clash: the editor first, I decided;'
f answer "$(only)" no
bash "$R" add build '{"plan":"Steps. First the parser, the editor by June. Last the docs."}'
day 3-09; clash 'the work goes on' 2026-03-08T10:00:00Z 'the editor by June'
check 'the plan changed since: proposed again' "$(open_)" 'clash: the work goes on;'

echo '--- a yes is kept until the change is made'
id=$(only); f answer "$id" yes 'do it'
check 'the pulse still shows it' "$(f section | jq -r '[.section, .group, .id, .goal, (.next | test("^Accepted, not done yet"))] | map(tostring) | join("|")')" "findings|you|finding-$id|build|true"
f answer "$id" yes 'do it'
check 'the same answer twice is one' "$(bash "$R" log read --kind decision | jq -s --arg i "$id" 'map(select(.finding == $i)) | length')" 1
f done "$id" 'the plan now says the editor goes first'
check 'made: gone from the pulse' "$(f section)" ''
clash 'said before the change was made' 2026-03-09T11:00:00Z 'the editor by June'; check 'older work against a plan just settled: nothing' "$(open_)" ''
day 3-11; clash 'off the plan again' 2026-03-10T10:00:00Z 'the editor by June'; check 'new work against it: a new finding' "$(open_)" 'clash: off the plan again;'
id=$(only); bash "$R" add build '{"plan":"All new"}'
check 'a yes to one that no longer holds: refused, nothing logged' "$(f answer "$id" yes 2>/dev/null; echo $?)|$(bash "$R" log read --kind decision | jq -s --arg i "$id" 'map(select(.finding == $i)) | length')" '2|0'
check 'done with no yes, or no such finding: refused' "$(f done nope x 2>/dev/null; echo $?)$(f answer nope yes 2>/dev/null; echo $?)" 22

echo '--- a contradiction with a decision'
clean; day 3-01; goal; tkt A-1 build
choice() { bash "$R" log append "$(jq -nc --arg q "$1" --arg p "$2" --argjson x "${3:-"{}"}" '{kind: "decision", crew: "choice", entry: "A-1", key: "A-1", ask: "q1", question: $q, picked: $p, took: "option", reply: "yes, that one"} + $x')"; }
choice 'Which store?' 'one file per entry'
day 3-05
ref=$(f decisions | jq -r .ref)
check 'a decision and the goal of its ticket' "$(f decisions | jq -r '[.key, .goal, .text] | join("|")')" 'A-1|build|Which store? → one file per entry. Their words: yes, that one'
dec() { jq -nc --arg r "$ref" --arg s "$1" --arg at "$2" --arg st "$3" '{type: "decision", about: $r, stands: $st, said: $s, said_at: $at, by: "agent", what: $s, fix: "note it on A-1"}' | f add - >/dev/null; }
dec 'it now writes a database' 2026-03-04T10:00:00Z 'one file per entry'
check 'kept under that goal' "$(open_ '.goal + ":" + .what')" 'build:it now writes a database;'
dec 'a database it is' 2026-03-04T12:00:00Z 'yes, that one'
check 'another part of the same decision: nothing' "$(open_)" 'it now writes a database;'
choice 'Which store?' 'a database' '{"supersedes":"2026-03-01T12:00:00Z"}'
check 'superseded on the record: no longer open, no longer in force' "$(open_)|$(f decisions | jq -r .text)" '|Which store? → a database. Their words: yes, that one'
ref=$(f decisions | jq -r .ref); day 3-08; dec 'back to files' 2026-03-07T10:00:00Z 'Which store? → a database'
id=$(only); f answer "$id" yes 'right, a database'; f done "$id" 'the files are gone again'
check 'a yes that upholds the decision leaves it in force' "$(f decisions | jq -r .ref)" "$ref"
day 3-12; dec 'files once more' 2026-03-11T10:00:00Z 'a database'
check 'and work that breaks it again is a new finding' "$(open_)" 'files once more;'
id=$(only); f answer "$id" yes 'files then'; f done "$id" 'noted on A-1' --decision-ends
check 'a decision the person gave up is no longer in force' "$(f decisions)" ''

echo '--- two reports missed in a row'
clean; day 3-01
bash "$G" open slow '{"title":"Slow","done_criterion":"x","due":"1d"}'
bash "$G" open aside '{"title":"Aside","done_criterion":"x","due":"1d"}'; bash "$G" park aside
bash "$G" open dir '{"kind":"direction","bar":"x","due":"1d"}'
day 3-03; f check; check 'one missed: nothing' "$(open_)" ''
day 3-04; f check; f check
check 'two missed: a goal at work, once; no parked goal, no direction' "$(open_ '.type + ":" + .about')" 'missed:slow;'
report slow; check 'it reported: no longer open' "$(open_)" ''
day 3-08; f check; check 'missed again: a new one' "$(open_ .about)|$(f list | jq -s length)" 'slow;|2'
f answer "$(only)" no; day 3-09; f check; check 'declined: the same silence is not said again' "$(open_)" ''

bash "$G" drive aside; f check; check 'a goal just taken up again has its reports to come' "$(open_)" ''
day 3-12; f check; check 'and is found once it missed two of them' "$(open_ .about)" 'aside;'

echo '--- a queue that stopped'
clean; day 3-01; goal; tkt A-1 build; tkt A-2 build
bash "$R" add ref-1 '{"kind":"pointer","parent":"build","title":"t","refs":["acme/app#3"]}'
bash "$R" add loose-1 '{"kind":"pointer","parent":"build","title":"t","session":"s","source":"turns","refs":["acme/app#4"]}'
day 3-03; f check; check 'two days: nothing' "$(open_)" ''
day 3-04; f check; check 'three tickets, three days: said, loose ends not counted' "$(open_ '.type + ":" + .about + ":" + (.what | capture("(?<n>[0-9]+) open").n)')" 'stalled:build:3;'
report A-1; check 'one moved: no longer open' "$(open_)" ''
day 3-06; tkt A-3 build; bash "$R" finish A-3 '{"state":"closed"}'; day 3-08
f check; check 'a ticket closed two days ago is movement' "$(open_)" ''
day 3-09; f check; check 'and three days after it, a new one' "$(open_ .type)" 'stalled;'
bash "$R" remove A-1; check 'fewer than three left: no longer open' "$(open_)" ''
clean; day 3-01; goal; bash "$G" park build; for i in 1 2 3; do tkt "A-$i" build; done
day 3-05; f check; check 'a parked goal is meant to stand still' "$(open_)" ''
bash "$G" drive build; f check; check 'and has three days once it is driven' "$(open_)" ''

echo '--- which one is told'
clean; day 3-01; goal; day 3-05
clash 'editor goes first now' 2026-03-04T10:00:00Z; one=$(only)
export HIGHNESS_NOW=2026-03-05T13:00:00Z; clash 'the docs go first now' 2026-03-04T10:00:00Z 'Last the docs.'
check 'the oldest first' "$(f next | jq -r .finding)" "$one"
f told "$one" run_a
check 'one a day' "$(f next)" ''
check 'told, and still open' "$(open_ '(.told_at != null | tostring)')" 'true;false;'
export HIGHNESS_NOW=2026-03-06T12:59:00Z; check 'not a day yet' "$(f next)" ''
export HIGHNESS_NOW=2026-03-06T13:01:00Z; check 'the next day, the next one' "$(f next | jq -r .what)" 'clash: the docs go first now'

echo '--- a kind the person mostly declines goes off'
clean; day 3-01; goal
n=0; said() { n=$((n + 1)); bash "$R" add build "{\"plan\":\"Step number $n goes before the rest\"}"; export HIGHNESS_NOW=$2; clash "work on something else, $n" "$2" "Step number $n goes"; f answer "$(only)" "$1"; } >/dev/null
said no 2026-03-02T10:00:00Z; day 3-03; said yes 2026-03-04T10:00:00Z; day 3-05; said no 2026-03-06T10:00:00Z
check 'within four weeks it stays on' "$(f kinds | jq -r 'select(.type == "plan") | [.on, .yes, .answers] | map(tostring) | join(" ")')" 'true 1 3'
day 3-20; bash "$R" add build '{"plan":"Step eight goes before the rest"}'
day 3-22; clash 'nobody answered this' 2026-03-21T10:00:00Z 'Step eight goes'
day 4-02
check 'after them, under half accepted: off' "$(f kinds | jq -r 'select(.type == "plan") | .on')" false
check 'the open one stays, and is told to no one' "$(open_)|$(f next)" 'clash: nobody answered this;|'
check 'and the pulse says so' "$(f section | jq -r 'select(.id == "finding-kind-plan") | [.id, .title] | join("|")')" 'finding-kind-plan|findings of the kind "plan" are off: 1 of 3 accepted in four weeks or more'
bash "$R" add build '{"plan":"Step nine goes before the rest"}'
export HIGHNESS_NOW=2026-04-03T12:00:00Z; clash 'something else again' 2026-04-03T10:00:00Z 'Step nine goes'
check 'none is made' "$(open_)" ''
f on plan; clash 'something else again' 2026-04-03T11:00:00Z 'Step nine goes'
check 'on again by their word, from now' "$(open_)|$(f kinds | jq -r 'select(.type == "plan") | .answers')" 'clash: something else again;|0'
clean; day 3-01; goal; said yes 2026-03-02T10:00:00Z; said no 2026-03-02T11:00:00Z; day 4-20
check 'exactly half accepted: on' "$(f kinds | jq -r 'select(.type == "plan") | .on')" true

[ "$fail" = 0 ] && echo 'findings: all passed'
exit "$fail"
