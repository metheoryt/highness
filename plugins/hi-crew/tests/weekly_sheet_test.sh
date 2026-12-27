#!/usr/bin/env bash
# weekly.sh: what it proposes to the person, on one sheet of what is worth their time, in the order the last call gave
# it; the answers; the inbox and the pulse; what is looked at again; the budget line.
. "$(dirname "${BASH_SOURCE[0]}")/_weekly.sh"
C="$L/crew.sh"
M="$T/um/api/CLAUDE.md"
rules() { # writes the instructions and the proposals to drop them
  printf '%s\n' 'Always run the linter by hand before a commit.' 'Say which files you touched in the summary.' 'Name the branch after the ticket it serves.' \
    'Keep the summary under ten lines, please.' 'Never commit a secret or a token to the repo.' 'See /no/such/place/notes.md for how to deploy.' >"$M"
  echo 'lint-staged runs the linter before each commit' >"$T/um/api/hook.sh"
  jq -nc --arg f "$M" --arg h "$T/um/api/hook.sh" '
    def o: {file: $h, quote: "runs the linter before each commit"}; def d($q; $g; $o): {file: $f, quote: $q, ground: $g, other: $o, gone: null, fault: null, why: "drop \($q[:12])"};
    {drops: [d("Never commit a secret or a token to the repo."; "stale"; o), d("Words that stand nowhere in the file"; "duplicate"; o), d("Say which files you touched in the summary."; "old"; o),
      d("Keep the summary under ten lines, please."; "no-help"; null), d("Name the branch after the ticket it serves."; "stale"; {file: $h, quote: "words that are not there"}),
      d("Always run the linter by hand before a commit."; "replaced"; o), (d("See /no/such/place/notes.md for how to deploy."; "stale"; null) | .gone = "/no/such/place/notes.md"),
      d("Say which files you touched in the summary."; "duplicate"; o), d("Keep the summary under ten lines, please."; "duplicate"; o)]}' >"$FAKE/rules"
}
ideas() { jq -nc --arg p "$1" '{ideas: [range(5) | {idea: "\($p) idea \(.)", try: "try it", checked: "x"}], dropped: [{idea: "\($p) was tried", why: "it cost more"}]}' >"$FAKE/ideas"; }
ease() { jq -nc --arg s "$1" '{faults: [], ease: [{seen: "\($s) was asked again", do: "say \($s) at once", why: "twice"}]}' >"$FAKE/faults"; }
sheet() { bash "$WK" sheet "$T/um"; }
of() { sheet | awk -v t="$1" '$2 == t' | wc -l | tr -d ' '; }
first() { sheet | awk -v t="$1" '$2 == t { if (!n++) print $1 }'; }

# weigh <jq program over the lines weighed, each by its `n` and `text`>: the last call's reply
weigh() { printf '%s' "$1" >"$FAKE/weigh"; }

echo '--- what is found'
rules; ideas a; ease cost
out=$(run); check 'the pass ends well' $? 0
check 'no number holds any kind back' "$(logged weekly-line | jq -r .type | sort | uniq -c | awk '{ printf "%s%s ", $2, $1 }')" 'drop4 ease1 idea5 '
check 'nor the sheet' "$(sheet | grep -c '^  w-')" 10
has 'a rule against something rare and costly is not proposed' "$out" 'it guards against something rare and costly'
has 'nor one whose words are not there' "$out" 'its words are not in that file'
has 'nor one whose proof is not there' "$out" 'what shows it is not where it is said to be'
has 'nor on a ground of its own' "$out" 'no ground of the four'
has 'nor as no help with no count behind it' "$out" 'no count shows that it did not help'
check 'a dropped idea is kept with its reason' "$(logged weekly-dropped | jq -r .why)" 'it cost more'
check 'the rules and ideas are read with files only' "$(grep -A1 -x -- --tools "$FAKE/rules.args" | sed -n 2p)" 'Read,Grep,Glob'

