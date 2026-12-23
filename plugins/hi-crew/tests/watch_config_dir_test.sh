#!/usr/bin/env bash
# The watch outlives the Claude config dir it was installed from (highness#500): the precheck
# watch-install writes is run here the way Orca runs it (/bin/sh, spawn with shell: true), with
# that dir present, deleted while another profile has hi-crew, and deleted with none left. A plain
# clone keeps the plain precheck. The stale notice names the missing script and the fix.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
LIB=$(cd -P "$HERE/../lib" && pwd -P)
unset ORCA_TERMINAL_HANDLE
export HIGHNESS_STATE="$SANDBOX/state" HIGHNESS_CONFIG="$SANDBOX/c.json" HI_WT_SH="$SANDBOX/none" \
  HI_ACCOUNT="$SANDBOX/acct" ORCA_CLI_COMMAND="$SHIM/fakeorca" PRE="$SANDBOX/pre" \
  TOLD="$SANDBOX/told" HI_NOTIFY="$SHIM/notify"
export SHELL="${BASH:-/bin/bash}"
mkdir -p "$HI_ACCOUNT"; echo '{}' >"$HIGHNESS_CONFIG"
cat >"$SHIM/fakeorca" <<'SH'
#!/bin/sh
case "$1 $2" in
  "automations list")
    if [ -f "$PRE" ]; then jq -nc --rawfile p "$PRE" '{ok:true,result:{automations:[{id:"a1",name:"hi-crew watch",enabled:true,rrule:"r",precheck:{command:$p}}]}}'
    else echo '{"ok":true,"result":{"automations":[]}}'; fi ;;
  "automations create"|"automations edit")
    while [ $# -gt 0 ]; do [ "$1" = --precheck ] && printf '%s' "$2" >"$PRE"; shift; done
    echo '{"ok":true}' ;;
  "orchestration inbox") echo '{"ok":true,"result":{"messages":[]}}' ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  *) echo '{"ok":true,"result":{}}' ;;
esac
SH
printf '#!/bin/sh\nprintf "%%s|%%s\\n" "$1" "$2" >>"$TOLD"\n' >"$SHIM/notify"
chmod +x "$SHIM/fakeorca" "$SHIM/notify"

STAMP="$HIGHNESS_STATE/crew/rise-check"
MKT=plugins/marketplaces/highness/plugins/hi-crew
clone() { mkdir -p "$1/$MKT"; cp -R "$LIB" "$1/$MKT/"; }   # <config dir>: hi-crew's marketplace clone
run() { rm -f "$STAMP"; OUT=$(/bin/sh -c "$(cat "$PRE")" 2>&1); RC=$?; }   # one scheduled run
ran() { sed -n 3p "$STAMP" 2>/dev/null; }                  # the crew.sh that run stamped
watch_row() { bash "$1/lib/crew.sh" setup-status 2>/dev/null | awk -F'\t' '$1 == "watch"'; }
eq() { assert_eq "$1" "$3" "$2"; }                         # <desc> <got> <want>

# Both spellings of Orca's data dir; the macOS one has a space.
for data in "$HOME/.config/orca" "$HOME/Library/Application Support/orca" "$SANDBOX/else where/orca"; do
  A="$data/claude-profiles/a/home" B="$data/claude-profiles/b/home"
  rm -f "$PRE"; clone "$A"; clone "$B"
  bash "$A/$MKT/lib/crew.sh" watch-install >/dev/null
  run
  eq "$data: its own dir there: that copy runs" "$(ran)" "$A/$MKT/lib/crew.sh"
  eq "$data: and no agent starts" "$RC" 1
  eq "$data: setup-status ok" "$(watch_row "$A/$MKT" | cut -f2)" ok
  rm -rf "$data/claude-profiles/a"
  run
  eq "$data: its dir deleted: another profile's copy runs" "$(ran)" "$B/$MKT/lib/crew.sh"
  eq "$data: still no agent" "$RC" 1
  assert_contains "$data: setup-status names the gone script" "$(watch_row "$B/$MKT")" "stale	its script $A/$MKT/lib/crew.sh is gone"
  rm -rf "$data"
done

