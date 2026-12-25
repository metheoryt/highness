# _caps.sh — the shared start of the caps*_test.sh files (lib/caps.sh, highness#666), over _pass.sh: the watch starts
# labelled tickets by itself, and only a cap can hold one here.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"
export HI_NO_BIND=1
Q='{"title":"Which store","text":"The parser needs a store.","takes":"minute","undoable":true,"depends_on":[],
  "points":[{"question":"A or B?","options":[{"name":"A","loses":"speed","leans_on":"values.md, Small"},{"name":"B","loses":"a table","leans_on":"no rule: speed vs one part"}],
  "recommended":"A","doubt":"I did not measure it.","shows":"A slow page."}]}'
echo '{"body":"Take A","points":[{"question":"A or B?","took":"option","picked":"A","reply":"A"}]}' >"$T/reply"
echo '{"title":"Drop it","text":"Nothing reads it.","undoable":false,"depends_on":[]}' >"$T/it.json"; echo 'echo ran' >"$T/step.sh"
G="$HERE/../../hi/lib/goal.sh"
# slots enough that the workers that ask never hold the last one: only a cap can hold a start here.
busy() { alone '.crew.autostart.max_active = 30'; bash "$C" hold-runs; R=$(prun); printf '%s\n1800\n' "$(date +%s)" >"$S/rise-check"; }
auto() { bash "$C" autostart >/dev/null 2>&1; }   # the part of a look that starts tickets
worker() { tkt "$1" "$R" open; bash "$C" record "$1" '{"asks":"file"}'; } # <KEY>: a ticket with a live worker
ask() { [ -f "$T/state/register/$1.json" ] || worker "$1"; printf '%s' "$Q" | jq --arg t "${2:-minute}" '.takes = $t' >"$T/q.json"; bash "$C" ask "$1" "$T/q.json" >/dev/null 2>"$T/err" || cat "$T/err"; }
first() { box | awk -v k="$1" '$4 == k { print $1; exit }'; }
ready() { : >"$CANDS"; for k in "$@"; do echo "{\"key\":\"$k\",\"title\":\"New\",\"url\":\"https://t/$k\",\"created\":\"2026-01-01\"}" >>"$CANDS"; done; }
new() { grep -o 'N-[0-9]*' "$T/starts" 2>/dev/null | sort -u | tr '\n' ' '; }   # the new tickets started
dry() { bash "$C" autostart --dry-run 2>/dev/null; }
