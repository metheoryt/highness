# _start.sh — the shared start of start_test.sh and start_watch_test.sh (lib/start.sh, highness#541): a
# fake Orca that keeps its Tasks, one GitHub issue, and ways to kill a start at each step.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

git -C "$T/root" remote add origin https://github.com/acme/widgets.git
# Orca as measured on 1.4.318: task-list --full has each Task's title, dispatch and created_at (UTC,
# with a space), and a Run it does not know lists nothing. FAKE_KILL=before|after: the start's own
# process dies around the call. FAKE_KILL=failed: it dies, and Orca settles the start as failed with no
# worker made: the Task loses its dispatch_id, and worker-list has the Dispatch ($T/workers). FAKE_SAY: worker-start's answer, once the worker is made. FAKE_DOWN: silent.
# FAKE_KILL=unmade|made|setup: everything the start runs dies as Orca is asked for its branch's workspace,
# once Orca made it and before the answer, or in the wait for its setup (FAKE_SETUP: how long that runs).
# FAKE_CREATE: what Orca answers then, the workspace made. Orca suffixes a branch name that is taken.
# FAKE_AT="<call>": $T/at runs once, as Orca is asked that: what another process does meanwhile. FAKE_SHOW_DOWN:
# worker-show is silent.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
die9() { kill -9 "$(jq -r .starting.pid "$HIGHNESS_STATE/register/$FAKE_KEY.json")"; exit 1; }
dieall() { pkill -9 -f "workspace --repo path:$FAKE_T/root"; die9; }
opt() { o=$1; shift; while [ $# -gt 0 ]; do [ "$1" != "$o" ] || { printf '%s' "$2"; return; }; shift; done; }
# settled <n> <run> <title> <workspace> [<stage>] [<terminal>] [<state>]: a Task Orca is done with, and its Dispatch.
settled() {
  jq -nc --arg n "$1" --arg r "$2" --arg t "$3" '{id: "task_\($n)", run: $r, task_title: $t, status: "failed", dispatch_id: null,
    created_at: (now | strftime("%Y-%m-%d %H:%M:%S"))}' >>"$FAKE_TASKS"
  jq -nc --arg n "$1" --arg r "$2" --arg w "repo1::$4" --arg g "${5:-worktree_create}" --arg h "${6:-}" --arg s "${7:-failed}" '{run: $r, dispatchId: "ctx_new\($n)",
    taskId: "task_\($n)", state: $s, stage: $g, liveness: "unverifiable", workspace: $w} + (if $h != "" then {terminal: $h} else {} end)' >>"$FAKE_T/workers"
}
[ "$1 $2" != "${FAKE_AT:-}" ] || [ ! -f "$FAKE_T/at" ] || { mv "$FAKE_T/at" "$FAKE_T/at.ran"; sh "$FAKE_T/at.ran"; }
case "$1 $2" in
  fake\ settled) shift 2; settled "$@" ;;
  "orchestration worker-start")
    [ "${FAKE_KILL:-}" != before ] || die9
    printf '%s\n' "$*" >>"$FAKE_LOG"; cat "$(opt --spec-file "$@")" >"$FAKE_T/sent" 2>/dev/null
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"code":"repo_not_found","message":"repo_not_found","data":{"orchestrationRequestId":"r-1"}}}'; exit 1; }
    [ -z "${FAKE_LOST:-}" ] || { echo '{"ok":false,"error":{"code":"runtime_timeout","message":"timed out"}}'; exit 1; }
    n=$(wc -l <"$FAKE_LOG" | tr -d ' '); w=$(opt --worktree "$@")
    case "$w" in path:*) w=${w#path:} ;; *) w="$FAKE_WS/w$n"
      git -C "$FAKE_T/root" worktree add -q -b "w$n" "$w" "$(opt --base-branch "$@")" 2>/dev/null || mkdir -p "$w" ;; esac
    if [ "${FAKE_KILL:-}" = failed ]; then settled "$n" "$(opt --run "$@")" "$(opt --task-title "$@")" "$w"; die9; fi
    jq -nc --arg n "$n" --arg r "$(opt --run "$@")" --arg t "$(opt --task-title "$@")" --arg w "repo1::$w" \
      '{id: "task_\($n)", run: $r, task_title: $t, dispatch_id: "ctx_new\($n)", ws: $w, created_at: (now | strftime("%Y-%m-%d %H:%M:%S"))}' >>"$FAKE_TASKS"
    [ "${FAKE_KILL:-}" != after ] || die9
    sleep "${FAKE_SLOW:-0}"
    [ -z "${FAKE_SAY:-}" ] || { printf '%s\n' "$FAKE_SAY"; exit 1; }
    printf '{"ok":true,"result":{"dispatchId":"ctx_new%s","taskId":"task_%s","runId":"run_aaa111","state":"ready","workspace":"repo1::%s"}}\n' "$n" "$n" "$w" ;;
  "orchestration task-list") [ -z "${FAKE_HANG:-}" ] || { sleep 300; : >"$FAKE_T/gave-up"; }
    [ -z "${FAKE_DOWN:-}" ] || exit 1
    jq -sc --arg r "$(opt --run "$@")" '{ok: true, result: {tasks: map(select(.run == $r))}}' "$FAKE_TASKS" ;;
  # Newest first, a page of FAKE_PAGE rows, as Orca pages them.
  "orchestration worker-list") [ -z "${FAKE_LIST_DOWN:-}" ] || exit 1
    jq -sc --arg r "$(opt --run "$@")" --argjson at "$(opt --cursor "$@" | grep . || echo 0)" --argjson n "${FAKE_PAGE:-100}" '
      map(select(.run == $r) | del(.run, .stage)) | reverse | {ok: true, result: {workers: .[$at:$at + $n], nextCursor: (if length > $at + $n then "\($at + $n)" else null end)}}' "$FAKE_T/workers" ;;
  "orchestration worker-read") [ -z "${FAKE_READ_DOWN:-}" ] || exit 1
    echo '{"ok":false,"error":{"code":"worker_never_started","message":"never started"}}'; exit 1 ;;
  "terminal list") [ -z "${FAKE_AGENT:-}" ] || { printf '{"ok":true,"result":{"terminals":[{"handle":"t_x","worktreePath":"%s","connected":true,"writable":true,"agentIdentity":"claude"}]}}\n' "$FAKE_AGENT"; exit; }
    echo '{"ok":true,"result":{"terminals":[]}}' ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  "worktree create") printf '%s\n' "$*" >>"$FAKE_LOG.create"
    [ "${FAKE_KILL:-}" != unmade ] || dieall
    w="$FAKE_WS/c$(wc -l <"$FAKE_LOG.create" | tr -d ' ')"; b=$(opt --branch "$@"); i=1
    while git -C "$FAKE_T/root" show-ref -q --verify "refs/heads/$b"; do i=$((i + 1)); b="$(opt --branch "$@")-$i"; done
    git -C "$FAKE_T/root" worktree add -q -b "$b" "$w" "$(opt --base-branch "$@")" || exit 1
    jq -nc --arg p "$w" --arg b "refs/heads/$b" --arg c "$(opt --comment "$@")" '{path: $p, branch: $b, comment: $c, isMainWorktree: false, isArchived: false}' >>"$FAKE_T/trees"
    if [ -n "${FAKE_SETUP:-}" ]; then
      r=$(git -C "$w" rev-parse --git-path orca/setup-runner.sh); mkdir -p "${r%/*}"; echo "sleep $FAKE_SETUP" >"$r"
      nohup sh "$r" >/dev/null 2>&1 &
    fi
    [ "${FAKE_KILL:-}" != made ] || dieall
    [ -z "${FAKE_CREATE:-}" ] || { printf '%s\n' "$FAKE_CREATE"; exit 1; }
    printf '{"ok":true,"result":{"worktree":{"path":"%s"}}}\n' "$w" ;;
  "worktree list") [ -z "${FAKE_TREES_DOWN:-}" ] || exit 1
    jq -sc --argjson t "${FAKE_TREES_PART:-false}" '{ok: true, result: {worktrees: ., truncated: $t}}' "$FAKE_T/trees" ;;
  "repo show") [ "${FAKE_KILL:-}" != setup ] || dieall
    echo '{"ok":true,"result":{"repo":{"hookSettings":{"setupAgentStartupPolicy":"wait-for-setup"}}}}' ;;
  "orchestration worker-show") [ -z "${FAKE_SHOW_DOWN:-}" ] || exit 1
    w=$(jq -c --arg d "$(opt --dispatch "$@")" 'select(.dispatchId == $d)' "$FAKE_T/workers")
    [ -z "$w" ] || { printf '{"ok":true,"result":%s}\n' "$w"; exit; }
    jq -sc --arg d "$(opt --dispatch "$@")" --arg s "${FAKE_STATE:-ready}" '
    first(.[] | select(.dispatch_id == $d) | {ok: true, result: {dispatchId: $d, taskId: .id, workspace: .ws, state: $s}})
    // {ok: false, error: {code: "dispatch_not_found"}}' "$FAKE_TASKS" ;;
  "orchestration run-show") case "$*" in *run_aaa111*) echo '{"ok":true,"result":{"run":{"coordinator_handle":"term_1"}}}' ;;
    *) echo '{"ok":false,"error":{"code":"run_not_found"}}'; exit 1 ;; esac ;;
  "orchestration run-current") printf '{"ok":true,"result":{"runId":"%s"}}\n' "${FAKE_RUN:-run_aaa111}" ;;
  "orchestration inbox") echo '{"ok":true,"result":{"messages":[]}}' ;;
  "orchestration send") printf '%s\n' "$*" >>"$FAKE_LOG.send"; echo '{"ok":true}' ;;
  "orchestration worker-stop") echo x >>"$FAKE_LOG.stop"
    [ -z "${FAKE_STOP_FAIL:-}" ] || { echo '{"ok":false,"error":{"code":"stop_unknown"}}'; exit 1; }
    echo '{"ok":true,"result":{}}' ;;
  "account list") echo '{"ok":true,"result":{"activeAccountId":null,"accounts":[]}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
