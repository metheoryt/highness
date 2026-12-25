#!/usr/bin/env bash
# prefs.sh: resolving `preferences` (list, directory, unset), the spec's citation, the close-step
# proposal, diff/write, repeats and the team-rule draft.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
P="$HERE/../lib/prefs.sh"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# Every location the script reads or writes points into $T: the person's real config may name a
# live store, and the default file derives from XDG_CONFIG_HOME.
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" HOME="$T/home"
unset ORCA_CLI_COMMAND CLAUDE_CONFIG_DIR
mkdir -p "$HOME" "$HIGHNESS_STATE/crew"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
DEF="$XDG_CONFIG_HOME/highness/preferences.md"
cfg() { printf '%s\n' "$1" >"$HIGHNESS_CONFIG"; }

# --- resolving
cfg '{}'
check 'unset: no file yet, nothing cited' "$(bash "$P" paths)" ''
check 'unset: the default file is the target' "$(bash "$P" targets)" "$DEF"
mkdir -p "$(dirname "$DEF")" && echo '# Mine' >"$DEF"
check 'unset: the default file once it exists' "$(bash "$P" paths)" "$DEF"

S="$T/store"; mkdir -p "$S/facets"
echo '# Values' >"$S/values.md"; echo '# Tone' >"$S/facets/tone.md"; echo 'not md' >"$S/notes.txt"
cfg '{"preferences": ["~/notes/how.md", "'"$S"'/values.md", "relative/x.md", "'"$S"'/missing.md"]}'
mkdir -p "$HOME/notes"; echo '# How' >"$HOME/notes/how.md"
check 'list: existing files, ~ expanded, in order' "$(bash "$P" paths 2>/dev/null)" "$HOME/notes/how.md
$S/values.md"
has 'list: a relative entry is skipped with a warning' "$(bash "$P" paths 2>&1 >/dev/null)" 'relative/x.md'
has 'list: a missing file is still a target' "$(bash "$P" targets 2>/dev/null)" "$S/missing.md"
has 'list: the default file stays a target' "$(bash "$P" targets 2>/dev/null)" "$DEF"

ln -s "$S" "$T/link"
cfg '{"preferences": "'"$T"'/link"}'
check 'directory through a symlink: its *.md files, sorted' "$(bash "$P" paths)" "$T/link/facets/tone.md
$T/link/values.md"

# A repo file cannot pick where lines are written.
R="$T/repo"; mkdir -p "$R/.claude"; git -C "$R" init -q
echo '{"preferences": "/etc/evil.md"}' >"$R/.claude/highness.json"
cfg '{}'
check 'a repo file setting preferences is ignored' "$(cd "$R" && bash "$P" targets)" "$DEF"

# --- the spec cites the files, never their text
cfg '{"preferences": ["'"$S"'/values.md"]}'
echo 'SECRET-PREF-TEXT' >>"$S/values.md"
spec=$(bash "$C" spec --key k-1 --title T --root "$R")
has 'spec names the preference file' "$spec" "\`$S/values.md\`"
hasnt 'spec does not inline its text' "$spec" 'SECRET-PREF-TEXT'
hasnt 'spec leaves no placeholder' "$spec" '{{PREFERENCES}}'
cfg '{"preferences": ["'"$S"'/missing.md"]}'
spec=$(bash "$C" spec --key k-1 --title T --root "$R")
hasnt 'no file: no preferences line' "$spec" "own preferences are in these files"
hasnt 'no file: no placeholder' "$spec" '{{PREFERENCES}}'
has 'no file: the ask still says leans on' "$spec" '`leans on:`'

