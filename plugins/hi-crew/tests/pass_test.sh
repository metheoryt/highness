#!/usr/bin/env bash
# The watch holds a Run itself (lib/pass.sh, highness#660): whose Run is taken and whose never, the pane that
# comes back, work started and resumed under it with no chat open, and the way back.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"
look() { bash "$C" hold-runs; }   # the part of a look under test

# --- off: nothing of it, whatever else is on
for off in 'del(.crew.unattended)' 'del(.crew.inbox)'; do
  alone "$off"; tkt O-1 run_a open; look
  check "off ($off): no tab is opened" "$(panes)" 0
  check 'no Run is taken' "$(cat "$T/binds" 2>/dev/null)" ''
  [ -e "$S/pass" ] && no 'and nothing of it is written' || ok 'and nothing of it is written'
done
alone 'del(.crew.unattended)'; mkdir -p "$T/root/.claude"; echo '{"crew": {"process": "Team process.", "unattended": true}}' >"$T/root/.claude/highness.json"
(cd "$T/root" && look); check "a repo's file never turns it on" "$(panes)" 0
echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"

# --- a Run of its own
alone; look
R=$(prun); H=$(pane)
check 'on, no Run named: one is made and held by the tab' "$(held_by "$R")" "$H"
check 'by one tab' "$(panes)" 1
has 'whose title says it may be closed' "$(cat "$T/panes")" 'safe to close'
has 'in the main checkout of the place of work' "$(cat "$T/panes")" "path:$T/root"
look; look; check 'the next looks change nothing' "$(panes) $(prun)" "1 $R"
rm -f "$T/live/$H"; look
check 'closed by hand: there again after the next look, with the same Run' "$(panes) $(prun)" "2 $R"
check 'held by the new tab' "$(held_by "$R")" term_p2
has 'crew.sh runs names who holds it' "$(tkt O-1 "$R" open; bash "$C" runs)" "$R${TAB}pass"
rm -f "$T/bound/$R"; look
[ "$(prun)" != "$R" ] && [ -n "$(prun)" ] && ok 'Orca has no such Run any more: a new one' || no "a new Run: $(prun)"
check 'its open ticket goes on under the new one' "$(bash "$C" get --last O-1 | jq -r .run)" "$(prun)"
R=$(prun); H=$(pane); echo 'highness: holds a Run, safe to close' >"$T/title.$H"
rm -f "$S"/pass/*.json; on ".crew.autostart.run = \"$R\""; N=$(panes); look
check 'its record lost: known by its title, and no second tab' "$(prun) $(pane) $(panes)" "$R $H $N"

# --- a tab with a bare shell in it, as a restart of Orca may leave it: what is typed there would be run
H=$(pane); : >"$T/shell.$H"; look
check 'a shell in the tab: closed, and another holds the same Run' "$(tail -1 "$T/closed") $(held_by "$R") $(panes)" "$H $(pane) $((N + 1))"
[ "$(pane)" != "$H" ] && ok 'which is a new one' || no "still $H"

# --- Orca has no such Run, and the look that saw it could make no other: a later one still moves its tickets
R=$(prun); rm -f "$T/bound/$R"; : >"$T/nopane"; look; rm "$T/nopane"; look
check 'its ticket is moved by the look that could' "$(bash "$C" get --last O-1 | jq -r .run)|$(held_by "$(prun)")" "$(prun)|$(pane)"

# --- the Run crew.autostart.run names
alone; look; R=$(prun); tkt O-2 "$R" open; on '.crew.autostart.run = "run_a"'; rm -f "$S/handles/run_a"; t() { HI_NOW=$((1800000000 + $1)) look; }
t 0; t 300; t 700; check 'named after the watch had its own: not while that one has open tickets' "$(prun)" "$R"
bash "$C" close O-2 >/dev/null 2>&1; echo term_a >"$S/handles/run_a"; t 800; t 1100; t 1500; check 'then it is the named one, and no second beside it' "$(prun) $(held_by run_a)" "run_a $(pane)"
alone '.crew.autostart.run = "run_a"'; : >"$T/live/term_a"; look
check 'held by a chat: left with it, and no tab is opened' "$(held_by run_a) $(panes)" 'term_a 0'
rm -f "$T/live/term_a"; t 0; check 'the chat closed: not at once, it may be coming back' "$(panes)" 0
t 300; t 700; check 'nobody for ten minutes: this Run is taken, not a second one made' "$(prun) $(held_by run_a) $(panes)" 'run_a term_p1 1'
: >"$T/live/term_a"; printf term_a >"$T/bound/run_a"; echo term_a >"$S/handles/run_a"; look
check 'a chat took it (run --take): left with it, the tab closed' "$(held_by run_a) $(cat "$T/closed")" 'term_a term_p1'
check 'and no other is opened' "$(panes)" 1
rm -f "$T/live/term_a"; t 2000; check 'that chat closed: waited for again' "$(panes)" 1
t 2700; check 'then taken back' "$(held_by run_a)" term_p2
alone '.crew.autostart.run = "run_a"'; t 0; : >"$T/down"; t 700; rm "$T/down"; check 'Orca down: nothing is taken' "$(panes)" 0
t 90000; check 'time with no look does not count' "$(panes)" 0

# --- two places whose tabs stand in one clone
alone; look; H=$(pane); echo '{"root": "'"$T"'/other", "run": "run_o", "handle": "term_o", "mine": true}' >"$S/pass/other.json"
jq -nc '{ok: true, result: {terminals: [{handle: "term_o", title: "highness: holds a Run, safe to close"}]}}' >"$T/terms"
rm -f "$T/live/$H" "$T/closed"; look; hasnt "another place's tab is left alone" "$(cat "$T/closed" 2>/dev/null)" term_o

# --- cut off midway, or refused
alone '.crew.autostart.run = "run_a"'; t 0; : >"$T/shell.term_p1"; HI_PASS_START=0 t 300; HI_PASS_START=0 t 700
check 'the tab opened and nothing ran in it: closed' "$(cat "$T/closed")" term_p1
t 710; check 'and tried at the next look, with no new wait' "$(held_by run_a) $(panes)" 'term_p2 2'
alone; : >"$T/nobind"; look
check 'Orca did not bind it: the tab is closed again' "$(cat "$T/closed")" term_p1
check 'said to nobody yet' "$(stands)" ''
look; look; has 'the third look in a row: it is an item' "$(stands)" 'cannot hold its Run'
rm "$T/nobind"; look; bash "$C" stand-sweep; check 'gone once it is held' "$(stands)" ''
alone; jq -nc '{ok: true, result: {terminals: [{handle: "term_old", title: "highness: holds a Run, safe to close"}, {handle: "term_x", title: "zsh"}]}}' >"$T/terms"; look
has 'a tab of ours that holds nothing is closed as a new one opens' "$(cat "$T/closed")" term_old
hasnt 'no other is' "$(cat "$T/closed")" term_x

[ "$fail" = 0 ] && echo 'pass: all passed'
exit $fail