# One GitHub issue: its labels and comments are files. GH_KILL=view|labelled|commented: the start dies there.
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
die9() { kill -9 "$(jq -r .starting.pid "$HIGHNESS_STATE/register/$FAKE_KEY.json")"; exit 1; }
[ ! -f "$FAKE_T/ghdown" ] || exit 1
case "$1 $2" in
  "issue view") [ "${GH_KILL:-}" != view ] || die9
    jq -nc --arg n "$3" --slurpfile l "$FAKE_T/labels" --slurpfile c "$FAKE_T/comments" '{number: ($n | tonumber), title: "T", state: "OPEN",
      url: "https://github.com/acme/widgets/issues/\($n)", labels: ($l[0] | map({name: .})), comments: $c, assignees: (env.FAKE_OWNER // "" | if . == "" then [] else [{login: .}] end), body: ""}' ;;
  "api user") echo me ;;
  "issue edit") echo '["ready","in-progress"]' >"$FAKE_T/labels"; [ "${GH_KILL:-}" != labelled ] || die9 ;;
  "issue comment") jq -Rsc '{author: {login: "me"}, createdAt: (now | todate), body: .}' >>"$FAKE_T/comments"
    [ "${GH_KILL:-}" != commented ] || die9 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh" "$T/bin/fakeorca"
