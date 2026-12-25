#!/usr/bin/env bash
# The standing text (highness#610): the hi plugin's session-start hook prints it in every session, a
# headless one, a worker's and one after a compaction included, and it stays short. bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rc=0
check() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got [$2], want [$3]"; rc=1; fi; }

T=$(mktemp -d "${TMPDIR:-/tmp}/hi standing.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
# The command as hooks.json registers it, run as Claude Code runs it: a shell, the root in the environment,
# a path with a space, and nothing on PATH but cat (no jq, no git, no awk).
entry=$(jq -c '[.hooks.SessionStart[] | select(any(.hooks[]; .command | test("standing")))]' "$PLUGIN/hooks/hooks.json")
check 'registered once, for every start: no matcher leaves one out' "$(printf '%s' "$entry" | jq -c 'map(.matcher // "*")')" '["*"]'
cmd=$(printf '%s' "$entry" | jq -r '.[0].hooks[0].command')
mkdir -p "$T/bin" "$T/plug in" && cp -R "$PLUGIN/hooks" "$T/plug in/" && ln -s "$(command -v cat)" "$T/bin/cat"
SH=$(command -v bash)
run() { printf '{"source":"%s"}' "$1" | PATH="$T/bin" CLAUDE_PLUGIN_ROOT="$T/plug in" CLAUDE_CODE_ENTRYPOINT="$2" "$SH" -c "$cmd"; }
want=$(cat "$PLUGIN/hooks/standing.md")
check 'an interactive session gets it' "$(run startup cli)" "$want"
check 'a headless session gets it' "$(run startup sdk-cli)" "$want"
check 'so does one after a compaction' "$(run compact cli)" "$want"

n=$(wc -l <"$PLUGIN/hooks/standing.md" | tr -d ' ')
check 'at most five lines' "$([ "$n" -ge 1 ] && [ "$n" -le 5 ] && echo yes)" yes
# Each skill it sends an agent to is in this plugin.
for s in $(grep -oE '/hi:[a-z-]+' "$PLUGIN/hooks/standing.md" | sed 's|/hi:||' | sort -u); do
  check "it names a skill that is here: $s" "$([ -f "$PLUGIN/skills/$s/SKILL.md" ] && echo yes)" yes
done
exit $rc
