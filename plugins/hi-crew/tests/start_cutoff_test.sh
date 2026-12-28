#!/usr/bin/env bash
# What a start or a resume that was cut off leaves (highness#613): a close does not forget the worker it
# may have made, a start does not run past a resume, the person's own take command is not a reason to stop
# the worker, a ticket that cannot be locked is told, and a workspace left behind is brought up to the base.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start.sh"
told() { cut -f2,5 "$S/watch/events" 2>/dev/null; }
close() { bash "$C" close widgets-8 2>"$T/err"; }

# --- close, while a start is unfinished
fresh; (FAKE_KILL=after kstart) 2>/dev/null
close; rc=$?
check 'close, the start had made its worker: refused, the worker recorded' "$rc $(fact .dispatch) $(bash "$C" get widgets-8 >/dev/null 2>&1 && echo open || echo closed)" '2 ctx_new1 open'
has 'close: names the worker' "$(cat "$T/err")" 'ctx_new1'
close; check 'close again, now that it is known: closed' "$? $(bash "$C" get widgets-8 >/dev/null 2>&1 && echo open || echo closed)" '0 closed'
fresh; (FAKE_KILL=before kstart) 2>/dev/null
HI_START_SETTLE=100 close; rc=$?
check 'close, Orca asked moments ago: refused' "$rc $(fact '.starting != null')" '2 true'
FAKE_DOWN=1 close; rc=$?
check 'close, Orca silent: the person decides, closed' "$rc $(bash "$C" get widgets-8 >/dev/null 2>&1 && echo open || echo closed)" '0 closed'
has 'close, Orca silent: a worker may run, and that is said' "$(cat "$T/err")" 'whether a worker of it runs is not known'
fresh; (FAKE_KILL=before kstart) 2>/dev/null
close; check 'close, no worker came of it: closed' "$? $(bash "$C" get widgets-8 >/dev/null 2>&1 && echo open || echo closed)" '0 closed'
fresh; (FAKE_SLOW=20 start >/dev/null) & w=$!
i=0; until [ -s "$T/tasks" ] || [ $i -ge 600 ]; do sleep 0.1; i=$((i + 1)); done
close; rc=$?
check 'close, another process is starting it: refused' "$rc $(fact '.starting != null')" '2 true'
wait "$w"
check 'and that start goes on to its end' "$(state)" '1 ctx_new1 1 done running'

# --- a resume cut off before Orca was asked: the lost worker's work is not started afresh
fresh; start >/dev/null
export HI_CLAUDE_DIRS="$T/none" HI_PROC="$T/noproc"
{ FAKE_KILL=before FAKE_STATE=failed bash "$C" resume widgets-8 >/dev/null; } 2>/dev/null
start >/dev/null; rc=$?
check 'start after a resume cut off: refused, no second worker' "$rc $(starts) $(fact .dispatch)" '3 1 ctx_new1'
has 'start after a resume cut off: says resume' "$(cat "$T/err")" 'crew.sh resume widgets-8'
unset HI_CLAUDE_DIRS HI_PROC

# --- the person's own take command, which refuses a ticket already in progress
fresh; jq -nc --arg r "$T/root" '{crew: {autostart: {root: $r, take: "exit 7"}}}' >"$HIGHNESS_CONFIG"
(FAKE_KILL=after kstart) 2>/dev/null
bash "$C" watch >/dev/null 2>&1
check 'the take refuses: the worker runs on, the start is over' "$(stopped) $(fact '"\(.dispatch) \(.starting)"')" 'running ctx_new1 null'
has 'and the coordinator is told to look at the ticket' "$(told)" 'widgets-8	its own take command (crew.autostart.take) refused'
# Someone else took the ticket meanwhile, as the tracker says: that one stops the worker, and no command runs.
fresh; jq -nc --arg r "$T/root" --arg t "touch '$T/took'" '{tracker: {kind: "github"}, crew: {autostart: {root: $r, take: $t}}}' >"$HIGHNESS_CONFIG"
(FAKE_KILL=after kstart) 2>/dev/null; echo '["in-progress"]' >"$T/labels"
FAKE_OWNER=bob bash "$C" watch >/dev/null 2>&1
check 'taken by someone else since: the worker is stopped, nothing is taken' "$(stopped) $([ -e "$T/took" ] && echo took || echo not)" 'stopped not'
echo '{}' >"$HIGHNESS_CONFIG"

