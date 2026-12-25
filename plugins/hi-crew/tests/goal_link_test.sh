#!/usr/bin/env bash
# A ticket serves a goal: its entry's parent. A new ticket sits under the inbox; record and link set a
# parent only to a live goal (open, driven or parked), never to another ticket, a missing id or a goal
# done or dropped; link re-links an open ticket in one command and never opens facts for a key;
# goals lists the goals a ticket can serve.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
G="$HERE/../../hi/lib/goal.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
parent() { bash "$C" get "$1" | jq -r .parent; }

bash "$G" open ship '{"done_criterion":"it ships","appetite":"2w"}' --drive
bash "$G" open later '{"done_criterion":"some day","appetite":"1w"}'
bash "$G" park later
bash "$G" open old '{"done_criterion":"was done","appetite":"1w"}'
bash "$G" done old 'it was'
bash "$G" open gone '{"done_criterion":"never","appetite":"1w"}'
bash "$G" drop gone 'not needed'

echo '--- goals: the live ones, the inbox among them'
check 'goals: inbox, later, ship' "$(bash "$C" goals | jq -r '"\(.id):\(.state)"' | tr '\n' ' ')" 'inbox:open later:parked ship:driven '

echo '--- an unlinked ticket sits under the inbox'
bash "$C" record A-1 '{"title":"one"}'
check 'default parent' "$(parent A-1)" inbox
check 'listed under the inbox' "$(bash "$HERE/../../hi/lib/register.sh" list --parent inbox | jq -r .id)" A-1

echo '--- started with its goal'
bash "$C" record B-2 '{"title":"two","parent":"ship"}'
check 'record with a parent' "$(parent B-2)" ship
check 'a parked goal is live' "$(bash "$C" record C-3 '{"parent":"later"}' && parent C-3)" later

echo '--- a parent that is no live goal is refused, and nothing is written'
refused() { # <label> <want in stderr> <cmd…>
  local label=$1 want=$2 rc; shift 2
  "$@" >/dev/null 2>"$T/err"; rc=$?
  check "$label: exit 2" "$rc" 2
  case "$(cat "$T/err")" in *"$want"*) ok "$label: says why" ;; *) no "$label: says why: $(cat "$T/err")" ;; esac
}
refused 'another ticket' 'A-1 is a pointer, not a goal' bash "$C" record B-2 '{"parent":"A-1"}'
refused 'a missing id' 'no goal nope' bash "$C" record B-2 '{"parent":"nope"}'
# A finished goal is refused by its state now, and as missing once finished goals leave the register
# (#281): both name the goal.
refused 'a done goal' 'goal old' bash "$C" record B-2 '{"parent":"old"}'
refused 'a dropped goal' 'goal gone' bash "$C" record B-2 '{"parent":"gone"}'
refused 'not a string' 'no goal' bash "$C" record B-2 '{"parent":7}'
check 'B-2 still serves ship' "$(parent B-2)" ship
refused 'a new key with a bad parent' 'no goal nope' bash "$C" record D-4 '{"title":"four","parent":"nope"}'
check 'no entry D-4 was made' "$(bash "$C" get D-4 >/dev/null 2>&1 && echo made || echo none)" none

echo '--- link re-links an open ticket in one command'
bash "$C" link A-1 ship 2>"$T/err"
check 'link: the new parent' "$(parent A-1)" ship
check 'link: says from where' "$(cat "$T/err")" 'crew: A-1 serves ship (was inbox)'
check 'link: the other facts stay' "$(bash "$C" get A-1 | jq -r .title)" one
bash "$C" link A-1 inbox 2>/dev/null
check 'link inbox: unlinked again' "$(parent A-1)" inbox
refused 'link to a done goal' 'goal old' bash "$C" link A-1 old
echo '--- a key with no open facts is linked as work with no worker (goal_refs_test.sh), never a ticket'
bash "$C" link Z-9 ship 2>/dev/null
check 'no facts Z-9 were made' "$(bash "$C" get Z-9 >/dev/null 2>&1 && echo made || echo none)" none
bash "$C" record B-2 '{"note":"x"}'
echo '{"crew": {"retro_sink": "x", "retro_comment": "x", "retro_questions": [{"id": "q"}]}}' >"$T/old.json"
err=$(HIGHNESS_CONFIG="$T/old.json" bash "$C" close B-2 2>&1)
check 'close: no retro is asked for, and the keys it had say nothing' "$err" ''
bash "$C" link B-2 ship 2>/dev/null
check 'a closed ticket stays closed' "$(bash "$C" get B-2 >/dev/null 2>&1 && echo open || echo closed)" closed
refused 'link: usage' 'usage: link' bash "$C" link A-1

exit $fail
