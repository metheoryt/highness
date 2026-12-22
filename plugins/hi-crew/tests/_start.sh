# _start.sh — the shared start of start_test.sh and start_watch_test.sh (lib/start.sh, highness#541): a
# fake Orca that keeps its Tasks, one GitHub issue, and ways to kill a start at each step.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

git -C "$T/root" remote add origin https://github.com/acme/widgets.git
# Orca as measured on 1.4.318: task-list --full has each Task's title, dispatch and created_at (UTC,
# with a space), and a Run it does not know lists nothing. FAKE_KILL=before|after: the start's own
# process dies around the call. FAKE_SAY: worker-start's answer, once the worker is made. FAKE_DOWN: silent.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
die9() { kill -9 "$(jq -r .starting.pid "$HIGHNESS_STATE/register/$FAKE_KEY.json")"; exit 1; }
opt() { o=$1; shift; while [ $# -gt 0 ]; do [ "$1" != "$o" ] || { printf '%s' "$2"; return; }; shift; done; }
case "$1 $2" in
  "orchestration worker-start")
    [ "${FAKE_KILL:-}" != before ] || die9
    printf '%s\n' "$*" >>"$FAKE_LOG"
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"code":"repo_not_found","message":"repo_not_found","data":{"orchestrationRequestId":"r-1"}}}'; exit 1; }
    [ -z "${FAKE_LOST:-}" ] || { echo '{"ok":false,"error":{"code":"runtime_timeout","message":"timed out"}}'; exit 1; }
    n=$(wc -l <"$FAKE_LOG" | tr -d ' '); w=$(opt --worktree "$@")
    case "$w" in path:*) w=${w#path:} ;; *) w="$FAKE_WS/w$n"; mkdir -p "$w" ;; esac
    jq -nc --arg n "$n" --arg r "$(opt --run "$@")" --arg t "$(opt --task-title "$@")" --arg w "repo1::$w" \
      '{id: "task_\($n)", run: $r, task_title: $t, dispatch_id: "ctx_new\($n)", ws: $w, created_at: (now | strftime("%Y-%m-%d %H:%M:%S"))}' >>"$FAKE_TASKS"
    [ "${FAKE_KILL:-}" != after ] || die9
    sleep "${FAKE_SLOW:-0}"
    [ -z "${FAKE_SAY:-}" ] || { printf '%s\n' "$FAKE_SAY"; exit 1; }
    printf '{"ok":true,"result":{"dispatchId":"ctx_new%s","taskId":"task_%s","runId":"run_aaa111","state":"ready","workspace":"repo1::%s"}}\n' "$n" "$n" "$w" ;;
  "orchestration task-list") [ -z "${FAKE_HANG:-}" ] || sleep 90
    [ -z "${FAKE_DOWN:-}" ] || exit 1
    jq -sc --arg r "$(opt --run "$@")" '{ok: true, result: {tasks: map(select(.run == $r))}}' "$FAKE_TASKS" ;;
  "orchestration worker-show") jq -sc --arg d "$(opt --dispatch "$@")" --arg s "${FAKE_STATE:-ready}" '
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
      url: "https://github.com/acme/widgets/issues/\($n)", labels: ($l[0] | map({name: .})), comments: $c, assignees: [], body: ""}' ;;
  "api user") echo me ;;
  "issue edit") echo '["ready","in-progress"]' >"$FAKE_T/labels"; [ "${GH_KILL:-}" != labelled ] || die9 ;;
  "issue comment") jq -Rsc '{author: {login: "me"}, createdAt: (now | todate), body: .}' >>"$FAKE_T/comments"
    [ "${GH_KILL:-}" != commented ] || die9 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh" "$T/bin/fakeorca"
export PATH="$T/bin:$PATH" FAKE_T="$T" FAKE_TASKS="$T/tasks" FAKE_KEY=widgets-8 HI_START_SETTLE=0 ORCA_TERMINAL_HANDLE=term_1
echo '{}' >"$HIGHNESS_CONFIG"; echo 'the brief' >"$T/spec"
R="$HERE/../lib/register.sh"

fresh() { reset; rm -f "$T/starts.stop" "$T/ghdown"; : >"$T/tasks"; : >"$T/comments"; echo '["ready"]' >"$T/labels"; echo run_aaa111 >"$S/run"; }
start() { (cd "$T/root" && bash "$C" start widgets-8 --title 'Eight' --spec-file "$T/spec" --repo "path:$T/root" --base origin/main --root "$T/root" "$@") 2>"$T/err"; }
kstart() { start "$@" >/dev/null; } 2>/dev/null
fact() { bash "$C" get --last widgets-8 2>/dev/null | jq -r "$1"; }
locks() { grep -c 'took this ticket' "$T/comments"; }
stopped() { [ -f "$T/starts.stop" ] && echo stopped || echo running; }
state() { echo "$(starts) $(fact '.dispatch // "-"') $(locks) $(fact 'if .starting then "unfinished" else "done" end') $(stopped)"; }
