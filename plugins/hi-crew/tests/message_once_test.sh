#!/usr/bin/env bash
# A message arrives once, whatever cut its sending off (_message.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_message.sh"

echo '--- delivered once'
new; ask; : >"$T/cut"; : >"$T/down"; say "$id" "$T/reply" >/dev/null; rm "$T/cut"
check 'cut off in the send, and Orca cannot be asked: not known' "$(row 'Take A' .status)" kept
look; check 'nor sent again while it cannot' "$(to 'Take A')" dispatch:ctx_a
rm "$T/down"; look; check 'it had arrived: noted, not sent again' "$(to 'Take A') $(row 'Take A' .status)" 'dispatch:ctx_a delivered'
new; ask; : >"$T/refuse"; say "$id" "$T/reply" >/dev/null; rm "$T/refuse"
jq -c '.tried = "ctx_a"' "$A" >"$T/a" && cp "$T/a" "$A"; look; check 'cut off before the send: sent' "$(to 'Take A')" dispatch:ctx_a
new; ask; : >"$T/cut"; : >"$T/down"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/down"; next
check 'it had arrived at one that died with it: the next one has it too' "$(to 'Take A')" 'dispatch:ctx_a dispatch:ctx_b'
new; ask; : >"$T/dialog"; has 'a question on the pane that only the person may answer: nothing is typed there' "$(say "$id" "$T/reply")" 'only the person can answer'
check 'nothing sent' "$(to 'Take A')" ''; rm "$T/dialog"; look; check 'it is gone: sent' "$(to 'Take A')" dispatch:ctx_a
new; ask; echo done >"$T/d/ctx_a"; : >"$T/unseen"; say "$id" "$T/reply" >/dev/null; look
check 'a round whose turn was not seen to start: not sent again' "$(to 'Take A')" dispatch:ctx_a
has 'it stands still' "$(stuck)" 'may not have reached its worker'
echo running >"$T/d/ctx_f"; look; check 'the worker took it after all: gone' "$(stuck)" ''

exit "$fail"
