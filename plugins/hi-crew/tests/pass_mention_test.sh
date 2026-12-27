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

# A report with no pull request: the close-out goes on from it, or it is an item.
r() { alone; [ -z "$2" ] || on "$2"; hold; R=$(prun); tkt H-2 "$R" open; bash "$C" record H-2 "{\"pr\":\"\",\"unattended\":$1}"; msg w3 worker_done "$R" ctx_H-2 'already done'; bash "$C" watch; }
r null ''; has 'started before the setting: an item' "$(stands)" 'H-2: its worker reported with no pull request'
check 'which does not say that the work went wrong' "$(cat "$S"/inbox/H-2/s-*.json | jq -r '.cause | split(" ")[0]' | sort -u)" unclosed
(msg w4 worker_done "$R" ctx_H-2 'could not'; jq -c 'if .id == "w4" then .payload = ({dispatchId: "ctx_H-2", outcome: "failed"} | tojson) else . end' "$T/mail" >"$T/m2"; cp "$T/m2" "$T/mail"); bash "$C" watch
check 'a failure after it takes its place: one item' "$(ls "$S"/inbox/H-2/s-*.json | wc -l | tr -d ' ') $(cat "$S"/inbox/H-2/s-*.json | jq -r '.cause | split(" ")[0]')" '1 failed'
msg w5 worker_done "$R" ctx_H-2 'done after all'; bash "$C" watch
check 'and a good report the place of that' "$(ls "$S"/inbox/H-2/s-*.json | wc -l | tr -d ' ') $(cat "$S"/inbox/H-2/s-*.json | jq -r '.cause | split(" ")[0]')" '1 unclosed'
bash "$C" record H-2 '{"pr":"https://github.com/team/proj/pull/5"}'; echo '{"state":"closed"}' >"$S/watch/H-2.json"; bash "$C" stand-sweep
has 'a pull request closed unmerged does not end it' "$(stands)" 'H-2: its worker reported with no pull request'
echo '{"state":"open"}' >"$S/watch/H-2.json"; bash "$C" stand-sweep; check 'an open one found since does' "$(stands)" ''
old() { f=$(ls "$S"/inbox/H-2/s-*.json); jq -c '.cause |= "failed" + .[8:]' "$f" >"$T/m2"; cp "$T/m2" "$f"; }
r null ''; old; bash "$C" record H-2 '{"pr":"https://github.com/team/proj/pull/5"}'; echo '{"state":"open"}' >"$S/watch/H-2.json"; bash "$C" stand-sweep; check 'nor does it keep one of an older version' "$(stands)" ''
# Both reports in one look, the newest first; and a good one with its pull request after a failure.
fails() { MSG_AT=$1 msg w6 worker_done "$R" ctx_H-2 'could not'; jq -c 'if .id == "w6" then .payload = ({dispatchId: "ctx_H-2", outcome: "failed"} | tojson) else . end' "$T/mail" >"$T/m2"; cp "$T/m2" "$T/mail"; }
alone; hold; R=$(prun); tkt H-2 "$R" open; bash "$C" record H-2 '{"pr":""}'; MSG_AT=2026-01-01T12:00:00Z msg w7 worker_done "$R" ctx_H-2 'done'; fails 2026-01-01T11:00:00Z; bash "$C" watch
has 'two in one look: the newest is what they see' "$(stands)" 'reported with no pull request'
alone; hold; R=$(prun); tkt H-2 "$R" open; fails 2026-01-01T11:00:00Z; bash "$C" watch; has 'a failure: an item' "$(stands)" 'reported a failure'
bash "$C" record H-2 '{"pr":"https://github.com/team/proj/pull/5"}'; MSG_AT=2026-01-01T12:00:00Z msg w7 worker_done "$R" ctx_H-2 'done'; bash "$C" watch; hasnt 'a good report with its pull request ends it' "$(stands)" 'reported a failure'
r true 'del(.crew.close_out)'; has 'no close-out: an item' "$(stands)" 'H-2: its worker reported with no pull request'
r true ''; hasnt 'closed out by the watch: none' "$(stands)" 'reported with no pull request, and nothing'

cat >"$T/view" <<'SH'
#!/bin/sh
echo '{"url":"https://github.com/team/proj/pull/5","state":"open"}'
SH
chmod +x "$T/view"; git -C "$T/ws/H-2" init -q; git -C "$T/ws/H-2" checkout -q -b b-2
p5() { echo "{\"state\":\"$1\"}" >"$T/pr5"; }; p5 open; r null ".crew.pr_state = \"cat '$T/pr5'\" | .forge.commands.pr_view = \"'$T/view' {{BRANCH}} {{PR}}\""; hasnt 'it opened one and did not record it: no item' "$(stands)" 'reported with no pull request'
p5 closed; r null ".crew.pr_state = \"cat '$T/pr5'\" | .forge.commands.pr_view = \"'$T/view' {{BRANCH}} {{PR}}\""; has 'one it opened is closed already: an item' "$(stands)" 'reported with no pull request'

[ "$fail" = 0 ] && echo 'pass_mention: all passed'
exit $fail
