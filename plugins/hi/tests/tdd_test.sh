#!/usr/bin/env bash
# hi:tdd: frontmatter that lets the model start it unasked, the cycle (a failing test watched to
# fail, the least code, refactor) and what makes a test good (behaviour, cannot pass for the wrong
# reason, no mock of what is under test) present as principles, short, credited, and no
# superpowers text carried over. bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$PLUGIN/skills/tdd/SKILL.md"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }
[ -f "$S" ] || { fail "no $S"; exit 1; }
fm() { awk 'NR==1 { if ($0 != "---") exit; next } /^---$/ { exit } { print }' "$1"; }
has() { if grep -qF -- "$2" "$S"; then ok "$1"; else fail "$1 (missing: $2)"; fi; }

fm "$S" | grep -q '^name: tdd$' && ok 'frontmatter name' || fail 'frontmatter name is not tdd'
fm "$S" | grep -q '^description: .*Use on your own, unasked' && ok 'description starts it unasked' \
  || fail 'description does not tell the model to start it unasked'
if fm "$S" | grep -q 'disable-model-invocation'; then fail 'model invocation disabled'; else ok 'model may invoke it'; fi
len=$(fm "$S" | sed -n 's/^description: //p' | wc -c | tr -d ' ')
[ "$len" -gt 0 ] && [ "$len" -le 1024 ] && ok "description fits ($len chars)" || fail "description is $len chars (1..1024)"

has 'used where the code is written' 'does not by itself move the build'
has 'watched to fail' 'watch it fail'
has 'fails for the right reason' 'because the behaviour is missing'
has 'least code' 'the least code that makes it pass'
has 'refactor on green' 'Only then refactor'
has 'whole suite before done' 'the whole suite'
has 'points at hi:debug' '/hi:debug'
has 'name the break' 'name the change to the code that should make it fail'
has 'behaviour, not implementation' 'Behaviour, not implementation'
has 'cannot pass for the wrong reason' 'It cannot pass for the wrong reason'
has 'no mock of what is under test' 'Never mock what is under test'

# A principle, not superpowers' checklist: about a third of its 17.8 KB (SKILL.md and
# writing-good-tests.md), one file.
size=$(wc -c < "$S" | tr -d ' ')
[ "$size" -le 6500 ] && ok "short ($size bytes)" || fail "too long: $size bytes (max 6500)"
n=$(find "$PLUGIN/skills/tdd" -type f | wc -l | tr -d ' ')
[ "$n" = 1 ] && ok 'one file' || fail "$n files in skills/tdd (one SKILL.md expected)"
if grep -qiE 'iron law|human partner|red flags|rationalization|gate function|delete means delete' "$S"; then
  fail 'superpowers structure or wording carried over'
else
  ok 'no superpowers structure or wording'
fi
has 'credit' 'superpowers'
has 'credit licence and author' 'MIT, Jesse Vincent'
exit $rc
