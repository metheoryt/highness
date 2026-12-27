#!/usr/bin/env bash
# lib/look-trials.sh (highness#670): the look tried on past changes when it is due, its score, and the line
# for the weekly sheet when it fell twice.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_look.sh"
unset HI_JOB
R="$HERE/../lib/register.sh"

# The set: one change with two known defects, one with none; the repo is the one of _look.sh.
lines 30 bad >"$W/bad.sh"; push bad; bad=$(git -C "$W" rev-parse HEAD)
lines 30 good >"$W/good.sh"; push good; good=$(git -C "$W" rev-parse HEAD)
mkdir "$W/set"; echo 'Make it.' >"$W/set/1.md"; echo 'Make another.' >"$W/set/2.md"
jq -n --arg b "$bad" --arg g "$good" '{cases: [{commit: $b, ticket: "1.md", known: ["empty is lost", "the caller is missed", "a third"]}, {commit: $g, ticket: "2.md", known: []}]}' >"$W/set/cases.json"

# claude: the look of the bad change names two defects, that of the good one what $T/alarms says; the scorer
# (it has no session) answers $T/judged. Every call is a line of $T/called. $T/model names the model.
cat >"$T/bin/claude" <<'SH'
#!/bin/sh
case "$*" in *--session-id*) k=one ;; *--resume*) k=two ;; *) k=score ;; esac
echo "$k" >>"$FAKE_T/called"
in=$(cat); [ ! -e "$FAKE_T/broken-$k" ] || exit 1
none='{"questions": [], "defects": []}'
if [ "$k" = score ]; then printf '%s' "$in" >"$FAKE_T/scored"; says=$(cat "$FAKE_T/judged")
elif [ "$k" = two ]; then says=$none
elif [ -e good.sh ]; then says=$(cat "$FAKE_T/alarms")
else says='{"questions": [], "defects": [{"where": "bad.sh:1", "text": "Empty input is lost."}, {"where": "bad.sh:2", "text": "The caller."}]}'; fi
printf '%s' "$says" | jq -Rs --arg m "$(cat "$FAKE_T/model")" '{type: "result", is_error: false, result: ., modelUsage: {($m): {}}}'
SH
both="{\"found\": [{\"change\": \"${bad:0:12}\", \"known\": 1, \"by\": \"d1\"}, {\"change\": \"${bad:0:12}\", \"known\": 2, \"by\": \"d2\"}, {\"change\": \"${bad:0:12}\", \"known\": 3, \"by\": \"d2\"}]}"
less="{\"found\": [{\"change\": \"${bad:0:12}\", \"known\": 1, \"by\": \"d1\"}]}"
quiet='{"questions": [], "defects": []}'
wrong='{"questions": [], "defects": [{"where": "good.sh:1", "text": "a"}, {"where": "good.sh:2", "text": "b"}, {"where": "good.sh:3", "text": "c"}]}'
echo claude-opus-5-6 >"$T/model"; echo "$both" >"$T/judged"; echo "$quiet" >"$T/alarms"
clock() { [ -z "${HI_NOW:-}" ] || export HI_NOW HIGHNESS_NOW="$(jq -nr --argjson t "$HI_NOW" '$t | todate')"; }   # the log's clock too
trials() { (cd "$W" && clock && bash "$C" look-trials "$W/set/cases.json" 2>&1); }
score() { bash "$R" log read --kind report | jq -c 'select(.crew == "look-score")' | tail -1 | jq -c "$1"; }
offers() { bash "$R" log read --kind report | jq -c 'select(.crew == "weekly-line")' | jq -rs "$1"; }
fresh() { rm -f "$T/called"; }

