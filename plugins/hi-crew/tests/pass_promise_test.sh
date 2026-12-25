#!/usr/bin/env bash
# "I start B once A has merged" (lib/promise.sh, highness#677): kept by the watch with no chat in existence, and said
# when it cannot come true.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"
G="$HERE/../lib/goal.sh"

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
promise A-1; with_pr; bash "$C" record P-0 '{"title":"other"}' >/dev/null; bash "$G" open gp '{"done_criterion":"x","appetite":"1w"}' >/dev/null; bash "$G" park gp >/dev/null; bash "$C" link B-1 gp >/dev/null 2>&1; pr A-1 merged; look; look
has 'merged, and its goal is parked: an item' "$(stands)" 'which is parked'
has 'taking it back leaves it under its goal' "$(cat "$S"/inbox/*/s-*.json)" 'link B-1 gp'

# an entry that names both tickets, a forge that hangs, and a round of A from before
promise A-1; bash "$REG" add loose-1 '{"kind":"pointer","parent":"inbox","refs":["B-1","A-1"],"title":"B after A"}'; bash "$C" link B-1 inbox '{"waits_on":["A-1"]}' 2>/dev/null
check 'an entry that names more is not the one that waits' "$(bash "$REG" get loose-1 | jq 'has("waits_on")')" false
bash "$G" open g2 '{"done_criterion":"x","appetite":"1w"}' >/dev/null; bash "$C" link B-1 g2 '{"waits_on":["A-1"],"title":"Mine"}' 2>/dev/null
check 'which keeps its own title' "$(bash "$REG" get loose-1 | jq -r .title)" 'B after A'
bash "$C" link B-1 inbox '{"waits_on":["A-1"]}' 2>/dev/null; check 'a wait under no goal leaves it under its goal' "$(bash "$REG" get loose-1 | jq -r .parent)" g2
bash "$C" link B-1 g2 '{"waits_on":["A-1"]}' 2>/dev/null
check 'but it goes under the goal too' "$(bash "$REG" list --kind pointer | jq -r 'select((.refs // []) | index("B-1")) | .parent' | sort -u)" g2
has 'a wait takes no other ref' "$(bash "$C" link B-1 inbox '{"waits_on":["A-1"],"refs":["A-1"]}' 2>&1)" 'without refs'
has 'nor later' "$(bash "$C" link B-1 inbox '{"refs":["A-1"]}' 2>&1)" 'no refs beside it'
bash "$C" record A-1 '{"refs":["B-1","A-1"],"pr":"https://forge/pr/A-1"}' >/dev/null
check 'a ticket that names it takes its wait not along' "$(bash "$REG" list --kind pointer | jq -c 'select(.id | startswith("ref-")) | .waits_on')" '["A-1"]'
on ".crew.pr_state = \"sleep 60\""; with_pr; echo '{"key":"N-1","title":"No wait","url":"https://t/N-1","created":"2026-01-02"}' >>"$CANDS"; HI_PROMISE_LIMIT=1 HI_WATCH_LIMIT=2 look
check 'a forge that hangs holds only what waits on it' "$(b)|$(grep -c N-1 "$T/starts")" '0|1'
promise A-1; bash "$C" close A-1 >/dev/null 2>&1; sleep 1; bash "$C" link B-1 inbox '{"waits_on":[]}' 2>/dev/null; bash "$C" link B-1 inbox '{"waits_on":["A-1"]}' 2>/dev/null; look
check 'a round that ended before the promise: still waits, no item' "$(b)|$(stands | grep -c promised)" '0|0'
has 'one with no worker here: said when it is promised' "$(bash "$C" link B-1 inbox '{"waits_on":["Z-9"]}' 2>&1)" "name that pull request's url"

# A ends after the promise, and B is moved to another goal after that: still said
promise A-1; sleep 1; bash "$C" close A-1 >/dev/null 2>&1; sleep 1; bash "$G" open g3 '{"done_criterion":"x","appetite":"1w"}' >/dev/null; bash "$C" link B-1 g3 >/dev/null 2>&1; look
has 'moved to another goal since: the promise is as old as it was' "$(stands)" 'which ended with no pull request'
bash "$C" link B-1 g3 '{"waits_on":["A-1"]}' >/dev/null 2>&1; look; bash "$C" stand-sweep; check 'and so is the same wait said again' "$(stands | grep -c 'promised start')" 1
promise A-1; with_pr; pr A-1 closed; look; echo x >"$T/pr/A-1"; look; bash "$C" stand-sweep; check 'its state cannot be read later: what was told stands' "$(stands | grep -c 'promised start')" 1
bash "$C" link B-1 inbox '{"waits_on":["https://forge/pull/8"]}' >/dev/null 2>&1; echo x >"$T/pr/8"; look; bash "$C" stand-sweep
check 'another wait, not known: what was told of the old one goes' "$(stands | grep -c 'promised start')" 0
promise A-1; with_pr; printf 'B-1\tits repo is not trusted\tperson\n' >"$S/autostart/unloaded"
pr A-1 merged; look; has 'merged, and a person must change something: an item' "$(stands)" 'not trusted'
promise A-1; with_pr; echo "$B" | jq -c '. + {skip: "blocked by A-1"}' >"$CANDS"; look; pr A-1 merged; look
has 'merged, and the candidates command still says no: an item' "$(stands)" 'blocked by A-1'
promise A-1; with_pr; echo "$B" | jq -c '. + {skip: "blocked by A-1"}' >"$CANDS"; look; pr A-1 merged; echo "$B" >"$CANDS"; look
check 'a reason of the pass before that is gone is none' "$(b)|$(stands | grep -c promised)" '1|0'
promise A-1; with_pr; look; pr A-1 merged; printf 'B-1\twhether proj is trusted was not told within 2 s\n' >"$S/autostart/unloaded"; look
check 'an answer that did not come before is no reason' "$(b)|$(stands | grep -c promised)" '1|0'

promise A-1 'del(.crew.autostart.enabled)'; has 'autostart off: said when it is promised' "$(cat "$T/err")" 'autostart is off'
has 'what is no ticket or pull request: refused' "$(bash "$C" link B-1 inbox '{"waits_on":["soon"]}' 2>&1)" 'waits_on must be'

[ "$fail" = 0 ] && echo 'pass_promise: all passed'
exit $fail
