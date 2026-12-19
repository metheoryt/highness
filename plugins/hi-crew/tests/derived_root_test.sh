#!/usr/bin/env bash
# A ticket whose facts carry no `root` is read at the root derived from the cwd, which may be any
# clone (highness#419). Its commands (crew.pr_state, crew.retro_comment, forge.commands.pr_view)
# come only from a file that counts (lib/own-command.sh): the person's own, a named umbrella's, or
# the ticket's recorded root; never the derived clone's own, and the line says it was left out.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
R="$HERE/../lib/retro.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" \
  HI_RETRO_CONFIG_DIRS="$T/none" HI_WT_SH="$T/no-wt.sh"
unset CLAUDE_CONFIG_DIR
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
ran() { if [ -e "$2" ]; then ok "$1"; else no "$1: $2 was not created"; fi; }
not_ran() { if [ -e "$2" ]; then no "$1: $2 was created"; else ok "$1"; fi; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# An orca that answers nothing: the watch reads no Run, no inbox, no worker.
mkdir -p "$T/bin"
printf '#!/bin/sh\necho '"'"'{"ok":false}'"'"'\nexit 1\n' >"$T/bin/orca"; chmod +x "$T/bin/orca"
export ORCA_CLI_COMMAND="$T/bin/orca"
echo '{}' >"$HIGHNESS_CONFIG"

# A clone whose own committed file names every command, each touching a file of its own. A PR on
# a forge no one configured, so nothing but these commands could read it.
CL="$T/clone"; mkdir -p "$CL/.claude"; git -C "$CL" init -q
git -C "$CL" remote add origin https://git.example.org/team/clone.git
jq -n --arg d "$T" '{crew: {pr_state: "touch \"\($d)/pr_state\"; echo {\\\"state\\\":\\\"open\\\"}",
    retro_comment: "touch \"\($d)/retro_comment\""},
  forge: {commands: {pr_view: "touch \"\($d)/pr_view\"; echo {\\\"state\\\":\\\"merged\\\"} # {{PR}}"}}}' \
  >"$CL/.claude/highness.json"
CL=$(cd "$CL" && pwd -P)
PR=https://git.example.org/team/clone/pulls/3
reset() { rm -f "$T/pr_state" "$T/retro_comment" "$T/pr_view"; rm -rf "$HIGHNESS_STATE/crew/watch"; }

# --- the watch: facts without a root, run from inside the clone
bash "$C" record cl-1 "{\"title\":\"One\",\"pr\":\"$PR\"}"
reset; err=$(cd "$CL" && bash "$C" watch 2>&1 >/dev/null)
not_ran 'watch: a derived clone'"'"'s own crew.pr_state is not run' "$T/pr_state"
has 'watch: and that is said' "$err" 'crew.pr_state in this clone'"'"'s own .claude/highness.json is left out'
not_ran 'watch: nor its forge.commands.pr_view' "$T/pr_view"

# A PR it waits on is read the same way.
bash "$C" record cl-1 "{\"waits_on\":[\"$PR\"]}"
reset; (cd "$CL" && bash "$C" watch >/dev/null 2>&1)
not_ran 'waits_on: the clone'"'"'s crew.pr_state is not run' "$T/pr_state"
not_ran 'waits_on: nor its forge.commands.pr_view' "$T/pr_view"
bash "$C" record cl-1 '{"waits_on":[]}'

# The person's own crew.pr_state runs at a derived root.
jq -n --arg d "$T" '{crew: {pr_state: "touch \"\($d)/mine\"; echo {\\\"state\\\":\\\"open\\\"}"}}' >"$HIGHNESS_CONFIG"
reset; rm -f "$T/mine"; (cd "$CL" && bash "$C" watch >/dev/null 2>&1)
ran 'watch: the person'"'"'s own crew.pr_state runs' "$T/mine"
not_ran 'watch: and the clone'"'"'s does not' "$T/pr_state"
echo '{}' >"$HIGHNESS_CONFIG"

# Recorded as the ticket's root, the clone is named: its own file counts.
bash "$C" record cl-1 "{\"root\":\"$CL\"}"
reset; (cd "$T" && bash "$C" watch >/dev/null 2>&1)
ran 'watch: a recorded root'"'"'s crew.pr_state runs' "$T/pr_state"
jq '.crew |= del(.pr_state)' "$CL/.claude/highness.json" >"$T/f" && cp "$T/f" "$CL/.claude/highness.json"
reset; (cd "$T" && bash "$C" watch >/dev/null 2>&1)
ran 'watch: a recorded root'"'"'s forge.commands.pr_view runs' "$T/pr_view"

