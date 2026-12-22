#!/usr/bin/env bash
# crew.sh watch with the forge and Orca both hung (_watch_limit.sh), every ticket at its third skip: the
# look still ends in time for what comes after the tickets.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_limit.sh"
for i in 1 2 3 4; do
  rec $i; touch "$T/hang-$i"
done
mkdir -p "$D"
for i in 1 2 3 4; do printf '2026-01-01T00:00:00Z\n2\n\n' >"$D/H-$i.skipped"; done
touch "$T/mute"; live 99 99
s=$SECONDS; HI_WATCH_AT_ONCE=1 HI_WATCH_TOTAL=12 look; s=$((SECONDS - s))
check 'the tickets share their time' "$(grep -c 'limit 3 s' "$T/err")" 4
[ -e "$T/acct/highness-hold" ] && ok 'the budget pause runs' || no 'the budget pause did not run'
# One after another: 4 x 3 s of tickets, then 4 x 8 s of telling, and the rest of the look.
[ "$s" -lt 40 ] && ok 'they are told side by side' || no "the look took $s s"
rm "$T/mute"; HI_WATCH_AT_ONCE=4 look
check 'Orca answers: each told once' "$(for i in 1 2 3 4; do told "H-$i: the watch could not finish"; done | tr '\n' ' ')" '1 1 1 1 '
[ "$fail" -eq 0 ] && echo 'watch_limit_down: all ok'
exit $fail
