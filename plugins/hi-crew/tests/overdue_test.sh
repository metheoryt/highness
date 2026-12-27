#!/usr/bin/env bash
# lib/overdue.sh (highness#595): what is past its due and only the person can settle comes to their inbox, a few at a
# time, with a recommendation; it comes back at growing intervals, silence closes nothing, and no goal is needed.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
R="$HERE/../lib/register.sh"; E="$T/state/crew/inbox/.entries"
at() { HIGHNESS_NOW=$(jq -nr --argjson d "$1" '1767225600 + $d * 86400 | floor | todate'); export HIGHNESS_NOW; }  # days from 2026-01-01
look() { bash "$C" inbox overdue 2>&1; }
day() { at "$1"; look; }
clean() { unset HIGHNESS_NOW; rm -rf "$T/state"; echo '[]' >"$T/messages"; on; mkdir -p "$T/state/crew"; at 0; }
put() { bash "$R" add "$1" "$(jq -nc --arg c "$T/root" --argjson x "$2" '{kind: "pointer", parent: "inbox", title: "the work", clone: $c} + $x')"; }
or() { printf '%s' "${1:-"{}"}"; }
trace() { put "$1" "$(jq -nc --arg t "$2" --argjson x "$(or "${3:-}")" '{source: "trace", due: "2w", title: "app, branch \($t): 1 commit not in origin/main", touched: "2026-01-01T00:00:00Z", ends: "its commits are in origin/main, or its branch is deleted"} + $x')"; }
loose() { put "$1" "$(jq -nc --argjson x "$(or "${2:-}")" --arg i "$1" '{source: "turns", session: "s1", title: "loose \($i)"} + $x')"; }
ME='{"sweep":{"verdict":"person","why":"Pick a or b."}}'
items() { cat "$E"/*.json 2>/dev/null | jq -s length; }
up() { cat "$E"/*.json 2>/dev/null | jq -rs '[.[].entries[].entry] | sort | join(" ")'; }
item() { cat "$E"/*.json | jq -r --arg e "$1" 'select(any(.entries[]; .entry == $e)) | .id'; }
say() { jq -nc --arg a "$1" --argjson k "${2:-[]}" '{answer: $a, reply: "as you say", keep: $k}' >"$T/say"; }
list() { box --root "$T/root"; }
left() { bash "$R" get "$1" >/dev/null 2>&1 && echo there || echo gone; }

echo '--- when an entry comes, with no goal anywhere'
clean; trace t1 alpha; loose p1 "$ME"; loose n1; loose u1 '{"sweep":{"verdict":"unclear","why":"?"}}'; put h1 '{"due":"1w"}'
put w1 '{"key":"W-1"}'; put l1 '{"refs":["o/r#1"]}'
day 0.5; check 'nothing before its due' "$(up)" ''
has 'and the listing is not taken for unreadable' "$(list)" 'begun work: 7 open; 0 overdue and held back'
day 1.1; check 'what the sweep left to the person, after its day' "$(up)" p1
day 7.2; check 'one no sweep looked at, and one put there by hand, after a week' "$(up)" 'h1 n1 p1'
rm -rf "$T/state/crew/inbox/.entries" "$T/state/crew/overdue"; for e in p1 n1 h1; do bash "$R" remove $e; done
day 14.1; check 'begun work in a clone, after its two weeks; a worker'"'"'s ticket and linked work never' "$(up)" t1
S=$(box show "$(item t1)"); has 'it opens with what it is and what the answer changes' "$(printf '%s\n' "$S" | sed -n 3p)" 'Your answer keeps it on the list or takes it off'
has 'and so it does in the list shown to the person' "$(box --for-person --root "$T/root")" '      Begun work lies in a clone and nobody holds it. Your answer'
has 'a recommendation' "$S" 'Recommended: land it'; has 'what would show it is over' "$S" 'It is over once: its commits are in origin/main'
check 'it is in the count, and only of its place' "$(count)|$(count "$T/other")" '📥 1 sign|'
bash "$R" add t1 '{"touched":"2026-01-14T00:00:00Z"}'
hasnt 'touched again meanwhile: not shown' "$(list)" alpha; day 14.2; check 'and it leaves' "$(up)" ''
echo x >"$T/say"; day 31; has 'one nobody could tell about, in the end' "$(up)" u1

echo '--- a date of its own'
clean; loose d1 '{"promised":"2026-01-20","sweep":{"verdict":"person","why":"x"}}'; put d2 '{"due":"1d","promised":"2026-01-20"}'
day 18.9; check 'a promise is not due before its date' "$(up)" ''; check 'and nothing of it rises' "$(bash "$R" rises | jq -r 'select(.id | startswith("d")) | .id')" ''
day 19.1; check 'and is on it' "$(up)" 'd1 d2'
check 'a date that is none is refused' "$(bash "$R" add d3 '{"kind":"pointer","parent":"inbox","promised":"soon"}' 2>&1 | grep -c 'promised must be a date')" 1

clean; at 10; loose d1 '{"promised":"2026-01-10"}'; put d2 '{"due":"9w","promised":"2026-01-05"}'
look; check 'a date that had passed when it was written down: due at once' "$(up)" 'd1 d2'
has 'by the register too' "$(bash "$R" list | jq -r 'select(.id == "d2") | .owed_at')" 2026-01-05

clean; bash "$R" log append '{"kind":"decision","entry":"d1","state":"done","at":"2026-01-08T00:00:00Z"}'; at 10; loose d1 '{"promised":"2026-01-05"}'; look
check 'an id used again: what its last one was decided does not settle it' "$(up) $(bash "$R" rises | jq -r 'select(.id == "d1") | .undecided')" 'd1 6'

echo '--- a few at a time'
clean; for i in 1 2 3 4 5 6 7; do loose "p$i" "$ME"; done
day 2; check 'three at once' "$(items)" 3; has 'the rest is counted under the list' "$(list)" '7 open; 4 overdue and held back'
for i in 1 2 3; do say done; box answer "$(basename "$(ls "$E"/*.json | sed -n 1p)" .json)" "$T/say" >/dev/null; done
check 'answered: over' "$(items) $(bash "$R" list --kind pointer | grep -c .)" '0 4'
day 2.2; check 'no more the same day, however fast they are answered' "$(items)" 0
day 3.3; check 'the next day three more' "$(items)" 3

echo '--- no answer'
clean; loose p1 "$ME"; shown=''
for d in $(seq 1 1 80); do at "$d.5"; was=$(items); look; [ "$was" != 0 ] || [ "$(items)" = 0 ] || shown="$shown $d"; done
check 'it comes back at growing intervals' "$shown" ' 1 15 36 71'
check 'and silence never closes it' "$(left p1)" there

echo '--- the answers'
clean; loose p1 "$ME"; loose p2 "$ME"; loose p3 "$ME"; day 2
i=$(item p1); say drop; box answer "$i" "$T/say" >/dev/null; check 'given up: it leaves for the log with their words' "$(left p1) $(bash "$R" log read --entry p1 | jq -r '"\(.state) \(.reply)"')" 'gone dropped as you say'
has 'twice is told' "$(box answer "$i" "$T/say")" 'it was answered already'
i=$(item p2); say keep; box answer "$i" "$T/say" >/dev/null; check 'still wanted: it stays, off the list' "$(left p2) $(up)" 'there p3'
day 8.9; hasnt 'and rests' "$(up)" p2; day 9.1; has 'then comes again' "$(up)" p2
say keep; at 9.2; box answer "$(item p2)" "$T/say" >/dev/null; bash "$R" add p2 '{"promised":"2026-01-13"}'
day 11; hasnt 'it rests again' "$(up)" p2; day 12.1; has 'a promised day ends the rest' "$(up)" p2
say maybe; has 'any other answer is refused' "$(box answer "$(item p2)" "$T/say")" 'this takes'; check 'and nothing done' "$(left p2)" there
bash "$R" finish p3 '{"state":"done"}'; hasnt 'one that left another way is gone at once' "$(list)" 'loose p3'

echo '--- likely drops are one question'
clean; for i in 1 2 3 4; do loose "a$i" '{"sweep":{"verdict":"unclear","why":"No trace.","aged":true}}'; done; trace t1 beta '{"title":"app, branch beta: pull request #3 was closed without a merge"}'
day 15; check 'five entries, one item' "$(items) $(up)" '1 a1 a2 a3 a4 t1'
i=$(item a1); has 'it says so' "$(box show "$i")" '5 pieces of begun work look given up'; has 'and recommends' "$(box show "$i")" 'Recommended: give them up'
say drop '["zz"]'; box answer "$i" "$T/say" >/dev/null; check 'an unknown one to keep: nothing is done' "$(left a1)" there
bash "$R" add t1 '{"touched":"2026-01-15T12:00:00Z"}'
say drop '["a2"]'; box answer "$i" "$T/say" >/dev/null
check 'a yes drops them all but those named, and never one touched since' "$(left a1) $(left a2) $(left a3) $(left t1)" 'gone there gone there'
clean; loose a1 '{"sweep":{"verdict":"unclear","why":"No trace.","aged":true}}'; day 1; has 'one alone is asked about by itself, with the same advice' "$(box show "$(item a1)")" 'Recommended: give it up'

clean; loose a1 '{"sweep":{"verdict":"unclear","why":"No trace.","aged":true}}'; loose a2 '{"sweep":{"verdict":"unclear","why":"No trace.","aged":true}}'; day 2; i=$(item a1)
bash "$R" add a2 "$ME"; say drop; box answer "$i" "$T/say" >/dev/null; check 'one the person has to do after all is not given up with the rest' "$(left a1) $(left a2)" 'gone there'
clean; loose a1 '{"sweep":{"verdict":"unclear","why":"No trace.","aged":true}}'; loose a2 '{"sweep":{"verdict":"unclear","why":"No trace.","aged":true}}'; day 2
bash "$R" add a2 "$ME"; day 2.1; check 'it comes by itself' "$(items) $(up)" '2 a1 a2'
clean; trace t1 old1 '{"touched":"2025-01-01T00:00:00Z"}'; trace t2 old2 '{"touched":"2025-02-01T00:00:00Z"}'; day 15
S=$(box show "$(item t1)"); has 'found late, untouched for a year: they look given up' "$S" '2 pieces of begun work'; has 'and it says when it was touched, not when it was found' "$S" 'Last touched on 2025-01-01'

echo '--- not raised twice'
clean; ticket K-1 "$T/root" ctx_a; bash "$C" record K-1 '{"refs":["o/r#8"],"pr":"https://github.com/o/r/pull/9"}'
jq -c '.depends_on = []' <<<"$Q" >"$T/q0.json"; bash "$C" ask K-1 "$T/q0.json" >/dev/null 2>&1
loose p1 "$(jq -c '. + {refs: ["https://github.com/o/r/issues/8"]}' <<<"$ME")"; loose p2 "$ME"; trace t1 gamma '{"pr":"https://github.com/o/r/pull/9"}'
day 20; check 'its ticket has a question open, by an issue or a pull request: it waits' "$(up)" p2
bash "$C" inbox settled "$(id_of question)" 'said in chat' >/dev/null; day 20.1; check 'the question is gone: they come' "$(up)" 'p1 p2 t1'

echo '--- the line below'
clean; loose p1; line() { list | tail -1; }
has 'nothing waits: it is there all the same' "$(line)" 'begun work: 1 open'; has 'the search is off: said' "$(line)" 'the clones are not searched'
has 'and that nobody goes through the loose ends' "$(line)" 'no job goes through'
echo '{"crew":{"inbox":true,"jobs":{"mondays":{"run":"x","recommended":"sweep"}}},"begun":{"enabled":true}}' >"$HIGHNESS_CONFIG"; has 'on, and never ran' "$(line)" 'the clones were not searched yet'
has 'nor did the sweep' "$(line)" 'has NOT RUN yet'
mkdir -p "$T/state/begun"; echo '{"at":"2026-01-01T00:00:00Z","unread":[{"repo":"/x/app","why":"gone"}]}' >"$T/state/begun/last.json"
bash "$R" add mondays '{"kind":"recurring-job","parent":"inbox","due":"1w"}'
has 'its entry alone, as a first run that failed leaves it, is no run' "$(line)" 'has NOT RUN yet'
bash "$R" log append '{"kind":"report","entry":"mondays","exit":3,"at":"2026-01-01T00:00:00Z"}'; has 'nor is that failure' "$(line)" 'has NOT RUN yet'
bash "$R" log append '{"kind":"report","entry":"mondays","result":"killed by TERM","confirmed_by":"exit","at":"2026-01-01T00:00:00Z"}'; has 'nor a run that was killed' "$(line)" 'has NOT RUN yet'
bash "$R" log append '{"kind":"report","entry":"mondays","exit":0,"at":"2025-12-01T00:00:00Z"}'; has 'nor one of an entry of that name before it' "$(line)" 'has NOT RUN yet'
bash "$R" log append '{"kind":"report","entry":"mondays","exit":0,"at":"2026-01-01T00:00:00Z"}'
at 1; has 'when each ran' "$(line)" 'the clones searched on 2026-01-01'; has 'the sweep too' "$(line)" 'the loose ends gone through on 2026-01-01'; has 'what was not read' "$(line)" 'not read in full: app'
at 4; has 'a search that stopped' "$(line)" 'the search of the clones has STOPPED'; at 15; has 'a sweep that stopped' "$(line)" 'the sweep of the loose ends has STOPPED'
jq -c '.crew.jobs.other = {run: "x", recommended: "sweep"}' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"
jq -c '.unsure = [{"id": "p1"}, {"id": "begun-x-1"}, {"id": "begun-x-2"}]' "$T/state/begun/last.json" >"$T/u" && mv "$T/u" "$T/state/begun/last.json"
has 'what the search could not tell of, beside what is on the list' "$(line)" '; 2 more it could not tell of'
has 'loose ends no sweep covers' "$(line)" '; 1 loose ends lie where no sweep goes'
jq -c --arg d "$T/root" '.crew.jobs.mondays.dir = $d' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"; hasnt 'covered: not said' "$(line)" 'where no sweep goes'
jq -c --arg d "$T" '.crew.jobs.mondays.dir = $d' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"; has 'a folder above is no umbrella' "$(line)" 'where no sweep goes'
: >"$T/repos.txt"; hasnt 'an umbrella covers any checkout under it, as its sweep does' "$(line)" 'where no sweep goes'
loose p9 "$(jq -nc --arg c "$T/gone" '{clone: $c}')"; has 'but not one whose folder is gone' "$(line)" '; 1 loose ends lie where no sweep goes'; bash "$R" remove p9; rm "$T/repos.txt"
has 'another that never ran hides it not' "$(line)" 'loose ends has STOPPED'; has 'and is said too' "$(line)" 'has NOT RUN yet'

echo '--- a register that does not read'
clean; loose p1 "$ME"; day 2; echo broken >"$T/state/log.jsonl"
has 'it says so' "$(list)" 'the register could not be read'; has 'what was raised is still shown' "$(list)" 'loose p1'
has 'and nothing is judged gone' "$(day 20) $(up)" 'nothing was raised p1'

clean; loose p1 "$ME"; loose p2 "$ME"; day 2; echo '{' >"$T/state/register/p1.json"
has 'one damaged entry: said' "$(list)" 'the register could not be read'; day 3 >/dev/null; check 'and its item stays' "$(up)" 'p1 p2'
say drop; has 'an answer waits too' "$(box answer "$(item p2)" "$T/say")" 'nothing was done'; check 'and takes nothing' "$(left p2)" there
: >"$T/state/register/p1.json"; has 'an empty one is damaged as well' "$(list)" 'the register could not be read'; day 4 >/dev/null; check 'and its item stays too' "$(up)" 'p1 p2'

echo '--- off'
clean; loose p1 "$ME"; echo '{}' >"$HIGHNESS_CONFIG"; at 2; bash "$C" watch >/dev/null 2>&1; check 'crew.inbox off: the watch raises nothing' "$(items)" 0
on; bash "$C" watch >/dev/null 2>&1; check 'on: it does' "$(up)" p1

echo '--- in the person'"'"'s language'
clean; echo '{"crew":{"inbox":true},"begun":{"enabled":true},"session":{"language":"Russian"}}' >"$HIGHNESS_CONFIG"; trace t1 delta; day 15
S=$(box show --for-person "$(item t1)"); has 'the recommendation' "$S" 'Рекомендация: влить'; has 'what it is' "$S" 'app, ветка delta: коммитов не в origin/main: 1'
check 'no English but names and commands' "$(printf '%s\n' "${S//"$T"/}" | sed -E 's#/[^ ]*##g; s/crew\.sh inbox answer [^ ]*//; s/<[^>]*>//g; s/"[a-z]*"//g' | grep -oE '[A-Za-z]{3,}' | sort -u | tr '\n' ' ')" 'app delta origin '
check 'nor in the line below' "$(box --for-person --root "$T/root" | tail -1 | grep -oE '[A-Za-z]{3,}')" ''
exit $fail
