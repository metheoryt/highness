#!/usr/bin/env bash
# The other kinds of item (_inbox.sh): a prepared step, a report, a finding, and what came through Orca alone.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"

# It can be undone: the yes to one that cannot is inbox_answer_test.sh.
jq -c '.undoable = true' "$T/it.json" >"$T/it2.json" && mv "$T/it2.json" "$T/it.json"
echo '--- a prepared step'
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); sweep
has 'a step opens with what a yes does' "$(box show "$a" | sed -n 3p)" 'your yes deletes it'
check 'a step is to sign before its question' "$(count)" '📥 1 sign'
bash "$C" ask K-1 --action "$a" >/dev/null 2>&1; sweep
m="$T/state/crew/actions/K-1/$a.json"; cp "$m" "$T/m"; jq -c 'del(.item.opens, .item.asked_at)' "$T/m" >"$m"
has 'a step from before the rule can still be asked about, and shows' "$(bash "$C" ask K-1 --action "$a" 2>&1; box show "$a")" 'Nothing reads it now.'; cp "$T/m" "$m"
check 'asked: still one item' "$(count) $(asked)" '📥 1 sign 1'
has 'the question carries the check line' "$(jq -r '.[0].body' "$T/messages")" 'NOT INDEPENDENTLY CHECKED'
box move "$a" talk; check 'moved' "$(count)" '📥 1 talk'; box move "$a" sign
bash "$C" relay K-1 --action "$a" --head "$(git -C "$T/ws" rev-parse HEAD)" "$T/reply" >/dev/null 2>&1
check 'a yes runs it: gone' "$(count) $(bash "$C" action-show K-1 | cut -f2)" ' applied'
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); bash "$C" ask K-1 --action "$a" >/dev/null 2>&1
bash "$C" relay K-1 --id msg_0 "$T/reply" >/dev/null 2>&1
check 'a no: gone, and never run' "$(count) $(bash "$C" action-show K-1 | cut -f2)" ' prepared'
has 'a no is not asked again' "$(bash "$C" ask K-1 --action "$a" 2>&1)" 'was answered or run already'
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json")
box settled "$a" 'they said no'
check 'a no in chat: settled, not run after' "$(count) $(bash "$C" action-show K-1 | cut -f2)" ' settled'
bash "$C" relay K-1 --action "$a" --head "$(git -C "$T/ws" rev-parse HEAD)" "$T/reply" >/dev/null 2>&1
check 'a yes after that runs nothing' "$? $(bash "$C" action-show K-1 | cut -f2)" '2 settled'
s=$(bash "$C" spec --key K-1 --title T --root "$T/root" --repo "path:$T/ws" --no-profile 2>/dev/null)
has 'the next worker is not told it was approved' "$s" "Action $a, never approved and never run, settled as: they said no"
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); bash "$C" ask K-1 --action "$a" >/dev/null 2>&1
bash "$C" relay K-1 --action "$a" --head 0000000000000000000000000000000000000000 "$T/reply" >/dev/null 2>&1
check 'a yes to another HEAD runs nothing: the step still waits' "$(count) $(bash "$C" action-show K-1 | cut -f2)" '📥 1 sign prepared'
jq --arg a "$a" '.depends_on = [$a]' "$T/q.json" >"$T/q4.json"; bash "$C" ask K-1 "$T/q4.json" >/dev/null 2>&1
bash "$C" relay K-1 --action "$a" --head "$(git -C "$T/ws" rev-parse HEAD)" "$T/reply" >/dev/null 2>&1
check 'a yes to a step answers its question, not a newer one that rests on it' "$(jq -r '.answer.ask' "$T/state/crew/actions/K-1/$a.json") $(id_of question | cut -c1-2) $(count)" 'msg_0 q- 📥 1 sign'
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json")
jq --arg a "$a" '.depends_on = [$a]' "$T/q.json" >"$T/q4.json"; bash "$C" ask K-1 "$T/q4.json" >/dev/null 2>&1
bash "$C" relay K-1 --id msg_0 "$T/reply" >/dev/null 2>&1
check 'an answer to a question that rests on a step leaves the step' "$(count) $(id_of step)" "📥 1 sign $a"
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json")
jq -nc --arg b "May I run $a?" '[{id: "msg_s", run_id: "run_a", type: "question", thread_id: "msg_s", created_at: "2026-01-01T00:00:00Z", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"}]' >"$T/messages"
sweep; check "a step asked about with Orca's own ask: the question is an item beside it, never guessed to be it" "$(count)" '📥 1 sign 1 talk'
bash "$C" relay K-1 --id msg_s "$T/reply" >/dev/null 2>&1; check 'so its answer leaves the step waiting' "$(count)" '📥 1 sign'
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); bash "$C" ask K-1 --action "$a" >/dev/null 2>&1
jq -c '. + [{id: "msg_r", run_id: "run_a", type: "status", thread_id: "msg_0", created_at: "2026-01-01T01:00:00Z", body: "What does it touch?"}]' "$T/messages" >"$T/m2" && mv "$T/m2" "$T/messages"
sweep; bash "$C" ask K-1 --action "$a" >/dev/null 2>&1
check 'answered in Orca with a question back: the step still waits, and is asked about again' "$(count) $(asked)" '📥 1 sign 2'
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); bash "$C" ask K-1 --action "$a" >/dev/null 2>&1
jq -c --arg b "While $a waits, may I do X?" '. + [{id: "msg_t", run_id: "run_a", type: "question", thread_id: "msg_t", created_at: "2026-01-02T00:00:00Z", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"}]' "$T/messages" >"$T/m2" && mv "$T/m2" "$T/messages"
sweep; check 'a later question that names a step already asked about is an item of its own' "$(count)" '📥 1 sign 1 talk'
bash "$C" relay K-1 --id msg_t "$T/reply" >/dev/null 2>&1; check 'its answer leaves the step' "$(count)" '📥 1 sign'
jq -c 'map(if .id == "msg_t" then .id = "msg_u" | .thread_id = "msg_u" else . end)' "$T/messages" >"$T/m2" && mv "$T/m2" "$T/messages"
bash "$C" relay K-1 --action "$a" --head "$(git -C "$T/ws" rev-parse HEAD)" "$T/reply" >/dev/null 2>&1
check 'and the yes to the step answers its own question' "$(jq -r '.answer.ask' "$T/state/crew/actions/K-1/$a.json")" msg_0
fresh; a=$(bash "$C" action K-1 "$T/step.sh" "$T/it.json"); box settled "$a" 'not needed'
jq -nc --arg b "$a is gone, may I go on?" '[{id: "msg_s", run_id: "run_a", type: "question", thread_id: "msg_s", created_at: "2026-01-01T00:00:00Z", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"},
  {id: "msg_n", run_id: "run_a", type: "question", thread_id: "msg_n", created_at: "2026-01-01T00:00:00Z", body: "whose?", payload: "{}"}]' >"$T/messages"
