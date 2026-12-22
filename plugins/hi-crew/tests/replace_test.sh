#!/usr/bin/env bash
# crew.sh resume <KEY> --replace, and which chat a resume may reopen (lib/replace.sh, highness#544):
# the account moved to another organization, so the old worker is stopped for certain and a new one
# starts in its workspace, or nothing starts. Against a fake Orca whose panes run fake sessions.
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
  "terminal wait") echo '{"ok":true}' ;;
  "terminal read") f="$T/scr.$(opt --terminal "$@")"; [ -f "$f" ] || f=/dev/null
    jq -Rs '{ok: true, result: {terminal: {source: "screen", tail: split("\n")}}}' <"$f" ;;
  "terminal list") for e in "$T"/proc/*/environ; do [ -f "$e" ] && tr '\0' '\n' <"$e" | sed -n 's/^ORCA_TERMINAL_HANDLE=//p'; done \
    | jq -Rnc --arg w "$WS" '{ok: true, result: {terminals: [inputs | {handle: ., worktreePath: (if . == "term_coord" then "/far" else $w end), connected: true, writable: true, agentIdentity: "claude"}]}}' ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  "orchestration run-show") printf '{"ok":true,"result":{"run":{"coordinator_handle":"%s"}}}\n' "${FAKE_HOLDER:-term_coord}" ;;
  "orchestration run-current") h=$(opt --from "$@"); [ "${h:-${ORCA_TERMINAL_HANDLE:-}}" = "${FAKE_BOUND:-${FAKE_HOLDER:-term_coord}}" ] || { echo '{"ok":false}'; exit 1; }
    echo '{"ok":true,"result":{"runId":"run_a"}}' ;;
  "orchestration inbox") cat "$T/inbox.json" ;;
  "orchestration task-list") echo '{"ok":true,"result":{"tasks":[]}}' ;;
  "orchestration send") echo '{"ok":true}' ;;
  "orchestration worker-start") [ "${FAKE_KILL:-}" != ask ] || die9
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"code":"repo_not_found","message":"no such agent"}}'; exit 1; }
    printf '%s\n' "$*" >>"$T/starts"; cp "$(opt --spec-file "$@")" "$T/spec"
    n=$(wc -l <"$T/starts" | tr -d ' '); echo "running running term_n$n" >"$T/d/ctx_new$n"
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

echo '== replaced'
fresh; mkdir -p "$T/state/held"; echo "{\"workspace\":\"$WS\",\"session\":\"sid1\",\"config_dir\":\"$T/old\",\"via\":\"wt\"}" >"$T/state/held/1.json"
replace
check 'the old one stopped, one new one' "$rc $(stops) $(starts)" '0 1 1'
has 'started in the workspace' "$(cat "$T/starts" 2>/dev/null)" "--worktree path:$WS --keep-open"
check 'recorded: the new Dispatch, the old one kept, the same PR' "$(fact '[.dispatch, (.resumed | join(",")), .pr] | join("|")')" 'ctx_new1|ctx_old|https://forge/pr/1'
check 'the new chat is of the new organization, the old one of none' "$(fact '.orgs | tojson')" '{"ctx_old":"","ctx_new1":"org-b"}'
check 'the old chat was not reopened' "$(reopened)" 0
b=$(cat "$T/spec" 2>/dev/null)
has 'brief: what is pushed' "$b" '- Pushed: `origin/feat`, up to '
has 'brief: the pushed commit' "$b" 'first part'
has 'brief: what is not pushed' "$b" "- Committed, not pushed (1):
  - $(git -C "$WS" log -1 --format='%h %s')"
has 'brief: what is not committed' "$b" '?? half-done.txt'
has 'brief: what is left' "$b" '- Left: '
has 'brief: what only the chat held is gone' "$b" 'What only that chat held is gone'
has 'brief: the PR' "$b" 'https://forge/pr/1'
has 'brief: the question it had open' "$b" '- It asked: A or B?'
has 'brief: the spec, whole' "$b" 'THE SPEC'
check 'the budget pause of the old session is forgotten' "$(ls "$T/state/held")" ''

echo '== the new worker lost before it read its brief: still not the old chat'
echo 'failed process_exited term_x' >"$T/d/ctx_new1"; again
check 'another new worker' "$rc $(starts) $(reopened)" '0 2 0'

echo '== refused before anything is stopped'
fresh; session 41 sid1 term_w "$T/old" busy; replace; refused 'mid-turn' 'not idle'
fresh; session 42 mine term_me "$T/new"; replace; refused 'another session in the workspace' 'still runs in'
fresh; echo '{"state":"closed"}' >"$T/prstate"; replace; refused 'its PR is closed' 'closed'
fresh; rm "$S/specs/AB-1.md"; replace; refused 'no spec' 'no spec copy'
fresh; FAKE_HOLDER=term_far FAKE_BOUND=nobody replace; refused 'its Run moved on, and that session is not known here' 'another session'
fresh; printf ' Is this a project you created or one you trust?\n enter to confirm · esc to cancel\n' >"$T/scr.term_w"; replace
refused 'a question of the person in its pane' 'folder-trust'

echo '== its PR merged before it reported: its checks are still owed (highness#566)'
fresh; echo '{"state":"merged"}' >"$T/prstate"; replace; check 'replaced' "$rc $(starts)" '0 1'; has 'brief: only what comes after a merge' "$(cat "$T/spec" 2>/dev/null)" 'is merged: open no second one'

echo '== an unclear stop starts nothing'
fresh; FAKE_STOP=unknown replace
check 'Orca did not confirm it' "$rc $(starts) $(fact '.starting // "free"')" '2 0 free'; has 'says so' "$out" 'not certain'
fresh; FAKE_STOP=attached FAKE_STUCK=1 replace
check 'the session outlives its pane' "$rc $(starts)" '2 0'; has 'says what runs' "$out" 'still runs in'
again; check 'nor does a resume beside it' "$rc $(starts) $(reopened)" '2 0 0'
watch; check 'nor the watch' "$(starts)" 0
gone; again; check 'once it is gone, resume starts the new one' "$rc $(starts) $(reopened)" '0 1 0'

echo '== a worker resumed in its pane before: its terminal outlives the stop, and is closed'
fresh; FAKE_STOP=attached replace
check 'closed, then one new worker' "$rc $(grep -c 'terminal close --terminal term_w' "$T/log") $(starts)" '0 1 1'

echo '== on the account question: stopped, never answered'
fresh; printf 'This session belongs to another account\nenter to confirm · esc to exit\n' >"$T/scr.term_w"; session 41 sid1 term_w "$T/old" waiting; replace
check 'replaced, nothing typed' "$rc $(starts) $(grep -c 'terminal send' "$T/log")" '0 1 0'

echo '== its Run is held by another live session: spoken for from there'
fresh; echo term_far >"$S/handles/run_a"; FAKE_HOLDER=term_far replace
has 'from that terminal' "$(cat "$T/starts" 2>/dev/null)" '--from term_far'

echo '== cut off'
fresh; export FAKE_KILL=stop; replace; check 'before the stop: nothing started' "$(starts)" 0
unset FAKE_KILL; watch; again; check 'the old one still runs: nothing beside it' "$(starts) $(reopened)" '0 0'
replace; check 'the same command finishes' "$rc $(starts)" '0 1'
fresh; export FAKE_KILL=stopped; replace; check 'after the stop: nothing started yet' "$(starts)" 0; never_two 'after the stop'
fresh; export FAKE_KILL=ask; replace; check 'before the start: nothing started yet' "$(starts)" 0; never_two 'before the start'
fresh; FAKE_FAIL=1 replace; check 'the start refused: said' "$rc" 2; never_two 'the start refused'

echo '== which chat a resume reopens'
lost() { echo 'failed process_exited term_w' >"$T/d/ctx_old"; gone; }
fresh; lost; again; check 'another organization: a new worker' "$rc $(starts) $(reopened)" '0 1 0'
fresh; lost; echo '{"ok":true,"result":{"messages":[]}}' >"$T/inbox.json"; watch; check 'the watch: the same' "$(starts) $(reopened)" '1 0'
fresh '{"orgs":null}'; lost; again; check 'not recorded: another one' "$(starts) $(reopened)" '1 0'
fresh; accounts org-a org-a; lost; again; check 'the same organization: its own chat' "$(reopened)" 1
fresh; accounts '' ''; lost; again; check 'not known now: another one' "$(starts) $(reopened)" '1 0'
fresh "$(jq -nc --arg d "dir:$T/new" '{orgs: {ctx_old: $d}}')"; accounts '' ''; lost; again
check 'Orca names no organization, the same account: its own chat' "$(reopened)" 1

echo '== a follow-up round is the same chat, so the same organization'
round() { echo '{"type":"user","message":{"content":"x --dispatch-id ctx_fu"}}' >>"$(ls "$T"/old/projects/*/sid1.jsonl)"; echo "failed process_exited term_w" >"$T/d/ctx_fu"; echo "succeeded settled term_w" >"$T/d/ctx_old"; gone; }
fresh; accounts org-a org-a; bash "$C" record AB-1 '{"dispatch":"ctx_fu"}'
check 'recorded with it' "$(fact '.orgs | tojson')" '{"ctx_old":"org-a","ctx_fu":"org-a"}'
round; again; check 'lost, the same organization: its own chat' "$(reopened)" 1
fresh; bash "$C" record AB-1 '{"dispatch":"ctx_fu"}'; round; again; check 'lost, another organization: a new worker' "$(starts) $(reopened)" '1 0'
fresh; accounts org-a org-a; round; again; check 'a round no one recorded: its own chat' "$(reopened)" 1
fresh; round; again; check 'a round no one recorded, another organization: a new worker' "$(starts) $(reopened)" '1 0'
fresh '{"orgs":null}'; bash "$C" record AB-1 '{"dispatch":"ctx_fu"}'; check 'not known before: not known now' "$(fact '.orgs | tojson')" null

