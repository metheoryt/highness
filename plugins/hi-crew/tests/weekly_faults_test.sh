#!/usr/bin/env bash
# weekly.sh: what goes wrong is counted over the transcripts, filed once it was seen in two pieces of work,
# and counted again four weeks after the change.
. "$(dirname "${BASH_SOURCE[0]}")/_weekly.sh"
GATE='PreToolUse:Bash hook error: [gate] a plain add is refused in /home/x/one, use the wrapper'

echo '--- the count'
failed a "$WS/one" "$GATE"; failed b "$WS/two" "$(printf '%s' "$GATE" | sed 's|one|two/deeper|')"; failed c "$WS/two" "$GATE"
failed d "$T/um/api" 'fatal: a flaky thing broke'
failed e "$T/other" "$GATE"; failed f "/gone/workspaces/else/one" "$GATE"
out=$(bash "$WK" traces "$T/um")
check 'two workspaces are two pieces of work, their sessions are not; other projects are left out' "$(printf '%s\n' "$out" | sed -n 1p | cut -f1-4)" "$(printf '2\t3\tdenied\tBash')"
check 'a message is one shape whatever its paths' "$(printf '%s\n' "$out" | grep -c plain)" 1
failed g "$T/um/api" 'error: the same call' same; failed h "$T/um/api" 'error: the same call' same
check 'a call a resumed session carries along counts once' "$(bash "$WK" traces "$T/um" | grep 'same call' | cut -f1,2)" "$(printf '1\t1')"
failed i "$T/um/api" 'error: in a script'; jq -c '. + {entrypoint: "sdk-cli"}' "$T/claude/projects/p/i.jsonl" >"$T/i" && mv "$T/i" "$T/claude/projects/p/i.jsonl"
failed j "$T/um/api" 'error: long ago' old 40
check 'headless sessions and old calls are left out' "$(bash "$WK" traces "$T/um" | grep -c 'in a script\|long ago')" 0

echo '--- seen twice: one ticket; seen once: none'
{ fault '@plain'; fault '@flaky' tool '' 'A flaky thing'; } | faults
out=$(run); check 'the pass ends well' $? 0
check 'one ticket' "$(issues 'map(.title) | join("|")')" 'The gate refuses the plain command'
b=$(issues '.[0].body')
has 'with its count' "$b" 'in 2 of 5 separate pieces of work in 28 days, 3 cases'
has 'and the smallest change' "$b" 'Name the wrapper instead.'
hasnt 'the one seen once is not even shown' "$(cat "$FAKE/faults.in")" flaky
check 'what it cost is kept' "$(logged weekly-run | jq -c '[.calls, .tokens, .cost_usd]')" '[3,3030,1.5]'
check 'the model of the faults has no tools' "$(grep -A1 -x -- --tools "$FAKE/faults.args" | sed -n 2p)" ''
run >/dev/null; check 'known: not filed again' "$(issues)" 1
id=$(logged weekly-fault | jq -r .fault)
has 'its cases can be read on this machine' "$(bash "$WK" show "$id")" '"cmd":"do it"'

echo '--- what is not filed'
reset; failed a "$WS/one" "$GATE"; failed b "$WS/two" "$GATE"
fault '@plain' rule | faults; run >/dev/null; check 'a new rule that displaces none' "$(issues)" 0
fault '@plain' rule 'the line on plain adds' | faults; run >/dev/null; has 'one that names what goes' "$(issues '.[0].body')" 'It displaces:** the line on plain adds'
reset; failed a "$WS/one" "$GATE"; failed b "$WS/two" "$GATE"; typed a "$WS/one" 'I told you the gate refuses the plain command every time'
fault '@plain' tool '' 'I told you the gate refuses the plain command' | faults; run >/dev/null
check 'a text in the words of the person is no ticket' "$(issues)" 0
check 'but a line for them' "$(logged weekly-line | jq -r .type)" fault
reset; failed a "$WS/one" "$GATE"; failed b "$WS/two" "$GATE"; fault '@plain' | faults; echo PUBLIC >"$G/vis"
run >/dev/null; check 'a public repo takes none unasked' "$(issues)" 0
reset; failed a "$WS/one" "$GATE"; failed b "$WS/two" "$GATE"; fault '@plain' | faults; echo PUBLIC >"$G/vis"
run --public >/dev/null; check 'and does with --public' "$(issues)" 1
reset; failed a "$WS/one" "$GATE"; failed b "$WS/two" "$GATE"; fault '@plain' | faults
out=$(run --dry-run); has 'a dry run says what it would do' "$out" 'acme/api (new)'
check 'and does nothing' "$(issues) $(bash "$R" log read | wc -l | tr -d ' ')" '0 0'
w='red green blue amber violet olive cyan'; for x in $w; do failed a "$WS/one" "error: it went $x"; failed b "$WS/two" "error: it went $x"; done
{ for x in $w; do fault "@$x" tool '' "It goes $x"; done; } | jq -c 'if .title == "It goes cyan" then .repo = null else . end' | faults
run >/dev/null; check 'five tickets a pass, and what can be no ticket is still a line' "$(issues) $(logged weekly-line | jq -r .text)" '5 It goes cyan (2 pieces of work)'
reset; failed a "$WS/one" "$GATE"; failed b "$WS/two" "$GATE"
fault nothing | faults; run >/dev/null; check 'a cause with no trace behind it' "$(issues)" 0

