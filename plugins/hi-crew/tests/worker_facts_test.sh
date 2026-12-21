#!/usr/bin/env bash
# A worker's facts read from Orca (crew.sh get/list, worker_facts; highness#442 step 2): the task,
# run, workspace and terminal come from Orca's answer about the ticket's dispatch, with
# `worker_read` saying when and where they were read. When Orca does not answer, the last known
# copy stays readable, labelled with that time and source, never as current; a read writes nothing
# to the entry, so a fact recorded meanwhile is never lost. Against a fake Orca.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap '[ -n "${KEEP:-}" ] && echo "kept $T" || rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" FAKE_LOG="$T/calls" DOWN="$T/down"
unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID HI_WORKER_TTL HI_WORKER_READ
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# Fake Orca: down while $DOWN exists (no answer, as a stopped runtime); worker-show answers for
# ctx_a1 and ctx_b2, not found for anything else; worker-list for run_r1 lists ctx_a1 only.
mkdir -p "$T/bin"
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
printf '%s %s %s\n' "$1" "$2" "$4" >>"$FAKE_LOG"
[ -e "$DOWN" ] && { echo 'error: Orca runtime is not running' >&2; exit 1; }
case "$1 $2" in
  "orchestration worker-show")
    case "$4" in
      ctx_a1) echo '{"ok":true,"result":{"dispatchId":"ctx_a1","taskId":"task_a1","runId":"run_r1","state":"ready","stage":"input_accepted","liveness":"live","terminal":"term_a","workspace":"repo::/ws/a-orca"}}' ;;
      ctx_b2) echo '{"ok":true,"result":{"dispatchId":"ctx_b2","taskId":"task_b2","runId":"run_r1","state":"succeeded","liveness":"live","terminal":"term_b","workspace":"repo::/ws/b"}}' ;;
      *) echo '{"ok":false,"error":{"code":"dispatch_not_found","message":"not found"}}'; exit 1 ;;
    esac ;;
  "orchestration worker-list")
    echo '{"ok":true,"result":{"workers":[{"dispatchId":"ctx_a1","taskId":"task_a1","state":"ready","liveness":"live","terminal":"term_a","workspace":"repo::/ws/a-orca"}]}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$T/bin/fakeorca"
export ORCA_CLI_COMMAND="$T/bin/fakeorca"
f() { printf '%s' "$1" | jq -r "$2"; }
calls() { grep -c "$1" "$FAKE_LOG" 2>/dev/null || :; }

bash "$C" record A-1 '{"dispatch":"ctx_a1","task":"task_old","run":"run_r1","workspace":"/ws/a-start"}' 2>/dev/null
entry=$(cat "$T/state/register/A-1.json")

echo '-- Orca answers: its values, current'
t=$(bash "$C" get A-1)
check 'the workspace is Orca'"'"'s' "$(f "$t" .workspace)" 'repo::/ws/a-orca'
check 'the task is Orca'"'"'s' "$(f "$t" .task)" 'task_a1'
check 'the terminal comes from Orca' "$(f "$t" .terminal)" 'term_a'
check 'read now: current, from orca' "$(f "$t" '.worker_read | "\(.current) \(.source) \(.state) \(.liveness)"')" 'true orca ready live'
at=$(f "$t" .worker_read.at)
check 'a read writes nothing to the entry' "$(cat "$T/state/register/A-1.json")" "$entry"

echo '-- inside the ttl: not asked again'
: >"$FAKE_LOG"; bash "$C" get A-1 >/dev/null
check 'a second get within the ttl asks Orca nothing' "$(calls worker-show)" 0

echo '-- Orca down: the last known copy, labelled'
touch "$DOWN"; : >"$FAKE_LOG"
t=$(HI_WORKER_TTL=0 bash "$C" get A-1); rc=$?
check 'get still answers' "$rc" 0
check 'it was asked' "$(calls worker-show)" 1
check 'the last known workspace stays' "$(f "$t" .workspace)" 'repo::/ws/a-orca'
check 'never as current' "$(f "$t" .worker_read.current)" false
check 'with when and where it was read' "$(f "$t" '.worker_read | "\(.at) \(.source)"')" "$at orca"
has 'and the attempt that got no answer' "$(f "$t" '.worker_read.tried | type')" number

echo '-- a fact recorded meanwhile survives'
bash "$C" record A-1 '{"pr":"https://github.com/o/r/pull/9"}' 2>/dev/null
t=$(HI_WORKER_TTL=0 bash "$C" get A-1)
check 'the pr is kept' "$(f "$t" .pr)" 'https://github.com/o/r/pull/9'
check 'the entry never holds worker_read' "$(jq -r 'has("worker_read")' "$T/state/register/A-1.json")" false
check 'worker_read cannot be recorded' "$(bash "$C" record A-1 '{"worker_read":{"current":true}}' >/dev/null 2>&1; echo $?)" 2

echo '-- never read, Orca down: the start'"'"'s copy, not current'
bash "$C" record N-1 '{"dispatch":"ctx_n1","task":"task_n1","run":"run_r9","workspace":"/ws/n"}' 2>/dev/null
t=$(bash "$C" get N-1)
check 'the recorded workspace' "$(f "$t" .workspace)" '/ws/n'
check 'not current, no read time' "$(f "$t" '.worker_read | "\(.current) \(.at)"')" 'false null'
rm -f "$DOWN"

