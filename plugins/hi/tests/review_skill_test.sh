#!/usr/bin/env bash
# hi's skills and agents: each has frontmatter, every reference/... and lib/... path they name
# exists in the plugin, the reviewer cannot write, and the rules the review stands on stay in the text (a rewrite must not drop them). bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }

fm() { awk 'NR==1 { if ($0 != "---") exit; next } /^---$/ { exit } { print }' "$1"; }

for f in "$PLUGIN"/skills/*/SKILL.md "$PLUGIN"/agents/*.md; do
  [ -e "$f" ] || { fail "no skill or agent at $f"; continue; }
  rel=${f#"$PLUGIN"/}
  if fm "$f" | grep '^name: [^ ]' >/dev/null && fm "$f" | grep '^description: [^ ]' >/dev/null; then
    ok "$rel frontmatter has name and description"
  else
    fail "$rel frontmatter lacks name or description"
  fi
  paths=$(grep -oE '(reference|lib)/[A-Za-z0-9_./-]+' "$f" | sed -e 's/[.]*$//' | sort -u)
  for p in $paths; do
    if [ -e "$PLUGIN/$p" ]; then ok "$rel -> $p exists"; else fail "$rel -> $p missing from the plugin"; fi
  done
done

# The reviewer has no tool that writes a file or starts another agent. It keeps Bash (git diff,
# git show), so no checkout and no posting rest on its prose, which the has-checks below pin.
tools=$(fm "$PLUGIN/agents/reviewer.md" | sed -n 's/^tools: //p')
case "$tools" in *Bash*) ok 'reviewer has Bash (git diff, git show)' ;; *) fail 'reviewer lacks Bash' ;; esac
for t in Edit Write NotebookEdit Agent; do
  if printf '%s' "$tools" | tr ',' '\n' | sed 's/^ *//' | grep -x "$t" >/dev/null; then fail "reviewer can $t"; else ok "reviewer has no $t"; fi
done

has() { if grep -qF -- "$3" "$PLUGIN/$1"; then ok "$1: $2"; else fail "$1: $2 (missing: $3)"; fi; }
A=agents/reviewer.md
has $A 'a slice anchors on its own paths' 'Anchor findings only on lines of these'
has $A 'read the head, not the checkout' 'HEAD_SHA:<path>'
has $A 'no check-out' 'never check out a ref'
has $A 'verify breaks, not agrees' 'not to agree with it'
has $A 'graph absence said first' 'graph: unavailable'
has $A 'unknown phase refused' 'is not served by this reviewer'
has reference/methodology.md 'asymmetry needs both sides' 'An asymmetry is a claim about code the diff did not touch.'
has reference/methodology.md 'resolved thread is not a fix' 'A resolved or outdated thread is a click, not a fix.'
has reference/voice.md 'one fix, not a menu' 'Name one fix, never a menu.'
has reference/voice.md 'person voice wins' 'wins where the two differ'
has reference/session.md 'only the chosen review is written' 'Nothing reaches GitHub unasked'

S=skills/brief/SKILL.md
has $S 'brief posts nothing until the yes' 'This skill posts nothing until the person says yes'
has $S 'the yes is their own, in this session' 'their own answer in this'
has $S 'a relayed session never posts a brief' 'never posts a brief'
has $S 'brief posts through review submit, not a copy' 'bash "$R" submit'
has $S 'brief checks anchors before the post' 'bash "$R" anchor'
has $S 'brief keeps the pending review it replaces' 'bash "$R" pending'
has $S 'brief posts only on github' 'the PR is on github.com'
has $S 'brief on an own PR offers comment only' 'GitHub refuses the'
has $S 'brief slices through review.sh' 'bash "$R" slices'
has $S 'brief calls hi:reviewer' 'subagent_type: "hi:reviewer"'
has $S 'brief fans slices out in one message' 'one message (at most six at a time'
has $S 'team intent from config' 'get .review.intent'
has $S 'the person voice from user config only' 'get --user .review.voice'
has $S 'never a silent retry' 'never retry silently'
has $S 'brief asks the reviewers for a gist' 'GIST=yes'
has $S 'brief verify is fresh' 'never one of step 3.4'"'"'s resumed'
has $S 'reviewers read every diff, bot or no bot' '**The diff** is read through one `hi:reviewer` subagent per slice'
has $S 'CI is read and said first' 'Anything but passing is the brief'"'"'s first line'
has $S 'no approval while CI fails' 'failing or not read, no approval is'
has $S 'the default voice, then their own' 'reference/voice.md` and then their own'
has $S 'every confirmed defect is shown' 'Every confirmed one is shown'
has $S 'no approval of a diff not read in full' 'the first option is not an approval'
has $S 'the body is drafted before the yes' 'a one-sentence body'
has $A 'the gist only on request' 'Absent → no `GIST`'
has $A 'the gist is never a finding' 'It is never a finding'
has $S 'brief defects are verified' 'Nothing reaches the person unverified'
has $S 'brief defects come after the items' 'after the items and set apart'
has $S 'a defect is never an item' 'never an item: defects go to step 5'
has $S 'view before the question' 'your own view and recommendation'
has $S 'context from zero' 'context from zero'
has $S 'a bare approve never drops their pending draft' 'no pending draft of theirs'
has $S 'bold needs two citations' 'Without two citations, no'
has $S 'outside item keeps the lens wide' 'does not narrow'
has $S 'every item logged' 'every item without an outcome is logged'
has $S 'lens never written by the agent' 'Never write the lens yourself.'
has $S 'source through the script' 'bash "$B" source'

exit $rc
