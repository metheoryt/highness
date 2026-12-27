#!/usr/bin/env bash
# lib/jobs-look.sh: a failure is filed once for an agent, and reaches the person once, when a full period more has passed.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_jobs.sh"

echo '--- a failure: an agent first, the person once'
fresh; touch "$T/good"; add j "{$RUN,$CHK,$REP}"; tick; rm "$T/good"
day $D; day $((D + 600)); day $((D + 1200))
check 'one ticket, where the entry says' "$(filed)|$(sed 's/.*--github/--github/; s/ -- .*//' "$T/calls")" '1|--github o/r create --label fix --label auto'
has '... it says what went wrong and how to read the rest' "$(cat "$T/body")" 'its last run ended well, but its result is not there'
has '... by a command, not by the output' "$(cat "$T/body")" 'highness jobs failure j'
check '... nothing of it is at the person' "$(risen)$(waits late)" ''
up $((2 * D + 1200)); check 'the next run goes on while the repair is open, with no second ticket' "$(runs)|$(filed)" '3|1'
up $((2 * D + 4 * H)); check 'a full period more: the inbox has it' "$(waits late)" j
up $((3 * D + 1200)); check '... once' "$(grep -l . "$T/state/jobs/asks"/*.json | wc -l | tr -d ' ')" 1
ID=$(idof late); has '... and says what is needed' "$(box show "$ID")" 'Left for you: find what stops it'; has '... with the ticket' "$(box show "$ID")" 'https://github.com/o/r/issues/1'
has 'it stands still in the listing' "$(box)" 'The regular job j has brought no result since 2033-05-18'
has 'it takes no answer' "$(echo '{"answer":"keep","reply":"x"}' >"$T/say"; box answer "$ID" "$T/say")" 'no question'
box seen "$ID" >/dev/null; day $((3 * D + 2400)); check 'seen: it does not come back' "$(waits late)" ''
touch "$T/good"; up $((4 * D + 1200)); check 'the result is there: all of it goes' "$(state j)|$(ls "$T/state/jobs/asks")|$(risen)" 'waiting||'
has '... and the ticket is told' "$(cat "$T/said")" '(agent) The job `j` has its result again'
rm "$T/good"; day $((5 * D + 1200)); day $((5 * D + 1800)); check 'a new failure is a new ticket' "$(filed)" 2
touch "$T/closed" "$T/good"; day $((5 * D + 3 * H)); check 'its ticket closed: the next run comes at once' "$(state j)" waiting
fresh; touch "$T/refuse"; echo 3 >"$T/rc"; add j "{$RUN,$REP}"; tick; day 600
check 'a ticket that is refused: the person has it at once' "$(risen)" 'j:failed '
up $((2 * D + 4 * H)); has '... and hears why' "$(box show "$(idof late)")" 'could not be filed: tracker: no such label'
rm "$T/refuse" "$T/rc"; day $((2 * D + 6 * H)); check '... tried again later' "$(filed)" "$(grep -c create "$T/calls")"
fresh; echo 3 >"$T/rc"; add j "{$RUN,$REP,\"rerun\":false}"; tick; day 600; day $((2 * D)); check 'where a second run could do harm none starts' "$(runs)" 1
touch "$T/closed"; day $((2 * D + 2 * H)); check '... until the ticket is closed' "$(runs)" 2
rm "$T/closed"; day $((2 * D + 2 * H + 600)); check 'that run failed too: a failure of its own, with its own ticket' "$(filed)" 2
day $((5 * D)); day $((5 * D + 2 * H)); check '... which holds it again' "$(runs)" 2; rm "$T/rc"
fresh; add j "{$RUN,$CHK,$REP}"; mkdir -p "$T/state/jobs"; echo "{\"pid\":999999999,\"started\":$((B - 60)),\"since\":$((B - 60))}" >"$T/state/jobs/j.json"; tick
check 'a run that was cut off is a failure too' "$(jq -r .miss.why "$T/state/jobs/j.json")|$(filed)" 'its last run was cut off|1'
fresh; touch "$T/refuse" "$T/lost"; echo 3 >"$T/rc"; add j "{$RUN,$REP}"; tick; day 600; rm "$T/refuse"; day $((2 * H))
check 'an attempt with no answer that filed it all the same: found, not filed twice' "$(filed)|$(jq -r .miss.ticket "$T/state/jobs/j.json")" '1|https://github.com/o/r/issues/9'
fresh; echo 3 >"$T/rc"; add j "{$RUN,$REP}"; mkdir -p "$T/state/jobs"; echo "{\"since\":$B,\"failed_at\":$B,\"miss\":{\"at\":$B,\"why\":\"x\",\"tried\":$B}}" >"$T/state/jobs/j.json"; day $((2 * H))
check 'a tick cut off before it was filed: filed later' "$(filed)" 1
fresh; add j "{$RUN,\"repair\":{}}"; tick; day $H; day $((3 * H)); check 'its ticket is read where it was filed' "$(sed 's/.*--github/--github/; s/ read .*/ read/' "$T/read")" '--github o/r read'; rm "$T/rc"
fresh; echo "$B" >"$T/result"; add b "{$CHK,$REP}"; tick; up $((2 * D)); touch "$T/closed"; up $((2 * D + 6 * H)); check "a timer's ticket closed: it has its time" "$(filed)" 1
rm "$T/closed"; up $((4 * D)); day $((4 * D + 600)); check '... and still nothing is a new failure, with its own ticket' "$(filed)" 2
fresh; echo "$B" >"$T/result"; touch "$T/refuse" "$T/lost"; add b "{$CHK,$REP}"; tick; up $((2 * D)); echo "$((B + 2 * D + H))" >"$T/result"; day $((2 * D + 2 * H))
has 'one filed with no answer is told of the result too' "$(tail -n 1 "$T/calls")" 'comment r-9'
fresh; echo 3 >"$T/rc"; add j "{$RUN,$REP}"; tick; day 600; bash "$JS" remove j >/dev/null; rm "$T/rc"
has 'a job stopped while it is repaired: its ticket is told' "$(cat "$T/said")" 'there is nothing left to repair'
exit "$fail"
