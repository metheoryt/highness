#!/usr/bin/env bash
# What stands still under a Run the watch holds itself is an item of the inbox (lib/pass.sh, highness#660): one for each
# cause, seen from any session, gone with its cause; plain news is in the log alone.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"
hook() { jq -nc --arg e "$1" --arg w "$T/ws/$2" --arg s "s-$2" --argjson x "$3" '{hook_event_name: $e, session_id: $s, cwd: $w} + $x' \
  | HI_AGENT_PID=$$ bash "$HERE/../lib/session-state.sh" hook; }
id_of() { box | awk -v k="$1" '$4 == "stand" && $5 == k { print $1; exit }'; }

# --- a start that fails
alone; C1='{"key":"F-1","title":"Fails","url":"https://t/F-1","created":"2026-01-01"}'; echo "$C1" >"$CANDS"; : >"$T/nostart"; look
has 'a start that failed: an item, from a session that knows nothing of it' "$(box)" 'F-1: an unattended start failed'
has 'under its own heading' "$(box)" 'stands still (1)'
check 'counted apart from what is to sign' "$(count)" '📥 1 stuck'
ID=$(box | awk '$1 ~ /^s-/ { print $1; exit }')
has 'shown whole: where to look' "$(box show "$ID")" 'where: https://t/F-1'
has 'opened with what happened, on what' "$(box show "$ID" | sed -n 3p)" 'An agent was to start on F-1 (Fails)'
has 'and what the session does first' "$(box show "$ID")" 'look into it first'
has 'it is no question' "$(echo '{"reply":"x"}' >"$T/r"; bash "$C" inbox answer "$ID" "$T/r" 2>&1)" 'no question'
has 'nor to be moved' "$(box move "$ID" talk)" 'stands still'
look; check 'a second look: still one' "$(stands | grep -c .)" 1
rm "$T/nostart" "$S/autostart/tried/F-1"; look
check 'its cause gone (it started): the item is gone' "$(stands)|$(starts)" '|1'
alone; echo "$C1" >"$CANDS"; : >"$T/nostart"; look
sleep 1; : >"$CANDS"; look; bash "$C" stand-sweep; check 'its ticket no longer asks to be started: gone too' "$(stands)" ''

