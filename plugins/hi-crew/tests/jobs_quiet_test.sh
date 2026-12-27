#!/usr/bin/env bash
# lib/jobs-look.sh: regular work that goes well brings the person nothing, on a machine that is always on and on one that
# is off in the work's own hours. Each tick is a real one, so it takes a week and not a month of them.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_jobs.sh"

# Days as they are lived: ticks 3h apart at most while the machine is up, and after each one nothing may wait for the
# person, nor just before a run that will bring the result (`seen`). The nightly job's run brings its result itself; b's timer works at 09:33, or at once after a start later than that.
days() { # <the hours of the day it ticks at> <days> [<the first hour on day 0>]
  local i=0 h noise=''
  while [ $i -lt "$2" ]; do
    for h in $1; do
      [ "$i" -gt 0 ] || [ "$h" -ge "${3:-0}" ] || continue
      at $((i * D + (h - 3) * H)); [ "$h" -lt 9 ] || [ "$(cat "$T/result.b" 2>/dev/null || echo 0)" -gt $((HI_NOW - 12 * H)) ] || printf %s "$HI_NOW" >"$T/result.b"
      tick; [ -z "$(ls "$T/state/jobs/asks" 2>/dev/null)$(waits late)$(risen)" ] || noise="$noise $i/$h"
    done; i=$((i + 1))
  done; echo "$(filed)|$noise"
}
# Built outside the call: bash 3.2 takes braces inside a quoted $(…) apart.
N="{$RUN,$CHK,$REP,\"size\":\"long\"}"
N=$(printf '%s' "$N" | jq -c '.run = "ls \"$HIGHNESS_STATE/jobs/asks\" >>\"$FAKE/seen\" 2>/dev/null; " + .run')
quiet() { fresh; rm -f "$T/seen"; touch "$T/good"; add n "$N"; add b "{\"check\":\"cat \\\"\$FAKE/result.b\\\"\",$REP}"; echo "$B" >"$T/result.b"; }
quiet; check 'a week on a machine that is always on: nothing filed, nothing asked' "$(days '0 3 6 9 12 15 18 21' 7)" '0|'
check '... and the job did run' "$([ "$(runs)" -ge 6 ] && echo yes)" yes
# Off at night, its hours, and first on at 15:00, so its time comes when the machine has been up for long: each run waits until it is a full period overdue, and that is no fault of the job.
quiet; check 'a week on one that is off at night: nothing either' "$(days '9 12 15 18 21' 8 15)|$(cat "$T/seen" 2>&1)" '0||'
check '... and the job did run' "$([ "$(runs)" -ge 3 ] && echo yes)" yes; rm "$T/good"
exit "$fail"
