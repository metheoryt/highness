# _slept.sh — sourced by slept_test.sh and slept_restart_test.sh, HERE set: a worker mid-work on ticket S-1, a
# fake Orca, and transcripts shaped like the ones Claude Code 2.1.347 (the sleep) and 2.1.358 (the restart) wrote.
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
# FAKE_HOLDER (the terminal that holds the Run; unset: Orca does not say; "no-run": it has no such Run)
# with FAKE_GONE (it is closed) or FAKE_MUTE (no answer about it),
# FAKE_MINE (the Run Orca says is the asking terminal's own),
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
  "orchestration run-current") [ -n "${FAKE_MINE:-}" ] && [ -n "${ORCA_TERMINAL_HANDLE:-}" ] || exit 1
    printf '{"ok":true,"result":{"runId":"%s"}}\n' "$FAKE_MINE" ;;
  "orchestration run-show") [ -n "${FAKE_HOLDER:-}" ] || exit 1
    [ "$FAKE_HOLDER" != no-run ] || { echo '{"ok":false,"error":{"code":"run_not_found"}}'; exit 1; }
    printf '{"ok":true,"result":{"run":{"coordinator_handle":"%s"}}}\n' "$FAKE_HOLDER" ;;
  "terminal show")
    [ "$4" != "${FAKE_MUTE:-}" ] || exit 1
    [ "$4" != "${FAKE_GONE:-}" ] || { echo '{"ok":true,"result":{"terminal":{"connected":false}}}'; exit 0; }
    printf '{"ok":true,"result":{"terminal":{"connected":true,"agentWait":%s}}}\n' "${FAKE_WAIT:-null}" ;;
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
msg() { # <id> <type> <thread> <payload> [<body>]
  jq -cn --arg i "$1" --arg t "$2" --arg th "$3" --arg p "$4" --arg b "${5:-Which?}" \
    '{id: $i, run_id: "run_s1", type: $t, thread_id: (if $th == "" then null else $th end), created_at: "2026-01-01T10:00:00Z", body: $b, payload: $p}'
}
Q=$(msg q1 question q1 '{"dispatchId":"ctx_1"}')