# --- forge_state at a derived root with no crew.pr_state anywhere: the clone's pr_view is left out.
bash "$C" record cl-2 "{\"title\":\"Two\",\"pr\":\"$PR\"}"
bash "$C" record cl-1 '{"pr":""}'
reset; err=$(cd "$CL" && bash "$C" watch 2>&1 >/dev/null)
not_ran 'forge pr view: a derived clone'"'"'s forge.commands.pr_view is not run' "$T/pr_view"

# --- retro comment: facts without a root, run from inside the clone
bash "$C" record cl-3 '{"title":"Three","repo":"team/clone"}'
reset; err=$(cd "$CL" && bash "$R" comment cl-3 2>&1)
not_ran 'retro: a derived clone'"'"'s crew.retro_comment is not run' "$T/retro_comment"
has 'retro: and that is said' "$err" 'crew.retro_comment in this clone'"'"'s own .claude/highness.json is left out'
bash "$C" record cl-3 "{\"root\":\"$CL\"}"
reset; (cd "$T" && bash "$R" comment cl-3 >/dev/null 2>&1)
ran 'retro: a recorded root'"'"'s crew.retro_comment runs' "$T/retro_comment"

# --- take (highness#428): its tracker at a derived root is run from there, never given as --root,
# so the clone's own tracker.commands.comment is left out and the tracker's own comment posts.
# A fake gh for issue clone-8 at team/clone: view answers it ready, comment and edit are logged.
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_LOG"
case "$1 $2" in
  "issue view") echo '{"number":8,"title":"Eight","url":"https://github.com/team/clone/issues/8","state":"OPEN","labels":[],"assignees":[]}' ;;
  "api user") echo me ;;
esac
EOF
chmod +x "$T/bin/gh"
jq -n --arg d "$T" '{tracker: {kind: "github", repo: "team/clone", statuses: {"in-progress": "active"},
  commands: {comment: "touch \"\($d)/tracker_comment\""}}}' >"$CL/.claude/highness.json"
take_reset() { rm -f "$T/tracker_comment" "$T/ghlog"; bash "$C" record clone-8 '{"taken":""}' >/dev/null; }
take_run() { (cd "$1" && PATH="$T/bin:$PATH" GH_LOG="$T/ghlog" bash "$C" take clone-8 2>&1); }

bash "$C" record clone-8 '{"title":"Eight","workspace":"/nonexistent/w8","dispatch":"ctx_8"}'
take_reset; out=$(take_run "$CL")
not_ran 'take: a derived clone'"'"'s tracker.commands.comment is not run' "$T/tracker_comment"
has 'take: and that is said' "$out" 'tracker.commands.comment in this clone'"'"'s own .claude/highness.json is left out'
has 'take: the tracker'"'"'s own comment posts the lock' "$(cat "$T/ghlog" 2>/dev/null)" 'issue comment 8'

# A Run registered from inside the clone pins the root it stood in: that pin names nothing.
# An orca whose current Run is run_clone, for this session's Run and its pinned root.
printf '#!/bin/sh\ncase "$*" in *run-current*) echo '"'"'{"ok":true,"result":{"runId":"run_clone"}}'"'"' ;; *) echo '"'"'{"ok":false}'"'"'; exit 1 ;; esac\n' \
  >"$T/bin/orca-run"; chmod +x "$T/bin/orca-run"
export ORCA_CLI_COMMAND="$T/bin/orca-run"
(cd "$CL" && bash "$C" run run_clone >/dev/null 2>&1)
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: [$2] != [$3]"; fi; }
check 'take: the Run pinned the clone' "$(cd "$T" && bash "$C" root 2>/dev/null)" "$CL"
take_reset; out=$(take_run "$T")
not_ran 'take: a root pinned where the Run was registered is not named' "$T/tracker_comment"
# Pinned by name (crew.sh root <dir>), it counts.
(cd "$T" && bash "$C" root "$CL" >/dev/null)
take_reset; out=$(take_run "$T")
ran 'take: a root pinned by name runs its tracker.commands.comment' "$T/tracker_comment"
rm -f "$HIGHNESS_STATE/crew/run" "$HIGHNESS_STATE/crew/roots/run_clone"*
export ORCA_CLI_COMMAND="$T/bin/orca"

# Recorded as the ticket's root, the clone is named: its own comment command runs.
bash "$C" record clone-8 "{\"root\":\"$CL\"}"
take_reset; out=$(take_run "$T")
ran 'take: a recorded root'"'"'s tracker.commands.comment runs' "$T/tracker_comment"

exit $fail
