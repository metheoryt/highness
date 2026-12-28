#!/usr/bin/env bash
# lib/tab-title.sh — naming this session, and the SessionStart rule that asks for it.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
PLUGIN=$(cd "$HERE/.." && pwd -P)
T="$PLUGIN/lib/tab-title.sh"

# A stub Orca: logs each call's arguments, one per line, then a blank line; a call named in $STUB_FAIL exits 1.
STUB="$SANDBOX/orca"; LOG="$SANDBOX/orca.log"
cat >"$STUB" <<'EOF'
#!/usr/bin/env bash
for a in "$@"; do printf '%s\n' "$a"; done >>"$ORCA_LOG"; echo >>"$ORCA_LOG"
case "$1 $2" in
  "${STUB_FAIL:-none}") echo '{"ok":false,"error":"nope"}'; exit 1 ;;
  *) echo '{"ok":true}' ;;
esac
EOF
chmod +x "$STUB"
run() { : >"$LOG"; env -u ORCA_TERMINAL_HANDLE -u ORCA_WORKTREE_ID CLAUDE_CODE_SESSION_ID=s1 HIGHNESS_STATE="$SANDBOX/state" HI_ORCA="$STUB" ORCA_LOG="$LOG" "$@"; }

D="$SANDBOX/state/session-title"
# hook <session> [<its custom title>]: the name the hook gives, empty when it says nothing.
hook() {
  jq -nc --arg s "$1" --arg t "${2:-}" '{session_id: $s, prompt: "x"} + (if $t == "" then {} else {session_title: $t} end)' \
    | run bash "$T" hook | jq -r '.hookSpecificOutput | select(.hookEventName == "UserPromptSubmit") | .sessionTitle'
}

# --- a terminal tab: the name is the session's, Orca shows it by itself --------------------------
out=$(run ORCA_TERMINAL_HANDLE=term_me bash "$T" set "PAY-12: refund flow" 2>&1); rc=$?
assert_status "terminal: exit 0" 0 "$rc"
assert_eq "terminal: reports the title" "tab-title: PAY-12: refund flow" "$out"
assert_eq "terminal: Orca is not called" "" "$(cat "$LOG")"

# --- the hook gives the name, and keeps it current ------------------------------------------------
assert_eq "hook: another session has no name to give" "" "$(hook s2)"
assert_eq "hook: a session with no custom title gets the name" "PAY-12: refund flow" "$(hook s1)"
assert_eq "hook: said once" "" "$(hook s1 "PAY-12: refund flow")"
run bash "$T" set "PAY-13: receipts" >/dev/null 2>&1
assert_eq "hook: a new subject replaces our own name" "PAY-13: receipts" "$(hook s1 "PAY-12: refund flow")"
run bash "$T" set "PAY-14: taxes" >/dev/null 2>&1
assert_eq "hook: the person's own name stays" "" "$(hook s1 "my name")"
assert_eq "hook: and stays on the next message" "" "$(hook s1 "my name")"
assert_eq "hook: a fork's made-up name is replaced" "PAY-14: taxes" "$(hook s1 "go on (Branch)")"
run bash "$T" given s1 "refund spike" >/dev/null 2>&1
assert_eq "hook: a name highness started the session under is replaced" "PAY-14: taxes" "$(hook s1 "refund spike")"
assert_eq "hook: a bad payload is silence" "" "$(printf 'nope' | run bash "$T" hook 2>&1)"
assert_eq "hook: an id that is a path is refused" "" "$(hook ../session-title/s1)"

# --- a chat tab: no terminal handle, so `chat rename` on the chat it runs in --------------------
out=$(run ORCA_WORKTREE_ID=wt bash "$T" set "Доступ отчиму" 2>&1); rc=$?
assert_status "chat: exit 0" 0 "$rc"
assert_eq "chat: chat rename, no session id" "$(printf 'chat\nrename\n--name\nДоступ отчиму\n--json')" \
  "$(sed '/^$/d' "$LOG")"

# --- cleaned and capped -----------------------------------------------------------------------
long=$(printf 'я%.0s' $(seq 1 80))
run ORCA_TERMINAL_HANDLE=term_me bash "$T" set "  two
lines  " >/dev/null 2>&1
assert_eq "set: newlines folded, ends trimmed" "two lines" "$(cat "$D/s1.want")"
run ORCA_TERMINAL_HANDLE=term_me bash "$T" set "$long" >/dev/null 2>&1
capped=$(cat "$D/s1.want")
assert_eq "set: capped at 60 characters, Cyrillic intact" "$(printf 'я%.0s' $(seq 1 59))…" "$capped"

# --- never fails the session ------------------------------------------------------------------
err=$(run CLAUDE_CODE_SESSION_ID= bash "$T" set "x" 2>&1 >/dev/null); rc=$?
assert_status "no session: exit 0" 0 "$rc"
assert_contains "no session: says nothing was named" "$err" "not a Claude Code session"
err=$(run ORCA_WORKTREE_ID=wt STUB_FAIL="chat rename" bash "$T" set "x" 2>&1 >/dev/null); rc=$?
assert_status "Orca refuses: exit 0" 0 "$rc"
assert_contains "Orca refuses: says so" "$err" "Orca refused to rename the chat tab"
run ORCA_TERMINAL_HANDLE=term_me bash "$T" set "" >/dev/null 2>&1; assert_status "set: empty title is usage (2)" 2 "$?"
bash "$T" >/dev/null 2>&1; assert_status "no subcommand is usage (2)" 2 "$?"

# --- context: the rule reaches Orca sessions only, with a runnable path -------------------------
out=$(run bash "$T" context 2>&1)
assert_eq "context outside Orca: silent" "" "$out"
out=$(run ORCA_TERMINAL_HANDLE=term_me bash "$T" context 2>&1)
assert_contains "context: names the command with this plugin's path" "$out" "bash \"$PLUGIN/lib/tab-title.sh\" set"
assert_contains "context: never the skill's name" "$out" "Never the skill or command"
out=$(run ORCA_WORKTREE_ID=wt bash "$T" context 2>&1)
assert_contains "context in a chat tab: the rule too" "$out" "Name this session after the work"

# --- wiring: hooks.json and the launcher --------------------------------------------------------
H="$PLUGIN/hooks/hooks.json"
assert_eq "hooks.json: context on start, resume, clear, compact" "startup|resume|clear|compact" \
  "$(jq -r '.hooks.SessionStart[1].matcher' "$H")"
assert_eq "hooks.json: runs tab-title.sh context" 'bash "${CLAUDE_PLUGIN_ROOT}/lib/tab-title.sh" context' \
  "$(jq -r '.hooks.SessionStart[1].hooks[0].command' "$H")"
assert_eq "hooks.json: tab-title.sh hook on each message" 1 \
  "$(jq '[.hooks.UserPromptSubmit[].hooks[].command | select(contains("tab-title.sh\" hook"))] | length' "$H")"
out=$(run ORCA_TERMINAL_HANDLE=term_me bash "$PLUGIN/bin/highness" tab-title "via launcher" 2>&1)
assert_eq "highness tab-title: runs set" "tab-title: via launcher" "$out"

sandbox_cleanup
assert_summary
