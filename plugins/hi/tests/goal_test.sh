#!/usr/bin/env bash
# goal.sh: open, drive, park, done, drop — each a decision in the log, the state computed — and
# the warning on a third driven goal.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
G="$HERE/../lib/goal.sh"
R="$HERE/../lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state"

command -v jq >/dev/null || { skip 'no jq'; exit 0; }

goal() { bash "$G" "$@"; }
reg() { bash "$R" "$@"; }
state() { reg state "$1" | jq -r .state; }
# The state a goal finished in: it left the register, so its last decision in the log says it.
finished() { reg log read --entry "$1" --kind decision | tail -1 | jq -r .state; }
refused() { # <desc> <args…>: the call exits 2, says why on stderr, and appends nothing to the log
  local d=$1 err rc before after; shift
  before=$(reg log read | wc -l)
  err=$(bash "$G" "$@" 2>&1 >/dev/null); rc=$?
  after=$(reg log read | wc -l)
  if [ "$rc" = 2 ] && [ -n "$err" ] && [ "$before" = "$after" ]; then _assert_ok "$d"
  else _assert_bad "$d — exit $rc, stderr [$err], log $before → $after"; fi
}
gone() { # <desc> <said> <args…>: a finished goal is no goal: exit 1, stderr says <said>, nothing appended
  local d=$1 said=$2 err rc before after; shift 2
  before=$(reg log read | wc -l)
  err=$(bash "$G" "$@" 2>&1 >/dev/null); rc=$?
  after=$(reg log read | wc -l)
  case "$rc:$err" in
    1:*"$said"*) [ "$before" = "$after" ] && _assert_ok "$d" || _assert_bad "$d — log $before → $after" ;;
    *) _assert_bad "$d — exit $rc, stderr [$err]" ;;
  esac
}

echo '--- open'
goal open G-1 '{"done_criterion":"the agenda groups by goal","appetite":"2w","title":"Agenda"}'
assert_status 'open a goal with an end' 0 $?
assert_eq 'a goal, under the person by default, fields kept' 'goal person the agenda groups by goal 2w Agenda' \
  "$(reg get G-1 | jq -r '[.kind, .parent, .done_criterion, .appetite, .title] | join(" ")')"
assert_eq 'opened: state open' 'open' "$(state G-1)"
assert_eq 'opening is a decision in the log' 'decision G-1 open' \
  "$(reg log read --entry G-1 | jq -r '[.kind, .entry, .state] | join(" ")')"
assert_eq 'the state is never written to the entry' 'false' "$(reg get G-1 | jq 'has("state")')"
goal open S-1 '{"bar":"replies within a day","budget":"1h a day","parent":"inbox"}'
assert_status 'open a standing goal under another goal' 0 $?
assert_eq 'standing: bar, budget, parent' 'replies within a day 1h a day inbox open' \
  "$(reg get S-1 | jq -r '[.bar, .budget, .parent] | join(" ")') $(state S-1)"
refused 'open an id that exists' open G-1 '{"done_criterion":"x"}'
refused 'open a goal with neither criterion nor bar' open G-0 '{"title":"x"}'
refused 'open a goal with both' open G-0 '{"done_criterion":"x","bar":"y"}'
refused 'open with another kind' open G-0 '{"kind":"small-item","done_criterion":"x"}'
refused 'open with a state field' open G-0 '{"done_criterion":"x","state":"done"}'
refused 'open with no json' open G-0
refused 'open with a non-object' open G-0 '[1]'
assert_eq 'a refused open leaves no entry' '1' "$(reg get G-0 >/dev/null 2>&1; echo $?)"

echo '--- drive and park'
goal drive G-1; assert_status 'drive' 0 $?
assert_eq 'driven' 'driven' "$(state G-1)"
refused 'drive a driven goal' drive G-1
goal park G-1; assert_status 'park' 0 $?
assert_eq 'parked' 'parked' "$(state G-1)"
refused 'park a parked goal' park G-1
goal drive G-1
assert_eq 'parked back to driven' 'driven' "$(state G-1)"
assert_eq 'each transition is one decision, in order' 'open driven parked driven' \
  "$(reg log read --entry G-1 | jq -r .state | tr '\n' ' ' | sed 's/ $//')"
goal open G-2 '{"done_criterion":"y"}'; goal park G-2
assert_eq 'an open goal parks without being driven' 'parked' "$(state G-2)"
refused 'drive a standing goal' drive S-1
refused 'park a standing goal' park S-1
refused 'drive the inbox' drive inbox
err=$(goal drive NOPE 2>&1); rc=$?
assert_status 'drive a goal that is not there: exit 1' 1 "$rc"
reg add I-1 '{"kind":"small-item","parent":"inbox"}'
refused 'drive a small item' drive I-1

echo '--- a third driven goal warns'
goal open G-3 '{"done_criterion":"z"}' --drive
assert_eq 'open --drive: opened, then driven' 'open driven' \
  "$(reg log read --entry G-3 | jq -r .state | tr '\n' ' ' | sed 's/ $//')"
goal open G-4 '{"done_criterion":"w"}'
err=$(goal drive G-4 2>&1 >/dev/null); rc=$?
assert_status 'a third driven goal still drives' 0 "$rc"
assert_eq 'and is driven' 'driven' "$(state G-4)"
assert_contains 'it warns' "$err" 'warning: G-4 is a third driven goal'
assert_contains 'naming the two driven' "$err" 'driven: G-1 G-3'
goal park G-4
err=$(goal drive G-2 2>&1 >/dev/null)
assert_contains 'driving a parked goal while two are driven warns too' "$err" 'third driven goal'
goal park G-2
err=$(goal open G-5 '{"done_criterion":"v"}' --drive 2>&1 >/dev/null); rc=$?
assert_status 'open --drive as a third still opens' 0 "$rc"
assert_contains 'open --drive as a third warns' "$err" 'warning: G-5 is a third driven goal'
goal park G-5
err=$(goal open G-6 '{"done_criterion":"u"}' 2>&1 >/dev/null)
assert_eq 'opening without driving does not warn' '' "$err"
goal park G-3
err=$(goal drive G-4 2>&1 >/dev/null)
assert_eq 'a second driven goal does not warn' '' "$err"
goal park G-4
err=$(goal park G-1 2>&1 >/dev/null)
assert_eq 'parking never warns' '' "$err"

