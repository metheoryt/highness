#!/usr/bin/env bash
# lib/rise-check.sh and the watch's rise check (highness#291): the watch stamps the time of every
# rise check; the status line shows the stamp's age, dim, red once stale; a stale stamp notifies
# once, a fresh stamp gone stale again notifies again; a standing goal past its bar notifies once
# per occurrence. HI_NOW stands in for the clock, HI_NOTIFY for the desktop.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RC="$HERE/../lib/rise-check.sh"
C="$HERE/../lib/crew.sh"
G="$HERE/../../hi/lib/goal.sh"
R="$HERE/../../hi/lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh" \
  HI_NOTIFY="$T/notify" TOLD="$T/told"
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
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
cat >"$T/notify" <<'EOF'
#!/bin/sh
printf '%s|%s\n' "$1" "$2" >>"$TOLD"
EOF
chmod +x "$T/notify"
echo '{}' >"$HIGHNESS_CONFIG"
ESC=$(printf '\033')
DIM="${ESC}[2m" RED="${ESC}[0;31m" OFF="${ESC}[0m"
status() { HI_NOW=$1 bash "$RC" status; }
# The notifier runs detached: wait for its line, up to ~2 s.
n_told() { if [ -f "$TOLD" ]; then wc -l <"$TOLD" | tr -d ' '; else echo 0; fi; }
told() { local i=0; while [ "$i" -lt 20 ] && [ "$(n_told)" -lt "$1" ]; do sleep 0.1; i=$((i + 1)); done; n_told; }

echo '--- the age and the red state'
check 'never stamped: nothing' "$(status 2000000000)" ''
HI_NOW=2000000000 bash "$RC" stamp 1800
check 'just stamped: 0m, dim' "$(status 2000000000)" "${DIM}👁 0m${OFF}"
check '4 min: 4m, dim' "$(status 2000000250)" "${DIM}👁 4m${OFF}"
check 'exactly its stale-after: still dim' "$(status 2000001800)" "${DIM}👁 30m${OFF}"
check 'past it: red' "$(status 2000001801)" "${RED}👁 30m${OFF}"
check 'hours' "$(status 2000007300)" "${RED}👁 2h${OFF}"
check 'days' "$(status 2000259300)" "${RED}👁 3d${OFF}"
check 'a clock behind the stamp: 0m' "$(status 1999999000)" "${DIM}👁 0m${OFF}"
check 'a stale stamp notified once' "$(told 1)" 1
status 2000300000 >/dev/null; status 2000400000 >/dev/null
check 'and only once' "$(told 2)" 1
case "$(cat "$TOLD")" in 'highness: the rise check is stale|'*) ok 'the checker-stale notification' ;;
  *) no "the checker-stale notification: [$(cat "$TOLD")]" ;; esac
HI_NOW=2000500000 bash "$RC" stamp 600
check 'a fresh stamp: dim again, nothing told' "$(status 2000500100)$(told 2)" "${DIM}👁 1m${OFF}1"
check 'its own stale-after' "$(status 2000500601)" "${RED}👁 10m${OFF}"
check 'the next occurrence notifies again' "$(told 2)" 2
check 'one marker left' "$(ls "$T/state/crew" | grep -c told)" 1
printf 'junk\n' >"$T/state/crew/rise-check"
check 'an unreadable stamp: nothing' "$(status 2000500100)" ''

echo '--- the watch stamps every look'
rm -rf "$T/state" "$TOLD"
HI_NOW=2000000000 bash "$C" watch
check 'a look stamps' "$(head -1 "$T/state/crew/rise-check" 2>/dev/null)" 2000000000
check 'the default stale-after: 30 minutes' "$(sed -n 2p "$T/state/crew/rise-check" 2>/dev/null)" 1800
echo '{"crew":{"rise_check":{"stale_min":45}}}' >"$HIGHNESS_CONFIG"
HI_NOW=2000000600 bash "$C" watch
check 'the next look stamps again, crew.rise_check.stale_min' \
  "$(tr '\n' ' ' <"$T/state/crew/rise-check")" '2000000600 2700 '
echo '{}' >"$HIGHNESS_CONFIG"
printf '#!/bin/sh\nexit 2\n' >"$T/broken.sh"
HI_REGISTER_SH="$T/broken.sh" HI_NOW=2000001200 bash "$C" watch
check 'a rise check that fails stamps nothing' "$(head -1 "$T/state/crew/rise-check")" 2000000600

echo '--- a standing goal past its bar: told once per occurrence'
bash "$G" open ops '{"title":"keep CI green","bar":"green","budget":"1h/w"}'
bash "$G" open docs '{"bar":"current","budget":"1h/w"}'
bash "$C" watch
check 'no report past its bar: nothing told' "$(told 0)" 0
bash "$R" log append '{"kind":"report","entry":"ops","past_bar":true}'
bash "$C" watch
check 'past its bar: told' "$(cat "$TOLD" 2>/dev/null)" 'highness: a standing goal is past its bar|ops: keep CI green'
bash "$R" log append '{"kind":"report","entry":"ops","past_bar":true}'
bash "$C" watch; bash "$C" watch
check 'still past it, another report: not told again' "$(told 1)" 1
bash "$R" log append '{"kind":"report","entry":"ops","past_bar":false}'
bash "$C" watch
check 'back within its bar: nothing told' "$(told 1)" 1
bash "$R" log append '{"kind":"report","entry":"ops","past_bar":true}'
bash "$C" watch
check 'past it again: a new occurrence, told' "$(told 2)" 2

exit "$fail"
