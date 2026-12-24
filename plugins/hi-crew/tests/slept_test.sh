#!/usr/bin/env bash
# crew.sh watch: a worker whose turn ended on Claude Code's "Your computer went to sleep
# mid-response" error is told to continue, once per error, and its coordinator hears of it; no
# other idle worker is ever typed into (highness#348). Against a fake Orca and transcripts shaped
# like the ones Claude Code 2.1.347 wrote on macOS.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg"
export HI_WT_SH="$T/no-wt.sh" HI_CLAUDE_DIRS="$T/cfg"
unset ORCA_TERMINAL_HANDLE
# The watch's budget pass: its own account dir and a canned answer, never the caller's account.
export CLAUDE_CONFIG_DIR="$T/acct" HI_BUDGET_RESPONSE=fail HI_BUDGET_REFRESH=0; mkdir -p "$T/acct"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

WS="$T/ws/S-1"; mkdir -p "$WS" "$T/bin" "$T/root"; git -C "$T/root" init -q
TR="$T/cfg/projects/$(printf '%s' "$WS" | sed 's/[^A-Za-z0-9]/-/g')/sid1.jsonl"; mkdir -p "$(dirname "$TR")"
W="$HIGHNESS_STATE/crew/watch"
export SENT="$T/sent" FAKE_WS="$WS" FAKE_TR="$TR"

# What a fake Orca answers: FAKE_STATE (the Dispatch's state; "down": no answer), FAKE_INBOX (its
# messages; "down": no answer), FAKE_WAIT (the pane's agentWait) with FAKE_PS (its programStatus),
# FAKE_REFUSE (the code a send to the worker is refused with; "gone-on": refused as busy, the
# worker having just gone on by itself).
cat >"$T/bin/orca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "orchestration worker-list")
    printf '{"ok":true,"result":{"workers":[{"dispatchId":"ctx_1","liveness":"live","workspace":"repo::%s"}]}}\n' "$FAKE_WS" ;;
  "orchestration worker-show")
    [ "${FAKE_STATE:-}" != down ] || exit 1
    s=${FAKE_STATE:-ready}; g=input_accepted; [ "$s" = succeeded ] && g=settled
    printf '{"ok":true,"result":{"dispatchId":"%s","state":"%s","stage":"%s","terminal":"term_w"}}\n' "$4" "$s" "$g" ;;
  "orchestration inbox")
    [ "${FAKE_INBOX:-}" != down ] || { echo '{"ok":false}'; exit 1; }
    printf '{"ok":true,"result":{"messages":[%s]}}\n' "${FAKE_INBOX:-}" ;;
  "terminal show") printf '{"ok":true,"result":{"terminal":{"connected":true,"agentWait":%s}}}\n' "${FAKE_WAIT:-null}" ;;
  "terminal read") printf '{"ok":true,"result":{"terminal":{"source":"screen","tail":%s}}}\n' "${FAKE_SCREEN:-[]}" ;;
  "worktree ps") printf '{"ok":true,"result":{"worktrees":[{"path":"%s","agents":[{"address":"term_w","programStatus":{"state":"%s"}}]}]}}\n' "$FAKE_WS" "${FAKE_PS:-idle}" ;;
  "orchestration send")
    case "$*" in *'--to dispatch:'*)
      if [ "${FAKE_REFUSE:-}" = gone-on ]; then
        echo '{"type":"user","isSidechain":false,"uuid":"u-on","message":{"role":"user","content":"<task-notification>"}}' >>"$FAKE_TR"
        FAKE_REFUSE=recipient_busy
      fi
      if [ -n "${FAKE_REFUSE:-}" ]; then
        printf '{"ok":false,"error":{"code":"%s","message":"refused"}}\n' "$FAKE_REFUSE"; exit 1
      fi ;;
    esac
    printf '%s\n' "$*" >>"$SENT"; echo '{"ok":true}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$T/bin/orca"; export ORCA_CLI_COMMAND="$T/bin/orca"

SLEPT='API Error: Your computer went to sleep mid-response. The response above may be incomplete.'
start() { # a worker mid-work, a fresh watch
  rm -rf "$W"; : >"$SENT"
  printf '%s\n' '{"type":"user","isSidechain":false,"uuid":"u0","message":{"role":"user","content":"send --dispatch-id ctx_1 --outcome succeeded"}}' \
    '{"type":"assistant","isSidechain":false,"uuid":"a0","message":{"model":"claude-opus-5-5","role":"assistant","content":[{"type":"text","text":"Half a"}]}}' >"$TR"
}
err() { # <uuid> [<text>] [<sidechain>]
  jq -cn --arg u "$1" --arg t "${2:-$SLEPT}" --argjson s "${3:-false}" '{type: "assistant", isSidechain: $s, uuid: $u,
    message: {model: "<synthetic>", role: "assistant", content: [{type: "text", text: $t}]},
    apiError: "computer_slept", error: "server_error", isApiErrorMessage: true}' >>"$TR"
}
after() { # what follows the error while the session sits idle
  printf '%s\n' '{"type":"attachment","isSidechain":false,"uuid":"x1"}' '{"type":"system","subtype":"turn_duration","isSidechain":false,"uuid":"x2"}' \
    '{"type":"last-prompt"}' '{"type":"system","subtype":"away_summary","isSidechain":false,"uuid":"x3","content":"Waiting."}' >>"$TR"
}
watch() { bash "$C" watch; }
told() { grep -c -- '--to dispatch:ctx_1' "$SENT"; }     # sends to the worker
events() { cut -f2,5,6 "$W/events" 2>/dev/null; }         # what the coordinator heard
quiet() { check "$1" "$(told)|$(events)" '0|'; }

ORCA_TERMINAL_HANDLE=term_coord FAKE_WS=x bash "$C" run run_s1
bash "$C" record S-1 "{\"run\":\"run_s1\",\"root\":\"$T/root\",\"workspace\":\"repo::$WS\",\"dispatch\":\"ctx_1\"}"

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

msg() { # <id> <type> <thread> <payload> [<body>]
  jq -cn --arg i "$1" --arg t "$2" --arg th "$3" --arg p "$4" --arg b "${5:-Which?}" \
    '{id: $i, run_id: "run_s1", type: $t, thread_id: (if $th == "" then null else $th end), created_at: "2026-01-01T10:00:00Z", body: $b, payload: $p}'
}
Q=$(msg q1 question q1 '{"dispatchId":"ctx_1"}')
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

# --- a look cut off after its claim: it may have typed, so the coordinator looks; an older copy's claim was told
start; err e1; mkdir -p "$W/S-1.slept/e1"; : >"$W/S-1.slept/e1/claimed"; watch; watch
check 'a claim no one was told of: told once, never typed again' "$(told)|$(events | grep -c 'was itself cut off')" '0|1'

# --- close takes the notes
bash "$C" close S-1 2>/dev/null
check 'close removes the notes' "$(ls "$W" | grep -c slept)" 0
[ "$fail" = 0 ] && echo 'slept: all passed'
exit $fail