# --- the first score
out=$(trials); rc=$?
check 'no score yet: each change looked at, then one scoring' "$rc $(sort "$T/called" | uniq -c | awk '{ printf "%s%s ", $1, $2 }')" '0 2one 1score 2two '
check 'the score: defects named, clean changes flagged' "$(score '[.known, .found, .clean, .flagged, .alarms, .settled, .fell]')" '[3,3,1,0,0,true,false]'
has 'the scorer is given the known defects' "$(cat "$T/scored")" 'empty is lost'
hasnt '…and no clean change' "$(cat "$T/scored")" "${good:0:12}"
fresh; out=$(trials); check 'nothing changed: not due, no call' "$out $(calls)" 'not due 0'
out=$(HI_NOW=$(($(date +%s) + 29 * 86400)) trials); check '…after 28 days it is, and says why' "$(calls) $(printf '%s' "$out" | sed -n 1p)" '5 the look is tried on past changes: the last score is 28 days old'

# --- a model or its instructions changed
fresh; jq -nc '{kind: "report", crew: "look", look: "l1", key: "k", status: "looked", model: "claude-next", prompt: "1", items: []}' | bash "$R" log append -
echo claude-next >"$T/model"; out=$(trials); has 'a look on another model: due' "$out" 'the model behind it is now claude-next'
check '…once' "$(calls) $(trials)" '5 not due'
cp -R "$HERE/../lib" "$T/lib"; echo 'Be brief.' >>"$T/lib/look-prompt.md"
fresh; out=$(cd "$W" && bash "$T/lib/crew.sh" look-trials "$W/set/cases.json" 2>&1); has 'other instructions: due' "$out" 'its instructions changed'

# --- a fall
echo claude-last >"$T/model"; jq -nc '{kind: "report", crew: "look", look: "l2", key: "k", status: "looked", model: "claude-last", prompt: "1", items: []}' | bash "$R" log append -
echo '{"found": []}' >"$T/judged"; fresh; out=$(trials)
check 'a fall: the set runs once more before it counts' "$(calls) $(score '[.found, .settled, .fell]')" '10 [0,true,true]'
check '…and is one line for the weekly sheet' "$(offers 'map(.type) | join(" ")')" look
has '…with the score before it' "$(offers '.[0].text')" 'of 3 known defects it named 0, on average 3 before'
has '…and what changed' "$(offers '.[0].text')" "Changed in that time: its instructions, $(date -u +%Y)"
fresh; check 'told once: not due again' "$(trials) $(calls)" 'not due 0'
has 'the scores stand side by side' "$(bash "$C" look-trials show | tail -1)" 'named 0 of 3 known defects'

rm -rf "$T/state"; echo claude-opus-5-6 >"$T/model"; echo "$both" >"$T/judged"; trials >/dev/null
echo "$wrong" >"$T/alarms"; HI_NOW=$(($(date +%s) + 29 * 86400)) trials >/dev/null
check 'false alarms on a clean change: a fall too' "$(score '[.found, .flagged, .alarms, .fell]') $(offers length)" '[3,1,3,true] 1'

rm -rf "$T/state"; echo "$quiet" >"$T/alarms"; trials >/dev/null; echo "$less" >"$T/judged"; HI_NOW=$(($(date +%s) + 29 * 86400)) trials >/dev/null
check 'two fewer is what runs of one reader differ by: no fall' "$(score '[.found, .fell]') $(offers length)" '[1,false] 0'; echo "$both" >"$T/judged"

later=$(($(date +%s) + 29 * 86400))

# A slow slide: 6, 4 and 2 of 6, each within the noise of the one before.
rm -rf "$T/state"; jq '.cases[0].known += ["4", "5", "6"]' "$W/set/cases.json" >"$W/set/six.json"
six() { later=$((later + 29 * 86400)); (cd "$W" && export HI_NOW=$later && clock && bash "$C" look-trials "$W/set/six.json" >/dev/null 2>&1); }
named() { jq -nc --arg c "${bad:0:12}" --argjson n "$1" '{found: [range(1; $n + 1) | {change: $c, known: ., by: "d1"}]}' >"$T/judged"; }
for n in 6 4 2; do named $n; six; done
check 'a slow slide is held against the average: a fall' "$(score '[.found, .fell]') $(offers length)" '[2,true] 1'
named 3; six; named 2; six; check '…and once told, it is not told again' "$(score .fell) $(offers length)" 'false 1'
rm -rf "$T/state"; named 6; six; named 0; six; named 6; six; named 3; six; check 'repaired, a new fall is told: the old low score is no part of the measure' "$(offers length)" 2

