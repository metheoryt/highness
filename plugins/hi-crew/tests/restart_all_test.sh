#!/usr/bin/env bash
# Every session of a Run dies at once (highness#566): each ticket goes on, or is named to the person's
# coordinator with what is left; no answer is lost and no step is done twice (lib/lost.sh, lib/restored.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_restart.sh"

# --- all of it at once, and the coordinator's tab comes back under a new handle
world
for k in 1 2 3 4 5; do tkt "K-$k" run_a open; done; look
echo '{"state":"merged"}' >"$T/pr/K-2"; echo '{"state":"closed"}' >"$T/pr/K-4"
msg q3 question run_a ctx_K-3 'Which way?'
msg q5 question run_a ctx_K-5 'Red or blue?'
mkdir -p "$S/answers"; echo '{"id":"a5","ask":"q5","status":"kept","asked_by":"ctx_K-5","at":"2026-01-01T11:00:00Z","question":"Red or blue?","ask_body":"Red or blue?","body":"RED IT IS"}' >"$S/answers/K-5.jsonl"
for k in 1 2 3 4 5; do lost "K-$k"; done; rm "$T/live/term_a"
look; look; check 'while no session holds the Run nothing starts' "$(starts)" 0
: >"$T/live/term_a2"; printf term_a >"$T/was/term_a2"
printf '%s\n' '{"type":"user","uuid":"u1","message":{"role":"user","content":"Tell K-3: left"}}' \
  '{"type":"assistant","uuid":"u2","message":{"model":"m","stop_reason":"tool_use","content":[]}}' >"$T/tr.jsonl"
jq -cn --arg c "$T/root" --arg t "$T/tr.jsonl" '{source: "resume", cwd: $c, transcript_path: $t}' | ORCA_TERMINAL_HANDLE=term_a2 bash "$C" restored
look; look; look; look
check 'the Run is the restored session'"'"'s' "$(cat "$T/bound/run_a")" term_a2
check 'it is woken once for its cut-off turn' "$(sent run:run_a | grep -c 'Your last turn was cut off')" 1
check 'each worker that can go on does, once' "$(worked K-1) $(worked K-2) $(worked K-5)" '1 1 1'
check 'the one with a question is named, once' "$(worked K-3) $(told | grep -c 'K-3.*Which way?')" '0 1'
check 'the closed PR is named, once' "$(worked K-4) $(told | grep -c 'K-4.*closed')" '0 1'
check 'the kept answer reaches its new worker, once' "$(jq -r 'select(.to | startswith("dispatch:")) | .body' "$T/sent" | grep -c 'RED IT IS')" 1

[ "$fail" = 0 ] && echo 'restart_all: all passed'
exit $fail
