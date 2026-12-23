#!/usr/bin/env bash
# crew.sh watch closes out a merged and reported ticket (_closeout.sh): the opt-in, the issue, the report.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_closeout.sh"

# --- off: an update alone closes nobody's tickets, and a repo's file cannot turn it on
setup 1; echo '{}' >"$HIGHNESS_CONFIG"; watch; watch
check 'off: nothing changes' "$(state)|$(told)" 'open there OPEN in-progress bug|'
printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json","close_out":true}}' >"$T/root/.claude/highness.local.json"
cp "$T/root/.claude/highness.local.json" "$T/root/.claude/highness.json"
watch; (cd "$T/root" && bash "$C" watch >/dev/null 2>&1)
check "a repo's file does not turn it on" "$(state)" 'open there OPEN in-progress bug'
rm "$T/root/.claude/highness.json"; printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"}}' >"$T/root/.claude/highness.local.json"

# --- on, no chat open
setup 2; watch; watch
check 'merged and reported: closed, workspace gone within two passes' "$(state)" "$DONE"
check 'told once' "$(told | grep -c .)" 1
has 'the whole report is told' "$(told)" 'Left: run the "live" check.'
has 'the coordinator is sent it' "$(cat "$T/sent")" 'run:run_a'
check "the report's outcome and text are in the log" "$(bash "$C" dir >/dev/null; bash "$HERE/../lib/register.sh" log read --entry "$K" --kind report \
  | jq -r 'select(.crew == "close-out") | "\(.outcome) \(.body | length > 0)"')" 'succeeded true'

setup 3; : >"$T/norun"; pass
check 'no one to tell: closed all the same' "$(state)" "$DONE"
has 'no one to tell: the report waits in events' "$(bash "$C" events)" 'Left: run the "live" check.'

setup 4; : >"$T/closes"; pass
check 'its PR does not close it (Refs): the issue stays open, the label off' "$(state)" 'closed gone OPEN bug'
has 'Refs: said' "$(told)" 'stays open'
setup 5; echo REOPENED >"$T/reason"; pass
check 'an issue someone opened again is not closed' "$(state)" 'closed gone OPEN bug'
setup 6; echo CLOSED >"$T/issue"; pass
check 'an issue the merge closed: its label comes off' "$(state)" "$DONE"

setup 24; printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"},"tracker":{"kind":"jira","base_url":"https://jira.example"}}' >"$T/root/.claude/highness.local.json"; pass
check 'a ticket in another tracker: its status is not touched, the rest is done' "$(state) $(grep -c '^issue' "$T/gh.log")" 'closed gone OPEN in-progress bug 0'
has 'another tracker: said' "$(told)" 'not in GitHub Issues'

exit "$fail"
