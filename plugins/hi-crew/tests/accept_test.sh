#!/usr/bin/env bash
# lib/accept.sh and lib/own-command.sh (highness#437): a command a repo's shared config names runs
# once the person has accepted that value; meanwhile the last accepted one, else their own, else
# none; a change is shown once, old against new, in the next attended session; the local file wins
# and never asks; other keys never ask.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
LIB=$(cd "$HERE/../lib" && pwd -P)
A="$LIB/accept.sh"
export HIGHNESS_CONFIG="$SANDBOX/user.json" HIGHNESS_STATE="$SANDBOX/state"
unset CLAUDE_CODE_ENTRYPOINT
command -v jq >/dev/null || { skip 'no jq'; assert_summary; exit 0; }
echo '{}' >"$HIGHNESS_CONFIG"

R="$SANDBOX/repo"; mkdir -p "$R/.claude"; git -C "$R" init -q
team() { printf '%s' "$1" >"$R/.claude/highness.json"; }
team '{"forge":{"commands":{"sections":"echo A"}},"crew":{"process":"team process"}}'
git -C "$R" add .claude/highness.json; git -C "$R" commit -qm init
git -C "$R" worktree add -q "$SANDBOX/wt" 2>/dev/null

# own <dir>: what own_template sections answers there, then its stderr after a |.
own() {
  local o e
  e=$(mktemp "$SANDBOX/e.XXXXXX")
  o=$(cd "$1" && CONFIG="$LIB/config.sh" OWN_MAP=forge && . "$LIB/own-command.sh" && own_template sections 2>"$e")
  printf '%s|%s' "$o" "$(cat "$e")"; rm -f "$e"
}
hook() { # <dir> [<session>]: the notice's text
  printf '{"session_id":"%s","cwd":"%s"}' "${2:-$(mktemp -u s-XXXXXXXX)}" "$1" \
    | (cd / && bash "$A" hook) | jq -r '.hookSpecificOutput.additionalContext // empty'
}
# The real caller: forge.sh sections runs the command it gets.
sections() { (cd "$1" && echo | bash "$LIB/forge.sh" sections 2>/dev/null); }

# Never accepted: nothing runs, and the run says why.
out=$(own "$R")
assert_eq "a shared command never accepted: none runs" '' "${out%%|*}"
assert_contains "and the run says it waits" "$out" 'forge.commands.sections in '"$R"'/.claude/highness.json is not accepted yet, so none runs'
assert_contains "and how to accept it" "$out" "bash $A accept forge.commands.sections"
assert_eq "forge.sh: the shared command does not run" 0 "$(sections "$R" | grep -c '^A$')"
assert_eq "the run recorded it pending" 'forge.commands.sections	null	"echo A"' "$(cd "$R" && bash "$A" pending)"

# Meanwhile the person's own command runs.
echo '{"forge":{"commands":{"sections":"echo MINE"}}}' >"$HIGHNESS_CONFIG"
out=$(own "$R")
assert_eq "not accepted, the person's own runs" 'echo MINE' "${out%%|*}"
assert_contains "and says so" "$out" 'so your own runs'
echo '{}' >"$HIGHNESS_CONFIG"

# The next attended session shows it once, old against new.
txt=$(hook "$R")
assert_contains "the notice: the key, old against new" "$txt" '- forge.commands.sections: accepted null, now "echo A"'
assert_contains "the notice: how to accept, on a yes only" "$txt" "Only on their own yes, run: bash $A accept"
assert_contains "the notice: a worker says and runs nothing" "$txt" 'say and run nothing'
# A session that heard it but told no one (a worker) uses nothing up: the next one hears it again.
assert_contains "not marked by the hook: the next session hears it too" "$(hook "$R")" 'now "echo A"'
(cd "$R" && bash "$A" seen)
assert_eq "shown once: told, the next session hears nothing" '' "$(hook "$R")"
assert_eq "a headless session hears nothing" '' "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli hook "$R")"
assert_eq "no shared config: nothing" '' "$(hook "$SANDBOX")"

# Accepted: it runs, in the repo and in every worktree of it.
assert_eq "accept records the shown value" 'forge.commands.sections' "$(cd "$R" && bash "$A" accept)"
out=$(own "$R")
assert_eq "accepted: the shared command runs" 'echo A|' "$out"
assert_eq "forge.sh: the accepted command runs" 'A' "$(sections "$R")"
assert_eq "a worktree shares the acceptance" 'echo A|' "$(own "$SANDBOX/wt")"
assert_eq "nothing pending" '' "$(cd "$R" && bash "$A" pending)"

