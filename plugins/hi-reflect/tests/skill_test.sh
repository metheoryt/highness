#!/usr/bin/env bash
# hi-reflect: the skill and the agent have frontmatter, the blind step holds by construction (the
# design prompt has no place for the proposal, the designer refuses one and has no tool that could
# fetch it), and the verdict stays three lines. bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$PLUGIN/../.." && pwd)"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }

fm() { awk 'NR==1 { if ($0 != "---") exit; next } /^---$/ { exit } { print }' "$1"; }
S="$PLUGIN/skills/reflect/SKILL.md" A="$PLUGIN/agents/designer.md"

for f in "$S" "$A"; do
  rel=${f#"$PLUGIN"/}
  if fm "$f" | grep -q '^name: [^ ]' && fm "$f" | grep -q '^description: [^ ]'; then
    ok "$rel frontmatter has name and description"
  else
    fail "$rel frontmatter lacks name or description"
  fi
done

# The designer reads only: no shell (it would reach the ticket or PR that carries the proposal),
# no edits, no other agents.
tools=$(fm "$A" | sed -n 's/^tools: //p')
[ -n "$tools" ] && ok "designer tools: $tools" || fail 'designer has no tools line (it would inherit every tool)'
for t in Bash Edit Write NotebookEdit Agent WebFetch WebSearch; do
  if printf '%s' "$tools" | tr ',' '\n' | sed 's/^ *//' | grep -qx "$t"; then fail "designer can $t"; else ok "designer has no $t"; fi
done

# Both calls go to the plugin-qualified agent.
n=$(grep -cF 'subagent_type: "hi-reflect:designer"' "$S")
[ "$n" = 2 ] && ok 'skill calls hi-reflect:designer twice' || fail "skill calls hi-reflect:designer $n times, not 2"

# The design call's prompt (the first fenced block under "## 2.") has no proposal and no design.
block=$(awk '/^## 2\./ { s = 1; next } /^## / { s = 0 } s && /^```/ { if (f) exit; f = 1; next } s && f { print }' "$S")
case "$block" in *'PHASE=design'*) ok 'design prompt found' ;; *) fail 'no PHASE=design prompt under "## 2."' ;; esac
case "$block" in *PROPOSAL*|*DESIGN:*) fail 'the design prompt carries the proposal or a design' ;; *) ok 'the design prompt has no place for the proposal' ;; esac

has() { if grep -qF -- "$3" "$1"; then ok "${1#"$PLUGIN"/}: $2"; else fail "${1#"$PLUGIN"/}: $2 (missing: $3)"; fi; }
has "$A" 'the design phase refuses a proposal' 'NEED_CONTEXT: the design phase must not see a proposal'
has "$A" 'verdict line' 'verdict: keep | simplify | replace'
has "$A" 'one sentence why' 'why: <one sentence>'
has "$A" 'the alternative in one sentence' 'instead: <one sentence'
has "$A" 'one mechanism over rules' 'One mechanism beats a pile of rules'
has "$S" 'the compare call is a new subagent' 'a new subagent, never the'
has "$S" 'advisory' 'it never blocks'
has "$S" 'switch only on the person word' 'switch only on their word'

# The designer's model: lib/model.sh decides it (model_test.sh tests it), an empty answer passes
# no model, and a model error falls back to the session's model instead of failing reflect.
has "$S" 'model from lib/model.sh' 'bash "${CLAUDE_PLUGIN_ROOT}/lib/model.sh"'
has "$S" 'empty passes no model' 'when `MODEL` is empty they pass no `model`'
if grep -qF 'or `fable` when' "$S"; then fail 'skill still defaults to fable on every plan'; else ok 'no fable default outside lib/model.sh'; fi
has "$S" 'a model error falls back' 'make the same call again with no `model`'
[ "$(fm "$A" | sed -n 's/^model: //p')" = inherit ] \
  && ok 'designer frontmatter stays model: inherit (the skill picks the model per call)' \
  || fail 'designer frontmatter model is not inherit: inherit could no longer be chosen'

# Listed in the marketplace.
grep -qF '"source": "./plugins/hi-reflect"' "$ROOT/.claude-plugin/marketplace.json" \
  && ok 'marketplace lists hi-reflect' || fail 'marketplace does not list hi-reflect'
exit $rc
