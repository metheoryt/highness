#!/usr/bin/env bash
# moved-notice.sh — tells the person, through their session, that highness's skills moved between
# plugins (highness#457): an update reaches people who read no release notes, and a skill that
# moved to a plugin they do not have is simply gone from their sessions.
#
#   moved-notice.sh hook <plugin>    the SessionStart hook of <plugin> (its JSON on stdin)
#
# hi: workspaces moved to hi-space, and setup, account and meet to hi-crew. Said once per
# machine ($state/notices/hi-moved), and only when one of the two is not enabled; when that cannot
# be told (no `claude`, its plugin list failed) nothing is said and nothing marked, so a later
# session tries again. Never in a headless session.
#
# hi-docs, hi-review: retired for one release as skill-less stubs whose skills moved into hi.
# Said in every session until they are uninstalled, with the exact uninstall lines (and hi's
# install line when hi is not enabled); the first stub to claim the session speaks for both.
#
# The install lines name the marketplace this copy was installed from (cache/<marketplace>/…),
# else `highness`.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/hi-lib.sh"

[ "${1:-}" = hook ] && [ $# -eq 2 ] || { echo 'usage: moved-notice.sh hook <plugin>' >&2; exit 2; }
plugin=$2
in=$(cat)
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) exit 0 ;; esac
command -v jq >/dev/null 2>&1 || exit 0
state="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"

market=highness
case "$HERE" in
  */plugins/cache/*/"$plugin"/*) m=${HERE#*/plugins/cache/}; m=${m%%/*}; [ -z "$m" ] || market=$m ;;
esac

# _missing <plugin>…: those of them not enabled, space-separated; exit 2 when it cannot be told.
_missing() {
  local p rc out=''
  for p in "$@"; do
    hi_plugin_enabled "$p"; rc=$?
    case "$rc" in 0) ;; 1) out="$out${out:+ }$p" ;; *) return 2 ;; esac
  done
  printf '%s' "$out"
}

# _say <text>: the hook's answer.
_say() {
  jq -n --arg t "$1" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $t}}'
}

case "$plugin" in
  hi)
    said="$state/notices/hi-moved"
    [ -e "$said" ] && exit 0
    missing=$(_missing hi-space hi-crew) || exit 0
    mkdir -p "$state/notices" 2>/dev/null && : >"$said" 2>/dev/null || exit 0
    [ -n "$missing" ] || exit 0
    lines=''
    for p in $missing; do lines="$lines
  claude plugin install $p@$market"; done
    _say "highness: the hi plugin changed. Workspaces moved to the new hi-space plugin: /hi:worktrees is now /hi-space:worktrees and /hi:repo-setup is /hi-space:repo-setup (with the launcher Orca's worktree hooks call). /hi:setup, /hi:account and /hi:meet moved to hi-crew as /hi-crew:setup, /hi-crew:account and /hi-crew:meet. Not enabled here: $missing. The lines that install them:$lines
- Tell the person this once, in their language, in your first reply, after what they asked for. Run an install line only on their own yes; a new plugin loads at the next session start.
- When you are a worker that another agent started, say and change nothing." ;;
  hi-docs|hi-review)
    # A retired stub: every session until it is uninstalled, once per session however many
    # stubs a person has (the first claims it and speaks for both).
    sid=$(printf '%s' "$in" | jq -r '.session_id // empty' 2>/dev/null)
    hi_claim moved-notice "$sid" || exit 0
    stubs=''
    for p in hi-docs hi-review; do
      [ "$p" = "$plugin" ] && { stubs="$stubs${stubs:+ }$p"; continue; }
      hi_plugin_enabled "$p"; [ $? -eq 0 ] && stubs="$stubs${stubs:+ }$p"
    done
    hi_plugin_enabled hi; hi_rc=$?
    lines=''
    [ "$hi_rc" = 1 ] && lines="
  claude plugin install hi@$market"
    for p in $stubs; do lines="$lines
  claude plugin uninstall $p@$market"; done
    _say "highness: $stubs no longer carry skills: their skills moved into the hi plugin under the same names, /hi:write-doc, /hi:reader-test, /hi:research, /hi:domain-model, /hi:review and /hi:brief (and the hi:reviewer subagent). The lines that finish the move:$lines
- A plugin installed in a project's .claude/settings.json (project scope) is uninstalled from that project with --scope project, and a copy linked into a profile's skills/ dir is removed by deleting that link (never its target); /hi-crew:setup names each such copy.
- Tell the person this once, in their language, in your first reply, after what they asked for. Run a line only on their own yes; the change loads at the next session start.
- When you are a worker that another agent started, say and change nothing." ;;
  *) echo "moved-notice.sh: no notice for [$plugin]" >&2; exit 2 ;;
esac
exit 0
