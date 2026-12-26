#!/usr/bin/env bash
# A further word on what was answered, a reply, and the exchange read whole (_message.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_message.sh"

echo '--- a further word'
new; ask; has 'on what has no answer yet: refused' "$(say "$id" --add "$T/more")" 'no answer to add to'
echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null; say "$id" --add "$T/more" >/dev/null; next
check 'both reach the next worker, in their order' "$(jq -r '[.[] | if .body | contains("Take A") then "first" else "more" end] | join(" ")' "$T/messages")" 'first more'
hasnt 'nothing is taken back' "$(jq -r '.[].body' "$T/messages")" 'This replaces their earlier answer'
hasnt 'and nothing new is allowed' "$(jq -r '.[-1].body' "$T/messages")" 'This lets you do'
check 'the answer stands' "$(row 'Take A' .status)" delivered
has 'the same words again: one message' "$(say "$id" --add "$T/more"; echo "rc $?")" 'said already'; check 'and once there' "$(to 'mind the index')" dispatch:ctx_b
has 'a second answer is still shown the first, not what was added' "$(say "$id" "$T/reply")" ': A. Take A'
check 'it is no answer asked for' "$(box done --root "$T/root" | sed -n 's/.*asked \([0-9]*\).*/\1/p' | sed -n 1p)$(bash "$C" choices K-1 | grep -c .)" 1
new; report; say "$id" "$T/word" >/dev/null; say "$id" --add "$T/more" >/dev/null; check 'on a report too' "$(to 'mind the index')" dispatch:ctx_a
a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); has 'never on a step' "$(say "$a" --add "$T/more")" 'one yes or no'

echo '--- a reply, and the exchange read whole'
new; report; say "$id" "$T/word" >/dev/null; m=$(row 'all good' .id)
has 'delivered is not done' "$(box thread "$id")" 'no reply to it'
jq -nc --arg m "$m" '{left: "", title: "Done", text: "The check is in the log.", re: $m}' >"$T/re"; box report K-1 "$T/re" >/dev/null
check 'a reply asks nothing of the person' "$(count)" ''
O=$(box thread "$m"); has 'the reply is named' "$O" 'replied to by r-'; has 'the item, whole' "$O" 'Run the live check.'; has 'the word' "$O" 'all good'; has 'the reply' "$O" 'The check is in the log.'
has 'who to whom' "$O" 'the person → K-1  a word on a report'
jq '.re = "q-none"' "$T/re" >"$T/bad"; has 'a reply to nothing: refused' "$(box report K-1 "$T/bad")" 'no item or message q-none'
ask; hasnt 'another exchange of the ticket is not in it' "$(box thread "$m")" 'Which store'; has "the ticket's has all" "$(box thread K-1)" 'Which store'
echo '{' >"$S/inbox/K-1/q-broken.json"; has 'a file that cannot be read is named' "$(box thread K-1)" 'q-broken.json'; rm "$S/inbox/K-1/q-broken.json"
jq -c '.session.language = "Russian"' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"
has 'in the language of the person, on their word' "$(box thread --for-person "$m")" 'вы → K-1  слова об отчёте'; has 'an agent reads one form' "$(box thread "$m")" 'the person → K-1'
bash "$C" close K-1 >/dev/null 2>&1; has 'a closed ticket is read too' "$(box thread K-1)" 'all good'

echo '--- a step as the reply, words said while the ticket was closed, an answer that goes first'
new; report; say "$id" "$T/word" >/dev/null; m=$(row 'all good' .id)
jq -c --arg m "$m" '. + {re: $m}' "$T/it.json" >"$T/re"; a=$(bash "$C" action K-1 "$T/step.sh" "$T/re"); has 'a step replies too' "$(box thread "$m")" "replied to by $a"
jq '.re = "q-none"' "$T/re" >"$T/bad"; has 'a step that replies to nothing: refused' "$(bash "$C" action K-1 "$T/step.sh" "$T/bad" 2>&1)" 'no item or message q-none'
new; report; bash "$C" close K-1 >/dev/null 2>&1; say "$id" "$T/word" >/dev/null; say "$id" --add "$T/more" >/dev/null; check 'the ticket closed: no one is sent it' "$(to 'mind the index')" ''
ticket K-1 "$T/root" ctx_a; say "$id" --add "$T/more" >/dev/null; check 'open again, the same words: sent, after what they add to' "$(jq -r '[.[] | if .body | contains("all good") then "first" elif .body | contains("mind the index") then "more" else empty end] | join(" ")' "$T/messages")" 'first more'
new; ask; echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null; say "$id" --add "$T/more" >/dev/null
jq -c 'if .adds then . else .re = "msg_q" end' "$A" >"$T/a" && cp "$T/a" "$A"; echo running >"$T/d/ctx_a"
jq -c 'if .adds then . else .status = "kept" | .tried = "ctx_a" end' "$A" >"$T/a" && cp "$T/a" "$A"; : >"$T/down"; bash "$C" deliver K-1 >/dev/null 2>&1
check 'an answer known by its message in Orca is still waited for' "$(to 'mind the index')" ''

exit "$fail"
