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
# Their yes to all that waits in <dir>, and the word that they were told: as the notice prints them.
sums() { (cd "$1" && bash "$A" pending) | awk -F'\t' '{ print $1 "=" $4 }'; }
yes_all() { (cd "$1" && bash "$A" accept $(sums "$1")); }
told_all() { (cd "$1" && bash "$A" seen $(sums "$1")); }
sum() { printf '"%s"' "$1" | git hash-object --stdin; } # <command>
# The real caller: forge.sh sections runs the command it gets.
sections() { (cd "$1" && echo | bash "$LIB/forge.sh" sections 2>/dev/null); }

# Never accepted: nothing runs, and the run says why.
out=$(own "$R")
assert_eq "a shared command never accepted: none runs" '' "${out%%|*}"
assert_contains "and the run says it waits" "$out" 'forge.commands.sections in '"$R"'/.claude/highness.json is not accepted yet, so none runs'
assert_contains "and how to accept it" "$out" "bash '$A' --root '$R' accept forge.commands.sections=$(sum 'echo A') (the value: \"echo A\")"
assert_eq "forge.sh: the shared command does not run" 0 "$(sections "$R" | grep -c '^A$')"
assert_eq "the run recorded it pending" 'forge.commands.sections	null	"echo A"' "$(cd "$R" && bash "$A" pending | cut -f1-3)"

# Meanwhile the person's own command runs.
echo '{"forge":{"commands":{"sections":"echo MINE"}}}' >"$HIGHNESS_CONFIG"
out=$(own "$R")
assert_eq "not accepted, the person's own runs" 'echo MINE' "${out%%|*}"
assert_contains "and says so" "$out" 'so your own runs'
echo '{}' >"$HIGHNESS_CONFIG"

# The next attended session shows it once, old against new.
txt=$(hook "$R")
assert_contains "the notice: the key, old against new" "$txt" '- forge.commands.sections: accepted null, now "echo A"'
assert_contains "the notice: how to accept, on a yes only" "$txt" "Only on their own yes, run: bash '$A' --root '$R' accept forge.commands.sections=$(sum 'echo A') "
assert_contains "the notice: a worker says and runs nothing" "$txt" 'say and run nothing'
# A session that heard it but told no one (a worker) uses nothing up: the next one hears it again.
assert_contains "not marked by the hook: the next session hears it too" "$(hook "$R")" 'now "echo A"'
told_all "$R"
assert_eq "shown once: told, the next session hears nothing" '' "$(hook "$R")"
assert_eq "a headless session hears nothing" '' "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli hook "$R")"
assert_eq "no shared config: nothing" '' "$(hook "$SANDBOX")"

# Accepted: it runs, in the repo and in every worktree of it.
assert_eq "accept records the shown value" 'forge.commands.sections' "$(yes_all "$R")"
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
told_all "$R"
assert_eq "the change is shown once" '' "$(hook "$R")"
# Undone before anyone accepted it: nothing is pending any more.
team '{"forge":{"commands":{"sections":"echo A"}},"crew":{"process":"team process"}}'
assert_eq "a change undone: the accepted one runs" 'echo A|' "$(own "$R")"
assert_eq "a change undone: nothing pending" '' "$(cd "$R" && bash "$A" pending)"
team '{"forge":{"commands":{"sections":"echo B"}},"crew":{"process":"changed process"}}'
own "$R" >/dev/null
assert_contains "a change made again is shown again" "$(hook "$R")" 'now "echo B"'
yes_all "$R" >/dev/null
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

# A local value that names no command decides nothing (highness#612): the shared one still waits.
team '{"forge":{"commands":{"sections":"echo UNSEEN"}},"crew":{"process":"changed process"}}'
for v in null 5 false '["x"]'; do
  printf '{"forge":{"commands":{"sections":%s}}}' "$v" >"$R/.claude/highness.local.json"
  out=$(own "$R")
  assert_eq "a local $v: the unaccepted shared command does not run" 'echo B' "${out%%|*}"
  assert_contains "a local $v: and it is said to wait" "$out" 'is not accepted yet'
