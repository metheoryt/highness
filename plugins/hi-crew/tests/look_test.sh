#!/usr/bin/env bash
# lib/look.sh (highness#611): one fresh look at a worker's own change before it merges it: what the
# looker gets, the answers, what came after the look, the spec's rule.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_look.sh"

# --- a substantial change
again; lines 30 new >>"$W/a.sh"; mkdir -p "$W/copy" "$W/tests"; cp "$W/a.sh" "$W/copy1.sh"; cp "$W/a.sh" "$W/copy2.sh"; push one
echo 'my notes' >"$W/notes.untracked"
out=$(ANTHROPIC_API_KEY=k look); rc=$?
check 'a substantial change: looked at, twice in one session' "$rc $(calls) $(cat "$T/turns")" '0 2 2'
has 'the items: a question' "$out" 'q1 (question) a.sh:1'
has '…with the whole command that answers them' "$out" "crew.sh' look-answer lib-3 <file>"
has '…a defect of the first pass, its path relative' "$out" 'd1 (defect) a.sh:2'
has '…and one of the second' "$out" 'd2 (defect) b.sh:9'
has 'the second pass is told it stopped too early' "$(cat "$T/got2")" 'You stopped too early'
has 'the looker has no tool that writes or runs' "$(cat "$T/called")" '--tools Read,Grep,Glob --strict-mcp-config --setting-sources  --settings'
check 'an API key is not spent' "$(cat "$T/key")" unset
S="$T/seen/.hi-look"
has 'it gets the ticket' "$(cat "$S/TICKET.md")" 'The need.'
has "…a person's comment" "$(cat "$S/TICKET.md")" 'Keep it small.'
hasnt "…never an agent's" "$(cat "$S/TICKET.md")" 'my direction'
has 'it gets the diff' "$(cat "$S/CHANGE.diff")" '+new 30'
has 'it gets the claims of what was run' "$(cat "$S/VERIFIED.md")" 'ran it at abc123'
has '…past a comment in a code block' "$(cat "$S/VERIFIED.md")" 'after the block'
hasnt "…however its marker is written" "$(cat "$S/TICKET.md")" 'my plan'
has '…and that is said' "$(cat "$S/TICKET.md")" 'Left out: 2 comments by agents'
has '…to the end of that part' "$(cat "$S/VERIFIED.md")" 'and that'
hasnt '…and nothing else of the description' "$(cat "$S/VERIFIED.md")" 'reasoned'
has '…with the commits and their files' "$(tail -4 "$S/VERIFIED.md")" 'a.sh'
check 'its copy has no history and no untracked note' "$(ls -d "$T/seen/.git" "$T/seen/notes.untracked" 2>/dev/null)" ''
check 'nothing is left behind: no copy, no transcript' "$(ls "$T/tmp" "$T/ccd/projects" | grep -v ':$' | tr -d '\n')" ''
check 'the record: what #601 reads' "$(rec '[.status, .model, .second, (.items | length), (.items[2].pass), .since, (.prompt | length > 0), has("entry")]')" '["looked","claude-opus-5-6",null,3,2,null,true,false]'
look >/dev/null; check 'the same HEAD again: printed, not looked at twice' "$(calls)" 2

echo wip >>"$W/a.sh"; push wip
has 'a later HEAD, items not answered: they come first' "$(look)" 'q1 (question)'
check '…and no other look' "$(calls)" 2
echo '{"author": {"login": "me"}, "reviews": [{"author": {"login": "ann"}}]}' >"$T/who"
has '…also once a person reviewed it' "$(look)" 'q1 (question)'; nobody
git -C "$W" reset -q --hard HEAD~1; git -C "$W" push -qf origin work

# --- the answers
a1='"q1":{"did":"no","why":"Empty is refused above."}' a2='"d1":{"did":"fixed","why":"abc1234"}' a3='"d2":{"did":"ticket","why":"#12"}'
if out=$(ans "{$a1,$a2}"); then no 'an item without an answer: refused'; else has 'an item without an answer: refused' "$out" 'd2: no answer'; fi
if out=$(ans "{$a1,$a2,\"d2\":{\"did\":\"ticket\",\"why\":\"later\"}}"); then no 'a ticket that is not named: refused'; else has 'a ticket that is not named: refused' "$out" 'names no ticket'; fi
if out=$(ans "{$a1,$a2,\"d2\":{\"did\":\"ok\",\"why\":\"x\"}}"); then no 'another word: refused'; else has 'another word: refused' "$out" 'did is not'; fi
out=$(ans "{$a1,$a2,$a3}"); rc=$?
check 'every item answered: taken' "$rc" 0
has "the pull request's section has each with its answer" "$(printf '%s' "$out" | tr '\n' '|')" 'It breaks.|  - **fixed**: abc1234'
hasnt '…and mentions nobody' "$out" '@bob'
mkdir "$T/ro"; printf '#!/bin/sh\ncase "$*" in *append*) cat >/dev/null; exit 2 ;; esac\nexec bash "%s" "$@"\n' "$HERE/../lib/register.sh" >"$T/ro/register.sh"
out=$(export HI_REGISTER_SH="$T/ro/register.sh"; ans "{$a1,$a2,$a3}"); rc=$?
check 'answers that could not be kept: no section' "$rc $(printf '%s' "$out" | grep -c '## Look')" '2 0'
has 'answered: said on another look' "$(look)" 'answered already'

