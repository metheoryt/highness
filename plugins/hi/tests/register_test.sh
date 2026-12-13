#!/usr/bin/env bash
# register.sh: entries (add, get, list), the inbox, the log, and state computed from the log.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
R="$HERE/../lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state"

command -v jq >/dev/null || { skip 'no jq'; exit 0; }

reg() { bash "$R" "$@"; }
refused() { # <desc> <args…>: the call exits 2 and says why on stderr
  local d=$1 err rc; shift
  err=$(bash "$R" "$@" 2>&1 >/dev/null); rc=$?
  if [ "$rc" = 2 ] && [ -n "$err" ]; then _assert_ok "$d"; else _assert_bad "$d — exit $rc, stderr [$err]"; fi
}

echo '--- the inbox on first use'
assert_eq 'no state dir before' 'no' "$([ -e "$T/state" ] && echo yes || echo no)"
reg list >/dev/null
assert_eq 'first use creates the inbox, a standing goal' 'goal person 1d settle small items' \
  "$(reg get inbox | jq -r '[.kind, .parent, .due, .bar] | join(" ")')"
assert_eq 'one file per entry, under register/' 'inbox.json' "$(ls "$T/state/register")"
first=$(reg get inbox | jq -r .created_at)
reg get inbox >/dev/null
assert_eq 'a later use keeps the inbox as it is' "$first" "$(reg get inbox | jq -r .created_at)"

echo '--- add creates, then merges'
reg add T-1 '{"kind":"small-item","parent":"inbox","title":"First","pr":"https://forge/pr/1"}'
assert_status 'add creates' 0 $?
e=$(reg get T-1)
assert_eq 'id, kind, parent, unknown fields kept' 'T-1 small-item inbox First https://forge/pr/1' \
  "$(printf '%s' "$e" | jq -r '[.id, .kind, .parent, .title, .pr] | join(" ")')"
assert_eq 'due defaults to a day' '1d' "$(printf '%s' "$e" | jq -r .due)"
assert_eq 'created_at and updated_at are UTC times' 'true true' \
  "$(printf '%s' "$e" | jq -r '[(.created_at, .updated_at) | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$")] | map(tostring) | join(" ")')"
reg add T-1 '{"workspace":"/w/t1","due":"12h"}'
assert_eq 'merge keeps the old fields and adds the new' 'First /w/t1 12h small-item' \
  "$(reg get T-1 | jq -r '[.title, .workspace, .due, .kind] | join(" ")')"
assert_eq 'merge keeps created_at' "$(printf '%s' "$e" | jq -r .created_at)" "$(reg get T-1 | jq -r .created_at)"
assert_eq 'the file is pretty JSON nobody else writes' 'T-1' "$(jq -r .id "$T/state/register/T-1.json")"
assert_eq 'no tmp file left behind' '' "$(ls "$T/state/register" | grep tmp)"

echo '--- add refuses what the schema forbids'
refused 'kind is required on create' add T-2 '{"parent":"inbox"}'
refused 'an unknown kind' add T-2 '{"kind":"epic","parent":"inbox"}'
refused 'parent is required on create' add T-2 '{"kind":"small-item"}'
refused 'a parent that is no entry' add T-2 '{"kind":"small-item","parent":"nope"}'
refused 'its own parent' add T-2 '{"kind":"small-item","parent":"T-2"}'
refused 'a state field: state is computed' add T-1 '{"state":"done"}'
refused 'an id that differs from the argument' add T-1 '{"id":"T-9"}'
refused 'a due that is not a period' add T-1 '{"due":"tomorrow"}'
refused 'a non-object' add T-2 '[1]'
refused 'not JSON' add T-2 '{'
refused 'a bad id' add '../evil' '{"kind":"small-item","parent":"inbox"}'
refused 'a dot-leading id' add '.x' '{"kind":"small-item","parent":"inbox"}'
refused 'person is not an entry id' add person '{"kind":"goal","bar":"x","parent":"person"}'
refused 'a goal with neither a done criterion nor a bar' add G-0 '{"kind":"goal","parent":"person"}'
refused 'a goal with both a done criterion and a bar' add G-0 '{"kind":"goal","done_criterion":"x","bar":"y","parent":"person"}'
refused 'a standing goal with an appetite' add G-0 '{"kind":"goal","bar":"x","appetite":"2w","parent":"person"}'
refused 'a goal with an end with a budget' add G-0 '{"kind":"goal","done_criterion":"x","budget":"1h","parent":"person"}'
refused 'goal limits on a small item' add T-1 '{"plan":"x"}'
assert_eq 'a refused add writes nothing' 'inbox.json T-1.json' "$(ls "$T/state/register" | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'a refused merge leaves the entry as it was' 'small-item 12h' "$(reg get T-1 | jq -r '.kind + " " + .due')"