# --- propose from a fixture choices.jsonl
cfg '{"preferences": ["'"$S"'/values.md", "'"$S"'/facets/tone.md"]}'
rm -f "$HIGHNESS_STATE/log.jsonl"; cat >"$HIGHNESS_STATE/crew/choices.jsonl" <<'EOF'
{"key":"p-1","at":"2026-11-01T10:00:00Z","question":null,"ask_body":"\nWhere does the retry live?\nmore text","options":[{"name":"A new script","loses":"one more file","leans_on":"values.md › Small diffs"},{"name":"In crew.sh","loses":"a wide diff","leans_on":"no rule: size"}],"took":"option","picked":"A new script","reply":"yes, VERBATIM-REPLY-ONE"}
{"key":"p-1","at":"2026-11-01T10:00:00Z","question":null,"took":null}
{"key":"p-2","at":"2026-11-03T10:00:00Z","question":"Where does the cache go?","options":[{"name":"a new script","loses":"x","leans_on":"values.md › Small diffs"}],"took":"option","picked":"a new script","reply":"ok VERBATIM-REPLY-TWO"}
{"key":"p-2","at":"2026-11-03T10:00:00Z","question":"Which tone?","options":[{"name":"Short","loses":"detail","leans_on":"tone.md › Answer first"}],"took":"option","picked":"Short","reply":"short"}
{"key":"p-3","at":"2026-11-04T10:00:00Z","question":"Name?","took":"own","picked":null,"reply":"call it relay"}
EOF
out=$(bash "$P" propose p-1)
has 'propose: grouped under the file the option leans on' "$out" "## $S/values.md"
has 'propose: the question falls back to the ask body' "$out" '- Where does the retry live?: chose A new script (leans on values.md › Small diffs) — p-1'
out=$(cd "$T" && printf '%s\n' '{"key":"p-8","question":"Q?","options":[{"name":"B","leans_on":"no rule: size"}],"took":"option","picked":"B"}' >>"$HIGHNESS_STATE/crew/choices.jsonl" && bash "$P" propose p-8)
hasnt 'propose: a no-rule option names no leans on' "$out" 'leans on'
check 'propose: a null-took line gives nothing' "$(printf '%s\n' "$out" | grep -c '^- ')" 1
out=$(bash "$P" propose p-2)
has 'propose: tone.md option goes to tone.md' "$out" "## $S/facets/tone.md"
out=$(bash "$P" propose p-3)
has 'propose: an own answer is kept, to the first file' "$out" "## $S/values.md
- Name?: answered with their own option: call it relay — p-3"
check 'propose: a ticket with no choices gives nothing' "$(bash "$P" propose p-9)" ''

# --- diff writes nothing; write adds exactly that, once
F="$S/values.md"; printf '# Values\n\n## Small diffs\n\n- keep it narrow\n\n## Other\n\n- x\n' >"$F"
before=$(cat "$F")
printf -- '- prefer a new script to widening a shared one — p-1\n- keep it narrow\n' >"$T/lines"
d=$(bash "$P" diff "$F" "$T/lines" --under '## Small diffs')
has 'diff shows the new line' "$d" '+- prefer a new script to widening a shared one — p-1'
hasnt 'diff skips a line already there' "$d" '+- keep it narrow'
check 'diff leaves the file byte-identical' "$(cat "$F")" "$before"
bash "$P" write "$F" "$T/lines" --under '## Small diffs' >/dev/null
check 'write puts the line at the end of its section' "$(cat "$F")" '# Values

## Small diffs

- keep it narrow
- prefer a new script to widening a shared one — p-1

## Other

- x'
after=$(cat "$F")
check 'a second write changes nothing' "$(bash "$P" write "$F" "$T/lines" --under '## Small diffs')" 'nothing to add'
check 'a second write leaves the file as it was' "$(cat "$F")" "$after"
printf -- '- a fresh line\n' >"$T/lines3"
bash "$P" write "$F" "$T/lines3" --under '## New heading' >/dev/null
check 'a missing heading is added at the end' "$(tail -5 "$F")" '- x

## New heading

- a fresh line'
if bash "$P" diff "$T/elsewhere.md" "$T/lines" >/dev/null 2>&1; then no 'diff refuses a file outside the targets'; else ok 'diff refuses a file outside the targets'; fi
if bash "$P" write "$T/elsewhere.md" "$T/lines" 2>/dev/null; then no 'write refuses a file outside the targets'; else ok 'write refuses a file outside the targets'; fi
[ -e "$T/elsewhere.md" ] && no 'refused write created no file' || ok 'refused write created no file'
rm -f "$DEF"
bash "$P" write "$DEF" "$T/lines" >/dev/null
check 'write creates the default file' "$(cat "$DEF")" '- prefer a new script to widening a shared one — p-1
- keep it narrow'
ln -sf "$F" "$T/link.md"; cfg '{"preferences": ["'"$T"'/link.md"]}'
printf -- '- through a link\n' >"$T/lines2"
bash "$P" write "$T/link.md" "$T/lines2" >/dev/null
[ -L "$T/link.md" ] && ok 'write keeps a symlinked file a symlink' || no 'write keeps a symlinked file a symlink'
has 'write reaches the file behind the link' "$(cat "$F")" '- through a link'

