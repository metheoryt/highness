#!/usr/bin/env bash
# lib/jobs-look.sh: on its day a job little used brings one question, and the answer is carried out by itself.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_jobs.sh"

echo '--- is it still needed?'
NEED='"needed":{"count":"cat \"$FAKE/count\"","floor":2,"on":"2033-06-01"}'
fresh; add j "{\"run\":\"true\",\"title\":\"a digest\",$REP,$NEED}"; echo 2 >"$T/count"; tick
day $((10 * D)); check 'before its day: nothing' "$(waits needed)" ''
day $((15 * D)); check 'at the floor: the day moves on, nobody hears' "$(waits needed)|$(jq .needed.at "$T/state/jobs/j.json")" "|$((B + 45 * D))"
echo 1 >"$T/count"; day $((45 * D)); day $((46 * D)); check 'below it: one question' "$(waits needed)" j
ID=$(idof needed); OUT=$(box show "$ID"); has '... with the count' "$OUT" 'Used 1 times since 2033-06-02, and you agreed on 2 at least'; has '... and what it cost' "$OUT" 'It ran 1 times since 2033-06-02'
N=$(grep -c "^j" "$T/state/jobs/runs.tsv"); day $((47 * D)); check 'it goes on until they answer' "$(grep -c '^j' "$T/state/jobs/runs.tsv")" $((N + 1))
echo '{"answer":"narrow","reply":"only the headlines"}' >"$T/say"; box answer "$ID" "$T/say" >/dev/null
check 'narrow: a ticket with their words, and the job goes on' "$(filed)|$(grep -c '^> only the headlines' "$T/body")|$(waits needed)|$(state j)" '1|1||waiting'
day $((77 * D)); check 'and it is asked about again a period later' "$(waits needed)" j
echo '{"answer":"drop","reply":"stop it"}' >"$T/say"; box answer "$(idof needed)" "$T/say" >/dev/null
check 'drop: out of the file, the register and the inbox' "$(jq -c .crew.jobs "$HIGHNESS_CONFIG")|$(bash "$R" get j)|$(waits needed)" '{}||'
check '... with their words in the log' "$(bash "$R" log read --entry j --kind decision | jq -r 'select(.job == "drop") | .state + ": " + .reply')" 'dropped: stop it'
N=$(grep -c "^j" "$T/state/jobs/runs.tsv"); day $((90 * D)); check '... and it runs no more, and is not missed' "$(grep -c '^j' "$T/state/jobs/runs.tsv")|$(risen)" "$N|"
fresh; add j "{\"run\":\"true\",\"needed\":{\"on\":\"2033-05-01\"}}"; tick; check 'a check that was agreed, with nothing to count: asked' "$(waits needed)" j
bash "$JS" answer j keep 'I read it' >/dev/null; day $D; check 'keep: not asked again before the next' "$(waits needed)|$(jq .needed.at "$T/state/jobs/j.json")" "|$((B + 30 * D))"
fresh; add j "{\"run\":\"true\",\"needed\":{\"count\":\"exit 1\",\"floor\":0,\"on\":\"2033-05-01\"}}"; tick; has 'what cannot be counted is not taken for enough' "$(box show "$(idof needed)")" 'could not be counted'
echo '{"answer":"narrow","reply":"x"}' >"$T/say"; has 'narrow with nowhere to file: said, and still asked' "$(box answer "$(idof needed)" "$T/say")|$(waits needed)" 'nothing kept'
check '... still there' "$(waits needed)" j
jq -c '.crew.inbox = false' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"; check 'with no inbox the pulse has the question' "$(bash "$JS" section | jq -r '.section + ": " + .title')" 'regular work: Is the regular job j still needed?'
fresh; bash "$JS" add b "{$CHK,$NEED}" >/dev/null 2>&1; check 'work a timer does is asked about only with a way to stop it' "$?" 2
add b "{$CHK,\"stop\":\"touch \\\"\$FAKE/stopped\\\"\",$NEED}"; tick; bash "$JS" answer b drop no >/dev/null; check '... which drop runs' "$([ -e "$T/stopped" ] && echo yes)|$(jq -c .crew.jobs "$HIGHNESS_CONFIG")" 'yes|{}'
add b "{$CHK,\"stop\":\"exit 1\"}"; bash "$JS" answer b drop no >/dev/null 2>&1; check '... and when that fails nothing is kept' "$?|$(jq -r '.crew.jobs | keys[]' "$HIGHNESS_CONFIG")" '2|b'
fresh; bash "$JS" add j '{"run":"true","rerun":false}' >/dev/null 2>&1; check 'rerun false with no repair is refused: nothing would let it run again' "$?" 2

fresh; touch "$T/refuse" "$T/lost"; add j "{\"run\":\"true\",$REP,\"needed\":{\"on\":\"2033-05-01\"}}"; tick; bash "$JS" answer j narrow less >/dev/null 2>&1; rm "$T/refuse"
at 600; bash "$JS" answer j narrow 'only one page' >/dev/null; has 'the words of an answer given again reach its ticket' "$(cat "$T/said")" '> only one page'
check 'narrow, answered again after a try that heard nothing: the ticket is found, not filed twice' "$(filed)|$(waits needed)" '1|'
fresh; add j "{\"run\":\"true\",\"needed\":{\"on\":\"2033-05-01\"}}"; tick; mkdir -p "$T/acct/projects/x"
jq -nc '{type: "user", message: {role: "user", content: "You are working inside Orca, a multi-agent IDE. You are a dispatched worker."}}' >"$T/acct/projects/x/w-1.jsonl"
has 'a worker answers nothing in the person'"'"'s place, by the launcher either' "$(CLAUDE_CONFIG_DIR="$T/acct" CLAUDE_CODE_SESSION_ID=w-1 bash "$HERE/../bin/highness" jobs answer j drop x 2>&1)|$(waits needed)" "this session is a worker's"
CLAUDE_CONFIG_DIR="$T/acct" CLAUDE_CODE_SESSION_ID=w-1 bash "$HERE/../bin/highness" jobs remove j >/dev/null 2>&1; check '... nor takes the job away' "$(waits needed)" j

echo '--- in the person'"'"'s language'
fresh; add j "{\"run\":\"true\",\"title\":\"дайджест\",$NEED}"; echo 1 >"$T/count"; tick; day $((15 * D))
jq -c '.session.language = "Russian"' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"
check 'every line of the question has its words' "$(box show --for-person "$(idof needed)" | sed '/^---/,$d; s/keep\|narrow\|drop//g; s/ j / /g' | grep '[a-z][a-z][a-z]')" ''
exit "$fail"
