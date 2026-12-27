#!/usr/bin/env bash
# hi:rebuild: a skill the person runs, never the model on its own; the blind design sees no code
# (no CWD, the model stripped of its code and test names); the comparison is a fresh agent that
# reads the code and marks what it verified; the result is a table and working steps, decided by
# the owner; a level deeper only where it matters. bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }
S="$PLUGIN/skills/rebuild/SKILL.md"
[ -f "$S" ] || { fail 'no skills/rebuild/SKILL.md'; exit 1; }
fm() { awk 'NR==1 { if ($0 != "---") exit; next } /^---$/ { exit } { print }' "$1"; }
has() { if grep -qF -- "$2" "$S"; then ok "$1"; else fail "$1 (missing: $2)"; fi; }

fm "$S" | grep '^name: rebuild$' >/dev/null && ok 'frontmatter name' || fail 'frontmatter name is not rebuild'
# Shipped out of draft in 0.1.85 (#435): no Draft marker left in the description or the body.
fm "$S" | grep '^description: Draft' >/dev/null && fail 'the description still opens with Draft' || ok 'the description is no longer a draft'
fm "$S" | grep 'run it only when the person asks' >/dev/null && ok 'the description: only when the person asks' || fail 'the description lets the model start it unasked'
grep -qF -- '**Draft.**' "$S" && fail 'a draft line is left in the body (**Draft.**)' || ok 'no draft line in the body'
has 'it costs a lot: only when asked' 'run it only when the person asks'

# The model and its form through lib/domain.sh: the repo's own form, else the default in lib.
has 'the model path' 'lib/domain.sh" file'
has 'the form' 'lib/domain.sh" form'
[ -f "$PLUGIN/lib/domain.sh" ] && [ -f "$PLUGIN/lib/domain-model-form.md" ] \
  && ok 'hi carries domain.sh and the default form' || fail 'hi lacks lib/domain.sh or lib/domain-model-form.md'

# Facts from the code and docs too, shown to the owner, conditions not mechanisms.
has 'facts from the code and docs' 'gather from the code and its docs, not only from the model and memory'
has 'facts shown to the owner' 'Show the list to the owner'
has 'facts as conditions' 'as a condition, never as a mechanism'
has 'the ranking from the model or asked' 'ask the owner for one'

# The blind design: the model stripped, no CWD, the plugin's designer.
has 'strip Code: lines and test names' 'the `Code:` lines and fields, the test names'
block=$(awk '/^## 6\./ { s = 1; next } /^## / { s = 0 } s && /^```/ { if (f) exit; f = 1; next } s && f { print }' "$S")
case "$block" in *'PHASE=design'*) ok 'the design prompt is found' ;; *) fail 'no PHASE=design prompt under ## 6.' ;; esac
case "$block" in *CWD*) fail 'the design prompt has a CWD: the designer would read the code' ;; *) ok 'the design prompt has no CWD' ;; esac
case "$block" in *'read no file of the repo'*) ok 'the design prompt tells the designer to read no file' ;; *) fail 'the design prompt lets the designer read the repo' ;; esac
case "$block" in *PROPOSAL*|*DESIGN:*) fail 'the design prompt carries a proposal or a design' ;; *) ok 'the design prompt has no proposal' ;; esac
n=$(grep -cF 'subagent_type: "hi:designer"' "$S")
[ "$n" = 1 ] && ok 'one hi:designer call: the design' || fail "hi:designer called $n times, not 1"
has 'the designer model as reflect picks it' 'lib/model.sh"'

# The comparison: a fresh agent with the code, verified apart from inferred, a table and steps.
has 'the comparison is a fresh general-purpose agent' 'subagent_type: "general-purpose"'
has 'verified apart from inferred' 'verified (the file and line you read)'
has 'the table' 'keep, replace, remove or missing'
has 'steps that keep the system working' 'after each of which the system'
has 'decisions become tickets' 'one ticket per step'
has 'or the repo decision records' 'path .docs.conventions'
has 'a level deeper only where it matters' 'Go down only into a part where the comparison found a difference'
has 'no lens reviewers in this version' 'Not in this version: one reviewer per quality'
has 'commits nothing' 'this skill commits nothing'
exit $rc
