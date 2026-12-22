#!/usr/bin/env bash
# crew.sh start (highness#565): what is not a start that failed before its worker: a Dispatch that ran, an
# unclear answer; and a workspace left that is not clean. Nothing starts beside them.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start_failed.sh"

# --- the workspace is not clean: nothing starts, and it is named
unfit() { # <name> <why> [<env for start>…]
  local n=$1 why=$2; shift 2
  (export X=1 ${@+"$@"}; start >/dev/null); rc=$?
  check "$n: nothing started" "$rc $(starts) $(trees)" '2 1 w1 '
  has "$n: said" "$(cat "$T/err")" "$T/ws/w1, and $why"
}
failed; : >"$T/ws/w1/new"; unfit 'uncommitted work' 'it has uncommitted changes'
watch; unfit 'uncommitted work, the watch first' 'it has uncommitted changes'
start --workspace "$T/ws/w1" >/dev/null; check 'uncommitted work, named by the person: used' "$? $(starts)" '0 2'
failed; git -C "$T/ws/w1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m mine
unfit 'a commit of its own' 'it has commits of its own'
failed; rm "$T/ws/w1/.git"; unfit 'a broken worktree' 'git cannot read it'
failed; git -C "$T/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
start --repo "path:$T/other" >/dev/null; rc=$?
check 'another repo now: its workspace is not the one' "$rc $(starts) $(grep -c 'is not of the repo' "$T/err")" '2 1 1'
failed; unfit 'an agent in it' 'an agent still runs in' "FAKE_AGENT=$T/ws/w1"

# --- not proven: nothing starts
held() { start >/dev/null; rc=$?; check "$1" "$rc $(starts) $(fact '.starting != null')" '3 1 true'; }
failed; export FAKE_LIST_DOWN=1; held 'worker-list silent'; unset FAKE_LIST_DOWN
failed; export FAKE_READ_DOWN=1; held 'worker-read silent'; unset FAKE_READ_DOWN
failed; : >"$T/workers"; held 'no worker listed for the Task'
failed; export HI_START_SETTLE=100; held 'settled moments ago'; export HI_START_SETTLE=0
failed; ran worktree_create '' starting; held 'Orca is still making it'
has 'Orca is still making it: said' "$(cat "$T/err")" 'Run it again in'

# --- the Dispatch ran: it is the ticket's worker, for resume
for how in 'process_exited term_9' released; do
  failed; ran $how; start >/dev/null; rc=$?
  check "a worker that ran ($how): recorded as lost, none beside it" "$rc $(starts) $(fact .dispatch) $(locks)" '3 1 ctx_new1 1'
done
failed; for n in 5 6 7; do "$T/bin/fakeorca" fake settled $n run_aaa111 "other-$n: x" "$T/ws/o$n" process_exited term_$n; done
FAKE_PAGE=1 start >/dev/null; rc=$?
check 'its Dispatch is pages down the list: found' "$rc $(state)" '0 2 ctx_new2 1 done running'
failed; "$T/bin/fakeorca" fake settled 5 run_aaa111 'widgets-8: by hand' "$T/ws/w1" input_accepted term_5 ready
start >/dev/null; rc=$?
check 'a worker started by hand since: recorded, none beside it' "$rc $(starts) $(fact .dispatch)" '0 1 ctx_new5'

exit "$fail"
