#!/usr/bin/env bash
# The coordinator is a recurring job: batch-report adds its entry when absent and files one report
# per handled batch, unconfirmed (the session's own word).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
R="$HERE/../../hi/lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

echo '--- the first batch adds the entry'
bash "$C" batch-report 'relayed 2 asks' 2>/dev/null
check 'exit 0' "$?" 0
check 'coordinator: a recurring job under the person, due a day' \
  "$(bash "$R" get coordinator | jq -r '[.kind, .parent, .due] | join(" ")')" 'recurring-job person 1d'
check 'one report, the did as given, no confirmed_by' \
  "$(bash "$R" log read --entry coordinator --kind report | jq -r '[.did, (.confirmed_by // "none"), (.skipped // "none")] | join("|")')" \
  'relayed 2 asks|none|none'

echo '--- later batches report; the entry stays as a person left it'
bash "$R" add coordinator '{"due":"12h"}'
bash "$C" batch-report 'merged one PR' 'a review left for later' 2>/dev/null
check 'two reports' "$(bash "$R" log read --entry coordinator --kind report | wc -l | tr -d ' ')" 2
check 'skipped kept' "$(bash "$R" log read --entry coordinator --kind report | tail -1 | jq -r .skipped)" 'a review left for later'
check 'the due a person set is kept' "$(bash "$R" get coordinator | jq -r .due)" 12h
check 'the dues read the last report' \
  "$(bash "$R" log read --entry coordinator --kind report | tail -1 | jq -r .at)" \
  "$(bash "$R" state coordinator | jq -r .reported_at)"

echo '--- usage'
bash "$C" batch-report >/dev/null 2>&1; check 'no did: refused' "$?" 2
bash "$C" batch-report '' >/dev/null 2>&1; check 'an empty did: refused' "$?" 2
bash "$C" batch-report a b c >/dev/null 2>&1; check 'three arguments: refused' "$?" 2

echo '--- owed only from a batch on (highness#524)'
# An entry as older versions stored it, its last report at 2026-01-01T00:00:00Z.
export HIGHNESS_STATE="$T/owed"
bash "$R" add coordinator '{"kind":"recurring-job","parent":"person","due":"1d","created_at":"2025-12-01T00:00:00Z"}'
bash "$R" log append '{"kind":"report","entry":"coordinator","did":"x","at":"2026-01-01T00:00:00Z"}'
bash "$R" add other '{"kind":"recurring-job","parent":"person","due":"1d","created_at":"2026-01-01T00:00:00Z"}'
# dues <now>: owed_at and missed by state, missed by list, the level it rose to and where.
dues() {
  export HIGHNESS_NOW=$1
  printf '%s %s %s\n' "$(bash "$R" state coordinator | jq -r '"\(.owed_at) \(.missed)"')" \
    "$(bash "$R" list | jq -r 'select(.id == "coordinator") | .missed')" \
    "$(bash "$R" rises | jq -r 'select(.id == "coordinator") | "\(.level) \(.at)"' | grep . || echo none)"
  unset HIGHNESS_NOW
}
check 'a quiet week: nothing owed, nothing risen' "$(dues 2026-01-08T00:00:00Z)" 'null 0 0 none'
check 'another job is still missed' \
  "$(HIGHNESS_NOW=2026-01-08T00:00:00Z bash "$R" state other | jq -r '"\(.owed_at) \(.missed)"')" '2026-01-02T00:00:00Z 6'

# The watch reads the inbox of the open ticket's Run; a fake Orca records what it is sent.
cat >"$T/orca" <<'EOS'
#!/bin/sh
case "$1 $2" in
  'orchestration inbox') cat "$FAKE_INBOX" ;;
  'orchestration send') printf '%s\n' "$*" >>"$SENT"; [ -z "${SEND_FAILS:-}" ] || exit 1; echo '{"ok":true}' ;;
  'worktree ps') echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  *) echo '{"ok":true,"result":{"workers":[]}}' ;;
