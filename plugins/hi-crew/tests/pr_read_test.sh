#!/usr/bin/env bash
# crew.sh pr: a ticket's PR as the forge has it now; when the forge does not answer, what the watch
# last read of that same PR, with when and where, never as current (highness#442).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh" ORCA_CLI_COMMAND=false
unset HI_REGISTER_SH
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

P=https://forge.example/o/r/pulls/7
W="$T/state/crew/watch"; mkdir -p "$T/root" "$W"
# The person's own command stands in for the forge: it prints $T/now, or fails without it.
jq -n --arg c "cat '$T/now'" '{crew: {pr_state: $c}}' >"$T/user.json"
bash "$C" record AB-1 "$(jq -nc --arg p "$P" --arg r "$T/root" '{title: "one", pr: $p, root: $r}')"

check 'never read: exit 1' "$(bash "$C" pr AB-1; echo "rc=$?")" 'rc=1'
echo '{"state":"open","ci":"pending","head":"aaaa"}' >"$T/now"
HI_NOW=1000 bash "$C" watch >/dev/null 2>&1
check 'the watch keeps when it read which PR' "$(jq -r '"\(.state) \(.read_at) \(.pr)"' "$W/AB-1.json")" "open 1000 $P"
echo '{"state":"merged","head":"bbbb"}' >"$T/now"
check "the forge's state now, not the watch's" "$(bash "$C" pr AB-1 | jq -r '"\(.state) \(.read.current)"')" 'merged true'
rm "$T/now"
check 'no answer: the last known state, not current, with when and where' \
  "$(bash "$C" pr AB-1 | jq -r '"\(.state) \(.read.current) \(.read.at) \(.read.source)"')" 'open false 1000 forge.example'
bash "$C" record AB-1 '{"pr":"https://forge.example/o/r/pulls/8"}'
check "another PR's last state is not this one's" "$(bash "$C" pr AB-1; echo "rc=$?")" 'rc=1'
bash "$C" record AB-1 "$(jq -nc --arg p "$P" '{pr: $p}')"
echo '{"state":"merged"}' >"$T/now"
bash "$C" close AB-1 2>/dev/null
check 'close: merged since the last look, its result says so' \
  "$(jq -r 'select(.crew == "close") | "\(.result) \(.confirmed_by)"' "$T/state/log.jsonl")" "PR merged: $P forge"
exit $fail
