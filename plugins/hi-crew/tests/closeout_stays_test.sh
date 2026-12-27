#!/usr/bin/env bash
# The close-out (_closeout.sh): a workspace that stays, and the tickets it leaves alone.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_closeout.sh"

# --- the workspace stays, and is named
for u in dirty unpushed; do
  setup 7; echo "$u" >"$T/unsafe"; pass
  check "$u: the workspace stays, the ticket is closed" "$(state)" 'closed there CLOSED bug'
  has "$u: named with the reason" "$(told)" "$T/ws stays: why $u"
  check "$u, with crew.inbox off: no item" "$(ls "$S/inbox" 2>/dev/null)" ''
done
setup 8; echo 't_w t_person' >"$T/agents"; pass
check 'another session in the workspace: not now' "$(state)" 'open there CLOSED bug'
pass; pass
check 'another session in the workspace: it stays' "$(state)|$(cat "$T/wt.log")" 'closed there CLOSED bug|'
setup 9; bash "$C" record other-1 "$(jq -nc --arg w "$T/ws" '{workspace: $w}')"; pass
check 'another open ticket in the workspace: it stays' "$(state)" 'closed there CLOSED bug'
has 'the other ticket is named' "$(told)" 'other-1, has it'
for u in agent-unknown moved unknown; do setup 12; echo $u >"$T/unsafe"; pass; done
check 'its HEAD just moved, or git could not say: asked again later, still open' "$(facts)" open
setup 12; echo agent-unknown >"$T/unsafe"; pass
check 'Orca did not say who is in it: asked again later, still open' "$(facts)" open
setup 10; echo busy >"$T/unsafe"; pass
check 'busy: not now, no one is told' "$(state)|$(told)" 'open there CLOSED bug|'
: >"$T/unsafe"; pass
check 'no longer busy: the next pass does it' "$(state)" "$DONE"
setup 11; echo busy >"$T/unsafe"; pass; pass; pass
check 'busy at three passes: closed, the workspace named' "$(state) $(told | grep -c 'stays: why busy')" 'closed there CLOSED bug 1'

setup 25; : >"$T/down"; pass; pass; rm "$T/down"; echo busy >"$T/unsafe"; pass
check 'busy once after the forge was down: not given up' "$(state)" 'open there CLOSED bug'
: >"$T/unsafe"; pass
check 'then free: its workspace goes' "$(state)" "$DONE"

# --- left alone
setup 12; echo '[]' >"$T/inbox"; echo running >"$T/dstate"; pass
check 'a worker that has not reported is left alone' "$(state)|$(told)" 'open there OPEN in-progress bug|'
setup 13; printf '%s' "$REPORT" | sed 's/succeeded/failed/' >"$T/inbox"; echo failed >"$T/dstate"; pass
check 'a report of a failure stays with the coordinator' "$(state)" 'open there OPEN in-progress bug'
setup 14; echo ctx_round >"$T/disp"; echo running >"$T/dstate"; pass
check 'a later round still at work: left alone' "$(state)" 'open there OPEN in-progress bug'
setup 15; echo '{"state":"open","head":"abc"}' >"$T/root/state.json"; watch
check 'its PR still open: left alone' "$(state)" 'open there OPEN in-progress bug'
echo '{"state":"merged","head":"abc"}' >"$T/root/state.json"
setup 49; bash "$C" record "$K" '{"worker_kind":"review"}'; pass
check 'a worker that is on no ticket (a review) is left alone' "$(state)" 'open there OPEN in-progress bug'
setup 50; bash "$C" record "$K" '{"take_failed":"2026-01-01T00:00:00Z"}'; pass
check 'an issue its worker could not take is left alone' "$(state)" 'open there OPEN in-progress bug'

exit "$fail"
