#!/usr/bin/env bash
# What binds an agent is written once, in lib/claims.md (highness#410): each place that needs it points
# there, a worker's spec with a path that opens, and none sends stale text to a ticket.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: no [$3]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] is there" ;; *) ok "$1" ;; esac; }

for f in plugins/hi/hooks/standing.md plugins/hi/skills/design/SKILL.md plugins/hi/skills/write-doc/SKILL.md \
  plugins/hi/reference/session.md plugins/hi-crew/reference/session.md plugins/hi-space/reference/session.md plugins/hi-threads/reference/session.md; do
  has "$f points at the rule" "$(cat "$ROOT/$f")" 'lib/claims.md'
done
has 'the standing text says what binds' "$(cat "$ROOT/plugins/hi/hooks/standing.md")" "only a person's recorded decision and what can be checked"

command -v jq >/dev/null || { echo '  skip: no jq'; exit "$fail"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json"
unset ORCA_TERMINAL_HANDLE
mkdir -p "$T/root"
spec=$(bash "$ROOT/plugins/hi-crew/lib/crew.sh" spec --key D-1 --title One --root "$T/root" --no-profile)
hasnt "a worker's spec: no placeholder left" "$spec" '{{'
has "a worker's spec: what binds" "$spec" "Two things bind you: a person's recorded decision, and what can be checked"
p=$(printf '%s\n' "$spec" | sed -n 's/.*before you build, read `\([^`]*claims\.md\)`\.$/\1/p')
if [ -f "$p" ]; then ok "a worker's spec: the rule's path opens"; else no "a worker's spec: no file at [$p]"; fi
has "a worker's spec: the direction names the code that owns the job" "$spec" 'which code already does this job'
heading=$(printf '%s\n' "$spec" | tr '\n' ' ' | sed 's/  */ /g')
has 'and the questions it names are there' "$heading" 'under "One owner per responsibility"'
has 'in the rule' "$(cat "$p" 2>/dev/null)" '## One owner per responsibility'
has "a worker's spec: stale text elsewhere goes to the log" "$spec" "weekly stale '"
hasnt "a worker's spec: and to no ticket" "$spec" 'script, a stale doc'
exit "$fail"