reset; jq -nc '{authority: [{id: "trees", can: "add a tree", degree: "alone", match: "tree add"}]}' >"$HIGHNESS_CONFIG"
failed a "$WS/one" "$GATE" '' 1 'git tree add x'; failed b "$WS/two" "$GATE" '' 1 'git tree add y'; run >/dev/null
has 'a denial of what the list gives is marked' "$(cat "$FAKE/faults.in")" '"list":"trees (alone): add a tree"'
failed c "$WS/two" "$GATE" '' 1 'git push it'; run >/dev/null
hasnt 'not when one of its denials was of something else' "$(cat "$FAKE/faults.in")" '"list"'
mkdir -p "$T/um/api/.claude"; echo '{"crew": {"merge": "never"}}' >"$T/um/api/.claude/highness.json"
jq -nc '{crew: {merge: "on_green"}}' >"$HIGHNESS_CONFIG"; rm "$T"/claude/projects/p/*
failed a "$WS/one" "$GATE" '' 1 'gh pr merge 1'; failed b "$WS/two" "$GATE" '' 1 'gh pr merge 2'; run >/dev/null
hasnt 'nor when the clone keeps it from the agent' "$(cat "$FAKE/faults.in")" '"list"'
rm "$T"/claude/projects/p/*; failed a "$T/um" "$GATE" '' 1 'gh pr merge 1'; failed b "$T/um" "$GATE" '' 1 'gh pr merge 2'; run >/dev/null
hasnt 'nor when it may have been about that clone' "$(cat "$FAKE/faults.in")" '"list"'
rm "$T"/claude/projects/p/*; failed a "$WS/one" "$GATE" '' 1 'gh pr merge 1'; failed b "$WS/two" "$GATE" '' 1 'gh pr merge 2'
rm -r "$T/um/api/.claude"; run >/dev/null; has 'which without that it is given' "$(cat "$FAKE/faults.in")" '"list":"merge (alone)'
git -C "$T/um/api" worktree add -q "$T/live" -b live; mkdir "$T/live/.claude"; echo '{"crew": {"merge": "never"}}' >"$T/live/.claude/highness.json"
failed c "$T/live" "$GATE" '' 1 'gh pr merge 3'; run >/dev/null; hasnt 'a workspace of its own word is heard' "$(cat "$FAKE/faults.in")" '"list"'
git -C "$T/um/api" worktree remove --force "$T/live"; rm "$T"/claude/projects/p/*
jq '.authority = [{id: "trees", can: "add a tree", degree: "alone", match: "tree add"}, {id: "tags", can: "tag", degree: "alone", match: "git tag"}]' "$HIGHNESS_CONFIG" >"$T/n" && mv "$T/n" "$HIGHNESS_CONFIG"
failed a "$WS/one" "$GATE" '' 1 'git tag x'; failed b "$WS/two" "$GATE" '' 1 'git tree add y'; run >/dev/null
has 'two things the list gives, stopped by one message, are both named' "$(cat "$FAKE/faults.in")" '"list":"tags (alone): tag; trees (alone): add a tree"'

echo '--- corrections'
reset; for s in slower quicker; do jq -nc --arg w "$s" --arg c "$WS/one" --arg at "$(at 2)" '{kind: "feedback", at: $at, session: $w, cwd: $c, text: "go \($w) here"}' | bash "$R" log append -; done
GIT_COMMITTER_DATE=$(at 2) git -C "$T/um/api" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 'Revert "speed"'
fault '@slower @quicker @revert @flag' check | faults
run >/dev/null; has 'a revert is shown' "$(cat "$FAKE/faults.in")" 'Revert'
check 'but one with a correction in one workspace may be one piece of work: no ticket' "$(issues)" 0
jq -nc --arg r "$T/um" --arg at "$(at 3)" '{kind: "report", at: $at, crew: "did", id: "d-1", root: $r, did: "set the flag"}' | bash "$R" log append -
jq -nc --arg at "$(at 2)" '{kind: "report", at: $at, crew: "undone", change: "d-1", did: "put it back"}' | bash "$R" log append -
run >/dev/null; has 'what an agent changed and someone took back is shown' "$(cat "$FAKE/faults.in")" 'set the flag: put it back'
check 'nor do a revert and a change taken back add up' "$(issues)" 0
reset; fault '@slower @quicker' check | faults
for s in slower quicker; do jq -nc --arg w "$s" --arg c "$WS/$s" --arg at "$(at 2)" '{kind: "feedback", at: $at, session: "s", cwd: $c, text: "go \($w) here"}' | bash "$R" log append -; done
run >/dev/null; has 'two of them are a fault too' "$(issues '.[0].body')" 'in 2 of'
fault '@slower @quicker' check 0 'Other words' | faults; run >/dev/null; check 'the same two, named otherwise a week on: no second ticket' "$(issues) $(logged weekly-fault | wc -l | tr -d ' ')" '1 1'
has 'the reader being off is said, not a zero' "$(cat "$FAKE/faults.in")" 'the reader of corrections is off here'

shut "$(at 0)"; HI_NOW=$((HI_NOW + 30 * 86400)); run >/dev/null; check 'corrections cannot be counted again: unknown' "$(logged weekly-recount | jq -r .verdict)" unknown
for s in slower quicker; do jq -nc --arg w "$s" --arg c "$WS/$s" --arg at "$(at 2)" '{kind: "feedback", at: $at, session: $w, cwd: $c, text: "go \($w) again"}' | bash "$R" log append -; done
fault '@slower @quicker' check | faults; run >/dev/null; hasnt 'no longer called known' "$(sed -n '/^KNOWN/,/^ANSWERED/p' "$FAKE/faults.in")" 'Other words'; check 'made twice more after the change: a fault anew' "$(logged weekly-fault | wc -l | tr -d ' ')" 2

echo '--- stale text an agent met (claims.md)'
for w in one two; do git -C "$T/um/api" worktree add -q "$T/tree/$w" -b "$w"; done
reset; out=$(cd "$T/tree/one" && bash "$WK" stale 'docs/speed.md: says the limit is ten a minute, the code allows five')
has 'no weekly look ran here: the agent is told to name it itself' "$out" 'name it in your pull request or report as well'
fault '@speed' reword '' 'The page on speed is wrong' | faults
run >/dev/null; has 'the pass is shown it' "$(sed -n '/^CASES/,/^TALK/p' "$FAKE/faults.in")" '"kind":"stale"'
check 'met in one piece of work: no ticket' "$(issues)" 0
out=$(cd "$T/tree/one" && bash "$WK" stale 'docs/speed.md: met there once more'); check 'one ran: nothing to say' "$out" ''; run >/dev/null; check 'twice in the same one: none either' "$(issues)" 0
reset; for w in one two; do (cd "$T/tree/$w" && bash "$WK" stale "docs/$w.md: the page on speed says that the limit is ten a minute") >/dev/null; done
(cd "$T/tree/one" && bash "$WK" stale 'docs/third.md: another text, logged in the same second') >/dev/null
fault '@one @two' reword '' 'The page on speed says that the limit is ten a minute' | faults
run >/dev/null; has 'in two: a ticket, whose text may repeat it, for these are no words of the person' "$(issues '.[0].body')" 'in 2 of'
out=$(bash "$WK" show "$(logged weekly-fault | jq -r .fault)"); has 'its cases can be read here' "$(printf '%s\n' "$out" | tail -2)" 'docs/two.md: the page on speed'
hasnt 'and no other text of the same second' "$out" 'docs/third.md'
run >/dev/null; out=$(sed -n '/^CASES/,/^TALK/p' "$FAKE/faults.in"); has 'which the next pass still sees' "$out" 'docs/third.md'; hasnt 'without the known ones' "$out" 'docs/two.md'
(cd "$T/tree/one" && bash "$WK" stale ' ') 2>/dev/null; check 'an empty line is refused' $? 2
for w in one two; do git -C "$T/um/api" worktree remove --force "$T/tree/$w"; done

echo '--- counted again'
# many <n>: 100 sessions in 100 workspaces, the first n with the fault
many() {
  local i s d=$T/claude/projects/p; rm -f "$d"/*
  failed one "$WS/@" "$GATE"; typed two "$WS/@" hello
  for i in $(seq 100); do
    if [ "$i" -le "$1" ]; then s=one; else s=two; fi
    sed "s/@/w$i/; s/\"call[0-9]*\"/\"c$i-$HI_NOW\"/" "$d/$s.jsonl" >"$d/w$i.jsonl"
  done
  rm "$d/one.jsonl" "$d/two.jsonl"
}
# scene <pieces of work with the fault before> <after>, of 100 each time
scene() {
  local d=$T/claude/projects/p; reset; many "$1"
  fault '@plain' | faults; run >/dev/null; none
  shut 2033-05-20T00:00:00Z "${3:-completed}"
  HI_NOW=$((HI_NOW + 20 * 86400)); run >/dev/null
  early=$(logged weekly-recount | wc -l | tr -d ' ')
  HI_NOW=$((HI_NOW + 20 * 86400))
  many "$2"
  run >/dev/null
}
scene 60 5
check 'not before four weeks' "$early" 0
check 'far fewer: helped' "$(logged weekly-recount | jq -r .verdict)" helped
has 'its result is in the ticket' "$(cat "$G/comment-1")" 'After: 5 of 100'
check 'which stays closed' "$(issues '.[0].state')" closed
run >/dev/null; check 'once' "$(logged weekly-recount | wc -l | tr -d ' ')" 1
scene 60 58
check 'as many: did not help' "$(logged weekly-recount | jq -r .verdict)" 'did not help'
check 'the ticket is open again' "$(issues '.[0].state')" open
has 'to undo the change' "$(cat "$G/comment-1")" 'Undo the change and try another kind'
HI_NOW=$((HI_NOW + 86400)); shut "$(at 0)"; HI_NOW=$((HI_NOW + 30 * 86400)); many 3; run >/dev/null
check 'closed by another change: counted again, after that one' "$(logged weekly-recount | jq -r .verdict | tr '\n' ' ')" 'did not help helped '
scene 60 58 not_planned
check 'closed as not planned: no change to count' "$(logged weekly-recount | jq -r .verdict) $(ls "$G"/comment-* 2>/dev/null)" 'no change was made '
check 'and it stays closed' "$(issues '.[0].state')" closed
HI_NOW=$((HI_NOW + 86400)); shut "$(at 0)"; HI_NOW=$((HI_NOW + 30 * 86400)); many 3; run >/dev/null
check 'closed later by a real change: counted then' "$(logged weekly-recount | jq -r .verdict | tail -n 1)" helped
scene 4 2
check 'too few: unknown' "$(logged weekly-recount | jq -r .verdict)" unknown
has 'never fixed' "$(cat "$G/comment-1")" 'not known to be fixed'
fault '@plain' | faults; run >/dev/null; check 'not filed again at once' "$(issues)" 1
HI_NOW=$((HI_NOW + 60 * 86400)); many 6; run >/dev/null; check 'eight weeks on, still there: a fault anew' "$(issues) $(logged weekly-fault | jq -r .fault | sort -u | wc -l | tr -d ' ')" '2 2'
reset; failed a "$WS/one" "$GATE"; failed b "$WS/two" "$GATE"; fault '@plain' | faults; run >/dev/null
echo '{"faults": [], "ease": [{"seen": "x", "do": "y"}]}' >"$FAKE/faults"; echo '[]' >"$G/acme_api.json"; HI_NOW=$((HI_NOW + 7 * 86400))
out=$(run); check 'a ticket that is gone holds up nothing' "$? $(logged weekly-line | jq -r .type)" '0 ease'

echo '--- a fault with no ticket'
reset; many 6; echo PUBLIC >"$G/vis"; fault '@plain' | faults; echo '{lines: [], left: map({is: .n, why: "a trifle"})}' >"$FAKE/weigh"; run >/dev/null
HI_NOW=$((HI_NOW + 30 * 86400)); many 6; run >/dev/null; check 'left out as not worth a line: not brought again at once' "$(logged weekly-line | jq -r .type | grep -c fault)" 1
HI_NOW=$((HI_NOW + 30 * 86400)); many 6; run >/dev/null; check 'eight weeks on, still there: weighed anew' "$(logged weekly-line | jq -r .type | grep -c fault)" 2
reset; many 60; echo PUBLIC >"$G/vis"; fault '@plain' | faults; run >/dev/null; none
l=$(logged weekly-line | jq -r .line); bash "$WK" answer "$l" yes >/dev/null; bash "$WK" done "$l" 'the wrapper is named'
HI_NOW=$((HI_NOW + 30 * 86400)); many 58; run >/dev/null
has 'what did not help comes to the person' "$(bash "$WK" sheet "$T/um")" 'Did not help: the wrapper is named'
HI_NOW=$((HI_NOW + 86400)); l=$(logged weekly-line | jq -r 'select(.type == "fault") | .line' | tail -n 1); bash "$WK" answer "$l" yes >/dev/null; bash "$WK" done "$l" 'a check stops it'
HI_NOW=$((HI_NOW + 30 * 86400)); many 3; run >/dev/null
check 'and the second change is counted too' "$(logged weekly-recount | jq -r .verdict | tr '\n' ' ')" 'did not help helped '
finish weekly_faults
