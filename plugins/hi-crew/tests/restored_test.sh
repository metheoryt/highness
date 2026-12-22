#!/usr/bin/env bash
# crew.sh restored (lib/restored.sh, highness#566): the coordinator's session came back after its process
# died. Its Run is bound to the terminal it has now, and it is woken only for what it left unfinished.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_restart.sh"
TR="$T/tr.jsonl"

# Transcript lines, with the shape Claude Code 2.1.356 writes.
said() { jq -cn --arg u "$1" --arg t "$2" '{type: "user", uuid: $u, origin: {kind: "human"}, message: {role: "user", content: $t}}'; }
tool() { jq -cn --arg u "$1" '{type: "assistant", uuid: $u, message: {model: "claude", stop_reason: "tool_use", content: [{type: "tool_use", name: "Bash"}]}}'; }
ended() { jq -cn --arg u "$1" '{type: "assistant", uuid: $u, message: {model: "claude", stop_reason: "end_turn", content: [{type: "text", text: "Done."}]}}'; }
synthetic() { jq -cn --arg u "$1" '{type: "assistant", uuid: $u, message: {model: "<synthetic>", stop_reason: "stop_sequence", content: [{type: "text", text: "No response requested."}]}}'; }
queued() { jq -cn --arg a "$1" --arg t "$2" '{type: "queue-operation", operation: "enqueue", timestamp: $a, content: $t}'; }
removed() { jq -cn --arg t "$1" '{type: "queue-operation", operation: "remove", content: $t}'; }

died() { # a world where run_a's coordinator died and its tab came back as term_a2; the transcript on stdin
  cat >"$TR"; world; tkt A-1 run_a open; rm "$T/live/term_a"; : >"$T/live/term_a2"; printf term_a >"$T/was/term_a2"
}
back() { # the hook of the restored session
  jq -cn --arg c "${1:-$T/root}" --arg t "$TR" '{hook_event_name: "SessionStart", source: "resume", cwd: $c, transcript_path: $t}' \
    | ORCA_TERMINAL_HANDLE=term_a2 bash "$C" restored
}
woken() { sent_n run:run_a; }

ctx() { printf '%s' "$1" | jq -r '.hookSpecificOutput | select(.hookEventName == "SessionStart") | .additionalContext' 2>/dev/null; }

{ said u1 'Start it, run_a'; ended u2; } | died; out=$(back); rc=$?
check 'nothing unfinished: the hook says nothing and never fails' "$rc|$out" '0|'
check 'an idle session: its Run follows it to the new terminal' "$(cat "$T/bound/run_a") $(cat "$S/handles/run_a")" 'term_a2 term_a2'
check 'and no turn is spent' "$(woken)" 0

{ said u1 'Start it'; tool u2; } | died; back
check 'a cut-off turn: woken once' "$(woken)" 1
has 'to check before it repeats' "$(sent run:run_a)" 'check what it already did'
back; check 'killed again before that turn ran: woken again' "$(woken)" 2
{ said u5 'You have 1 orchestration message.'; tool u6; ended u7; } >>"$TR"; back; check 'once a turn has finished: not again' "$(woken)" 2
{ said u1 'Start it'; tool u2; synthetic u3; } | died; back; check "Claude Code's own placeholder does not finish a turn" "$(woken)" 1
{ said u1 'Start it'; tool u2; said u3 '[Request interrupted by user]'; } | died; back; check 'a turn the person stopped is finished' "$(woken)" 0
{ said u1 'And now?'; } | died; back; check 'a message with no answer yet is a cut-off turn' "$(woken)" 1

