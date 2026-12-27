#!/usr/bin/env bash
# A message arrives once, whatever cut its sending off (_message.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_message.sh"

echo '--- delivered once'
new; ask; : >"$T/cut"; : >"$T/down"; say "$id" "$T/reply" >/dev/null; rm "$T/cut"
check 'cut off in the send, and Orca cannot be asked: not known' "$(row 'Take A' .status)" kept
look; check 'nor sent again while it cannot' "$(to 'Take A')" dispatch:ctx_a
rm "$T/down"; look; check 'it had arrived: noted, not sent again' "$(to 'Take A') $(row 'Take A' .status)" 'dispatch:ctx_a delivered'
new; ask; : >"$T/refuse"; say "$id" "$T/reply" >/dev/null; rm "$T/refuse"
jq -c '.tried = "ctx_a"' "$A" >"$T/a" && cp "$T/a" "$A"; look; check 'cut off before the send: sent' "$(to 'Take A')" dispatch:ctx_a
# old_try: as if it was asked, and that try made, long ago. sent_now: the times kept are those of the send that came after it.
old_try() { jq -c '.tried_at = "2020-01-01T00:00:00Z"' "$A" >"$T/a" && cp "$T/a" "$A"
  jq -c '.at = "2019-12-31T00:00:00Z" | .asked_at = .at' "$S/inbox/K-1/$id.json" >"$T/a" && cp "$T/a" "$S/inbox/K-1/$id.json"; }
sent_now() { row 'Take A' '[.tried_at, .delivered_at] | map(. != null and . > "2021") | all'; }
new; ask; : >"$T/cut"; : >"$T/down"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/down"; old_try; next
check 'sent to the next one: with the time of that send' "$(sent_now)" true
check 'it had arrived at one that died with it: the next one has it too' "$(to 'Take A')" 'dispatch:ctx_a dispatch:ctx_b'
new; ask; : >"$T/dialog"; has 'a question on the pane that only the person may answer: nothing is typed there' "$(say "$id" "$T/reply")" 'only the person can answer'
check 'nothing sent' "$(to 'Take A')" ''; rm "$T/dialog"; look; check 'it is gone: sent' "$(to 'Take A')" dispatch:ctx_a
new; ask; echo done >"$T/d/ctx_a"; : >"$T/unseen"; say "$id" "$T/reply" >/dev/null; look
check 'a round whose turn was not seen to start: not sent again' "$(to 'Take A')" dispatch:ctx_a
has 'it stands still' "$(stuck)" 'may not have reached its worker'
echo running >"$T/d/ctx_f"; look; check 'the worker took it after all: gone' "$(stuck)" ''

echo '--- a new round whose start Orca did not tell of'
new; ask; echo done >"$T/d/ctx_a"; : >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut"; look
check 'the message is noted with the round it began, sent once' "$(to 'Take A') $(row 'Take A' '"\(.status) \(.to)"')" 'dispatch:ctx_a delivered ctx_f'
check 'and so is the ticket' "$(bash "$C" get K-1 | jq -r .dispatch)" ctx_f; check 'its turn began: nothing stands still' "$(stuck)" ''
new; ask; echo done >"$T/d/ctx_a"; echo unseen >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut"; look
has 'its turn not seen to start: it stands still' "$(stuck)" 'may not have reached its worker'; has 'and names the round' "$(stuck)" ctx_f
new; ask; echo done >"$T/d/ctx_a"; : >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/round"; look
check 'no round is seen: not called delivered, nor sent again' "$(to 'Take A') $(row 'Take A' .status)" 'dispatch:ctx_a kept'