export PATH="$T/bin:$PATH" FAKE_T="$T" FAKE_TASKS="$T/tasks" FAKE_KEY=widgets-8 HI_START_SETTLE=0 ORCA_TERMINAL_HANDLE=term_1
: >"$T/workers"; : >"$T/trees"
echo '{}' >"$HIGHNESS_CONFIG"; echo 'the brief' >"$T/spec"
R="$HERE/../lib/register.sh"

fresh() { reset; rm -f "$T/starts.stop" "$T/ghdown"; : >"$T/tasks"; : >"$T/workers"; : >"$T/trees"; : >"$T/comments"; echo '["ready"]' >"$T/labels"; echo run_aaa111 >"$S/run"; }
start() { (cd "$T/root" && bash "$C" start widgets-8 --title 'Eight' --spec-file "$T/spec" --repo "path:$T/root" --base origin/main --root "$T/root" "$@") 2>"$T/err"; }
kstart() { start "$@" >/dev/null; } 2>/dev/null
fact() { bash "$C" get --last widgets-8 2>/dev/null | jq -r "$1"; }
locks() { grep -c 'took this ticket' "$T/comments"; }
stopped() { [ -f "$T/starts.stop" ] && echo stopped || echo running; }
state() { echo "$(starts) $(fact '.dispatch // "-"') $(locks) $(fact 'if .starting then "unfinished" else "done" end') $(stopped)"; }
