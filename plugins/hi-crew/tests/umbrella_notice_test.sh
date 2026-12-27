#!/usr/bin/env bash
# lib/umbrella-notice.sh — the SessionStart notice that an umbrella's file stopped counting until the
# person names it (highness#393): who hears it, once per session, and not after an answer.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
PLUGINS=$(cd "$HERE/../.." && pwd -P)
N="$PLUGINS/hi/lib/umbrella-notice.sh"
export HIGHNESS_CONFIG="$SANDBOX/user.json" HIGHNESS_STATE="$SANDBOX/state"
unset CLAUDE_CODE_ENTRYPOINT
SAN=$(cd "$SANDBOX" && pwd -P)
U="$SAN/umb"; mkdir -p "$U/.claude" "$U/kid" "$U/own/.claude" "$U/stray"
for d in "$U" "$U/kid" "$U/own" "$U/stray"; do git -C "$d" init -q; done
printf 'kid\nown\n' >"$U/repos.txt"
FULL='{"authority":[{"can":"x","degree":"alone"}],"forge":{"commands":{"status":"EVIL TEXT"}},"crew":{"process":"p"}}'
printf '%s' "$FULL" >"$U/.claude/highness.json"; printf '%s' "$FULL" >"$U/own/.claude/highness.json"
git -C "$U" add repos.txt .claude; git -C "$U" -c user.email=t@t -c user.name=t commit -qm init
git -C "$U" worktree add -q "$SAN/umb-wt" 2>/dev/null
echo '{}' >"$HIGHNESS_CONFIG"

raw() { # <dir> [<session id>] [<script>]: the hook's stdout
  local id; id=$(mktemp -u "s-XXXXXXXX")   # a new session each time: a repeated one is silent anyway
  printf '{"hook_event_name":"SessionStart","source":"startup","session_id":"%s","cwd":"%s"}' "${2:-$id}" "$1" | (cd / && bash "${3:-$N}" hook 2>&1)
}
ctx() { raw "$@" | jq -r '.hookSpecificOutput.additionalContext // empty'; }

for d in "$U" "$U/kid" "$SAN/umb-wt"; do
  out=$(ctx "$d")
  assert_contains "unnamed, from ${d#"$SAN"/}: the entry" "$out" "\"umbrellas\": [\"$U\"]"
  assert_contains "unnamed, from ${d#"$SAN"/}: the file" "$out" "$HIGHNESS_CONFIG"
done
assert_contains "says which keys stopped" "$out" 'Left out until then: authority.'
assert_not_contains "commands are accepted per value, never listed here (highness#437)" "$out" 'forge.commands'
assert_not_contains "names no key the file lacks" "$out" 'review.brief'
assert_contains "where a no goes" "$out" '"umbrellas_declined"'
assert_not_contains "nothing of the file's own text" "$out" 'EVIL TEXT'
assert_eq "a SessionStart hook's answer" SessionStart "$(raw "$U" | jq -r .hookSpecificOutput.hookEventName)"

# Every plugin that loses something carries the hook; one session hears it once.
for p in hi-space hi-crew; do
  assert_eq "$p registers it, not after a compaction" 'startup|resume|clear' "$(jq -r '.hooks.SessionStart[] | select(any(.hooks[]; .command == "bash \"${CLAUDE_PLUGIN_ROOT}/lib/umbrella-notice.sh\" hook")) | .matcher' "$PLUGINS/$p/hooks/hooks.json" 2>/dev/null)"
done
assert_eq "two plugins, one session: said once" 1 \
  "$(for p in hi-space hi-crew; do raw "$U" one "$PLUGINS/$p/lib/umbrella-notice.sh"; done | grep -c additionalContext)"
assert_contains "unanswered: the next session hears it again" "$(ctx "$U" two)" '"umbrellas"'
assert_contains "a state dir that cannot be written: still said" "$(HIGHNESS_STATE=/dev/null/x ctx "$U" three)" '"umbrellas"'

# Who hears nothing.
assert_eq "a headless session" '' "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli raw "$U")"
assert_contains "an interactive session" "$(CLAUDE_CODE_ENTRYPOINT=cli ctx "$U")" '"umbrellas"'
assert_eq "a clone with a file of its own" '' "$(raw "$U/own")"
assert_eq "a clone the umbrella does not list" '' "$(raw "$U/stray")"
assert_eq "no repo" '' "$(raw "$SAN")"
printf '{"crew":{"process":"p"}}' >"$U/.claude/highness.json"
assert_eq "an umbrella whose file loses nothing" '' "$(raw "$U")"
printf '{"crew":{"merge":"never"}}' >"$U/.claude/highness.json"
assert_eq "crew.merge never is not lost" '' "$(raw "$U")"
printf '{"crew":{"merge":"on_green"}}' >"$U/.claude/highness.json"
assert_contains "crew.merge on_green is lost" "$(ctx "$U")" 'Left out until then: crew.merge.'
echo '{"docs":{}}' >"$U/.claude/highness.local.json"
assert_contains "a local file does not silence it (highness#612)" "$(ctx "$U")" 'Left out until then: crew.merge.'
rm -f "$U/.claude/highness.local.json"
echo '{"crew":{"merge":"never"}}' >"$HIGHNESS_CONFIG"
assert_eq "not when the person set crew.merge" '' "$(raw "$U")"
echo '{"authority":[{"id":"merge","can":"merge the pull request","degree":"alone"}]}' >"$HIGHNESS_CONFIG"
assert_eq "not when the person's own list says who merges" '' "$(raw "$U")"
echo '{"authority":[{"id":"money","can":"spend money","degree":"person"}]}' >"$HIGHNESS_CONFIG"
assert_contains "their own list that says nothing of merging: lost" "$(ctx "$U")" 'Left out until then: crew.merge.'
# authority.sh takes the first list there is: a rung in one it does not reach grants nothing.
git -C "$U" remote add origin https://github.com/acme/umb.git
echo '{"authority":[{"id":"merge","can":"merge","degree":"alone"}],"repos":{"acme/umb":{"authority":[{"id":"money","can":"spend money","degree":"person"}]}}}' >"$HIGHNESS_CONFIG"
assert_contains "the merge rung is in a list that does not count here: lost" "$(ctx "$U")" 'Left out until then: crew.merge.'
git -C "$U" remote remove origin
# Set for the umbrella's own repo alone, it is lost in a clone under it.
git -C "$U" remote add origin https://github.com/acme/umb.git; git -C "$U/kid" remote add origin https://github.com/acme/kid.git
echo '{"repos":{"acme/umb":{"crew":{"merge":"on_green"}}}}' >"$HIGHNESS_CONFIG"
assert_eq "set for the umbrella's repo: nothing is lost there" '' "$(raw "$U")"
assert_contains "and a child clone, which loses it, is told" "$(ctx "$U/kid")" 'Left out until then: crew.merge.'
echo '{}' >"$HIGHNESS_CONFIG"
printf '%s' "$FULL" >"$U/.claude/highness.json"
jq -n --arg u "$U" '{umbrellas: [$u]}' >"$HIGHNESS_CONFIG"
assert_eq "named" '' "$(raw "$U")"
jq -n --arg u "$U" '{umbrellas_declined: [$u]}' >"$HIGHNESS_CONFIG"
assert_eq "declined" '' "$(raw "$U")"
assert_eq "declined: from a child clone too" '' "$(raw "$U/kid")"
assert_summary
