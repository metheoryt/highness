#!/usr/bin/env bash
# crew.sh start (highness#565): a start Orca settled as failed before it made a worker is run again, in
# the workspace it left: one worker, one lock comment, one workspace, whoever looks first.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start_failed.sh"

# --- one worker, one lock, one workspace
failed; start >/dev/null; rc=$?
check 'a failed start, run again: one worker, one lock' "$rc $(state)" '0 2 ctx_new2 1 done running'
check 'a failed start, run again: no second workspace' "$(trees)$(place) $(fact .branch)" "w1 $T/ws/w1 w1"
has 'a failed start, run again: in the workspace it left' "$(sed -n 2p "$T/starts")" "--worktree path:$T/ws/w1"
failed; watch
check 'the watch looks first: the key is free, nothing started' "$(starts) $(fact .key)" '1 '
has 'the watch looks first: said, with the workspace' "$(told)" "nothing runs, start it again (it uses the workspace left, $T/ws/w1)"
start >/dev/null; rc=$?
check 'the watch looks first, then a start: one worker, one lock, one workspace' "$rc $(state) $(trees)" '0 2 ctx_new2 1 done running w1 '
start >/dev/null; rc=$?
check 'and once more: refused' "$rc $(starts)" '3 2'
for first in no watch; do
  failed --branch fix/eight; [ $first = no ] || watch
  start --branch fix/eight >/dev/null; rc=$?
  check "a team branch, watch first: $first: the same workspace" "$rc $(state) $(trees)$(fact .branch)" '0 2 ctx_new2 1 done running c1 fix/eight'
done
failed; FAKE_FAIL=1 start >/dev/null; start >/dev/null; rc=$?
check 'refused in between: still the one workspace' "$rc $(trees)$(place)" "0 w1 $T/ws/w1"
fresh; rm -rf "$T/ws"; mkdir -p "$T/ws/w1"
FAKE_SAY='{"ok":false,"result":{"dispatchId":"ctx_new1","taskId":"task_1","state":"failed","workspace":"repo1::'"$T/ws/w1"'"}}' start >/dev/null
check 'the start lived to hear it failed: the workspace is kept' "$(cat "$S/starting/widgets-8.left")" "$T/ws/w1"
failed; git -C "$T/root" worktree remove --force "$T/ws/w1"; start >/dev/null; rc=$?
check 'its workspace is gone: a new one' "$rc $(trees)$(place)" "0 w2 $T/ws/w2"
failed; watch; mkdir -p "$T/ws/mine"; start --workspace "$T/ws/mine" >/dev/null; rc=$?
check 'another workspace named: that one' "$rc $(place | sed 's|.*/ws/||') $(ls "$S/starting")" '0 mine '

# --- its setup may not have finished: the worker is told, once however often a start fails
failed; mkdir -p "$(git -C "$T/ws/w1" rev-parse --git-path orca)"; r=$(git -C "$T/ws/w1" rev-parse --git-path orca/setup-runner.sh); : >"$r"
FAKE_FAIL=1 start >/dev/null; start >/dev/null
check 'a setup that may be unfinished: in the spec, once' "$? $(grep -c 'Check the workspace' "$S/specs/widgets-8.md") $(grep -c "bash .*setup-runner.sh" "$S/specs/widgets-8.md")" '0 1 1'

# --- an unattended start, let try again
echo '{"key":"widgets-8","title":"Eight","url":"https://github.com/acme/widgets/issues/8","created":"2026-01-01"}' >"$CANDS"
cfg '{"max_active":1}'; clean
FAKE_KILL=failed bash "$C" autostart >/dev/null 2>&1; watch
check 'autostart: settled as failed: the key is free, its marker holds it' "$(starts) $(fact .key) $(ls "$S/autostart/tried")" '1  widgets-8'
has 'autostart: settled as failed: it holds no slot' "$(bash "$C" autostart --dry-run 2>/dev/null)" '1 free of 1'
rm "$S/autostart/tried/widgets-8"; bash "$C" autostart >/dev/null 2>&1
check 'autostart: its marker removed: one worker, one lock, one workspace' "$(state) $(trees)" '2 ctx_new2 1 done running w1 '
echo '{}' >"$HIGHNESS_CONFIG"

# --- a resume that failed the same way: the lost worker stays the ticket's, and resume runs again
fresh; rm -rf "$T/ws"; mkdir -p "$T/ws"; start >/dev/null
jq -c '.dispatch_id = null' "$T/tasks" >"$T/tasks.new" && mv "$T/tasks.new" "$T/tasks"
printf '{"run":"run_aaa111","dispatchId":"ctx_new1","taskId":"task_1","state":"failed","stage":"process_exited","terminal":"term_9","workspace":"repo1::%s"}\n' "$T/ws/w1" >"$T/workers"
: >"$T/ws/w1/half-done"
{ FAKE_KILL=failed bash "$C" resume widgets-8 >/dev/null; } 2>/dev/null
mkdir -p "$S/watch/widgets-8.lost/ctx_new1/claimed"
export HI_LOST_FOREGROUND=1 HI_LOST_SETTLE=0; watch; watch
check 'a resume settled as failed: told once' "$(told | grep -c 'crew.sh resume widgets-8')" 1
check 'a resume settled as failed: the lost worker is still the one recorded' "$(fact '"\(.dispatch) \(.starting)"')" 'ctx_new1 null'
bash "$C" resume widgets-8 >/dev/null 2>"$T/err"; rc=$?
check 'a resume settled as failed, run again: one worker, in its workspace with its work' "$rc $(starts) $(fact .dispatch) $(place)" "0 3 ctx_new3 $T/ws/w1"

exit "$fail"
