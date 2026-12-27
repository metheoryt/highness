#!/usr/bin/env bash
# crew.sh watch and resume-lost (lib/lost.sh, highness#543): a worker lost by accident is resumed without
# asking, once per loss, for the session that holds its Run, and only a resume that refused is told.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_lost.sh"

# --- the whole of it, from the watch itself
lose; HI_LOST_SETTLE=300 bash "$C" watch
idle 'the first look only notes the loss'
bash "$C" watch
check 'the next look resumes it, and wakes no one' "$(state)" '1|0'
has 'in its workspace and Run, from the terminal of the session that holds it' "$(cat "$T/starts")" "--worktree path:$WS --keep-open --agent claude --model opus --run run_aaa111 --from term_1"
[ -e "$T/bound" ] && no 'it binds no Run' || ok 'it binds no Run'
check 'the new worker is recorded' "$(bash "$C" get --last AB-1 | jq -r '"\(.dispatch) \(.resumed | join(","))"')" 'ctx_new1 ctx_old'
check 'the log says the watch did it' "$(bash "$HERE/../lib/register.sh" log read --entry AB-1 --kind report | jq -r 'select(.dispatch == "ctx_old") | .did')" 'its worker was lost; the watch resumed it'
bash "$C" watch; bash "$C" watch
check 'once per loss' "$(state)" '1|0'
FAKE_NEW_LOST=1 run; FAKE_NEW_LOST=1 run; FAKE_NEW_LOST=1 run
check 'lost again right after: told once, not resumed' "$(state)" '1|1'
has 'and says so' "$(told)" 'its worker was lost (ctx_new1); it was resumed at'
lose '{"resumed_at": "2026-01-01T00:00:00Z", "resumed": ["ctx_older"]}'; run; run
check 'a loss long after a resume is a new one' "$(state)" '1|0'
lose; HI_LOST_SETTLE=300 run; HI_LOST_SETTLE=300 run; idle 'a loss seen under five minutes ago waits'
HI_LOST_SETTLE=300 HI_NOW=$(($(date +%s) + 301)) run; check 'and is resumed after them' "$(starts)" 1

# --- detached: the look ends, the runner goes on without it
lose; env -u HI_LOST_FOREGROUND bash "$C" watch
i=0; until [ -e "$W/AB-1.lost/ctx_old/told" ] || [ $i -ge 60 ]; do sleep 1; i=$((i + 1)); done
check 'the runner the watch starts by itself resumes it' "$(state)" '1|0'
until [ ! -e "$W/lost.lock" ] || [ $i -ge 60 ]; do sleep 1; i=$((i + 1)); done

# --- the resume refuses: told once, with why
lose; FAKE_FAIL=1 two; check 'a start Orca refuses: told once' "$(state)" '0|1'
has 'with the reason' "$(told)" 'the watch could not resume it: worker-start failed (no such workspace)'
has 'the coordinator of its Run is woken' "$(cat "$T/starts.send")" '--to run:run_aaa111'
run; check 'and not tried again' "$(state)" '0|1'
lose; FAKE_AGENT=1 two; check 'an agent still in the workspace: no second one beside it' "$(state)" '0|1'
has 'and says so' "$(told)" "an agent still runs in $WS"
lose; FAKE_RSTATE=outcome_unknown run; check 'Orca saw it take the brief only after its answer: no one is told' "$(state)" '1|0'
lose; FAKE_RSTATE=outcome_unknown FAKE_NSTAGE=input_typed two; check 'Orca did not see it take the brief: told' "$(state)" '1|1'
lose; mv "$WS" "$WS.away"; two; check 'its workspace gone: told once' "$(state)" '0|1'; mv "$WS.away" "$WS"
lose; mkdir -p "$W/AB-1.lost/ctx_old/claimed"; two; check 'its runner died in the try: told once, not tried again' "$(state)" '0|1'
# A resume that died before it asked Orca: its own (claimed, not told) is told by lost.sh alone; one run by
# hand after the watch's was told is start_mend's to tell. Either way one event.
dead() { bash "$HERE/../lib/register.sh" add AB-1 '{"starting":{"id":"x","pid":999999999,"at":"2026-01-01T00:00:00Z","prev":"ctx_old"}}'; }
lose; mkdir -p "$W/AB-1.lost/ctx_old/claimed"; dead; bash "$C" watch; bash "$C" watch
check "the watch's own resume cut off: told once" "$(state)|$(told | grep -c 'the watch was cut off')" '0|1|1'
lose; mkdir -p "$W/AB-1.lost/ctx_old/claimed"; : >"$W/AB-1.lost/ctx_old/told"; dead; bash "$C" watch; bash "$C" watch
check 'a later resume by hand cut off: told once too' "$(state)|$(told | grep -c 'its resume was cut off')" '0|1|1'
bash "$C" close AB-1 2>/dev/null; check 'close takes the notes' "$(ls "$W" | grep -c 'AB-1.lost')" 0

[ "$fail" = 0 ] && echo 'lost: all passed'
exit $fail