echo '-- dispatch_not_found is an answer: the worker is gone, its facts stay'
bash "$C" record G-1 '{"dispatch":"ctx_gone","task":"task_g","run":"run_r9","workspace":"/ws/g"}' 2>/dev/null
t=$(bash "$C" get G-1)
check 'gone, read now' "$(f "$t" '.worker_read | "\(.gone) \(.current)"')" 'true true'
check 'the workspace stays as recorded' "$(f "$t" .workspace)" '/ws/g'

echo '-- list: one worker-list per Run; one not on its page is asked alone'
bash "$C" record B-2 '{"dispatch":"ctx_b2","task":"task_b2","run":"run_r1","workspace":"/ws/b"}' 2>/dev/null
rm -rf "$T/state/crew/orca"; : >"$FAKE_LOG"
l=$(bash "$C" list)
check 'one worker-list for run_r1' "$(calls 'worker-list run_r1')" 1
check 'ctx_a1 came from the list, not asked alone' "$(calls 'worker-show ctx_a1')" 0
check 'ctx_b2, not on the page, asked alone' "$(calls 'worker-show ctx_b2')" 1
check 'A-1 from the list, with its Run' "$(printf '%s\n' "$l" | jq -r 'select(.key == "A-1") | "\(.workspace) \(.run) \(.worker_read.current)"')" 'repo::/ws/a-orca run_r1 true'
touch "$DOWN"
l=$(HI_WORKER_TTL=0 bash "$C" list)
check 'Orca down: list still has every ticket' "$(printf '%s\n' "$l" | jq -r .key | sort | tr '\n' ' ')" 'A-1 B-2 G-1 N-1 '
check 'each one not current' "$(printf '%s\n' "$l" | jq -r 'select(.worker_read) | .worker_read.current' | sort -u)" false

echo '-- the reentry hook asks Orca nothing, and labels a copy never read'
mkdir -p "$T/ws-r" "$T/state/crew/specs"
bash "$C" record R-1 "$(jq -nc --arg w "$T/ws-r" '{dispatch: "ctx_r1", task: "task_r1", run: "run_r1", workspace: $w, root: $w}')" 2>/dev/null
: >"$FAKE_LOG"
out=$(printf '{"cwd":"%s"}' "$T/ws-r" | HI_WORKER_TTL=1 bash "$C" reentry 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext')
check 'no Orca call from the hook' "$(grep -c . "$FAKE_LOG")" 0
has 'its Task and Dispatch, labelled as never read' "$out" 'task_r1, ctx_r1 (as recorded at your start'
# Orca's last answer, read long ago (epoch 1000): shown with its time, never as current.
jq -nc --arg w "$T/ws-r" '{at: 1000, dispatch: "ctx_r1", source: "orca", tried: 2000,
  r: {ok: true, result: {taskId: "task_r1b", runId: "run_r1", workspace: $w}}}' >"$T/state/crew/orca/ctx_r1.json"
out=$(printf '{"cwd":"%s"}' "$T/ws-r" | bash "$C" reentry 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext')
has 'the last known Task, with when Orca said it' "$out" 'task_r1b, ctx_r1 (as Orca said at 1970-01-01T00:16:40Z; not read now)'

echo '-- consumers with Orca down'
echo spec >"$T/state/crew/specs/R-1.md"; : >"$FAKE_LOG"
out=$(HI_WORKER_TTL=0 bash "$C" resume R-1 2>&1 >/dev/null); rc=$?
check 'resume: a worker Orca cannot be asked about counts as live, so nothing starts' \
  "$([ "$rc" -ne 0 ] && echo refused || echo ran) $(calls worker-start)" 'refused 0'
has 'resume: refused because it is not settled in Orca' "$out" 'is not settled in Orca'
: >"$FAKE_LOG"
HI_WORKER_TTL=0 bash "$C" watch >/dev/null 2>&1; rc=$?
check 'a watch pass finishes with Orca down' "$rc" 0
: >"$FAKE_LOG"; HI_WORKER_TTL=0 bash "$C" list --last >/dev/null
check 'list --last (the hold hook'"'"'s) asks Orca nothing' "$(grep -c . "$FAKE_LOG")" 0
out=$(HI_WORKER_TTL=0 bash "$HERE/../lib/retro.sh" gather A-1 2>/dev/null); rc=$?
check 'retro gather works with Orca down' "$rc" 0
has 'with the last known workspace' "$out" '/ws/a-orca'
bash "$C" close A-1 2>/dev/null; rc=$?
check 'close works with Orca down' "$rc" 0
check 'and drops Orca'"'"'s kept answer about its dispatch' "$([ -f "$T/state/crew/orca/ctx_a1.json" ] && echo kept || echo gone)" gone
t=$(bash "$C" get --any A-1)
check 'the closed facts keep what Orca last said' "$(f "$t" .workspace)" 'repo::/ws/a-orca'
check 'labelled as history, never current' "$(f "$t" '.worker_read | "\(.current) \(.source) \(.at | type)"')" "false orca number"
rm -f "$DOWN"

exit "$fail"
