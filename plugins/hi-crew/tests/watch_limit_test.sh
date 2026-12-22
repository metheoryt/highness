#!/usr/bin/env bash
# crew.sh watch (highness#542): a hung call about one ticket costs that ticket's look and nothing else.
# The others, the budget pause, autostart and the jobs go on, and the look says whom it skipped.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_limit.sh"

for i in 1 2 3 4; do rec $i; done
touch "$T/cands0"; CANDS="$T/cands0" look
check 'nothing hangs: no one skipped' "$(skipped)|$(cat "$T/err")" '|'
rm -f "$T/job"; rm -rf "$T/state/jobs"

echo '--- three of four tickets hang'
touch "$T/hang-1" "$T/hang-2" "$T/hang-3"; for i in 1 2 3 4; do st $i merged 0; done
s=$SECONDS; HI_WATCH_AT_ONCE=2 look; s=$((SECONDS - s))
check 'the other ticket is looked at' "$(told 'H-4: PR merged')" 1
check 'autostart still runs' "$(starts)" 2
i=0; while [ ! -e "$T/job" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
check 'the jobs still run' "$(cat "$T/job" 2>/dev/null)" x
check 'the look says whom it skipped' "$(grep -c 'watch: H-[123]: skipped' "$T/err")" 3
check 'and so does its report' "$(skipped)" 'H-1 H-2 H-3'
check 'the hung calls are gone' "$(for p in $(cat "$T/hung"); do ! kill -0 "$p" 2>/dev/null || echo "$p"; done)" ''
check 'its lock is gone' "$(ls -d "$D/lock" 2>/dev/null)" ''
[ "$s" -lt 60 ] && ok 'they hang side by side, not one after another' || no "the look took $s s"

[ "$fail" -eq 0 ] && echo 'watch_limit: all ok'
exit $fail
