#!/usr/bin/env bash
# tab-title.sh — name this session after the work in it; its Orca tab shows the same name.
#
#   tab-title.sh set <title>   the name this session is to have
#   tab-title.sh context       the SessionStart hook (hooks/hooks.json): print the naming rule
#                              into the session's context, only when the session runs in Orca
#   tab-title.sh given <session> <name>  a session is being started under <name> (`claude --name`) by
#                              highness, so the name is ours to replace, not the person's
#   tab-title.sh hook          the UserPromptSubmit hook (its JSON on stdin): give Claude Code the name
#
# Claude Code names a session once, after what was typed first, and never again, so a session opened
# with a skill keeps that skill's name ("pulse") in the history whatever it goes on to do. The agent
# knows what the work is; this lets it say so.
#
# The name has one home, the session's title. Orca shows it on a terminal tab by itself, a /rename
# too (measured 2026-12-28, Orca 1.4.324, Claude Code 2.1.358), so a terminal tab is never renamed
# here: a name set on the tab, by `terminal create --title` too, would cover the session's from then on. Claude Code takes a title from
# a UserPromptSubmit hook and not from PostToolUse or Stop (same day), so `set` only records the name
# and the person's next message applies it. A chat tab was not measured: `set` renames it too.
#
# A name the person gave (/rename, `claude -n`) is never replaced. Ours are known by what `hook`
# recorded; the "… (Branch)" Claude Code gives a fork is nobody's choice and is replaced.
#
# State: ${HIGHNESS_STATE:-${XDG_STATE_HOME:-~/.local/state}/highness}/session-title/: <session>.want
# the name asked for, <session>.given the one last applied. Files older than 90 days go.
#
# Never fails the session: `set` prints one line to stderr and exits 0 when there is nothing to name,
# `context` and `hook` print nothing. HI_ORCA overrides the binary (tests stub it).
set -u
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *UTF-8*|*utf8*|*UTF8*|*utf-8*) ;; *) if [ "$(uname -s 2>/dev/null)" = Darwin ]; then export LC_ALL=en_US.UTF-8; else export LC_ALL=C.UTF-8; fi ;; esac
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
MAX=60
DIR="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/session-title"

in_orca() { [ -n "${ORCA_TERMINAL_HANDLE:-}" ] || [ -n "${ORCA_WORKTREE_ID:-}" ]; }

# An id names files here, so it is letters, digits, - and _ only.
valid_id() { case "$1" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac; }

cmd_set() {
  local title="$*" o out
  title=$(printf '%s' "$title" | tr '\n\t' '  ' | sed 's/^ *//; s/ *$//')
  [ -n "$title" ] || { echo 'tab-title: usage: set <title>' >&2; return 2; }
  # Characters, not bytes (GNU cut -c counts bytes and would split a Cyrillic letter).
  if [ "${#title}" -gt "$MAX" ]; then title="${title:0:$((MAX - 1))}…"; fi
  local sid=${CLAUDE_CODE_SESSION_ID:-}
  valid_id "$sid" || { echo 'tab-title: not a Claude Code session; nothing named' >&2; return 0; }
  { mkdir -p "$DIR" && printf '%s\n' "$title" >"$DIR/$sid.want"; } 2>/dev/null \
    || { echo "tab-title: cannot write $DIR; nothing named" >&2; return 0; }
  find "$DIR" -type f -mtime +90 -exec rm -f {} + 2>/dev/null
  if [ -z "${ORCA_TERMINAL_HANDLE:-}" ] && [ -n "${ORCA_WORKTREE_ID:-}" ]; then
    if o=$(bash "$HERE/orca.sh" resolve 2>/dev/null); then
      out=$("$o" chat rename --name "$title" --json 2>&1) \
        || echo "tab-title: Orca refused to rename the chat tab: ${out:0:300}" >&2
    fi
  fi
  printf 'tab-title: %s\n' "$title"
}

cmd_given() {
  valid_id "${1:-}" && [ -n "${2:-}" ] || { echo 'tab-title: usage: given <session> <name>' >&2; return 2; }
  { mkdir -p "$DIR" && printf '%s\n' "$2" >"$DIR/$1.given"; } 2>/dev/null || :
}

# The payload's session_title is the custom title only: absent while the session has just the name
# Claude Code made up.
cmd_hook() {
  local in sid now want
  in=$(cat)
  sid=$(printf '%s' "$in" | jq -r '.session_id // ""' 2>/dev/null) || return 0
  valid_id "$sid" && [ -f "$DIR/$sid.want" ] || return 0
  want=$(cat "$DIR/$sid.want" 2>/dev/null); [ -n "$want" ] || return 0
  now=$(printf '%s' "$in" | jq -r '.session_title // ""' 2>/dev/null) || return 0
  [ "$now" != "$want" ] || return 0
  case "$now" in
    ''|*' (Branch)') ;;
    *) [ "$now" = "$(cat "$DIR/$sid.given" 2>/dev/null)" ] || return 0 ;;
  esac
  printf '%s\n' "$want" 2>/dev/null >"$DIR/$sid.given" || return 0
  jq -nc --arg t "$want" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", sessionTitle: $t}}'
}

cmd_context() {
  in_orca || return 0
  local root; root=$(cd "$HERE/.." && pwd -P)
  cat <<EOF
Name this session after the work in it, so the person can tell it from the others in the session history and on its tab:
bash "$root/lib/tab-title.sh" set "<title>"
- When: once the task is clear (usually the first real request), and again when the work moves to a different subject. Not every turn; not for a side question.
- What: "<project>: <the subject>" in 2-7 words, in the user's language — a ticket key with its short title, the thing being built or fixed. Never the skill or command that opened the session ("pulse", "where"), nor a bare "status" or "coordination": after /hi-crew:pulse picks a task, the session is named after that task.
- It prints one line; the name shows from the person's next message on, and a name they gave themselves stays. A warning on stderr needs no action and no mention.
EOF
}

case "${1:-}" in
  set) shift; cmd_set "$@" ;;
  context) cmd_context ;;
  given) shift; cmd_given "$@" ;;
  hook) cmd_hook ;;
  *) echo 'usage: tab-title.sh set <title> | context | given <session> <name> | hook' >&2; exit 2 ;;
esac
