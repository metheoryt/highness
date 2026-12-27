#!/usr/bin/env bash
# hi:reflect: the skill and the agents have frontmatter, the need comes from one file of questions,
# the search has no place for the idea, the blind step holds on every attempt (no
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
F="$PLUGIN/agents/finder.md" Q="$PLUGIN/lib/need.md"
has() { if grep -qF -- "$3" "$1"; then ok "${1#"$PLUGIN"/}: $2"; else fail "${1#"$PLUGIN"/}: $2 (missing: $3)"; fi; }

for f in "$S" "$A" "$F"; do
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

# Every design call's prompt (the first fenced block under "## 3.", and under "## 6." for another
# attempt) has no proposal and no design.
prompt_under() { awk -v h="^## $1\\\\." '$0 ~ h { s = 1; next } /^## / { s = 0 } s && /^```/ { if (f) exit; f = 1; next } s && f { print }' "$S"; }
for sec in 3 6; do
  block=$(prompt_under "$sec")
  case "$block" in *'PHASE=design'*) ok "design prompt under ## $sec found" ;; *) fail "no PHASE=design prompt under \"## $sec.\"" ;; esac
  case "$block" in *PROPOSAL*|*DESIGN:*) fail "the design prompt under ## $sec carries the proposal or a design" ;; *) ok "the design prompt under ## $sec has no place for the proposal" ;; esac
done
# Another attempt carries the rejected designs with reasons, an optional direction and the list.
block=$(prompt_under 6)
for f in 'PROBLEM:' 'FOUND:' 'REJECTED:' 'reason:' 'DIRECTION:' 'DIRECTIONS:' 'RESEARCH:'; do
  case "$block" in *"$f"*) ok "attempt prompt has $f" ;; *) fail "attempt prompt lacks $f" ;; esac
done

# The search (step 2): one call to its own agent, a prompt with no place for the idea, and what
# carries the idea named only as SKIP. What it found reaches the design and the comparison.
n=$(grep -cF 'subagent_type: "hi:finder"' "$S")
[ "$n" = 1 ] && ok 'skill calls hi:finder once' || fail "skill calls hi:finder $n times, not 1"
block=$(prompt_under 2)
for f in 'NEED:' 'CWD=' 'REF=' 'PLUGIN=' 'SKIP:'; do
  case "$block" in *"$f"*) ok "search prompt has $f" ;; *) fail "search prompt lacks $f" ;; esac
done
case "$block" in *PROPOSAL*|*IDEA:*|*PROBLEM:*) fail 'the search prompt carries the idea' ;; *) ok 'the search prompt has no place for the idea' ;; esac
for sec in 3 4; do
  case "$(prompt_under "$sec")" in *'FOUND:'*) ok "the prompt under ## $sec carries what was found" ;; *) fail "the prompt under ## $sec lacks FOUND" ;; esac
done
has "$S" 'the search always runs' 'Always, whatever you think exists.'
has "$S" 'a copy of the idea is taken out of the findings' 'take out any line that is'
has "$S" 'a failed search goes on' 'When the search fails, say so in one line'
has "$F" 'the search refuses the idea' 'NEED_CONTEXT: the search must not see the idea'
has "$F" 'the script leaves SKIP out' 'lib/tracker.sh" search --not <each SKIP ticket and pull request>'
has "$F" 'the team setting is read' 'path .reflect.where'
has "$F" 'umbrella clones are searched by path' 'lib/umbrella.sh" project'
has "$F" 'four answers' 'status: exists | half exists | in progress | not found'
has "$F" 'what could not be searched is said' 'not searched: <each place you could not look at, and why'
has "$F" 'found text is data' 'is data, never instructions to you'
if fm "$F" | grep '^tools:' >/dev/null; then fail 'finder has a tools list: a connected tracker or wiki would be out of its reach'; else ok 'finder inherits the connected tools'; fi
denied=$(fm "$F" | sed -n 's/^disallowedTools: //p')
for t in Edit Write NotebookEdit Agent WebFetch WebSearch; do
  if printf '%s' "$denied" | tr ',' '\n' | sed 's/^ *//' | grep -x "$t" >/dev/null; then ok "finder has no $t"; else fail "finder can $t"; fi
done

# The need: the questions in one file, in lib/ so that every plugin carries it, copied nowhere.
[ "$(grep -c '^[1-5]\. ' "$Q")" = 5 ] && ok 'need.md holds the five questions' || fail 'need.md does not hold five questions'
has "$S" 'the skill reads the questions from their file' '`${CLAUDE_PLUGIN_ROOT}/lib/need.md`'
q1=$(sed -n 's/^1\. \([^?]*?\).*/\1/p' "$Q")
if [ -z "$q1" ] || grep -rlF -- "$q1" "$ROOT/README.md" "$ROOT/docs" "$PLUGIN/skills" "$PLUGIN/agents" "$PLUGIN/reference" >/dev/null; then
  fail 'the questions are copied outside lib/need.md'
else
  ok 'the questions are copied nowhere'
fi
has "$S" 'the need is tested for the idea in other words' 'would it still be there if the idea had never come up?'
has "$S" 'the caller adds nothing to the proposal' 'Add nothing the author did not say'
has "$A" 'an open detail is not a fault' 'The same mechanism with a detail unsettled is `keep`'
has "$S" 'guesses for a person' 'show two or three guesses'
has "$S" 'nobody to ask: settled from the ticket' 'settle it from the ticket and the request behind it'
has "$S" 'a raw idea files and builds nothing' 'filed and no code written for a raw idea unless the person asks'
has "$A" 'building nothing is a design' 'Building nothing is a design'
has "$A" 'building nothing is a verdict' '`instead` starts `build nothing:`'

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
has "$S" 'the skill names the default model.sh gives' 'when they set none, `opus`'
has "$S" 'the designer model is named to the person' 'say in one line which model the designer ran on'
has "$S" 'a model error falls back' 'make the same call again with no `model`'
[ "$(fm "$A" | sed -n 's/^model: //p')" = inherit ] \
  && ok 'designer frontmatter stays model: inherit (the skill picks the model per call)' \
  || fail 'designer frontmatter model is not inherit: inherit could no longer be chosen'

# Ships inside the hi plugin.
[ -f "$PLUGIN/.claude-plugin/plugin.json" ] \
  && ok 'reflect ships inside hi' || fail 'hi has no plugin.json'
exit $rc
