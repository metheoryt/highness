#!/usr/bin/env bash
# hi:debug: frontmatter that lets the model start it unasked, the method's parts present as
# principles (root cause before a fix, reproduce, trace to the origin, one hypothesis at a time, a
# failing test first, rethink after failed fixes), short, credited, and no superpowers text carried
# over. bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$PLUGIN/skills/debug/SKILL.md"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }
[ -f "$S" ] || { fail "no $S"; exit 1; }
fm() { awk 'NR==1 { if ($0 != "---") exit; next } /^---$/ { exit } { print }' "$1"; }
has() { if grep -qF -- "$2" "$S"; then ok "$1"; else fail "$1 (missing: $2)"; fi; }

fm "$S" | grep '^name: debug$' >/dev/null && ok 'frontmatter name' || fail 'frontmatter name is not debug'
fm "$S" | grep '^description: .*Use on your own, unasked' >/dev/null && ok 'description starts it unasked' \
  || fail 'description does not tell the model to start it unasked'
if fm "$S" | grep 'disable-model-invocation' >/dev/null; then fail 'model invocation disabled'; else ok 'model may invoke it'; fi
len=$(fm "$S" | sed -n 's/^description: //p' | wc -c | tr -d ' ')
[ "$len" -gt 0 ] && [ "$len" -le 1024 ] && ok "description fits ($len chars)" || fail "description is $len chars (1..1024)"

has 'used where the code is written' 'does not by itself move the build'
has 'cause before the fix' 'the cause comes first'
has 'reproduce' 'Reproduce it'
has 'trace to the origin' 'Trace it back to where it starts'
has 'one hypothesis at a time' 'One hypothesis at a time'
has 'never stack fixes' 'never stack fixes'
has 'failing test before the fix' 'Pin it with a failing test, then fix'
has 'points at hi:tdd' '/hi:tdd'
has 'rethink after failed fixes' 'When fixes keep failing'

# A principle, not superpowers' checklist: about a third of its 9.5 KB, no phases, no fix count.
size=$(wc -c < "$S" | tr -d ' ')
[ "$size" -le 4000 ] && ok "short ($size bytes)" || fail "too long: $size bytes (max 4000)"
if grep -qiE 'iron law|human partner|red flags|phase [0-9]|rationalization|[0-9]\+? fixes' "$S"; then
  fail 'superpowers structure or wording carried over'
else
  ok 'no superpowers structure or wording'
fi
has 'credit' 'superpowers'
has 'credit licence and author' 'MIT, Jesse Vincent'
exit $rc
