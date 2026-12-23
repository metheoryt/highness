#!/usr/bin/env bash
# crew.sh watch: a ticket skipped look after look (_watch_limit.sh): the coordinator hears it once, and
# what the ticket had to tell once it answers.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_limit.sh"
for i in 1 2 3; do rec $i; done; paced; look
touch "$T/hang-1" "$T/hang-2" "$T/hang-3"; for i in 1 2 3; do st $i merged 0; done; look

echo '--- skipped again and again: the coordinator hears it once'
rm "$T/hang-2" "$T/hang-3"; live 99 99; look
[ -e "$T/acct/highness-hold" ] && ok 'the budget pause still runs' || no 'the budget pause did not run'
check 'back again: what it had to tell is told, once' "$(told 'H-2: PR merged') $(told 'H-3: PR merged')" '1 1'
check 'two skips in a row wake no one' "$(told 'could not finish looking')" 0
look; look
check 'the third does, and the fourth says no more' "$(told 'H-1: the watch could not finish looking at it since')" 1
rm "$T/hang-1"; look; look
check 'it answers again: its news, once' "$(told 'H-1: PR merged') $(ls "$D" | grep -c skipped)" '1 0'

[ "$fail" -eq 0 ] && echo 'watch_limit_streak: all ok'
exit $fail