echo '--- the answer'
e=$(first ease); d=$(first drop)
bash "$WK" done "$e" x >/dev/null 2>&1; check 'nothing is done before a yes' $? 2
has 'a yes says what is to be done' "$(bash "$WK" answer "$e" yes)" 'To do: say cost at once'
bash "$WK" done "$e" 'the reply says it' ; has 'and what was done is kept' "$(bash "$WK" readout "$T/um")" 'the reply says it'
bash "$WK" answer "$d" no 'I want it' >/dev/null
check 'both leave the sheet' "$(sheet | grep -c '^  w-')" 8

echo '--- the next week'
run >/dev/null; check 'a second pass in the week brings no second sheet' "$(logged weekly-sheet | wc -l | tr -d ' ')" 1
HI_NOW=$((HI_NOW + 7 * 86400)); ideas a; ease cost
run >/dev/null
hasnt 'the declined one does not come back' "$(sheet)" "$d"
check 'nothing new: the week says so in one line' "$(sheet)" '2033-05-25: Nothing worth your time this week'
check 'and nothing was asked of the last call' "$(grep -c sheet "$FAKE/calls")" 1
hasnt 'what was answered yes does not either' "$(sheet)" "$e"
has 'the model is told what was declined' "$(cat "$FAKE/rules.in")" '"answer":"no"'
check 'and what was left with no answer' "$(grep -c '"answer":"no answer"' "$FAKE/rules.in")" 8
has 'the readout counts them' "$(bash "$WK" readout "$T/um")" 'yes 1, no 1, no answer'
HI_NOW=$((HI_NOW + 86400)); ease speed; run >/dev/null; has 'a week that had nothing holds back no later find' "$(sheet)" 'speed was asked again'
has 'the last call hears their words' "$(sed -n '/^ANSWERED/,/^LINES/p' "$FAKE/sheet.in")" '"words":"I want it"'
hasnt 'the calls whose text may leave the machine do not' "$(cat "$FAKE/faults.in" "$FAKE/rules.in" "$FAKE/ideas.in")" 'I want it'

echo '--- weighed'
reset; ideas a; ease cost
weigh '(.[] | select(.type == "ease")) as $e | map(select(.type == "idea")) as $i | {lines: [{is: $i[2].n, worth: "It saves you an evening."}, {is: $e.n, with: [$i[0].n, $i[2].n, "l99"], worth: "You ask once."}, {is: $i[2].n, worth: "again"}, {is: "l98", worth: "no such line"}, {is: $i[3].n, worth: " "}], left: [{is: $i[1].n, why: "a trifle"}, {is: $e.n, why: "kept all the same"}]}'
run >/dev/null; i=$(first idea); e=$(first ease)
check 'the order is the one given, each line once' "$(sheet | awk '/^  w-/ { printf "%s ", $2 }')" 'idea ease '
check 'under each what it changes for them' "$(sheet | sed -n 5p)" '      It saves you an evening.'
has 'and what one yes would do besides' "$(sheet)" '      with it: a idea'; has 'in the pulse too' "$(bash "$WK" section "$T/um")" 'With it: a idea'
check 'left out, said by another, not judged' "$(logged weekly-sheet | jq -c '[(.left | length), (.into | length), .left[]]') $(bash "$WK" readout "$T/um" | grep -o 'waiting to be weighed.*')" '[1,1,"a trifle"] waiting to be weighed 2'
m=$(logged weekly-sheet | jq -r '.into | keys[0]'); bash "$WK" answer "$m" yes >/dev/null 2>&1; check 'one said by another has no answer of its own' $? 2
check 'one yes does them all' "$(bash "$WK" answer "$e" yes | grep -c 'say cost at once\|and: Try it')" 2
bash "$WK" done "$e" 'both made'; check 'and both are done' "$(bash "$WK" readout "$T/um" | grep -c ': both made')" 2
none; weigh '{lines: [], left: map({is: .n, why: "nothing in it"})}'; HI_NOW=$((HI_NOW + 7 * 86400)); run >/dev/null
has 'what was left out is told as that' "$(cat "$FAKE/ideas.in")" '"answer":"not brought"'
hasnt 'without the reason, which may be in their words' "$(cat "$FAKE/ideas.in")" 'a trifle'
has 'which the last call alone is given' "$(cat "$FAKE/sheet.in")" '"why":"a trifle"'
has 'nothing worth it: said so' "$(sheet)" 'Nothing worth your time this week'
has 'in the pulse too, in one line' "$(bash "$WK" section "$T/um")" 'Nothing worth your time this week'
HI_NOW=$((HI_NOW + 3 * 86400)); check 'for two days' "$(bash "$WK" section "$T/um")" ''
reset; ease cost; echo '{"lines": [], "left": []}' >"$FAKE/sheet"; run >/dev/null; check 'none kept and none named: nothing worth it, and none waits' "$? $(sheet | grep -c Nothing) $(bash "$WK" readout "$T/um" | grep -o 'waiting to be weighed.*')" '0 1 waiting to be weighed 0'
hasnt 'one found in the same pass has no answer yet' "$(sed -n '/^ANSWERED/,$p' "$FAKE/rules.in")" '"answer"'
reset; ease cost; run >/dev/null; check 'a week with one matter: one line' "$(sheet | grep -c '^  w-')" 1
reset; run >/dev/null; has 'an empty one says so' "$(sheet)" 'Nothing worth your time this week'
reset; ease cost; out=$(run --dry-run); has 'a dry run shows the sheet' "$out" 'worth it: l1'
check 'and keeps nothing of it' "$(bash "$R" log read | wc -l | tr -d ' ') $(sheet)" '0 nothing waits'