# The first low score is of one day, the second of the next: the line dates the change by the first.
rm -rf "$T/state"; echo "$both" >"$T/judged"; trials >/dev/null; echo claude-next >"$T/model"; echo '{"found": []}' >"$T/judged"
jq -nc '{kind: "report", crew: "look", look: "n", key: "k", status: "looked", model: "claude-next", prompt: "1", items: []}' | bash "$R" log append -
day() { jq -nr --argjson t "$1" '$t | todate[:10]'; }; d1=$(($(date +%s) + 86400))
score1() { HIGHNESS_NOW=$(jq -nr --argjson t "$d1" '$t | todate') bash "$R" log append -; }
score '.settled = false | .fell = true | .found = 0 | .model = "claude-next" | .score = "s1"' | jq -c 'del(.at)' | score1
HI_NOW=$((d1 + 2 * 86400)) trials >/dev/null; has 'the change is dated by the first low score' "$(offers '.[0].text')" "its model, $(day "$d1")"
echo claude-opus-5-6 >"$T/model"

# Two models in turn: each is tried once, not at every turn.
rm -rf "$T/state"; echo "$both" >"$T/judged"
turn() { echo "$1" >"$T/model"; jq -nc --arg m "$1" '{kind: "report", crew: "look", look: $m, key: "k", status: "looked", model: $m, prompt: "1", items: []}' | bash "$R" log append -; trials | sed -n 1p; }
turn claude-a >/dev/null; turn claude-b >/dev/null; check 'two models in turn: each is tried once' "$(turn claude-a) $(turn claude-b)" 'not due not due'
echo claude-opus-5-6 >"$T/model"

# An edited ticket.
rm -rf "$T/state"; trials >/dev/null; fresh; echo 'In another way.' >>"$W/set/1.md"; trials >/dev/null
check 'a ticket edited: its change is tried again, the other is not' "$(grep -c one "$T/called")" 1

# Instructions put back: the last score had others, so they are tried.
(cd "$W" && bash "$T/lib/crew.sh" look-trials "$W/set/cases.json" >/dev/null 2>&1)
has 'instructions put back: due again' "$(trials)" 'its instructions changed'; echo "$both" >"$T/judged"

# A fall that does not repeat. The first run stops at the scoring of the second.
rm -rf "$T/state"; echo "$quiet" >"$T/alarms"; trials >/dev/null; later=$(($(date +%s) + 29 * 86400))
echo '{"found": []}' >"$T/judged"
mv "$T/bin/claude" "$T/bin/claude.real"; cat >"$T/bin/claude" <<'SH'
#!/bin/sh
"$FAKE_T/bin/claude.real" "$@"; rc=$?
case "$*" in *--session-id*|*--resume*) ;; *) : >"$FAKE_T/broken-score" ;; esac
exit $rc
SH
chmod +x "$T/bin/claude"; HI_NOW=$later trials >/dev/null; rc=$?; mv "$T/bin/claude.real" "$T/bin/claude"; rm -f "$T/broken-score"
check 'the second scoring failed: said, the fall not settled, no line' "$rc $(score '[.settled, .fell]') $(offers length)" '1 [false,true] 0'
echo "$both" >"$T/judged"; fresh; HI_NOW=$later trials >/dev/null
check 'run again: only the scoring is, and no fall: no line' "$(cat "$T/called") $(score '[.settled, .fell]') $(offers length)" 'score [true,false] 0'

