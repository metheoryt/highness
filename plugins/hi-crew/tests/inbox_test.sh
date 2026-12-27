#!/usr/bin/env bash
# A worker's question as an item (_inbox.sh): asked once, counted, answered, refused when thin, its folder.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"

echo '--- a question'
fresh
out=$(bash "$C" ask K-1 "$T/q.json" 2>&1); id=$(id_of question)
has 'asked: its id is said' "$out" "asked $id"
check 'counted, in its place of work' "$(count)" '📥 1 sign'
check 'not in another one' "$(count "$T/other")" ''
has 'listed to sign: a minute, and it can be undone' "$(box --root "$T/root")" "to sign (1)$(printf '\n')"
has 'Orca has the same text, which names the item' "$(jq -r '.[0].body' "$T/messages")" "[item $id]"
has 'the text has what each option loses' "$(jq -r '.[0].body' "$T/messages")" 'loses: a table'
bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; sweep
check 'the same command again, and a look: asked once, nothing sent to a desktop' "$(asked) $(notes)" '1 0'
has 'show: the item and what answers it' "$(box show "$id")" "crew.sh inbox answer $id"
bash "$C" relay K-1 --id msg_0 "$T/reply" >/dev/null 2>&1
check 'answered by relay: gone from the count' "$(count)" ''
check 'and from the list' "$(box --root "$T/root" | sed -n 1p)" 'nothing waits'

fresh; : >"$T/refuse"
out=$(bash "$C" ask K-1 "$T/q.json" 2>&1); has 'Orca refuses: said, kept' "$? $out" '2 crew: ask: q-'
check 'kept: counted' "$(count)" '📥 1 sign'
rm "$T/refuse"; : >"$T/mute"; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1
check 'Orca took it and its answer was lost: found there, not asked twice' "$? $(asked)" '0 1'

fresh; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1
jq -c '. + [{id: "msg_r", run_id: "run_a", type: "status", thread_id: "msg_0", created_at: "2026-01-01T01:00:00Z", body: "Take A"}]' "$T/messages" >"$T/m2" && mv "$T/m2" "$T/messages"
sweep; check "answered with Orca's own reply: gone at the next look" "$(count)" ''
bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; check 'and the same command after it asks no one again' "$? $(asked)" '2 1'
fresh; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; has 'an open question is among the asks' "$(bash "$C" asks 2>/dev/null)" msg_0
sed 's/"state":"running","stage":"running"/"state":"failed","stage":"settled"/' "$T/bin/orca" >"$T/bin/orca3"; chmod +x "$T/bin/orca3"
stranded() { ORCA_CLI_COMMAND="$T/bin/orca3" bash "$C" stranded 2>/dev/null | jq -r .what; }
check 'its worker gone: it is stranded' "$(stranded)" unanswered
box settled "$(id_of question)" 'dropped'
check 'a settled one is not, nor stranded' "$(bash "$C" asks 2>/dev/null)$(stranded)" ''
has 'the next worker reads how it was settled' "$(bash "$C" spec --key K-1 --title T --root "$T/root" --repo "path:$T/ws" --no-profile 2>/dev/null)" 'Which store → settled with no answer sent: dropped'
bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; check 'the same question after it was settled: asked anew' "$(asked) $(count)" '2 📥 1 sign'
bash "$C" relay K-1 --id msg_1 "$T/reply" >/dev/null 2>&1
has 'and after its answer: said, not asked' "$(bash "$C" ask K-1 "$T/q.json" 2>&1) $(asked)" 'was answered already'
fresh; rm "$T/state/crew/run"; bash "$C" record K-1 '{"dispatch":"ctx_old"}'
sed 's/"orchestration worker-show")/"orchestration worker-list") jq -nc --arg w "$FAKE\/ws" "{ok: true, result: {workers: [{dispatchId: \\"ctx_a\\", liveness: \\"live\\", workspace: \\$w, worktreePath: \\$w}]}}" ;;\n  &/' "$T/bin/orca" >"$T/bin/orca2"; chmod +x "$T/bin/orca2"
echo '[{"id":"msg_h","run_id":"run_a","type":"question","thread_id":"msg_h","created_at":"2026-01-01T00:00:00Z","body":"By hand?","payload":"{\"dispatchId\":\"ctx_a\"}"}]' >"$T/messages"
ORCA_CLI_COMMAND="$T/bin/orca2" sweep; check 'a question of a round sent by hand is listed' "$(count)" '📥 1 talk'

