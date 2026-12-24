#!/usr/bin/env bash
# A worker's question as an item (_inbox.sh): asked once, counted, notified, answered, refused when thin, its folder.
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
check 'notified once' "$(cat "$T/notified")" 'highness: to sign | K-1: Which store'
bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; sweep
check 'the same command again, and a look: asked once, notified once' "$(asked) $(notes)" '1 1'
has 'show: the item and what answers it' "$(box show "$id")" 'crew.sh relay K-1 --id msg_0'
bash "$C" relay K-1 --id msg_0 "$T/reply" >/dev/null 2>&1
check 'answered by relay: gone from the count' "$(count)" ''
check 'and from the list' "$(box --root "$T/root")" 'nothing waits'

fresh; : >"$T/refuse"
out=$(bash "$C" ask K-1 "$T/q.json" 2>&1); has 'Orca refuses: said, kept' "$? $out" '2 crew: ask: q-'
check 'kept: counted' "$(count)" '📥 1 sign'
rm "$T/refuse"; : >"$T/mute"; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1
check 'Orca took it and its answer was lost: found there, not asked twice' "$? $(asked)" '0 1'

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
has 'a step with no word for the person' "$(bash "$C" action K-1 "$T/step.sh" 2>&1)" '{title, text, undoable, depends_on}'
check 'nothing kept, no one asked or notified' "$(count) $(asked) $(notes)" ' 0 0'

echo '--- the folder'
jq '.takes = "talk"' "$T/q.json" >"$T/q2.json"; jq '.undoable = false' "$T/q.json" >"$T/q3.json"
bash "$C" ask K-1 "$T/q2.json" >/dev/null; bash "$C" ask K-1 "$T/q3.json" >/dev/null
check 'a talk, and a minute that cannot be undone: to talk over' "$(count)" '📥 2 talk'
box move "$(id_of question)" sign; check 'one word moves an item' "$(count)" '📥 1 sign 1 talk'
bash "$C" close K-1 >/dev/null 2>&1; check "the ticket's close settles its questions" "$(count)" ''

echo '--- no command for a notification'
fresh; : >"$T/nonotify"; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; check 'the count alone' "$(count) $(notes)" '📥 1 sign 0'

exit "$fail"
