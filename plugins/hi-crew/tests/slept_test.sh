#!/usr/bin/env bash
# crew.sh watch: a worker whose turn ended on Claude Code's "Your computer went to sleep
# mid-response" error is told to continue, once per error, and its coordinator hears of it; no
# other idle worker is ever typed into (highness#348).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_slept.sh"
export FAKE_HOLDER=term_coord

# --- told once, the coordinator too
start; err e1; after; watch
check 'the worker is told to continue' "$(told)" 1
case "$(grep -- '--to dispatch' "$SENT")" in *'--from term_coord --type status --delivery immediate'*[Cc]ontinue*) ok 'from the coordinator, only while idle' ;; *) no "the send: $(cat "$SENT")" ;; esac
check 'the coordinator is told it was' "$(events)" "$(printf "S-1\tcut off by the computer's sleep: the watch told it to continue\tcoordinator")"
check 'the coordinator is woken once' "$(grep -c -- '--to run:run_s1' "$SENT")" 1
watch; check 'the same error: never twice' "$(told)|$(events | grep -c .)" '1|1'
err e2; watch; check 'a later sleep counts again' "$(told)" 2

# --- two passes at once: the watch's own lock is one guard, the claim is the other
start; err e1
( W2="$W"; mkdir -p "$W2/S-1.slept/e1" ); watch
quiet 'an error another pass claimed is left to it'

# --- never anyone else
start; watch; quiet 'an ordinary end of turn'
start; err e1 'API Error: Connection lost mid-response. The response above may be incomplete.'; watch; quiet 'another API error'
start; err e1 "I saw: $SLEPT"; watch; quiet 'the text inside other text'
start; jq -cn --arg t "$SLEPT" '{type:"assistant",isSidechain:false,uuid:"q1",message:{model:"claude-opus-5-5",content:[{type:"text",text:$t}]}}' >>"$TR"
watch; quiet 'a worker quoting the error'
start; err e1 "$SLEPT" true; watch; quiet "a subagent's error"
start; err e1; echo '{"type":"user","isSidechain":false,"uuid":"u1","message":{"role":"user","content":"<task-notification>"}}' >>"$TR"
watch; quiet 'a worker that went on by itself'
start; err e1; FAKE_STATE=succeeded watch; quiet 'a settled Dispatch'
start; err e1; FAKE_STATE=down watch; quiet 'a Dispatch Orca does not answer about'

start; err e1; FAKE_INBOX=$Q watch; quiet 'an open ask'
start; err e1; mkdir -p "$HIGHNESS_STATE/crew/inbox/S-1"; echo '{"id":"o-q1","ask":"q1","kind":"question","closed":{"how":"in its session"}}' >"$HIGHNESS_STATE/crew/inbox/S-1/o-q1.json"
FAKE_INBOX=$Q watch; check 'one settled in the inbox is no wait' "$(told)" 1; rm -r "$HIGHNESS_STATE/crew/inbox"
start; err e1
FAKE_INBOX="$Q,$(msg n1 status q1 '' 'Decide it yourself and say what you chose when you report.')" watch; quiet "an ask Orca released without the person's answer"
FAKE_INBOX="$Q,$(msg r1 status q1 '' yes)" watch; check 'an answered ask is no wait' "$(told)" 1
start; err e1; FAKE_INBOX=$(msg g1 decision_gate g1 '{"dispatchId":"ctx_1"}') watch; quiet 'an open decision gate'
start; err e1; FAKE_INBOX=$(msg b1 escalation '' '{"dispatchId":"ctx_1"}') watch; quiet "the worker's own unanswered escalation"
start; err e1; FAKE_INBOX=down watch; quiet 'an inbox that cannot be read'
start; err e1; FAKE_INBOX=$(msg s1 escalation '' '{"dispatchId":"ctx_1","stopReason":"finished"}') watch
check "Orca's own \"stopped without reporting\" is no wait" "$(told)" 1
start; err e1; FAKE_INBOX=$(msg q2 question q2 '{"dispatchId":"ctx_other"}') watch; check "another worker's ask is no wait" "$(told)" 1

start; err e1; FAKE_WAIT='{"kind":"permission"}' FAKE_PS=blocked watch; quiet 'a dialog only Orca sees (no hi-crew hooks there)'
start; err e1; FAKE_SCREEN='["This session belongs to another account","❯ 1. Exit Claude Code","  3. Copy to b@example.com and continue","Enter to confirm · Esc to exit"]' watch; quiet 'the account question, which Orca does not report'
start; err e1; FAKE_WAIT='{"kind":"permission"}' FAKE_PS=idle watch; check 'an agentWait left by Esc is no dialog' "$(told)" 1
start; err e1; sleep 600 & AG=$!
printf '{"session_id":"sid1","transcript_path":"%s","cwd":"%s","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}' "$TR" "$WS" \
  | HI_AGENT_PID=$AG bash "$HERE/../lib/session-state.sh" hook
