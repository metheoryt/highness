# _replace.sh — the shared start of replace_test.sh and place_test.sh: a fake Orca whose panes run fake
# sessions, two accounts, and a worker on the one that is not selected.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
TOP=$(mktemp -d) && TOP=$(cd "$TOP" && pwd -P) && [ -n "$TOP" ] || exit 1
trap 'rm -rf "${TOP:?}"' EXIT
T="$TOP/world"   # made anew by each case
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$TOP/user.json" HOME="$TOP/home" T
export HI_CLAUDE_DIRS="$T/old
$T/new" HI_PROC="$T/proc" HI_STOP_WAIT=2 HI_STOP_CLOSE=0 HI_SCREEN_GAP=0 HI_RESUME_START_WAIT=1 HI_START_SETTLE=0
export HI_LOST_FOREGROUND=1 HI_LOST_SETTLE=0 HI_LOST_TAKEN=0 HI_WORKER_TTL=0 HI_ACCOUNT_SELF=1
export HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$TOP/live.json" ORCA_TERMINAL_HANDLE=term_coord
unset ORCA_AGENT_SESSION_ID CLAUDE_CONFIG_DIR ORCA_CLAUDE_AGENT_VIEW_PLUGIN_DIR
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
S="$T/state/crew"; WS="$T/ws"; export WS
mkdir -p "$TOP/bin" "$HOME/.claude"
jq -n --argjson now "$(date +%s)" '{five_hour: {utilization: 10, resets_at: ($now + 14400 | todate)}, seven_day: {utilization: 10, resets_at: ($now + 518400 | todate)}}' >"$TOP/live.json"
jq -n --arg c "cat '$T/prstate'" '{crew: {pr_state: $c}}' >"$HIGHNESS_CONFIG"

