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
# Its workspace is a clone of the issue's repo, the PR on another host: that one closes nothing on GitHub.
setup 48; git -C "$T/ws" init -q; git -C "$T/ws" remote add origin https://github.com/team/proj.git; X=https://ghe.example/team/proj/pull/9
bash "$C" record "$K" "{\"pr\":\"$X\"}"; jq -nc --arg p "$X" '{state: "merged", pr: $p}' >"$S/watch/$K.json"; bash "$C" close-out >/dev/null 2>&1
check 'a PR on another host than the issue closes nothing there' "$(state)" 'closed gone OPEN bug'
setup 6; echo CLOSED >"$T/issue"; pass
check 'an issue the merge closed: its label comes off' "$(state)" "$DONE"

# --- GitHub answers in part: nothing is claimed on a guess
for c in 'closingIssuesReferences' 'stateReason'; do
  setup 28; echo "$c" >"$T/nogh"; pass
  check "no answer to $c: the issue and the ticket stay as they are" "$(state)|$(told)" 'open there OPEN in-progress bug|'
done
setup 28; echo 'issue close' >"$T/nogh"; pass
check 'its issue could not be closed: not said to be, the ticket stays' "$(state)|$(told)" 'open there OPEN bug|'
rm "$T/nogh"; pass
check 'it answers again: closed out' "$(state)" "$DONE"
setup 29; bash "$C" record other-1 '{"repo":"team/proj","url":"https://github.com/team/proj/issues/29"}'; pass
check 'another open ticket has the issue: it is not touched' "$(state)" 'closed gone OPEN in-progress bug'
has 'and that ticket is named' "$(told)" 'other-1 has it now'

# --- what the report is read from
setup 30; echo '[]' >"$T/inbox"; logged ctx_a succeeded 'the right one' 2026-01-02T00:00:00Z; logged ctx_old failed 'an older worker' 2026-01-03T00:00:00Z; pass
check "Orca's inbox no longer has the report: the log's, of this worker" "$(state) $(told | grep -c 'its subject: the right one')" "$DONE 1"
setup 45; jq -c '[.[0] + {id: "m0", created_at: "2026-01-01T00:00:00Z", subject: "an earlier round", body: "Old."}] + .' "$T/inbox" >"$T/in2" && mv "$T/in2" "$T/inbox"; pass
check 'of two reports of one worker the last is told' "$(facts) $(told | grep -c 'run the "live" check') $(told | grep -c 'an earlier round')" 'closed 1 0'
setup 31; printf '%s' "$REPORT" | sed 's/,\\"outcome\\":\\"succeeded\\"//' >"$T/inbox"; pass
check "a report that names no outcome: Orca's word on it" "$(grep -c outcome "$T/inbox") $(state)" "0 $DONE"
setup 32; bash "$C" record "$K" '{"workspace":""}'; pass
check 'a ticket with no workspace is closed out' "$(facts) $(cat "$T/issue")" 'closed CLOSED'

setup 24; printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"},"tracker":{"kind":"jira","base_url":"https://jira.example"}}' >"$T/root/.claude/highness.local.json"; pass
check 'a ticket in another tracker: its status is not touched, the rest is done' "$(state) $(grep -c '^issue' "$T/gh.log")" 'closed gone OPEN in-progress bug 0'
has 'another tracker: said' "$(told)" 'not in GitHub Issues'

exit "$fail"
