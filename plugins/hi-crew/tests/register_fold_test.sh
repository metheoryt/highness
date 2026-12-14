#!/usr/bin/env bash
# crew.sh on hi's register: a state dir in the old layout (crew/<KEY>.json, crew/closed/<KEY>.<stamp>.json,
# crew/choices.jsonl) is folded into the register and the log on the first call, the originals
# moved aside; a ticket closes and opens again clean; a file an older hi-crew writes later is folded
# too; a second fold writes nothing twice.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

S="$T/state/crew"; mkdir -p "$S/closed" "$S/specs"
# A-1: closed twice, open again now. B-2: closed once. R-3: a review worker, hi-crew's old `kind`.
echo '{"key":"A-1","title":"first","dispatch":"ctx_a1","pr":"https://f/pr/1","created_at":"2026-01-01T00:00:00Z"}' >"$S/closed/A-1.20260102T000000Z.json"
echo '{"key":"A-1","title":"second","dispatch":"ctx_a2","pr":"https://f/pr/2","created_at":"2026-02-01T00:00:00Z"}' >"$S/closed/A-1.20260202T000000Z.json"
echo '{"key":"A-1","title":"third","dispatch":"ctx_a3","created_at":"2026-03-01T00:00:00Z"}' >"$S/A-1.json"
echo '{"key":"B-2","title":"bee","dispatch":"ctx_b2","created_at":"2026-01-05T00:00:00Z"}' >"$S/closed/B-2.20260106T120000Z.json"
echo '{"key":"R-3","kind":"review","title":"review #3","dispatch":"ctx_r3","created_at":"2026-03-02T00:00:00Z"}' >"$S/R-3.json"
printf '%s\n' '{"key":"A-1","at":"2026-01-01T10:00:00Z","question":"q1","took":"option","picked":"A","recommended":"A"}' \
  '{"key":"B-2","at":"2026-01-05T10:00:00Z","question":"q2","took":"own","picked":"mine"}' >"$S/choices.jsonl"
echo 'spec' >"$S/specs/A-1.md"

echo '--- the first call folds the old layout in'
check 'list: the open tickets' "$(bash "$C" list | jq -r .key | tr '\n' ' ')" 'A-1 R-3 '
check 'nothing left at the old paths' "$(ls "$S"/*.json "$S"/closed/*.json "$S/choices.jsonl" 2>/dev/null | wc -l | tr -d ' ')" 0
check 'the originals moved aside, whole' \
  "$(find "$S/pre-register" -type f | sed 's|.*/pre-register/[^/]*/||' | LC_ALL=C sort | tr '\n' ' ')" \
  'A-1.json R-3.json choices.jsonl closed/A-1.20260102T000000Z.json closed/A-1.20260202T000000Z.json closed/B-2.20260106T120000Z.json '
check "hi-crew's own files stay" "$(cat "$S/specs/A-1.md")" spec
check 'open facts: a small item in the inbox, its own created_at' \
  "$(bash "$C" get A-1 | jq -r '[.kind, .parent, .title, .created_at, (.pr // "-")] | join(" ")')" 'small-item inbox third 2026-03-01T00:00:00Z -'
check "a worker's own kind is worker_kind" "$(bash "$C" get R-3 | jq -r '.kind + " " + .worker_kind')" 'small-item review'
check 'a closed ticket is not open' "$(bash "$C" get B-2 >/dev/null 2>&1 && echo open || echo closed)" closed
check 'a closed ticket has no entry: the register holds the open ones and the inbox' \
  "$(LC_ALL=C ls "$T/state/register" | tr '\n' ' ')" 'A-1.json R-3.json inbox.json '
check 'get --any: the closed facts' "$(bash "$C" get --any B-2 | jq -r .title)" bee
check 'each closed copy is a close decision at its own time, oldest first' \
  "$(jq -r 'select(.crew == "closed") | "\(.entry) \(.at) \(.facts.title)"' "$T/state/log.jsonl" | tr '\n' ',')" \
  'A-1 2026-01-02T00:00:00Z first,B-2 2026-01-06T12:00:00Z bee,A-1 2026-02-02T00:00:00Z second,'
check 'choices read back as before' "$(bash "$C" choices | jq -r '"\(.key) \(.at) \(.picked) \(.as_recommended)"' | tr '\n' ',')" \
  'A-1 2026-01-01T10:00:00Z A true,B-2 2026-01-05T10:00:00Z mine null,'
check 'choices of one ticket' "$(bash "$C" choices B-2 | jq -r .question)" q2
check 'a choice carries no state' "$(jq -r 'select(.crew == "choice") | has("state")' "$T/state/log.jsonl" | sort -u)" false

echo '--- a second call folds nothing twice'
n=$(wc -l <"$T/state/log.jsonl")
bash "$C" list >/dev/null; bash "$C" choices >/dev/null
check 'the log did not grow' "$(wc -l <"$T/state/log.jsonl")" "$n"

