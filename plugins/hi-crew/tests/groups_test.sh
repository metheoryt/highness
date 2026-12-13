#!/usr/bin/env bash
# The agenda's goal groups (crew.sh groups): the driven goals first, then a standing goal past its bar
# (its last report says past_bar), then the other live goals, the inbox last; by id inside a group.
# Each carries the open tickets it holds; a ticket whose goal is finished or gone sits under the inbox.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
G="$HERE/../../hi/lib/goal.sh"
R="$HERE/../../hi/lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
groups() { bash "$C" groups | jq -r '"\(.id):\(.group):\(.tickets | join(","))"' | tr '\n' ' '; }

echo '--- an empty register: the inbox alone'
check 'inbox only' "$(groups)" 'inbox:inbox: '

echo '--- the order'
bash "$G" open zed '{"done_criterion":"z","appetite":"1w"}' --drive
bash "$G" open alpha '{"done_criterion":"a","appetite":"1w"}' --drive
bash "$G" open beta '{"done_criterion":"b","appetite":"1w"}'
bash "$G" park beta
bash "$G" open ops '{"bar":"green","budget":"1h/w"}'
bash "$G" open docs '{"bar":"current","budget":"1h/w"}'
bash "$G" open old '{"done_criterion":"o","appetite":"1w"}'
bash "$C" record A-1 '{"title":"one"}'
bash "$C" record B-2 '{"title":"two","parent":"zed"}'
bash "$C" record C-3 '{"title":"three","parent":"old"}'
bash "$C" record D-4 '{"title":"four","parent":"ops"}'
bash "$G" done old 'it was'
check 'no report yet: no goal past its bar' "$(groups)" \
  'alpha:driven: zed:driven:B-2 beta:goals: docs:goals: ops:goals:D-4 inbox:inbox:A-1,C-3 '

bash "$R" log append '{"kind":"report","entry":"ops","past_bar":true}'
check 'a report past its bar ranks it after the driven' "$(groups)" \
  'alpha:driven: zed:driven:B-2 ops:past-bar:D-4 beta:goals: docs:goals: inbox:inbox:A-1,C-3 '

bash "$R" log append '{"kind":"report","entry":"ops","past_bar":false}'
check 'the last report counts' "$(groups)" \
  'alpha:driven: zed:driven:B-2 beta:goals: docs:goals: ops:goals:D-4 inbox:inbox:A-1,C-3 '

echo '--- a goal gone from the register: its ticket sits under the inbox'
rm "$HIGHNESS_STATE/register/zed.json"
check 'gone goal' "$(groups)" 'alpha:driven: beta:goals: docs:goals: ops:goals:D-4 inbox:inbox:A-1,B-2,C-3 '

echo '--- each line is the goal: its fields, state and since'
check 'fields' "$(bash "$C" groups | jq -r 'select(.id == "beta") | "\(.done_criterion) \(.state) \(.since != null)"')" 'b parked true'
check 'usage' "$(bash "$C" groups extra >/dev/null 2>&1; echo $?)" 2

exit $fail