esac
EOS
chmod +x "$T/orca"
export ORCA_CLI_COMMAND="$T/orca" FAKE_INBOX="$T/inbox.json" SENT="$T/sent"
msg() { # <id> <type> <to> <at>
  printf '{"id":"%s","run_id":"run_1","type":"%s","to_handle":"%s","created_at":"%s","subject":"s","payload":"{\\"dispatchId\\":\\"ctx_1\\"}"}' "$@"
}
inbox() { { echo '{"ok":true,"result":{"messages":['; printf '%s\n' "$@" | paste -sd, -; echo ']}}'; } >"$FAKE_INBOX"; }
batches() { bash "$R" log read --kind report | jq -r 'select(.crew == "batch") | .at' | tr '\n' ' '; }
ORCA_TERMINAL_HANDLE=term_coord bash "$C" run run_1
bash "$C" record K-1 '{"run":"run_1","dispatch":"ctx_1"}'
inbox "$(msg m0 question run:run_1 2025-12-31T00:00:00Z)" "$(msg m1 status run:run_1 2026-01-05T00:00:00Z)" \
      "$(msg m2 worker_done dispatch:ctx_1 2026-01-05T00:00:00Z)"
bash "$C" watch
check 'covered by a report, a note, a helper'"'"'s: no batch' "$(batches)" ''
inbox "$(msg m4 worker_done run:run_1 2026-01-11T00:00:00Z)" "$(msg m3 question run:run_1 2026-01-10T00:00:00Z)"
bash "$C" watch; bash "$C" watch
check 'the first unreported message is the batch, once' "$(batches)" '2026-01-10T00:00:00Z '
check 'owed, not yet a whole due missed' "$(dues 2026-01-11T23:00:00Z)" '2026-01-11T00:00:00Z 0 0 none'
check 'an ask left unreported: missed, at the person' "$(dues 2026-01-13T00:00:00Z)" '2026-01-11T00:00:00Z 2 2 2 person'
bash "$R" log append '{"kind":"report","entry":"coordinator","did":"x","at":"2026-01-13T00:00:00Z"}'
bash "$C" watch
check 'reported: nothing owed again, the old messages open nothing' "$(dues 2026-01-20T00:00:00Z) $(batches)" \
  'null 0 0 none 2026-01-10T00:00:00Z '

echo '--- a message of the watch that woke the coordinator is a batch'
inbox
mkdir -p "$T/root"; git -C "$T/root" init -q; ROOT=$(cd "$T/root" && git rev-parse --show-toplevel); mkdir -p "$ROOT/.claude"
printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"}}' >"$ROOT/.claude/highness.local.json"
bash "$C" record K-1 "{\"pr\":\"https://forge/pr/1\",\"root\":\"$ROOT\"}"
echo '{"state":"open","ci":"pending","head":"aaaaaaaaaa"}' >"$ROOT/state.json"; bash "$C" watch
echo '{"state":"open","ci":"pending","head":"bbbbbbbbbb"}' >"$ROOT/state.json"; bash "$C" watch
check 'a push wakes no one: nothing owed' "$(bash "$R" state coordinator | jq -r .owed_at)" null
echo '{"state":"merged","ci":"success","head":"bbbbbbbbbb"}' >"$ROOT/state.json"; SEND_FAILS=1 bash "$C" watch
check 'a message Orca refused: nothing owed' "$(grep -c 'run:run_1' "$SENT") $(bash "$R" state coordinator | jq -r .owed_at)" '1 null'
echo '{"state":"open","ci":"pending","head":"bbbbbbbbbb"}' >"$ROOT/state.json"; bash "$C" watch
echo '{"state":"merged","ci":"success","head":"bbbbbbbbbb"}' >"$ROOT/state.json"; bash "$C" watch
check 'the merge it was told of: a report is owed' "$(bash "$R" state coordinator | jq -r '.owed_at != null')" true

[ "$fail" = 0 ] && echo 'batch_report: all passed'
exit "$fail"