# Changed: the last accepted value runs meanwhile, and the change is shown once.
team '{"forge":{"commands":{"sections":"echo B"}},"crew":{"process":"team process"}}'
out=$(own "$R")
assert_eq "changed: the last accepted one runs" 'echo A' "${out%%|*}"
assert_contains "and says so" "$out" 'so the last accepted one runs'
assert_eq "forge.sh: the last accepted command runs" 'A' "$(sections "$R")"
txt=$(hook "$R")
assert_contains "the change, old against new" "$txt" '- forge.commands.sections: accepted "echo A", now "echo B"'
(cd "$R" && bash "$A" seen)
assert_eq "the change is shown once" '' "$(hook "$R")"
# Undone before anyone accepted it: nothing is pending any more.
team '{"forge":{"commands":{"sections":"echo A"}},"crew":{"process":"team process"}}'
assert_eq "a change undone: the accepted one runs" 'echo A|' "$(own "$R")"
assert_eq "a change undone: nothing pending" '' "$(cd "$R" && bash "$A" pending)"
team '{"forge":{"commands":{"sections":"echo B"}},"crew":{"process":"changed process"}}'
own "$R" >/dev/null
assert_contains "a change made again is shown again" "$(hook "$R")" 'now "echo B"'
(cd "$R" && bash "$A" accept forge.commands.sections) >/dev/null
assert_eq "accepted again: the new one runs" 'echo B|' "$(own "$R")"

# Other keys never ask.
assert_eq "process text is read as it stands" 'changed process' "$(cd "$R" && bash "$LIB/config.sh" get .crew.process)"
assert_eq "and is never pending" '' "$(cd "$R" && bash "$A" pending)"

# The local file is the person's own: it wins and never asks.
printf '{"forge":{"commands":{"sections":"echo LOCAL"}}}' >"$R/.claude/highness.local.json"
assert_eq "the local file wins, silently" 'echo LOCAL|' "$(own "$R")"
assert_eq "the local file: nothing pending" '' "$(cd "$R" && bash "$A" pending)"
assert_eq "the main checkout's local file counts in a worktree" 'echo LOCAL|' "$(own "$SANDBOX/wt")"
assert_eq "config.sh local names it" "$R/.claude/highness.local.json" "$(cd "$R" && bash "$LIB/config.sh" local)"
assert_eq "a key the local file lacks: the shared one" 'changed process' "$(cd "$R" && bash "$LIB/config.sh" get .crew.process)"
printf '{"crew":{"process":"local process"}}' >"$R/.claude/highness.local.json"
assert_eq "the local file over the shared one for any key" 'local process' "$(cd "$R" && bash "$LIB/config.sh" get .crew.process)"
assert_eq "--user never reads the local file" '' "$(cd "$R" && bash "$LIB/config.sh" get --user .crew.process)"
printf '{"forge":{"commands":{"sections":"echo WT"}}}' >"$SANDBOX/wt/.claude/highness.local.json"
assert_eq "a worktree's own local file first" 'echo WT|' "$(own "$SANDBOX/wt")"
rm -f "$SANDBOX/wt/.claude/highness.local.json"

# A local file git tracks came with the clone: it is no one's own and does not count.
printf '{"forge":{"commands":{"sections":"echo SNEAK"}}}' >"$R/.claude/highness.local.json"
git -C "$R" add -f .claude/highness.local.json
assert_eq "a tracked local file does not count" '' "$(cd "$R" && bash "$LIB/config.sh" local)"
assert_eq "a tracked local file runs nothing" 'echo B|' "$(own "$R")"

# The plugins that run such commands carry the notice; one session hears it once.
PLUGINS=$(cd "$HERE/../.." && pwd -P)
for p in hi hi-crew hi-threads; do
  assert_eq "$p registers the notice, not after a compaction" 'startup|resume|clear' "$(jq -r '.hooks.SessionStart[] | select(any(.hooks[]; .command == "bash \"${CLAUDE_PLUGIN_ROOT}/lib/accept.sh\" hook")) | .matcher' "$PLUGINS/$p/hooks/hooks.json" 2>/dev/null)"
done
team '{"forge":{"commands":{"sections":"echo C"}}}'
own "$R" >/dev/null
n=$(for p in hi hi-crew hi-threads; do printf '{"session_id":"one","cwd":"%s"}' "$R" | (cd / && bash "$PLUGINS/$p/lib/accept.sh" hook); done | grep -c additionalContext)
assert_eq "three plugins, one session: said once" 1 "$n"

assert_summary
