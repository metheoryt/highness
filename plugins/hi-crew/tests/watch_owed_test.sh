#!/usr/bin/env bash
# lib/events.sh: an event is owed until Orca takes it. A wake that failed is told on a later look,
# once; a look or a send cut off anywhere loses nothing and tells nothing twice; one session's --ack
# never hides what another was not told; an older copy goes on with the same files.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_crew_watch.sh"
unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
D="$W/state/crew/watch"
due() { ls "$D/due" 2>/dev/null | grep -c 'json$'; }
wakes() { grep -c -- "--to run:.*$1" "$SENT"; }          # messages to a coordinator that say so
ev() { bash "$C" events; }
st() { printf '%s\n' "$2" >"$WR/state-$1.json"; }
# What Orca's inbox holds: every message sent so far, as it lists them.
mailed() { FAKE_INBOX="$T/inbox"; export FAKE_INBOX
  jq -Rsc '{ok: true, result: {messages: [split("\n")[] | select(. != "") | {id: "m", type: "status", run_id: "run_w1",
    created_at: "2026-01-01T00:00:00Z", to_handle: capture("--to (?<t>[^ ]+)").t, subject: "", body: .}]}}' "$SENT" >"$FAKE_INBOX"; }
rec() { bash "$C" record "O-$1" "{\"pr\":\"https://forge/pr/$1\",\"run\":\"run_w1\",\"root\":\"$WR\"}"; st "$1" '{"state":"open","ci":"pending","head":"c1","people":0}'; }

# --- a wake Orca refused: owed, shown, told on the next look, once
rec 1; bash "$C" watch
st 1 '{"state":"merged","ci":"success","head":"c1","people":0}'
touch "$T/refuse"; bash "$C" watch
check 'a refused wake: the event is there, woken no one' "$(ev | cut -f2,5,6)" "$(printf 'O-1\tPR merged\t')"
rm "$T/refuse"; : >"$SENT"; mailed; bash "$C" watch
check 'told on the next look' "$(wakes 'O-1: PR merged')" 1
check 'and says when it was seen' "$(grep -c 'PR merged on https://forge/pr/1 (seen 20' "$SENT")" 1
bash "$C" watch
check 'told once, whatever comes after' "$(wakes 'O-1: PR merged') $(due)" '1 0'
check 'one line in events for all its tries' "$(grep -c 'PR merged' "$D/events")" 1

# --- the answer to a send is lost: the inbox says whether it arrived
bash "$C" close O-1 2>/dev/null; rec 2; bash "$C" watch; : >"$SENT"
st 2 '{"state":"merged","ci":"success","head":"c1","people":0}'
touch "$T/mute"; FAKE_INBOX="$T/none" bash "$C" watch
check 'no answer and no inbox: owed' "$(due)" 1
rm "$T/mute"; mailed; bash "$C" watch
check 'it had arrived: not sent again' "$(wakes 'O-2: PR merged') $(due)" '1 0'

# --- cut off between the event and the look's own note: the same is seen again, not told again
bash "$C" close O-2 2>/dev/null; rec 3; bash "$C" watch; : >"$SENT"
cp "$D/O-3.json" "$T/snap"; st 3 '{"state":"open","ci":"pending","head":"c1","people":1}'
bash "$C" watch; cp "$T/snap" "$D/O-3.json"; bash "$C" watch
check 'cut off before the snapshot: told once' "$(wakes 'new comment(s) from people')" 1
bash "$C" record O-3 '{"waits_on":["https://forge/pr/9"]}'; st 9 '{"state":"merged"}'
bash "$C" watch; rm "$D/O-3.waits"; bash "$C" watch
check 'cut off before the note of a waited-on PR: told once' "$(wakes 'a PR it waits on was merged')" 1