# --- after the look
echo fix >>"$W/a.sh"; push fix
has 'a small fix: no look of its own' "$(look)" 'under 30'
check '…and no call' "$(calls)" 2
git -C "$W" checkout -q main; lines 90 trunk >"$W/trunk.sh"; git -C "$W" add trunk.sh; git -C "$W" commit -qm trunk; git -C "$W" push -q origin main
git -C "$W" checkout -q work; git -C "$W" merge -q --no-edit main; git -C "$W" push -q origin work
has 'the trunk merged in: no look' "$(look)" 'since the look at'
lines 40 more >"$W/b.sh"; push more; out=$(look)
check 'a substantial fix: a look of its own' "$(calls)" 4
has '…at what came after' "$(cat "$S/CHANGE.diff")" '+more 40'
hasnt '…not the change looked at' "$(cat "$S/CHANGE.diff")" '+new 30'
hasnt '…nor the trunk' "$(cat "$S/CHANGE.diff")" '+trunk 1'
out=$(ans "{$a1,$a2,$a3}")   # not inside the quotes of the next line: bash 3.2 expands the braces there
has '…the section keeps both' "$out" 'read what came after'

if git -C "$W" log -1 --remerge-diff >/dev/null 2>&1; then
  git -C "$W" checkout -q main; echo theirs >"$W/a.sh"; git -C "$W" commit -qam theirs; git -C "$W" push -q origin main
  git -C "$W" checkout -q work; git -C "$W" merge main >/dev/null 2>&1; lines 30 byhand >"$W/a.sh"; push resolved; look >/dev/null
  has 'a conflict resolved by hand: that part is looked at' "$(cat "$S/CHANGE.diff")" '+byhand 30'
  hasnt '…with no commit message' "$(cat "$S/CHANGE.diff")" '(theirs)'
  has '…and its commit is among those with files' "$(cat "$S/VERIFIED.md")" "$(git -C "$W" rev-parse --short HEAD)

a.sh"
  ans "{$a1,$a2,$a3}" >/dev/null
  git -C "$W" checkout -q main; git -C "$W" rm -q a.sh; git -C "$W" commit -qm 'gone (for (a) reason)'; git -C "$W" push -q origin main
  git -C "$W" checkout -q work; git -C "$W" merge main >/dev/null 2>&1; git -C "$W" rm -q a.sh; lines 30 moved >"$W/c.sh"; push removed; look >/dev/null
  has 'a file deleted on one side, changed on the other: the conflict is named' "$(cat "$S/CHANGE.diff")" 'remerge CONFLICT (modify/delete)'
  hasnt '…with no commit message' "$(cat "$S/CHANGE.diff")" 'reason'
  ans "{$a1,$a2,$a3}" >/dev/null
  git -C "$W" checkout -q main; mkdir "$W/side"; echo d >"$W/side/d"; git -C "$W" add side; git -C "$W" commit -qm dir; git -C "$W" push -q origin main
  git -C "$W" checkout -q work; echo f >"$W/side"; push 'file (for (a) reason)'; git -C "$W" merge main >/dev/null 2>&1
  rm -f "$W"/side~*; lines 30 aside >"$W/e.sh"; push aside; look >/dev/null
  has 'a file git moved aside for a directory: named' "$(cat "$S/CHANGE.diff")" '--- a/side~'
  hasnt '…with no commit message' "$(cat "$S/CHANGE.diff")" 'reason'
  ans "{$a1,$a2,$a3}" >/dev/null
else echo '  skip a conflict resolved by hand: an older git'; fi

# --- another pull request of the same ticket starts clean
bash "$C" record lib-3 '{"pr":"https://github.com/acme/lib/pull/8"}'; echo x >>"$W/b.sh"; push x
if out=$(ans "{$a1}"); then no 'another pull request: the old look is not its own'; else has 'another pull request: the old look is not its own' "$out" 'was not looked at'; fi

# --- the ticket of a worker started from an umbrella: its facts hold no url, the root has no tracker
mkdir -p "$T/umb"; again; rm -rf "$T/state"; rm -f "$T/asked"
bash "$C" record lib-3 "{\"workspace\":\"$W\",\"root\":\"$T/umb\",\"repo\":\"id:r1\",\"pr\":\"$PR\"}"
lines 60 new >>"$W/a.sh"; push umb; out=$(look)
has 'started from an umbrella, no url recorded: it gets the ticket' "$(cat "$S/TICKET.md")" 'The need.'
has '…the issue of its own repo' "$(cat "$T/asked")" 'issue view 3 '
has '…that repo named' "$(cat "$T/asked")" 'acme/lib'
hasnt '…and nothing is said to be missing' "$out" 'Note:'

