#!/usr/bin/env bash
# crew.sh resume: a worker lost without reporting gets a new one in its own workspace and Run, on
# the spec copy under a resume note; the refusals start nothing — against a fake Orca.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json"
unset ORCA_TERMINAL_HANDLE
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] is there" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
S="$T/state/crew"
mkdir -p "$T/bin" "$T/root" "$S/specs" "$S/handles"

# No open ticket at all (an empty crew dir): reentry is silent and exits 0. It used to die on an
# unset `row` under `set -u`, which failed every compaction's SessionStart hook on that box.
err=$(printf '{"cwd":"%s"}' "$T" | bash "$C" reentry 2>&1 >/dev/null); rc=$?
check 'reentry with no open tickets: exit 0, nothing on stderr' "$rc|$err" '0|'
check 'reentry with no open tickets: no context' "$(printf '{"cwd":"%s"}' "$T" | bash "$C" reentry 2>/dev/null)" ''

# Fake Orca: worker-start keeps its arguments and its spec, and answers a receipt (or fails with
# FAKE_FAIL); worker-show says live for the dispatches in FAKE_LIVE, else what Orca answered for
# a real lost worker (measured); worker-list has ctx_old, exited, in the workspace; the inbox
# holds the "lost" escalation of ctx_old.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "orchestration worker-start")
    printf '%s\n' "$*" >>"$FAKE_LOG"
    while [ $# -gt 0 ]; do [ "$1" = --spec-file ] && cp "$2" "$FAKE_LOG.spec"; shift; done
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"message":"no such terminal"}}'; exit 1; }
    # FAKE_STATE: the receipt's state (ready: Orca saw the turn start); FAKE_WARN: what Orca says
    # beside it on stderr, still exit 0 (measured, Orca 1.4.310).
    [ -z "${FAKE_WARN:-}" ] || echo "warning: $FAKE_WARN" >&2
    printf '{"ok":true,"result":{"dispatchId":"ctx_new","taskId":"task_new","runId":"run_aaa111","state":"%s"}}\n' "${FAKE_STATE-ready}" ;;
  "terminal read") # the rendered screen: FAKE_SCREEN, or FAKE_SCREEN_SENT once something was typed
    # or opened, or FAKE_SCREEN_STARTED once worker-start ran (files; none: an empty screen)
    s=${FAKE_SCREEN:-}
    if [ -s "$FAKE_LOG.send" ] || [ -s "$FAKE_LOG.create" ]; then s=${FAKE_SCREEN_SENT:-$s}; fi
    [ ! -s "$FAKE_LOG" ] || s=${FAKE_SCREEN_STARTED:-$s}
    printf '%s\n' "$4" >>"$FAKE_LOG.reads"
    jq -Rs '{ok: true, result: {terminal: {source: "screen", tail: split("\n")}}}' <"${s:-/dev/null}" ;;
  "orchestration worker-show")
    case " ${FAKE_LIVE:-} " in
      *" $4 "*) echo '{"ok":true,"result":{"state":"running","stage":"running"}}' ;;
      *" $4=starting "*) echo '{"ok":true,"result":{"state":"starting","terminal":"term_pane"}}' ;;
      *) if [ -n "${FAKE_PANE:-}" ]; then
           printf '{"ok":true,"result":{"state":"failed","stage":"process_exited","liveness":"exited","terminal":"%s","terminalState":"retained"}}\n' "$FAKE_PANE"
         else echo '{"ok":true,"result":{"state":"failed","stage":"process_exited","liveness":"exited"}}'; fi ;;
    esac ;;
  "terminal show")
    # A closed pane still answers ok, disconnected (measured); a vanished one is not found.
    gone=${FAKE_PANE_GONE:-}; [ "$4" != term_new ] || gone=''   # the one opened since
    case "$gone" in
      closed) echo '{"ok":true,"result":{"terminal":{"status":null,"connected":false}}}' ;;
      ?*) echo '{"ok":false,"error":{"code":"terminal_not_found"}}'; exit 1 ;;
      *) # FAKE_CUT: a preview cut inside an emoji, a lone surrogate jq 1.8 rejects outright.
         cut=''; [ -z "${FAKE_CUT:-}" ] || cut=',"preview":"cut \ud83d"'
         if [ -n "${FAKE_DIALOG:-}" ]; then
           echo '{"ok":true,"result":{"terminal":{"status":null,"connected":true,"writable":true'"$cut"',"agentWait":{"kind":"permission"}}}}'
         else echo '{"ok":true,"result":{"terminal":{"status":null,"connected":true,"writable":true'"$cut"',"agentWait":null}}}'; fi ;;
    esac ;;
  "terminal send") # the relaunch line; FAKE_START: the session then runs in that pane
    printf '%s\n' "$*" >>"$FAKE_LOG.send"
    if [ -n "${FAKE_START:-}" ]; then
      mkdir -p "$FAKE_PROC/4242" "$FAKE_CFG/sessions"
      printf 'ORCA_TERMINAL_HANDLE=%s\0' "$FAKE_PANE" >"$FAKE_PROC/4242/environ"
      echo '{"pid":4242,"sessionId":"sid1"}' >"$FAKE_CFG/sessions/4242.json"
    fi
    [ "${FAKE_LOST:-}" != none ] || exit 1   # done, its answer lost
    [ -z "${FAKE_LOST:-}" ] || { printf '{"ok":false,"error":{"code":"%s"}}\n' "$FAKE_LOST"; exit 1; }
    echo '{"ok":true}' ;;
  "terminal wait") [ -z "${FAKE_HELD:-}" ] || ls "$FAKE_HELD" >"$FAKE_LOG.held"; echo '{"ok":true}' ;;
  "account list") echo '{"ok":true,"result":{"claude":{"systemDefaultOrganizationUuid":"org-1"}}}' ;;
  "terminal list") # FAKE_TL: the file it answers; none: the call fails
    if [ -f "${FAKE_TL:-/nonexistent}" ]; then cat "$FAKE_TL"; else echo '{"ok":false}'; exit 1; fi ;;
  "worktree ps") # FAKE_PS_STATE: the pane's agent with that programStatus state
    if [ -n "${FAKE_PS_STATE:-}" ]; then
      printf '{"ok":true,"result":{"worktrees":[{"path":"%s","agents":[{"address":"%s","state":"waiting","programStatus":{"state":"%s"},"agentWait":{"source":"hook"}}]}]}}\n' "$FAKE_WS" "$FAKE_PANE" "$FAKE_PS_STATE"
    else echo '{"ok":true,"result":{"worktrees":[]}}'; fi ;;
  "terminal create") # a new pane, term_new, only with FAKE_CREATE; FAKE_START: the session runs there
    printf '%s\n' "$*" >>"$FAKE_LOG.create"
    [ -n "${FAKE_CREATE:-}" ] || { echo '{"ok":false,"error":{"code":"no_worktree"}}'; exit 1; }
    if [ -n "${FAKE_START:-}" ]; then
      mkdir -p "$FAKE_PROC/4343" "$FAKE_CFG/sessions"
      printf 'ORCA_TERMINAL_HANDLE=term_new\0' >"$FAKE_PROC/4343/environ"
      echo '{"pid":4343,"sessionId":"sid1"}' >"$FAKE_CFG/sessions/4343.json"
    fi
    [ "${FAKE_LOST:-}" != none ] || exit 1
    [ -z "${FAKE_LOST:-}" ] || { printf '{"ok":false,"error":{"code":"%s"}}\n' "$FAKE_LOST"; exit 1; }
    echo '{"ok":true,"result":{"terminal":{"handle":"term_new"}}}' ;;
  "orchestration worker-list") # newest first: a started ctx_new, then ctx_old
    new=''; [ -z "${FAKE_NEWEST:-}" ] || new=$(printf '{"dispatchId":"%s","liveness":"exited","workspace":"repo1::%s"},' "$FAKE_NEWEST" "$FAKE_WS")
    [ -s "$FAKE_LOG" ] && new=$(printf '{"dispatchId":"ctx_new","liveness":"exited","workspace":"repo1::%s"},' "$FAKE_WS")
    printf '{"ok":true,"result":{"workers":[%s{"dispatchId":"ctx_old","liveness":"exited","workspace":"repo1::%s"}]}}\n' "$new" "$FAKE_WS" ;;
  "orchestration inbox") [ -z "${FAKE_DOWN:-}" ] || exit 1
    cat <<'JSON'
{"ok":true,"result":{"messages":[
 {"id":"q_heard","run_id":"run_aaa111","type":"question","thread_id":"q_heard","created_at":"2026-01-01T01:00:00Z","body":"Which flag?\nmore","payload":"{\"dispatchId\":\"ctx_old\"}"},
 {"id":"r_heard","run_id":"run_aaa111","type":"status","thread_id":"q_heard","created_at":"2026-01-01T01:05:00Z","body":"Take B\nand say so","payload":null},
 {"id":"q_open","run_id":"run_aaa111","type":"decision_gate","thread_id":"q_open","created_at":"2026-01-01T00:30:00Z","body":"Deploy?","payload":"{\"dispatchId\":\"ctx_old\"}"},
 {"id":"q_kept","run_id":"run_aaa111","type":"question","thread_id":"q_kept","created_at":"2026-01-01T00:40:00Z","body":"Rename it?","payload":"{\"dispatchId\":\"ctx_old\"}"},
 {"id":"m_lost","run_id":"run_aaa111","type":"escalation","thread_id":null,"created_at":"2026-01-01T02:00:00Z","subject":"Worker lost without reporting","body":"Worker term_x is gone (it was closed in Orca) without sending worker_done","payload":"{\"dispatchId\":\"ctx_old\",\"stopReason\":\"lost\"}"}
]}}
JSON
    ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$T/bin/fakeorca"
export ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_LOG="$T/starts" FAKE_WS="$T/ws"

# The PR state comes from crew.pr_state: it prints what $T/prstate holds.
jq -n --arg c "cat '$T/prstate'" '{crew: {pr_state: $c}}' >"$T/user.json"
echo '{"state":"open"}' >"$T/prstate"

git init -q -b feat/ab-1 "$T/ws" 2>/dev/null || { git init -q "$T/ws" && git -C "$T/ws" checkout -q -b feat/ab-1; }
printf 'THE SPEC BODY\n' >"$S/specs/AB-1.md"
echo term_coord >"$S/handles/run_aaa111"
fresh() { # the facts of a worker lost on dispatch ctx_old
  rm -rf "$T/state/register" "$T/state/log.jsonl" "$FAKE_LOG" "$FAKE_LOG.spec"   # the facts live in the register
  mkdir -p "$S/unsent"   # a reply relay kept: Orca refused it, the worker was gone
  jq -nc '{key: "AB-1", at: "2026-01-01T00:45:00Z", ask: "q_kept", dispatch: "ctx_old", question: "Rename it?",
           body: "Yes, rename it"}' >"$S/unsent/AB-1.jsonl"
  bash "$C" record AB-1 "$(jq -nc --arg ws "$T/ws" --arg root "$T/root" --arg s "$S/specs/AB-1.md" \
    '{title: "First", workspace: $ws, run: "run_aaa111", dispatch: "ctx_old", task: "task_old",
      agent: "claude", model: "opus", root: $root, spec: $s, pr: "https://forge/pr/1", orgs: {ctx_old: "org-1"}}')"
}

# --- the lost worker shows as an escalation until it is resumed
fresh
check 'before: the lost escalation is open' "$(bash "$C" asks | cut -f1,2,4)" "$(printf 'm_lost\tescalation\tctx_old')"
check 'before: Orca'"'"'s lost notice does not hide an unheard answer' \
  "$(bash "$C" stranded | jq -r '.what + ":" + .ask' | sort | tr '\n' ' ')" 'unanswered:q_open unheard:q_heard unsent:q_kept '

# --- resume
mkdir -p "$S/inbox/AB-1"
echo '{"id":"q-file","kind":"question","ticket":"AB-1","title":"Which size?","by_file":true,"asked_at":"2026-01-01T00:20:00Z","asked_text":"Which size?"}' >"$S/inbox/AB-1/q-file.json"
bash "$C" choice AB-1 '{"at":"2026-01-01T00:10:00Z","question":"Split the table?","took":"option","picked":"no split","reply":"leave it whole"}'
out=$(bash "$C" resume AB-1 2>&1); rc=$?
check 'resume: exit 0' "$rc" 0
has 'resume: prints the receipt' "$out" '"dispatchId":"ctx_new"'
args=$(cat "$FAKE_LOG" 2>/dev/null)
has 'resume: in the recorded workspace, kept open' "$args" "--worktree path:$T/ws --keep-open"
has 'resume: the recorded agent and model' "$args" '--agent claude --model opus'
has 'resume: in the recorded Run, from its coordinator' "$args" '--run run_aaa111 --from term_coord'
has 'resume: a task of its own, named resumed' "$args" '--task-title AB-1: First (resumed)'
case "$args" in *--retry-of*|*"--task "*) no 'resume: a new Task, not a retry';; *) ok 'resume: a new Task, not a retry';; esac
spec=$(cat "$FAKE_LOG.spec" 2>/dev/null)
check 'resume: the note comes first' "$(printf '%s\n' "$spec" | head -1)" '## Resuming AB-1: read this first'
has 'resume: the note names the lost dispatch' "$spec" 'Dispatch ctx_old'
has 'resume: the note names the branch' "$spec" 'on the branch `feat/ab-1`'
has 'resume: the note names the PR' "$spec" 'https://forge/pr/1'
has 'resume: no second PR' "$spec" 'do not open a'
has 'resume: an unheard answer, verbatim' "$spec" "$(printf -- '- It asked: Which flag?\n  The person answered (it never reached that worker; act on it):\n\n  > Take B\n  > and say so')"
has 'resume: a kept reply, verbatim' "$spec" "$(printf -- '- It asked: Rename it?\n  The person answered (it never reached that worker; act on it):\n\n  > Yes, rename it')"
has 'resume: an unanswered ask, to ask again' "$spec" "$(printf -- '- It asked: Deploy?\n  No answer came before it stopped.')"
has 'resume: a question that waits as a file is not to be asked again' "$spec" "$(printf -- '- It asked: Which size?\n  It still waits for the person, as q-file: do not ask it again')"
rm -r "$S/inbox"
has 'resume: what was decided' "$spec" '- Split the table? → no split (2026-01-01). Their words: "leave it whole"'
has 'resume: the rules as they are now' "$spec" '## The rules as they are now'
has 'resume: the current asking rule' "$spec" 'An open ask blocks the decision it asks about'
has 'resume: the current merge rule' "$spec" "- Never merge. That is a person's call."
check 'after: stranded retired' "$(bash "$C" stranded)" ''
check 'resume: the spec copy follows, whole' "$(printf '%s\n' "$spec" | tail -1)" 'THE SPEC BODY'
check 'resume: the copy itself is unchanged' "$(cat "$S/specs/AB-1.md")" 'THE SPEC BODY'
check 'resume: records the new dispatch and task, keeps the old one' \
  "$(bash "$C" get AB-1 | jq -r '[.dispatch, .task, (.resumed | join(",")), .pr, (.resumed_at | test("^[0-9]{4}-") | tostring)] | join("|")')" \
  'ctx_new|task_new|ctx_old|https://forge/pr/1|true'
check 'after: the lost escalation is handled' "$(bash "$C" asks)" ''
# highness#98: compact re-entry points the new worker at the spec it got, note included; `spec`
# stays the original copy (the next resume builds on it).
noted=$(bash "$C" get AB-1 | jq -r '.resumed_spec // empty')
check 'resume: records the noted spec' "$noted" "$S/specs/AB-1.resumed.md"
check 'resume: the noted copy is what the worker got' "$(cat "$noted" 2>/dev/null)" "$spec"
check 'resume: spec stays the original copy' "$(bash "$C" get AB-1 | jq -r .spec)" "$S/specs/AB-1.md"
ctx=$(printf '{"hook_event_name":"SessionStart","source":"compact","cwd":"%s"}' "$T/ws" | bash "$C" reentry \
  | jq -r '.hookSpecificOutput.additionalContext' 2>/dev/null)