new; ask; echo done >"$T/d/ctx_a"; echo silent >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut"; look; look
check 'the round began without the message: it goes to that round, and no second one begins' "$(to 'Take A') $(row 'Take A' .to)" 'dispatch:ctx_f ctx_f'
new; ask; echo done >"$T/d/ctx_a"; : >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/round"; report; say "$id" "$T/word" >/dev/null
check 'while that round is not seen nothing else is sent' "$(to 'all good')" ''; : >"$T/round"; look; check 'then it is, there' "$(to 'all good')" dispatch:ctx_f
new; ask; echo done >"$T/d/ctx_a"; : >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/round"; old_try; echo running >"$T/d/ctx_b"; bash "$C" record K-1 '{"dispatch":"ctx_b","resumed":["ctx_a"]}' >/dev/null 2>&1; look
check 'another worker came instead of that round: it is sent the message' "$(to 'Take A') $(row 'Take A' .to)" 'dispatch:ctx_a dispatch:ctx_b ctx_b'; check 'with the time of that send' "$(sent_now)" true
new; ask; echo done >"$T/d/ctx_a"; : >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/round"; bash "$C" record K-1 '{"dispatch":"ctx_f"}' >/dev/null 2>&1; look
check 'that round was recorded by another hand first: not sent again' "$(to 'Take A') $(row 'Take A' .to)" 'dispatch:ctx_a ctx_f'
new; ask; echo done >"$T/d/ctx_a"; : >"$T/cut"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/round"; say "$id" --again "$T/reply" >/dev/null
: >"$T/down"; look; rm "$T/down"
check 'a second answer waits for that round too, also when Orca cannot be asked' "$(to 'Take A')" dispatch:ctx_a; : >"$T/round"; look; check 'then it goes there' "$(to 'Take A')" 'dispatch:ctx_a dispatch:ctx_f'

echo '--- sent again to the worker after a lost one'
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/refuse"; next
check 'refused: it waits' "$(row 'Take A' .status)" kept; has 'and the exchange says so' "$(box thread "$id")" 'not with the next one yet'
rm "$T/refuse"; look; check 'the watch sends it' "$(to 'Take A')" 'dispatch:ctx_a dispatch:ctx_b'; has 'as sent again' "$(jq -r '.[-1].body' "$T/messages")" 'Sent again'
new; report; say "$id" "$T/word" >/dev/null; say "$id" --add "$T/more" >/dev/null; next; check 'a word on a report and a further one too, once each' "$(to 'all good')|$(to 'mind the index')" 'dispatch:ctx_a dispatch:ctx_b|dispatch:ctx_a dispatch:ctx_b'
new; ask; say "$id" "$T/reply" >/dev/null; echo down >"$T/cut"; next; rm "$T/cut" "$T/down"; look; say "$id" --add "$T/more" >/dev/null
check 'cut off in that send: still once each' "$(to 'Take A')" 'dispatch:ctx_a dispatch:ctx_b'
new; ask; : >"$T/cut"; : >"$T/down"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/down"
jq '. + [{id: "m_done", run_id: "run_a", type: "worker_done", to_handle: "run:run_a", created_at: "2099-01-01T00:00:00Z", body: "Did it", payload: ({dispatchId: "ctx_a"} | tojson)}]' "$T/messages" >"$T/m" && mv "$T/m" "$T/messages"; next; look
check 'it had arrived, and that worker reported before it was lost: not sent again' "$(to 'Take A') $(row 'Take A' .status)" 'dispatch:ctx_a delivered'

