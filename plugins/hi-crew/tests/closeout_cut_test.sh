#!/usr/bin/env bash
# The close-out (_closeout.sh): cut off in the middle, what still waits for the person, a chat at the same moment.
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

# --- a chat at the same moment
setup 22
cat >"$T/restart" <<SH
rm -f "$T/restart"; bash "$C" close $K 2>/dev/null
SH
pass
check 'a chat closes it meanwhile: closed, not opened again' "$(facts) $(place)" 'closed gone'
setup 23
cat >"$T/restart" <<SH
rm -f "$T/restart"; bash "$C" close $K 2>/dev/null
bash "$C" record $K '{"dispatch":"ctx_b","run":"run_a","created_at":"2099-01-01T00:00:00Z"}'
SH
pass
check 'a chat closes it and starts it again meanwhile: the new start stays open' "$(bash "$C" get --last "$K" | jq -r .dispatch)" ctx_b

exit "$fail"
