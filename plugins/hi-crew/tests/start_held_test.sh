#!/usr/bin/env bash
# crew.sh start (highness#635): who holds a start that is not finished, and what Orca's answers may be taken
# for. Another process took it over meanwhile, what looks alive and is not, a lock left behind, a worker or
# a workspace of someone else, an answer that is no clear no.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start_failed.sh"
export HI_SCREEN_GAP=0
E="$T/state/register/widgets-8.json"
# set_start <jq>: the unfinished start in the entry, changed.
set_start() { jq -c ".starting |= ($1)" "$E" >"$T/e" && mv "$T/e" "$E"; }
# meanwhile <call>: at that call to Orca another process takes the start over.
meanwhile() { export FAKE_AT=$1; printf 'jq -c ".starting.id = \\"thief\\"" "%s" >"%s.at" && mv "%s.at" "%s"\n' "$E" "$T" "$T" "$E" >"$T/at"; }

# --- another process took the start over
clean; meanwhile 'repo show'
FAKE_SETUP=0 start --branch fix/eight --setup-timeout 1 >/dev/null; rc=$?
check 'a start whose reservation was taken: asks for no worker' "$rc $(starts) $(fact .starting.id)" '2 0 thief'
has 'a start whose reservation was taken: said' "$(cat "$T/err")" 'its reservation was taken by another session'
clean; (FAKE_KILL=after kstart) 2>/dev/null; meanwhile 'orchestration task-list'
start >/dev/null; rc=$?
check 'a dead start another process takes over first: left to it' "$rc $(starts) $(locks) $(fact '"\(.starting.id) \(.dispatch)"')" '3 1 0 thief null'
has 'a dead start another process takes over first: said' "$(cat "$T/err")" 'another session is starting widgets-8'
unset FAKE_AT

# --- the process that held it is gone, and its pid is another's
clean; (FAKE_KILL=before kstart) 2>/dev/null
sleep 600 & p=$!
set_start ".pid = $p"; start >/dev/null; rc=$?; kill "$p"
check 'its pid is another program now: it holds nothing' "$rc $(state)" '0 1 ctx_new1 1 done running'
echo 'while [ ! -e "$2" ]; do sleep 0.1; done' >"$T/crew.sh"
clean; (FAKE_KILL=before kstart) 2>/dev/null
rm -f "$T/over"; sh "$T/crew.sh" watch "$T/over" & p=$!
set_start ".pid = $p"; start >/dev/null; rc=$?
check 'its pid is a crew.sh that does not name the ticket, for less than an hour: it holds it' "$rc $(starts)" '3 0'
set_start '.at = "2026-01-01T00:00:00Z"'; start >/dev/null; rc=$?
check 'the same past an hour: it holds nothing' "$rc $(state)" '0 1 ctx_new1 1 done running'
: >"$T/over"; wait "$p"

# --- the short lock around the entry
clean; mkdir -p "$S/starting/widgets-8.lock"; touch -t 202601010000 "$S/starting/widgets-8.lock"
start >/dev/null; rc=$?
check 'a lock left by a process that died in it: the ticket is not held for good' "$rc $(state)" '0 1 ctx_new1 1 done running'

# --- a worker of someone else is not this start's
clean; (FAKE_KILL=before kstart) 2>/dev/null
task() { jq -nc --arg i "$1" --arg t "$2" --arg w "$3" --arg c "$4" '{id: "task_\($i)", run: "run_aaa111", task_title: $t, dispatch_id: "ctx_\($i)", ws: $w, created_at: $c}' >>"$T/tasks"; }
now=$(date -u '+%Y-%m-%d %H:%M:%S')
task old 'widgets-8: Eight' "repo1::$T/ws/old" '2026-01-01 00:00:00'
task 80 'widgets-80: Eighty' "repo1::$T/ws/w80" "$now"
task hand 'by hand' '' "$now"
start >/dev/null; rc=$?
check "an earlier round's worker, widgets-80's, one with no workspace: none is taken for it" "$rc $(state)" '0 1 ctx_new1 1 done running'

# --- Orca was asked for the workspace, and did not say
unmade() {
  clean; (FAKE_KILL=unmade kstart --branch fix/eight) 2>/dev/null
  mark="hi-crew:start widgets-8 $(jq -r .id "$S/starting/widgets-8.making")"
  # The call that died is out of the process list before the next look.
  i=0; while ps -A -o args= | grep -F "$mark" | grep -Fv 'grep -F' >/dev/null && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
}
unmade; git -C "$T/root" worktree add -q -b fix/other "$T/ws/other" origin/main
jq -nc --arg p "$T/ws/other" '{path: $p, branch: "refs/heads/fix/other", comment: "hi-crew:start widgets-8 1.2.3", isArchived: false}' >"$T/trees"
start --branch fix/eight >/dev/null; rc=$?
check 'a workspace with the mark of another start of the ticket: not used' "$rc $(starts) $(place)" "0 1 $T/ws/c2"
[ ! -e "$S/starting/widgets-8.making" ] && ok 'its own workspace is known: it is looked for no more' || no 'its own workspace is known: it is looked for no more'
unmade; rm -f "$T/over"; sh -c 'while [ ! -e "$1" ]; do sleep 0.1; done' "$mark" "$T/over" & p=$!
start --branch fix/eight >/dev/null; rc=$?; : >"$T/over"; wait "$p"
check 'the call that makes it still runs: nothing started, no second workspace' "$rc $(starts) $(wc -l <"$T/starts.create" | tr -d ' ')" '3 0 1'

# --- an answer that is no clear no: the worker Orca made is recorded
for code in daemon_disconnected connection_reset stream_lost unknown_outcome; do
  clean; FAKE_SAY="{\"ok\":false,\"error\":{\"code\":\"$code\",\"message\":\"x\"}}" start >/dev/null; rc=$?
  check "the answer is $code: the worker is recorded" "$rc $(state)" '5 1 ctx_new1 1 done running'
done
clean; FAKE_SAY='{"ok":false,"result":{"dispatchId":"ctx_first","state":"failed","retry":{"dispatchId":"ctx_new1","taskId":"task_1","state":"starting"}}}' start >/dev/null; rc=$?
check 'one of two Dispatches in the answer failed: the other is recorded' "$rc $(state)" '5 1 ctx_new1 1 done running'

exit "$fail"