echo '--- its worker was lost, and Orca cannot say whether it acted on it'
unsure() { row 'Take A' '.unsure == true'; }
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/down"; next
check 'its mail cannot be read as the next one comes: not sent, and marked' "$(to 'Take A') $(unsure)" 'dispatch:ctx_a true'
look; check 'still unread at the next look: the same' "$(to 'Take A') $(unsure)" 'dispatch:ctx_a true'
rm "$T/down"; look; look; check 'read again: the watch sends it, once' "$(to 'Take A') $(unsure)" 'dispatch:ctx_a dispatch:ctx_b false'
: >"$T/calls"; look; check 'settled: Orca is asked no more about the lost one' "$(grep -c -- '--dispatch ctx_a' "$T/calls")" 0
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/silent.ctx_a"; next
check 'of the worker itself Orca says nothing: marked too' "$(to 'Take A') $(unsure)" 'dispatch:ctx_a true'
rm "$T/silent.ctx_a"; look; check 'and sent once it does' "$(to 'Take A') $(unsure)" 'dispatch:ctx_a dispatch:ctx_b false'
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/down"; next; rm "$T/down"
jq '. + [{id: "m_done", run_id: "run_a", type: "worker_done", to_handle: "run:run_a", created_at: "2099-01-01T00:00:00Z", body: "Did it", payload: ({dispatchId: "ctx_a"} | tojson)}]' "$T/messages" >"$T/m" && mv "$T/m" "$T/messages"; look
check 'it had acted on it: not sent again, and not looked at any more' "$(to 'Take A') $(row 'Take A' .status) $(unsure)" 'dispatch:ctx_a delivered false'
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/down"; next; rm "$T/down"; echo running >"$T/d/ctx_a"; look
check 'Orca still counts the lost one running: not known yet' "$(to 'Take A') $(unsure)" 'dispatch:ctx_a true'
echo dead >"$T/d/ctx_a"; look; check 'then lost: sent' "$(to 'Take A')" 'dispatch:ctx_a dispatch:ctx_b'
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/down"; next; say "$id" --add "$T/more" >/dev/null
check 'a further word waits for it' "$(to 'mind the index')" ''; rm "$T/down"; look; look
check 'and goes after it' "$(jq -r '[.[] | select(.to_handle == "dispatch:ctx_b") | if (.body | contains("Take A")) then "answer" else "word" end] | join(" ")' "$T/messages")" 'answer word'
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/down"; next; rm "$T/down"
jq -nc '[range(500) | {id: "x\(.)", run_id: "run_z", type: "status", created_at: "2099-01-01T00:00:00Z", body: "-"}]' >"$T/messages"; look
check 'read again only past its reach: sent rather than lost' "$(to 'Take A')" dispatch:ctx_b
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/down"; next; rm "$T/down"
jq -nc '[range(500) | {id: "x\(.)", run_id: "run_z", type: "status", created_at: "2099-01-01T00:00:00Z", body: "-"}] | .[0].created_at = "2020-01-01T00:00:00Z"' >"$T/messages"
jq -c '.ask = "gone" | .mail = null' "$A" >"$T/a" && cp "$T/a" "$A"; look
check 'its question was past the reach before that already: left alone, as with no outage' "$(to 'Take A') $(row 'Take A' .status)" ' delivered'

echo '--- a question asked through Orca, its worker waiting in the ask'
new; jq '. + [{id: "msg_q", run_id: "run_a", type: "question", from_handle: "dispatch:ctx_a", dispatch_id: "ctx_a", to_handle: "run:run_a", created_at: "2026-12-20T10:00:00Z", subject: "Which?", body: "Which?", payload: ({question: "Which?", dispatchId: "ctx_a"} | tojson)}]' "$T/messages" >"$T/m" && mv "$T/m" "$T/messages"; cp "$T/messages" "$T/m1"
bash "$C" relay K-1 --id msg_q "$T/reply" >/dev/null 2>&1; has 'the reply names the message too' "$(cat "$T/replied" 2>/dev/null)" "[message msg_q-"
new; cp "$T/m1" "$T/messages"; : >"$T/replycut"; bash "$C" relay K-1 --id msg_q "$T/reply" >/dev/null 2>&1; look
check 'Orca took the reply and did not say so: no mail beside it' "$(to 'Take A') $(row 'Take A' .status)" 'dispatch:ctx_a delivered'
new; cp "$T/m1" "$T/messages"; echo down >"$T/replycut"; bash "$C" relay K-1 --id msg_q "$T/reply" >/dev/null 2>&1; rm "$T/down"; echo done >"$T/d/ctx_a"; look
check 'nor when its worker has finished since' "$(to 'Take A') $(row 'Take A' .status)" 'dispatch:ctx_a delivered'

exit "$fail"