clone "$HOME/.claude"
run
eq "no profile left: ~/.claude's copy runs" "$(ran)" "$HOME/.claude/$MKT/lib/crew.sh"
for s in dash zsh fish; do
  p=$(command -v "$s") || { echo "  skip $s: not installed"; continue; }
  case "$s" in
    dash) rm -f "$STAMP"; "$p" -c "$(cat "$PRE")" >/dev/null 2>&1 ;;
    *) keep=$(cat "$PRE"); SHELL=$p bash "$HOME/.claude/$MKT/lib/crew.sh" watch-install >/dev/null; run; printf '%s' "$keep" >"$PRE" ;;
  esac
  eq "$s runs it" "$(ran)" "$HOME/.claude/$MKT/lib/crew.sh"
done
rm -rf "$HOME/.claude/plugins"
run
eq 'no copy left: nothing ran' "$(ran)" ''
eq 'no copy left: no agent either' "$RC" 1
assert_contains "no copy left: Orca's run history names the script" "$OUT" "$A/$MKT/lib/crew.sh is gone"

# With no marketplace clone the installed path is the versioned cache, in a config dir too.
C="$HOME/.claude/plugins/cache/highness/hi-crew/0.0.1"
mkdir -p "$C"; cp -R "$LIB" "$C/"; rm -f "$PRE"
bash "$C/lib/crew.sh" watch-install >/dev/null
rm -rf "$HOME/.claude/plugins"; clone "$HOME/.config/orca/claude-profiles/b/home"
run
eq "a cache path gone: a profile's clone runs" "$(ran)" "$HOME/.config/orca/claude-profiles/b/home/$MKT/lib/crew.sh"

# A watch installed before the fallback: told as stale by setup-status, though its script lives.
B="$HOME/.config/orca/claude-profiles/b/home/$MKT"
printf '%s' "$SHELL -lic 'bash \"$B/lib/crew.sh\" watch' </dev/null >/dev/null 2>&1; exit 1" >"$PRE"
assert_contains 'an older precheck in a config dir: stale, and why' "$(watch_row "$B")" 'stale	it stops if'
bash "$B/lib/crew.sh" watch-install >/dev/null
eq 'watch-install settles it' "$(watch_row "$B" | cut -f2)" ok

# A plain clone: the text it always had, and no other copy ever stands in for it.
P="$SANDBOX/src/plugins/hi-crew"; mkdir -p "$P"; cp -R "$LIB" "$P/"; rm -f "$PRE"
bash "$P/lib/crew.sh" watch-install >/dev/null
eq 'a plain clone: the plain precheck' "$(cat "$PRE")" \
  "$SHELL -lic 'bash \"$P/lib/crew.sh\" watch' </dev/null >/dev/null 2>&1; exit 1"
eq 'a plain clone: setup-status ok' "$(watch_row "$P" | cut -f2)" ok
run
eq 'a plain clone runs' "$(ran)" "$P/lib/crew.sh"
rm -rf "$SANDBOX/src"; run
eq 'a plain clone gone: no other copy runs' "$(ran)" ''

# The stale notice.
told() { # <now>: the notice that status line sends
  local i=0
  rm -f "$TOLD" "$STAMP".told-*; HI_NOW=$1 bash "$LIB/rise-check.sh" status >/dev/null
  while [ "$i" -lt 600 ] && [ ! -s "$TOLD" ]; do sleep 0.1; i=$((i + 1)); done
  cat "$TOLD" 2>/dev/null
}
FIX="bash \"$LIB/crew.sh\" watch-install"
HI_NOW=2000000000 bash "$LIB/rise-check.sh" stamp 1800 "$SANDBOX/gone dir/crew.sh"
n=$(told 2000007200)
assert_contains 'the notice names the missing script' "$n" "$SANDBOX/gone dir/crew.sh is gone"
assert_contains 'and the command that fixes it' "$n" "$FIX"
HI_NOW=2000000000 bash "$LIB/rise-check.sh" stamp 1800 "$LIB/crew.sh"
n=$(told 2000007200)
assert_not_contains 'a script that is there is not called gone' "$n" 'is gone'
assert_contains 'it still gives the command' "$n" "$FIX"
printf '2000000000\n1800\n' >"$STAMP"
assert_contains "an older highness's two-line stamp: the command still" "$(told 2000007200)" "$FIX"

assert_summary