# --- repeats and the team-rule draft
cfg '{"preferences": ["'"$S"'/values.md", "'"$S"'/facets/tone.md"]}'
rep=$(bash "$P" repeats)
has 'repeats: same preference line on two tickets' "$rep" "$(printf 'leans_on\tvalues md small diffs\t2\tp-1,p-2')"
has 'repeats: same picked option on two tickets' "$rep" "$(printf 'picked\ta new script\t2\tp-1,p-2')"
hasnt 'repeats: a one-ticket choice is not a repeat' "$rep" 'short'
printf '%s\n' '{"key":"g-1","took":"option","picked":"Option 1"}' '{"key":"g-2","took":"option","picked":"option 1"}' \
  '{"key":"g-1","took":"option","picked":"Yes"}' '{"key":"g-2","took":"option","picked":"yes"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
rep=$(bash "$P" repeats)
hasnt 'repeats: a generic option name is not a repeat' "$rep" 'g-1'
check 'repeats --min 3: none' "$(bash "$P" repeats --min 3)" ''
echo '{"crew": {"team_rules": "docs/team-rules.md"}}' >"$R/.claude/highness.json"
dr=$(bash "$P" draft-rule leans_on 'values md small diffs' --root "$R")
check 'draft: unset authority is pr, target the team rules file' "$(printf '%s\n' "$dr" | head -2)" 'authority: pr
target: docs/team-rules.md'
has 'draft: the rule line' "$dr" '- values.md › Small diffs'
has 'draft: the evidence names both tickets' "$dr" 'p-1, p-2'
has 'draft: one row per choice' "$dr" '| p-2 | 2026-11-03 | Where does the cache go? | a new script |'
hasnt 'draft: never the verbatim reply' "$dr" 'VERBATIM-REPLY'
hasnt 'draft: never a home path' "$dr" "$HOME"
echo '{}' >"$R/.claude/highness.json"
check 'draft: no team rules file says none' "$(bash "$P" draft-rule picked 'a new script' --root "$R" | sed -n 2p)" 'target: none'
if bash "$P" draft-rule picked 'never chosen' --root "$R" 2>/dev/null; then no 'draft refuses an unknown choice'; else ok 'draft refuses an unknown choice'; fi

# --- layers: every context, one context, the team's authority
CX="$T/ctx"; mkdir -p "$CX/sub/deeper" "$T/elsewhere"
cfg '{"preferences": ["'"$S"'/values.md", {"context": "'"$CX"'", "path": ".me/prefs.md", "authority": "draft"}]}'
check 'layers: in the context, its file (relative to it) and its authority' "$(bash "$P" --root "$CX/sub" layers)" "$(printf 'every\t%s\ncontext\t%s\nteam\tdraft\tnone' "$S/values.md" "$CX/.me/prefs.md")"
has 'targets: the context file in its context' "$(bash "$P" --root "$CX" targets)" "$CX/.me/prefs.md"
hasnt 'targets: not outside it' "$(bash "$P" --root "$T/elsewhere" targets)" "$CX/.me/prefs.md"
check 'layers: outside it, no context and the default authority' "$(bash "$P" --root "$T/elsewhere" layers | tail -2)" "$(printf 'context\t-\nteam\tpr\tnone')"
mkdir -p "$CX/.me" && echo '# Here' >"$CX/.me/prefs.md"
has 'paths: the context file is cited in its context' "$(bash "$P" --root "$CX" paths)" "$CX/.me/prefs.md"
hasnt 'paths: and not outside it' "$(bash "$P" --root "$T/elsewhere" paths)" "$CX/.me/prefs.md"
cfg '{"preferences": ["'"$S"'/values.md", {"context": "'"$CX"'", "path": ".me/prefs.md", "authority": "draft"}, {"context": "'"$CX"'/sub", "authority": "write"}]}'
check 'layers: the deepest context wins' "$(bash "$P" --root "$CX/sub/deeper" layers | tail -2)" "$(printf 'context\t-\nteam\twrite\tnone')"
check 'layers: the shallower one still holds beside it' "$(bash "$P" --root "$CX" layers | tail -1)" "$(printf 'team\tdraft\tnone')"
cfg '{"preferences": [{"context": "'"$CX"'", "authority": "boss"}]}'
if bash "$P" --root "$CX" layers >/dev/null 2>&1; then no 'layers refuses an unknown authority'; else ok 'layers refuses an unknown authority'; fi
# A repo file cannot set a context entry or an authority either.
echo '{"preferences": [{"context": "'"$R"'", "path": "/etc/evil.md", "authority": "write"}], "crew": {"team_rules": "docs/team-rules.md"}}' >"$R/.claude/highness.json"
cfg '{}'
check 'a repo file cannot set the authority' "$(bash "$P" --root "$R" layers | tail -1)" "$(printf 'team\tpr\tdocs/team-rules.md')"
hasnt 'a repo file cannot add a context file' "$(bash "$P" --root "$R" targets)" '/etc/evil.md'
# The worker spec cites the context file of the root it is made for.
cfg '{"preferences": [{"context": "'"$CX"'", "path": ".me/prefs.md"}]}'
has 'spec cites the context file' "$(bash "$C" spec --key k-1 --title T --root "$CX" --no-profile)" "\`$CX/.me/prefs.md\`"
hasnt 'spec elsewhere does not' "$(bash "$C" spec --key k-1 --title T --root "$R")" "$CX/.me/prefs.md"

