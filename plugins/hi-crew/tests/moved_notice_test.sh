#!/usr/bin/env bash
# lib/moved-notice.sh — the SessionStart notice that skills moved between plugins (highness#457):
# hi says once per machine that workspaces moved to hi-space and setup, account and meet to hi-crew,
# only when one of them is not enabled, with the exact install lines.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
PLUGINS=$(cd "$HERE/../.." && pwd -P)
N="$PLUGINS/hi/lib/moved-notice.sh"
export HIGHNESS_STATE="$SANDBOX/state"
unset CLAUDE_CODE_ENTRYPOINT

# A fake claude: `plugin list --json` prints $FAKE_LIST, or fails when it is `fail`.
cat >"$SHIM/claude" <<'EOF'
#!/bin/sh
[ "$1 $2 $3" = "plugin list --json" ] || exit 1
[ "$FAKE_LIST" = fail ] && exit 1
printf '%s' "$FAKE_LIST"
EOF
chmod +x "$SHIM/claude"
list() { # <id>… → a plugin list, each enabled
  local out='' p
  for p in "$@"; do out="$out${out:+,}{\"id\":\"$p@highness\",\"enabled\":true}"; done
  printf '[%s]' "$out"
}
raw() { printf '{"hook_event_name":"SessionStart","source":"startup","session_id":"s-%s","cwd":"/"}' "$RANDOM" | bash "$N" hook hi 2>&1; }
ctx() { raw | jq -r '.hookSpecificOutput.additionalContext // empty'; }

# hi registers it at startup, the only hook hi carries.
assert_eq "hi registers it at startup" 'startup bash "${CLAUDE_PLUGIN_ROOT}/lib/moved-notice.sh" hook hi' \
  "$(jq -r '.hooks.SessionStart[] | "\(.matcher) \(.hooks[].command)"' "$PLUGINS/hi/hooks/hooks.json")"

# unknown (the list failed): nothing said, nothing marked
out=$(FAKE_LIST=fail raw)
assert_eq "unknown: says nothing" "" "$out"
assert_eq "unknown: marks nothing" no "$([ -e "$HIGHNESS_STATE/notices/hi-moved" ] && echo yes || echo no)"

# hi alone: both missing, with their install lines
out=$(FAKE_LIST="$(list hi)" ctx)
assert_contains "names the new hi-space commands" "$out" "/hi-space:worktrees"
assert_contains "names the moved crew commands" "$out" "/hi-crew:setup"
assert_contains "install line for hi-space" "$out" "claude plugin install hi-space@highness"
assert_contains "install line for hi-crew" "$out" "claude plugin install hi-crew@highness"
assert_contains "only on their yes" "$out" "only on their own yes"
assert_eq "a SessionStart answer" SessionStart "$(FAKE_LIST="$(list hi)" HIGHNESS_STATE="$SANDBOX/s2" raw | jq -r .hookSpecificOutput.hookEventName)"

# once per machine
assert_eq "said once: the next session hears nothing" "" "$(FAKE_LIST="$(list hi)" raw)"

# both enabled: nothing to say, and marked
export HIGHNESS_STATE="$SANDBOX/s3"
assert_eq "both enabled: silent" "" "$(FAKE_LIST="$(list hi hi-space hi-crew)" raw)"
assert_eq "both enabled: marked" yes "$([ -e "$HIGHNESS_STATE/notices/hi-moved" ] && echo yes || echo no)"

# only hi-space missing: only its line
export HIGHNESS_STATE="$SANDBOX/s4"
out=$(FAKE_LIST="$(list hi hi-crew)" ctx)
assert_contains "hi-crew enabled: hi-space's line" "$out" "install hi-space@highness"
assert_not_contains "hi-crew enabled: no line for it" "$out" "install hi-crew@highness"

# headless: never
export HIGHNESS_STATE="$SANDBOX/s5"
assert_eq "headless: silent" "" "$(FAKE_LIST="$(list hi)" CLAUDE_CODE_ENTRYPOINT=sdk-cli raw)"

# installed from the cache: the line names that marketplace
export HIGHNESS_STATE="$SANDBOX/s6"
C="$SANDBOX/cfg/plugins/cache/mine/hi/0.1.0"; mkdir -p "$C"; cp -R "$PLUGINS/hi/lib" "$C/lib"
out=$(printf '{"session_id":"x"}' | FAKE_LIST="$(list hi)" bash "$C/lib/moved-notice.sh" hook hi | jq -r .hookSpecificOutput.additionalContext)
assert_contains "the cache's marketplace" "$out" "claude plugin install hi-space@mine"

bash "$N" hook >/dev/null 2>&1; assert_status "no plugin: usage (2)" 2 "$?"
printf '{}' | bash "$N" hook nope >/dev/null 2>&1; assert_status "unknown plugin: 2" 2 "$?"

assert_summary
