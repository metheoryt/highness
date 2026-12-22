#!/usr/bin/env bash
# hi's writing skills: every skill has frontmatter, names nothing outside highness, and every
# reference/... or lib/... path it names exists in the plugin. bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }

n=0
for f in "$PLUGIN"/skills/*/SKILL.md; do
  [ -e "$f" ] || continue
  n=$((n + 1))
  rel=${f#"$PLUGIN"/}

  # Frontmatter: first line '---', then name: and description: before the closing '---'.
  fm=$(awk 'NR==1 { if ($0 != "---") exit; next } /^---$/ { exit } { print }' "$f")
  if printf '%s\n' "$fm" | grep '^name: [^ ]' >/dev/null && printf '%s\n' "$fm" | grep '^description: [^ ]' >/dev/null; then
    ok "$rel frontmatter has name and description"
  else
    fail "$rel frontmatter lacks name or description"
  fi
done
[ "$n" -gt 0 ] || fail "no skills/*/SKILL.md found"


# Every reference/... and lib/... path a skill names exists in the plugin.
for f in "$PLUGIN"/skills/*/SKILL.md; do
  [ -e "$f" ] || continue
  rel=${f#"$PLUGIN"/}
  paths=$(grep -oE '(reference|lib)/[A-Za-z0-9_./-]+' "$f" | sed -e 's/[.]*$//' | sort -u)
  [ -n "$paths" ] || continue
  for p in $paths; do
    if [ -e "$PLUGIN/$p" ]; then ok "$rel -> $p exists"; else fail "$rel -> $p missing from the plugin"; fi
  done
done


# The rules the skills stand on stay in their text (a rewrite of a skill must not drop them).
has() { if grep -qF -- "$3" "$PLUGIN/skills/$1/SKILL.md"; then ok "$1: $2"; else fail "$1: $2 (missing: $3)"; fi; }
has write-doc 'loads the user'"'"'s own calls' 'read them in full before composing'
has write-doc 'declare the reader' 'Reader: <a named person or role>'
has write-doc 'a proposed design goes through hi:reflect when available' '`/hi:reflect` is among your skills, run it on that design before drafting'
has write-doc 'grounding of identifiers' 'An identifier never stands alone.'
has write-doc 'claim before evidence' 'Evidence last, on one line'
has write-doc 'no fact lost in a rewrite' 'never adds or drops a fact'
has write-doc 'cut file for removed passages' 'What a rewrite removes goes to a cut file.'
has write-doc 'fact diff against the cut file' 'A fact in neither is a defect'
has write-doc 'claims checked in the written text' 'checked against the code, in the text you wrote'
has write-doc 'stable external identifiers' 'stay stable'
has write-doc 'team conventions from config' 'get .docs.conventions'
has write-doc 'the team'"'"'s own check before review' 'The team'"'"'s own check.'
has write-doc 'ends with the reader test' '/hi:reader-test'
has reader-test 'no author context' 'Never pass the author'"'"'s notes'
has reader-test 'expected answers first' 'Write down the answer you expect'
has reader-test 'expert calibration' 'Calibrate to the reader.'
has reader-test 'bounded rounds' 'after three rounds'
# research: one store in the repo, read before the web, in the question-file shape; its two keys.
has research 'store dir from config' 'get .research.dir'
has research 'store default' 'unset: docs/research'
has research 'a fixed age, and refresh on request' 'younger than 30 days, and the asker did not say `refresh`'
grep -qF 'max_age' "$PLUGIN/skills/research/SKILL.md" && fail 'research: research.dir is the only key (max_age is back)' || ok 'research: research.dir is the only key'
has research 'store in the working tree, not another checkout' 'never another checkout'
has research 'one file per question' '<dir>/questions/<slug>.md'
has research 'index line with its last-finding date' ', last finding YYYY-MM-DD'
has research 'dated sections' '## YYYY-MM-DD'
has research 'a fresh match needs no web call' 'No web call.'
has research 'a stale match searches only what is newer' 'search only for what appeared after its last finding'
has research 'the team sources before the open web' 'look there first; then the open'
has research 'outside sources only' 'never cite the asking project'
has research 'sharing is the repo PR' 'this skill commits nothing'

# domain-model: one file in the settled form, a check of code against spec whose disagreements the
# person decides; its one key.
has domain-model "model path from domain.sh (the setting, the pointer, the default)" 'lib/domain.sh" file'
has domain-model 'model default' 'unset: docs/domain.md'
has domain-model 'check changes nothing' 'With `check`, answer in three lines and stop'
has domain-model "the form that applies is read first" 'lib/domain.sh" form'
has domain-model "the default form is the lib copy" '(`lib/domain-model-form.md`): Read it in full'
has domain-model "the repo's own form wins where it speaks" 'The repo'"'"'s own form wins wherever it speaks'
has domain-model "where names are checked already, the meaning check only" 'the model step adds only the meaning'
has domain-model "facts gathered from code and docs" 'not only what people'
has domain-model "facts are never marked or dropped" 'Never mark it and never drop one you cannot'
has domain-model "a replaced section keeps its marked rules" 'keeps its marked rules while the code'
has domain-model "qualities are the person's" 'The `Qualities:` lines are the person'"'"'s'
has domain-model "an open question goes where the repo's own form puts it" 'unless the repo'"'"'s own'
# clarify: a recurring dialogue on an existing model, recorded topic by topic.
has domain-model "clarify is an argument" 'Args: optional `check` or `clarify`'
has domain-model "clarify opens with the reading of the definition" '**Open with your reading**'
has domain-model "clarify starts where the model rests least on the person" 'from what rests least on the person'
has domain-model "clarify is a dialogue with open questions" 'a dialogue, not a form'
has domain-model "clarify looks ahead" '**Look ahead**'
has domain-model "clarify records after each topic" '**Record after each topic, not at the end**'
has domain-model "one build issue per topic, verbatim" '**One build issue per topic**'
has domain-model "needs-decision only where the repo has it" 'labelled `needs-decision` when the repo'
has domain-model "the pulse trigger" 'lib/domain.sh due'
has domain-model 'terms before rules' 'List the terms from the words the spec and the code use'
has domain-model 'every named test exists' 'Every test the model'
has domain-model 'held by nothing, never a near test' 'never point at a test that only comes near'
has domain-model 'marked lines are fixed points' 'A marked line is a fixed point.'
has domain-model 'reproduced with throwaway tests' 'throwaway test where it is cheap'
has domain-model 'never settled by the agent' 'not settled by you: never fix the code'
has domain-model 'one round of questions with options' 'Put every disagreement to the person in one round'
has domain-model 'a past remark is evidence, not a mark' 'goes in as evidence: it marks nothing until'
has domain-model 'the login from the forge' 'lib/forge.sh" status'
has domain-model 'fixes become issues' 'one per fix'
has domain-model 'open questions stay out of the file' 'the question stays out of the file'
has domain-model 'the pointer line' 'Read it before a change.'
has domain-model 'commits nothing' 'this skill commits nothing'
form="$PLUGIN/lib/domain-model-form.md"
for want in 'Held by: nothing' 'Fact: <a measured figure' 'carries no person'"'"'s mark' 'Qualities: <first> > <second>' 'Being replaced by *<Term>* (<login>, <date>); not built: #N.' 'domain.form' 'not built: #N' 'Never a display name' 'No ids, no statuses, no overview section' 'is evidence for a question, not a'; do
  if grep -qF -- "$want" "$form"; then ok "domain-model form: $want"; else fail "domain-model form lost: $want"; fi
done

exit $rc