echo '--- read alone'
reset; failed a "$WS/one" 'the gate says no 1'; failed b "$WS/two" 'the gate says no 2'; fault @gate | jq '.repo = null' | faults; ideas a
jq -nc --arg f "$M" '{drops: []}' >"$FAKE/rules"
weigh '(.[] | select(.type == "fault")) as $f | (map(select(.type == "idea"))) as $i | {lines: [{is: $f.n, worth: "No stops.", proposed: "Name the wrapper.", happened: "Twice this week.", risk: "None seen."}, {is: $i[0].n, worth: "Less to read."}], left: []}'
run >/dev/null; S=$(sheet); k=$(logged weekly-sheet | jq -r '.lines[0]')
has 'the sheet opens with what it is and what a word on it changes' "$(printf '%s\n' "$S" | sed -n 1p)" 'This is the weekly look at how your agents work'
check 'a line: what is proposed, what it changes, what happened, what it risks' "$(printf '%s\n' "$S" | sed -n 4,7p)" "  $k  Name the wrapper.
      No stops.
      What happened: Twice this week.
      The risk: None seen."
has 'one the last call said less of is shown with what was kept' "$S" 'idea  a idea '
has 'the last call is given the cases of a fault' "$(cat "$FAKE/sheet.in")" 'in 2 of 2 pieces of work'
has 'and of what it was told of' "$(cat "$FAKE/sheet.in")" '"cases":"x"'
has 'the pulse has them too' "$(bash "$WK" section "$T/um")" 'What happened: Twice this week. The risk: None seen. Yes or no'
hasnt 'no other call is given them' "$(HI_NOW=$((HI_NOW + 7 * 86400)); run >/dev/null; cat "$FAKE/faults.in" "$FAKE/rules.in" "$FAKE/ideas.in")" 'Twice this week'
rm "$FAKE/weigh"

echo '--- the inbox and the pulse'
reset; ease cost; run >/dev/null; l=$(first ease)
check 'with the inbox off there is no file' "$(ls "$T/state/crew/inbox/.week" 2>/dev/null)" ''
has 'the pulse has it all the same' "$(bash "$C" sections --root "$T/um" 2>/dev/null | grep 'weekly look')" 'cost was asked again'
reset; echo '{"crew": {"inbox": true}}' >"$HIGHNESS_CONFIG"; ease cost; run >/dev/null; l=$(first ease)
box() { bash "$C" inbox "$@" 2>&1; }
check 'the count names it apart' "$(box --count --root "$T/um")" '📥 week'
check 'in its own place alone' "$(box --count --root "$T/other")" ''
has 'its folder' "$(box --root "$T/um")" 'once a week (1)'
s=$(ls "$T/state/crew/inbox/.week" | sed 's/\.json//')
check 'opened with what it is, in the language of the person' "$(jq -c '.session.language = "Russian"' "$HIGHNESS_CONFIG" >"$T/u"; HIGHNESS_CONFIG=$T/u box show --for-person "$s" | sed -n 1p | cut -c1-120 | grep -c 'Это еженедельный разбор')" 1
has 'and so it is in the list shown to them' "$(box --for-person --root "$T/um")" '      This is the weekly look at how your agents work'
has 'shown with its lines' "$(box show "$s")" 'cost was asked again'
echo '{"reply": "yes"}' >"$T/y"; has 'answered line by line' "$(box answer "$s" "$T/y")" 'each line has its own yes or no'
bash "$C" weekly answer "$l" no >/dev/null; check 'the last answer takes it out' "$(box --count --root "$T/um")" ''