sweep; has 'one asked past the form opens with whose it is' "$(box show "$(id_of question)")" 'The agent on K-1 (One) asks you this'
check 'a question that only mentions a settled step is its own; one of no known worker is not taken' "$(count)" '📥 1 talk'

echo '--- a report'
fresh; echo '{"left":" "}' >"$T/r0.json"
box report K-1 "$T/r0.json" >/dev/null; check 'nothing left: nothing waits' "$(count)" ''
jq -c '. + {left: "Run the live check."}' "$T/it.json" >"$T/r.json"
box report K-1 "$T/r.json" >/dev/null; bash "$C" close K-1 >/dev/null 2>&1
check 'it outlives its ticket' "$(count)" '📥 1 sign'
id=$(id_of report); has 'its first sentence is kept' "$(box show "$id" | sed -n 3p)" 'your yes deletes it'; has 'show: what is left' "$(box show "$id")" 'Left for you: Run the live check.'
box seen "$id"; check 'seen: gone' "$(count)" ''
has 'seen is for a report alone' "$(ticket K-1 "$T/root" ctx_a; bash "$C" ask K-1 "$T/q.json" >/dev/null; box seen "$(id_of question)")" 'waits for an answer'

echo '--- sent through Orca alone'
fresh
jq -nc '[{id: "msg_x", run_id: "run_a", type: "question", thread_id: "msg_x", created_at: "2026-01-01T00:00:00Z", body: "Raw?\nmore", payload: "{\"dispatchId\":\"ctx_a\"}"},
  {id: "msg_y", run_id: "run_a", type: "worker_done", created_at: "2026-01-02T00:00:00Z", subject: "merged", body: "Left: a check.", payload: "{\"dispatchId\":\"ctx_a\"}"}]' >"$T/messages"
sweep; sweep
check 'a question and a report that were not filed: listed once each' "$(count)" '📥 1 sign 1 talk'
has 'a report nobody filed opens with what it is' "$(box show "$(id_of report)" | sed -n 3p)" 'This is what the agent on K-1 (One) said at the end'
has 'the report whole' "$(box show "$(id_of report)")" 'Left: a check.'
bash "$C" relay K-1 --id msg_x "$T/reply" >/dev/null 2>&1; check 'its answer closes the question' "$(count)" '📥 1 sign'
box seen "$(id_of report)"; sweep; check 'a report that was seen does not come back' "$(count)" ''
jq -c '. + [.[1] + {id: "msg_z", created_at: "2026-01-03T00:00:00Z", body: "Left: another."}]' "$T/messages" >"$T/m2" && mv "$T/m2" "$T/messages"
sweep; has 'its next report is an item of its own' "$(box show "$(id_of report)")" 'Left: another.'
fresh; box report K-1 "$T/r0.json" >/dev/null
echo '[{"id":"msg_y","run_id":"run_a","type":"worker_done","created_at":"2026-01-02T00:00:00Z","subject":"merged","payload":"{\"dispatchId\":\"ctx_a\"}"}]' >"$T/messages"
sweep; check 'a worker that said nothing is left: no item of its report' "$(count)" ''

