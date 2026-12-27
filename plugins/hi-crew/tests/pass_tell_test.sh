#!/usr/bin/env bash
# "Tell me here when it has merged" (crew.sh tell, lib/promise.sh, highness#677): one word in the chat that asked, once.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"

alone; look; chat; ticket T-1; look
as_a tell T-1 merged >/dev/null; as_a tell T-1 merged >/dev/null; look
check 'asked for, nothing yet: nothing sent' "$(sent_n run:run_a)" 0
echo '{"state":"open","people":1}' >"$T/pr/T-1"; look; check 'other news is not what was asked' "$(sent_n run:run_a)" 0
pr T-1 merged; look
check 'asked for: the merge comes, once' "$(sent_n run:run_a)" 1
has 'and says what' "$(sent run:run_a)" 'PR merged'
msg d2 worker_done "$(prun)" "$D" done; look; look; check 'nothing after it' "$(sent_n run:run_a)" 1
ticket T-2; as_a tell T-2 merged >/dev/null; pr T-2 merged; look
check 'first seen merged: it comes all the same' "$(sent run:run_a | grep -c 'pr/T-2')" 1
has 'merged already: said at once' "$(as_a tell T-2 merged 2>&1)" 'is merged already'
ticket T-3; look; as_a tell T-3 merged >/dev/null; pr T-3 closed; look; look
check 'it ends another way: that word comes instead' "$(sent run:run_a | grep -c 'closed without a merge.*pr/T-3')" 1
as_a tell T-3 merged >/dev/null 2>&1; bash "$C" record T-3 '{"pr":"https://forge/pr/T-3b"}'; pr T-3b open; look; as_a tell T-3 merged >/dev/null; pr T-3b merged; look
check 'asked again for its next pull request: told again' "$(sent run:run_a | grep -c 'PR merged.*pr/T-3b')" 1
ticket T-4; bash "$C" record T-4 '{"pr":""}'; as_a tell T-4 merged >/dev/null; bash "$C" close T-4 >/dev/null 2>&1; look
check 'closed with no pull request: so too' "$(sent run:run_a | grep -c 'closed with no merge')" 1
ticket T-5; look
mkdir -p "$T/live"; : >"$T/live/term_z"
has 'a session with no Run is refused' "$(ORCA_TERMINAL_HANDLE=term_z bash "$C" tell T-5 merged 2>&1)" 'no hi-crew Run'
as_a run --take "$(prun)" >/dev/null 2>&1; R=$(prun); : >"$T/sent"; pr T-5 merged; look
check 'a chat that took the Run itself hears as before' "$(sent "run:$R" | grep -c 'PR merged')" 1

[ "$fail" = 0 ] && echo 'pass_tell: all passed'
exit $fail