# --- trade-offs, contested repeats, old records
cfg '{"preferences": ["'"$S"'/values.md"]}'
rm -f "$HIGHNESS_STATE/log.jsonl"; cat >"$HIGHNESS_STATE/crew/choices.jsonl" <<'EOF'
{"key":"t-1","at":"2026-12-01T10:00:00Z","question":"Ship now?","options":[{"name":"ship it now","loses":"a check","leans_on":"no rule: speed vs safety"},{"name":"wait a day","loses":"a day","leans_on":"values.md › Scope"}],"took":"option","picked":"ship it now"}
{"key":"t-2","at":"2026-12-02T10:00:00Z","question":"Measure first?","options":[{"name":"skip the measure","loses":"certainty"},{"name":"measure it","loses":"an hour","leans_on":"No Rule: Safety vs. Speed"}],"took":"option","picked":"skip the measure"}
{"key":"t-3","at":"2026-12-02T11:00:00Z","question":"Old one","options":[{"name":"keep","leans_on":"no rule"},{"name":"drop","leans_on":"no rule: size"},{"name":"other","leans_on":null}],"took":"option","picked":"keep"}
{"key":"t-4","at":"2026-12-02T12:00:00Z","question":"Old two","options":[{"name":"keep","leans_on":"no rule"}],"took":"option","picked":"keep"}
EOF
rep=$(bash "$P" repeats)
has 'trade_off: the same side on two tickets, whichever option carried it' "$rep" "$(printf 'trade_off\tspeed over safety\t2\tt-1,t-2')"
hasnt 'trade_off: a bare or vs-less no rule makes none' "$rep" 'size'
has 'old records still read (picked keep on two tickets)' "$rep" "$(printf 'picked\tkeep\t2\tt-3,t-4')"
dr=$(bash "$P" draft-rule trade_off 'speed over safety' --root "$R")
has 'draft: a trade-off rule reads as written' "$dr" '- speed over safety'
printf '%s\n' '{"key":"t-5","at":"2026-12-03T10:00:00Z","question":"Rush it?","options":[{"name":"slow down","leans_on":"no rule: safety vs speed"},{"name":"rush"}],"took":"option","picked":"slow down"}' \
  '{"key":"t-6","at":"2026-12-03T11:00:00Z","question":"Keep it?","options":[{"name":"keep"},{"name":"toss"}],"took":"option","picked":"toss"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
rep=$(bash "$P" repeats)
hasnt 'trade_off: the opposite side on another ticket is no repeat' "$rep" 'speed over safety'
hasnt 'picked: a ticket that offered it and picked another is no repeat' "$rep" "$(printf 'picked\tkeep')"

