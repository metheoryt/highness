# _channel.sh — the shared start of the channel*_test.sh files: a chat that is a fake command over a
# file, a fake `claude` that records what it was given, a fake Orca that records what it sends.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
L="$HERE/../lib"; CH="$L/channel.sh"; C="$L/crew.sh"; R="$L/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/config.json" XDG_CONFIG_HOME="$T/xdg" HI_WT_SH="$T/no-wt.sh"
export HI_CHANNEL_FOREGROUND=1 HI_ACCOUNT="$T/account" ORCA_CLI_COMMAND="$T/bin/orca"
unset CLAUDE_CONFIG_DIR HI_THREADS_INNER HIGHNESS_NOW ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
mkdir -p "$T/bin" "$T/calls" "$T/account" "$T/cwd"; cd "$T/cwd" || exit 1
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# The chat: $T/chat holds the items; it answers those at or after the time asked for, and notes it.
# $T/chat.down: it fails, having printed a message first.
cat >"$T/bin/chat" <<'X'
#!/usr/bin/env bash
echo "$1" >>"$T/asked"
[ ! -f "$T/chat.hang" ] || { sleep 300; : >"$T/chat.gave-up"; }
if [ -f "$T/chat.down" ]; then cat "$T/chat"; echo 'cannot log in' >&2; exit 3; fi
jq -c --arg s "$1" 'select(.time >= $s)' "$T/chat"
X
# The model: per message one finding, "said <id's text's last word>", so no text of a message is in
# it. $T/model.down: a usage limit. $T/model.reply: that reply instead.
cat >"$T/bin/claude" <<'X'
#!/usr/bin/env bash
n=$(ls "$T/calls" | grep -c 'in$')
cat >"$T/calls/$n.in"; printf '%s\n' "$*" >"$T/calls/$n.args"; printf '%s\n' "${CLAUDE_CONFIG_DIR:-}" >"$T/calls/$n.dir"
if [ -f "$T/model.down" ]; then echo '{"type":"result","is_error":true,"result":"usage limit reached"}'; exit 1; fi
if [ -f "$T/model.reply" ]; then jq -Rsc '{type: "result", is_error: false, result: .}' "$T/model.reply"; exit 0; fi
sed '1,/^MESSAGES:/d' "$T/calls/$n.in" | jq -sc '{findings: map({text: "summary of a message by \(.author)", group: "you", messages: [.n]})}' \
  | jq -Rsc '{type: "result", is_error: false, result: "Here it is:\n\(.)"}'
X
cat >"$T/bin/orca" <<'X'
#!/usr/bin/env bash
case "$2" in
  run-current) [ ! -f "$T/nobody" ] || { echo '{"ok":false}'; exit 1; }
    for a in "$@"; do case "$a" in term_*) echo "{\"ok\":true,\"result\":{\"runId\":\"run_${a#term_}\"}}" ;; esac; done ;;
  send) printf '%s\n' "$*" >>"$T/sent"; echo '{"ok":true}' ;;
  *) echo '{"ok":true,"result":{}}' ;;
esac
X
chmod +x "$T/bin/"*; export T PATH="$T/bin:$PATH"

NOW=$(jq -n '"2026-03-02T12:00:00Z" | fromdateiso8601')
at() { export HI_NOW=$((NOW + $1 * 60)); }     # minutes from noon
say() { # <id> <minutes from noon> <author> <text> [mention]
  jq -nc --arg id "$1" --argjson t "$((NOW + $2 * 60))" --arg a "$3" --arg x "$4" --argjson m "${5:-false}" \
    '{id: $id, time: ($t | todate), chat: "team", author: $a, text: $x, url: "https://chat.example/\($id)", mention: $m}' >>"$T/chat"
}
calls() { ls "$T/calls" | grep -c 'in$'; }
sent() { [ -f "$T/sent" ] && grep -c 'subject channel' "$T/sent" || echo 0; }
events() { bash "$C" events; }
section() { bash "$CH" section; }
of() { jq -rs "$1"; }
reads() { jq -nc --arg r "$1" '{channels: {chat: {command: "chat {{SINCE}}", reads: $r}}}' >"$HIGHNESS_CONFIG"; }
fresh() { rm -rf "$HIGHNESS_STATE" "$T/chat" "$T/chat".* "$T/calls" "$T/sent" "$T/asked" "$T/model".* "$T/nobody"; mkdir -p "$T/calls" "$HIGHNESS_STATE/crew/handles"; : >"$T/chat"
  echo term_w1 >"$HIGHNESS_STATE/crew/handles/run_w1"; at 0; reads all; }