echo '--- a finding'
fresh
G() { bash "$HERE/../lib/goal.sh" "$@"; }
HIGHNESS_NOW=2026-03-01T12:00:00Z G open build '{"title":"Build","done_criterion":"works","due":"9w","plan":"First the parser, then the editor."}' >/dev/null
bash "$C" link K-1 build >/dev/null 2>&1
jq -nc '{type: "plan", about: "build", stands: "First the parser", said: "the editor first", said_at: "2099-01-01T00:00:00Z", by: "agent", what: "the editor went first", fix: "write it down"}' \
  | bash "$C" findings add - >/dev/null
bash "$C" watch >/dev/null 2>&1; bash "$C" watch >/dev/null 2>&1
has "listed in the place of its goal's tickets, with no session open" "$(box --root "$T/root")" 'finding  the editor went first'
check 'listed once; not in another place' "$(box --root "$T/root" | grep -c 'editor went') $(count "$T/other")" '1 '
has 'a finding opens with what it is' "$(box show "$(id_of finding)" | sed -n 3p)" 'does not fit the plan of the goal build (Build): on your yes'
I=$(cat "$T/state/crew/inbox/.findings"/*.json)
echo '{"answer":"no","reply":"no"}' >"$T/no"; f=$(id_of finding); box answer "$f" "$T/no" >/dev/null; check 'answered: gone' "$(count)" ''
has 'answered again: refused, with the first' "$(box answer "$f" "$T/no")" 'answered already'
# Tickets that stand still under no goal, or under a direction, are not said to be a goal's.
stood() {
  rm -rf "$T/state"; export HIGHNESS_NOW=2026-03-01T12:00:00Z; local i f   # K-1 would be newer than the clock here
  [ "$1" = inbox ] || G open "$1" '{"kind":"direction","title":"The way","bar":"x","due":"9w"}' >/dev/null
  for i in 1 2 3; do bash "$HERE/../lib/register.sh" add "A-$i" "{\"kind\":\"pointer\",\"parent\":\"$1\",\"key\":\"A-$i\"}" >/dev/null; done
  HIGHNESS_NOW=2026-03-09T12:00:00Z; bash "$C" findings check >/dev/null; f=$(bash "$C" findings list --open | jq -r .finding)
  mkdir -p "$T/state/crew/inbox/.findings"; printf '%s' "$I" | jq -c --arg i "$f" '.id = $i' >"$T/state/crew/inbox/.findings/$f.json"
  box show "$f" | sed -n 3p; unset HIGHNESS_NOW
}
has 'tickets of no goal' "$(stood inbox)" 'The tickets that belong to no goal have not moved'
has 'tickets of a direction' "$(stood way)" 'The tickets under the direction way (The way), a line of work'

echo '--- a file that cannot be read'
fresh; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; I="$T/state/crew"; q=$(id_of question); mkdir -p "$I/inbox/A-0" "$I/actions/A-0" "$I/inbox/.findings" "$I/answers" "$I/watch/due"
check 'a question waits' "$(count)" '📥 1 sign'
broken() { # <what> <file> <what it holds>
  printf '%s' "$3" >"$2"; check "a broken $1: it stands beside the question" "$(count)" '📥 1 sign 1 stuck'
  has "a broken $1 is named" "$(box --root "$T/root")" "cannot be read: $2"; rm "$2"
}
broken report "$I/inbox/A-0/r-1.json" '{'; broken step "$I/actions/A-0/a-1.json" '{'; broken finding "$I/inbox/.findings/f-1.json" '[]'; broken 'empty file' "$I/inbox/A-0/q-1.json" ' '
broken 'answers file' "$I/answers/K-1.jsonl" '{'
printf '{\n{"key":"K-1","ask":"%s"}\n' "$q" >"$I/answers/K-1.jsonl"; check 'an answer after a broken line still counts' "$(count)" '📥 1 stuck'; rm "$I/answers/K-1.jsonl"
printf '{' >"$I/inbox/K-1/$q.json"; echo '{}' >"$I/watch/due/ask-$q.json"; echo '{"reply":"A"}' >"$T/a"
check 'a question that cannot be read is not taken for answered' "$(count)" '📥 1 stuck'
has 'it opens with what is wrong' "$(box show "$q" | sed -n 3p)" 'is damaged'
has 'show names its file' "$(box show "$q")" "$I/inbox/K-1/$q.json"
has 'an answer to it is refused, with why' "$(box answer "$q" "$T/a")" 'cannot be read'
has 'so is settling it' "$(box settled "$q" done)" 'cannot be read'
bash "$C" watch >/dev/null 2>&1; check 'its mail to the coordinator is not dropped' "$(ls "$I/watch/due" | grep -c "ask-$q")" 1

exit "$fail"