# --- pending, the pulse section, verdicts
rm -f "$HIGHNESS_STATE/log.jsonl"; cat >"$HIGHNESS_STATE/crew/choices.jsonl" <<'EOF'
{"key":"t-1","at":"2026-12-01T10:00:00Z","question":"Ship now?","options":[{"name":"ship it now","leans_on":"no rule: speed vs safety"},{"name":"wait a day"}],"took":"option","picked":"ship it now","reply":"VERBATIM"}
{"key":"t-2","at":"2026-12-02T10:00:00Z","question":"Measure first?","options":[{"name":"skip the measure"},{"name":"measure it","leans_on":"no rule: safety vs speed"}],"took":"option","picked":"skip the measure"}
EOF
pj=$(bash "$P" --root "$T/elsewhere" pending --json)
check 'pending: one proposal' "$(printf '%s\n' "$pj" | jq -r .id)" 'trade_off:speed over safety'
check 'pending: the raw line' "$(printf '%s\n' "$pj" | jq -r .line)" 'speed over safety'
check 'pending: evidence, what was picked over what' "$(printf '%s\n' "$pj" | jq -c '[.evidence[] | [.key, .at, .picked, .over]]')" '[["t-1","2026-12-01","ship it now",["wait a day"]],["t-2","2026-12-02","skip the measure",["measure it"]]]'
hasnt 'pending: never the verbatim reply' "$pj" 'VERBATIM'
sec=$(bash "$P" --root "$T/elsewhere" pending --section)
check 'section: the pulse line' "$(printf '%s\n' "$sec" | jq -r '[.section, .group, .id] | join("|")')" 'preferences to confirm|you|trade_off:speed over safety'
has 'section: evidence on the line' "$(printf '%s\n' "$sec" | jq -r .evidence)" 't-1 2026-12-01: Ship now? — ship it now over wait a day'
has 'section pr: a team rule is offered as a pull request' "$(printf '%s\n' "$sec" | jq -r .next)" 'a team rule (a pull request'
cfg '{"preferences": ["'"$S"'/values.md", {"context": "'"$CX"'", "path": ".me/prefs.md", "authority": "draft"}]}'
nx=$(bash "$P" --root "$CX" pending --section | jq -r .next)
has 'section draft: this context is offered' "$nx" 'this context only'
has 'section draft: a proposal to raise, no pull request' "$nx" 'a proposal to raise with the team'
hasnt 'section draft: no pull request' "$nx" 'pull request'
dr=$(bash "$P" draft-rule trade_off 'speed over safety' --root "$CX")
check 'draft-rule draft: text only, no target even with a rules file' "$(printf '%s\n' "$dr" | head -2)" 'authority: draft
target: none'
has 'draft-rule draft: still the rule and its evidence' "$dr" '| t-2 | 2026-12-02 |'
cfg '{"preferences": [{"context": "'"$CX"'", "authority": "write"}]}'
nx=$(bash "$P" --root "$CX" pending --section | jq -r .next)
hasnt 'section write: no team step' "$nx" 'team'
if bash "$P" draft-rule trade_off 'speed over safety' --root "$CX" >/dev/null 2>"$T/err"; then no 'draft-rule write refuses'; else ok 'draft-rule write refuses'; fi
has 'draft-rule write: says there is nothing to promote' "$(cat "$T/err")" 'nothing to promote'
if bash "$P" verdict 'bogus' no 2>/dev/null; then no 'verdict refuses an id that is not basis:value'; else ok 'verdict refuses an id that is not basis:value'; fi
if bash "$P" verdict 'trade_off:speed over safety' maybe 2>/dev/null; then no 'verdict refuses maybe'; else ok 'verdict refuses maybe'; fi
cp "$S/values.md" "$T/values.before"
bash "$P" verdict 'trade_off:speed over safety' no >/dev/null
check 'a no: gone from pending' "$(bash "$P" --root "$CX" pending)" ''
check 'a no: gone from the pulse section' "$(bash "$P" --root "$CX" pending --section)" ''
cmp -s "$S/values.md" "$T/values.before" && ok 'a verdict writes no preference line' || no 'a verdict writes no preference line'
printf '%s\n' '{"key":"t-7","at":"2026-12-03T10:00:00Z","question":"Again?","options":[{"name":"go","leans_on":"no rule: speed vs safety"},{"name":"hold"}],"took":"option","picked":"go"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
has 'the repeat grew a third ticket' "$(bash "$P" repeats)" 't-1,t-2,t-7'
check 'a no holds when a new ticket repeats it' "$(bash "$P" --root "$CX" pending)" ''
printf '%s\n' '{"key":"t-8","options":[{"name":"use a new script"}],"took":"option","picked":"use a new script"}' '{"key":"t-9","options":[{"name":"use a new script"}],"took":"option","picked":"use a new script"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
bash "$P" verdict 'picked:use a new script' yes --layer every >/dev/null
check 'a yes: not proposed again either' "$(bash "$P" --root "$CX" pending)" ''
check 'verdicts are remembered with their layer' "$(jq -r '[.id, .verdict, (.layer // "-")] | join("|")' "$HIGHNESS_STATE/crew/prefs-verdicts.jsonl")" 'trade_off:speed over safety|no|-
picked:use a new script|yes|every'

