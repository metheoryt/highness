#!/usr/bin/env bash
# A question is worked through before the person sees it (_assistant.sh): off, settled, what may not be, enriched.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_assistant.sh"

echo '--- off'
new; on; says .; out=$(ask); has 'off: asked as ever' "$out" 'it waits for the person as a file'
check 'off: no look, no mark' "$([ -e "$T/calls" ] && echo ran)$(of 'has("work")')" false
has 'off: consider is refused' "$(bash "$C" consider "$T/q.json" 2>&1)" 'crew.assistant is not true'
mkdir -p "$T/root/.claude"; echo '{"crew":{"assistant":true}}' >"$T/root/.claude/highness.json"
has "a repo's file does not turn it on" "$(cd "$T/root" && bash "$C" consider "$T/q.json" 2>&1)" 'crew.assistant is not true'; rm -r "$T/root/.claude"

spec() { bash "$C" spec --key K-1 --title T --root "$T/root" --repo "path:$T/ws" --no-profile 2>/dev/null; }
hasnt 'off: no word of it in the spec' "$(spec)" 'A fresh agent looks each question'; desk; s=$(spec); has 'on: the spec says it' "$s" 'A fresh agent looks each question'; hasnt 'on: no marks left' "$s" '{{'

echo '--- settled: it comes to be signed'
new; says .; out=$(ask); has 'the worker is told what happens' "$out" 'a fresh agent looks it through first'
check 'kept with its outcome, open' "$(of '"\(.work.outcome) \(.closed) \(.folder)"')" 'settled null sign'
has 'the ground, found again in what it read' "$(of '.work.ground[0] | "\(.quote) | \(.from)"')" 'one store for everything we keep | /r/values.md'
S=$(box show "$(id_of question)"); has 'shown: what it is' "$S" 'it is answered already'; has 'the option that fell' "$S" 'falls away: It adds a second store.'; has 'what it proposes beside the advice' "$S" "Recommended: A"; has 'by name' "$S" 'After looking it through: B'
has 'the listing has the answer' "$(box --root "$T/root")" '→ B'
has 'its coordinator hears of it once it is ready' "$(sent)" 'it is answered already'
has 'the agent got the open tickets' "$(cat "$T/given")" 'o/r#8 Rebuild the parser'; has 'and the list of whose what is' "$(cat "$T/given")" 'AUTHORITY:'
has 'it may only look' "$(cat "$T/called")" '--restricted --permission-mode dontAsk'
check 'logged' "$(logged '"\(.key) \(.outcome) \(has("entry"))"')" 'K-1 settled false'
echo '{"body":"yes","reply":"да"}' >"$T/yes"; bash "$C" inbox answer "$(id_of question)" "$T/yes" >/dev/null 2>&1
check 'a plain yes takes what was found; both advices are kept' "$(bash "$C" choices K-1 | jq -r '"\(.picked) \(.recommended) \(.proposed) \(.desk)"')" 'B A B settled'

echo '--- what may not be settled is for the person'
no_settle() { new; says "$2"; ask "${4:-}" >/dev/null; check "$1" "$(of '"\(.work.outcome) \(.work.said) \(.work.checked)"')" "enriched settled $3"; }
no_settle 'a ground that stands nowhere' '.ground = ["this was never written anywhere"]' 'no line it gave as ground was found'
no_settle "the question's own words" '.ground = ["The parser needs a store."]' 'no line it gave as ground was found'
no_settle 'an option that is none' '.answers[0].pick = "C"' 'it did not answer every point with one of its options'
jq '.takes = "talk" | .points[0].rung = "x"' "$T/q.json" >"$T/q2.json"
LIST='[{"id":"money","can":"money","degree":"pick"}]'; jq '.points[0].rung = "money"' "$T/q.json" >"$T/q2.json"
no_settle 'a kind the list keeps for the person, by its worker' . 'your list keeps this kind of decision for you (money)' "$T/q2.json"
no_settle 'and by the look' '.kind = "money"' 'your list keeps this kind of decision for you (money)'
LIST='[]'

echo '--- a ground says whose words it is'
new; bash "$C" choice K-1 '{"question":"Old one?","took":"own","picked":null,"reply":"Keep every single table small"}'; bash "$C" choice K-1 '{"question":"Size?","ask":"m1","at":"2099-01-01T00:00:00Z","took":"own","picked":null,"reply":"Make the pages very wide"}'; bash "$C" choice K-1 '{"question":"Size?","ask":"m1","at":"2099-01-02T00:00:00Z","supersedes":"2099-01-01T00:00:00Z","took":"own","picked":null,"reply":"Make the pages narrow"}'
bash "$C" record K-1 "{\"root\":\"/gone/away\",\"workspace\":\"$T/root\"}"; cd "$T/root" || exit 1
says '.ground = ["Keep every single table small", "Rebuild the parser"]'; ask >/dev/null; cd - >/dev/null || exit 1
check 'the person'"'"'s answer, and a ticket' "$(of '[.work.ground[].from | sub(", .*"; "")] | join("|")')" 'your answer on K-1|the title of an open ticket'

G=$(cat "$T/given"); has 'an answer given anew' "$G" 'Make the pages narrow'; hasnt 'without the one it replaced' "$G" 'Make the pages very wide'

echo '--- enriched'
new; says '.outcome = "enriched" | .left = "Speed or one part."'; ask >/dev/null; S=$(box show "$(id_of question)")
has 'against the advice' "$S" 'Against the advice: A is a second store.'; has 'what is left' "$S" 'Left to decide: Speed or one part.'
out=$(bash "$C" inbox answer "$(id_of question)" "$T/yes" 2>&1); has 'a plain yes to two advices is refused' "$out" 'has two advices'
bash "$C" inbox answer "$(id_of question)" "$T/reply" >/dev/null 2>&1; check 'a named one is taken' "$(bash "$C" choices K-1 | jq -r '"\(.picked) \(.proposed)"')" 'A B'
new; says '.outcome = "enriched" | .answers = [] | .against = ""'; ask >/dev/null
hasnt 'nothing against: nothing said' "$(box show "$(id_of question)")" 'Against the advice'
bash "$C" inbox answer "$(id_of question)" "$T/yes" >/dev/null 2>&1; check 'a plain yes takes the one advice' "$(bash "$C" choices K-1 | jq -r .picked)" A

exit "$fail"
