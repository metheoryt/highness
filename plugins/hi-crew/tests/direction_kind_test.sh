#!/usr/bin/env bash
# Two levels of work (highness#448): a direction is long-lived, held to a bar with a budget; a goal
# always has an end. A state dir written before holds a standing goal, a `goal` with a `bar`, the
# inbox among them: register.sh reads it as a `direction` at every read, changes no file by reading,
# and never writes the old shape again. The state below is the shape highness 0.1.101 wrote
# (format 2), its times kept.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
R="$HERE/../lib/register.sh"
G="$HERE/../lib/goal.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
S="$T/state"
export HIGHNESS_STATE="$S" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh" ORCA_CLI_COMMAND=false
unset HI_REGISTER_SH
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

old_state() {
  rm -rf "$S"; mkdir -p "$S/register"; echo 2 >"$S/FORMAT"
  echo '{"id":"inbox","kind":"goal","bar":"settle small items","parent":"person","due":"1d","created_at":"2026-03-01T00:00:00Z","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/inbox.json"
  echo '{"id":"ops","kind":"goal","bar":"CI green","budget":"1h/w","title":"keep CI green","parent":"person","due":"1w","created_at":"2026-03-01T00:00:00Z","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/ops.json"
  echo '{"id":"G-1","kind":"goal","done_criterion":"shipped","appetite":"2w","title":"A goal","parent":"ops","due":"1d","created_at":"2026-03-01T00:00:00Z","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/G-1.json"
  echo '{"id":"AB-1","kind":"pointer","key":"AB-1","title":"a ticket","parent":"ops","due":"1d","created_at":"2026-03-01T00:00:00Z","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/AB-1.json"
  echo '{"id":"AB-2","kind":"pointer","key":"AB-2","title":"a small item","parent":"inbox","due":"1d","created_at":"2026-03-01T00:00:00Z","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/AB-2.json"
  cat >"$S/log.jsonl" <<'L'
{"at":"2026-03-01T00:00:00Z","kind":"decision","entry":"ops","state":"open"}
{"at":"2026-03-01T00:00:00Z","kind":"decision","entry":"G-1","state":"open"}
{"at":"2026-03-01T00:00:00Z","kind":"decision","entry":"docs","state":"closed","reason":"done with it","facts":{"id":"docs","kind":"goal","bar":"current","budget":"1h/w","parent":"person","due":"1d","created_at":"2026-02-01T00:00:00Z","updated_at":"2026-02-01T00:00:00Z"}}
L
}
files() { cat "$S"/register/*.json "$S/log.jsonl" | cksum; }
# Every read a reader makes, in one text.
reads() {
  export HIGHNESS_NOW=2026-03-05T00:00:00Z
  bash "$R" list; bash "$R" get ops; bash "$R" state ops; bash "$R" rises; bash "$R" log read
  bash "$G" list; bash "$C" list --last; bash "$C" goals; bash "$C" groups
  unset HIGHNESS_NOW
}
ids() { jq -r .id | tr '\n' ' '; }

echo '--- a state written before reads standing goals as directions'
old_state; was=$(files)
check 'every standing goal is a direction, the inbox among them' "$(bash "$R" list --kind direction | ids)" 'inbox ops '
check 'a goal with an end stays a goal' "$(bash "$R" list --kind goal | ids)" 'G-1 '
check 'everything but the kind is as it was' "$(bash "$R" get ops | jq -c 'del(.kind)')" "$(jq -c 'del(.kind)' "$S/register/ops.json")"
check "a closed standing goal's facts in the log are a direction's" \
  "$(bash "$R" log read --entry docs | jq -r '.facts.kind + " " + .state')" 'direction closed'
check 'goal.sh lists goals and directions, each with its kind' \
  "$(bash "$G" list | jq -r '"\(.id):\(.kind):\(.state)"' | tr '\n' ' ')" 'G-1:goal:open inbox:direction:open ops:direction:open '
check 'a ticket can serve each of them' "$(bash "$C" goals | ids)" 'G-1 inbox ops '
check 'groups: the ticket under its direction, the small item under the inbox' \
  "$(bash "$C" groups | jq -r '"\(.id)=\(.tickets | join(","))"' | tr '\n' ' ')" 'G-1= ops=AB-1 inbox=AB-2 '
check 'a goal under a direction rises to the direction' \
  "$(HIGHNESS_NOW=2026-03-05T00:00:00Z bash "$R" rises | jq -r 'select(.id == "G-1") | "\(.at) \(.goal)"')" 'person G-1'
check 'a ticket under a direction is shown under it' \
  "$(HIGHNESS_NOW=2026-03-05T00:00:00Z bash "$R" rises | jq -r 'select(.id == "AB-1") | .goal')" ops

echo '--- read again: the same, and nothing written'
a=$(reads); b=$(reads)
check 'a second read gives the same' "$b" "$a"
case "$a" in *'"kind":"goal","bar"'*) no 'no reader gives a goal with a bar' ;; *) ok 'no reader gives a goal with a bar' ;; esac
check 'reading writes to no entry and not to the log' "$(files)" "$was"

echo '--- the format'
K=$(. "$HERE/../lib/hi-lib.sh"; echo "$HI_STATE_FORMAT")
check 'the format was raised past 2, so an older copy stops' "$([ "$K" -gt 2 ] && cat "$S/FORMAT")" "$K"
# A write an older copy had begun before the format was raised lands after it.
echo '{"id":"late","kind":"goal","bar":"late","parent":"person","due":"1d","created_at":"2026-03-01T00:00:00Z"}' >"$S/register/late.json"
check 'a standing goal written after the format was raised is a direction too' "$(bash "$R" get late | jq -r .kind)" direction

echo '--- a write stores the new kind'
bash "$R" add ops '{"title":"keep main green"}'
check 'a merge into an old entry' "$(jq -r '.kind + " " + .title + " " + .created_at' "$S/register/ops.json")" 'direction keep main green 2026-03-01T00:00:00Z'
bash "$R" add new-1 '{"kind":"goal","bar":"x","parent":"person"}'
check 'the old shape given is stored as a direction' "$(jq -r .kind "$S/register/new-1.json")" direction
check 'the inbox made on first use is a direction' \
  "$(rm -rf "$S"; bash "$R" get inbox | jq -r '.kind + " " + .bar')" 'direction settle small items'

echo '--- the life of a direction'
old_state
bash "$G" drive ops 2>/dev/null
check 'a direction is not driven' "$?" 2
bash "$G" done ops 'it held' 2>/dev/null
check 'a direction is never done' "$?" 2
bash "$G" open dir-2 '{"kind":"direction","bar":"replies within a day","budget":"1h a day"}'
check 'open a direction' "$(bash "$R" get dir-2 | jq -r '.kind + " " + .parent') $(bash "$R" state dir-2 | jq -r .state)" 'direction person open'
bash "$G" open dir-3 '{"kind":"direction","bar":"x"}' --drive 2>/dev/null
check 'a direction is not opened driven' "$?:$(bash "$R" get dir-3 >/dev/null 2>&1; echo $?)" '2:1'
bash "$C" link AB-2 ops 2>/dev/null
check 'a ticket links to a direction' "$(bash "$C" get --last AB-2 | jq -r .parent)" ops
bash "$C" link AB-2 inbox 2>/dev/null
bash "$G" drop dir-2 'no longer relevant'
check 'drop closes a direction, its bar in the log' \
  "$(bash "$R" log read --entry dir-2 | tail -1 | jq -r '.state + " " + .facts.kind + " " + .facts.bar')" 'closed direction replies within a day'
bash "$G" drop inbox 'never' 2>/dev/null
check 'the inbox is never closed' "$?" 2

exit $fail
