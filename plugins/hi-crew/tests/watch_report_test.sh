#!/usr/bin/env bash
# The watch is a recurring job: each look files one report about its entry `hi-crew-watch`, adding
# the entry when absent, its exit confirmed by exit; a look that another watch holds the lock for
# files none; without hi's job.sh the watch runs as before.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
R="$HERE/../../hi/lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh" HI_NOTIFY=true
# A fake orca: the watch reads an empty Orca, and nothing reaches the box's own Orca or account.
mkdir -p "$T/bin" "$T/acct"
cat >"$T/bin/orca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "orchestration inbox") echo '{"ok":true,"result":{"messages":[]}}' ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  *) echo '{"ok":true,"result":{}}' ;;
esac
EOF
chmod +x "$T/bin/orca"
export ORCA_CLI_COMMAND="$T/bin/orca" HI_ACCOUNT="$T/acct"
echo '{}' >"$HIGHNESS_CONFIG"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
reports() { bash "$R" log read --entry hi-crew-watch --kind report 2>/dev/null | wc -l | tr -d ' '; }

echo '--- a look reports'
bash "$C" watch >/dev/null 2>&1
check 'the watch exits 0' "$?" 0
check 'its entry: a recurring job under the person, due an hour' \
  "$(bash "$R" get hi-crew-watch | jq -r '[.kind, .parent, .due] | join(" ")')" 'recurring-job person 1h'
check 'one report: exit 0, confirmed by exit, with its start' \
  "$(bash "$R" log read --entry hi-crew-watch --kind report | jq -r '[.result, .confirmed_by, (.started_at | test("Z$") | tostring)] | join("|")')" \
  'exit 0|exit|true'
check 'the lock is gone' "$([ -e "$T/state/crew/watch/lock" ] && echo yes || echo no)" no
bash "$C" watch >/dev/null 2>&1
check 'each look one report' "$(reports)" 2

echo '--- a look another watch holds the lock for'
mkdir -p "$T/state/crew/watch/lock"
bash "$C" watch >/dev/null 2>&1
check 'files no report' "$(reports)" 2
check 'and leaves that lock alone' "$([ -d "$T/state/crew/watch/lock" ] && echo yes || echo no)" yes
rmdir "$T/state/crew/watch/lock"

echo '--- no job.sh beside the register'
mkdir -p "$T/hi/lib"
cp "$R" "$(dirname "$R")/hi-lib.sh" "$T/hi/lib/"
HI_REGISTER_SH="$T/hi/lib/register.sh" bash "$C" watch >/dev/null 2>&1
check 'the watch still exits 0' "$?" 0
check 'and files nothing' "$(reports)" 2

[ "$fail" = 0 ] && echo 'watch_report: all passed'
exit "$fail"
