#!/usr/bin/env bash
# One pointer kind (highness#442, step 3): a worker's ticket, linked work and a loose end are all
# kind `pointer`, told apart by what they carry. A state dir written before it holds `small-item`:
# register.sh reads it as `pointer` at every read, changes no file by reading, and never writes the
# old word again. The state below is what highness 0.1.94 wrote (format 1), its times kept.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
R="$HERE/../lib/register.sh"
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
  rm -rf "$S"; mkdir -p "$S/register"; echo 1 >"$S/FORMAT"
  echo '{"id":"inbox","kind":"goal","bar":"settle small items","parent":"person","due":"1d","created_at":"2026-03-01T00:00:00Z","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/inbox.json"
  echo '{"id":"G-1","due":"1d","created_at":"2026-03-01T00:00:00Z","parent":"person","title":"A goal","done_criterion":"done","kind":"goal","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/G-1.json"
  echo '{"id":"AB-1","due":"1d","created_at":"2026-03-01T00:00:00Z","key":"AB-1","kind":"small-item","parent":"G-1","title":"a ticket","pr":"https://forge.example/o/r/pulls/7","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/AB-1.json"
  echo '{"id":"ref-ab-2","due":"1d","created_at":"2026-03-01T00:00:00Z","kind":"small-item","parent":"G-1","title":"linked work","refs":["AB-2"],"updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/ref-ab-2.json"
  echo '{"id":"loose-1","due":"1d","created_at":"2026-03-01T00:00:00Z","kind":"small-item","parent":"inbox","title":"a loose end","session":"s1","cwd":"/w","source":"turns","updated_at":"2026-03-01T00:00:00Z"}' >"$S/register/loose-1.json"
  cat >"$S/log.jsonl" <<'L'
{"at":"2026-03-01T00:00:00Z","kind":"decision","entry":"G-1","state":"open"}
{"at":"2026-03-01T00:00:00Z","kind":"report","entry":"AB-9","crew":"close","did":"closed"}
{"at":"2026-03-01T00:00:00Z","kind":"decision","entry":"AB-9","crew":"closed","state":"closed","facts":{"id":"AB-9","due":"1d","created_at":"2026-02-01T00:00:00Z","key":"AB-9","kind":"small-item","parent":"inbox","title":"closed one","updated_at":"2026-03-01T00:00:00Z"}}
L
}
files() { cat "$S"/register/*.json "$S/log.jsonl" | cksum; }
# Every read a reader makes, in one text.
reads() {
  export HIGHNESS_NOW=2026-03-05T00:00:00Z
  bash "$R" list; bash "$R" get AB-1; bash "$R" state loose-1; bash "$R" rises; bash "$R" log read
  bash "$C" list --last; bash "$C" get --last --any AB-9; bash "$C" goals; bash "$C" groups
  unset HIGHNESS_NOW
}

echo '--- a state written before reads as pointers'
old_state; was=$(files)
check 'every old entry is a pointer' "$(bash "$R" list --kind pointer | jq -r .id | tr '\n' ' ')" 'AB-1 loose-1 ref-ab-2 '
check 'a goal stays a goal' "$(bash "$R" list --kind goal | jq -r .id | tr '\n' ' ')" 'G-1 inbox '
check 'the old kind asked for finds the same' "$(bash "$R" list --kind small-item | jq -r .id | tr '\n' ' ')" 'AB-1 loose-1 ref-ab-2 '
check 'get: a pointer' "$(bash "$R" get AB-1 | jq -r .kind)" pointer
check 'everything but the kind is as it was' "$(bash "$R" get loose-1 | jq -c 'del(.kind)')" "$(jq -c 'del(.kind)' "$S/register/loose-1.json")"
check 'the open tickets' "$(bash "$C" list --last | jq -r .key)" AB-1
check 'a ticket is not taken for a task worker' "$(bash "$C" get --last AB-1 | jq -r 'has("worker_kind")')" false
check "a closed ticket's facts in the log" "$(bash "$C" get --last --any AB-9 | jq -r '.kind + " " + .title')" 'pointer closed one'
check "a record's own kind is untouched" "$(bash "$R" log read | jq -r .kind | tr '\n' ' ')" 'decision report decision '
check 'the undecided loose end rises, linked work does not' \
  "$(HIGHNESS_NOW=2026-03-05T00:00:00Z bash "$R" rises | jq -r 'select(.kind == "pointer") | "\(.id):\(.why | join("+"))"' | tr '\n' ' ')" 'AB-1:missed loose-1:undecided '
check 'groups: linked work under its goal' \
  "$(bash "$C" groups | jq -r 'select(.id == "G-1") | "\(.tickets | join(",")) \([.items[].entry] | join(","))"')" 'AB-1 ref-ab-2'

echo '--- read again: the same, and nothing written'
a=$(reads); b=$(reads)
check 'a second read gives the same' "$b" "$a"
case "$a" in *small-item*) no 'no reader says small-item' ;; *) ok 'no reader says small-item' ;; esac
check 'reading writes to no entry and not to the log' "$(files)" "$was"

echo '--- the format'
K=$(. "$HERE/../lib/hi-lib.sh"; echo "$HI_STATE_FORMAT")
check 'the format was raised, so an older copy stops' "$([ "$K" -gt 1 ] && cat "$S/FORMAT")" "$K"
# A write an older copy had begun before the format was raised lands after it.
echo '{"id":"late","due":"1d","created_at":"2026-03-01T00:00:00Z","kind":"small-item","parent":"inbox","title":"late"}' >"$S/register/late.json"
check 'an old entry written after the format was raised is a pointer too' "$(bash "$R" get late | jq -r .kind)" pointer

echo '--- a write stores the new kind'
bash "$R" add AB-1 '{"title":"renamed"}'
check 'a merge into an old entry' "$(jq -r '.kind + " " + .title + " " + .created_at' "$S/register/AB-1.json")" 'pointer renamed 2026-03-01T00:00:00Z'
bash "$R" add new-1 '{"kind":"small-item","parent":"inbox"}'
check 'the old word given is stored as pointer' "$(jq -r .kind "$S/register/new-1.json")" pointer
bash "$C" record AB-3 '{"title":"old caller","kind":"small-item"}'
check 'record takes it too' "$(jq -r '.kind + " " + (.worker_kind // "none")' "$S/register/AB-3.json")" 'pointer none'
bash "$R" finish loose-1 '{"state":"dropped"}'
check 'the finishing decision keeps a pointer' "$(tail -1 "$S/log.jsonl" | jq -r '.facts.kind + " " + .facts.title')" 'pointer a loose end'

echo '--- linked work written before joins its ticket'
old_state
bash "$C" record AB-2 '{"title":"started"}'
check 'the ticket takes the goal and the refs' "$(bash "$C" get --last AB-2 | jq -r '"\(.kind) \(.parent) \(.refs | join(","))"')" 'pointer G-1 AB-2'
check 'the linked entry left as joined' "$(bash "$R" log read --entry ref-ab-2 | jq -r '"\(.state) \(.ticket) \(.facts.kind)"')" 'joined AB-2 pointer'
bash "$C" link https://forge.example/o/r/issues/5 G-1 2>/dev/null
check 'new linked work is a pointer' "$(jq -r 'select(.refs[0] == "https://forge.example/o/r/issues/5") | .kind' "$S"/register/ref-*.json)" pointer

exit $fail