# The pulse's sections carry the pending ones.
printf '%s\n' '{"key":"u-1","options":[{"name":"write the test first"}],"took":"option","picked":"write the test first"}' '{"key":"u-2","options":[{"name":"write the test first"}],"took":"option","picked":"write the test first"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
out=$(cd "$CX" && bash "$C" sections 2>/dev/null)
check 'crew.sh sections: the pending preference, with its id' "$(printf '%s\n' "$out" | jq -r 'select(.section == "preferences to confirm") | .id')" 'picked:write the test first'
cfg '{"preferences": [{"context": "'"$CX"'", "authority": "boss"}]}'
check 'section: a bad authority is an error line, not an empty section' "$(bash "$P" --root "$CX" pending --section | jq -r '.section + "|" + (.error | test("boss") | tostring)')" 'preferences to confirm|true'

# A side with "over" in it reverses whole; an answer replaced by relay --again no longer counts.
cfg '{}'
rm -f "$HIGHNESS_STATE/log.jsonl"; cat >"$HIGHNESS_STATE/crew/choices.jsonl" <<'EOF'
{"key":"v-1","at":"2026-12-01T10:00:00Z","options":[{"name":"switch on its own","leans_on":"no rule: hands-off vs control over spend"},{"name":"ask"}],"took":"option","picked":"switch on its own"}
{"key":"v-2","at":"2026-12-02T10:00:00Z","options":[{"name":"switch alone","leans_on":"no rule: hands-off vs control over spend"},{"name":"ask him"}],"took":"option","picked":"switch alone"}
{"key":"v-3","at":"2026-12-02T11:00:00Z","options":[{"name":"ask first","leans_on":"no rule: control over spend vs hands-off"},{"name":"go"}],"took":"option","picked":"ask first"}
EOF
hasnt 'trade_off: a side holding "over" picked both ways is no repeat' "$(bash "$P" repeats)" 'hands off over control over spend'
printf '%s\n' '{"key":"v-3","at":"2026-12-02T12:00:00Z","supersedes":"2026-12-02T11:00:00Z","options":[{"name":"ask first","leans_on":"no rule: control over spend vs hands-off"},{"name":"just go"}],"took":"option","picked":"just go"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
has 'an answer replaced by relay --again no longer goes against' "$(bash "$P" repeats)" "$(printf 'trade_off\thands off over control over spend\t3\tv-1,v-2,v-3')"

# --- a question written in the person's own language (highness#693): its options and trade-offs are told apart as in English
rm -f "$HIGHNESS_STATE/log.jsonl"; cat >"$HIGHNESS_STATE/crew/choices.jsonl" <<'EOF'
{"key":"w-1","at":"2026-12-01T10:00:00Z","question":"Файл или таблица?","options":[{"name":"Файл","leans_on":"values.md › Small"},{"name":"Таблица","leans_on":"no rule: скорость vs простота"}],"took":"option","picked":"таблица"}
{"key":"w-2","at":"2026-12-02T10:00:00Z","question":"Мерить?","options":[{"name":"Мерить","leans_on":"no rule: Простота vs скорость"},{"name":"Не мерить"}],"took":"option","picked":"Не мерить"}
{"key":"w-3","at":"2026-12-03T10:00:00Z","question":"Ждать?","options":[{"name":"Нет, сразу","leans_on":"no rule: спокойствие vs порядок"},{"name":"Ждать"}],"took":"option","picked":"Нет, сразу"}
EOF
hasnt 'another language: the reason of the option picked, not of the first one' "$(bash "$P" propose w-1)" 'values.md › Small'
OUT=$(bash "$P" repeats)
has 'another language: a repeated trade-off is seen' "$OUT" "$(printf 'trade_off\tскорость over простота\t2\tw-1,w-2')"
hasnt 'another language: another trade-off is not mixed in' "$OUT" 'w-3'

exit "$fail"