echo '--- refused, with what is missing'
fresh
lacks() { jq "$2" "$T/q.json" >"$T/bad.json"; has "$1" "$(bash "$C" ask K-1 "$T/bad.json" 2>&1)" "$3"; }
lacks 'no text' 'del(.text)' '- text:'
lacks 'whether it can be undone' 'del(.undoable)' '- undoable:'
lacks 'what it rests on' 'del(.depends_on)' '- depends_on:'
lacks 'a minute or a talk' '.takes = "soon"' '- takes:'
lacks 'one option is no choice' '.points[0].options |= .[:1]' '- point 1: options: two'
lacks 'what an option loses' 'del(.points[0].options[1].loses)' '- point 1: option "B": loses'
lacks 'a bare no rule' '.points[0].options[1].leans_on = "no rule"' 'is a bare `no rule`'
lacks 'a recommendation that is no option' '.points[0].recommended = "C"' '"C" is no option'
lacks 'no doubt' 'del(.points[0].doubt)' '- point 1: doubt'
echo '{"left":"run it"}' >"$T/bad.json"
has 'a report that leaves something and does not say what it is about' "$(box report K-1 "$T/bad.json")" '- text:'
has 'nor does a report say what it changes' "$(jq -c 'del(.opens) + {left: "Run it."}' "$T/it.json" >"$T/bad.json"; box report K-1 "$T/bad.json")" 'what it changes for them'
has 'nor a step what a yes does' "$(jq -c 'del(.opens)' "$T/it.json" >"$T/bad.json"; bash "$C" action K-1 "$T/step.sh" "$T/bad.json" 2>&1)" 'what their yes does'
has 'a step with no word for the person' "$(bash "$C" action K-1 "$T/step.sh" 2>&1)" '{title, opens, text, undoable, depends_on}'
check 'nothing kept, no one asked' "$(count) $(asked)" ' 0'

echo '--- the first sentence: what it is, and what the answer changes'
o='- opens: one plain sentence'
lacks 'none' 'del(.opens)' "$o"
lacks 'what to do about it' 'del(.opens)' 'run the same command again'
lacks 'a bare number' '.opens = "highness-583, #12: 7?"' 'no more than a name'
lacks 'the title again' '.title = "Which store should the parser use" | .opens = .title' 'or the title'
lacks 'a whole text' '.opens = "What it is.\nWhat it changes for you."' 'more than one sentence'
jq '.title = "解析器的存储" | .opens = "解析器需要一个地方存放读取的数据，你的回答决定使用哪一种存储。"' "$T/q.json" >"$T/zh.json"
has 'one in a language with no spaces is taken' "$(bash "$C" ask K-1 "$T/zh.json" 2>&1)" 'asked q-'
fresh; jq 'del(.opens)' "$T/q.json" >"$T/old.json"; bash "$C" ask K-1 "$T/old.json" >/dev/null 2>&1; r=$?
jq '. + {opens: "The parser needs a place for its data; your answer picks it."}' "$T/old.json" >"$T/new.json"
check 'a worker whose brief does not know of it: refused, puts it in, asked' "$r $(bash "$C" ask K-1 "$T/new.json" >/dev/null 2>&1; echo $?) $(count)" '2 0 📥 1 sign'
id=$(id_of question); check 'shown first, under the title' "$(box show "$id" | sed -n '1p;3p')" "Which store
The parser needs a place for its data; your answer picks it."
has 'and in what the coordinator is sent' "$(jq -r '.[0].body' "$T/messages")" 'your answer picks it.'
fresh; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; k="$T/state/crew/inbox/K-1"; f=$(ls "$k"/q-*.json)
jq -c 'del(.opens)' "$f" >"$T/k"; cp "$T/k" "$f"
has 'one kept before the rule still shows' "$(box show "$(id_of question)")" 'The parser needs a store.'
jq '.points[0].doubt = "Another one."' "$T/old.json" >"$T/other.json"
has 'one with other points is a new one: refused' "$(bash "$C" ask K-1 "$T/other.json" 2>&1)" "$o"
jq '.depends_on = ["o/r#8"]' "$T/old.json" >"$T/other.json"; has 'nor one that rests on another thing' "$(bash "$C" ask K-1 "$T/other.json" 2>&1)" "$o"
jq '.points[0].rung = ""' "$T/old.json" >"$T/other.json"; has 'an empty kind of decision is none' "$(bash "$C" ask K-1 "$T/other.json" 2>&1)" 'asked q-'
has 'and asked again it is not refused for it' "$(bash "$C" ask K-1 "$T/old.json" 2>&1)" 'asked q-'

echo '--- the folder'
fresh
jq '.takes = "talk"' "$T/q.json" >"$T/q2.json"; jq '.undoable = false' "$T/q.json" >"$T/q3.json"
bash "$C" ask K-1 "$T/q2.json" >/dev/null; bash "$C" ask K-1 "$T/q3.json" >/dev/null
check 'a talk, and a minute that cannot be undone: to talk over' "$(count)" '📥 2 talk'
box move "$(id_of question)" sign; check 'one word moves an item' "$(count)" '📥 1 sign 1 talk'
bash "$C" close K-1 >/dev/null 2>&1; check "the ticket's close settles its questions" "$(count)" ''

exit "$fail"