# d/<dispatch>: "<state> <stage> <terminal>". A session is a pane: its process is found by the handle.
# FAKE_STOP: unknown (Orca could not prove it), attached (fenced, its terminal stays open);
# FAKE_STUCK: closing the pane does not end the session. FAKE_KILL=stop|stopped|ask: the process
# that runs the resume dies before the stop, after it, before worker-start.
cat >"$TOP/bin/orca" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${T:?}/log"
die9() { kill -9 "$(jq -r .starting.pid "$HIGHNESS_STATE/register/AB-1.json")"; exit 1; }
opt() { o=$1; shift; while [ $# -gt 0 ]; do [ "$1" != "$o" ] || { printf '%s' "$2"; return; }; shift; done; }
end() { # <handle>: the session in that pane ends
  for e in "$T"/proc/*/environ; do
    [ -f "$e" ] && grep -q "ORCA_TERMINAL_HANDLE=$1" "$e" || continue
    e=${e%/environ}; rm -rf "${T:?}/proc/${e##*/}"
  done; }
show() { read -r s g h <"$T/d/$1"; jq -nc --arg d "$1" --arg s "$s" --arg g "$g" --arg h "$h" --arg w "$WS" \
  '{dispatchId: $d, taskId: "task_x", runId: "run_a", state: $s, stage: $g, liveness: (if $s == "running" then "live" else "exited" end), workspace: "r::\($w)", terminal: $h, terminalState: "retained", lastError: "Agent process lost"}'; }
case "$1 $2" in
  "account list") cat "$T/accounts.json" ;;
  "orchestration worker-show") d=$(opt --dispatch "$@")
    [ -f "$T/d/$d" ] || { echo '{"ok":false,"error":{"code":"dispatch_not_found"}}'; exit 1; }
    printf '{"ok":true,"result":%s}\n' "$(show "$d")" ;;
  "orchestration worker-list") printf '{"ok":true,"result":{"workers":[%s]}}\n' "$(for f in $(ls -r "$T/d"); do case "$f" in (ctx_new*|ctx_fu) show "$f" ;; esac; done | paste -sd, - | sed 's/$/,/; s/^,$//')$(show ctx_old)" ;;
  "orchestration worker-stop") d=$(opt --dispatch "$@"); read -r s g h <"$T/d/$d"
    [ "${FAKE_KILL:-}" != stop ] || die9
    [ "${FAKE_STOP:-}" != unknown ] || { echo '{"ok":false,"error":{"code":"stop_unknown","message":"stop_unknown"}}'; exit 1; }
    echo "stopped stopped $h" >"$T/d/$d"
    [ "${FAKE_STOP:-}" = attached ] || end "$h"
    [ "${FAKE_KILL:-}" != stopped ] || die9
    echo '{"ok":true,"result":{}}' ;;
  "terminal close") [ -n "${FAKE_STUCK:-}" ] || end "$(opt --terminal "$@")"; echo '{"ok":true}' ;;
  "terminal show") echo '{"ok":true,"result":{"terminal":{"connected":true,"writable":true,"title":"tab"}}}' ;;
  "terminal create") c=$(opt --command "$@"); n=$(($(ls "$T"/created.* 2>/dev/null | wc -l) + 1)); printf '%s\n' "$c" >"$T/created.$n"
    # The session it starts, on the account the line names; FAKE_WRONG: on the selected one all the same.
    d=$(printf '%s' "$c" | sed -n "s/.*CLAUDE_CONFIG_DIR='\([^']*\)'.*/\1/p"); [ -n "$d" ] && [ -z "${FAKE_WRONG:-}" ] || d="$T/new"
    s=$(printf '%s' "$c" | sed -n 's/.*--resume \([^ ]*\).*/\1/p')
    mkdir -p "$T/proc/5$n" "$d/sessions"; printf 'ORCA_TERMINAL_HANDLE=term_c%s\0' "$n" >"$T/proc/5$n/environ"; printf 'claude\0' >"$T/proc/5$n/cmdline"
    printf '{"pid":5%s,"sessionId":"%s","status":"idle","cwd":"%s"}\n' "$n" "${s:-fresh$n}" "$WS" >"$d/sessions/5$n.json"
    printf '{"ok":true,"result":{"terminal":{"handle":"term_c%s"}}}\n' "$n" ;;
  "terminal wait") echo '{"ok":true}' ;;
  "terminal read") f="$T/scr.$(opt --terminal "$@")"; [ -f "$f" ] || f=/dev/null
    jq -Rs '{ok: true, result: {terminal: {source: "screen", tail: split("\n")}}}' <"$f" ;;
  "terminal list") for e in "$T"/proc/*/environ; do [ -f "$e" ] && tr '\0' '\n' <"$e" | sed -n 's/^ORCA_TERMINAL_HANDLE=//p'; done \
    | jq -Rnc --arg w "$WS" '{ok: true, result: {terminals: [inputs | {handle: ., worktreePath: (if . == "term_coord" then "/far" else $w end), connected: true, writable: true, agentIdentity: "claude"}]}}' ;;
  "worktree create") mkdir -p "$T/ws2"; printf '{"ok":true,"result":{"worktree":{"path":"%s"}}}\n' "$T/ws2" ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  "orchestration run-show") printf '{"ok":true,"result":{"run":{"coordinator_handle":"%s"}}}\n' "${FAKE_HOLDER:-term_coord}" ;;
  "orchestration run-current") h=$(opt --from "$@")
    # From inside a terminal Orca lets it speak only as itself (highness#555).
    [ -z "${ORCA_TERMINAL_HANDLE:-}" ] || [ "$h" = "$ORCA_TERMINAL_HANDLE" ] || [ -z "$h" ] || { echo '{"ok":false,"error":{"code":"consumer_fenced"}}'; exit 1; }
    [ "${h:-${ORCA_TERMINAL_HANDLE:-}}" = "${FAKE_BOUND:-${FAKE_HOLDER:-term_coord}}" ] || { echo '{"ok":false}'; exit 1; }
    echo '{"ok":true,"result":{"runId":"run_a"}}' ;;
  "orchestration inbox") cat "$T/inbox.json" ;;
  "orchestration task-list") echo '{"ok":true,"result":{"tasks":[]}}' ;;
  "orchestration send") echo '{"ok":true}' ;;
  "orchestration worker-start") [ "${FAKE_KILL:-}" != ask ] || die9
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"code":"repo_not_found","message":"no such agent"}}'; exit 1; }
    printf '%s\n' "$*" >>"$T/starts"; cp "$(opt --spec-file "$@")" "$T/spec"
    n=$(wc -l <"$T/starts" | tr -d ' '); h=$(opt --terminal "$@"); echo "running running ${h:-term_n$n}" >"$T/d/ctx_new$n"
    printf '{"ok":true,"result":{"dispatchId":"ctx_new%s","taskId":"task_n","runId":"run_a","state":"ready"}}\n' "$n" ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$TOP/bin/orca"; export ORCA_CLI_COMMAND="$TOP/bin/orca" HI_ORCA="$TOP/bin/orca"

accounts() { # <old organization> <new one>: the new account is selected
  jq -n --arg a "$T/old" --arg b "$T/new" --arg x "$1" --arg y "$2" '{ok: true, result: {claude: {activeAccountId: "b",
    accounts: [{id: "a", email: "a@x", home: $a, organizationUuid: $x}, {id: "b", email: "b@x", home: $b, organizationUuid: $y}]}}}' >"$T/accounts.json"
}
session() { # <pid> <session> <pane> <config dir> [<status>] [<cwd>]
  mkdir -p "$T/proc/$1"; printf 'ORCA_TERMINAL_HANDLE=%s\0ORCA_CLAUDE_PROFILE_POINTER=x\0' "$3" >"$T/proc/$1/environ"; printf 'claude\0' >"$T/proc/$1/cmdline"
  jq -n --argjson p "$1" --arg s "$2" --arg st "${5:-idle}" --arg c "${6:-$WS}" '{pid: $p, sessionId: $s, status: $st, cwd: $c}' >"$4/sessions/$1.json"
}
gone() { rm -rf "${T:?}/proc/41"; }   # the old worker's process
fresh() { # AB-1: its worker ctx_old runs, idle, in term_w on the old account; one commit pushed, one not
  local p
  rm -rf "${TOP:?}/world"
  mkdir -p "$S/specs" "$S/handles" "$T/d" "$T/proc" "$T/root" "$T/new/sessions" "$T/old/sessions" "$T/old/projects"
  ln -s "$T/old/projects" "$T/new/projects"   # Orca shares the transcripts between accounts
  : >"$T/log"; accounts org-a org-b; echo '{"state":"open"}' >"$T/prstate"
  echo term_coord >"$S/handles/run_a"; echo 'THE SPEC' >"$S/specs/AB-1.md"
  git init -q --bare "$T/remote"; git init -q -b feat "$WS"; git -C "$WS" remote add origin "$T/remote"
  (cd "$WS" && export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
    git commit -q --allow-empty -m 'first part' && git push -q origin feat 2>/dev/null && git fetch -q && git commit -q --allow-empty -m 'second part')
  echo x >"$WS/half-done.txt"
  p="$T/old/projects/$(printf '%s' "$WS" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$p"
  echo '{"type":"user","message":{"content":"x --dispatch-id ctx_old"}}' >"$p/sid1.jsonl"
  echo 'running running term_w' >"$T/d/ctx_old"; session 41 sid1 term_w "$T/old"
  echo '{"ok":true,"result":{"messages":[{"id":"q1","run_id":"run_a","type":"question","thread_id":"q1","created_at":"2026-01-01T01:00:00Z","body":"A or B?","payload":"{\"dispatchId\":\"ctx_old\"}"}]}}' >"$T/inbox.json"
  bash "$C" record AB-1 "$(jq -nc --arg w "$WS" --arg r "$T/root" --argjson x "${1:-"{}"}" '{title: "First", workspace: $w, run: "run_a", dispatch: "ctx_old",
    task: "task_old", agent: "claude", root: $r, pr: "https://forge/pr/1", orgs: {ctx_old: "org-a"}} + $x')"
}
starts() { [ -f "$T/starts" ] && wc -l <"$T/starts" | tr -d ' ' || echo 0; }
stops() { grep -c 'worker-stop' "$T/log"; }
fact() { bash "$C" get --last AB-1 2>/dev/null | jq -r "$1"; }
replace() { out=$(bash "$C" resume AB-1 --replace 2>&1); rc=$?; }
again() { out=$(bash "$C" resume AB-1 2>&1); rc=$?; }
watch() { bash "$C" resume-lost >/dev/null 2>&1; }
reopened() { grep -c -e '--resume' "$T/log"; }
refused() { # <what> <a word of the reason>
  check "$1: nothing stopped, nothing started" "$rc $(stops) $(starts) $(fact .dispatch)" '2 0 0 ctx_old'; has "$1: says why" "$out" "$2"; }
never_two() { # <what>: after a cut, the watch looks and a person resumes: one worker, the chat never reopened
  unset FAKE_KILL; watch; again
  check "$1: one new worker, the old chat never reopened" "$(starts) $(reopened) $(fact .dispatch)" '1 0 ctx_new1'; }