rm -rf "$T/state"; trials >/dev/null; echo '{"found": []}' >"$T/judged"
mv "$T/bin/claude" "$T/bin/claude.real"; cat >"$T/bin/claude" <<'SH'
#!/bin/sh
case "$*" in *--session-id*|*--resume*) ;; *) echo x >>"$FAKE_T/times"; [ "$(wc -l <"$FAKE_T/times")" -lt 2 ] || exit 1 ;; esac
exec "$FAKE_T/bin/claude.real" "$@"
SH
chmod +x "$T/bin/claude"; HI_NOW=$later trials >/dev/null; mv "$T/bin/claude.real" "$T/bin/claude"
echo claude-other >"$T/model"; jq -nc '{kind: "report", crew: "look", look: "l4", key: "k", status: "looked", model: "claude-other", prompt: "1", items: []}' | bash "$R" log append -
trials >/dev/null; check 'a fall on another model does not repeat this one: it gets its own second run' "$(bash "$R" log read --kind report | jq -c 'select(.crew == "look-score") | [.model, .settled]' | tr -d '\n')" \
  '["claude-opus-5-6",true]["claude-opus-5-6",false]["claude-other",false]["claude-other",true]'
echo claude-opus-5-6 >"$T/model"; echo "$both" >"$T/judged"

# --- what fails is not a miss
rm -rf "$T/state"; fresh; out=$(HI_BUDGET_RESPONSE=fail trials); rc=$?
check 'the room in the plan is not known: no failure, no change is tried' "$rc $(calls)" "0 0"; has '…and said' "$out" 'not now:'
jq -nc '{five_hour: {utilization: 7, resets_at: null}, seven_day: {utilization: 30, resets_at: null}, limits: [{kind: "weekly_scoped", percent: 100, scope: {surface: null}, scope_key: "opus"}]}' >"$T/usage"
out=$(trials); rc=$?; usage 30; check 'nor when its window is spent' "$rc $(calls) $(score .)" '0 0 '
rm -rf "$T/state"; : >"$T/broken-two"; out=$(trials); rc=$?; rm -f "$T/broken-two"
check 'a trial cut short: no score' "$rc $(score .)" '1 '; has '…and named' "$out" "${bad:0:12} was not tried"
echo "{\"found\": [{\"change\": \"${bad:0:12}\", \"known\": 1, \"by\": \"d9\"}, {\"change\": \"${bad:0:12}\", \"known\": 7, \"by\": \"d1\"}]}" >"$T/judged"
trials >/dev/null; check 'a remark or a defect that does not exist counts for nothing' "$(score .found)" 0

# --- beside it, what workers said of the real looks
jq -nc --arg p "$(score .prompt | tr -d '"')" '{kind: "report", crew: "look", look: "l3", key: "k", status: "looked", model: "claude-opus-5-6", prompt: $p, items: []}' | bash "$R" log append -
jq -nc '{kind: "report", crew: "look-answer", look: "l3", key: "k", answers: {q1: {did: "fixed", why: "x"}, d1: {did: "ticket", why: "#1"}, d2: {did: "no", why: "x"}, d3: {did: "fixed", why: "x"}}}' | bash "$R" log append -
has 'the share of remarks workers fixed or ticketed' "$(bash "$C" look-trials show)" '75% of 4 remarks'

# --- refused
echo '{"cases": [{"commit": "abc", "ticket": "1.md", "known": []}]}' >"$W/set/bad.json"
if out=$(bash "$C" look-trials "$W/set/bad.json" 2>&1); then no 'a short commit: refused'; else has 'a short commit: refused' "$out" 'all 40 digits'; fi

# The set of this repo, where its tests run: every change is one of its history.
SET="$HERE/../../../tests/look-trials"
if [ -f "$SET/cases.json" ]; then
  miss=$(jq -r '.cases[] | "\(.commit) \(.ticket)"' "$SET/cases.json" | while read -r c f; do
    [ -s "$SET/$f" ] || echo "$f"; [ "$(git -C "$SET" rev-parse --is-shallow-repository 2>/dev/null)" != false ] || git -C "$SET" merge-base --is-ancestor "$c" HEAD 2>/dev/null || echo "$c"; done)
  check "this repo's own set: its changes and tickets are there" "$miss" ''
fi
exit $fail
