#!/usr/bin/env bash
# The close-out (_closeout.sh): cut off in the middle, what still waits for the person.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_closeout.sh"

# --- something still waits for the person
setup 16; mkdir -p "$S/actions/$K"; echo '{"id":"a1","key":"proj-16","status":"prepared","prepared_at":"2099-01-01T00:00:00Z"}' >"$S/actions/$K/a1.json"
pass; pass; pass
check 'a prepared step not run: nothing is touched, told once' "$(state) $(told | grep -c 'a1 it prepared was not run')" 'open there OPEN in-progress bug 1'
rm "$S/actions/$K/a1.json"; pass
check 'once it is settled: closed out' "$(state)" "$DONE"
setup 17; printf '%s' "$REPORT" | jq -c '. + [{id: "q1", run_id: "run_a", type: "question", created_at: "2026-01-01T00:00:00Z", body: "A or B?", payload: "{\"dispatchId\":\"ctx_a\"}"}]' >"$T/in2" && mv "$T/in2" "$T/inbox"
pass; pass
check 'a question with no answer: nothing is touched, told once' "$(state) $(told | grep -c 'A or B?')" 'open there OPEN in-progress bug 1'
setup 33; mkdir -p "$S/answers"; echo '{"id":"n1","ask":"q1","status":"kept","body":"take A"}' >"$S/answers/$K.jsonl"; pass
check 'an answer that has not reached its worker: nothing is touched, told' "$(state) $(told | grep -c 'an answer has not reached')" 'open there OPEN in-progress bug 1'
setup 34; mkdir -p "$S/actions/$K"; echo '{"id":"a0","status":"prepared","prepared_at":"2001-01-01T00:00:00Z"}' >"$S/actions/$K/a0.json"; pass
check 'a step prepared for an earlier start of the ticket does not hold it' "$(state)" "$DONE"
# What cannot be read is never taken for settled.
setup 35; mkdir -p "$S/actions/$K"; echo '{"id":"a1' >"$S/actions/$K/a1.json"; pass
check 'a prepared step that does not read: nothing is touched' "$(state)" 'open there OPEN in-progress bug'
setup 36; mkdir -p "$S/answers"; echo '{"id":"n1' >"$S/answers/$K.jsonl"; pass
check 'answers that do not read: nothing is touched' "$(state)" 'open there OPEN in-progress bug'
setup 37; logged ctx_a succeeded merged 2026-01-02T00:00:00Z; rm "$T/inbox"; pass
check "Orca's inbox does not answer, so a question may wait there: nothing is touched" "$(state)" 'open there OPEN in-progress bug'

# --- cut off in the middle: the next pass finishes it
setup 18; : >"$T/kill.gh"; pass
check 'killed after the issue closed: still open' "$(state)" 'open there CLOSED bug'
pass
check 'the next pass finishes it, told once' "$(state) $(told | grep -c .)" "$DONE 1"
setup 19; : >"$T/kill.wt"; pass
check 'killed after the removal: still open' "$(facts) $(place)" 'open gone'
pass
check 'the next pass closes it, told once' "$(state) $(told | grep -c .)" "$DONE 1"
setup 20; : >"$T/kill.send"; pass
check 'killed as the report is sent: still open' "$(facts) $(place)" 'open gone'
pass; watch
check 'the next pass closes it, the report told once' "$(state) $(told | grep -c .) $(cut -f2 "$S/watch/events" | grep -cx "$K")" "$DONE 1 1"
setup 21; : >"$T/down"; pass; pass
check 'the forge is down: nothing is closed' "$(state)" 'open there OPEN in-progress bug'
pass; pass
check 'the forge down for three passes: told once' "$(told | grep -c 'could not close it out')" 1
rm "$T/down"; pass
check 'the forge is back: closed out' "$(state)" "$DONE"

# --- what could not be kept or did not end is not taken for done
setup 38; : >"$S/watch/due"; pass
check 'the report could not be kept for the coordinator: still open' "$(facts)" open
rm "$S/watch/due"; pass
check 'once it can: closed, the whole report told' "$(state) $(told | grep -c 'Left: run the "live" check.')" "$DONE 1"
setup 39; : >"$T/slow"; export HI_CLOSEOUT_LIMIT=1; pass; pass; pass; unset HI_CLOSEOUT_LIMIT
check 'it hangs at three passes: told, and nothing is closed' "$(facts) $(told | grep -c 'did not finish within 1 seconds')" 'open 1'
setup 40; mkdir "$S/watch/closeout.lock"; echo "$$" >"$S/watch/closeout.lock/pid"; pass
check 'another runner is at work: this one touches nothing, its lock stays' "$(state) $(cat "$S/watch/closeout.lock/pid")" "open there OPEN in-progress bug $$"

exit "$fail"
