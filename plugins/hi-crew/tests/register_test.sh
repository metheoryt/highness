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
assert_eq 'first use creates the inbox, a direction' 'direction person 1d settle small items' \
  "$(reg get inbox | jq -r '[.kind, .parent, .due, .bar] | join(" ")')"
assert_eq 'one file per entry, under register/' 'inbox.json' "$(ls "$T/state/register")"
first=$(reg get inbox | jq -r .created_at)
reg get inbox >/dev/null
assert_eq 'a later use keeps the inbox as it is' "$first" "$(reg get inbox | jq -r .created_at)"

echo '--- add creates, then merges'
reg add T-1 '{"kind":"pointer","parent":"inbox","title":"First","pr":"https://forge/pr/1"}'
assert_status 'add creates' 0 $?
e=$(reg get T-1)
assert_eq 'id, kind, parent, unknown fields kept' 'T-1 pointer inbox First https://forge/pr/1' \
  "$(printf '%s' "$e" | jq -r '[.id, .kind, .parent, .title, .pr] | join(" ")')"
assert_eq 'due defaults to a day' '1d' "$(printf '%s' "$e" | jq -r .due)"
assert_eq 'created_at and updated_at are UTC times' 'true true' \
  "$(printf '%s' "$e" | jq -r '[(.created_at, .updated_at) | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$")] | map(tostring) | join(" ")')"
reg add T-1 '{"workspace":"/w/t1","due":"12h"}'
assert_eq 'merge keeps the old fields and adds the new' 'First /w/t1 12h pointer' \
  "$(reg get T-1 | jq -r '[.title, .workspace, .due, .kind] | join(" ")')"
assert_eq 'merge keeps created_at' "$(printf '%s' "$e" | jq -r .created_at)" "$(reg get T-1 | jq -r .created_at)"
assert_eq 'no tmp file left behind' '' "$(ls "$T/state/register" | grep tmp)"

echo '--- add refuses what the schema forbids'
refused 'kind is required on create' add T-2 '{"parent":"inbox"}'
refused 'an unknown kind' add T-2 '{"kind":"epic","parent":"inbox"}'
refused 'parent is required on create' add T-2 '{"kind":"pointer"}'
refused 'a parent that is no entry' add T-2 '{"kind":"pointer","parent":"nope"}'
refused 'its own parent' add T-2 '{"kind":"pointer","parent":"T-2"}'
refused 'a state field: state is computed' add T-1 '{"state":"done"}'
refused 'an id that differs from the argument' add T-1 '{"id":"T-9"}'
refused 'a due that is not a period' add T-1 '{"due":"tomorrow"}'
refused 'a non-object' add T-2 '[1]'
refused 'not JSON' add T-2 '{'
refused 'a bad id' add '../evil' '{"kind":"pointer","parent":"inbox"}'
refused 'a dot-leading id' add '.x' '{"kind":"pointer","parent":"inbox"}'
refused 'person is not an entry id' add person '{"kind":"direction","bar":"x","parent":"person"}'
refused 'a goal with no done criterion' add G-0 '{"kind":"goal","parent":"person"}'
refused 'a goal with a done criterion and a bar' add G-0 '{"kind":"goal","done_criterion":"x","bar":"y","parent":"person"}'
refused 'a goal with a budget' add G-0 '{"kind":"goal","done_criterion":"x","budget":"1h","parent":"person"}'
refused 'a direction with no bar' add G-0 '{"kind":"direction","parent":"person"}'
refused 'a direction with a done criterion' add G-0 '{"kind":"direction","bar":"x","done_criterion":"y","parent":"person"}'
refused 'a direction with an appetite' add G-0 '{"kind":"direction","bar":"x","appetite":"2w","parent":"person"}'
refused 'a direction with a plan' add G-0 '{"kind":"direction","bar":"x","plan":"1. y","parent":"person"}'
refused 'goal limits on a pointer' add T-1 '{"plan":"x"}'
assert_eq 'a refused add writes nothing' 'inbox.json T-1.json' "$(ls "$T/state/register" | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'a refused merge leaves the entry as it was' 'pointer 12h' "$(reg get T-1 | jq -r '.kind + " " + .due')"

