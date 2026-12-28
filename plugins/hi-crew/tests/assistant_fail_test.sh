#!/usr/bin/env bash
# A look with no result hides no question (_assistant.sh); and `consider`, for a question that is no worker's.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_assistant.sh"

echo '--- no result: the person gets it as it was'
new; says .; touch "$T/broken"; ask >/dev/null
check 'one try failed: it waits for the next, hidden' "$(of .work.tries)|$(count)|$(bash "$C" asks)" '1||'
hasnt 'and nobody was told yet' "$(sent)" 'asks'
bash "$C" watch >/dev/null 2>&1; has 'the second fails: said why' "$(of .work.failed)" 'it gave no usable answer'
has 'shown, with that nobody looked' "$(box show "$(id_of question)")" 'NOT LOOKED THROUGH: it gave no usable answer'; has 'its coordinator hears' "$(sent)" 'NOT LOOKED THROUGH'
check 'and logged' "$(logged .outcome)" failed
new; says .; touch "$T/broken"; ask >/dev/null; jq -c '.work.since = "2026-01-01T00:00:00Z"' "$(file)" >"$T/x" && cp "$T/x" "$(file)"
check 'past the limit it shows, whatever became of the look' "$(count)" '📥 1 sign'
new; says .; touch "$T/broken"; ask >/dev/null; rm "$T/broken"; printf '#!/bin/sh\necho "$CLAUDE_CONFIG_DIR" >"$FAKE/account"\n' >"$T/meanwhile"; chmod +x "$T/meanwhile"; HI_ACCOUNT="$T/acc" bash "$C" watch >/dev/null 2>&1; check "on the watch's account" "$(cat "$T/account")" "$T/acc"; check 'the watch takes up one that was cut off' "$(of .work.outcome)" settled
new; says .; touch "$T/broken"; ask >/dev/null; on; bash "$C" watch >/dev/null 2>&1; check 'turned off meanwhile: it shows' "$(of .work.failed)|$(count)" 'the assistant was turned off|📥 1 sign'
new; says .; printf '#!/bin/sh\nf=$(ls "$HIGHNESS_STATE"/crew/inbox/K-1/q-*.json); HI_NO_BIND=1 bash "%s" inbox settled "$(basename "$f" .json)" "it fell away"\n' "$C" >"$T/meanwhile"; chmod +x "$T/meanwhile"; ask >/dev/null
check 'closed while it was looked at: it stays closed' "$(of '"\(.closed.how) \(.work.outcome)"')" 'it fell away null'

echo '--- a question that is no worker'"'"'s'
new; ticket K-2 "$T/root" ctx_b; says .; out=$(bash "$C" consider --root "$T/root" --from docs/spec.md "$T/q.json" 2>&1)
has 'settled: to be signed' "$out" 'Put it to the person to sign'; has 'with the answer' "$out" 'After looking it through: B'
check 'nothing is kept but the log' "$(ls "$T/state/crew/inbox" 2>/dev/null)|$(logged '"\(.doc) \(.outcome)"')" '|docs/spec.md settled'
says "$R"; out=$(bash "$C" consider --root "$T/root" "$T/q.json" 2>&1); has 'routed: not put to the person' "$out" 'does not go to the person: K-2'; has 'and the worker is told' "$(sent)" 'Take in the store of the parser.'
says '.outcome = "enriched"'; has 'enriched' "$(bash "$C" consider --root "$T/root" "$T/q.json" 2>&1)" "It is the person's"
touch "$T/broken"; has 'no result is said' "$(bash "$C" consider --root "$T/root" "$T/q.json" 2>&1)" 'NOT LOOKED THROUGH'
exit "$fail"
