#!/usr/bin/env bash
# An item answered from any session (_inbox.sh; lib/answer.sh, highness#648): a question that is a file alone, its
# answer by mail, a second answer, a worker that is gone, a yes to what cannot be undone.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
# Orca: what is sent is kept in $T/sent; $T/dead: the worker is lost; $T/down: Orca does not answer the inbox.
cat >"$T/bin/orca" <<'SH'
#!/bin/sh
case "$1 $2" in
  "orchestration ask") echo asked >>"$FAKE/orca_ask"; echo '{"ok":true,"result":{}}' ;;
  "orchestration inbox") [ ! -e "$FAKE/down" ] || exit 1; jq -c '{ok: true, result: {messages: .}}' "$FAKE/messages" ;;
  "orchestration worker-show")
    if [ -e "$FAKE/dead" ] && [ "$4" = "$(cat "$FAKE/dead")" ]; then echo '{"ok":true,"result":{"state":"failed","stage":"process_exited"}}'
    else echo '{"ok":true,"result":{"state":"running","stage":"running"}}'; fi ;;
  "orchestration run-current") echo '{"ok":true,"result":{"runId":"run_a"}}' ;;
  "orchestration run-use") echo bound >>"$FAKE/bound"; echo '{"ok":true,"result":{}}' ;;
  "orchestration reply") echo '{"ok":false,"error":{"code":"consumer_fenced","message":"another session holds it"}}'; exit 1 ;;
  "orchestration send") [ ! -e "$FAKE/refuse" ] || { echo '{"ok":false,"error":{"code":"x","message":"no"}}'; exit 1; }
    shift 2; o=''; while [ $# -gt 0 ]; do case "$1" in --body-file) o="$o --body $(cat "$2")"; shift ;; *) o="$o $1" ;; esac; shift; done
    printf '%s\n@@\n' "from:${ORCA_TERMINAL_HANDLE:-none}$o" >>"$FAKE/sent"; echo '{"ok":true,"result":{}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
SH
new() { fresh; rm -f "$T/dead" "$T/down" "$T/orca_ask" "$T/bound"; : >"$T/sent"; mkdir -p "$T/state/crew/handles"; echo term_coord >"$T/state/crew/handles/run_a"; bash "$C" record K-1 '{"asks":"file"}'; }
elsewhere() { (unset ORCA_TERMINAL_HANDLE; bash "$C" inbox "$@" 2>&1); }
ask() { bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; id=$(id_of question); }

echo '--- a question'
new; out=$(bash "$C" ask K-1 "$T/q.json" 2>&1); id=$(id_of question)
check "asked as a file: Orca's ask is not called" "$([ -e "$T/orca_ask" ] && echo called) $(count)" ' 📥 1 sign'
has 'its coordinator hears of it by mail that wakes, from no terminal of the worker' "$(cat "$T/sent")" 'from:none --to run:run_a --from term_coord'
has 'which names the command that answers it' "$(cat "$T/sent")" "inbox answer $id"
has 'an open question among the asks' "$(bash "$C" asks 2>/dev/null)" "$id	question	run_a	ctx_a"
bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; check 'the same command again tells no one twice' "$(grep -c '^@@' "$T/sent")" 1
: >"$T/sent"; out=$(elsewhere answer "$id" "$T/reply"); has 'answered from a session with no Run' "$out" 'relayed K-1 A → ctx_a'
has "it goes to the ticket's Dispatch" "$(cat "$T/sent")" '--to dispatch:ctx_a'
has 'with what it allows' "$(cat "$T/sent")" "\"on\": \"$id\""
check 'no Run is taken' "$([ -e "$T/bound" ] && echo taken)" ''
check 'gone from the count and the asks' "$(count)$(bash "$C" asks 2>/dev/null)" ''
has 'the choice is recorded, with the item'"'"'s own options' "$(bash "$C" choices K-1)" '"loses":"speed"'
: >"$T/sent"; jq '.points[0].picked = "B"' "$T/reply" >"$T/reply2"; out=$(elsewhere answer "$id" "$T/reply2"; echo "rc $?")
has 'a second answer: refused, with the first' "$out" 'it was answered already'; has 'what it was' "$out" ': A. Take A'; has 'its exit' "$out" 'rc 3'
check 'and nothing is sent' "$(cat "$T/sent")" ''
has 'on their word, a second one after all' "$(elsewhere answer "$id" --again "$T/reply2")" 'again, supersedes'
has 'the worker is told the first no longer holds' "$(cat "$T/sent")" 'This replaces their earlier answer'
has 'with the options of the item' "$(bash "$C" choices K-1 | tail -1)" '"loses":"a table"'
new; ask; out=$(elsewhere answer "$id" "$T/reply" & elsewhere answer "$id" "$T/reply2"; wait)
check 'two sessions at once: one answer goes' "$(grep -c 'dispatch:ctx_a' "$T/sent") $(printf '%s\n' "$out" | grep -c 'answered already')" '1 1'
new; ask; echo '{"body":"A","points":[{"picked":"A","reply":"A"}]}' >"$T/bare"; elsewhere answer "$id" "$T/bare" >/dev/null
check 'a pick that does not say it is an option is one' "$(bash "$C" choices K-1 | jq -r .took)" option
new; ask; echo '{"body":"neither, wait","points":[{"picked":null,"reply":"neither, wait"}]}' >"$T/mute"
has 'their words with no pick are never read as one' "$(elsewhere answer "$id" "$T/mute")" 'not what they chose'
new; ask; elsewhere answer "$id" "$T/reply" >/dev/null; jq '.title = "Next"' "$T/q.json" >"$T/next.json"; sleep 1; bash "$C" ask K-1 "$T/next.json" >/dev/null 2>&1
echo ctx_a >"$T/dead"; : >"$T/sent"; bash "$C" record K-1 '{"dispatch":"ctx_b"}' >/dev/null 2>&1
check 'it acted on an answer and asked anew before it was lost: that answer is not sent again' "$(grep -c 'dispatch:ctx_b' "$T/sent")" 0
new; ask; jq '.points[0].picked = "C"' "$T/reply" >"$T/reply3"
has 'an option it does not have' "$(elsewhere answer "$id" "$T/reply3")" 'is no option of'
check 'then it still waits' "$(count)" '📥 1 sign'
: >"$T/sent"; echo '{"body":"Do as you think","points":[{"took":"own","reply":"Do as you think"}]}' >"$T/own"; elsewhere answer "$id" "$T/own" >/dev/null
hasnt 'their own words allow no option' "$(cat "$T/sent")" 'This lets you do'
new; jq '.undoable = false' "$T/q.json" >"$T/bad.json"
has 'what cannot be undone is no option of a question' "$(bash "$C" ask K-1 "$T/bad.json" 2>&1)" 'a step for it'
jq '.points[0].options[0].undoable = false' "$T/q.json" >"$T/bad.json"
has 'nor one of its options' "$(bash "$C" ask K-1 "$T/bad.json" 2>&1)" 'a step for it'; check 'nothing kept' "$(count)" ''
has 'ask --help: the fields' "$(bash "$C" ask --help)" '"depends_on"'

# Two points with the same options: a reply in the other order gave the no to the wrong one (highness#729).
two() { new; jq '.points = [("Delete the old table?", "Send the mail?") as $q | .points[0] + {question: $q, recommended: "yes", options: [{name: "yes", loses: "a table", leans_on: "values.md, Small"}, {name: "no", loses: "speed", leans_on: "values.md, Small"}]}]' "$T/q.json" >"$T/two.json"
  bash "$C" ask K-1 "$T/two.json" >/dev/null 2>&1; id=$(id_of question); : >"$T/sent"; }
picked() { bash "$C" choices K-1 | jq -r '"\(.question) \(.picked)"' | paste -sd '|' -; }
two; echo '{"body":"mail yes, table no","points":[{"question":"Send the mail?","picked":"yes","reply":"yes"},{"question":"Delete the old table?","picked":"no","reply":"no"}]}' >"$T/swapped"
out=$(elsewhere answer "$id" "$T/swapped"); has 'points in another order: refused, naming both' "$out" 'point 1 answers "Send the mail?", and point 1 of the item is "Delete the old table?"'
check 'nothing sent, nothing recorded' "$(cat "$T/sent")$(picked)" ''
jq '.points |= reverse | .points[0].question = "  delete the  old table? "' "$T/swapped" >"$T/right"; elsewhere answer "$id" "$T/right" >/dev/null
check 'in its order each answer reaches its question' "$(picked)" 'Delete the old table? no|Send the mail? yes'
two; jq '.points |= (reverse | map(del(.question)))' "$T/swapped" >"$T/bare"; elsewhere answer "$id" "$T/bare" >/dev/null
check 'points that name no question go by their place, as ever' "$(picked)" 'Delete the old table? no|Send the mail? yes'

echo '--- its worker is gone'
new; ask; echo ctx_a >"$T/dead"
waits() { (cd "$T" && HIGHNESS_STATE="$T/state" bash "$C" stranded 2>/dev/null | jq -r .what); }
check 'the question is still open' "$(waits)" unanswered
bash "$C" record K-1 '{"dispatch":"ctx_b"}' >/dev/null 2>&1; echo ctx_b >"$T/dead"
check 'and is the next lost worker'"'"'s too' "$(waits)" unanswered
: >"$T/sent"; has 'an answer is kept, and says how it gets on' "$(elsewhere answer "$id" "$T/reply")" 'crew.sh resume K-1'
check 'nothing sent yet' "$(cat "$T/sent")" ''
rm "$T/dead"; bash "$C" record K-1 '{"dispatch":"ctx_c"}' >/dev/null 2>&1; has 'the next worker is sent it' "$(cat "$T/sent")" 'dispatch:ctx_c'
new; ask; : >"$T/refuse"; has 'Orca did not take it: said so, not that the worker is gone' "$(elsewhere answer "$id" "$T/reply")" 'the watch sends it at its next look'; rm "$T/refuse"; : >"$T/sent"; bash "$C" watch >/dev/null 2>&1
has 'Orca did not take it: the watch sends it' "$(cat "$T/sent")" 'dispatch:ctx_a'
new; : >"$T/refuse"; ask; check 'the coordinator could not be told: owed' "$(ls "$T/state/crew/watch/due")" "ask-$id.json"
rm "$T/refuse"; elsewhere answer "$id" "$T/reply" >/dev/null; : >"$T/sent"; bash "$C" watch >/dev/null 2>&1
check 'answered meanwhile: it is not told any more' "$(grep -c 'hi-crew question' "$T/sent")" 0
new; ask; bash "$C" watch >/dev/null 2>&1; bash "$C" watch >/dev/null 2>&1; check 'a look does not close it, nor list it twice' "$(count)" '📥 1 sign'
new; ask; : >"$T/down"; check 'Orca does not answer: no one reads that as no question' "$(bash "$C" stranded 2>/dev/null)" ''; rm "$T/down"

echo '--- asked by a worker that began before'
new; bash "$C" record K-1 '{"asks":""}'; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; check "it still asks through Orca" "$(cat "$T/orca_ask")" asked
id=$(id_of question)
jq -nc --arg b "Which store$(printf '\n\n')[item $id]" '[{id: "msg_0", run_id: "run_a", type: "question", thread_id: "msg_0", created_at: "2026-01-01T00:00:00Z", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"}]' >"$T/messages"
: >"$T/refuse"; elsewhere answer "$id" "$T/reply" >/dev/null; rm "$T/refuse"; bash "$C" watch >/dev/null 2>&1; has 'Orca did not take that one: the watch sends it too' "$(cat "$T/sent")" 'dispatch:ctx_a'
jq -c '.[0] as $q | . + [{id: "msg_r", run_id: "run_a", type: "status", thread_id: "msg_0", created_at: "2026-01-01T01:00:00Z", body: "A"}]' "$T/messages" >"$T/m2"; rm "$T/state/crew/answers/K-1.jsonl"; mv "$T/m2" "$T/messages"; has 'answered in Orca alone, before a look: refused, with that answer' "$(elsewhere answer "$id" "$T/reply2")" 'in Orca itself: A'
bash "$C" inbox sweep; : >"$T/sent"
has 'and a second one still goes' "$(elsewhere answer "$id" --again "$T/reply2")" 'relayed K-1 B'; has 'which says that it replaces the first' "$(cat "$T/sent")" 'This replaces their earlier answer'
rm "$T/state/crew/answers/K-1.jsonl"; jq -c '.[:1]' "$T/messages" >"$T/m2"; mv "$T/m2" "$T/messages"; jq -c 'del(.closed)' "$T/state/crew/inbox/K-1/$id.json" >"$T/m2"; mv "$T/m2" "$T/state/crew/inbox/K-1/$id.json"
: >"$T/sent"; elsewhere answer "$id" --again "$T/reply" >/dev/null; has 'answered from a session that does not hold the Run: as mail' "$(cat "$T/sent")" 'dispatch:ctx_a'

echo '--- a step that cannot be undone'
export CLAUDE_CODE_SESSION_ID=s-1 CLAUDE_CONFIG_DIR="$T/acct"; mkdir -p "$T/acct/projects/p"; J="$T/acct/projects/p/s-1.jsonl"
says() { jq -nc --arg t "$1" '{type: "user", uuid: "u-1", timestamp: "2026-01-02T00:00:00Z", origin: {kind: "human"}, message: {role: "user", content: $t}}' >>"$J"; }
shows() { jq -nc --arg t "$1" '{type: "user", message: {role: "user", content: [{type: "tool_result", content: $t}]}}' >>"$J"; }
head=$(git -C "$T/ws" rev-parse HEAD); echo '{"body":"yes, run it","reply":"yes, run it"}' >"$T/yes"
state() { bash "$C" action-show K-1 "$a" | sed -n 1p; }
step() { new; : >"$J"; says 'what waits for me'; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); bash "$C" ask K-1 --action "$a" >/dev/null 2>&1; }
yes() { elsewhere answer "$a" --head "$head" "$T/yes"; }
step; check 'asked with no call of ask' "$([ -e "$T/orca_ask" ] && echo called)" ''
says 'yes, run it'; has 'a yes before it was shown' "$(yes)" 'was not shown in this session'
shows "$(bash "$C" action-show K-1 "$a")"; has 'shown, and nothing said since' "$(yes)" 'they have said nothing here since'
says 'no, wait'; has 'the last word is another one' "$(yes)" 'no, wait'
has 'nor through relay' "$(bash "$C" relay K-1 --action "$a" --head "$head" "$T/yes" 2>&1)" 'no, wait'
has 'nothing ran' "$(state)" prepared
says 'yes, run it'; out=$(yes); has 'their own word: it runs' "$out" 'it succeeded'
check 'with where the yes is' "$(jq -r '.answer.said | .session, .message, .text' "$T/state/crew/actions/K-1/$a.json" | paste -sd '|' -)" 's-1|u-1|yes, run it'
has 'and once' "$(yes)" 'it was answered already'
step; shows "$(bash "$C" action-show K-1 "$a")"
jq -nc '{type: "user", uuid: "u-2", message: {role: "user", content: [{type: "tool_result", content: "answered"}]}, toolUseResult: {questions: [], answers: {"Run it?": "yes, run it"}}}' >>"$J"
has "a yes in the session's question dialog" "$(yes)" 'it succeeded'
step; shows "$(bash "$C" action-show K-1 "$a")"; says 'You have 1 orchestration message. yes, run it'; has 'a program typed it' "$(yes)" 'they have said nothing here since'
step; { jq -nc '{type: "user", message: {role: "user", content: "You are working inside Orca, a multi-agent IDE. You are a dispatched worker."}}'; } >"$J"
has "a worker's session answers nothing" "$(yes)" "this session is a worker's"
step; says 'no'; echo '{"body":"no","reply":"no"}' >"$T/no"; : >"$T/sent"; elsewhere answer "$a" "$T/no" >/dev/null
has 'a no: sent' "$(cat "$T/sent")" 'dispatch:ctx_a'; has 'and never run' "$(state)" prepared; check 'and gone' "$(count)" ''
has 'the next worker is told of the no' "$(bash "$C" spec --key K-1 --title T --root "$T/root" --repo "path:$T/ws" --no-profile 2>/dev/null)" "The prepared step $a: Drop the old table"
through() { jq -nc --arg b "$1" '[{id: "msg_0", run_id: "run_a", type: "question", thread_id: "msg_0", created_at: "2026-01-01T00:00:00Z", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"}]' >"$T/messages"; }
step; jq 'del(.item.by_file)' "$T/state/crew/actions/K-1/$a.json" >"$T/m" && cp "$T/m" "$T/state/crew/actions/K-1/$a.json"; through "Drop it?$(printf '\n\n')[item $a]"
elsewhere answer "$a" "$T/no" >/dev/null; check 'a no to one asked through Orca answers its question there' "$(jq -r .ask "$T/state/crew/answers/K-1.jsonl")" msg_0
step; b=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); through "The verdict? approve: action $a. comment: action $b."
elsewhere answer "$b" "$T/no" >/dev/null; check 'a no to one step leaves a question over several open' "$(jq -r .ask "$T/state/crew/answers/K-1.jsonl")" "$b"
shows "$(bash "$C" action-show K-1 "$a")"; shows "$(bash "$C" action-show K-1 "$b")"
jq -nc '{type: "user", uuid: "u-3", message: {role: "user", content: [{type: "tool_result", content: "answered"}]}, toolUseResult: {questions: [], answers: {"The verdict?": "Approve (Recommended)"}}}' >>"$J"
echo '{"body":"approve","points":[{"question":"The verdict?","took":"option","picked":"approve","reply":"Approve (Recommended)"}]}' >"$T/verdict"
has 'a verdict over several steps, asked through Orca: the one they chose runs' "$(bash "$C" relay K-1 --id msg_0 --action "$a" --head "$head" "$T/verdict" 2>&1)" 'it succeeded'
unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR

echo '--- a report'
new; jq -c '. + {left: "Run the live check."}' "$T/it.json" >"$T/r.json"; id=$(box report K-1 "$T/r.json" | awk '{ print $2 }')
echo '{"body":"Run it yourself","reply":"Run it yourself"}' >"$T/words"; : >"$T/sent"; elsewhere answer "$id" "$T/words" >/dev/null
has 'their words go to the worker' "$(cat "$T/sent")" 'Run it yourself'; check 'and it is gone' "$(count)" ''
echo ctx_a >"$T/dead"; : >"$T/sent"; bash "$C" record K-1 '{"dispatch":"ctx_b"}' >/dev/null 2>&1; has 'the worker died with them unread: the next one is sent them' "$(cat "$T/sent")" 'dispatch:ctx_b'
new; id=$(box report K-1 "$T/r.json" | awk '{ print $2 }'); bash "$C" close K-1 >/dev/null 2>&1
has 'of a closed ticket: kept, and says no one is sent it' "$(elsewhere answer "$id" "$T/words")" 'no worker is sent it'; check 'gone too' "$(count)" ''

exit "$fail"