echo '--- looked at again'
reset; run >/dev/null; check 'nothing is due' "$(of again)" 0
(cd "$T/um" && bash "$WK" again '{"name": "The new gate", "counts": "gate-hit", "uses": 2}'); (cd "$T/um" && bash "$WK" again '{"name": "x"}') 2>/dev/null; check 'one with no date and no count is refused' $? 2
for i in 1 2; do echo '{"kind": "report", "crew": "gate-hit"}' | HIGHNESS_NOW=$(at 0) bash "$R" log append -; [ "$i" = 2 ] || { HI_NOW=$((HI_NOW + 86400)); run >/dev/null; check 'after one use of two: not yet' "$(of again)" 0; }; done
weigh '{lines: [], left: map({is: .n, why: "no"})}'
run >/dev/null; has 'after both: extend, leave or remove' "$(sheet)" 'The new gate: used 2 times'
has 'and what a yes does to it' "$(sheet)" 'Here a yes leaves it as it is'; has 'which the last call cannot leave out' "$(sheet)" 'It is due this week'; rm "$FAKE/weigh"
k=$(logged weekly-line | jq -r 'select(.type == "again") | .line' | tail -1); bash "$WK" answer "$k" no >/dev/null
has 'a no with words is not lost, after a bare no too: they are to be a ticket' "$(bash "$WK" answer "$k" no 'Remove it.')" 'make that a ticket now'
check 'the same words again are the same answer' "$(bash "$WK" answer "$k" no 'Remove it.')" 'answered so already'
check 'and the words are kept' "$(logged weekly-answer | jq -r '.reply // empty' | tail -1)" 'Remove it.'
HI_NOW=$((HI_NOW + 28 * 86400)); run >/dev/null; has 'the look itself, four weeks after its first pass' "$(sheet)" 'The weekly look: used'

