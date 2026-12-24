#!/usr/bin/env bash
# crew.sh watch (highness#562): a start of a worker that hangs holds no look, is never ended midway and is not
# made twice; its message is told once, whenever Orca answers.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_hang.sh"

echo '--- the start of a worker hangs'
printf '{"key":"AB-1","title":"First","url":"https://t/AB-1","created":"2026-01-01"}\n' >"$CANDS"
again; hang 'orchestration worker-start'; n=$(reports); look
check 'the look ends' "$(reports)" $((n + 1))
until_ok 'the job after it runs' jobbed
until_ok 'the start is under way' grep -q worker-start "$T/hanging"
p=$(cut -f1 "$S/autostart/starting/AB-1"); h=$(awk '{ print $3; exit }' "$T/hanging")
look; look
check 'two looks later it is whole: no one ended it' "$(kill -0 "$p" && kill -0 "$h" && echo alive)" alive
check 'nor told it was cut off' "$(told 'AB-1')" ''
touch -t 202601010000 "$S/autostart/starting/AB-1"; look
check 'nor after an hour' "$(told 'AB-1')" ''
touch -t 202601010000 "$S/autostart/lock"; look
until_ok 'after 30 minutes another pass goes on' test "$(cat "$S/autostart/lock/pid" 2>/dev/null)" != "$p"
check 'and asks for no second worker' "$(awk '/worker-start/ { print $3 }' "$T/hanging" | sort -u | wc -l | tr -d ' ')" 1
free; until_ok 'Orca answers: it ends' test ! -e "$S/autostart/starting/AB-1"
look; until_ok 'autostart is done' idle
check 'one worker, told once' "$(starts) $(told 'AB-1: started by autostart')" '1 1'

echo '--- the message about a start hangs'
printf '{"key":"AB-2","title":"Second","url":"https://t/AB-2","created":"2026-01-01"}\n' >"$CANDS"
hang 'orchestration send'; look
until_ok 'the message is under way' grep -q send "$T/hanging"; cp "$S/autostart/starting/AB-2" "$T/ab2"
until_ok 'the pass ends all the same' idle
check 'the worker started, told to no one yet' "$(starts) $(told 'AB-2')" '2 0'
free; look; look
check 'told on the next look, once' "$(told 'AB-2: started by autostart')" 1
# The same, its process dead before it noted that the message was kept.
cp "$T/ab2" "$S/autostart/starting/AB-2"; look; look
check 'dead before its note: not told again, not counted twice' "$(told 'AB-2') $(cut -f2 "$S/autostart/starts" | grep -c AB-2)" '1 1'

[ "$fail" -eq 0 ] && echo 'watch_hang: all ok'
exit $fail
