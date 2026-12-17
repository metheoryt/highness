#!/usr/bin/env bash
# umbrella-notice.sh — tells the person, through their session, that an umbrella they work in stopped
# counting until their own config names it (`umbrellas`, config.sh; highness#393). An update reaches
# people who read no release notes and run neither the pulse nor /hi:setup.
#
#   umbrella-notice.sh hook    the SessionStart hook (its JSON on stdin); prints the hook's answer
#
# Said in an umbrella the person does not name, in its worktrees and in the clones that take its
# file, when that file sets a key that no longer counts. Not said in a plain clone, in a headless
# session, or once the person answered: a yes is `umbrellas`, a no `umbrellas_declined`, both in
# their own file. Unanswered, the next session says it again.
#
# hi, hi-crew and hi-review each register it, since a person may have any of them and each loses
# something; the first to claim the session speaks ($state/umbrella-notice/<session id>).
# The text names the file's keys only by the fixed names below, never by the file's own words: an
# unknown clone must not speak to the agent through it.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"

[ "${1:-}" = hook ] || { echo 'usage: umbrella-notice.sh hook' >&2; exit 2; }
in=$(cat)
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) exit 0 ;; esac
command -v jq >/dev/null 2>&1 || exit 0
cwd=$(printf '%s' "$in" | jq -r '.cwd // empty' 2>/dev/null)
sid=$(printf '%s' "$in" | jq -r '.session_id // empty' 2>/dev/null)
[ -n "$cwd" ] && cd "$cwd" 2>/dev/null || exit 0

how=$(bash "$CONFIG" trusted 2>/dev/null)
[ $? -eq 3 ] || exit 0
file=$(bash "$CONFIG" files 2>/dev/null | head -1)
# The person's own crew.merge, either value, is their answer on merging: then nothing is lost there.
said=1; bash "$CONFIG" has --personal .crew.merge >/dev/null 2>&1 || said=''
lost=$(jq -r --arg said "$said" '. as $f
  | [ (if ($f.authority | type) == "array" then "authority" else empty end),
      (if $said == "" and (try $f.crew.merge catch null) == "on_green" then "crew.merge" else empty end),
      ("forge.commands", "tracker.commands", "review.brief.source", "review.brief.lens"
       | . as $k | select(try ($f | getpath($k | split("."))) catch null)) ]
  | join(", ")' "$file" 2>/dev/null)
[ -n "$lost" ] || exit 0

case "$sid" in
  ''|*[!A-Za-z0-9_-]*) ;;
  *) d="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/umbrella-notice"
     mkdir -p "$d" 2>/dev/null && find "$d" -mindepth 1 -maxdepth 1 -type d -mtime +2 -exec rmdir {} + 2>/dev/null
     mkdir "$d/$sid" 2>/dev/null || [ ! -d "$d/$sid" ] || exit 0 ;;
esac

jq -n --arg how "$how" --arg lost "$lost" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext:
"highness: part of this umbrella'"'"'s team file does not count on this machine until the person says the umbrella is theirs.
\($how)
- Left out until then: \($lost). With no authority list in force, agents fall back to the default rights, often without the right to merge. The rest of the file still applies.
- Tell the person this once, in their language, in your first reply, after what they asked for, and ask whether the umbrella is theirs. Say what a yes grants: the team file of that folder, now and after every later change to it, may run commands on their machine and set what agents may do without asking. Anyone can commit a repos.txt, so for a folder they do not know the answer is no.
- Only on their own yes, add the entry above to their file. On a no, add the same path to \"umbrellas_declined\" there instead. Keep everything else in the file, and create it when it is missing. Either answer ends this notice; with no answer, change nothing.
- When you are a worker that another agent started, say and change nothing: the person hears it in their own session."}}'