echo '--- a kind of decision to move'
reset; mkdir -p "$T/lib"; cp "$L"/* "$T/lib/" 2>/dev/null
cat >"$T/lib/crew.sh" <<'XX'
echo "$*" >>"$FAKE/offers"
case "$*" in *--section) jq -nc --arg n "$(cat "$FAKE/asked")" '{section: "authority", title: "let agents do it? asked \($n) times", next: "x", rung: "code", to: "alone"}' ;;
  *) [ ! -f "$FAKE/moved" ] || { echo 'crew: authority offer: code is not what is offered now' >&2; exit 2; }
    jq -nc --arg r "$4" '{kind: "decision", crew: "offer", word: "no", rung: "code", root: $r}' | HIGHNESS_NOW=$(jq -nr --argjson t "$HI_NOW" '$t | todate') bash "$(dirname "$0")/register.sh" log append - ;; esac
XX
W0=$WK; WK=$T/lib/weekly.sh
echo 6 >"$FAKE/asked"; run >/dev/null; has 'is a line' "$(sheet)" 'asked 6 times'
HI_NOW=$((HI_NOW + 7 * 86400)); echo 7 >"$FAKE/asked"; run >/dev/null; check 'one line, whatever its counts' "$(logged weekly-line | wc -l | tr -d ' ')" 1
bash "$WK" answer "$(logged weekly-line | jq -r .line)" no >/dev/null
has 'a no is told to the record it came from' "$(cat "$FAKE/offers")" "--root $T/um no code"
HI_NOW=$((HI_NOW + 7 * 86400)); run >/dev/null; check 'after a no, a record begun again is a new line' "$(logged weekly-line | wc -l | tr -d ' ')" 2
jq -nc --arg at "$(at 0)" '{kind: "decision", at: $at, crew: "offer", word: "no", rung: "code", root: "/another"}' | bash "$R" log append -
run >/dev/null; check 'a word given in another project changes nothing here' "$(logged weekly-line | wc -l | tr -d ' ')" 2
touch "$FAKE/moved"; l=$(first rung); has 'one not offered any more can still be answered' "$(bash "$WK" answer "$l" yes)" 'nothing moves'
hasnt 'and leaves the sheet' "$(sheet)" "$l"
HI_NOW=$((HI_NOW + 7 * 86400)); run >/dev/null; has 'offered again after that yes: a new line' "$(sheet)" 'asked 7 times'
WK=$W0

echo '--- whose words'
reset; typed a "$WS/one" 'please be quick'; typed b "$WS/two" '<system-reminder>x</system-reminder>'; typed b "$WS/two" '<system-reminder>x</system-reminder> You are working inside Orca, a brief'; typed b "$WS/two" 'and now fix the tests'
run >/dev/null; has 'the person is heard' "$(cat "$FAKE/faults.in")" '[USER] please be quick'
hasnt 'a coordinator in a worker session is not the person' "$(cat "$FAKE/faults.in")" 'and now fix the tests'

echo '--- another part brings a goal'
reset; (cd "$T/um" && bash "$WK" offer '{"type": "goal", "key": "g", "text": "Ship the thing?", "do": "open the goal"}') >/dev/null
run >/dev/null; has 'on the same sheet' "$(sheet)" 'Ship the thing?'
reset; (cd "$T/um" && bash "$WK" offer '{"type": "look", "key": "l", "text": "The look got worse", "do": "repair it"}') >/dev/null
run >/dev/null; has 'and a look that got worse' "$(sheet)" 'The look got worse'

echo '--- stopped and failed passes'
reset; ease cost; ideas a; touch "$FAKE/down"; out=$(run); check 'a model that fails fails the pass' $? 1
check 'and no sheet comes of it' "$(logged weekly-sheet)" ''
rm "$FAKE/down"; echo '{"drops": 1}' >"$FAKE/rules"; : >"$FAKE/calls"; run >/dev/null; check 'one bad reply does too' $? 1
none; run >/dev/null; check 'the next asks only what was missing' "$(grep -c faults "$FAKE/calls") $(grep -c rules "$FAKE/calls")" '1 2'
check 'and brings what the first one found' "$(of ease)" 1
reset; ease cost; echo '{"lines": [{"is": "l77", "worth": "x"}]}' >"$FAKE/sheet"; run >/dev/null; check 'a weighing that names no line it was given fails' "$? $(sheet)" '1 nothing waits'
weigh '{lines: [.[] | select(.type == "ease") | {is: .n}], left: map({is: .n, why: "x"})}'; rm "$FAKE/sheet"; run >/dev/null; check 'as does one with no reason for the line it keeps' "$? $(sheet)" '1 nothing waits'
(cd "$T/um" && bash "$WK" offer '{"type": "goal", "key": "g", "text": "Ship?", "do": "open it"}') >/dev/null; run >/dev/null; check 'also when a line is owed' "$? $(sheet)" '1 nothing waits'
weigh '(.[] | select(.type == "goal")) as $g | {lines: ([{is: $g.n, worth: "w"}] + map({is: .n})), left: map({is: .n, why: "x"})}'; run >/dev/null; check 'one named as kept is not left out' "$(of goal) $(of ease) $(logged weekly-sheet | jq -c .left)" '1 0 {}'
reset; ease cost; echo '{"lines": 1}' >"$FAKE/sheet"; run >/dev/null; rm "$FAKE/sheet"; : >"$FAKE/calls"; run >/dev/null; check 'the next pass only weighs' "$(cat "$FAKE/calls") $(of ease)" 'sheet 1'
reset; mkdir -p "$T/state/held"; echo '{"via": "job", "key": "weekly"}' >"$T/state/held/x.json"
printf '#!/bin/sh\nexit 1\n' >"$T/no-budget"; HI_JOB=weekly run >/dev/null; check 'stopped at the budget line: the queue tries again' $? 75
finish weekly_sheet