has 'reentry after resume: names the noted spec' "$ctx" "$S/specs/AB-1.resumed.md"
# A fresh start later records its own dispatch onto the open facts: its worker got no note.
bash "$C" record AB-1 '{"dispatch":"ctx_fresh","task":"task_fresh"}'
ctx=$(printf '{"cwd":"%s"}' "$T/ws" | bash "$C" reentry | jq -r '.hookSpecificOutput.additionalContext' 2>/dev/null)
has 'reentry after a fresh start: back to the original spec' "$ctx" "$S/specs/AB-1.md"
bash "$C" record AB-1 '{"dispatch":"ctx_new","task":"task_new"}'

# --- a second resume carries the earlier ones
bash "$C" resume AB-1 >/dev/null 2>&1
check 'resume again: both replaced dispatches kept' "$(bash "$C" get AB-1 | jq -r '.resumed | join(",")')" 'ctx_old,ctx_new'
check 'resume again: one note, on the original copy' "$(grep -c '^## Resuming AB-1' "$S/specs/AB-1.resumed.md")" 1

# --- Orca's inbox cannot be read: the note is not silent on what was asked, nor is the command (highness#701)
hasnt 'read: no word of what may be missing' "$spec" 'may be missing here'
fresh; err=$(FAKE_DOWN=1 bash "$C" resume AB-1 2>&1 >/dev/null)
has 'unread: whoever resumes it is told' "$err" 'what its earlier worker asked may be missing'
has 'unread: and so is the new worker' "$(cat "$FAKE_LOG.spec")" 'What was asked may be missing here: Orca could not be read'

# --- the coordinator's own terminal wins over the kept handle
fresh
ORCA_TERMINAL_HANDLE=term_here bash "$C" resume AB-1 >/dev/null 2>&1
has 'resume: --from this terminal when it has one' "$(cat "$FAKE_LOG")" '--from term_here'

# --- refusals: nothing starts, nothing is recorded
refused() { # <name> <want in the error> [env...]
  local name=$1 want=$2 err; shift 2
  fresh
  err=$(env "$@" bash "$C" resume AB-1 2>&1) && no "$name: exit 0"
  has "$name: says why" "$err" "$want"
  if [ -s "$FAKE_LOG" ]; then no "$name: started nothing"; else ok "$name: started nothing"; fi
  check "$name: facts unchanged" "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old
}
echo '{"state":"merged"}' >"$T/prstate"
keep=$(declare -f fresh)
eval "was_$keep"
fresh() { was_fresh; bash "$HERE/../lib/register.sh" log append '{"kind":"report","entry":"AB-1","crew":"worker_done","dispatch":"ctx_old","message":"w1","did":"done"}' >/dev/null; }
refused 'merged PR, its worker reported' 'PR is merged'
eval "$keep"
echo '{"state":"closed"}' >"$T/prstate"
refused 'closed PR' 'PR is closed'
# None recorded, and the branch's closed one is an earlier round's (highness#731): there is something to resume.
echo '{"state":"closed","url":"https://forge/pr/0","ended":"2020-01-01T00:00:00Z"}' >"$T/ended"
jq --arg c "cat '$T/ended' # {{BRANCH}}" '. + {forge: {commands: {pr_view: $c}}}' "$T/user.json" >"$T/user2.json"
fresh; bash "$C" record AB-1 '{"pr":null}'
out=$(HIGHNESS_CONFIG="$T/user2.json" bash "$C" resume AB-1 2>&1); rc=$?
check "an earlier round's closed PR stops no resume" "$rc|$(bash "$C" get AB-1 | jq -r '"\(.dispatch) \(.pr // "none")"')" '0|ctx_new none'
echo '{"state":"open"}' >"$T/prstate"
refused 'live worker' 'not settled' FAKE_LIVE=ctx_old

# --- orphaned: an Orca restart left the workspace with only orphaned terminals, no agent
printf '{"ok":true,"result":{"terminals":[
  {"handle":"t_sh","worktreePath":"%s","connected":true,"writable":true,"agentIdentity":null,"orphaned":true,"preview":"cut \\ud83d"}
]}}' "$T/ws" >"$T/tl.orphan"
printf '{"ok":true,"result":{"terminals":[
  {"handle":"t_sh","worktreePath":"%s","connected":true,"writable":true,"agentIdentity":null,"orphaned":true},
  {"handle":"t_ag","worktreePath":"%s","connected":true,"writable":true,"agentIdentity":"claude","orphaned":true}
]}}' "$T/ws" "$T/ws" >"$T/tl.alive"
fresh
check 'orphaned: a worker Orca counts running is listed live' \
  "$(FAKE_TL="$T/tl.orphan" FAKE_LIVE=ctx_old bash "$C" orphaned)" "$(printf 'AB-1\t%s\tctx_old\tlive' "$T/ws")"
check 'orphaned: a settled one, lost' "$(FAKE_TL="$T/tl.orphan" bash "$C" orphaned | cut -f4)" lost
check 'orphaned: an orphaned agent terminal still runs its session: not listed' \
  "$(FAKE_TL="$T/tl.alive" FAKE_LIVE=ctx_old bash "$C" orphaned)" ''
check 'orphaned: no terminal list, nothing' "$(FAKE_LIVE=ctx_old bash "$C" orphaned; echo "rc=$?")" 'rc=0'
check 'orphaned: no hi plugin, nothing' "$(HI_ORCA_SH="$T/none" FAKE_TL="$T/tl.orphan" bash "$C" orphaned; echo "rc=$?")" 'rc=0'
refused 'live worker, an orphaned agent terminal still runs' 'not settled' FAKE_LIVE=ctx_old FAKE_TL="$T/tl.alive"
fresh
err=$(FAKE_TL="$T/tl.orphan" FAKE_LIVE=ctx_old bash "$C" resume AB-1 2>&1 >/dev/null); rc=$?
check 'orphaned live worker: resume goes ahead' "$rc" 0
has 'orphaned live worker: says why' "$err" 'only orphaned terminals and no agent'
has 'orphaned live worker: a worker started' "$(cat "$FAKE_LOG" 2>/dev/null)" 'orchestration worker-start'
rm -f "$FAKE_LOG"
fresh
err=$(FAKE_FAIL=1 bash "$C" resume AB-1 2>&1) && no 'failed start: exit 0'
has 'failed start: says do not rerun' "$err" 'do not rerun it'
check 'failed start: facts unchanged' "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old
check 'failed start: no noted spec recorded' "$(bash "$C" get AB-1 | jq -r '.resumed_spec // empty')" ''
rm -f "$FAKE_LOG"

fresh; mv "$T/ws" "$T/ws.away"
err=$(bash "$C" resume AB-1 2>&1) && no 'workspace gone: exit 0'
has 'workspace gone: says so' "$err" 'workspace is gone'
[ -s "$FAKE_LOG" ] && no 'workspace gone: started nothing' || ok 'workspace gone: started nothing'
mv "$T/ws.away" "$T/ws"

fresh; mv "$T/ws/.git" "$T/git.away"; git init -q "$T"   # inside another checkout
err=$(bash "$C" resume AB-1 2>&1) && no 'workspace broken: exit 0'
has 'workspace broken: says so' "$err" 'is broken'
[ -s "$FAKE_LOG" ] && no 'workspace broken: started nothing' || ok 'workspace broken: started nothing'
mv "$T/git.away" "$T/ws/.git"; rm -rf "$FAKE_LOG" "$T/.git"

fresh; mv "$S/specs/AB-1.md" "$T/spec.away"
err=$(bash "$C" resume AB-1 2>&1) && no 'no spec copy: exit 0'
has 'no spec copy: says so' "$err" 'no spec copy'
mv "$T/spec.away" "$S/specs/AB-1.md"

err=$(bash "$C" resume AB-9 2>&1) && no 'no facts: exit 0'
has 'no facts: says so' "$err" 'no open facts for AB-9'

# --- an unreadable PR state warns and resumes
fresh; echo 'not json' >"$T/prstate"
err=$(bash "$C" resume AB-1 2>&1 >/dev/null); rc=$?
check 'unknown PR state: resumes' "$rc" 0
has 'unknown PR state: warns' "$err" 'could not read the state'
echo '{"state":"open"}' >"$T/prstate"

