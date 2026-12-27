#!/usr/bin/env bash
# lib/jobs-look.sh: regular work is done when its result is there, not when its run ended well; a run put off, a machine
# that slept and a month that goes well bring nobody anything; a system timer's work is watched the same way.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_jobs.sh"

echo '--- done is a result that is there'
fresh; touch "$T/good"; add j "{$RUN,$CHK}"; tick
check 'the result is there: done, from its time' "$(state j)|$(jq .last_ok "$T/state/jobs/j.json")" "waiting|$B"
check '... reported as confirmed by its check' "$(bash "$R" log read --entry j --kind report | jq -r '.confirmed_by + " " + .result_at')" 'check 2033-05-18T03:33:20Z'
rm "$T/good"; day $D
check 'a run that exits 0 without its result: overdue' "$(runs)|$(state j)" '2|overdue'
check '... it settles no due' "$(bash "$R" state j | jq -r .reported_at)" 2033-05-18T03:33:20Z
check '... and with no agent set to it, it is at the person at once' "$(risen)" 'j:failed '
day $((D + 2 * H)); check '... it is not run again before its time' "$(runs)" 2
touch "$T/good"; day $((2 * D)); check 'the next run brings it: over' "$(runs)|$(state j)|$(risen)" '3|waiting|'
echo 5 >"$T/rc"; day $((3 * D)); check 'a run that failed and yet brought its result is done' "$(state j)" waiting; rm "$T/rc" "$T/good"
fresh; echo "$((B - 2 * H))" >"$T/result"; add j "{$RUN,$CHK}"; tick
check 'a result that is there already needs no run' "$(runs)|$(jq .last_ok "$T/state/jobs/j.json")" "|$((B - 2 * H))"
fresh; add j "{$RUN,\"check\":\"exit 1\"}"; tick
check 'a check that cannot be read is no failure, and runs nothing again' "$(state j)|$(jq '.miss' "$T/state/jobs/j.json")" 'waiting|null'
day $((2 * H)); check '... an hour or two later neither' "$(runs)" 1
fresh; add j "{$RUN,\"check\":\"echo 2033-05-18T08:33:20+05:00\"}"; tick; check 'a time with its zone is read' "$(jq .last_ok "$T/state/jobs/j.json")" "$B"
check 'jobs.sh check says it' "$(bash "$JS" check j)" 'there, from 2033-05-18T03:33:20Z'

echo '--- put off, asleep, a system timer'
fresh; add j "{$RUN,$CHK,$REP}"; USE=95; tick; day $H; check 'held by the limits of the plan: no failure, no ticket' "$(state j)|$(filed)" 'due|0'
up $((2 * D + H)); has '... for two periods: the person hears it is that' "$(box show "$(idof late)")" 'It has not run: the limits of the plan hold it back'; USE=10
fresh; echo "$B" >"$T/result"; add b "{$CHK,$REP}"; tick; check 'work a timer does is only watched' "$(state b)|$(runs)" 'waiting|'
day $((D + 600)); check '... a little late is nothing' "$(filed)" 0
day $((5 * D)); check 'after a sleep it is given time' "$(filed)$(waits late)" 0
day $((5 * D + 3 * H)); check '... then it is late: a ticket, and the person' "$(filed)|$(waits late)" '1|b'
echo "$((B + 5 * D + 3 * H))" >"$T/result"; day $((5 * D + 5 * H)); check '... and over with its result' "$(state b)|$(waits late)" 'waiting|'
fresh; echo "$B" >"$T/result"; touch "$T/good"; add j "{$RUN,$CHK,$REP}"; add b "{$CHK,$REP}"; i=0; while [ $i -le 30 ]; do at $((i * D)); printf %s "$HI_NOW" >"$T/result"; tick; i=$((i + 1)); done
check 'a month that goes well: nothing filed, nothing asked' "$(filed)|$(ls "$T/state/jobs/asks" 2>/dev/null)|$(risen)" '0||'; rm "$T/good"
exit "$fail"
