#!/usr/bin/env bash
# crew.sh autostart (_autostart.sh): a candidate the person's command prints with a reason instead of
# a start, {"skip": "<why>"} (highness#406): never started, and named by `held` while it is so.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

# row <n> [<json merged in>]: ticket AB-<n>, created in the order of n.
row() { local x=${2-}; [ -n "$x" ] || x='{}'
  jq -cn --arg n "$1" --argjson x "$x" '{key: "AB-\($n)", title: "T\($n)", url: "https://t/AB-\($n)", created: "2026-01-0\($n)"} + $x'; }
WHY='its repo is not in the list'
SKIP="{\"skip\": \"$WHY\"}"
tries() { ls "$S/autostart/tried" 2>/dev/null | tr '\n' ' '; }
pass() { bash "$C" autostart; }
held() { bash "$C" held; }

# --- a dry run says it and writes nothing
reset; cfg '{"max_active": 1}'
{ row 1 "$SKIP"; row 2; } >"$CANDS"
out=$(bash "$C" autostart --dry-run)
has 'a skip row, dry run: said with its reason' "$out" "skip	AB-1	$WHY; not started"
has 'a skip row, dry run: it takes no slot' "$out" 'would-start	AB-2'
check 'a skip row, dry run: nothing written' "$(ls "$S/autostart" 2>/dev/null | wc -l | tr -d ' ')" 0

# --- a real pass: named, not started, no try and no slot spent
pass >/dev/null
check 'a skip row: not started, and it takes no slot' "$(started_keys)" 'AB-2 '
check 'a skip row: no try spent' "$(tries)" 'AB-2 '
check 'a skip row: the pulse hears, with the reason' "$(held)" "autostart skips AB-1: $WHY"
bash "$C" close AB-2 2>/dev/null; pass >/dev/null
check 'a skip row: logged once, not every pass' "$(grep -c "AB-1	$WHY" "$S/autostart/log")" 1

# --- the cause gone: it starts, and the line goes
row 1 >"$CANDS"; pass >/dev/null
check 'the cause gone: it starts' "$(started_keys)" 'AB-2 AB-1 '
check 'the cause gone: nothing left to say' "$(held)" ''

# --- the label gone: the command prints no row, and the line goes
reset; row 1 "$SKIP" >"$CANDS"; pass >/dev/null
check 'before the label goes: named' "$(held)" "autostart skips AB-1: $WHY"
: >"$CANDS"; pass >/dev/null
check 'the label gone: nothing left to say' "$(held)" ''

# --- the slots filled before its turn: still named; once the cause is gone, no old reason is kept
reset; { row 1; row 2 "$SKIP"; } >"$CANDS"; pass >/dev/null
check 'the slots filled before its turn: named all the same' "$(started_keys)[$(held)]" "AB-1 [autostart skips AB-2: $WHY]"
bash "$C" close AB-1 2>/dev/null
{ row 1 '{"key": "AB-0"}'; row 2; } >"$CANDS"; pass >/dev/null
check 'the cause gone, the slots filled before its turn: the old reason is not kept' "$(started_keys)[$(held)]" 'AB-1 AB-0 []'

# --- a ticket somebody already works on is not named
reset; cfg '{"max_active": 2}'
bash "$C" record AB-1 '{"dispatch":"ctx_hand","run":"run_aaa111","taken":"2026-01-01T00:00:00Z"}'
{ row 1 "$SKIP"; row 2 "$SKIP"; } >"$CANDS"; pass >/dev/null
check 'started by hand: not named, another is' "$(held)" "autostart skips AB-2: $WHY"

# --- the reason is one line, whatever the command put in it
reset; row 1 '{"skip": " not\tin\nAB-9\tthe  list "}' >"$CANDS"; pass >/dev/null
check 'tabs and newlines in the reason: one line, one ticket' "$(held)" 'autostart skips AB-1: not in AB-9 the list'

# --- no reason given is still no start; null and false are no skip
reset; cfg '{"max_active": 9}'
{ row 1 '{"skip": ""}'; row 2 '{"skip": true}'; row 3 '{"skip": null}'; row 4 '{"skip": false}'; } >"$CANDS"
pass >/dev/null
check 'skip null or false: started as before; empty or true: not' "$(started_keys)" 'AB-3 AB-4 '
check 'a skip with no reason: named, and that is said' "$(held)" \
  'autostart skips AB-1, AB-2: the candidates command skips it and gives no reason'

exit $fail
