#!/usr/bin/env bash
# weekly.sh: what goes wrong is counted over the transcripts, filed once it was seen in two pieces of work,
# and counted again four weeks after the change.
. "$(dirname "${BASH_SOURCE[0]}")/_weekly.sh"
GATE='PreToolUse:Bash hook error: [gate] a plain add is refused in /home/x/one, use the wrapper'

echo '--- the count'
failed a "$WS/one" "$GATE"; failed b "$WS/two" "${GATE/one/two\/deeper}"; failed c "$WS/two" "$GATE"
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
fault nothing | faults; run >/dev/null; check 'a cause with no trace behind it' "$(issues)" 0

echo '--- corrections'
reset; fault '@slower @quicker' check | faults
for s in slower quicker; do jq -nc --arg w "$s" --arg c "$WS/$s" --arg at "$(at 2)" '{kind: "feedback", at: $at, session: "s", cwd: $c, text: "go \($w) here"}' | bash "$R" log append -; done
run >/dev/null; has 'two of them are a fault too' "$(issues '.[0].body')" 'in 2 of'
has 'the reader being off is said, not a zero' "$(cat "$FAKE/faults.in")" 'the reader of corrections is off here'

echo '--- counted again'
# many <n>: 100 sessions in 100 workspaces, the first n with the fault
many() {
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
  jq '.[0] += {state: "closed", closed_at: "2033-05-20T00:00:00Z"}' "$G/acme_api.json" >"$G/n" && mv "$G/n" "$G/acme_api.json"
  HI_NOW=$((HI_NOW + 20 * 86400)); run >/dev/null
  early=$(logged weekly-recount | wc -l | tr -d ' ')
  HI_NOW=$((HI_NOW + 20 * 86400)); rm -f "$d"/*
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
scene 4 2
check 'too few: unknown' "$(logged weekly-recount | jq -r .verdict)" unknown
has 'never fixed' "$(cat "$G/comment-1")" 'not known to be fixed'
finish weekly_faults
