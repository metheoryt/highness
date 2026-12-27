#!/usr/bin/env bash
# lib/held-rm.sh: the answer to a worker whose rm Claude Code's own check holds (highness#698).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
H="$HERE/../lib/held-rm.sh"; HOOKS="$HERE/../hooks/hooks.json"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_CONFIG="$T/user.json" HIGHNESS_STATE="$T/state" HOME="$T/home"
echo '{}' >"$HIGHNESS_CONFIG"; mkdir -p "$HOME" "$T/ws" "$T/orca" "$T/own"
W=$(cd "$T/ws" && pwd -P); O=$(cd "$T/orca" && pwd -P); N=$(cd "$T/own" && pwd -P)
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# Two workers, their workspace in either form it is recorded in; neither was started by autostart.
bash "$HERE/../lib/crew.sh" record AB-1 "$(jq -nc --arg w "$W" '{workspace: $w}')" >/dev/null || no 'no record AB-1'
bash "$HERE/../lib/crew.sh" record AB-2 "$(jq -nc --arg w "repo-id::$O" '{workspace: $w}')" >/dev/null || no 'no record AB-2'

# The payload as measured on Claude Code 2.1.358.
MODE=bypassPermissions TOOL=Bash SCR=/tmp/claude-1/s/9/scratchpad
hook() { # <project dir> <command>
  jq -nc --arg d "$1" --arg c "$2" --arg m "$MODE" --arg t "$TOOL" --arg s "$SCR" '
    {session_id: "s", cwd: $d, permission_mode: $m, hook_event_name: "PermissionRequest", tool_name: $t,
     tool_input: {command: $c, description: "x"}, permission_suggestions: []}
    + (if $s == "" then {} else {scratchpad_dir: $s} end)' | CLAUDE_PROJECT_DIR=$1 bash "$H" hook 2>&1
}
said() { printf '%s' "$1" | jq -r '.hookSpecificOutput.decision.message'; }
HELD='S=/tmp/x; rm -rf $S/*; mkdir -p $S'

out=$(hook "$W" "$HELD")
check "a worker's held rm: denied at once" \
  "$(printf '%s' "$out" | jq -r '.hookSpecificOutput | [.hookEventName, .decision.behavior, (.decision.interrupt // false)] | join(" ")')" 'PermissionRequest deny false'
has 'it names a fresh folder in the scratch dir' "$(said "$out")" 'd=$(mktemp -d "/tmp/claude-1/s/9/scratchpad/x.XXXXXX")'
has 'and the form for a removal that is needed' "$(said "$out")" '"${d:?}"/name'
has 'a workspace recorded with Orca'\''s id: the same' "$(hook "$O" "$HELD")" '"deny"'
for c in 'cd /tmp/x && rm -rf *' "sh -c 'rm -f /w/a'" '/bin/rm -rf $S' $'echo a\nrm $S/*.o' 'ls | xargs rm'; do
  has "held: $c" "$(hook "$W" "$c")" '"deny"'
done
has 'no scratch dir in the payload: the temp dir' "$(said "$(SCR='' hook "$W" "$HELD")")" 'mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX"'
has 'a scratch dir a shell would expand: the temp dir' "$(said "$(SCR='/tmp/$(id)' hook "$W" "$HELD")")" 'mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX"'

# The command it hands over does what it says.
mkdir "$T/scr"; c=$(said "$(SCR="$(cd "$T/scr" && pwd -P)" hook "$W" "$HELD")" | sed -n 's/.*\(d=\$(mktemp[^)]*)\).*/\1/p')
check 'the command it hands over makes an empty folder there' \
  "$(eval "$c"; [ -d "$d" ] && [ -z "$(ls -A "$d")" ] && [ "${d%/*}" -ef "$T/scr" ] && echo yes)" yes

# Everything else keeps the dialog: no word from the hook.
check 'no worker: the dialog stays' "$(hook "$N" "$HELD")" ''
check 'another mode: the dialog stays' "$(MODE=default hook "$W" "$HELD")" ''
check 'another tool: the dialog stays' "$(TOOL=Write hook "$W" "$HELD")" ''
for c in 'gh pr ready 5' 'docker run --rm img' 'npm run confirm' 'echo $rm_x' 'cat a.rm'; do
  check "no rm in it: the dialog stays: $c" "$(hook "$W" "$c")" ''
done
check 'not JSON: silent' "$(echo '{broken' | bash "$H" hook 2>&1; echo "$?")" 0
check 'no command: silent' "$(jq -nc '{tool_name: "Bash", permission_mode: "bypassPermissions"}' | CLAUDE_PROJECT_DIR=$W bash "$H" hook 2>&1; echo "$?")" 0

# What Claude Code lets through is never seen: the script hangs on its question alone, and only refuses.
check 'never an allow, never a hook before a call' \
  "$(jq -r '.hooks | to_entries[] | select(any(.value[].hooks[]; .command | contains("held-rm.sh"))) | "\(.key) \(.value[].matcher)"' "$HOOKS"
     sed 's/#.*//' "$H" | grep -c 'behavior: "allow"')" $'PermissionRequest Bash\n0'
exit "$fail"