echo '--- goals and parent chains'
reg add G-1 '{"kind":"goal","parent":"person","title":"ship it","done_criterion":"merged","appetite":"2w","plan":"1. x"}'
assert_status 'a goal with an end' 0 $?
reg add G-2 '{"kind":"goal","parent":"person","bar":"no red CI","budget":"1h/day"}'
assert_status 'a standing goal' 0 $?
reg add J-1 '{"kind":"recurring-job","parent":"G-2","due":"1w"}'
assert_status 'a recurring job under a goal' 0 $?
reg add C-1 '{"kind":"channel","parent":"person"}'
assert_status 'a channel under the person' 0 $?
reg add S-1 '{"kind":"small-item","parent":"G-1"}'
refused 'a parent below the entry makes a loop' add G-1 '{"parent":"S-1"}'
reg add S-1 '{"parent":"inbox"}'
assert_eq 're-parenting is a merge' 'inbox' "$(reg get S-1 | jq -r .parent)"

echo '--- get and list'
reg get NONE >/dev/null 2>&1
assert_status 'get of no entry exits 1' 1 $?
assert_eq 'list: every entry, one line each, by id' 'C-1 G-1 G-2 J-1 S-1 T-1 inbox' \
  "$(reg list | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'list --kind' 'G-1 G-2 inbox' "$(reg list --kind goal | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'list --parent' 'S-1 T-1' "$(reg list --parent inbox | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'list --kind --parent' 'G-1 G-2 inbox' "$(reg list --parent person --kind goal | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
refused 'list: an unknown flag' list --nope

echo '--- the log'
assert_eq 'log read with no log' '' "$(reg log read)"
reg log append '{"kind":"report","entry":"T-1","did":"opened PR"}'
assert_status 'append a report' 0 $?
reg log append '{"kind":"feedback","text":"too long"}'
assert_status 'feedback about no entry' 0 $?
reg log append '{"kind":"decision","entry":"T-1","question":"q","picked":"A","at":"2026-01-02T03:04:05Z"}'
assert_status 'a decision keeps a given at' 0 $?
assert_eq 'one line per record, in order' 'report feedback decision' \
  "$(reg log read | jq -r .kind | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'at is added when absent' 'true' "$(reg log read --kind report | jq -r '.at | test("Z$")')"
assert_eq 'a given at is kept' '2026-01-02T03:04:05Z' "$(reg log read --kind decision | jq -r .at)"
assert_eq 'log read --entry' 'report decision' "$(reg log read --entry T-1 | jq -r .kind | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'log read --entry --kind' 'A' "$(reg log read --entry T-1 --kind decision | jq -r .picked)"
refused 'a record kind not in the three' log append '{"kind":"event"}'
refused 'a record without a kind' log append '{"entry":"T-1"}'
refused 'an entry that is no id' log append '{"kind":"report","entry":"../x"}'
refused 'a state on a report' log append '{"kind":"report","entry":"T-1","state":"done"}'
refused 'a state on a decision about no entry' log append '{"kind":"decision","state":"done"}'
refused 'a state that is no word' log append '{"kind":"decision","entry":"T-1","state":"Done!"}'
refused 'a record that is no object' log append '[1]'
refused 'log: an unknown subcommand' log erase
assert_eq 'refused records are not written' '3' "$(wc -l <"$T/state/log.jsonl" | tr -d ' ')"
assert_eq 'the log is beside register/, not in it' 'log.jsonl register' "$(ls "$T/state" | tr '\n' ' ' | sed 's/ $//')"

echo '--- state is computed, never written'
assert_eq 'no decision with a state: open since created' "open $(reg get G-1 | jq -r .created_at)" \
  "$(reg state G-1 | jq -r '.state + " " + .since')"
reg log append '{"kind":"decision","entry":"G-1","state":"driven","at":"2026-02-01T00:00:00Z"}'
reg log append '{"kind":"report","entry":"G-1","did":"step 1"}'
reg log append '{"kind":"decision","entry":"G-1","state":"parked","at":"2026-02-02T00:00:00Z"}'
reg log append '{"kind":"decision","entry":"G-2","state":"closed","at":"2026-02-03T00:00:00Z"}'
assert_eq 'state: the last decision naming one' '{"id":"G-1","state":"parked","since":"2026-02-02T00:00:00Z"}' "$(reg state G-1)"
assert_eq 'another entry is not mixed in' 'closed' "$(reg state G-2 | jq -r .state)"
assert_eq 'the entry file carries no state' 'false' "$(reg get G-1 | jq 'has("state")')"
reg state NONE >/dev/null 2>&1
assert_status 'state of no entry exits 1' 1 $?

echo '--- remove: a finished entry leaves the register'
printf '%s' '{"kind":"small-item","parent":"inbox","pr":"https://forge/pr/9","title":"old"}' | reg add R-1 -
assert_eq 'add - reads the fields from stdin' 'old' "$(reg get R-1 | jq -r .title)"
reg add R-2 '{"kind":"small-item","parent":"R-1"}'
refused 'remove: refused while another entry names it as parent' remove R-1
assert_eq 'a refused remove keeps the entry' 'old' "$(reg get R-1 | jq -r .title)"
reg remove R-2; assert_status 'remove a leaf' 0 $?
reg remove R-1; assert_status 'then its parent' 0 $?
reg get R-1 >/dev/null 2>&1; assert_status 'removed: get finds none' 1 $?
reg remove R-1 2>/dev/null; assert_status 'remove of none exits 1' 1 $?
reg add R-1 '{"kind":"small-item","parent":"inbox","title":"new"}'
assert_eq 'an id used again starts with only its new fields' 'new null' "$(reg get R-1 | jq -r '[.title, .pr] | map(tostring) | join(" ")')"
printf '%s' '{"kind":"report","entry":"R-1","big":true}' | reg log append -
assert_eq 'log append - reads the record from stdin' 'true' "$(reg log read --entry R-1 | jq -r .big)"

echo '--- finish: the finishing decision with the facts, then the entry leaves'
reg add F-1 '{"kind":"small-item","parent":"inbox","title":"fix it","pr":"https://forge/pr/1"}'
reg add F-2 '{"kind":"small-item","parent":"F-1"}'
n=$(reg log read | wc -l)
refused 'finish: refused while another entry names it as parent' finish F-1 '{"state":"done"}'
refused 'finish: a decision with no state' finish F-2 '{"result":"x"}'
refused 'finish: kind is set by finish' finish F-2 '{"state":"done","kind":"report"}'
refused 'finish: facts are set by finish' finish F-2 '{"state":"done","facts":{}}'
refused 'finish: not an object' finish F-2 '[1]'
refused 'finish: a state that is not a word' finish F-2 '{"state":"Done!"}'
assert_eq 'a refused finish writes nothing' "$n" "$(reg log read | wc -l)"
assert_eq 'and keeps the entries' 'F-1 F-2' "$(reg list --parent F-1 | jq -r .parent) $(reg get F-2 | jq -r .id)"
reg finish F-2 '{"state":"dropped","reason":"folded into F-1"}'; assert_status 'finish a leaf' 0 $?
printf '%s' '{"state":"done","result":"merged"}' | reg finish F-1 -; assert_status 'finish - reads the decision from stdin' 0 $?
assert_eq 'the decision: kind, entry, state, its own fields, the entry as facts' 'decision F-1 done merged fix it https://forge/pr/1' \
  "$(reg log read --entry F-1 | tail -1 | jq -r '[.kind, .entry, .state, .result, .facts.title, .facts.pr] | join(" ")')"
assert_eq 'it carries a time' 'true' "$(reg log read --entry F-1 | tail -1 | jq 'has("at")')"
reg get F-1 >/dev/null 2>&1; assert_status 'finished: get finds none' 1 $?
reg finish F-1 '{"state":"done"}' 2>/dev/null; assert_status 'finish of none exits 1' 1 $?
{ printf '{"kind":"goal","parent":"person","done_criterion":"x","plan":"'; head -c 200000 /dev/zero | tr '\0' a; printf '"}'; } \
  | reg add F-3 -
reg finish F-3 '{"state":"done"}'; assert_status 'finish an entry bigger than an argument' 0 $?
assert_eq 'its facts whole' '200000' "$(reg log read --entry F-3 | tail -1 | jq '.facts.plan | length')"

echo '--- usage'
refused 'no subcommand' ''
refused 'an unknown subcommand' frob

echo
printf '%d passed, %d failed\n' "$ASSERT_PASS" "$ASSERT_FAIL"
[ "$ASSERT_FAIL" -eq 0 ]
