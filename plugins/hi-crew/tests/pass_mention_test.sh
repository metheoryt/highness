#!/usr/bin/env bash
# What belongs to no ticket, with the setting on (lib/pass.sh, lib/events.sh, highness#660): people's words in a
# channel reach the person with every chat closed, and never go into the watch's own tab.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"
hold() { bash "$C" hold-runs; }
# --- words addressed to the person in a channel belong to no ticket
M='{"url":"https://chat.example/1","time":"2026-01-01T10:00:00Z","text":"asks for a date"}'
alone; hold; echo "$M" | bash "$C" mention team
check 'no chat open: an item, and nothing is sent to the tab' "$(stands)|$(cat "$T/sent")" 'channel team: 1 mention|'
alone; echo term_a >"$S/handles/run_a"; hold; echo "$M" | bash "$C" mention team
check 'a chat that closed is no chat' "$(stands)|$(cat "$T/sent")" 'channel team: 1 mention|'
alone; echo term_a >"$S/handles/run_a"; : >"$T/live/term_a"; printf term_a >"$T/bound/run_a"; hold; echo "$M" | bash "$C" mention team
check 'a chat is open: told there, no item' "$(stands)|$(sent run:run_a | grep -c 'asks for a date')" '|1'

# A call for help: its worker's report since then ends it, one from before does not.
alone; hold; R=$(prun); tkt H-1 "$R" open
mail() { MSG_AT=$1 msg "$2" "$3" "$R" ctx_H-1 'which key?'; }
mail 2026-01-01T10:00:00Z w1 worker_done; mail 2026-01-01T11:00:00Z e1 escalation; bash "$C" watch
has 'a call for help after a report: an item' "$(stands)" 'H-1: its worker needs someone'
mail 2026-01-01T12:00:00Z w2 worker_done; bash "$C" stand-sweep; check 'its report since: gone' "$(stands)" ''

[ "$fail" = 0 ] && echo 'pass_mention: all passed'
exit $fail