watch; check 'a question form the hooks saw' "$(told)" 0
kill "$AG" 2>/dev/null; wait "$AG" 2>/dev/null; rm -rf "$HIGHNESS_STATE/sessions"
mkdir -p "$HIGHNESS_STATE/held"; start; err e1
jq -cn --arg w "$WS" '{workspace: $w, session: "sid1", config_dir: "/x", since: "now", via: "job"}' >"$HIGHNESS_STATE/held/1.json"
watch; quiet 'a worker the budget hold paused'
rm -f "$HIGHNESS_STATE/held/1.json"; watch; check 'and once the hold is gone, it is told' "$(told)" 1

# --- a send that fails: the coordinator hears that instead, once
start; err e1; FAKE_REFUSE=recipient_held watch; watch
check 'a refused send: the coordinator is told, once' "$(told)|$(events)" \
  "$(printf "0|S-1\tcut off by the computer's sleep, and the watch could not tell it to continue (recipient_held): tell it yourself\tcoordinator")"
start; err e1; FAKE_REFUSE=gone-on watch; quiet 'refused as busy because it had just gone on: nothing to tell'
start; err e1; FAKE_REFUSE=recipient_busy watch; quiet 'busy: the next pass looks again'
watch; check 'and tells it when it is idle' "$(told)" 1
start; err e1; FAKE_REFUSE=recipient_busy watch; FAKE_REFUSE=recipient_busy watch; watch
check 'busy on two passes with the error still last: the coordinator is told' "$(told)|$(events | grep -c 'could not tell it')" '0|1'

# --- a restart between the sleep and this look (highness#688): the Run is on a dead terminal until another holds it
start; err e1; FAKE_HOLDER=term_old FAKE_GONE=term_old watch; quiet 'the Run on a terminal a restart closed: not yet'
FAKE_HOLDER='' watch; quiet 'nor while Orca does not say who holds it'
check 'and nothing is used up' "$(ls "$W/S-1.slept" 2>/dev/null)" ''
FAKE_HOLDER=term_new watch; FAKE_HOLDER=term_new watch
check 'once another holds it: told once, from that one' "$(told)|$(grep -c -- '--from term_new --type status --delivery immediate' "$SENT")" '1|1'
H="$HIGHNESS_STATE/crew/handles/run_s1"; mv "$H" "$H-other"   # the one of another Run, which mail is sent from
start; err e1; FAKE_HOLDER='' watch; FAKE_HOLDER='' watch
check 'a coordinator with no terminal: told once that it could not be' "$(told)|$(events)" \
  "$(printf "0|S-1\tcut off by the computer's sleep, and the watch could not tell it to continue (no coordinator terminal): tell it yourself\tcoordinator")"
start; err e1; FAKE_HOLDER=term_new FAKE_MUTE=term_new watch; quiet 'no answer about the terminal that holds it: not yet, though none is kept'
FAKE_HOLDER=term_new watch; check '...and told from it at the next look' "$(told)" 1
mv "$H-other" "$H"
none() { check "$1" "$(told)|$(events | grep -c '(no coordinator terminal)')" '0|1'; }
start; err e1; FAKE_HOLDER=no-run watch; none 'a Run Orca no longer has: the coordinator hears it, nothing to wait for'
bash "$C" record S-1 '{"run":null}'; start; err e1; FAKE_HOLDER='' watch; none 'a ticket with no Run: the same'
bash "$C" record S-1 '{"run":"run_s1"}'
# In an Orca tab the command is `orca`; asking as everyone must not turn it into the one used outside.
mkdir "$T/path"; ln -s "$T/bin/orca" "$T/path/orca"; printf '#!/bin/sh\nexit 1\n' >"$T/path/orca-ide"; chmod +x "$T/path/orca-ide"
start; err e1; (unset ORCA_CLI_COMMAND; PATH="$T/path:$PATH" ORCA_TERMINAL_HANDLE=term_coord watch); check 'the watch run in an Orca tab: told' "$(told)" 1

# --- a look cut off after its claim: it may have typed, so the coordinator looks; an older copy's claim was told
start; err e1; mkdir -p "$W/S-1.slept/e1"; : >"$W/S-1.slept/e1/claimed"; watch; watch
check 'a claim no one was told of: told once, never typed again' "$(told)|$(events | grep -c 'was itself cut off')" '0|1'

# --- close takes the notes
bash "$C" close S-1 2>/dev/null
check 'close removes the notes' "$(ls "$W" | grep -c slept)" 0
[ "$fail" = 0 ] && echo 'slept: all passed'
exit $fail
