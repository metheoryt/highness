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
#   - its project dir is the workspace of a hi-crew worker: elsewhere a person may be there to ask;
#   - the command names rm: what another hook asks the person about (hi-guard's guard.checks) stays
#     theirs, as does any other dialog.
# Otherwise, and on any error of its own, it prints nothing and the dialog comes as before.
#
# Measured on Claude Code 2.1.358 (2026-12-27): it fires for that check in bypassPermissions, headless
# and interactive; the payload names no reason; scratchpad_dir is there in an interactive session. The
# deny counts once every PermissionRequest hook has ended; Orca's own (Orca 1.4.324) held it up for no
# more than the few seconds the probe could tell apart.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/ws.sh"   # WS_PATH: a record's `workspace` as a path, either form it is recorded in

# is_worker <dir>: a hi-crew record names it as its workspace, whoever started the worker.
is_worker() {
  bash "$HERE/crew.sh" list --last 2>/dev/null \
    | jq -n -e --arg p "$1" 'any(inputs; ('"$WS_PATH"') == $p)' >/dev/null 2>&1
}

hook() {
  local in pd dir
  command -v jq >/dev/null 2>&1 || return 0
  in=$(cat 2>/dev/null) || return 0
  printf '%s' "$in" | jq -e '.tool_name == "Bash" and .permission_mode == "bypassPermissions"
    and (.tool_input.command | strings | test("(^|[^A-Za-z0-9_.-])rm([^A-Za-z0-9_.=-]|$)"))' >/dev/null 2>&1 || return 0
  pd=${CLAUDE_PROJECT_DIR:-}
  [ -n "$pd" ] || pd=$(printf '%s' "$in" | jq -r '.cwd // empty' 2>/dev/null)
  [ -n "$pd" ] && pd=$(cd "$pd" 2>/dev/null && pwd -P) || return 0
  is_worker "$pd" || return 0
  dir=$(printf '%s' "$in" | jq -r '.scratchpad_dir // empty | strings' 2>/dev/null)
  # The path goes into a command the agent copies: only a plain one.
  case "$dir" in /*) ;; *) dir='' ;; esac
  case "$dir" in *[!A-Za-z0-9_./@+-]*) dir='' ;; esac
  [ -n "$dir" ] || dir='${TMPDIR:-/tmp}'
  jq -cn --arg d "$dir" '{hookSpecificOutput: {hookEventName: "PermissionRequest", decision: {behavior: "deny", message: (
    "hi-crew: Claude Code held this command: it cannot tell what its rm would remove, and nobody is at this session to approve it. None of the command ran. "
    + "For an empty folder remove nothing, take a fresh one: d=$(mktemp -d \"" + $d + "/x.XXXXXX\"). It needs no clean-up. "
    + "To remove something you made yourself, name it so that it cannot come out as another path: its full literal path, or \"${d:?}\"/name in place of $d/name; no cd before a wildcard, no rm inside sh -c. Claude Code checks that too. An rm that is only text of a file you write: use the Write or Edit tool. "
    + "Never reach a home, system or workspace folder in another way: leave it, and say in your report what you wanted removed and why.")}}}' 2>/dev/null
  return 0
}

case "${1:-}" in
  hook) hook ;;
  *) echo 'usage: held-rm.sh hook   (PermissionRequest hook JSON on stdin)' >&2 ;;
esac
exit 0
