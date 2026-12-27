#!/usr/bin/env bash
# held-rm.sh — a worker whose removal Claude Code holds gets its answer at once, with what to do
# instead, and not after the two minutes the dialog waits for a person (highness#698).
#
#   held-rm.sh hook     PermissionRequest hook (matcher Bash), its JSON on stdin; always exit 0
#
# Claude Code checks every rm itself and asks a person, bypassPermissions or not, when the target
# may be more than meant: a variable that may be empty, a wildcard after a cd, an rm inside sh -c.
# Nobody watches a worker, so the call hung for 120 s and was then refused: 20 times in the 14 days
# to 2026-12-27, all 20 in workers, mostly to empty a scratch folder.
#
# This hook judges no command. Claude Code fires PermissionRequest only when it is about to ask, so
# a removal that goes through never gets here, and the only answer given is a deny. It answers when
#   - the session runs in bypassPermissions: in any other mode a dialog is about more than its check;
#   - it is a worker's session: its first turn is Orca's brief (`worker` in typed.jq), so a ticket
#     closed since makes no difference, and a person's own session in that workspace keeps its dialog;
#   - the command runs rm: any other dialog is not about it. The payload does not say why it is asked,
#     so for a command that also holds what another hook asks a person about (hi-guard's guard.checks),
#     the text says to run that part alone; then it is asked.
# Otherwise, and on any error of its own, it prints nothing and the dialog comes as before.
#
# Measured on Claude Code 2.1.358 (2026-12-27): it fires for that check in bypassPermissions, headless
# and interactive; the payload names no reason; scratchpad_dir is there in an interactive session. The
# deny counts once every PermissionRequest hook has ended; Orca's own (Orca 1.4.324) held it up for no
# more than the few seconds the probe could tell apart.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# rm as a command: at the start of one (a separator, a quote, `/bin/`, a backslash before it) or after
# a word that runs its arguments. Not `git rm`, `docker volume rm` or `--rm`.
RM_RE='(^|[;&|(){}`"\x27\n/\\]|(^|[^A-Za-z0-9_.-])(xargs( +-[^ ]+)*|do|then|else|exec|command|env|time|nohup))[ \t]*rm([ \t\n;&|)"\x27]|$)'

# is_worker <transcript>: its first turn is Orca's brief to a worker.
is_worker() {
  [ -f "$1" ] || return 1
  sed -n 1,80p "$1" | jq -nRe -L "$HERE" 'include "typed"; [inputs | fromjson? | objects | select(.type == "user" and .isMeta != true)
    | .message.content | body | clean | select(. != "")][0] // "" | worker' >/dev/null 2>&1
}

hook() {
  local in dir
  command -v jq >/dev/null 2>&1 || return 0
  in=$(cat 2>/dev/null) || return 0
  printf '%s' "$in" | jq -e --arg re "$RM_RE" '.tool_name == "Bash" and .permission_mode == "bypassPermissions"
    and (.tool_input.command | strings | test($re))' >/dev/null 2>&1 || return 0
  is_worker "$(printf '%s' "$in" | jq -r '.transcript_path // empty | strings' 2>/dev/null)" || return 0
  dir=$(printf '%s' "$in" | jq -r '.scratchpad_dir // empty | strings' 2>/dev/null)
  # The path goes into a command the agent copies: only a plain one.
  case "$dir" in /*) ;; *) dir='' ;; esac
  case "$dir" in *[!A-Za-z0-9_./@+-]*) dir='' ;; esac
  [ -n "$dir" ] || dir='${TMPDIR:-/tmp}'
  jq -cn --arg d "$dir" '{hookSpecificOutput: {hookEventName: "PermissionRequest", decision: {behavior: "deny", message: (
    "hi-crew: Claude Code held this command: it cannot tell what its rm would remove, and nobody is at this session to approve it. None of the command ran. "
    + "For an empty folder remove nothing, take a fresh one: d=$(mktemp -d \"" + $d + "/x.XXXXXX\"); echo \"$d\". It needs no clean-up. A variable is gone in the next Bash call: there, write the path it printed. "
    + "To remove something you made yourself, name it so that it cannot come out as another path: its full literal path, or \"${d:?}\"/name in place of $d/name; no cd before a wildcard, no rm inside sh -c. Claude Code checks that too. An rm that is only text of a file you write: use the Write or Edit tool. "
    + "If another part of the command needs a person, run that part alone, without the rm: then they are asked. "
    + "Never reach a home, system or workspace folder in another way: leave it, and say in your report what you wanted removed and why.")}}}' 2>/dev/null
  return 0
}

case "${1:-}" in
  hook) hook ;;
  *) echo 'usage: held-rm.sh hook   (PermissionRequest hook JSON on stdin)' >&2 ;;
esac
exit 0
