#!/usr/bin/env bash
# A conversation is not interrupted by workers (lib/pass.sh, highness#677): under the Run the watch holds, the chat that
# started a ticket is sent nothing of it.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"
Q='{"title":"Which way","opens":"The work can go two ways; your answer picks one.","text":"Two ways.","takes":"minute","undoable":true,"depends_on":[],"points":[{"question":"Which?","options":[{"name":"A","loses":"time","leans_on":"no rule: speed vs care"},{"name":"B","loses":"care","leans_on":"no rule: care vs speed"}],"recommended":"A","doubt":"I am unsure of the time.","shows":"it is late"}]}'

# --- a chat that started a ticket
alone; look; chat; ticket Q-1; look
echo "$Q" >"$T/q.json"; bash "$C" record Q-1 '{"asks":"file"}'; bash "$C" ask Q-1 "$T/q.json" >"$T/out" 2>&1 || cat "$T/out"; look
has 'its question is in the inbox' "$(box)" 'Which way'
I=$(box | awk '$1 ~ /^q-/ && !f { print $1; f = 1 }'); bash "$C" inbox settled "$I" 'said in its pane' >/dev/null 2>&1
echo '{"state":"open","people":1}' >"$T/pr/Q-1"; look
has "people's words are an item" "$(stands)" 'Q-1: 1 new comment(s) from people'
jq -cn --arg r "$(prun)" --arg d "$D" '{id: "d1", run_id: $r, type: "worker_done", dispatch: $d, created_at: "2026-01-01T10:00:00Z", subject: "All is done", body: "x", payload: ({dispatchId: $d, outcome: "succeeded"} | tojson)}' >>"$T/mail"
rm -r "${T:?}/ws/Q-1"; pr Q-1 merged; look; look
has 'its report is in the log' "$(log)" 'its worker reported: All is done'
has 'the merge too' "$(log)" 'PR merged'
has 'and the close-out' "$(log)" 'closed out after its merge'
check 'asked, reported, merged, closed out: the chat is sent nothing' "$(sent run:run_a)" ''
check 'nor is any other Run' "$(jq -r 'select(.to | startswith("run:")) | .to' "$T/sent")" ''

[ "$fail" = 0 ] && echo 'pass_quiet: all passed'
exit $fail