# --- highness#110: the lost worker's pane is still open: its own session gets the new Dispatch
# there, relaunched first when it no longer runs. Its transcript is found by the lost Dispatch's
# id in a typed prompt; a tool result that merely mentions the id does not count.
export HI_CLAUDE_DIRS="$T/cfg
$T/cfg2" HI_PROC="$T/proc" FAKE_CFG="$T/cfg" FAKE_PROC="$T/proc"
# The account workers run on (crew.sh account) is $T/cfg; $T/cfg2 is another one.
mkdir -p "$T/cfg" "$T/cfg2" "$T/profiles"
export HI_ORCA_PROFILES="$T/profiles"
jq --arg d "$T/cfg" '.crew.budget.config_dir = $d' "$T/user.json" >"$T/user.json.new" && mv "$T/user.json.new" "$T/user.json"
slug=$(printf '%s' "$T/ws" | sed 's/[^A-Za-z0-9]/-/g')
P="$T/cfg/projects/$slug"
mkdir -p "$P" "$T/av"
transcripts() {
  rm -rf "$P"/*.jsonl "$T/cfg/sessions" "$T/cfg2/sessions" "$T/proc"
  jq -nc '{type: "user", permissionMode: "bypassPermissions", message: {role: "user",
           content: "You are a dispatched worker...\n --task-id task_old --dispatch-id ctx_old --outcome succeeded"}}' >"$P/sid1.jsonl"
  jq -nc '{type: "assistant", message: {model: "opus", content: [{type: "text", text: "ok"}]}}' >>"$P/sid1.jsonl"
  jq -nc '{type: "user", permissionMode: "default", message: {role: "user",
           content: [{type: "tool_result", content: "saw --dispatch-id ctx_old in a log"}]}}' >"$P/sid0.jsonl"
}
running() { # <pid> <session> <pane> [<config dir>]: a live claude of that session in that pane
  local cfg=${4:-$T/cfg}
  mkdir -p "$T/proc/$1" "$cfg/sessions"
  printf 'ORCA_TERMINAL_HANDLE=%s\0' "$3" >"$T/proc/$1/environ"
  jq -nc --argjson p "$1" --arg s "$2" '{pid: $p, sessionId: $s}' >"$cfg/sessions/$1.json"
}
inpane() { # <env...>: resume AB-1 on fresh facts; sets out, rc
  fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"
  out=$(env FAKE_PANE=term_pane ORCA_CLAUDE_AGENT_VIEW_PLUGIN_DIR="$T/av" "$@" bash "$C" resume AB-1 2>&1); rc=$?
}
fellback() { # <name>: a new worker in the workspace, nothing typed into the pane
  has "$1: falls back to a new worker" "$(cat "$FAKE_LOG" 2>/dev/null)" "--worktree path:$T/ws"
  [ -s "$FAKE_LOG.send" ] && no "$1: typed nothing" || ok "$1: typed nothing"
}

# The pane is back at a shell prompt: relaunch, then the Dispatch.
inpane FAKE_START=1
check 'pane: exit 0' "$rc" 0
check 'pane: relaunches its own session, with its permission mode, model and the agent-view plugin' \
  "$(cat "$FAKE_LOG.send" 2>/dev/null)" \
  "terminal send --terminal term_pane --text claude --resume sid1 --plugin-dir '$T/av' --dangerously-skip-permissions --model 'opus' --enter --json"
args=$(cat "$FAKE_LOG" 2>/dev/null)
has 'pane: the new Dispatch goes into that pane' "$args" '--terminal term_pane --run run_aaa111 --from term_coord'
case "$args" in *--worktree*|*--agent*|*--model*) no 'pane: no new agent launch';; *) ok 'pane: no new agent launch';; esac
spec=$(cat "$FAKE_LOG.spec" 2>/dev/null)
has 'pane: the note says the chat is kept' "$spec" 'this
is the same Claude session'
has 'pane: the note names the lost Dispatch' "$spec" 'AB-1 (ctx_old) was lost'
has 'pane: the note carries the rules as they are now' "$spec" '## The rules as they are now'
has 'pane: a kept reply, verbatim' "$spec" '  > Yes, rename it'
case "$spec" in *'THE SPEC BODY'*) no 'pane: the spec is not sent again';; *) ok 'pane: the spec is not sent again';; esac
has 'pane: says which way it went' "$out" 'in its own pane, its chat kept'
check 'pane: records the new dispatch, the pane and the session, keeps the old one' \
  "$(bash "$C" get AB-1 | jq -r '[.dispatch, .task, (.resumed | join(",")), .resumed_in, .session, (.resumed_spec // "-")] | join("|")')" \
  'ctx_new|task_new|ctx_old|term_pane|sid1|-'
check 'pane: the lost escalation is handled' "$(bash "$C" asks)" ''

# The session still runs in its pane (the Dispatch failed under it): only the Dispatch.
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_pane
out=$(FAKE_PANE=term_pane bash "$C" resume AB-1 2>&1); rc=$?
check 'alive in pane: exit 0' "$rc" 0
[ -s "$FAKE_LOG.send" ] && no 'alive in pane: no relaunch' || ok 'alive in pane: no relaunch'
has 'alive in pane: the Dispatch goes into that pane' "$(cat "$FAKE_LOG")" '--terminal term_pane'

# Still running in its pane, but on another account than workers run on: move it first.
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_pane "$T/cfg2"
err=$(FAKE_PANE=term_pane bash "$C" resume AB-1 2>&1) && no 'other account: exit 0'
has 'other account: says move it first' "$err" 'move it first'
[ -s "$FAKE_LOG" ] && no 'other account: started nothing' || ok 'other account: started nothing'
check 'other account: facts unchanged' "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old

# Its account's dir listed in a second letter case, as macOS lets Orca's data dir be (orca, Orca):
# the same account, so the Dispatch goes in (highness#357). Needs a case-insensitive volume.
if [ "$T/cfg" -ef "$T/CFG" ]; then
  for names in 'cfg CFG' 'CFG cfg' CFG; do
    dirs=$(for n in $names; do printf '%s\n' "$T/$n"; done)
    fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_pane
    out=$(HI_CLAUDE_DIRS=$dirs FAKE_PANE=term_pane bash "$C" resume AB-1 2>&1); rc=$?
    check "account dir in two cases ($names): exit 0" "$rc" 0
    has "account dir in two cases ($names): the Dispatch goes into that pane" "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_pane'
  done
else
  echo '  skip: account dir in two cases (a case-sensitive volume)'
fi

# A dialog open in the pane: the Dispatch would answer it.
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_pane
err=$(FAKE_PANE=term_pane FAKE_DIALOG=1 bash "$C" resume AB-1 2>&1) && no 'dialog: exit 0'
has 'dialog: says answer it there' "$err" 'waits on a dialog'
[ -s "$FAKE_LOG" ] && no 'dialog: started nothing' || ok 'dialog: started nothing'
# The same dialog, its pane's preview cut inside an emoji: it used to read as no dialog, and the
# Dispatch was typed into it.
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_pane
err=$(FAKE_PANE=term_pane FAKE_DIALOG=1 FAKE_CUT=1 bash "$C" resume AB-1 2>&1) && no 'dialog, cut preview: exit 0'
has 'dialog, cut preview: still seen' "$err" 'waits on a dialog'
[ -s "$FAKE_LOG" ] && no 'dialog, cut preview: started nothing' || ok 'dialog, cut preview: started nothing'
# The dialog still blocked by `worktree ps`: refused as well.
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_pane
err=$(FAKE_PANE=term_pane FAKE_DIALOG=1 FAKE_PS_STATE=blocked bash "$C" resume AB-1 2>&1) && no 'dialog, ps blocked: exit 0'
has 'dialog, ps blocked: says answer it there' "$err" 'waits on a dialog'
[ -s "$FAKE_LOG" ] && no 'dialog, ps blocked: started nothing' || ok 'dialog, ps blocked: started nothing'
# A dialog dismissed with Esc (highness#171): Orca keeps agentWait until the next hook, and only
# programStatus drops to idle. No dialog is on screen: the Dispatch goes in.
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_pane
out=$(FAKE_PANE=term_pane FAKE_DIALOG=1 FAKE_PS_STATE=idle bash "$C" resume AB-1 2>&1); rc=$?
check 'stale agentWait after Esc: exit 0' "$rc" 0
has 'stale agentWait after Esc: the Dispatch goes into that pane' "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_pane'

# Fallbacks to a new worker: today's behaviour.
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 4242 sid1 term_other
FAKE_PANE=term_pane bash "$C" resume AB-1 >/dev/null 2>&1
fellback 'session runs in another pane'
fresh; transcripts; rm -f "$FAKE_LOG.send"; running 5151 sid9 term_pane
FAKE_PANE=term_pane bash "$C" resume AB-1 >/dev/null 2>&1
fellback 'another session runs in the pane'
# Its pane gone and no new terminal to be had (Orca refused the create): a new worker.
inpane FAKE_START=1 FAKE_PANE_GONE=1
fellback 'pane gone, no new terminal'
has 'pane gone, no new terminal: it asked for one' "$(cat "$FAKE_LOG.create" 2>/dev/null)" "--worktree path:$T/ws"
inpane FAKE_START=1 FAKE_PANE_GONE=closed
fellback 'pane closed (Orca still answers for it, disconnected), no new terminal'

# --- highness#67: its pane closed, the session is resumed in a new terminal of its workspace,
# on the account workers run on, instead of a new worker that starts over on the whole spec.
inpane FAKE_START=1 FAKE_PANE_GONE=closed FAKE_CREATE=1
check 'new terminal: exit 0' "$rc" 0
check 'new terminal: in its workspace, kept open, its own session relaunched on the workers'"'"' account' \
  "$(cat "$FAKE_LOG.create" 2>/dev/null)" \
  "terminal create --worktree path:$T/ws --keep-open --title AB-1 (resumed) --command CLAUDE_CONFIG_DIR='$T/cfg' claude --resume sid1 --plugin-dir '$T/av' --dangerously-skip-permissions --model 'opus' --json"
[ -s "$FAKE_LOG.send" ] && no 'new terminal: typed nothing into a pane' || ok 'new terminal: typed nothing into a pane'
args=$(cat "$FAKE_LOG" 2>/dev/null)
has 'new terminal: the new Dispatch goes into it' "$args" '--terminal term_new --run run_aaa111 --from term_coord'
case "$args" in *--worktree*|*--agent*) no 'new terminal: no new agent launch';; *) ok 'new terminal: no new agent launch';; esac
case "$(cat "$FAKE_LOG.spec" 2>/dev/null)" in *'THE SPEC BODY'*) no 'new terminal: the spec is not sent again';; *) ok 'new terminal: the spec is not sent again';; esac
has 'new terminal: says which way it went' "$out" 'in a new terminal of its workspace, its chat kept'
check 'new terminal: records the new dispatch, the pane and the session' \
  "$(bash "$C" get AB-1 | jq -r '[.dispatch, (.resumed | join(",")), .resumed_in, .session] | join("|")')" 'ctx_new|ctx_old|term_new|sid1'

# highness-91: workers run on Claude Code's default ~/.claude (Orca has no active account): no
# CLAUDE_CONFIG_DIR, which would make Claude read ~/.claude/.claude.json, a second global config.
mkdir -p "$T/home"; ln -sfn "$T/cfg" "$T/home/.claude"
jq --arg d "$T/home/.claude/" '.crew.budget.config_dir = $d' "$T/user.json" >"$T/user.json.new" && mv "$T/user.json.new" "$T/user.json"
inpane FAKE_START=1 FAKE_PANE_GONE=closed FAKE_CREATE=1 HOME="$T/home"
check 'new terminal on the default ~/.claude: exit 0' "$rc" 0
check 'new terminal on the default ~/.claude: no CLAUDE_CONFIG_DIR' \
  "$(cat "$FAKE_LOG.create" 2>/dev/null)" \
  "terminal create --worktree path:$T/ws --keep-open --title AB-1 (resumed) --command claude --resume sid1 --plugin-dir '$T/av' --dangerously-skip-permissions --model 'opus' --json"
jq --arg d "$T/cfg" '.crew.budget.config_dir = $d' "$T/user.json" >"$T/user.json.new" && mv "$T/user.json.new" "$T/user.json"

# Opened, but the session never seen running there: stop, start nothing beside it.
inpane FAKE_PANE_GONE=closed FAKE_CREATE=1 HI_RESUME_START_WAIT=1
[ "$rc" != 0 ] && ok 'new terminal, unconfirmed: exit non-zero' || no 'new terminal, unconfirmed: exit non-zero'
has 'new terminal, unconfirmed: says look at the pane' "$out" "pane term_new"
[ -s "$FAKE_LOG" ] && no 'new terminal, unconfirmed: started nothing' || ok 'new terminal, unconfirmed: started nothing'

# highness#730: Orca did it and its answer was lost: never a second worker beside that session.
for lost in none runtime_timeout; do
  inpane FAKE_START=1 FAKE_PANE_GONE=closed FAKE_CREATE=1 FAKE_LOST=$lost
  check "the terminal's answer lost ($lost): the session is seen, exit 0, no new terminal or worker" "$rc $(wc -l <"$FAKE_LOG.create" | tr -d ' ')" '0 1'
  has "the terminal's answer lost ($lost): the Dispatch goes to it" "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_new'
  inpane FAKE_START=1 FAKE_LOST=$lost
  check "the typed line's answer lost ($lost): the session is seen, exit 0" "$rc" 0
  has "the typed line's answer lost ($lost): the Dispatch goes to it" "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_pane'
done
inpane FAKE_LOST=runtime_timeout HI_RESUME_START_WAIT=1
check 'the typed line never arrived, and no clear no: no new worker' "$rc $([ -s "$FAKE_LOG" ] && echo started || echo none)" '2 none'

# Its pane gone, but the session runs in another Orca pane (Orca's restart reopened it there, or
# the unconfirmed start above came up late): the Dispatch goes there, nothing opened or typed.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; running 4242 sid1 term_moved
out=$(FAKE_PANE=term_pane FAKE_PANE_GONE=1 FAKE_CREATE=1 bash "$C" resume AB-1 2>&1); rc=$?
check 'runs in a new pane: exit 0' "$rc" 0
has 'runs in a new pane: the Dispatch goes there' "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_moved'
[ -s "$FAKE_LOG.create" ] || [ -s "$FAKE_LOG.send" ] && no 'runs in a new pane: opened and typed nothing' || ok 'runs in a new pane: opened and typed nothing'
has 'runs in a new pane: says which way it went' "$out" 'in the pane it runs in now'

# Its pane gone and the session runs outside Orca (no terminal handle): a new worker, nothing typed.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; running 4242 sid1 ''
FAKE_PANE=term_pane FAKE_PANE_GONE=1 FAKE_CREATE=1 bash "$C" resume AB-1 >/dev/null 2>&1
fellback 'runs outside Orca'
[ -s "$FAKE_LOG.create" ] && no 'runs outside Orca: opened nothing' || ok 'runs outside Orca: opened nothing'
fresh; transcripts; rm -f "$FAKE_LOG.send" "$P/sid1.jsonl"
out=$(FAKE_PANE=term_pane FAKE_START=1 bash "$C" resume AB-1 2>&1)
fellback 'no session found (a tool result naming the Dispatch is not its prompt)'
has 'no session found: says it starts a new worker' "$out" 'starting a new worker'

# Relaunched, but never seen running: stop, start nothing beside it.
inpane HI_RESUME_START_WAIT=1
[ "$rc" != 0 ] && ok 'unconfirmed relaunch: exit non-zero' || no 'unconfirmed relaunch: exit non-zero'
has 'unconfirmed relaunch: says look at the pane' "$out" 'look at the pane'
[ -s "$FAKE_LOG" ] && no 'unconfirmed relaunch: started nothing' || ok 'unconfirmed relaunch: started nothing'
check 'unconfirmed relaunch: facts unchanged' "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old

# --- highness#324: a question of Claude Code's that only the person may answer (an account switch
# brings them up) waits in the pane. Orca reports none of it (agentWait is null); the screen does.
export HI_SCREEN_GAP=0
cat >"$T/account.scr" <<'EOF'
▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
  This session belongs to another account

  Started as    another account
  Logged in as  new@x (Org)

  ❯ Exit Claude Code
    Change login
    Copy to new@x (Org) and continue

  enter to confirm · esc to exit
EOF
cat >"$T/trust.scr" <<'EOF'
────────────────────────────────
 Accessing workspace:
 /w/repo
 Quick safety check: Is this a project you created or one you trust?
 ❯ No, exit
   Yes, I trust this folder
 enter to confirm · esc to cancel
EOF
asked() { # <name> <the question's words>: refused over a question: nothing started, facts kept
  check "$1: exit 2" "$rc" 2
  has "$1: names the question" "$out" "$2"
  has "$1: names the pane" "$out" "${3:-term_pane}"
  case "$out" in *'got a new Dispatch'*) no "$1: no Dispatch claimed" ;; *) ok "$1: no Dispatch claimed" ;; esac
  [ -s "$FAKE_LOG" ] && no "$1: started nothing" || ok "$1: started nothing"
  check "$1: facts unchanged" "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old
}
typed_nothing() { [ -s "$FAKE_LOG.send" ] && no "$1: typed nothing into it" || ok "$1: typed nothing into it"; }

fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; running 4242 sid1 term_pane
out=$(FAKE_PANE=term_pane FAKE_SCREEN="$T/account.scr" bash "$C" resume AB-1 2>&1); rc=$?
asked 'account question, session running' 'This session belongs to another account'
typed_nothing 'account question, session running'
# The session has no status file (folder trust comes before it), so it reads as not running: the
# relaunch line and its Enter would answer the question.
# The session is not listed yet (it starts, or waits on folder trust): the terminal is known by its being new.
tl() { jq -nc --arg p "$T/ws" '{ok: true, result: {terminals: ($ARGS.positional | map({handle: ., connected: true, writable: true, worktreePath: $p, title: "t"}))}}' --args "$@" >"$T/tl.now"; }
lost_again() { # <env...>: resume once more; <exit> <terminals asked for> <worker>
  rm -f "$FAKE_LOG" "$FAKE_LOG.create" "$FAKE_LOG.send"
  env FAKE_PANE=term_pane FAKE_PANE_GONE=closed FAKE_CREATE=1 HI_RESUME_START_WAIT=1 "$@" bash "$C" resume AB-1 >"$T/again.out" 2>&1; rc=$?
  printf '%s %s %s %s\n' "$rc" "$(cat "$FAKE_LOG.create" 2>/dev/null | wc -l | tr -d ' ')" "$([ -s "$FAKE_LOG" ] && echo started || echo none)" "$([ -s "$FAKE_LOG.send" ] && echo typed || echo -)"
}
tl term_mine; inpane FAKE_PANE_GONE=closed FAKE_CREATE=1 FAKE_LOST=none FAKE_TL="$T/tl.now" HI_RESUME_START_WAIT=1
check 'its answer lost, no session seen: no new worker' "$rc $([ -s "$FAKE_LOG" ] && echo started || echo none)" '2 none'
has 'and says where to look' "$out" "look at the workspace $T/ws"
tl term_mine term_other
check 'the next resume, a terminal more there: nothing opened, typed or started' "$(lost_again FAKE_TL="$T/tl.now")" '2 0 none -'
has 'and it names that terminal' "$(cat "$T/again.out")" 'term_other'
check 'the next resume, Orca lists no terminals: the same' "$(lost_again)" '2 0 none -'
tl term_mine
check 'the next resume, none more: a terminal is opened' "$(lost_again FAKE_TL="$T/tl.now" FAKE_START=1)" '0 1 started -'
check 'and that is over' "$(bash "$C" get AB-1 | jq -r '.reopening // "none"')" none
inpane FAKE_LOST=runtime_timeout HI_RESUME_START_WAIT=1
check 'the typed line never arrived, and no clear no: no new worker' "$rc $([ -s "$FAKE_LOG" ] && echo started || echo none)" '2 none'

# Its pane gone, but the session runs in another Orca pane (Orca's restart reopened it there, or
# the unconfirmed start above came up late): the Dispatch goes there, nothing opened or typed.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; running 4242 sid1 term_moved
out=$(FAKE_PANE=term_pane FAKE_PANE_GONE=1 FAKE_CREATE=1 bash "$C" resume AB-1 2>&1); rc=$?
check 'runs in a new pane: exit 0' "$rc" 0
has 'runs in a new pane: the Dispatch goes there' "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_moved'
[ -s "$FAKE_LOG.create" ] || [ -s "$FAKE_LOG.send" ] && no 'runs in a new pane: opened and typed nothing' || ok 'runs in a new pane: opened and typed nothing'
has 'runs in a new pane: says which way it went' "$out" 'in the pane it runs in now'

# Its pane gone and the session runs outside Orca (no terminal handle): a new worker, nothing typed.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; running 4242 sid1 ''
FAKE_PANE=term_pane FAKE_PANE_GONE=1 FAKE_CREATE=1 bash "$C" resume AB-1 >/dev/null 2>&1
fellback 'runs outside Orca'
[ -s "$FAKE_LOG.create" ] && no 'runs outside Orca: opened nothing' || ok 'runs outside Orca: opened nothing'
fresh; transcripts; rm -f "$FAKE_LOG.send" "$P/sid1.jsonl"
out=$(FAKE_PANE=term_pane FAKE_START=1 bash "$C" resume AB-1 2>&1)
fellback 'no session found (a tool result naming the Dispatch is not its prompt)'
has 'no session found: says it starts a new worker' "$out" 'starting a new worker'

# Relaunched, but never seen running: stop, start nothing beside it.
inpane HI_RESUME_START_WAIT=1
[ "$rc" != 0 ] && ok 'unconfirmed relaunch: exit non-zero' || no 'unconfirmed relaunch: exit non-zero'
has 'unconfirmed relaunch: says look at the pane' "$out" 'look at the pane'
[ -s "$FAKE_LOG" ] && no 'unconfirmed relaunch: started nothing' || ok 'unconfirmed relaunch: started nothing'
check 'unconfirmed relaunch: facts unchanged' "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old

# --- highness#324: a question of Claude Code's that only the person may answer (an account switch
# brings them up) waits in the pane. Orca reports none of it (agentWait is null); the screen does.
export HI_SCREEN_GAP=0
cat >"$T/account.scr" <<'EOF'
▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
  This session belongs to another account

  Started as    another account
  Logged in as  new@x (Org)

  ❯ Exit Claude Code
    Change login
    Copy to new@x (Org) and continue

  enter to confirm · esc to exit
EOF
cat >"$T/trust.scr" <<'EOF'
────────────────────────────────
 Accessing workspace:
 /w/repo
 Quick safety check: Is this a project you created or one you trust?
 ❯ No, exit
   Yes, I trust this folder
 enter to confirm · esc to cancel
EOF
asked() { # <name> <the question's words>: refused over a question: nothing started, facts kept
  check "$1: exit 2" "$rc" 2
  has "$1: names the question" "$out" "$2"
  has "$1: names the pane" "$out" "${3:-term_pane}"
  case "$out" in *'got a new Dispatch'*) no "$1: no Dispatch claimed" ;; *) ok "$1: no Dispatch claimed" ;; esac
  [ -s "$FAKE_LOG" ] && no "$1: started nothing" || ok "$1: started nothing"
  check "$1: facts unchanged" "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old
}
typed_nothing() { [ -s "$FAKE_LOG.send" ] && no "$1: typed nothing into it" || ok "$1: typed nothing into it"; }

fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; running 4242 sid1 term_pane
out=$(FAKE_PANE=term_pane FAKE_SCREEN="$T/account.scr" bash "$C" resume AB-1 2>&1); rc=$?
asked 'account question, session running' 'This session belongs to another account'
typed_nothing 'account question, session running'
# The session has no status file (folder trust comes before it), so it reads as not running: the
# relaunch line and its Enter would answer the question.
# The session is not listed yet (it starts, or waits on folder trust): the terminal is known by its being new.
tl() { jq -nc --arg p "$T/ws" '{ok: true, result: {terminals: ($ARGS.positional | map({handle: ., connected: true, writable: true, worktreePath: $p, title: "t"}))}}' --args "$@" >"$T/tl.now"; }
tl term_mine; inpane FAKE_PANE_GONE=closed FAKE_CREATE=1 FAKE_LOST=none FAKE_TL="$T/tl.now"
check 'its answer lost, no session yet: no new worker' "$rc $([ -s "$FAKE_LOG" ] && echo started || echo none)" '2 none'
tl term_mine term_new; : >"$FAKE_LOG.create"
FAKE_PANE=term_pane FAKE_PANE_GONE=closed FAKE_CREATE=1 FAKE_TL="$T/tl.now" FAKE_SCREEN="$T/trust.scr" bash "$C" resume AB-1 >"$T/again.out" 2>&1; rc=$?
check 'the next resume, a question on that terminal: no second terminal, no new worker' "$rc $(wc -l <"$FAKE_LOG.create" | tr -d ' ') $([ -s "$FAKE_LOG" ] && echo started || echo none)" '2 0 none'
has 'and it names that terminal' "$(cat "$T/again.out")" 'term_new'
inpane FAKE_START=1 FAKE_SCREEN="$T/trust.scr"
asked 'trust question, session not listed' 'folder-trust'
typed_nothing 'trust question, session not listed'
# No session to be found at all: no second worker beside the question either.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create" "$P/sid1.jsonl"
out=$(FAKE_PANE=term_pane FAKE_SCREEN="$T/account.scr" bash "$C" resume AB-1 2>&1); rc=$?
asked 'account question, no session found' 'This session belongs to another account'
# The relaunch brings the question up: said at once, not after the whole wait for the session.
# What it waits for, not how long it took, so a loaded box changes nothing (highness#482): a stand-in
# sleep notes the seconds asked for once the relaunch line is typed, and returns at once.
mkdir -p "$T/nosleep"; export WAITED="$T/waited"; rm -f "$WAITED"
cat >"$T/nosleep/sleep" <<'EOF'
#!/bin/sh
[ ! -s "$FAKE_LOG.send" ] || printf '%s\n' "$1" >>"$WAITED"
EOF
chmod +x "$T/nosleep/sleep"
inpane PATH="$T/nosleep:$PATH" FAKE_SCREEN_SENT="$T/trust.scr" HI_RESUME_START_WAIT=60
asked 'relaunched onto folder trust' 'folder-trust'
check 'relaunched onto folder trust: no wait after the relaunch' "$(cat "$WAITED" 2>/dev/null)" ''
inpane PATH="$T/nosleep:$PATH" HI_RESUME_START_WAIT=3
check 'relaunched, no question: it does wait' "$(tr '\n' ' ' <"$WAITED" 2>/dev/null)" '1 1 1 '
inpane FAKE_START=1 FAKE_SCREEN_SENT="$T/account.scr"
asked 'relaunched, listed, on the account question' 'This session belongs to another account'
inpane FAKE_START=1 FAKE_PANE_GONE=closed FAKE_CREATE=1 FAKE_SCREEN_SENT="$T/account.scr"
asked 'new terminal on the account question' 'This session belongs to another account' term_new
# Run again while it still waits, and once more when it was answered: that same terminal, no second copy.
again() { out=$(FAKE_PANE=term_pane FAKE_PANE_GONE=closed FAKE_CREATE=1 FAKE_SCREEN_SENT="$1" HI_RESUME_START_WAIT=1 bash "$C" resume AB-1 2>&1); rc=$?; }
inpane FAKE_PANE_GONE=closed FAKE_CREATE=1 FAKE_SCREEN_SENT="$T/trust.scr"
asked 'new terminal on the folder trust' 'folder-trust' term_new
again "$T/trust.scr"
check 'run again while it waits: refused, no second terminal' "$rc $(grep -c . "$FAKE_LOG.create")" '2 1'
: >"$FAKE_LOG.send"; again ''   # the person chose "No, exit": a shell is left, which has no account of its own
has 'run again after "No, exit": relaunched there on the account' "$(cat "$FAKE_LOG.send")" "--terminal term_new --text CLAUDE_CONFIG_DIR='$T/cfg' claude --resume sid1"
running 4343 sid1 term_new; again ''
check 'run again once answered: the Dispatch goes there, no second terminal' "$rc $(grep -c . "$FAKE_LOG.create") $(grep -c -- '--terminal term_new' "$FAKE_LOG")" '0 1 1'

# Orca answered ok, but did not see the turn start: the Dispatch exists and is recorded, the brief
# is not called delivered. Its warning on stderr does not break the receipt (item 4).
unseen() { # <name>
  check "$1: its own exit code" "$rc" 5
  case "$out" in *'jq: '*) no "$1: no jq error" ;; *) ok "$1: no jq error" ;; esac
  case "$out" in *'got a new Dispatch'*) no "$1: not called delivered" ;; *) ok "$1: not called delivered" ;; esac
  has "$1: says not to send it again" "$out" 'do not'
  check "$1: the new Dispatch is recorded" "$(bash "$C" get AB-1 | jq -r '[.dispatch, .task, (.resumed | join(","))] | join("|")')" 'ctx_new|task_new|ctx_old'
}
W='turn_start_unobserved: task typed in; the worker may still be starting. Don'"'"'t resend.'
inpane FAKE_START=1 FAKE_STATE=outcome_unknown FAKE_WARN="$W"
unseen 'turn start unobserved'
has 'turn start unobserved: what Orca said' "$out" 'turn_start_unobserved'
inpane FAKE_START=1 FAKE_STATE=outcome_unknown FAKE_WARN="$W" FAKE_SCREEN_STARTED="$T/account.scr"
unseen 'the question came up on the send'
has 'the question came up on the send: named' "$out" 'This session belongs to another account'
has 'the question came up on the send: its pane' "$out" 'term_pane'
has 'the question came up on the send: how to give it the brief after' "$out" "orchestration send --to 'dispatch:ctx_new'"
has 'and that names its Task and its spec' "$out" "Task task_new, Dispatch ctx_new. Your brief did not reach you. Read $S/specs/AB-1.note.md"
has 'and that file is the note it was sent, the kept answer in it' "$(cat "$S/specs/AB-1.note.md")" '  > Yes, rename it'
inpane FAKE_START=1 FAKE_STATE=starting FAKE_WARN='agent_not_ready: the agent is still starting'
unseen 'agent not ready'
inpane FAKE_START=1 FAKE_STATE=starting FAKE_WARN='agent_not_ready: the agent is still starting' FAKE_SCREEN_STARTED="$T/account.scr"
has 'still starting, a question on its pane: named' "$out" 'This session belongs to another account'
hasnt 'still starting: Orca gives the brief itself, so no command gives it twice' "$out" 'orchestration send --to'
inpane FAKE_START=1 FAKE_STATE=outcome_unknown FAKE_LIVE=ctx_new=starting FAKE_SCREEN_STARTED="$T/account.scr"
hasnt 'its answer lost, and Orca says it is still starting: the same' "$out" 'orchestration send --to'
mkdir -p "$S/../held"; HM=$(jq -cn --arg w "$(bash "$C" get AB-1 | jq -r '.workspace | if type == "object" then .path else . end | sub("^[^/]*::"; "")')" '{workspace: $w, session: "sid1", key: "AB-1", via: "crew"}'); echo "$HM" >"$S/../held/1.json"
inpane FAKE_START=1 FAKE_HELD="$S/../held"
check 'its pause is gone while the session opened again comes up' "$rc $(cat "$FAKE_LOG.held")" '0 '
inpane FAKE_START=1 FAKE_STATE=
unseen 'a receipt with no state'
fresh; rm -rf "$T/proc" "$P"/*.jsonl; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"
out=$(FAKE_STATE=outcome_unknown FAKE_WARN="$W" bash "$C" resume AB-1 2>&1); rc=$?
unseen 'a new worker, unobserved'
check 'a new worker, unobserved: stdout is the receipt alone' \
  "$(fresh; FAKE_STATE=outcome_unknown FAKE_WARN="$W" bash "$C" resume AB-1 2>/dev/null | jq -r .result.dispatchId)" ctx_new
# A warning beside a turn Orca did see start changes nothing.
inpane FAKE_START=1 FAKE_WARN='something else'
check 'ready, with a warning: exit 0' "$rc" 0
case "$out" in *'jq: '*) no 'ready, with a warning: no jq error' ;; *) ok 'ready, with a warning: no jq error' ;; esac

# The person chose "Copy … and continue": the same chat runs on in that pane under a new session
# id. Resume after that gives it the Dispatch; it starts no second worker beside it.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"
cp "$P/sid1.jsonl" "$P/sid2copy.jsonl"; running 4242 sid2copy term_pane
out=$(FAKE_PANE=term_pane bash "$C" resume AB-1 2>&1); rc=$?
check 'copied session in the pane: exit 0' "$rc" 0
has 'copied session in the pane: the Dispatch goes there' "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_pane'
check 'copied session in the pane: recorded' "$(bash "$C" get AB-1 | jq -r .session)" sid2copy
# Neither runs: the copy, written to last, is the one to relaunch.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"
cp "$P/sid1.jsonl" "$P/sid0copy.jsonl"; mv "$P/sid1.jsonl" "$P/sid00.jsonl"; touch -t 202001010000 "$P/sid00.jsonl"
out=$(FAKE_PANE=term_pane HI_RESUME_START_WAIT=0 bash "$C" resume AB-1 2>&1)
has 'copied session, neither runs: the later one is relaunched' "$(cat "$FAKE_LOG.send" 2>/dev/null)" '--resume sid0copy'
# The Dispatch lost to the question never reached the session: an earlier one still finds it.
fresh; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; running 4242 sid1 term_pane
bash "$C" record AB-1 '{"dispatch":"ctx_eaten","resumed":["ctx_old"],"orgs":{"ctx_old":"org-1","ctx_eaten":"org-1"}}'
out=$(FAKE_NEWEST=ctx_eaten FAKE_PANE=term_pane bash "$C" resume AB-1 2>&1); rc=$?
has 'the lost brief never reached the chat: its session is still found' "$(cat "$FAKE_LOG" 2>/dev/null)" '--terminal term_pane'

# The relaunch under the new account carries over the folder trust the person already gave.
if command -v git >/dev/null; then
  wsp=$(cd "$T/ws" && pwd -P)
  jq -n --arg k "$wsp" '{projects: {($k): {hasTrustDialogAccepted: true}}}' >"$T/cfg2/.claude.json"
  echo '{"projects":{}}' >"$T/cfg/.claude.json"
  inpane FAKE_START=1 CLAUDE_CONFIG_DIR="$T/cfg2"
  check 'relaunch: the person'"'"'s folder trust is there first' \
    "$(jq -r --arg k "$wsp" '.projects[$k].hasTrustDialogAccepted // false' "$T/cfg/.claude.json")" true
  echo '{"projects":{}}' >"$T/cfg/.claude.json"; echo '{"projects":{}}' >"$T/cfg2/.claude.json"
  inpane FAKE_START=1 CLAUDE_CONFIG_DIR="$T/cfg2" HOME="$T/home"
  check 'relaunch: trust nobody gave is not made' "$(jq -c .projects "$T/cfg/.claude.json")" '{}'
  # The answer to "Allow external CLAUDE.md file imports?" too, yes, no or none (highness#353).
  for a in 'true true [true,true]' 'false true [false,true]' 'false false [null,null]'; do
    read -r yes shown want <<<"$a"
    echo '{"projects":{}}' >"$T/cfg/.claude.json"
    jq -n --arg k "$wsp" --argjson y "$yes" --argjson s "$shown" \
      '{projects: {($k): {hasClaudeMdExternalIncludesApproved: $y, hasClaudeMdExternalIncludesWarningShown: $s}}}' >"$T/cfg2/.claude.json"
    inpane FAKE_START=1 CLAUDE_CONFIG_DIR="$T/cfg2" HOME="$T/home"
    check "relaunch: imports approved $yes, shown $shown" \
      "$(jq -c --arg k "$wsp" '.projects[$k] // {} | [.hasClaudeMdExternalIncludesApproved, .hasClaudeMdExternalIncludesWarningShown]' "$T/cfg/.claude.json")" "$want"
  done
fi

# Orca counts the worker running and sees no agent in its orphaned workspace, but a Claude still
# runs in one of its terminals: refuse, start nothing beside it.
fresh; rm -rf "$T/proc" "$T/cfg/sessions" "$FAKE_LOG"; running 6161 sid7 t_sh
err=$(FAKE_TL="$T/tl.orphan" FAKE_LIVE=ctx_old bash "$C" resume AB-1 2>&1) && no 'orphaned, a Claude still runs: exit 0'
has 'orphaned, a Claude still runs: says so' "$err" 'still runs in one of them'
[ -s "$FAKE_LOG" ] && no 'orphaned, a Claude still runs: started nothing' || ok 'orphaned, a Claude still runs: started nothing'
check 'orphaned, a Claude still runs: facts unchanged' "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_old
rm -rf "$T/proc/6161" "$T/cfg/sessions/6161.json"

# --- effort (highness#490): the recorded one, whatever crew.effort says now
jq '.crew.effort = "high"' "$T/user.json" >"$T/user.new" && mv "$T/user.new" "$T/user.json"
eff() { fresh; bash "$C" record AB-1 "$1"; transcripts; rm -f "$FAKE_LOG.send" "$FAKE_LOG.create"; }
eff '{"effort":"low"}'
env FAKE_PANE=term_pane FAKE_START=1 bash "$C" resume AB-1 >/dev/null 2>&1
has 'pane: relaunched at its effort' "$(cat "$FAKE_LOG.send" 2>/dev/null)" "--model 'opus' --effort 'low' --enter"
hasnt 'pane: none on the Dispatch, Orca refuses it with --terminal' "$(cat "$FAKE_LOG")" '--effort'
eff '{"effort":"low","model":""}'
env FAKE_PANE=term_pane FAKE_START=1 bash "$C" resume AB-1 >/dev/null 2>&1
has 'pane: an effort with no model needs none' "$(cat "$FAKE_LOG.send" 2>/dev/null)" "--dangerously-skip-permissions --effort 'low' --enter"
eff '{"effort":"low"}'; rm -rf "$P"/*.jsonl
bash "$C" resume AB-1 >/dev/null 2>&1
has 'new worker: the recorded effort, not crew.effort' "$(cat "$FAKE_LOG")" '--model opus --effort low'
check 'resume: the effort stays in the facts' "$(bash "$C" get AB-1 | jq -r .effort)" low
eff '{}'; rm -rf "$P"/*.jsonl
bash "$C" resume AB-1 >/dev/null 2>&1
hasnt 'new worker: none recorded, none passed' "$(cat "$FAKE_LOG")" '--effort'
# The ticket's own model (highness#552), whatever crew.model says now.
eff '{"model":"claude-sonnet-5-6","effort":"medium"}'
env FAKE_PANE=term_pane FAKE_START=1 bash "$C" resume AB-1 >/dev/null 2>&1
has 'pane: relaunched on its model' "$(cat "$FAKE_LOG.send" 2>/dev/null)" "--model 'claude-sonnet-5-6' --effort 'medium' --enter"
eff '{"model":"claude-sonnet-5-6","effort":"medium"}'; rm -rf "$P"/*.jsonl
bash "$C" resume AB-1 >/dev/null 2>&1
has 'new worker: the recorded model, not crew.model' "$(cat "$FAKE_LOG")" '--model claude-sonnet-5-6 --effort medium'
eff '{"effort":"bogus"}'
out=$(env FAKE_PANE=term_pane FAKE_START=1 bash "$C" resume AB-1 2>&1); check 'a wrong recorded effort: refused' "$?" 2
check 'a wrong recorded effort: nothing typed or started' "$(cat "$FAKE_LOG.send" "$FAKE_LOG" 2>/dev/null)" ''

# The root lets workers merge: so it says again, unless the ticket's clone says never (highness#616).
[ ! -f "$HIGHNESS_CONFIG" ] || cp "$HIGHNESS_CONFIG" "$T/cfg.616"
printf '{"crew":{"merge":"on_green"}}' >"$HIGHNESS_CONFIG"
fresh; bash "$C" resume AB-1 >/dev/null 2>&1
has 'resume: the root lets it merge' "$(cat "$FAKE_LOG.spec" 2>/dev/null)" '- Merge your own pull request'
mkdir -p "$T/ws/.claude"; printf '{"crew":{"merge":"never"}}' >"$T/ws/.claude/highness.json"
fresh; bash "$C" resume AB-1 >/dev/null 2>&1
has "resume: the clone's own never holds" "$(cat "$FAKE_LOG.spec" 2>/dev/null)" "- Never merge. That is a person's call."
rm -rf "$T/ws/.claude" "$HIGHNESS_CONFIG"
[ ! -f "$T/cfg.616" ] || mv "$T/cfg.616" "$HIGHNESS_CONFIG"

exit $fail