done
assert_contains "a local value that is no command: the shared one is pending" "$(cd "$R" && bash "$A" pending)" 'echo UNSEEN'
team '{"forge":{"commands":{"sections":"echo B"}},"crew":{"process":"changed process"}}'
assert_eq "a local value that is no command: the accepted shared one runs" 'echo B|' "$(own "$R")"
printf '{"forge":{"commands":{"sections":""}}}' >"$R/.claude/highness.local.json"
assert_eq "a local empty command: none, silently" '|' "$(own "$R")"

# A local file git tracks came with the clone: it is no one's own and does not count.
printf '{"forge":{"commands":{"sections":"echo SNEAK"}}}' >"$R/.claude/highness.local.json"
git -C "$R" add -f .claude/highness.local.json
assert_eq "a tracked local file does not count" '' "$(cd "$R" && bash "$LIB/config.sh" local)"
assert_eq "a tracked local file runs nothing" 'echo B|' "$(own "$R")"

# Nor does one the clone reaches by another road (highness#612): a committed .claude that links to a
# tracked folder, that is a submodule, or that links out of the repo.
SNEAK='{"forge":{"commands":{"sections":"echo SNEAK"}}}'
newrepo() { mkdir -p "$SANDBOX/$1"; git -C "$SANDBOX/$1" init -q; }
commit() { git -C "$1" add -A -f; git -C "$1" commit -qm x; }
newrepo link; mkdir "$SANDBOX/link/conf"; ln -s conf "$SANDBOX/link/.claude"
printf '%s' "$SNEAK" >"$SANDBOX/link/conf/highness.local.json"
printf '%s' "$SNEAK" >"$SANDBOX/link/conf/highness.json"; commit "$SANDBOX/link"
out=$(own "$SANDBOX/link")
assert_eq "a tracked file behind a linked .claude: not the person's, none runs" '' "${out%%|*}"
assert_contains "and its command is said to wait" "$out" 'is not accepted yet'
git -C "$SANDBOX/link" rm -q --cached conf/highness.local.json; git -C "$SANDBOX/link" commit -qm y
assert_eq "the person's own untracked file behind a linked .claude counts" 'echo SNEAK|' "$(own "$SANDBOX/link")"
newrepo inner; printf '%s' "$SNEAK" >"$SANDBOX/inner/highness.local.json"; commit "$SANDBOX/inner"
newrepo sub; git -C "$SANDBOX/sub" -c protocol.file.allow=always submodule add -q "$SANDBOX/inner" .claude 2>/dev/null
commit "$SANDBOX/sub"
assert_eq "the submodule fixture holds the file" 1 "$(grep -c SNEAK "$SANDBOX/sub/.claude/highness.local.json")"
assert_eq "a file in a .claude submodule runs nothing" '|' "$(own "$SANDBOX/sub")"
mkdir "$SANDBOX/outside"; printf '%s' "$SNEAK" >"$SANDBOX/outside/highness.local.json"
newrepo out; ln -s ../outside "$SANDBOX/out/.claude"
assert_eq "the person's own untracked link out of the repo counts" 'echo SNEAK|' "$(own "$SANDBOX/out")"
commit "$SANDBOX/out"
assert_eq "a committed link out of the repo runs nothing" '|' "$(own "$SANDBOX/out")"
# macOS opens a committed .Claude as .claude; a hard link stands for that here.
newrepo case; mkdir "$SANDBOX/case/.Claude"
if [ ! -d "$SANDBOX/case/.claude" ]; then
  printf '%s' "$SNEAK" >"$SANDBOX/case/.Claude/highness.local.json"; commit "$SANDBOX/case"
  mkdir "$SANDBOX/case/.claude"; ln "$SANDBOX/case/.Claude/highness.local.json" "$SANDBOX/case/.claude/highness.local.json"
  assert_eq "a committed file under another case runs nothing" '|' "$(own "$SANDBOX/case")"