echo '--- close, and a key opened again starts clean'
bash "$C" record A-1 '{"pr":"https://f/pr/3","retro_at":"x"}'
bash "$C" close A-1 2>/dev/null
check 'closed: out of the list' "$(bash "$C" list | jq -r .key | tr '\n' ' ')" 'R-3 '
check 'closed: its entry is gone' "$([ -e "$T/state/register/A-1.json" ] && echo kept || echo gone)" gone
check 'closed: get --any reads the last facts' "$(bash "$C" get --any A-1 | jq -r .pr)" 'https://f/pr/3'
check 'closed: its facts on the close decision' "$(jq -r 'select(.crew == "closed" and .entry == "A-1") | .facts.pr' "$T/state/log.jsonl" | tail -1)" 'https://f/pr/3'
bash "$C" record A-1 '{"title":"fourth","dispatch":"ctx_a4"}'
check 'opened again: only its new facts' "$(bash "$C" get A-1 | jq -r '[.title, .dispatch, (.pr // "-"), (.retro_at // "-")] | join(" ")')" 'fourth ctx_a4 - -'
check 'opened again: open' "$(bash "$HERE/../../hi/lib/register.sh" state A-1 | jq -r .state)" open
bash "$C" record A-1 '{"parent":"no-such-goal"}' 2>/dev/null
check 'a parent must be an entry' "$?" 2
bash "$C" record A-1 '{"kind":"review"}' 2>"$T/err"
check 'kind is the entry'"'"'s: refused' "$?" 2
case "$(cat "$T/err")" in *worker_kind*) ok 'the refusal names worker_kind' ;; *) no "the refusal names worker_kind: $(cat "$T/err")" ;; esac

echo '--- an older hi-crew writing the old paths later is folded on the next call'
echo '{"key":"C-4","title":"late","dispatch":"ctx_c4"}' >"$S/C-4.json"
echo '{"key":"C-4","at":"2026-04-01T00:00:00Z","question":"q4","took":"option","picked":"B"}' >>"$S/choices.jsonl"
check 'its facts are read' "$(bash "$C" get C-4 | jq -r .title)" late
check 'its choice is read' "$(bash "$C" choices C-4 | jq -r .picked)" B
check 'two folds, two folders aside' "$(ls "$S/pre-register" | wc -l | tr -d ' ')" 2

echo '--- a choice line with no ticket key stays aside, said once'
echo '{"key":"bad key","question":"q5"}' >"$S/choices.jsonl"
bash "$C" choices >/dev/null 2>"$T/err"
case "$(cat "$T/err")" in *choices.refused.jsonl*) ok 'refused lines: said' ;; *) no "refused lines: said: $(cat "$T/err")" ;; esac
check 'refused lines: kept beside the originals' "$(cat "$S"/pre-register/*/choices.refused.jsonl | jq -r .question)" q5
check 'refused lines: not tried again' "$([ -f "$S/choices.jsonl" ] && echo again || echo no)" no

echo '--- a fold that cannot finish stops the command, and the old files stay'
echo '{"key":"D-5","title":"waits"}' >"$S/D-5.json"
mkdir "$S/fold.lock"
HI_FOLD_WAIT_TENTHS=3 bash "$C" list >/dev/null 2>"$T/err"
check 'another fold holds the lock: list exits 2' "$?" 2
check 'and the file stays for the next call' "$([ -f "$S/D-5.json" ] && echo kept)" kept
rmdir "$S/fold.lock"
echo 'not json' >"$S/closed/D-5.20260401T000000Z.json"
bash "$C" list >/dev/null 2>&1
check 'a closed copy that does not parse: list exits 2' "$?" 2
check 'and nothing of it moved' "$(ls "$S/D-5.json" "$S/closed/D-5.20260401T000000Z.json" 2>/dev/null | wc -l | tr -d ' ')" 2
check 'no lock left behind' "$([ -d "$S/fold.lock" ] && echo left || echo none)" none
rm -f "$S/closed/D-5.20260401T000000Z.json"
check 'fixed, the next call folds it' "$(bash "$C" get D-5 | jq -r .title)" waits

echo '--- the plugin cache: the highest version of hi'
M="$T/cache/mk"; mkdir -p "$M/hi-crew/abc123" "$M/hi/0.1.9/lib" "$M/hi/0.1.35/lib"
cp -r "$HERE/../lib" "$M/hi-crew/abc123/lib"
cp "$HERE/../../hi/lib/register.sh" "$HERE/../../hi/lib/hi-lib.sh" "$M/hi/0.1.35/lib/"
printf '#!/usr/bin/env bash\necho "old hi" >&2; exit 2\n' >"$M/hi/0.1.9/lib/register.sh"
check 'cache layout: 0.1.35 over 0.1.9' "$(bash "$M/hi-crew/abc123/lib/crew.sh" get R-3 2>&1 | jq -r .key 2>/dev/null)" R-3

echo '--- without hi, facts commands say what is missing'
out=$(HI_REGISTER_SH=/nonexistent bash -c 'cp -r "$0" "$1"' "$HERE/../lib" "$T/lone-lib" 2>&1; bash "$T/lone-lib/crew.sh" list 2>&1); rc=$?
check 'no register.sh: exit 2' "$rc" 2
case "$out" in *'install the hi plugin'*) ok 'no register.sh: says to install hi' ;; *) no "no register.sh: says to install hi: $out" ;; esac

exit $fail
