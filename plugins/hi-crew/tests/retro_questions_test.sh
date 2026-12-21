#!/usr/bin/env bash
# retro.sh, highness-409: the questions of crew.retro_questions (asked until their date, answered,
# counted before and after, read out once) and the tally (a finding is filed on its second ticket).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$HERE/../lib/retro.sh"
C="$HERE/../lib/crew.sh"
REG="$HERE/../lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_RETRO_CONFIG_DIRS="$T/none" ORCA_CLI_COMMAND="$T/no-orca"
unset CLAUDE_CONFIG_DIR HIGHNESS_NOW
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

ROOT="$T/root"; mkdir -p "$ROOT" "$T/bin"
git -C "$ROOT" init -q && git -C "$ROOT" remote add origin https://github.com/team/root.git
cd "$ROOT" || exit 1
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "issue list") echo '[]' ;;
  "issue create") printf 'create %s\n' "$*" >>"$GH_LOG"; echo https://github.com/x/y/issues/1 ;;
  "issue comment") cat >"$GH_COMMENT" ;;
esac
EOF
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" GH_LOG="$T/gh.log" GH_COMMENT="$T/comment.txt"
: >"$GH_LOG"
ticket() { bash "$C" record "$1" "$(jq -nc --arg t "$1" --arg o "$ROOT" '{title: $t, repo: "team/proj", root: $o, created_at: "2026-04-01T00:00:00Z"}')"; }
part() { bash "$R" gather "$1" | awk -v h="## $2" 'index($0, "## ") == 1 { on = index($0, h) == 1; next } on && NF'; } # <KEY> <section>

for k in proj-1 proj-2 proj-3 proj-4 proj-5; do ticket "$k"; done

# --- the list
echo '{}' >"$HIGHNESS_CONFIG"
check 'no list: no question' "$(part proj-1 questions\ \()" none
export HIGHNESS_NOW=2026-05-01T12:00:00Z
cat >"$HIGHNESS_CONFIG" <<'EOF'
{"crew": {"retro_questions": [
  {"id": "guess", "ask": "How many guesses?", "until": "2026-05-10"},
  {"id": "lastday", "ask": "Today?", "until": "2026-05-01"},
  {"id": "old", "ask": "Over?", "until": "2026-04-30"},
  {"id": "here", "ask": "In proj?", "until": "2026-05-10", "where": ["Team/proj"]},
  {"id": "owned", "ask": "Of team?", "until": "2026-05-10", "where": ["team"]},
  {"id": "there", "ask": "In other?", "until": "2026-05-10", "where": ["other", "team/other"]},
  {"id": "endless", "ask": "No date?"},
  {"id": "guess", "ask": "Twice?", "until": "2026-05-10"},
  "text"]}}
EOF
q=$(part proj-1 'questions (')
has 'a live question is asked' "$q" $'guess\tuntil 2026-05-10\tHow many guesses?'
has 'through its last day' "$q" $'lastday\t'
has 'where: an owner/repo, case aside' "$q" $'here\t'
has 'where: an owner' "$q" $'owned\t'
hasnt 'past its date: not asked' "$q" 'Over?'
hasnt 'where names other repos: not asked' "$q" 'In other?'
has 'no end date: skipped and said' "$q" 'skipped entry 7 (endless): until must be a date'
has 'an id used twice: said' "$q" 'skipped entry 8 (guess): an earlier entry has this id'
has 'not an object: said' "$q" 'skipped entry 9: not an object'
echo '{"crew":{"retro_questions":{"id":"x"}}}' >"$T/u2.json"
check 'a list that is no list: said' "$(HIGHNESS_CONFIG="$T/u2.json" part proj-1 'questions (')" 'crew.retro_questions is not a list: no question read'

# --- answers
answer() { printf '%s' "$2" >"$T/a.json"; bash "$R" answer "$1" "$T/a.json"; } # <KEY> <json>
refused() { local out; if out=$(answer proj-1 "$2" 2>&1); then no "$1: accepted"; else has "$1" "$out" "$3"; fi; }
n=$(cat "$HIGHNESS_STATE/log.jsonl" 2>/dev/null | wc -l)
refused 'answer: an unknown question' '[{"id":"guess","count":1},{"id":"nope","count":1}]' "'nope' is not asked"
refused 'answer: one past its date' '[{"id":"old","count":1}]' "'old' is not asked"
refused 'answer: no count' '[{"id":"guess"}]' 'count must be'
refused 'answer: a fraction' '[{"id":"guess","count":1.5}]' 'count must be'
check 'a refused file records nothing' "$(cat "$HIGHNESS_STATE/log.jsonl" 2>/dev/null | wc -l)" "$n"

