#!/usr/bin/env bash
# lib/held-rm.sh: the answer to a worker whose rm Claude Code's own check holds (highness#698).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
H="$HERE/../lib/held-rm.sh"; HOOKS="$HERE/../hooks/hooks.json"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_CONFIG="$T/user.json" HIGHNESS_STATE="$T/state" HOME="$T/home"
echo '{}' >"$HIGHNESS_CONFIG"; mkdir -p "$HOME" "$T/ws"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# A transcript whose first turn is that text: a worker's (Orca's brief, bare or pasted) or a person's.
chat() { # <file> <first turn>
  { echo '{"type":"summary"}'; jq -nc '{type: "user", isMeta: true, message: {content: "meta"}}'
    jq -nc --arg t "$2" '{type: "user", message: {role: "user", content: $t}}'
    jq -nc '{type: "user", message: {role: "user", content: "You are working inside Orca, quoted later"}}'; } >"$1"
}
W="$T/worker.jsonl"; O="$T/pasted.jsonl"; N="$T/person.jsonl"
chat "$W" 'You are working inside Orca, a multi-agent IDE. You are a dispatched worker.'
chat "$O" $'Please carry out this task from my Orca coordinator.\n\n<pasted_content id="1">\nYour task ID is: t\n</pasted_content>'
chat "$N" 'finish what is left in this workspace'

# The payload as measured on Claude Code 2.1.358.
MODE=bypassPermissions TOOL=Bash SCR=/tmp/claude-1/s/9/scratchpad
hook() { # <transcript> <command>
  jq -nc --arg w "$T/ws" --arg d "$1" --arg c "$2" --arg m "$MODE" --arg t "$TOOL" --arg s "$SCR" '
    {session_id: "s", transcript_path: $d, cwd: $w, permission_mode: $m, hook_event_name: "PermissionRequest", tool_name: $t,
     tool_input: {command: $c, description: "x"}, permission_suggestions: []}
    + (if $s == "" then {} else {scratchpad_dir: $s} end)' | bash "$H" hook 2>&1
}
said() { printf '%s' "$1" | jq -r '.hookSpecificOutput.decision.message'; }
HELD='S=/tmp/x; rm -rf $S/*; mkdir -p $S'

out=$(hook "$W" "$HELD")
check "a worker's held rm: denied at once" \
  "$(printf '%s' "$out" | jq -r '.hookSpecificOutput | [.hookEventName, .decision.behavior, (.decision.interrupt // false)] | join(" ")')" 'PermissionRequest deny false'
has 'it names a fresh folder in the scratch dir' "$(said "$out")" 'd=$(mktemp -d "/tmp/claude-1/s/9/scratchpad/x.XXXXXX")'
has 'and the form for a removal that is needed' "$(said "$out")" '"${d:?}"/name'
chat "$T/dispatched.jsonl" 'Read /home/u/.local/state/hi/briefs/AB-1.md and follow it.'
has 'a session wt.sh dispatch started: the same' "$(hook "$T/dispatched.jsonl" "$HELD")" '"deny"'
has 'a brief that came pasted: the same' "$(hook "$O" "$HELD")" '"deny"'
for c in 'cd /tmp/x && rm -rf *' "sh -c 'rm -f /w/a'" '/bin/rm -rf $S' $'echo a\nrm $S/*.o' 'ls $S | xargs rm' 'ls $S | xargs -0 rm -f' 'for x in a b; do rm -rf $x/*; done' 'x=1; \rm $S/*' 'if rm -rf $S/*; then :; fi' \
  '! rm $S/*' 'X=1 rm $S/*' 'timeout 60 rm -rf $S/*' 'ls $S | xargs -n 1 rm' 'find $S -name a -exec rm {} +' \
  'ls | xargs rm' 'timeout -s KILL 60 rm -rf $S/*' 'cd /tmp/x && rm -f part[0-9]'; do
  has "held: $c" "$(hook "$W" "$c")" '"deny"'
done
has 'no scratch dir in the payload: the temp dir' "$(said "$(SCR='' hook "$W" "$HELD")")" 'mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX"'
has 'a scratch dir a shell would expand: the temp dir' "$(said "$(SCR='/tmp/$(id)' hook "$W" "$HELD")")" 'mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX"'

has 'a part that needs a person: how to have them asked' "$(said "$(hook "$W" 'gh pr merge 5 && rm -f $S/body')")" 'run that part alone, without the rm'

# The command it hands over does what it says.
mkdir "$T/scr"; c=$(said "$(SCR="$(cd "$T/scr" && pwd -P)" hook "$W" "$HELD")" | sed -n 's/.*\(d=\$(mktemp[^)]*)\).*/\1/p')
check 'the command it hands over makes an empty folder there' \
  "$(eval "$c"; [ -d "$d" ] && [ -z "$(ls -A "$d")" ] && [ "${d%/*}" -ef "$T/scr" ] && echo yes)" yes

has 'and prints its path, for the next call' "$(said "$out")" 'x.XXXXXX"); echo "$d"'

# Everything else keeps the dialog: no word from the hook.
check "a person's own session, in that workspace too: the dialog stays" "$(hook "$N" "$HELD")" ''
chat "$T/fork.jsonl" 'You are working inside Orca, a multi-agent IDE.'
jq -nc '{type: "user", message: {content: [{type: "tool_result", content: "This session is a fork of the conversation above, opened in its own tab for one side topic: quoted"}]}}' >>"$T/fork.jsonl"
has 'a worker that only read of a fork: still a worker' "$(hook "$T/fork.jsonl" "$HELD")" '"deny"'
# threads.sh's own opening line, as it types it
jq -nc --arg t "$(grep -o 'This session is a fork of the conversation above, opened in its own tab for one side topic: ' "$HERE/../lib/threads.sh" | sed -n 1p)x" '{type: "user", message: {content: $t}}' >>"$T/fork.jsonl"
check "a tab the person forked from a worker's session: the dialog stays" "$(hook "$T/fork.jsonl" "$HELD")" ''
check 'another mode: the dialog stays' "$(MODE=default hook "$W" "$HELD")" ''
check 'another tool: the dialog stays' "$(TOOL=Write hook "$W" "$HELD")" ''
for c in 'gh pr ready 5' 'docker run --rm img' 'npm run confirm' 'echo $rm_x' 'cat a.rm' 'git rm x' 'docker volume rm v' 'gh pr ready 5 --body "about rm"' \
  'gh pr ready 5 --body "rm the old cache"' 'rm -rf /srv/protected' \
  'echo "$x"; rm -rf /srv/protected || echo $?' "gh pr ready 5 --body 'drops the \`rm -rf\` call'"; do
  check "no rm in it: the dialog stays: $c" "$(hook "$W" "$c")" ''
done
check 'not JSON: silent' "$(echo '{broken' | bash "$H" hook 2>&1; echo "$?")" 0
check 'no command: silent' "$(jq -nc '{tool_name: "Bash", permission_mode: "bypassPermissions"}' | bash "$H" hook 2>&1; echo "$?")" 0

# What Claude Code lets through is never seen: the script hangs on its question alone, and only refuses.
check 'never an allow, never a hook before a call' \
  "$(jq -r '.hooks | to_entries[] | select(any(.value[].hooks[]; .command | contains("held-rm.sh"))) | "\(.key) \(.value[].matcher)"' "$HOOKS"
     sed 's/#.*//' "$H" | grep -c 'behavior: "allow"')" $'PermissionRequest Bash\n0'
exit "$fail"
