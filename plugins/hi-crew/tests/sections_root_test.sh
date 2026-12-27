#!/usr/bin/env bash
# crew.sh sections (highness#613): a pinned root that is gone is said, and what does not hang on it is still shown.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got [$2] want [$3]"; fail=1; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" ORCA_CLI_COMMAND="$T/orca" ORCA_TERMINAL_HANDLE=term_x
echo '{"pulse":{"sections":[{"name":"mine","command":"echo \"{\\\"title\\\":\\\"my own line\\\"}\""}]}}' >"$HIGHNESS_CONFIG"
printf '#!/bin/sh\n[ "$1 $2" = "orchestration run-current" ] && echo "{\\"ok\\":true,\\"result\\":{\\"runId\\":\\"run_a\\"}}"\n' >"$T/orca"; chmod +x "$T/orca"
mkdir -p "$T/root" "$T/here"; git -C "$T/here" init -q
cd "$T/here" || exit 1
bash "$C" run run_a >/dev/null 2>&1; bash "$C" root "$T/root" >/dev/null
sec() { bash "$C" sections 2>/dev/null | jq -r 'select(.section == "mine" or .section == "sections") | .title // .error'; }
check 'the pinned root is there: the sections of the person' "$(sec)" 'my own line'
echo '{"old": 1}' >"$T/state/crew/pulse/sections.seen"
rmdir "$T/root"
check 'it is gone: said, and they are still shown' "$(sec)" "the root pinned for this session, $T/root, is not there any more, so its sections are left out: crew.sh root <dir> pins another
my own line"
check 'what was seen of the left-out ones is kept, so none comes back as new' "$(jq -c .old "$T/state/crew/pulse/sections.read")" 1
exit "$fail"