# proj-2 and proj-3 were closed before the question's first answer, proj-1 after it.
export HIGHNESS_NOW=2026-04-20T00:00:00Z
bash "$C" close proj-2 2>/dev/null; bash "$C" close proj-3 2>/dev/null
export HIGHNESS_NOW=2026-05-02T00:00:00Z
view() { bash "$REG" list | jq -c 'select(.id == "proj-1")'; bash "$REG" state proj-1; }
was=$(view)
answer proj-1 '[{"id":"guess","count":2,"note":"first try"}]' || no 'answer records'
check "an answer moves nothing of the open ticket's" "$(view)" "$was"
has 'gather shows what is answered already' "$(part proj-1 'questions (')" $'How many guesses?\tanswered: 2'
answer proj-2 '[{"id":"guess","count":0}]' || no 'a closed ticket takes an answer'
answer proj-3 '[{"id":"guess","count":null,"note":"no transcript"}]' || no 'null is taken'
bash "$C" close proj-1 2>/dev/null
answer proj-1 '[{"id":"guess","count":3,"note":"again, after the close"}]'
has 'comment names the questions left without an answer' "$(bash "$R" comment proj-4 2>&1 >/dev/null)" 'proj-4: questions not answered: guess '
out=$(bash "$R" readout guess)
has 'before: zero is an answer, unjudged is apart' "$out" 'before: 1 ticket, 0 with any, 0 in all; 1 more could not be judged'
has 'after: the last answer of a ticket counts, once' "$out" 'after: 1 ticket, 1 with any, 3 in all'
check 'not due before its date' "$(bash "$R" due | grep -c '^guess')" 0

# --- the read-out
export HIGHNESS_NOW=2026-05-11T00:00:00Z
echo '{}' >"$HIGHNESS_CONFIG"
check 'past its date: due, from the log alone' "$(bash "$R" due)" $'guess\tended 2026-05-10\t3 tickets\tHow many guesses?'
has '... and gather says so' "$(part proj-4 'questions past')" $'guess\tended 2026-05-10'
echo '{"crew":{"retro_questions":[{"id":"guess","ask":"How many guesses?","until":"2026-05-20"}]}}' >"$HIGHNESS_CONFIG"
check 'a date moved in the list counts' "$(bash "$R" due)" ''
echo '{}' >"$HIGHNESS_CONFIG"
has 'the read-out' "$(bash "$R" readout guess)" 'How many guesses?'
check 'read out once' "$(bash "$R" due)" ''
echo '{"crew":{"retro_questions":[{"id":"silent","ask":"Nobody?","until":"2026-05-05"}]}}' >"$HIGHNESS_CONFIG"
check 'never answered: due all the same' "$(bash "$R" due)" $'silent\tended 2026-05-05\t0 tickets\tNobody?'
if bash "$R" readout nope 2>/dev/null; then no 'readout refuses an unknown id'; else ok 'readout refuses an unknown id'; fi
echo '{}' >"$HIGHNESS_CONFIG"

# --- the tally
echo '[{"kind":"tool","title":"wt: fails on a dirty tree","body":"Step: create.","repo":"team/tool"}]' >"$T/f.json"
check 'first sight: tallied' "$(bash "$R" file proj-4 "$T/f.json")" $'tool\twt: fails on a dirty tree\ttallied'
bash "$R" file proj-4 "$T/f.json" >/dev/null
check 'the same ticket again is no second sight' "$(grep -c . "$GH_LOG")" 0
bash "$R" comment proj-4
has 'the comment says it is only tallied' "$(cat "$GH_COMMENT")" '- tool: wt: fails on a dirty tree — tallied'
has '... and what that means' "$(cat "$GH_COMMENT")" 'filed when another ticket shows it too'
has 'gather shows it to the next ticket' "$(part proj-5 'seen once')" $'wt: fails on a dirty tree\ttool\tproj-4\t2026-05-11\tStep: create.'
check '... not to its own' "$(part proj-4 'seen once')" none
echo '[{"kind":"brief","title":"WT fails on a dirty tree!","body":"b","repo":"team/tool"}]' >"$T/f2.json"
has 'a second ticket: filed' "$(bash "$R" file proj-5 "$T/f2.json")" 'https://github.com/x/y/issues/1'
check '... once' "$(grep -c '^create' "$GH_LOG")" 1
check 'seen twice: off the list' "$(part proj-3 'seen once')" none
# More rows than the limit, and more than a pipe holds: the rows alone, no "none" after them (highness#481).
cp "$HIGHNESS_STATE/log.jsonl" "$T/log.keep"
jq -nc 'range(300) | {at: "2026-05-11T00:00:00Z", kind: "report", entry: "proj-4", key: "proj-4", crew: "retro-finding",
  finding: "tool", title: "many \(.) \("x" * 1000)", repo: null, body: "b"}' >>"$HIGHNESS_STATE/log.jsonl"
check 'seen once, past the limit: the first rows' "$(HI_RETRO_LINES=3 part proj-5 'seen once' | cut -c1-4 | sort | uniq -c | awk '{ print $1, $2 }')" '3 many'
mv "$T/log.keep" "$HIGHNESS_STATE/log.jsonl"
echo '[{"kind":"tool","title":"Первая","body":"b"}]' >"$T/c1.json"; echo '[{"kind":"tool","title":"Вторая","body":"b"}]' >"$T/c2.json"
bash "$R" file proj-4 "$T/c1.json" >/dev/null
check 'two titles in Cyrillic are two findings' "$(bash "$R" file proj-5 "$T/c2.json" | cut -f3)" tallied

exit "$fail"
