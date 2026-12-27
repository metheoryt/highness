#!/usr/bin/env bash
# crew.sh start (highness#541): a worker-start that fails, two starts at once, what the watch finishes,
# the same reservation under dispatch and resume, and an entry that cannot be read (highness#548).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start.sh"

# --- worker-start fails: for certain, and not
fresh
FAKE_FAIL=1 start >/dev/null; rc=$?
check 'a clear failure: no facts, no lock' "$rc $(fact .key) $(locks)" '2  0'
start >/dev/null; check 'a clear failure: it starts again' "$(state)" '2 ctx_new2 1 done running'
fresh
FAKE_SAY='{"ok":false,"error":{"code":"runtime_timeout","message":"timed out"}}' HI_SCREEN_GAP=0 start >/dev/null; rc=$?
check 'the answer was lost, the worker is there: recorded, exit 5' "$rc $(state)" '5 1 ctx_new1 1 done running'
fresh
FAKE_SAY='{"ok":false,"result":{"dispatchId":"ctx_new1","taskId":"task_1","state":"outcome_unknown","effects":[{"kind":"setup","state":"failed"}]}}' HI_SCREEN_GAP=0 start >/dev/null; rc=$?
check 'outcome unknown with a failed setup inside: the worker is recorded' "$rc $(state)" '5 1 ctx_new1 1 done running'
fresh
FAKE_LOST=1 HI_START_SETTLE=100 start >/dev/null; rc=$?
check 'the answer was lost, no worker seen: held, not known' "$rc $(starts) $(fact '.starting.asked != null')" '3 1 true'
# Work linked before keeps its goal through a start that failed.
fresh; G="$HERE/../../hi/lib/goal.sh"
bash "$G" open ship '{"done_criterion":"it ships","appetite":"2w"}' >/dev/null
bash "$C" link acme/widgets#8 ship 2>/dev/null
FAKE_FAIL=1 start --facts '{"url":"https://github.com/acme/widgets/issues/8"}' >/dev/null
start --facts '{"url":"https://github.com/acme/widgets/issues/8"}' >/dev/null
check 'a failed start loses no goal' "$(fact .parent)" ship
fresh; start --parent nope >/dev/null; rc=$?
check 'a goal that is not there: refused before anything' "$rc $(starts) $(fact .key)" '2 0 '

# --- two at once
fresh
(FAKE_SLOW=1 start >/dev/null) & (FAKE_SLOW=1 start >/dev/null) & wait
check 'two starts at once: one worker' "$(state)" '1 ctx_new1 1 done running'
fresh; (FAKE_KILL=before kstart) 2>/dev/null
(FAKE_SLOW=1 start >/dev/null) & (FAKE_SLOW=1 start >/dev/null) & wait
check 'two take over a dead start: one worker' "$(state)" '1 ctx_new1 1 done running'

# --- the watch finishes what no one starts again
told() { cut -f2,5 "$S/watch/events" 2>/dev/null; }
fresh; (FAKE_KILL=after kstart) 2>/dev/null
bash "$C" watch >/dev/null 2>&1
check 'watch: the worker is recorded and the ticket locked' "$(state)" '1 ctx_new1 1 done running'
has 'watch: the coordinator is told' "$(told)" 'widgets-8	its start was cut off after its worker started; the worker, ctx_new1, is recorded now'
fresh; (FAKE_KILL=before kstart) 2>/dev/null
bash "$C" watch >/dev/null 2>&1
check 'watch: no worker came of it: the key is free, nothing started' "$(starts) $(fact .key)" '0 '
has 'watch: said' "$(told)" 'nothing runs, start it again'
fresh; (FAKE_KILL=before kstart) 2>/dev/null
FAKE_DOWN=1 bash "$C" watch >/dev/null 2>&1; FAKE_DOWN=1 bash "$C" watch >/dev/null 2>&1
check 'watch: what is not known is told once, the key held' "$(told | grep -c 'is not known') $(fact '.starting != null')" '1 true'
fresh; (FAKE_KILL=after kstart) 2>/dev/null; : >"$T/ghdown"
bash "$C" watch >/dev/null 2>&1
check 'watch: the forge is down: recorded, the worker runs, the lock still owed' "$(state)" '1 ctx_new1 0 unfinished running'
rm -f "$T/ghdown"; bash "$C" watch >/dev/null 2>&1
check 'watch: locked on the next look' "$(state)" '1 ctx_new1 1 done running'