echo '--- goals and parent chains'
reg add G-1 '{"kind":"goal","parent":"person","title":"ship it","done_criterion":"merged","appetite":"2w","plan":"1. x"}'
reg add G-2 '{"kind":"direction","parent":"person","bar":"no red CI","budget":"1h/day"}'
reg add J-1 '{"kind":"recurring-job","parent":"G-2","due":"1w"}'
refused 'a channel is no record of the register' add C-1 '{"kind":"channel","parent":"person"}'
reg add S-1 '{"kind":"pointer","parent":"G-1"}'
refused 'a parent below the entry makes a loop' add G-1 '{"parent":"S-1"}'
reg add S-1 '{"parent":"inbox"}'
assert_eq 're-parenting is a merge' 'inbox' "$(reg get S-1 | jq -r .parent)"

echo '--- get and list'
reg get NONE >/dev/null 2>&1
assert_status 'get of no entry exits 1' 1 $?
assert_eq 'list: every entry, one line each, by id' 'G-1 G-2 J-1 S-1 T-1 inbox' \
  "$(reg list | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'list --kind' 'G-1' "$(reg list --kind goal | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'list --parent' 'S-1 T-1' "$(reg list --parent inbox | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'list --kind direction' 'G-2 inbox' "$(reg list --kind direction | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'list --kind --parent' 'G-1' "$(reg list --parent person --kind goal | jq -r .id | tr '\n' ' ' | sed 's/ $//')"
refused 'list: an unknown flag' list --nope

echo '--- the log'
assert_eq 'log read with no log' '' "$(reg log read)"
reg log append '{"kind":"report","entry":"T-1","did":"opened PR"}'
assert_status 'append a report' 0 $?
reg log append '{"kind":"feedback","text":"too long"}'
reg log append '{"kind":"decision","entry":"T-1","question":"q","picked":"A","at":"2026-01-02T03:04:05Z"}'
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
assert_eq 'the log is beside register/ (and the state format), not in it' 'FORMAT log.jsonl register' "$(ls "$T/state" | tr '\n' ' ' | sed 's/ $//')"

echo '--- state is computed, never written'
assert_eq 'no decision with a state: open since created' "open $(reg get G-1 | jq -r .created_at)" \
  "$(reg state G-1 | jq -r '.state + " " + .since')"
reg log append '{"kind":"decision","entry":"G-1","state":"driven","at":"2026-02-01T00:00:00Z"}'
reg log append '{"kind":"report","entry":"G-1","did":"step 1"}'
reg log append '{"kind":"decision","entry":"G-1","state":"parked","at":"2026-02-02T00:00:00Z"}'
reg log append '{"kind":"decision","entry":"G-2","state":"closed","at":"2026-02-03T00:00:00Z"}'
assert_eq 'state: the last decision naming one' '{"id":"G-1","state":"parked","since":"2026-02-02T00:00:00Z"}' "$(reg state G-1 | jq -c '{id, state, since}')"
assert_eq 'another entry is not mixed in' 'closed' "$(reg state G-2 | jq -r .state)"
assert_eq 'the entry file carries no state' 'false' "$(reg get G-1 | jq 'has("state")')"
reg state NONE >/dev/null 2>&1
assert_status 'state of no entry exits 1' 1 $?

echo '--- remove: a finished entry leaves the register'
printf '%s' '{"kind":"pointer","parent":"inbox","pr":"https://forge/pr/9","title":"old"}' | reg add R-1 -
assert_eq 'add - reads the fields from stdin' 'old' "$(reg get R-1 | jq -r .title)"
reg add R-2 '{"kind":"pointer","parent":"R-1"}'
refused 'remove: refused while another entry names it as parent' remove R-1
assert_eq 'a refused remove keeps the entry' 'old' "$(reg get R-1 | jq -r .title)"
reg remove R-2; assert_status 'remove a leaf' 0 $?
reg remove R-1; assert_status 'then its parent' 0 $?
reg get R-1 >/dev/null 2>&1; assert_status 'removed: get finds none' 1 $?
reg remove R-1 2>/dev/null; assert_status 'remove of none exits 1' 1 $?
reg add R-1 '{"kind":"pointer","parent":"inbox","title":"new"}'
assert_eq 'an id used again starts with only its new fields' 'new null' "$(reg get R-1 | jq -r '[.title, .pr] | map(tostring) | join(" ")')"
printf '%s' '{"kind":"report","entry":"R-1","big":true}' | reg log append -
assert_eq 'log append - reads the record from stdin' 'true' "$(reg log read --entry R-1 | jq -r .big)"

echo '--- finish: the finishing decision with the facts, then the entry leaves'
reg add F-1 '{"kind":"pointer","parent":"inbox","title":"fix it","pr":"https://forge/pr/1"}'
reg add F-2 '{"kind":"pointer","parent":"F-1"}'
n=$(reg log read | wc -l)
refused 'finish: refused while another entry names it as parent' finish F-1 '{"state":"done"}'
refused 'finish: a decision with no state' finish F-2 '{"result":"x"}'
refused 'finish: kind is set by finish' finish F-2 '{"state":"done","kind":"report"}'
refused 'finish: entry is set by finish, or the decision lands on another entry' finish F-2 '{"state":"done","entry":"F-1"}'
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

echo '--- dues: reported_at, owed_at, missed, computed at read'
dues() { HIGHNESS_NOW=$1 reg state "$2" | jq -r '[.reported_at, .owed_at, .missed] | map(tostring) | join(" ")'; }
reg add D-1 '{"kind":"pointer","parent":"inbox","created_at":"2026-03-01T00:00:00Z"}'
assert_eq 'no report: reported at creation, owed a due later, none missed before it' \
  '2026-03-01T00:00:00Z 2026-03-02T00:00:00Z 0' "$(dues 2026-03-01T12:00:00Z D-1)"
assert_eq 'at owed_at: none missed' '0' "$(dues 2026-03-02T00:00:00Z D-1 | cut -d' ' -f3)"
assert_eq 'a second past owed_at: still none (missed counts whole dues)' '0' "$(dues 2026-03-02T00:00:01Z D-1 | cut -d' ' -f3)"
assert_eq 'one whole due past owed_at: one missed' '1' "$(dues 2026-03-03T00:00:00Z D-1 | cut -d' ' -f3)"
assert_eq 'several dues missed, the part due not counted' '4' "$(dues 2026-03-06T23:00:00Z D-1 | cut -d' ' -f3)"
reg log append '{"kind":"report","entry":"D-1","at":"2026-03-05T06:00:00Z","did":"step 1"}'
assert_eq 'one report: reported at it, owed a due later' \
  '2026-03-05T06:00:00Z 2026-03-06T06:00:00Z 0' "$(dues 2026-03-06T05:00:00Z D-1)"
reg log append '{"kind":"report","entry":"D-1","at":"2026-03-04T00:00:00Z","did":"migrated"}'
reg log append '{"kind":"report","entry":"D-2","at":"2026-03-09T00:00:00Z"}'
reg log append '{"kind":"decision","entry":"D-1","state":"driven","at":"2026-03-09T00:00:00Z"}'
assert_eq 'the latest report counts, not the last line; other entries and decisions do not' \
  '2026-03-05T06:00:00Z' "$(dues 2026-03-06T05:00:00Z D-1 | cut -d' ' -f1)"
reg log append '{"kind":"report","entry":"D-1","at":"2026-03-07T00:00:00Z","result":"half done"}'
assert_eq 'a report with an unconfirmed result is filed: it counts' '2026-03-07T00:00:00Z' \
  "$(dues 2026-03-07T01:00:00Z D-1 | cut -d' ' -f1)"
reg add D-h '{"kind":"pointer","parent":"inbox","due":"6h","created_at":"2026-03-01T00:00:00Z"}'
assert_eq 'due in hours' '2026-03-01T06:00:00Z 2' "$(dues 2026-03-01T19:00:00Z D-h | cut -d' ' -f2,3)"
reg add D-d '{"kind":"pointer","parent":"inbox","due":"3d","created_at":"2026-03-01T00:00:00Z"}'
assert_eq 'due in days' '2026-03-04T00:00:00Z 1' "$(dues 2026-03-09T00:00:00Z D-d | cut -d' ' -f2,3)"
reg add D-w '{"kind":"pointer","parent":"inbox","due":"2w","created_at":"2026-03-01T00:00:00Z"}'
assert_eq 'due in weeks' '2026-03-15T00:00:00Z 3' "$(dues 2026-04-26T00:00:00Z D-w | cut -d' ' -f2,3)"
reg log append '{"kind":"report","entry":"D-r","at":"2026-03-10T00:00:00Z"}'
reg add D-r '{"kind":"pointer","parent":"inbox","created_at":"2026-03-20T00:00:00Z"}'
assert_eq 'a reused id: a report from before its creation does not count' '2026-03-20T00:00:00Z' \
  "$(dues 2026-03-20T01:00:00Z D-r | cut -d' ' -f1)"
reg add D-x '{"kind":"pointer","parent":"inbox","created_at":"not a time"}'
assert_eq 'an entry whose time does not parse: null dues' 'null null null' "$(dues 2026-03-20T01:00:00Z D-x)"
assert_eq 'and the others still list' '2026-03-07T00:00:00Z' \
  "$(HIGHNESS_NOW=2026-03-07T01:00:00Z reg list | jq -r 'select(.id == "D-1") | .reported_at')"
assert_eq 'list: every entry carries its dues' 'true' \
  "$(reg list | jq -s 'all(has("reported_at") and has("owed_at") and has("missed"))')"
assert_eq 'list and state agree' "$(HIGHNESS_NOW=2026-03-09T00:00:00Z reg state D-d | jq -c '{reported_at, owed_at, missed}')" \
  "$(HIGHNESS_NOW=2026-03-09T00:00:00Z reg list --kind pointer | jq -c 'select(.id == "D-d") | {reported_at, owed_at, missed}')"
assert_eq 'get is the stored entry: no dues' 'false' "$(reg get D-1 | jq 'has("reported_at") or has("owed_at") or has("missed")')"
refused 'add refuses reported_at: it is computed' add D-1 '{"reported_at":"2026-03-01T00:00:00Z"}'
refused 'add refuses owed_at' add D-1 '{"owed_at":"2026-03-01T00:00:00Z"}'
refused 'add refuses missed' add D-1 '{"missed":0}'
HIGHNESS_NOW=yesterday reg state D-1 >/dev/null 2>&1; assert_status 'a clock that is no UTC time is refused' 2 $?

echo '--- report fields: did, skipped, result, confirmed_by'
reg log append '{"kind":"report","entry":"D-1","did":"merged #12","skipped":"docs","result":"PR merged","confirmed_by":"forge"}'
assert_eq 'the fields are kept as given' 'merged #12|docs|PR merged|forge' \
  "$(reg log read --entry D-1 --kind report | tail -1 | jq -r '[.did, .skipped, .result, .confirmed_by] | join("|")')"
reg log append '{"kind":"report","entry":"D-1","result":"done, I think"}'
assert_status 'a result with no confirmed_by is filed, unconfirmed' 0 $?
reg log append '{"kind":"decision","entry":"D-1","state":"done","result":"merged"}'
assert_status 'a decision may still carry a result' 0 $?
refused 'confirmed_by with no result' log append '{"kind":"report","entry":"D-1","confirmed_by":"exit"}'
refused 'confirmed_by that is no lowercase word' log append '{"kind":"report","result":"ok","confirmed_by":"The Forge"}'
refused 'confirmed_by on a decision' log append '{"kind":"decision","result":"ok","confirmed_by":"forge"}'
refused 'did on feedback' log append '{"kind":"feedback","did":"x"}'
refused 'a time that is not text: it would settle no due' log append '{"kind":"report","entry":"D-1","at":5}'
refused 'did that is not text' log append '{"kind":"report","did":["a","b"]}'
refused 'a result on a report that is not text' log append '{"kind":"report","result":{"ok":true}}'

echo '--- an id never leads out of the register'
# <state>/out.json and <state>/register/a/: with a slash let through, the ids below name a real file.
mkdir -p "$T/state/register/a"; echo '{"id":"out","kind":"pointer","parent":"inbox"}' >"$T/state/out.json"
for id in ../out a/../../out; do
  refused "get $id" get "$id"
  refused "state $id" state "$id"
  refused "remove $id" remove "$id"
  refused "finish $id" finish "$id" '{"state":"done"}'
  refused "add $id" add "$id" '{"title":"x"}'
  refused "$id as a parent" add T-2 "{\"kind\":\"pointer\",\"parent\":\"$id\"}"
done
refused 'an empty id' add '' '{"kind":"pointer","parent":"inbox"}'
assert_eq 'the file outside is as it was' '{"id":"out","kind":"pointer","parent":"inbox"}' "$(cat "$T/state/out.json" 2>&1)"
rm -rf "$T/state/register/a" "$T/state/out.json"

echo '--- what cannot be read or written is said, and nothing is lost'
# Each case in a state dir of its own: a damaged file would fail every later case.
export HIGHNESS_STATE="$T/hurt"
reg add E-1 '{"kind":"pointer","parent":"inbox","title":"kept"}'
ln "$T/hurt/register/E-1.json" "$T/before"
reg add E-1 '{"title":"changed"}'
assert_eq 'an entry is replaced whole, never written in place' 'kept changed' "$(jq -r .title "$T/before") $(reg get E-1 | jq -r .title)"
: >"$T/hurt/register/E-0.json"
refused 'add to an entry that does not read' add E-0 '{"kind":"pointer","parent":"inbox","due":"1d"}'
assert_eq 'it is not written over' '0' "$(wc -c <"$T/hurt/register/E-0.json" | tr -d ' ')"
printf '{"kind":"poi' >"$T/hurt/register/E-0.json"
refused 'finish of an entry that does not read' finish E-0 '{"state":"done"}'
out=$(reg list 2>"$T/err"); assert_eq 'list: the entry that does not read hides no other' '0 E-1' "$? $(printf '%s\n' "$out" | jq -r .id | grep E-)"
assert_eq 'and is named' '1' "$(grep -c 'cannot read .*register/E-0.json' "$T/err")"
assert_eq 'unread: its file' "$T/hurt/register/E-0.json" "$(reg unread)"
assert_eq 'it stays, and no decision is logged' '{"kind":"poi 0' "$(cat "$T/hurt/register/E-0.json") $(reg log read | wc -l | tr -d ' ')"
rm "$T/hurt/register/E-0.json"
mkdir "$T/hurt/log.jsonl"
refused 'finish with a log that cannot be written' finish E-1 '{"state":"done"}'
assert_eq 'the entry stays' 'changed' "$(reg get E-1 | jq -r .title)"
rmdir "$T/hurt/log.jsonl"; printf '{"kind":"repo\n' >"$T/hurt/log.jsonl"
refused 'list with a damaged log: no dues made up' list
refused 'state with a damaged log' state E-1
refused 'rises with a damaged log: never "nothing has risen"' rises
rm "$T/hurt/log.jsonl"; chmod 500 "$T/hurt/register"
if [ -w "$T/hurt/register" ]; then skip 'a register that cannot be written: root writes anywhere'
else
  refused 'add that could not be written' add E-1 '{"title":"lost"}'
  refused 'remove that could not delete' remove E-1
  refused 'finish that logged its decision and could not delete' finish E-1 '{"state":"done"}'
fi
chmod 700 "$T/hurt/register"
export HIGHNESS_STATE="$T/state"

echo '--- usage'
refused 'no subcommand' ''
refused 'an unknown subcommand' frob

echo
printf '%d passed, %d failed\n' "$ASSERT_PASS" "$ASSERT_FAIL"
[ "$ASSERT_FAIL" -eq 0 ]
