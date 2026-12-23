#!/usr/bin/env bash
# A ticket's commands (crew.pr_state, crew.retro_comment, forge.commands.pr_view,
# tracker.commands.comment) from a repo's shared file run once the person has accepted them
# (lib/own-command.sh, highness#437), wherever the ticket is read: at the root derived from the cwd
# (highness#419), at its recorded root, or at a root pinned for the Run. Until then the line says the
# command waits, and the person's own, or the built-in way, runs instead.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
R="$HERE/../lib/retro.sh"
A="$HERE/../lib/accept.sh"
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
accept() { (cd "$CL" && bash "$A" accept "$@" 2>&1 | sed -n 's/.*on their yes: //p' | bash) >/dev/null; }   # the line it prints for the yes

# --- the watch: facts without a root, run from inside the clone
bash "$C" record cl-1 "{\"title\":\"One\",\"pr\":\"$PR\"}"
reset; err=$(cd "$CL" && bash "$C" watch 2>&1 >/dev/null)
not_ran 'watch: a crew.pr_state not accepted is not run' "$T/pr_state"
has 'watch: and that is said' "$err" "crew.pr_state in $CL/.claude/highness.json is not accepted yet"
not_ran 'watch: nor its forge.commands.pr_view' "$T/pr_view"

# A PR it waits on is read the same way.
bash "$C" record cl-1 "{\"waits_on\":[\"$PR\"]}"
reset; (cd "$CL" && bash "$C" watch >/dev/null 2>&1)
not_ran 'waits_on: the crew.pr_state not accepted is not run' "$T/pr_state"
not_ran 'waits_on: nor its forge.commands.pr_view' "$T/pr_view"
bash "$C" record cl-1 '{"waits_on":[]}'

# The person's own crew.pr_state runs meanwhile.
jq -n --arg d "$T" '{crew: {pr_state: "touch \"\($d)/mine\"; echo {\\\"state\\\":\\\"open\\\"}"}}' >"$HIGHNESS_CONFIG"
reset; rm -f "$T/mine"; (cd "$CL" && bash "$C" watch >/dev/null 2>&1)
ran 'watch: the person'"'"'s own crew.pr_state runs' "$T/mine"
not_ran 'watch: and the shared one does not' "$T/pr_state"
echo '{}' >"$HIGHNESS_CONFIG"

# Recorded as the ticket's root, the clone's file is shared all the same: not accepted, not run.
bash "$C" record cl-1 "{\"root\":\"$CL\"}"
reset; (cd "$T" && bash "$C" watch >/dev/null 2>&1)
not_ran 'watch: a recorded root'"'"'s crew.pr_state not accepted is not run' "$T/pr_state"
accept crew.pr_state
reset; (cd "$T" && bash "$C" watch >/dev/null 2>&1)
ran 'watch: accepted, a recorded root'"'"'s crew.pr_state runs' "$T/pr_state"
bash "$C" record cl-1 '{"root":""}'
reset; (cd "$CL" && bash "$C" watch >/dev/null 2>&1)
ran 'watch: accepted, a derived root'"'"'s crew.pr_state runs' "$T/pr_state"
bash "$C" record cl-1 "{\"root\":\"$CL\"}"
jq '.crew |= del(.pr_state)' "$CL/.claude/highness.json" >"$T/f" && cp "$T/f" "$CL/.claude/highness.json"

# --- forge_state with no crew.pr_state anywhere: the forge.commands.pr_view waits, then runs.
bash "$C" record cl-2 "{\"title\":\"Two\",\"pr\":\"$PR\"}"
bash "$C" record cl-1 '{"pr":""}'
reset; err=$(cd "$CL" && bash "$C" watch 2>&1 >/dev/null)
not_ran 'forge pr view: a forge.commands.pr_view not accepted is not run' "$T/pr_view"
accept forge.commands.pr_view
reset; (cd "$CL" && bash "$C" watch >/dev/null 2>&1)
ran 'forge pr view: accepted, it runs' "$T/pr_view"

# --- retro comment: facts without a root, run from inside the clone
bash "$C" record cl-3 '{"title":"Three","repo":"team/clone"}'
reset; err=$(cd "$CL" && bash "$R" comment cl-3 2>&1)
not_ran 'retro: a crew.retro_comment not accepted is not run' "$T/retro_comment"
has 'retro: and that is said' "$err" "crew.retro_comment in $CL/.claude/highness.json is not accepted yet"
bash "$C" record cl-3 "{\"root\":\"$CL\"}"
reset; (cd "$T" && bash "$R" comment cl-3 >/dev/null 2>&1)
not_ran 'retro: at a recorded root, not accepted, not run either' "$T/retro_comment"
accept crew.retro_comment
reset; (cd "$T" && bash "$R" comment cl-3 >/dev/null 2>&1)
ran 'retro: accepted, it runs' "$T/retro_comment"

# --- take: a tracker.commands.comment not accepted is not run, and the tracker's own comment posts.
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
not_ran 'take: a tracker.commands.comment not accepted is not run' "$T/tracker_comment"
has 'take: and that is said' "$out" "tracker.commands.comment in $CL/.claude/highness.json is not accepted yet"
has 'take: the tracker'"'"'s own comment posts the lock' "$(cat "$T/ghlog" 2>/dev/null)" 'issue comment 8'
bash "$C" record clone-8 "{\"root\":\"$CL\"}"
take_reset; out=$(take_run "$T")
not_ran 'take: at a recorded root, not accepted, not run either' "$T/tracker_comment"
accept tracker.commands.comment
take_reset; out=$(take_run "$T")
ran 'take: accepted, its tracker.commands.comment runs' "$T/tracker_comment"

exit $fail