# A take that failed and whose stop is not confirmed is a person's: the watch does not take it over.
fresh; echo '["ready","in-progress"]' >"$T/labels"; export FAKE_STOP_FAIL=1
start --exclusive >/dev/null; rc=$?
bash "$C" watch >/dev/null 2>&1; bash "$C" watch >/dev/null 2>&1
check 'watch: a failed take is not tried again' "$rc $(wc -l <"$T/starts.stop" | tr -d ' ') $(locks) $(told | grep -c 'could not take')" '4 1 0 1'
unset FAKE_STOP_FAIL
# An unattended start cut off counts against the budget once it is found.
fresh; (FAKE_KILL=after kstart --facts '{"autostart":true}') 2>/dev/null
bash "$C" watch >/dev/null 2>&1
check 'watch: an unattended one is counted' "$(cut -f2,3 "$S/autostart/starts" | tr '\t' ' ')" 'widgets-8 inbox'
fresh; (FAKE_KILL=after kstart --facts '{"autostart":true}') 2>/dev/null
jq -c '{run: "run_aaa111", dispatchId: .dispatch_id, taskId: .id, state: "failed", stage: "process_exited", terminal: "term_9", workspace: .ws}' "$T/tasks" >"$T/workers"
bash "$C" watch >/dev/null 2>&1; : >"$T/workers"
check 'watch: nor is one forgotten whose worker is gone by then' "$(told | grep -c 'is gone: crew.sh resume') $(cut -f2,3 "$S/autostart/starts" 2>/dev/null | tr '\t' ' ')" '1 widgets-8 inbox'

# Orca hangs: the look goes on at its limit, the key stays held, and the next look finishes it.
fresh; (FAKE_KILL=after kstart) 2>/dev/null
# Order, not seconds, so a loaded box changes nothing: a look that waits for Orca finds that it gave up.
FAKE_HANG=1 HI_WATCH_LIMIT=2 bash "$C" watch >/dev/null 2>&1
check 'watch: a hung Orca is cut off, the key held' "$([ -e "$T/gave-up" ] && echo waited || echo cut) $(fact '.starting != null')" 'cut true'
bash "$C" watch >/dev/null 2>&1
check 'watch: finished at the next look' "$(state)" '1 ctx_new1 1 done running'

# --- the same under dispatch, adopt's shared half, and resume
disp() { (cd "$T/root" && bash "$C" dispatch rv-1 --kind review --title t --workspace "$T/ws/rv" --task-file "$T/spec" --root "$T/root" >/dev/null 2>"$T/err"); }
fresh; mkdir -p "$T/ws/rv"; export FAKE_KEY=rv-1
(FAKE_KILL=before disp) 2>/dev/null; bash "$C" watch >/dev/null 2>&1
has 'a dispatch cut off before a worker ran: the command that runs it again' "$(told)" 'rv-1	its start was cut off before a worker ran: nothing runs, crew.sh dispatch rv-1 with the same task'
fresh; mkdir -p "$T/ws/rv"; (FAKE_KILL=after disp) 2>/dev/null
disp; rc=$?
check 'dispatch killed inside worker-start, run again: the same worker' "$rc $(starts) $(bash "$C" get --last rv-1 | jq -r '"\(.dispatch) \(.starting)"')" '0 1 ctx_new1 null'
fresh
bash "$C" record rv-1 "$(jq -nc --arg w "$T/ws/rv" '{run: "run_aaa111", workspace: $w, worker_kind: "review"}')"
printf '{"id":"task_9","run":"run_aaa111","task_title":"by hand","dispatch_id":"ctx_hand","ws":"repo1::%s","created_at":"%s"}\n' "$T/ws/rv" "$(date -u '+%Y-%m-%d %H:%M:%S')" >"$T/tasks"
disp; rc=$?
check "an older copy's facts with no dispatch: found by the workspace" "$rc $(starts) $(bash "$C" get --last rv-1 | jq -r .dispatch)" '0 0 ctx_hand'
fresh; export FAKE_KEY=widgets-8; start >/dev/null
export HI_CLAUDE_DIRS="$T/none" HI_PROC="$T/noproc"
{ FAKE_KILL=after FAKE_STATE=failed bash "$C" resume widgets-8 >/dev/null; } 2>/dev/null
check 'resume killed: the lost worker is still the one recorded' "$(starts) $(fact .dispatch)" '2 ctx_new1'
bash "$C" resume widgets-8 >/dev/null 2>&1; rc=$?
check 'resume again: the worker it had started' "$rc $(starts) $(fact '"\(.dispatch) \(.resumed | join(","))"')" '0 2 ctx_new2 ctx_new1'

fresh; start >/dev/null
{ FAKE_KILL=after FAKE_STATE=failed bash "$C" resume widgets-8 >/dev/null; } 2>/dev/null
bash "$C" watch >/dev/null 2>&1
check 'resume killed, found by the watch: the spec its worker got is known' "$(fact '"\(.dispatch) \(.resumed_for) \(.resumed_spec)"')" "ctx_new2 ctx_new2 $S/specs/widgets-8.resumed.md"

# --- an entry that cannot be read is not a free key (highness#548)
for bad in '{broken' ''; do
  fresh; bash "$R" list >/dev/null; printf '%s' "$bad" >"$T/state/register/widgets-8.json"
  bash "$C" get --any widgets-8 >/dev/null 2>&1; rc=$?
  start >/dev/null; rc="$rc $?"
  has "an entry of [$bad]: names its file, as no command works on it" "$(cat "$T/err")" "Look at its file, $T/state/register/widgets-8.json"
  bash "$C" record widgets-8 '{"dispatch":"ctx_x"}' >/dev/null 2>&1
  check "an entry of [$bad]: get 2, not started, not overwritten" "$rc $(starts) [$(cat "$T/state/register/widgets-8.json")]" "2 3 0 [$bad]"
done

exit "$fail"
