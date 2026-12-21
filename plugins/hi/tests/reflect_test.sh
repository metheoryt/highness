#!/usr/bin/env bash
# hi:reflect: the skill and the agent have frontmatter, the blind step holds on every attempt (no
# design prompt has a place for the proposal, the designer refuses one and has no shell or web),
# another attempt carries the rejected designs, the directions file and, for the outside view,
# research made from the problem alone, and the verdict stays three lines. bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$PLUGIN/../.." && pwd)"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }

fm() { awk 'NR==1 { if ($0 != "---") exit; next } /^---$/ { exit } { print }' "$1"; }
S="$PLUGIN/skills/reflect/SKILL.md" A="$PLUGIN/agents/designer.md"
has() { if grep -qF -- "$3" "$1"; then ok "${1#"$PLUGIN"/}: $2"; else fail "${1#"$PLUGIN"/}: $2 (missing: $3)"; fi; }

for f in "$S" "$A"; do
  rel=${f#"$PLUGIN"/}
  if fm "$f" | grep '^name: [^ ]' >/dev/null && fm "$f" | grep '^description: [^ ]' >/dev/null; then
    ok "$rel frontmatter has name and description"
  else
    fail "$rel frontmatter lacks name or description"
  fi
done

# The designer reads only the repo: no shell and no web (either would reach the ticket or PR that
# carries the proposal), no edits, no other agents.
tools=$(fm "$A" | sed -n 's/^tools: //p')
[ -n "$tools" ] && ok "designer tools: $tools" || fail 'designer has no tools line (it would inherit every tool)'
for t in Bash Edit Write NotebookEdit Agent WebFetch WebSearch; do
  if printf '%s' "$tools" | tr ',' '\n' | sed 's/^ *//' | grep -x "$t" >/dev/null; then fail "designer can $t"; else ok "designer has no $t"; fi
done
# Outside research reaches it only as RESEARCH: the skill runs /hi:research in a fresh
# subagent on a question from the problem alone, and goes on without it when the research fails.
has "$A" 'the designer takes RESEARCH as an input' '`RESEARCH` (design only, optional)'
has "$S" 'outside view runs /hi:research' 'with `/hi:research`, of this same plugin'
has "$S" 'the research question comes from the problem alone' 'Write one question from `PROBLEM` alone'
has "$S" 'research runs in a fresh subagent' 'a fresh subagent that has seen nothing of this run'
has "$S" 'a failed research goes on' 'When the research fails, say in one line'

# Both calls go to the plugin-qualified agent.
n=$(grep -cF 'subagent_type: "hi:designer"' "$S")
[ "$n" = 2 ] && ok 'skill calls hi:designer twice' || fail "skill calls hi:designer $n times, not 2"

# Every design call's prompt (the first fenced block under "## 2.", and under "## 5." for another
# attempt) has no proposal and no design.
prompt_under() { awk -v h="^## $1\\\\." '$0 ~ h { s = 1; next } /^## / { s = 0 } s && /^```/ { if (f) exit; f = 1; next } s && f { print }' "$S"; }
for sec in 2 5; do
  block=$(prompt_under "$sec")
  case "$block" in *'PHASE=design'*) ok "design prompt under ## $sec found" ;; *) fail "no PHASE=design prompt under \"## $sec.\"" ;; esac
  case "$block" in *PROPOSAL*|*DESIGN:*) fail "the design prompt under ## $sec carries the proposal or a design" ;; *) ok "the design prompt under ## $sec has no place for the proposal" ;; esac
done
# Another attempt carries the rejected designs with reasons, an optional direction and the list.
block=$(prompt_under 5)
for f in 'PROBLEM:' 'REJECTED:' 'reason:' 'DIRECTION:' 'DIRECTIONS:' 'RESEARCH:'; do
  case "$block" in *"$f"*) ok "attempt prompt has $f" ;; *) fail "attempt prompt lacks $f" ;; esac
done

# The directions are data: one file the skill pastes whole, a `## name` per direction, Root first
# as the default the designer falls back to.
D="$PLUGIN/reference/directions.md"
has "$S" 'the skill pastes the directions file' 'reference/directions.md`, pasted whole'
[ -f "$D" ] && ok 'directions file exists' || fail 'no reference/directions.md'
for d in Root Subtract 'One mechanism' Pre-mortem 'Outside view' 'Move a constraint' Reversibility 'Other eyes'; do
  grep -qx "## $d" "$D" && ok "direction: $d" || fail "directions.md lacks ## $d"
done
[ "$(grep -m1 '^## ' "$D")" = '## Root' ] && ok 'Root is the first direction' || fail 'Root is not the first direction'
has "$D" 'Root is the default' 'The default when the person gives no reason'
has "$A" 'Root when no reason' '`Root` when no reason was given'

has "$A" 'the design phase refuses a proposal' 'NEED_CONTEXT: the design phase must not see a proposal'
has "$A" 'verdict line' 'verdict: keep | simplify | replace'
has "$A" 'one sentence why' 'why: <one sentence>'
has "$A" 'the alternative in one sentence' 'instead: <one sentence'
has "$A" 'one mechanism over rules' 'One mechanism beats a pile of rules'
has "$S" 'the compare call is a new subagent' 'a new subagent, never the'
has "$S" 'advisory' 'it never blocks'
has "$S" 'switch only on the person word' 'switch only on their word'
has "$S" 'the person sees a digest of the blind design' 'a digest of the blind design'
has "$S" 'a switch hands on the whole design' 'never only the `instead` sentence'
has "$A" 'another attempt is a different design' 'not a tweak of a rejected one'
has "$A" 'the designer names its direction' 'direction: <on another attempt only'
has "$A" 'its own rejected designs are not a proposal' 'The designs under `REJECTED` are yours'

# The designer's model: lib/model.sh decides it (reflect_model_test.sh tests it), an empty answer passes
# no model, and a model error falls back to the session's model instead of failing reflect.
has "$S" 'model from lib/model.sh' 'bash "${CLAUDE_PLUGIN_ROOT}/lib/model.sh"'
has "$S" 'empty passes no model' 'when `MODEL` is empty they pass no `model`'
if grep -qF 'or `fable` when' "$S"; then fail 'skill still defaults to fable on every plan'; else ok 'no fable default outside lib/model.sh'; fi
has "$S" 'the designer model is named to the person' 'say in one line which model the designer ran on'
has "$S" 'a model error falls back' 'make the same call again with no `model`'
[ "$(fm "$A" | sed -n 's/^model: //p')" = inherit ] \
  && ok 'designer frontmatter stays model: inherit (the skill picks the model per call)' \
  || fail 'designer frontmatter model is not inherit: inherit could no longer be chosen'

# Ships inside the hi plugin.
[ -f "$PLUGIN/.claude-plugin/plugin.json" ] \
  && ok 'reflect ships inside hi' || fail 'hi has no plugin.json'
exit $rc