# --- cut off between the event and its send: the next look sends it
: >"$SENT"; mailed; touch "$T/refuse"; st 3 '{"state":"open","ci":"pending","head":"c1","people":2}'; bash "$C" watch; rm "$T/refuse"
f=$(ls "$D"/due/*.json); jq -c 'del(.out)' "$f" >"$T/e"; cp "$T/e" "$f"; mkdir "${f%.json}.lock"; echo 999999999 >"${f%.json}.lock/pid"
sed '$d' "$D/events" >"$T/e"; cp "$T/e" "$D/events"; : >"$SENT"; bash "$C" watch
check 'cut off before the send, its lock left behind: sent once' "$(wakes 'new comment(s) from people') $(due)" '1 0'
check 'and its line is written' "$(tail -1 "$D/events" | cut -f2,6)" "$(printf 'O-3\tcoordinator')"
check 'the event cannot be kept: the snapshot stays, so the next look sees it' "$(
  mv "$D/due" "$D/due.x"; : >"$D/due"; st 3 '{"state":"open","ci":"pending","head":"c1","people":3}'; : >"$SENT"
  bash "$C" watch 2>/dev/null; rm "$D/due"; mv "$D/due.x" "$D/due"; printf '%s ' "$(wakes 'new comment')"; bash "$C" watch; wakes 'new comment')" '0 1'

# --- no terminal kept for the Run (its coordinator is a chat): sent all the same
mv "$W/state/crew/handles/run_w1" "$W/state/crew/handles/run_w8"; : >"$SENT"
st 3 '{"state":"open","ci":"pending","head":"c1","people":4}'; bash "$C" watch
check 'a Run with no terminal kept still gets its wake' "$(grep -c -- '--to run:run_w1 --from term_coord' "$SENT")" 1
mv "$W/state/crew/handles/run_w8" "$W/state/crew/handles/run_w1"

# --- a round to the worker that no one took is a round again, and the coordinator's once it closed
mkdir -p "$W/ws4"; WS4=$(cd "$W/ws4" && pwd -P); rec 4; bash "$C" record O-4 "{\"workspace\":\"$WS4\",\"dispatch\":\"ctx_4\"}"; bash "$C" watch
touch "$T/refuse"; st 4 '{"state":"open","ci":"failure","head":"c2c2c2c2c2","people":0}'; FAKE_SEND_FAIL=1 bash "$C" watch; rm "$T/refuse"; : >"$SENT"
bash "$C" watch
check 'a round no one took goes to the worker on the next look' "$(grep -c -- '--to dispatch:ctx_4 .*CI failed on c2c2c2c2' "$SENT") $(wakes 'CI failed') $(due)" '1 0 0'
touch "$T/refuse"; st 4 '{"state":"open","ci":"failure","head":"c3c3c3c3c3","people":0}'; FAKE_SEND_FAIL=1 bash "$C" watch; rm "$T/refuse"; : >"$SENT"
bash "$C" close O-4 2>/dev/null; bash "$C" watch
check 'its ticket closed meanwhile: the coordinator hears it' "$(grep -c -- '--to dispatch:' "$SENT") $(wakes 'CI failed on c3c3c3c3')" '0 1'

# --- one session's --ack: what it was shown, and its own Run's; never the rest
bash "$C" events >/dev/null; bash "$C" events --ack
check 'all shown, all read' "$(ev)" ''
line() { printf '2026-01-01T00:00:0%s\t%s\t%s\thttps://forge/pr/x\tPR merged\tcoordinator\n' "$1" "$2" "$3" >>"$D/events"; }
line 1 A-1 run_w1; line 2 B-1 run_other; line 3 A-2 run_w1
ORCA_TERMINAL_HANDLE=term_a bash "$C" events --ack
check 'a woken session reads its own Run only' "$(ORCA_TERMINAL_HANDLE=term_b bash "$C" events | cut -f2)" B-1
line 4 B-2 run_other
ORCA_TERMINAL_HANDLE=term_b bash "$C" events --ack
check 'an event that came after the list is not read by its --ack' "$(ev | cut -f2)" B-2
check 'an older copy hides none of them' "$(tail -n "+$(($(cat "$D/seen") + 1))" "$D/events" | cut -f2)" B-2

# --- an older copy marks every line read: an event no one was told stays
touch "$T/refuse"; st 3 '{"state":"merged","ci":"success","head":"c1","people":4}'; bash "$C" watch
wc -l <"$D/events" | tr -d ' ' >"$D/seen"
check 'read by an older copy, told to no one: still shown' "$(ORCA_TERMINAL_HANDLE=term_b bash "$C" events | cut -f2,5)" "$(printf 'O-3\tPR merged')"
ORCA_TERMINAL_HANDLE=term_a bash "$C" events --ack
check 'nor does the --ack of a session it was not shown to end it' "$(due)" 1
ORCA_TERMINAL_HANDLE=term_b bash "$C" events --ack; rm "$T/refuse"; : >"$SENT"; bash "$C" watch
check 'read by a session it was shown to: no one owes it' "$(ev)$(wakes 'PR merged')" 0

[ "$fail" -eq 0 ] && echo 'watch_owed_test: all ok'
exit $fail
