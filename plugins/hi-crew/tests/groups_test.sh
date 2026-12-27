#!/usr/bin/env bash
# The pulse's goal groups (crew.sh groups): the driven goals first, then a direction past its bar
# (its last report says past_bar), then the other live goals and directions, the inbox last; by id inside a group.
# Each carries the open tickets it holds; a ticket whose goal is gone from the register sits under the inbox.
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
bash "$G" open ops '{"kind":"direction","bar":"green","budget":"1h/w"}'
bash "$G" open docs '{"kind":"direction","bar":"current","budget":"1h/w"}'
bash "$C" record A-1 '{"title":"one"}'
bash "$C" record B-2 '{"title":"two","parent":"zed"}'
bash "$C" record D-4 '{"title":"four","parent":"ops"}'
check 'no report yet: no direction past its bar' "$(groups)" \
  'alpha:driven: zed:driven:B-2 beta:goals: docs:goals: ops:goals:D-4 inbox:inbox:A-1 '

bash "$R" log append '{"kind":"report","entry":"ops","past_bar":true}'
check 'a report past its bar ranks it after the driven' "$(groups)" \
  'alpha:driven: zed:driven:B-2 ops:past-bar:D-4 beta:goals: docs:goals: inbox:inbox:A-1 '

bash "$R" log append '{"kind":"report","entry":"ops","past_bar":false}'
check 'the last report counts' "$(groups)" \
  'alpha:driven: zed:driven:B-2 beta:goals: docs:goals: ops:goals:D-4 inbox:inbox:A-1 '

echo '--- a goal gone from the register: its ticket sits under the inbox'
rm "$HIGHNESS_STATE/register/zed.json"
check 'gone goal' "$(groups)" 'alpha:driven: beta:goals: docs:goals: ops:goals:D-4 inbox:inbox:A-1,B-2 '

echo '--- risen: what rose to the person, under its goal'
check 'nothing risen yet' "$(bash "$C" groups | jq -c '.risen | length' | sort -u)" '0'
risen() { HIGHNESS_NOW=$1 bash "$C" groups | jq -r '"\(.id):\(.risen | map(.id) | join(","))"' | tr '\n' ' '; }
now=$(date -u +%s)
at() { jq -nr --argjson s "$1" '$s | todate'; }
# Two days and a bit on, nothing reported: every entry missed one due. A goal under the person
# reaches it; a ticket under a goal, or in the inbox, sits one level up, below the person; one whose
# goal is gone from the register has nowhere further up: the person, shown under the inbox.
check 'one due missed: goals reach the person; a ticket whose goal is gone too, under the inbox' "$(risen "$(at $((now + 2 * 86400 + 60)))")" \
  'alpha:alpha beta:beta docs:docs ops:ops inbox:B-2,inbox '
check 'a risen ticket keeps its title and why' "$(HIGHNESS_NOW="$(at $((now + 2 * 86400 + 60)))" bash "$C" groups \
  | jq -r '.risen[] | select(.id == "B-2") | "\(.title) \(.why | join(",")) \(has("at") or has("goal"))"')" 'two missed false'
check 'two dues missed: D-4 rises past ops to the person, under ops' \
  "$(risen "$(at $((now + 3 * 86400 + 60)))" | tr ' ' '\n' | grep '^ops:')" 'ops:D-4,ops'
check 'and A-1, undecided in the inbox two dues, reaches the person under the inbox' \
  "$(risen "$(at $((now + 3 * 86400 + 60)))" | tr ' ' '\n' | grep '^inbox:')" 'inbox:A-1,B-2,inbox'

bash "$R" add backup "{\"kind\":\"recurring-job\",\"parent\":\"person\",\"due\":\"1d\",\"created_at\":\"$(at $((now - 86400)))\"}"
bash "$R" log append "{\"kind\":\"report\",\"entry\":\"backup\",\"at\":\"$(at "$now")\",\"result\":\"exit 1\",\"confirmed_by\":\"exit\",\"exit\":1,\"stdout_tail\":\"disk full\"}"
check 'a failed job shows under the inbox with its last success and its output' \
  "$(HIGHNESS_NOW="$(at $((now + 60)))" bash "$C" groups | jq -r 'select(.id == "inbox") | .risen[] | select(.id == "backup") | "\(.last_exit) \(.last_ok) \(.stdout_tail)"')" 'exit 1 null disk full'

echo '--- begun work found in a clone is one line of the sections, never one each here'
bash "$R" add begun-app-1 '{"kind":"pointer","parent":"inbox","source":"trace","title":"app, branch x: 1 commit not in origin/main","clone":"/r/app","unit":"b:x"}'
check 'neither an item nor risen, however old' \
  "$(HIGHNESS_NOW=2099-01-01T00:00:00Z bash "$C" groups | grep -c begun-app-1)" 0
bash "$R" add begun-app-1 '{"pr":"https://github.com/acme/app/pull/5"}'
bash "$C" link https://github.com/acme/app/pull/5 alpha 2>/dev/null
check 'its pull request linked to a goal: an entry of its own, shown there' \
  "$(bash "$C" groups | jq -c 'select(.id == "alpha") | [.items[] | .refs]') $(bash "$R" get begun-app-1 | jq -r .parent)" '[["https://github.com/acme/app/pull/5"]] inbox'

echo '--- each line is the goal: its fields, state and since'
check 'fields' "$(bash "$C" groups | jq -r 'select(.id == "beta") | "\(.done_criterion) \(.state) \(.since != null)"')" 'b parked true'
check 'usage' "$(bash "$C" groups extra >/dev/null 2>&1; echo $?)" 2

exit $fail