echo '--- done'
refused 'done needs a result' done G-1
refused 'done with an empty result' done G-1 ''
goal done G-1 'PR #300 merged; the agenda groups by goal'
assert_status 'done with the result that confirms it' 0 $?
assert_eq 'done' 'done' "$(finished G-1)"
assert_eq 'the result rides on the decision' 'done PR #300 merged; the agenda groups by goal' \
  "$(reg log read --entry G-1 | tail -1 | jq -r '[.state, .result] | join(" ")')"
assert_eq 'and the goal as it was, as facts' 'G-1 goal the agenda groups by goal 2w Agenda' \
  "$(reg log read --entry G-1 | tail -1 | jq -r '.facts | [.id, .kind, .done_criterion, .appetite, .title] | join(" ")')"
assert_eq 'a done goal leaves the register' '1' "$(reg get G-1 >/dev/null 2>&1; echo $?)"
gone 'done is final: no drive' 'G-1: it is done since' drive G-1
gone 'done is final: no park' 'left the register' park G-1
gone 'done is final: no second done' 'it is done' done G-1 'again'
gone 'done is final: no drop' 'it is done' drop G-1 'changed my mind'
refused 'a standing goal is never done' done S-1 'it held'
goal open G-7 '{"done_criterion":"t"}'
goal done G-7 'shipped'
assert_eq 'an open goal can be done straight away' 'done' "$(finished G-7)"
goal open G-8 '{"done_criterion":"s"}'
reg add I-8 '{"kind":"small-item","parent":"G-8"}'
refused 'a goal that is the parent of another entry is not done' done G-8 'shipped'
assert_eq 'and stays on the register, open' 'open' "$(reg get G-8 >/dev/null && state G-8)"
refused 'nor dropped' drop G-8 'not needed'
reg remove I-8

echo '--- drop'
refused 'drop needs a reason' drop G-2
refused 'drop with an empty reason' drop G-2 ''
goal drop G-2 'superseded by G-3'
assert_status 'drop with a reason' 0 $?
assert_eq 'dropped, the reason in the log' 'dropped superseded by G-3' \
  "$(finished G-2) $(reg log read --entry G-2 | tail -1 | jq -r .reason)"
assert_eq 'a dropped goal leaves the register, its facts in the log' '1 y' \
  "$(reg get G-2 >/dev/null 2>&1; echo $?) $(reg log read --entry G-2 | tail -1 | jq -r .facts.done_criterion)"
gone 'dropped is final' 'it is dropped since' drive G-2
goal drop S-1 'no longer my duty'
assert_eq 'drop closes a standing goal' 'closed' "$(finished S-1)"
assert_eq 'a closed goal leaves the register, its bar in the log' '1 replies within a day' \
  "$(reg get S-1 >/dev/null 2>&1; echo $?) $(reg log read --entry S-1 | tail -1 | jq -r .facts.bar)"
gone 'closed is final' 'it is closed since' drop S-1 'again'
gone 'a goal that never was' 'no goal NOPE' drop NOPE 'x'
assert_not_contains 'says nothing of a state it never had' "$(goal drop NOPE x 2>&1)" 'since'
refused 'the inbox is never dropped' drop inbox 'tidy'
refused 'drop a small item' drop I-1 'x'

echo '--- list'
assert_eq 'every live goal, by id, with its state' 'G-3:parked G-4:parked G-5:parked G-6:open G-8:open inbox:open' \
  "$(goal list | jq -r '"\(.id):\(.state)"' | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'a finished state lists nothing' '' "$(goal list --state done)"
goal drive G-6
assert_eq '--state filters' 'G-6' "$(goal list --state driven | jq -r .id)"
assert_eq 'since is the time of the last decision' "$(reg log read --entry G-6 | tail -1 | jq -r .at)" \
  "$(goal list --state driven | jq -r .since)"
assert_eq 'list writes nothing to the entries' 'false' "$(reg get G-6 | jq 'has("state")')"
refused 'list with a bad flag' list --kind goal

echo '--- after a finish'
goal drive G-3 2>/dev/null
goal done G-3 'shipped'
err=$(goal drive G-4 2>&1 >/dev/null)
assert_eq 'a goal done while driven no longer counts as driven' '' "$err"
err=$(goal drive G-5 2>&1 >/dev/null)
assert_contains 'two live driven goals still warn on a third' "$err" 'driven: G-4 G-6'
goal park G-5
goal open G-1 '{"done_criterion":"the agenda groups by goal, again"}'
assert_status 'a finished id opens again' 0 $?
assert_eq 'as a new goal, open, with only its new fields' 'open false' \
  "$(state G-1) $(reg get G-1 | jq 'has("title")')"
assert_eq 'its history stays in the log' 'open driven parked driven parked done open' \
  "$(reg log read --entry G-1 | jq -r .state | tr '\n' ' ' | sed 's/ $//')"

echo '--- usage'
refused 'no command' ''
refused 'an unknown command' close G-6

echo "goal_test: $ASSERT_PASS passed, $ASSERT_FAIL failed"
[ "$ASSERT_FAIL" -eq 0 ]
