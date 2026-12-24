#!/usr/bin/env bash
# crew.sh watch: a look cut off anywhere (_watch_limit.sh): its event is told later, once, the note of
# what was seen stays whole, and the lock of a dead look blocks no one.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_limit.sh"

echo '--- cut off while an event is being sent'
rec 5; paced; look; st 5 open 1; touch "$T/mute"; look
check 'the ticket is skipped, the event told no one' "$(skipped) $(told 'H-5: 1 new comment')" 'H-5 0'
rm "$T/mute"; look; look
check 'told on the next look, once' "$(told 'H-5: 1 new comment')" 1

echo '--- the note of what was seen is replaced whole'
cp "$D/H-5.json" "$T/snap"; mkdir "$D/H-5.json.new"; st 5 open 2; look
cmp -s "$D/H-5.json" "$T/snap" && ok 'one that could not be written leaves the old one' || no 'the old note is lost'
rmdir "$D/H-5.json.new"

echo '--- the lock'
report() { bash "$HERE/../lib/register.sh" log read --entry hi-crew-watch --kind report | wc -l | tr -d ' '; }
n=$(report); mkdir "$D/lock"; echo $$ >"$D/lock/pid"; look
check 'a live look: the next does nothing, its lock stays' "$(report) $(cat "$D/lock/pid")" "$n $$"
touch -t 202601010000 "$D/lock"; look
check 'over 30 minutes old, its pid is another process: taken over' "$(report)" $((n + 1))
touch "$T/hang-5"; : >"$T/hung"
bash "$C" watch >/dev/null 2>&1 & p=$!
i=0; while [ ! -s "$T/hung" ] && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
check 'the lock names the look' "$(cat "$D/lock/pid")" "$p"
kill -9 "$p"; wait "$p" 2>/dev/null; h=$(cat "$T/hung"); rm "$T/hang-5"; n=$(report); look
check 'a look killed: the next takes its lock at once' "$(report) $(ls -d "$D/lock" 2>/dev/null)" "$((n + 1)) "
i=0; while kill -0 "$h" 2>/dev/null && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
kill -0 "$h" 2>/dev/null && no 'what the killed look had started still runs' || ok 'what it had started ends with it'

[ "$fail" -eq 0 ] && echo 'watch_limit_cut: all ok'
exit $fail