# --- a pull request, a dialog, a message
alone; look; R=$(prun)
tkt P-1 "$R" open; tkt P-2 "$R" open; tkt P-3 "$R" open; echo '{"state":"open","people":0,"approvals":[]}' | tee "$T/pr/P-1" "$T/pr/P-2" >"$T/pr/P-3"; look
echo '{"state":"open","people":2,"approvals":[]}' >"$T/pr/P-1"; echo '{"state":"closed","people":0,"approvals":[]}' >"$T/pr/P-2"; echo '{"state":"merged","people":0,"approvals":[]}' >"$T/pr/P-3"
hook PreToolUse P-3 '{"tool_name":"Bash"}'; hook Notification P-3 '{"notification_type":"permission_prompt"}'
msg e1 escalation "$R" ctx_P-3 'I cannot go on'; msg e2 escalation "$R" ctx_P-2 'which key?'; msg n1 worker_done "$R" ctx_P-1 'all good'; look
S1=$(stands)
has "people's words: an item" "$S1" 'P-1: 2 new comment(s) from people'
has 'a pull request closed unmerged: an item' "$S1" 'P-2: PR closed'
has 'a dialog: an item' "$S1" 'P-3: waits on a permission dialog'
has 'a worker that says it is stuck: an item' "$S1" 'P-3: its worker needs someone'
hasnt 'a merge: the log alone' "$S1" 'PR merged'; has 'which has it' "$(log)" "PR merged${TAB}log"
hasnt 'a report: the log alone' "$S1" 'its worker reported'; has 'which has it' "$(log)" 'its worker reported'
check 'no message is sent to a Run no session reads' "$(cat "$T/sent")" ''
N=$(stands | grep -c .)
echo '{"state":"open","people":3,"approvals":[]}' >"$T/pr/P-1"; hook UserPromptSubmit P-3 '{}'; look
check 'more words on the same pull request: the same item, with the newest' "$(stands | grep 'P-1')" 'P-1: 1 new comment(s) from people'
hasnt 'the dialog answered: gone' "$(stands)" 'permission dialog'
has 'a new turn alone, which the watch may have started, ends no call for help' "$(stands)" 'P-3: its worker needs someone'
check 'nothing else changed' "$(stands | grep -c .)" "$((N - 1))"
box seen "$(id_of P-1)" >/dev/null; hasnt 'seen: gone' "$(stands)" 'P-1'
echo '{"state":"open","people":4,"approvals":[]}' >"$T/pr/P-1"; look; has 'and there again when there is more' "$(stands)" 'P-1: 1 new'
bash "$C" record P-1 '{"starting":{"id":"s1","at":"2099-01-01T00:00:00Z"}}' >/dev/null
EV_CAUSE='unlocked ctx_P-1' bash "$C" stand P-1 'the ticket is still not locked' >/dev/null 2>&1; bash "$C" stand-sweep
has 'a ticket still not locked: an item' "$(stands)" 'still not locked'
bash "$C" record P-1 '{"starting":null}' >/dev/null; bash "$C" stand-sweep; hasnt 'locked since: gone' "$(stands)" 'still not locked'
EV_CAUSE='take ctx_P-1' bash "$C" stand P-1 'its own take command refused' >/dev/null 2>&1; bash "$C" stand-sweep
has 'a take that refused: an item' "$(stands)" 'take command refused'
bash "$C" record P-1 '{"dispatch":"ctx_P-1b"}' >/dev/null; bash "$C" stand-sweep; has 'another worker since: whether the ticket is taken is still not known' "$(stands)" 'take command refused'
bash "$C" record P-1 '{"dispatch":"ctx_P-1"}' >/dev/null
: >"$T/down"; bash "$C" stand-sweep; rm "$T/down"; has 'Orca down: what cannot be read stays' "$(stands)" 'P-2: its worker needs someone'
bash "$C" close P-2 >/dev/null 2>&1; hasnt 'its ticket closed: gone' "$(stands)" 'P-2'

# --- reviews: each word its own item, gone when it is answered
alone; look; R=$(prun); tkt V-1 "$R" open; v() { echo "{\"state\":\"open\",\"approvals\":$1,\"rerequested\":$2}" >"$T/pr/V-1"; look; }
v '["b"]' '[]'; v '[]' '["a"]'; has 'a review asked again: an item' "$(stands)" 'V-1: review re-requested from a'
has 'and an approval that was lost: another' "$(stands)" 'V-1: approval by b no longer counts'
v '["b"]' '[]'; hasnt 'reviewed and approved again: both gone' "$(stands)" 'review re-requested from a'; hasnt 'and' "$(stands)" 'no longer counts'

v '[]' '[]'; has 'lost again: an item' "$(stands)" 'V-1: approval by b no longer counts'
v '["c"]' '[]'; has 'approved: an item' "$(stands)" 'V-1: approved by c'; has 'beside the lost one' "$(stands)" 'no longer counts'
echo '{"state":"open","approvals":["d"],"rerequested":[]}' >"$T/pr/V-1b"; bash "$C" record V-1 '{"pr":"https://forge/pr/V-1b"}'; look
hasnt 'its pull request replaced by another: gone' "$(stands)" 'no longer counts'; hasnt 'and what approved it too' "$(stands)" 'approved by c'

# --- a step they said yes to that did not simply succeed (act_tell)
alone; look; R=$(prun); tkt A-1 "$R" open; mkdir -p "$S/actions/A-1"
jq -nc --arg w "$T/ws/A-1" --arg r "$R" '{id: "a1", key: "A-1", status: "interrupted", workspace: $w, answer: {run: $r}}' >"$S/actions/A-1/a1.json"
(set +u; . "$C" >/dev/null 2>&1; act_tell A-1 a1) >/dev/null 2>&1; look
has 'opened as the outcome of their step' "$(box show "$(id_of A-1)" | sed -n 3p)" 'A step on A-1 (Title A-1) that waited for your yes'
bash "$C" stand-sweep; has 'and it stays until they have seen it' "$(stands)" 'A-1: action a1 was cut off'

[ "$fail" = 0 ] && echo 'pass_items: all passed'
exit $fail
