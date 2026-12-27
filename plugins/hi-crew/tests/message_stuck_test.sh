#!/usr/bin/env bash
# What cannot be delivered for too long stands still, until it is (_message.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_message.sh"

echo '--- what cannot be delivered'
new; ask; echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null; look; check 'at first nothing is said' "$(stuck)" ''
HI_MESSAGE_STUCK=0 look; has 'too long: it stands still' "$(stuck)" 'has not reached its worker'; check 'counted' "$(count)" '📥 1 stuck'
s=$(id_of stand); has 'with the words' "$(box show "$s")" 'Take A'
box seen "$s"; HI_MESSAGE_STUCK=0 look; check 'seen: not told again' "$(stuck)" ''
new; ask; echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null; HI_MESSAGE_STUCK=0 look; next; look; check 'delivered: gone' "$(stuck)" ''
new; ask; echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null; HI_MESSAGE_STUCK=0 look; bash "$C" close K-1 >/dev/null 2>&1; look; check 'its ticket closed: it still stands' "$(stuck | grep -c .)" 1
new; ask; echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null; bash "$C" close K-1 >/dev/null 2>&1; look; has 'closed before anyone was told: said at the next look' "$(stuck)" 'the ticket is closed'
new; report; bash "$C" close K-1 >/dev/null 2>&1; say "$id" "$T/word" >/dev/null; ticket K-1 "$T/root" ctx_a; look
check 'a word on a closed ticket: kept for the record, sent to no later worker, stands nowhere' "$(row 'all good' .status)$(to 'all good')$(stuck)" noted
new; ask; echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null; HI_MESSAGE_STUCK=0 look; bash "$C" close K-1 >/dev/null 2>&1; look
has 'it stood still before its ticket was closed: it says now that no worker will come' "$(stuck)" 'the ticket is closed'

new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/refuse"; next; bash "$C" close K-1 >/dev/null 2>&1; look
has 'a worker had it, and stopped: that is what is said' "$(stuck)" 'the worker that had what you said stopped'; hasnt 'not that none had it' "$(stuck)" 'reached no worker'
new; ask; : >"$T/cut"; : >"$T/down"; say "$id" "$T/reply" >/dev/null; rm "$T/cut" "$T/down"; echo dead >"$T/d/ctx_a"; HI_MESSAGE_STUCK=0 look
check 'that it had it is learnt after it was lost: not said to have reached no one' "$(stuck)" ''
new; ask; say "$id" "$T/reply" >/dev/null; : >"$T/down"; next; HI_MESSAGE_STUCK=0 look
has 'not known for too long whether it was heard: it stands still' "$(stuck)" 'the next one has not got it'
rm "$T/down"; look; look; check 'known, and sent: gone' "$(stuck)" ''
exit "$fail"