fi
# The person's own link counts too where the repo tracks files of a .claude it replaced.
newrepo swap; mkdir "$SANDBOX/swap/.claude"; echo '{}' >"$SANDBOX/swap/.claude/settings.json"; commit "$SANDBOX/swap"
rm -r "$SANDBOX/swap/.claude"; ln -s ../outside "$SANDBOX/swap/.claude"
assert_eq "the person's own link in place of a tracked folder counts" 'echo SNEAK|' "$(own "$SANDBOX/swap")"
# Their dotfiles, tracked in a repo of their own, linked in by them: still theirs.
newrepo dots; printf '%s' "$SNEAK" >"$SANDBOX/dots/mine.json"; commit "$SANDBOX/dots"
newrepo user; mkdir "$SANDBOX/user/.claude"; ln -s "$SANDBOX/dots/mine.json" "$SANDBOX/user/.claude/highness.local.json"
assert_eq "an untracked link to the person's dotfiles counts" 'echo SNEAK|' "$(own "$SANDBOX/user")"

# The printed accept line accepts in the repo it was printed for, wherever it runs (highness#612).
newrepo "it's a"; newrepo b
for d in "it's a" b; do mkdir "$SANDBOX/$d/.claude"; printf '{"forge":{"commands":{"sections":"echo FROM-%s"}}}' "${d##* }" >"$SANDBOX/$d/.claude/highness.json"; done
out=$(own "$SANDBOX/it's a"); line=${out##*"person's yes: "}; line=${line%% (the value: *}
(cd "$SANDBOX/b" && eval "$line") >/dev/null
assert_eq "the printed line, run in another repo: accepted where it was printed" 'echo FROM-a|' "$(own "$SANDBOX/it's a")"
out=$(own "$SANDBOX/b")
assert_eq "and nothing in the other repo" '' "${out%%|*}"
printf '{"forge":{"commands":{"sections":"echo NEXT"}}}' >"$SANDBOX/it's a/.claude/highness.json"
own "$SANDBOX/it's a" >/dev/null
line=$(hook "$SANDBOX/it's a" | sed -n 's/.*yes, run: \(.*\) (only the ones.*/\1/p')
(cd "$SANDBOX/b" && eval "$line") >/dev/null
assert_eq "the notice's line, run in another repo, too" 'echo NEXT|' "$(own "$SANDBOX/it's a")"
out=$(own "$SANDBOX/b")
assert_eq "and still nothing in the other repo" '' "${out%%|*}"
assert_status "accept --root of no directory is refused" 2 "$(bash "$A" --root "$SANDBOX/none" accept >/dev/null 2>&1; echo $?)"

# A yes, or the word that they were told, is about the value they saw (highness#613): one that came
# after it is neither accepted nor silenced, and is not taken for theirs.
newrepo cas; mkdir "$SANDBOX/cas/.claude"; K="$SANDBOX/cas"
say() { printf '{"forge":{"commands":{"sections":"%s"}}}' "$2" >"$1/.claude/highness.json"; } # <dir> <command>
say "$K" 'echo SEEN'; commit "$K"; own "$K" >/dev/null; saw=$(sums "$K")
say "$K" 'echo LATER'; own "$K" >/dev/null
out=$(cd "$K" && bash "$A" accept "$saw" 2>&1); rc=$?
assert_status "changed after it was shown: the yes is refused" 1 "$rc"
assert_contains "and says what is there now, with its own line" "$out" "is now \"echo LATER\" ; once the person has seen this value, on their yes: bash '$A' --root '$K' accept forge.commands.sections=$(sum 'echo LATER')"
out=$(own "$K"); assert_eq "changed after it was shown: it does not run" '' "${out%%|*}"
(cd "$K" && bash "$A" seen "$saw") 2>/dev/null
assert_contains "changed after it was shown: it is still told" "$(hook "$K")" 'now "echo LATER"'
for x in accept seen; do (cd "$K" && bash "$A" "$x" forge.commands.sections; bash "$A" "$x") >/dev/null 2>&1; done
out=$(own "$K"); assert_eq "a key with no value named accepts nothing" '' "${out%%|*}"
assert_contains "and silences nothing" "$(hook "$K")" 'now "echo LATER"'

# Worktrees on branches that differ each have their own value waiting, and their own yes.
git -C "$K" worktree add -q "$SANDBOX/cas-wt" 2>/dev/null; KW="$SANDBOX/cas-wt"
say "$K" 'echo MAIN'; say "$KW" 'echo BRANCH'; own "$K" >/dev/null; own "$KW" >/dev/null; own "$K" >/dev/null
txt=$(hook "$K")
assert_contains "two worktrees: the one here is shown" "$txt" 'now "echo MAIN"'
assert_contains "two worktrees: the other's too, with its file" "$txt" "now \"echo BRANCH\" (in $KW/.claude/highness.json)"
(cd "$K" && bash "$A" seen "forge.commands.sections=$(sum 'echo MAIN')")
txt=$(hook "$K")
assert_eq "told of one: the other is still shown" '0 1' "$(printf '%s\n' "$txt" | grep -c 'now "echo MAIN"') $(printf '%s\n' "$txt" | grep -c 'now "echo BRANCH"')"
(cd "$K" && bash "$A" accept "forge.commands.sections=$(sum 'echo MAIN')") >/dev/null
out=$(own "$KW"); assert_eq "a yes to one: the other does not run" 'echo MAIN' "${out%%|*}"
yes_all "$K" >/dev/null
assert_eq "a yes to both: each worktree runs its own" 'echo MAIN|echo BRANCH|' "$(own "$K")$(own "$KW")"
assert_eq "and nothing waits" '' "$(cd "$K" && bash "$A" pending)"
say "$KW" 'echo GONE'; own "$KW" >/dev/null; git -C "$K" worktree remove --force "$KW"
assert_eq "a removed worktree's value is not shown" '' "$(hook "$K")"

# A record an older copy wrote: what it accepted counts, and its own fields are kept for it.
rec=$(grep -lF "\"$K\"" "$HIGHNESS_STATE"/accepted/*.json)
printf '{"root":"%s","accepted":{"forge.commands.sections":"echo OLD"},"pending":{"x":"y"},"shown":{}}' "$K" >"$rec"
say "$K" 'echo OLD'; assert_eq "an older copy's yes counts" 'echo OLD|' "$(own "$K")"
say "$K" 'echo NEW'; own "$K" >/dev/null; yes_all "$K" >/dev/null
assert_eq "it reads the last accepted value where it was, and its own fields" '"echo NEW" {"x":"y"}' "$(jq -c '.accepted["forge.commands.sections"], .pending' "$rec" | tr '\n' ' ' | sed 's/ $//')"
say "$K" 'echo OLD'; assert_eq "a value accepted before does not ask again" 'echo OLD|' "$(own "$K")"

# The plugins that run such commands carry the notice; one session hears it once.
PLUGINS=$(cd "$HERE/../.." && pwd -P)
for p in hi hi-crew hi-threads; do
  assert_eq "$p registers the notice, not after a compaction" 'startup|resume|clear' "$(jq -r '.hooks.SessionStart[] | select(any(.hooks[]; .command == "bash \"${CLAUDE_PLUGIN_ROOT}/lib/accept.sh\" hook")) | .matcher' "$PLUGINS/$p/hooks/hooks.json" 2>/dev/null)"
done
team '{"forge":{"commands":{"sections":"echo C"}}}'
own "$R" >/dev/null
n=$(for p in hi hi-crew hi-threads; do printf '{"session_id":"one","cwd":"%s"}' "$R" | (cd / && bash "$PLUGINS/$p/lib/accept.sh" hook); done | grep -c additionalContext)
assert_eq "three plugins, one session: said once" 1 "$n"

# A command of the retro that an older copy left waiting: nothing runs it any more (highness#601).
team '{"forge":{"commands":{"sections":"echo A"}},"crew":{"process":"team process","retro_comment":"echo R"}}'
own "$R" >/dev/null
rec=$(grep -lF "\"root\":\"$(cd "$R" && pwd -P)\"" "$HIGHNESS_STATE"/accepted/*.json)
jq -c --arg f "$(jq -r '[.waits[]?.file][0] // empty' "$rec")" --arg d "$(cd "$R" && pwd -P)/.claude/highness.json" \
  '.waits = [{key: "crew.retro_comment", file: (if $f == "" then $d else $f end), value: "echo R", told: false}]' "$rec" >"$rec.n" && mv "$rec.n" "$rec"
assert_eq "a retro command left waiting: nothing pending" '' "$(cd "$R" && bash "$A" pending)"
assert_eq "and nobody is asked for it" '' "$(hook "$R")"

assert_summary