Q1=2026-01-01T10:00:00.000Z
{ said u1 'Go, run_a'; queued $Q1 'Option B
for K-1'; ended u2; } | died; X=$(ctx "$(back)")
has 'the session has it in its own context too' "$X" '> Option B
> for K-1'
jq -cn --arg x "$X" '{type: "attachment", attachment: {type: "hook_additional_context", content: [$x]}}' >>"$TR"
back >/dev/null; check 'which alone does not count as read: woken again' "$(woken)" 2; : >"$T/sent"; back >/dev/null
check 'a message the person queued: woken' "$(woken)" 1
has 'with their words, all lines' "$(sent run:run_a)" "[queued $Q1]
> Option B
> for K-1"
has 'and where the session can check them' "$(sent run:run_a)" "$TR"
has 'a copy is no yes' "$(sent run:run_a)" 'ask whether it stands'
hasnt 'and nothing said of a cut-off turn' "$(sent run:run_a)" 'was cut off'
sent run:run_a | jq -Rsc '{type: "user", uuid: "u9", message: {content: [{type: "tool_result", content: .}]}}' >>"$TR"; ended u10 >>"$TR"
back; check 'once its turn has read it, a later restart does not bring it back' "$(woken)" 1
{ queued $Q1 'Option B'; removed 'Option B'; ended u2; } | died; back; check 'a message that had reached the session' "$(woken)" 0
{ queued $Q1 'Option B'; said u2 'Option B'; ended u3; } | died; back; check 'one that became a turn' "$(woken)" 0
{ queued $Q1 'You have 1 orchestration message. Run `x`'; queued $Q1 '<task-notification> done'; ended u2; } | died; back
check "a program's messages are not the person's" "$(woken)" 0

{ said u1 'Go'; tool u2; } | died; printf term_b >"$T/bound/run_a"; echo term_a2 >"$T/was/x"
printf term_b >"$T/was/term_a2"; back
check 'another live session holds the Run: not taken, not woken' "$(cat "$T/bound/run_a")|$(woken)|$(cat "$T/binds" 2>/dev/null)" 'term_b|0|'
{ said u1 'Go'; tool u2; } | died; rm "$T/was/term_a2"; back
check 'a session that coordinates nothing: nothing' "$(woken)|$(cat "$T/binds" 2>/dev/null)" '0|'
{ said u1 'Go'; tool u2; } | died; X=$(ctx "$(back "$T/ws/A-1")")
check "a worker's workspace: not bound, not woken" "$(woken)|$(cat "$T/binds" 2>/dev/null)" '0|'
has 'but it has what it left unfinished in its context' "$X" 'last turn was cut off'
{ said u1 'Go'; tool u2; } | died; check 'a session that names no Run of ours hears nothing of it' "$(back)" ''
{ said u1 'Go run_a'; queued $Q1 "$(awk 'BEGIN { for (i = 0; i < 900; i++) print "a line of a long paste" }')"; } | died; X=$(ctx "$(back)")
[ "${#X}" -lt 9500 ] && [ "${#X}" -gt 1000 ] && ok 'a long one is cut to what a hook may add' || no "a long one is cut to what a hook may add: ${#X}"
{ said u1 'Go'; tool u2; } | died; : >"$T/down"; back; check 'Orca never answers: it gives up' "$(woken)" 0
rm "$T/down"; : >"$T/down"; (sleep 3; rm -f "$T/down") & HI_RESTORED_TRIES=30 HI_RESTORED_WAIT=1 back; wait
check 'Orca answers late: it waits for it' "$(cat "$T/bound/run_a")|$(woken)" 'term_a2|1'
echo 'not json' | died; back; check 'a transcript that cannot be read: still bound' "$(cat "$T/bound/run_a")|$(woken)" 'term_a2|0'
{ said u1 'Go'; tool u2; } | died
env -u HI_RESTORED_FOREGROUND bash -c "$(declare -f back); T='$T' TR='$TR' C='$C'; back"
i=0; until [ "$(woken)" = 1 ] || [ $i -ge 60 ]; do sleep 1; i=$((i + 1)); done
check 'detached, as the hook runs it' "$(cat "$T/bound/run_a")|$(woken)" 'term_a2|1'
check 'nothing is left behind' "$(ls "$W" | grep -c '^restored')" 0
if jq -e '.hooks.SessionStart[] | select(.matcher == "resume") | .hooks[] | select(.command | test("crew.sh\\\" restored"))' "$HERE/../hooks/hooks.json" >/dev/null; then ok 'hooks: SessionStart(resume) runs it'; else no 'hooks: SessionStart(resume) runs it'; fi

[ "$fail" = 0 ] && echo 'restored: all passed'
exit $fail