# --- the ticket cannot be read, for long
fresh; (FAKE_KILL=after kstart) 2>/dev/null; : >"$T/ghdown"
bash "$C" watch >/dev/null 2>&1; bash "$C" watch >/dev/null 2>&1
check 'not locked for a moment: not told' "$(told | grep -c 'not locked')" 0
HI_START_PENDING=0 bash "$C" watch >/dev/null 2>&1; HI_START_PENDING=0 bash "$C" watch >/dev/null 2>&1
check 'not locked for long: told once' "$(told | grep -c 'not locked')" 1
rm -f "$T/ghdown"

# --- a workspace left, and the base moved on
fresh
g() { git -C "$T/root" "$@"; }
g -c user.name=t -c user.email=t@t commit -q --allow-empty -m base; g update-ref refs/remotes/origin/main HEAD
(FAKE_KILL=made start --branch task/8 >/dev/null) 2>/dev/null
left=$(jq -r .path "$T/trees" | sed -n 1p)
g -c user.name=t -c user.email=t@t commit -q --allow-empty -m newer; g update-ref refs/remotes/origin/main HEAD
start --branch task/8-new >/dev/null; rc=$?
check 'a workspace left is used, at the base as it is now' "$rc $(fact '.workspace | sub("^.*::"; "")') $(git -C "$left" rev-parse HEAD)" "0 $left $(g rev-parse origin/main)"
check 'and on the branch this start names' "$(git -C "$left" branch --show-current) $(fact .branch)" 'task/8-new task/8-new'

# --- a worker of another ticket in the same workspace is not this one's
# RV: as Orca and dispatch both name it. Under a TMPDIR that is a link the two paths would differ, and no
# worker would ever be found by its workspace.
mkdir -p "$T/ws/rv"; RV=$(cd "$T/ws/rv" && pwd -P)
disp() { (cd "$T/root" && bash "$C" dispatch rv-2 --kind review --title t --workspace "$RV" --task-file "$T/spec" --root "$T/root" >/dev/null 2>"$T/err"); }
fresh; export FAKE_KEY=rv-2
bash "$C" record rv-1 "$(jq -nc --arg w "$RV" '{run: "run_aaa111", workspace: $w, worker_kind: "review", dispatch: "ctx_other"}')"
printf '{"id":"task_9","run":"run_aaa111","task_title":"rv-1: t","dispatch_id":"ctx_other","ws":"repo1::%s","created_at":"2099-01-01 00:00:00"}\n' "$RV" >"$T/tasks"
(FAKE_KILL=before disp) 2>/dev/null
disp; rc=$?
check "another key's worker in the workspace is not taken for it" "$rc $(bash "$C" get --last rv-2 | jq -r .dispatch)" '0 ctx_new1'
# The same once that ticket is closed: its last facts still name the worker.
fresh; bash "$C" record rv-1 "$(jq -nc --arg w "$RV" '{run: "run_aaa111", workspace: $w, worker_kind: "review", dispatch: "ctx_other"}')"
printf '{"id":"task_9","run":"run_aaa111","task_title":"rv-1: t","dispatch_id":"ctx_other","ws":"repo1::%s","created_at":"2099-01-01 00:00:00"}\n' "$RV" >"$T/tasks"
(FAKE_KILL=before disp) 2>/dev/null; bash "$C" close rv-1 2>/dev/null
disp; rc=$?
check "a closed key's worker in the workspace is not taken for it" "$rc $(bash "$C" get --last rv-2 | jq -r .dispatch)" '0 ctx_new1'
# Both cut off: rv-1 is unfinished too, and that worker is what its own look will find.
fresh; bash "$C" record rv-1 "$(jq -nc --arg w "$RV" '{run: "run_aaa111", workspace: $w, worker_kind: "review", starting: {id: "s1", pid: 1, at: "2099-01-01T00:00:00Z", asked: "2099-01-01T00:00:00Z"}}')"
printf '{"id":"task_9","run":"run_aaa111","task_title":"rv-1: t","dispatch_id":"ctx_other","ws":"repo1::%s","created_at":"2099-01-01 00:00:00"}\n' "$RV" >"$T/tasks"
(FAKE_KILL=before disp) 2>/dev/null
disp; rc=$?
check "the worker of another key's unfinished start is not taken for it" "$rc $(bash "$C" get --last rv-2 | jq -r .dispatch)" '0 ctx_new1'

exit "$fail"
