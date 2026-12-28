#!/usr/bin/env bash
# The quiet standstills under a Run the watch holds itself (lib/pass.sh, highness#660): a round no worker takes, a worker
# lost twice, one that stopped with nothing said, a script's own word, and a watch that does not look any more.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"

# --- the watch itself
alone; look; check 'nothing stands, and it looks: no line' "$(count)" ''
s() { HI_NOW=$(($(date +%s) + $1)) count; }
check 'within three looks: no line' "$(s 1700)" ''
check 'longer: the line says so, with nothing else in it' "$(s 2700)" '📥 the watch is silent for 45 min'
has 'and so does the list' "$(HI_NOW=$(($(date +%s) + 90000)) box)" 'the watch is silent for 25 h'
: >"$T/down"; check 'asked of files alone' "$(s 2700)" '📥 the watch is silent for 45 min'; rm "$T/down"
rm "$S/rise-check"; check 'it never looked: said' "$(count)" '📥 the watch never looked'
on 'del(.crew.unattended)'; check 'off: no line, as before' "$(count)" ''

# --- a round for a worker that is gone: it stays due while the worker may come back, then it is an item
alone; look; R=$(prun); tkt W-1 "$R" open; echo '{"state":"open","ci":"success"}' >"$T/pr/W-1"; look
echo '{"state":"open","ci":"failure","head":"abcdef12"}' >"$T/pr/W-1"; jq -c '.liveness = "exited"' "$T/disp/ctx_W-1" >"$T/d"; mv "$T/d" "$T/disp/ctx_W-1"; look
check 'a round its worker did not take: no item yet' "$(stands)" ''
check 'it stays due' "$(ls "$W"/due/*.json | wc -l | tr -d ' ')" 1
HI_PASS_ROUND=0 look; has 'after an hour of it: an item' "$(stands)" 'W-1: CI failed'
check 'and no longer due' "$(ls "$W"/due/*.json 2>/dev/null | wc -l | tr -d ' ')" 0

# --- lost twice
alone; look; R=$(prun); tkt T-1 "$R" open; bash "$C" record T-1 "{\"resumed_at\":\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}"; lost T-1; look
has 'lost again soon after a resume: an item' "$(stands)" 'T-1: its worker was lost'
check 'and not resumed' "$(worked T-1)" 0
bash "$C" record T-1 '{"dispatch":"ctx_new"}'; bash "$C" stand-sweep; check 'a new worker: gone' "$(stands)" ''

# --- stopped with nothing said
alone; look; R=$(prun); tkt I-1 "$R" open; echo '{"state":"open","draft":true}' >"$T/pr/I-1"
idle() { jq -nc --arg e "$1" --arg w "$T/ws/I-1" '{hook_event_name: $e, session_id: "s1", cwd: $w}' | HI_AGENT_PID=$$ bash "$HERE/../lib/session-state.sh" hook; }
idle Stop; look; check 'just stopped: it may wait for a job of its own' "$(stands)" ''
mkdir -p "$T/state/crew/inbox/I-1"; echo '{"id":"q-1","kind":"question","ticket":"I-1","work":{"agent":true},"closed":{"at":"2026-01-01T00:00:00Z","how":"sent on","routed":"I-9"}}' >"$T/state/crew/inbox/I-1/q-1.json"
HI_IDLE_STUCK=0 look; check 'its question went to other work, and it waits for that: no item' "$(stands)" ''; sed -i.bak 's/"agent":true/"agent":false/' "$T/state/crew/inbox/I-1/q-1.json"
# From here it is at an issue nobody has, where it may wait for ever.
HI_IDLE_STUCK=0 look; has 'long idle, no report and no question: an item' "$(stands)" 'I-1: its worker ended its turn'; rm "$T/state/crew/inbox/I-1/"q-1.json*
idle UserPromptSubmit; bash "$C" stand-sweep; check 'at work again: gone' "$(stands)" ''
echo '{"state":"open","draft":false}' >"$T/pr/I-1"; look; idle Stop; HI_IDLE_STUCK=0 look; check 'its pull request is with people: no item' "$(stands)" ''
echo '{"state":"merged"}' >"$T/pr/I-1"; look; HI_IDLE_STUCK=0 look; has 'merged, and it never reported: an item' "$(stands)" 'I-1: its worker ended its turn'

tkt I-3 "$R" open; echo '{"state":"merged"}' >"$T/pr/I-3"; look
hook3() { jq -nc --arg w "$T/ws/I-3" '{hook_event_name: "Stop", session_id: "s3", cwd: $w}' | HI_AGENT_PID=$$ bash "$HERE/../lib/session-state.sh" hook; }
hook3; echo '{"state":"open","draft":false}' >"$T/pr/I-3b"; bash "$C" record I-3 '{"pr":"https://forge/pr/I-3b"}'
HI_IDLE_STUCK=0 look; check 'the merged one was replaced by one that is with people: no item' "$(stands | grep -c '^I-3')" 0

# --- a script's own word (the budget pass)
bash "$C" stand I-1 'told to continue, not seen to'; has 'kept as an item' "$(stands)" 'I-1: told to continue'
tkt I-2 run_a open; bash "$C" stand I-2 'x' && no 'a Run of a chat: refused' || ok 'a Run of a chat: refused, its caller sends its mail'

[ "$fail" = 0 ] && echo 'pass_still: all passed'
exit $fail