echo '== worker-at'
at() { bash "$C" worker-at "$@" 2>/dev/null | tr '\t\n' '  '; echo "${PIPESTATUS[0]}"; }
fresh
check 'by its pane' "$(at term_w sidX)" 'AB-1 live other 0'
check 'by its chat, in another pane' "$(at term_z sid1 "$WS")" 'AB-1 live other 0'
accounts org-a org-a; check 'its chat is of the selected organization' "$(at term_w sid1)" 'AB-1 live same 0'; accounts org-a org-b
check 'a session of the person in its workspace is no worker' "$(at term_me mine "$WS")" 1
check 'nor one elsewhere' "$(at term_me mine /elsewhere)" 1
echo 'succeeded settled term_w' >"$T/d/ctx_old"; check 'one that reported' "$(at term_w sid1)" 'AB-1 done other 0'

echo '== the whole way: account.sh move'
A="$HERE/../lib/account.sh"
move() { m=$(bash "$A" move "$@" 2>/dev/null | cut -f1,2 | tr '\t\n' ' ,'); }
fresh; session 50 coord term_coord "$T/old" idle /far; move --dry-run
check 'dry-run: the worker first, the other asked about' "$m" 'would-replace term_w,ask term_coord,'
check 'dry-run: nothing done' "$(stops) $(starts)" '0 0'
move --wait 0
check 'move: replaced, asked' "$m" 'replaced term_w,ask term_coord,'
check 'one worker, nothing typed anywhere' "$(stops) $(starts) $(grep -c 'terminal send' "$T/log")" '1 1 0'
fresh; accounts org-a org-a; move --dry-run
check 'one organization: the worker moves with its chat' "$m" 'would-move term_w,'
exit $fail
