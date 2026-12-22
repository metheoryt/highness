#!/usr/bin/env bash
# highness#203: a state read can fail for days. Tell the coordinator once, not on a single miss. There
# is no Orca here, so the event stays owed: woken is empty.
set -uo pipefail
C="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/crew.sh"
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json"
export ORCA_CLI_COMMAND="$T/no-orca" HI_WT_SH="$T/no-wt"
git -C "$T" init -q
printf '{"crew":{"pr_state":"cat {{ROOT}}/answer"}}\n' >"$HIGHNESS_CONFIG"
record() { bash "$C" record W-1 "{\"pr\":\"https://forge/pr/$1\",\"root\":\"$T\"}"; }
watch() { bash "$C" watch; }
check() {
  local events
  events=$(bash "$C" events | cut -f2,4,5,6 | sed -E 's/since [0-9:T-]+Z/since TIME/')
  if [ "$events" != "$2" ]; then echo "  FAIL $1: got [$events] want [$2]"; exit 1; fi
  echo "  ok   $1"
}
record 1
watch
check 'one failed read is silent' ''
echo '{"state":"open","people":0}' >"$T/answer"
watch
mv "$T/answer" "$T/good"
watch; watch
check 'a successful read reset the count' ''
watch; watch
check 'a persistent failure wakes the coordinator only once' "$(printf 'W-1\thttps://forge/pr/1\tcannot read the PR state since TIME\t')"
bash "$C" events --ack
mv "$T/good" "$T/answer"
watch; watch
check 'recovery sends no notification' ''
echo 'not JSON' >"$T/answer"
watch; watch
record 2
watch
check 'a replacement PR has its own count' ''
watch; watch
check 'malformed state also triggers one alert' "$(printf 'W-1\thttps://forge/pr/2\tcannot read the PR state since TIME\t')"
bash "$C" events --ack
bash "$C" close W-1 2>/dev/null
record 2
watch; watch; watch
check 'reopening the ticket starts fresh' "$(printf 'W-1\thttps://forge/pr/2\tcannot read the PR state since TIME\t')"