# --- its copy of the tree is whole, and what is shown twice is shown once
again; mkdir -p "$W/tests"; echo 'tests export-ignore' >"$W/.gitattributes"; lines 5 case >"$W/tests/t.sh"
lines 60 new >>"$W/a.sh"; lines 9 word >"$W/d1.md"; cp "$W/d1.md" "$W/d2.md"; lines 40 twin >"$W/tests/z.js"; cp "$W/tests/z.js" "$W/z.js"; push whole; look >/dev/null
has 'a file marked export-ignore is in its copy' "$(cat "$T/seen/tests/t.sh" 2>&1)" 'case 5'
check 'a document repeated: shown once' "$(grep -c '^+word 9$' "$S/CHANGE.diff")" 1
has '…its copy named' "$(cat "$S/CHANGE.diff")" '  d2.md'
check 'code whose copy is a test: both shown' "$(grep -c '^+twin 40$' "$S/CHANGE.diff")" 2
check "…and the workspace's index is as it was" "$(git -C "$W" status --porcelain)" ''

# --- the spec: a worker who merges is told, nobody else sees a word of it
git -C "$W" checkout -q main
spec() { echo "$1" >"$HIGHNESS_CONFIG"; (cd "$W" && bash "$C" spec --key lib-3 --title T --no-profile 2>/dev/null); }
has 'spec: a worker that merges is told to have it looked at' "$(spec "$merge")" 'look lib-3`'
out=$(spec '{"crew":{"look":true}}')
has 'spec: crew.look true where a person merges: looked at before it is ready' "$out" 'Before you hand the pull request to a person'
hasnt '…and never told to merge' "$out" 'Then merge'
for c in '{}' '{"crew":{"merge":"on_green","bots":["rabbit"]}}' '{"crew":{"merge":"on_green"},"review":{"bots":["rabbit"]}}' '{"crew":{"merge":"on_green","look":false}}'; do
  out=$(spec "$c"); hasnt "spec: no word of it with $c" "$out" 'NOT LOOKED AT'; hasnt '…and no blank placeholder' "$out" '{{'
done
check 'spec: with a bot, only that rule is gone' "$(diff <(spec "$merge") <(spec '{"crew":{"merge":"on_green","bots":["rabbit"]}}') | grep -c '^>')" 0

U="$T/up"; mkdir -p "$U/.claude"; git init -q "$U"; git init -q "$U/kid"; echo kid >"$U/repos.txt"; echo '{}' >"$U/.claude/highness.json"; mkdir "$U/kid/.claude"
kid() { echo "$1" >"$U/kid/.claude/highness.json"; echo "$merge" >"$HIGHNESS_CONFIG"; bash "$C" spec --key kid-3 --title T --root "$U" --repo "path:$U/kid" --no-profile 2>/dev/null; }
out=$(kid '{}'); has 'spec: a clone of an umbrella: told' "$out" 'NOT LOOKED AT'
out=$(kid '{"crew":{"bots":["rabbit"]}}'); hasnt 'spec: its own review bot: no word of it' "$out" 'NOT LOOKED AT'
out=$(kid '{"crew":{"look":false}}'); hasnt 'spec: its own crew.look false: no word of it' "$out" 'NOT LOOKED AT'
out=$(merge='{"crew":{"merge":"on_green","look":true}}'; kid '{"crew":{"look":false}}'); hasnt '…also with true above it' "$out" 'NOT LOOKED AT'
echo '{"crew":{"bots":["rabbit"]}}' >"$U/.claude/highness.json"
out=$(kid '{}'); hasnt "spec: the umbrella's review bot: no word of it" "$out" 'NOT LOOKED AT'
out=$(kid '{"crew":{"look":true}}'); has '…unless the clone asks for the look' "$out" 'NOT LOOKED AT'
echo '{}' >"$U/.claude/highness.json"
out=$(kid '{"crew":{"merge":"never"}}'); hasnt 'spec: its own never on merging: no word of it' "$out" 'NOT LOOKED AT'

# --- a trial at a past change
says; git -C "$W" checkout -q work; echo '# Old ticket' >"$T/old.md"; rm -f "$T/called"
c=$(git -C "$W" log --format=%H --grep=one -1)
out=$(bash "$C" look-trial "$W" "$c" "$T/old.md" 'a is not quoted' 2>&1)
check 'look-trial: the same look, its record apart' "$(calls) $(printf '%s' "$out" | jq -c '[.crew, .known, (.items | length)]')" '2 ["look-trial","a is not quoted",3]'
exit $fail
