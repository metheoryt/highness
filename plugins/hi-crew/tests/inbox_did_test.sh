#!/usr/bin/env bash
# What was changed on an answer (_inbox.sh; lib/answer.sh, highness#648): written before the change, listed with its way back.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
fresh; bash "$C" record K-1 '{"asks":"file"}'; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; id=$(id_of question)
did() { jq -nc --arg o "$1" --arg b "$2" '{what: "limit 5 → 9", where: "app.conf on this box", on: $o, back: $b}' >"$T/did.json"; box did K-1 "$T/did.json"; }
has 'on a question with no answer: refused' "$(did "$id" 'put 5 back')" 'has no answer yet'
bash "$C" inbox answer "$id" "$T/reply" >/dev/null 2>&1
has 'with no way back: refused' "$(did "$id" '')" 'lacks: back'
has 'on nothing known: refused' "$(did q-none 'put 5 back')" 'no item q-none'
echo 'limit 5' >"$T/app.conf"; d=$(did "$id" "sed 's/9/5/' '$T/app.conf' >'$T/app.new' && mv '$T/app.new' '$T/app.conf'"); echo 'limit 9' >"$T/app.conf"
done_() { box done --root "$T/root" "$@"; }
out=$(done_); has 'listed: what' "$out" "$d  K-1  limit 5 → 9"; has 'on which answer, and what it chose' "$out" "on: $id (Which store → A)"
eval "$(printf '%s\n' "$out" | sed -n 's/^ *way back: //p')"; check 'its way back, as listed, works' "$(cat "$T/app.conf")" 'limit 5'
box undone "$d" 'the person asked'; has 'taken back: said' "$(done_)" 'TAKEN BACK'
e=$(did 'authority: file issues' 'close it'); has "an old brief's words, no id: kept, and said" "$e" 'is no id of the authority list'; e=$(printf '%s\n' "$e" | tail -1); check 'the newest first' "$(done_ | awk '/ d-/ { print $3 }' | sort | paste -sd ' ' -)" "$(printf '%s\n%s\n' "$d" "$e" | sort | paste -sd ' ' -)"
check 'of this place of work alone' "$(box done --root "$T/other")" 'nothing was decided or changed without you'
check 'since a day to come: none' "$(done_ --since 2999-01-01)" 'nothing was decided or changed without you'
has 'since an hour ago' "$(done_ --since 1h)" "$d"; has 'a bad --since' "$(done_ --since soon)" '--since takes'
bash "$C" close K-1 >/dev/null 2>&1; has 'it outlives its ticket' "$(done_)" "$d"
ticket K-2 "$T/root" ctx_a; jq '.undoable = true' "$T/it.json" >"$T/it2.json"; a=$(bash "$C" action K-2 "$T/step.sh" "$T/it2.json")
bash "$C" relay K-2 --action "$a" --head "$(git -C "$T/ws" rev-parse HEAD)" "$T/reply" >/dev/null 2>&1
has 'a prepared step that ran is among them' "$(done_)" 'a prepared step: Drop the old table  (it ran)'
has 'its yes lets the worker do nothing itself' "$(jq -nc --arg o "$a" '{what: "x", where: "y", on: $o, back: "z"}' >"$T/did.json"; box did K-2 "$T/did.json")" 'a yes runs it'
exit "$fail"
