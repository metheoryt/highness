#!/usr/bin/env bash
# A question that work under way covers goes there (_assistant.sh), and comes back to its asker when that work ends.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_assistant.sh"

echo '--- routed to a worker'
new; ticket K-2 "$T/root" ctx_b; bash "$C" record K-2 '{"url":"https://github.com/o/r/issues/2"}'; says "$R"; ask >/dev/null
check 'closed, and it says where it went' "$(of '"\(.work.outcome) \(.closed.routed) \(.closed.how)"')" 'routed K-2 sent on to K-2, which has it in hand'
check 'the person is not shown it' "$(count)|$(id_of question)" '|'
check 'nor is it among what is asked' "$(bash "$C" asks 2>/dev/null)" ''
has 'the worker at work hears the case' "$(sent)" 'Take in the store of the parser.'; has 'and the asker where it went' "$(sent)" 'does not go to the person: K-2 has it in hand'; has 'and what to do' "$(sent)" 'Go on with the tests.'
hasnt 'no coordinator is asked' "$(sent)" 'waits for the person'
has 'it stands in the log, shown by inbox done' "$(box "done" --root "$T/root")" 'Which store → K-2'
echo '{"what":"x","where":"y","on":"'"$(of .id)"'","back":"z","departs":""}' >"$T/did"
has 'it allows its asker nothing' "$(bash "$C" inbox did K-1 "$T/did" 2>&1)" 'has no answer yet'
bash "$C" watch >/dev/null 2>&1; check 'the place still works on: not back' "$(of .closed.back)" null
bash "$C" done K-2 >/dev/null 2>&1 || bash "$C" close K-2 >/dev/null 2>&1; bash "$C" get --last K-2 >/dev/null 2>&1 && no 'K-2 is still open in this test'
bash "$C" watch >/dev/null 2>&1; has 'once it is over the asker hears' "$(sent)" 'is over. Read what came of it'; hasnt 'once' "$(of .closed.back)" null

echo '--- routed to a ticket nobody works on, and to none'
new; echo open >"$T/issue-8"; says "$R"' | .to = "o/r#8"'; ask >/dev/null
check 'an open issue' "$(of .closed.routed)" 'o/r#8'; has 'the asker writes it there itself' "$(sent)" 'Write this on it as a comment'
jq '.text = "The parser needs a store. That ticket will not do it."' "$T/q.json" >"$T/q3.json"; ask "$T/q3.json" >/dev/null
check 'asked again it is not sent there twice' "$(cat "$T/state/crew/inbox/K-1"/q-*.json | jq -r 'select(.closed == null) | .work.checked')" 'it was sent there before, and is asked again'
not_routed() { new; echo closed >"$T/issue-9"; says "$R | .to = \"$2\""; ask >/dev/null; check "$1" "$(of '"\(.work.outcome) \(.work.checked)"')" "enriched $3"; }
not_routed 'a closed issue' 'o/r#9' 'what it named is not open: o/r#9'
not_routed 'a repo of another project' 'x/y#9' 'what it named is in no repo of this project: x/y'
not_routed 'its own ticket' 'o/r#1' 'it named the ticket that asks'


echo '--- one question of several, and two tickets that ask each other'
new; ticket K-2 "$T/root" ctx_b; says "$R"; ask >/dev/null
jq '.title = "Which name" | .points[0].question = "X or Y?"' "$T/q.json" >"$T/q4.json"; ask "$T/q4.json" >/dev/null
check 'another question goes to the same work' "$(cat "$T/state/crew/inbox/K-1"/q-*.json | jq -r .closed.routed | tr '\n' ' ')" 'K-2 K-2 '
bash "$C" record K-2 '{"asks":"file"}'; says "$R"' | .to = "K-1"'; bash "$C" ask K-2 "$T/q4.json" >/dev/null 2>&1
check 'it does not come back to the one that waits for it' "$(jq -r '"\(.work.outcome) \(.work.checked)"' "$T/state/crew/inbox/K-2"/q-*.json)" 'enriched that work waits for an answer from the ticket that asks'
new; echo open >"$T/issue-2"; says "$R"' | .to = "o/r#2"'; ask >/dev/null; ticket K-2 "$T/root" ctx_b; ticket K-3 "$T/root" ctx_c
for k in K-2 K-3; do bash "$C" record $k '{"asks":"file"}'; done; bash "$C" record K-2 '{"url":"https://github.com/o/r/issues/2"}'
says "$R"' | .to = "K-3"'; bash "$C" ask K-2 "$T/q4.json" >/dev/null 2>&1; says "$R"' | .to = "K-1"'; bash "$C" ask K-3 "$T/q4.json" >/dev/null 2>&1
check 'nor round three, one of them an issue taken since' "$(jq -r .work.outcome "$T/state/crew/inbox/K-2"/q-*.json "$T/state/crew/inbox/K-3"/q-*.json | tr '\n' ' ')" 'routed enriched '
new; ticket K-3 "$T/other" ctx_c; says "$R"' | .to = "K-3"'; ask >/dev/null
check 'a worker of another project is no place' "$(of '"\(.work.outcome) \(.work.checked)"')" 'enriched what it named is no work of this project: K-3'; hasnt 'nor is it told of' "$(cat "$T/given")" '"ticket":"K-3"'

echo '--- answered by the person after all'
new; ticket K-2 "$T/root" ctx_b; says "$R"; ask >/dev/null; bash "$C" inbox answer "$(of .id)" --again "$T/reply" >/dev/null 2>&1
check 'their answer is taken' "$(bash "$C" choices K-1 | jq -r .picked)" A
bash "$C" watch >/dev/null 2>&1; hasnt 'it is away no more, though that work goes on' "$(of .closed.back)" null
bash "$C" done K-2 >/dev/null 2>&1 || bash "$C" close K-2 >/dev/null 2>&1; bash "$C" watch >/dev/null 2>&1
hasnt 'the end of the other work is not told over it' "$(sent)" 'is over. Read what came of it'
exit "$fail"
