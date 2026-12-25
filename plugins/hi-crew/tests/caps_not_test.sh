#!/usr/bin/env bash
# What holds nothing (_caps.sh): reports, another place of work, crew.inbox off. What cannot be read holds.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_caps.sh"

echo '--- reports'
busy; for k in B-1 B-2 B-3 B-4 B-5; do worker $k; echo "{\"title\":\"$k\",\"text\":\"Done.\",\"left\":\"Read it\",\"undoable\":true,\"depends_on\":[]}" >"$T/r"; bash "$C" inbox report $k "$T/r" >/dev/null; done
ready N-1; auto; check 'five reports hold nothing' "$(count) $(new)" '📥 5 sign N-1 '


echo '--- its place alone, and what cannot be read'
busy; mkdir -p "$T/far"; git -C "$T/far" init -q; for k in E-1 E-2 E-3 E-4 E-5; do worker $k; bash "$C" record $k "{\"root\":\"$T/far\"}"; ask $k; done
ready N-1; auto; check 'five in another place of work hold nothing here' "$(new)" 'N-1 '
busy; worker F-1; ask F-1; ready N-1; f=$(ls "$S"/inbox/F-1/q-*.json); cp "$f" "$T/whole"; printf '{"id":' >"$f"; auto
check 'an item that cannot be read: nothing starts' "$(new)" ''
has 'and why is said, with the file' "$(box 2>/dev/null | sed -n 1p)" "cannot be read ($f)"
bash "$C" record F-1 "{\"root\":\"$T/far\"}"; check 'of a ticket in another place: nothing is held here' "$(dry | cut -f1,2 | grep N-1)" "would-start${TAB}N-1"
bash "$C" record F-1 "{\"root\":\"$T/root\"}"; cp "$T/whole" "$f"; mkdir -p "$S/actions/GONE-1" "$S/inbox/.findings" "$S/answers"; echo '{' | tee "$S/actions/GONE-1/a-1.json" >"$S/inbox/.findings/x.json"
hasnt 'nor by one of a closed ticket, nor by a finding' "$(dry)" 'cannot be read'
echo '{' >"$S/answers/F-1.jsonl"; has 'answers that cannot be read: held, and the file is named' "$(dry)" "cannot be read ($S/answers/F-1.jsonl)"; rm "$S/answers/F-1.jsonl"
echo '{' >"$S/inbox/F-1/r-1.json"; hasnt 'a report that cannot be read holds nothing' "$(dry)" 'cannot be read'
mkdir -p "$S/inbox/A-0"; echo '{' >"$S/inbox/A-0/r-1.json"
has 'nor hides the question after it from the listing' "$(box 2>/dev/null)" 'to sign (1)'; has 'which names it' "$(box)" "$S/inbox/A-0/r-1.json cannot be read"; rm -r "$S/inbox/A-0" "$S"/inbox/F-1/r-*.json
for w in ' ' '[]'; do echo "$w" >"$f"; has "an item that holds [$w] cannot be read" "$(dry)" "cannot be read ($f)"; done
bash "$C" record F-1 "{\"root\":\"$T/gone\"}"; has 'nor is one of a ticket whose place is gone passed over' "$(dry)" "cannot be read ($f)"
bash "$C" record F-1 "{\"root\":\"$T/root\"}"; cp "$T/whole" "$f"; auto; check 'all can be read: it starts' "$(new)" 'N-1 '


echo '--- crew.inbox off'
busy; for k in A-1 A-2 A-3 A-4 A-5; do ask $k; done; ready N-1
on '.crew.autostart.max_active = 30 | del(.crew.inbox, .crew.unattended)'; : >"$T/live/term_a"; printf term_a >"$T/bound/run_a"; auto
check 'the same five files hold nothing' "$(new)" 'N-1 '

[ "$fail" = 0 ] && echo 'caps_not: all passed'
exit $fail
