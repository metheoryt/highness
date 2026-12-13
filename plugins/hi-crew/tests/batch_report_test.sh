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

[ "$fail" = 0 ] && echo 'batch_report: all passed'
exit "$fail"
