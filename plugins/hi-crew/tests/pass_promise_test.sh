#!/usr/bin/env bash
# "I start B once A has merged" (lib/promise.sh, highness#677): kept by the watch with no chat in existence, and said
# when it cannot come true.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"

# --- a promised start, with no chat's session at all: no terminal, no Run, no handle of one
B='{"key":"B-1","title":"Second","url":"https://t/B-1","created":"2026-01-01"}'
# promise <what B-1 waits on> [<jq update of the config>]: A-1 is a ticket under the watch's Run, with no pull request yet.
promise() {
  alone "${2:-.}"; rm -f "${S:?}"/handles/* "${S:?}/run" "${T:?}"/bound/*; : >"$CANDS"; look; tkt A-1 "$(prun)" open
  bash "$C" record A-1 '{"pr":""}'; bash "$C" link B-1 inbox "{\"waits_on\":[\"$1\"]}" >/dev/null 2>"$T/err"; echo "$B" >"$CANDS"
}
b() { cat "$T/starts" 2>/dev/null | grep -c 'B-1'; }
with_pr() { bash "$C" record A-1 '{"pr":"https://forge/pr/A-1"}'; }
promise A-1; look
check 'no chat is there' "$(ls "$S/handles")|$(ls "$T/bound")|$(ls "$T/live")" "$(prun)|$(prun)|$(pane)"
check 'no pull request yet: not started' "$(b)" 0
has 'and the pulse can say why' "$(bash "$C" held)" 'autostart skips B-1: it waits on A-1, which has no pull request yet'
with_pr; look
check 'not merged: not started, no try spent' "$(b)|$(ls "$S/autostart/tried" 2>/dev/null)" '0|'
echo x >"$T/pr/A-1"; look; check 'its state cannot be read: not started' "$(b)|$(stands | grep -c promised)" '0|0'
pr A-1 merged; bash "$C" close A-1 >/dev/null 2>&1; look
check 'merged, with no chat in existence: started' "$(b)" 1
has 'under the Run of the watch, from its tab' "$(cat "$T/starts")" "--run $(prun) --from $(pane)"
check 'the promise is kept: its entry is gone, and no item' "$(bash "$REG" list --kind pointer | jq -r 'select(has("waits_on")) | .id')|$(stands | grep -c promised)" '|0'
look; check 'not again' "$(b)" 1
promise https://forge/pull/7; echo '{"state":"open"}' >"$T/pr/7"; look; check 'on a pull request: waits' "$(b)" 0
pr 7 merged; look; check 'and starts' "$(b)" 1

promise A-1; with_pr; pr A-1 closed; look; look; sleep 1; look
check 'closed without a merge: an item' "$(stands | grep -c 'the promised start of B-1 will not come')|$(b)" '1|0'
check 'said once' "$(log | grep -c 'promised start')" 1
bash "$C" link B-1 inbox '{"waits_on":[]}' >/dev/null 2>&1; : >"$CANDS"; look; bash "$C" stand-sweep; check 'taken back: gone' "$(stands | grep -c promised)" 0
promise A-1; bash "$C" close A-1 >/dev/null 2>&1; look; has 'ended with no pull request: an item' "$(stands)" 'which ended with no pull request'
promise A-1; with_pr; pr A-1 merged; : >"$CANDS"; look; look
check 'merged, and no candidate: an item' "$(stands | grep -c 'not among the tickets autostart may start')" 1
echo "$B" >"$CANDS"; look; bash "$C" stand-sweep; check 'given its label: started, the item gone' "$(b)|$(stands | grep -c promised)" '1|0'
promise A-1 'del(.crew.autostart.enabled)'; has 'autostart off: said when it is promised' "$(cat "$T/err")" 'autostart is off'
has 'what is no ticket or pull request: refused' "$(bash "$C" link B-1 inbox '{"waits_on":["soon"]}' 2>&1)" 'waits_on must be'

[ "$fail" = 0 ] && echo 'pass_promise: all passed'
exit $fail
