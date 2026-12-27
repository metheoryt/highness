# _lost.sh — the shared start of lost_test.sh and lost_not_test.sh (lib/lost.sh, highness#543): a fake
# Orca answering as 1.4.318 did for lost workers.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"
export HI_LOST_FOREGROUND=1 HI_LOST_SETTLE=0 HI_LOST_TAKEN=0 HI_CLAUDE_DIRS="$T/acct" HI_WORKER_TTL=0
unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
WS="$T/ws/AB-1"; mkdir -p "$WS"
export FAKE_WS="$WS" FAKE_T="$T"

# FAKE_STATE, FAKE_STAGE, FAKE_ERR: the lost Dispatch as worker-show has it; FAKE_MSGS: the inbox;
# FAKE_BOUND: the terminal that holds the Run ("": none); FAKE_AGENT: an agent runs in the workspace;
# FAKE_FAIL: worker-start refuses; FAKE_RSTATE: its receipt's state;
# FAKE_NSTAGE: the new worker's stage; FAKE_NOSAY: worker-start's answer is lost.
cat >"$T/bin/fakeorca" <<'FAKE'
#!/bin/sh
new=''; [ ! -s "$FAKE_LOG" ] || new="ctx_new$(wc -l <"$FAKE_LOG" | tr -d ' ')"
row() { # <dispatch>
  if [ "$1" = "$new" ] && [ -z "${FAKE_NEW_LOST:-}" ]; then printf '{"dispatchId":"%s","state":"ready","stage":"%s","liveness":"live","workspace":"r::%s"}' "$1" "${FAKE_NSTAGE:-input_accepted}" "$FAKE_WS"
  else jq -nc --arg d "$1" --arg w "$FAKE_WS" --arg s "${FAKE_STATE:-failed}" --arg g "${FAKE_STAGE:-process_exited}" \
    --arg e "${FAKE_ERR:-Agent process lost; its terminal host or session is gone}" \
    '{dispatchId: $d, state: $s, stage: $g, liveness: "unverifiable", workspace: "r::\($w)", attention: ["failure", "unverifiable"], lastError: $e}'; fi; }
case "$1 $2" in
  "orchestration worker-start")
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"code":"repo_not_found","message":"no such workspace"}}'; exit 1; }
    printf '%s\n' "$*" >>"$FAKE_LOG"
    [ -z "${FAKE_PAUSES:-}" ] || jq -cn --arg w "$FAKE_WS" '{workspace: $w, session: "s2", key: "AB-1", via: "crew"}' >"$FAKE_PAUSES"   # the budget hook, at once
    [ -z "${FAKE_NOSAY:-}" ] || { echo '{"ok":false,"error":{"code":"runtime_timeout","message":"timed out"}}'; exit 1; }
    printf '{"ok":true,"result":{"dispatchId":"ctx_new%s","taskId":"task_n","runId":"run_aaa111","state":"%s"}}\n' "$(wc -l <"$FAKE_LOG" | tr -d ' ')" "${FAKE_RSTATE:-ready}" ;;
  "orchestration worker-list") printf '{"ok":true,"result":{"workers":[%s]}}\n' "$(row "${new:-ctx_old}")" ;;
  "orchestration worker-show") printf '{"ok":true,"result":%s}\n' "$(row "$4")" ;;
  "orchestration inbox") [ "${FAKE_MSGS:-}" != down ] || exit 1
    printf '{"ok":true,"result":{"messages":[%s]}}\n' "${FAKE_MSGS:-}" ;;
  "orchestration run-current") [ -n "${FAKE_BOUND-term_1}" ] || { echo '{"ok":false,"error":{"code":"stable_pane_required"}}'; exit 1; }
    echo '{"ok":true,"result":{"runId":"run_aaa111"}}' ;;
  "orchestration run-show") echo '{"ok":true,"result":{"run":{"coordinator_handle":"term_1"}}}' ;;
  "orchestration run-use") echo x >>"$FAKE_T/bound"; echo '{"ok":true}' ;;
  "orchestration send") printf '%s\n' "$*" >>"$FAKE_LOG.send"; echo '{"ok":true}' ;;
  "terminal show") echo '{"ok":true,"result":{"terminal":{"connected":true,"title":"coordinator"}}}' ;;
  "terminal list") if [ -n "${FAKE_AGENT:-}" ]; then
      printf '{"ok":true,"result":{"terminals":[{"handle":"t_x","worktreePath":"%s","connected":true,"writable":true,"agentIdentity":"claude"}]}}\n' "$FAKE_WS"
    else echo '{"ok":true,"result":{"terminals":[]}}'; fi ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  "account list") echo '{"ok":true,"result":{"activeAccountId":null,"accounts":[]}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
FAKE
W="$S/watch"
lose() { # a ticket whose worker ctx_old was lost, a fresh state; [<more facts>]
  reset; rm -rf "$T/bound" "$T/state/held"; mkdir -p "$S/specs"; echo 'THE SPEC' >"$S/specs/AB-1.md"; live 20 20
  jq -n --arg c "cat '$T/prstate'" '{crew: {pr_state: $c}}' >"$HIGHNESS_CONFIG"; echo '{"state":"open"}' >"$T/prstate"
  bash "$C" record AB-1 "$(jq -nc --arg ws "$WS" --arg root "$T/root" --argjson x "${1:-"{}"}" '{title: "First", workspace: $ws, run: "run_aaa111",
    dispatch: "ctx_old", task: "task_old", agent: "claude", model: "opus", root: $root, pr: "https://forge/pr/1"} + $x')"
}
run() { bash "$C" resume-lost; }
told() { cut -f5 "$W/events" 2>/dev/null; }
state() { echo "$(starts)|$(told | grep -c .)"; }
idle() { check "$1" "$(state)" '0|0'; }          # nothing started, no one told
later() { run; check "$1, and once that is over it is resumed" "$(starts)" 1; }
two() { run; run; }
