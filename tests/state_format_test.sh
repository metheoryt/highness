#!/usr/bin/env bash
# The state dir's FORMAT (shared/hi-lib.sh): a copy writes its own format where none or a lower
# one is; a state at a higher format, written by a newer highness, is refused, never misread —
# crew.sh, register.sh and threads.sh exit 2 and say to restart the session, naming the copy;
# a copy that is a project-scope pin also says how to update the pin. Hooks let the session go on.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$2] lacks [$3]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

unset HI_REGISTER_SH ORCA_CLI_COMMAND
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" HI_WT_SH="$T/no-wt.sh"
C="$ROOT/plugins/hi-crew/lib/crew.sh"
R="$ROOT/plugins/hi/lib/register.sh"
TH="$ROOT/plugins/hi-threads/lib/threads.sh"
K=$(. "$ROOT/shared/hi-lib.sh"; echo "$HI_STATE_FORMAT")
V=$(jq -r .version "$ROOT/plugins/hi-crew/.claude-plugin/plugin.json")

# --- none yet: written on first use; a lower one is raised
bash "$C" record A-1 '{"title":"One"}' || no 'record on a fresh state'
check 'a fresh state gets this format' "$(cat "$T/state/FORMAT")" "$K"
printf '0\n' >"$T/state/FORMAT"
bash "$C" get A-1 >/dev/null || no 'a lower format is read'
check 'a lower format is raised' "$(cat "$T/state/FORMAT")" "$K"

# --- higher: refused, exit 2 (not 1, which reads as "no open facts"), with what to do
printf '%s\n' "$((K + 1))" >"$T/state/FORMAT"
bash "$C" get A-1 >"$T/out" 2>"$T/err"; rc=$?
check 'crew.sh: refused, exit 2' "$rc" 2
check 'crew.sh: nothing on stdout' "$(cat "$T/out")" ''
err=$(cat "$T/err")
has 'crew.sh: says restart the session' "$err" 'Restart this Claude Code session'
has 'crew.sh: names the copy and its version' "$err" "hi-crew $V"
has 'crew.sh: names where the copy runs from' "$err" "$ROOT/plugins/hi-crew"
bash "$C" reentry >/dev/null 2>&1; check 'crew.sh reentry (SessionStart): exit 2 shows the reason' "$?" 2
bash "$R" get inbox >/dev/null 2>"$T/err"; check 'register.sh: refused, exit 2' "$?" 2
has 'register.sh: says why' "$(cat "$T/err")" 'written by a newer highness'
check 'the format is left as found' "$(cat "$T/state/FORMAT")" "$((K + 1))"
bash "$TH" list --all >/dev/null 2>&1; check 'threads.sh: refused, exit 2' "$?" 2
printf '{}' | bash "$TH" hook-stop >/dev/null 2>&1; check 'threads.sh hook-stop: lets the session go on' "$?" 0
printf '{}' | bash "$TH" hook-start >"$T/out" 2>&1; check 'threads.sh hook-start: exit 0, nothing said' "$?|$(cat "$T/out")" '0|'
printf '%s' '{"tool_name":"Bash","tool_input":{"command":"ls"}}' | bash "$ROOT/plugins/hi-crew/lib/hold.sh" hook >/dev/null 2>&1
check 'hold.sh hook (PreToolUse): never blocks' "$?" 0

# --- a project-scope pin: the line that updates it
CFG="$T/cfg"; P="$CFG/plugins/cache/highness/hi-crew/0.0.1"
mkdir -p "$P"; cp -R "$ROOT/plugins/hi-crew/." "$P/"
jq -n --arg p "$P" --arg u "$CFG/plugins/cache/highness/hi-crew/$V" '{version: 2, plugins: {"hi-crew@highness": [
  {scope: "user", installPath: $u, version: "'"$V"'"},
  {scope: "project", projectPath: "/work/app", installPath: $p, version: "0.0.1"}]}}' >"$CFG/plugins/installed_plugins.json"
err=$(bash "$P/lib/crew.sh" list 2>&1 >/dev/null)
has 'pin: says how to update it' "$err" "cd '/work/app' && claude plugin update hi-crew@highness --scope project"
jq '.plugins["hi-crew@highness"][1].installPath = "/elsewhere"' "$CFG/plugins/installed_plugins.json" >"$T/ip" \
  && mv "$T/ip" "$CFG/plugins/installed_plugins.json"
err=$(bash "$P/lib/crew.sh" list 2>&1 >/dev/null)
case "$err" in *'--scope project'*) no 'not a pin: no pin line' ;; *) ok 'not a pin: no pin line' ;; esac

exit $fail
