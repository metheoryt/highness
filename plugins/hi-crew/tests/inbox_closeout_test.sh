#!/usr/bin/env bash
# The close-out (_closeout.sh) with the person's crew.inbox on: what a report leaves outlives the ticket,
# and a step the person said no to does not hold it.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_closeout.sh"
printf '#!/bin/sh\nexit 0\n' >"$T/bin/notify"; chmod +x "$T/bin/notify"; export HI_NOTIFY="$T/bin/notify"
on() { printf '{"crew":{"close_out":true,"inbox":true}}' >"$HIGHNESS_CONFIG"; }
box() { bash "$C" inbox "$@" 2>&1; }
count() { box --count --root "$T/root"; }
echo 'echo ran' >"$T/step.sh"; echo '{"title":"A step","opens":"A small step of the work; your yes runs it.","text":"What it does.","undoable":true,"depends_on":[]}' >"$T/it.json"
echo '{"left":""}' >"$T/none.json"

setup 1; pass
check 'a report its worker filed nothing of: an item, once the ticket is closed' "$(facts) $(count)" 'closed 📥 1 sign'
has 'it is the whole report' "$(box show "$(box --root "$T/root" | awk '$4 == "report" { print $1 }')")" 'Left: run the "live" check.'

setup 2; box report "$K" "$T/none.json" >/dev/null; pass
check 'its worker said nothing is left: no item' "$(facts) $(count)" 'closed '

setup 3; box report "$K" "$T/none.json" >/dev/null; echo 5 >"$T/unsafe"; pass
check 'the workspace stays: that is an item' "$(facts) $(place) $(count)" 'closed there 📥 1 sign'
setup 6; mkdir -p "$S/inbox"; : >"$S/inbox/$K"; pass
check 'what it leaves could not be kept for the person: still open' "$(facts)" open
rm "$S/inbox/$K"; pass
check 'once it can: closed, with the item' "$(facts) $(count)" 'closed 📥 1 sign'

git -C "$T/ws" init -q 2>/dev/null || { mkdir -p "$T/ws"; git -C "$T/ws" init -q; }
git -C "$T/ws" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
setup 4; box report "$K" "$T/none.json" >/dev/null; [ -d "$T/ws/.git" ] || git -C "$T/ws" init -q
git -C "$T/ws" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
a=$(bash "$C" action "$K" "$T/step.sh" "$T/it.json"); pass
check 'a prepared step no one answered holds the close-out' "$(facts)" open
jq --arg a "$a" --arg b "May I run $a?" '. + [{id: "q1", run_id: "run_a", type: "question", thread_id: "q1", created_at: "2026-01-01T00:00:00Z", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"},
  {id: "q2", run_id: "run_a", type: "status", thread_id: "q1", created_at: "2026-01-01T01:00:00Z", body: "no"}]' "$T/inbox" >"$T/i2" && mv "$T/i2" "$T/inbox"
box sweep; pass
check 'an answer given in Orca alone holds it still: no script knows if it was a yes' "$(facts) $(count)" 'open 📥 1 sign'
box settled "$a" 'they said no'; pass
check 'settled: the ticket is closed out' "$(facts) $(bash "$C" action-show "$K" 2>/dev/null | cut -f2)" 'closed settled'

setup 5; box report "$K" "$T/none.json" >/dev/null
jq '. + [{id: "q1", run_id: "run_a", type: "question", thread_id: "q1", created_at: "2026-01-01T00:00:00Z", body: "A or B?", payload: "{\"dispatchId\":\"ctx_a\"}"}]' "$T/inbox" >"$T/i2" && mv "$T/i2" "$T/inbox"
# It was asked while its worker was at work.
sed 's/"stage":"settled"/"stage":"running"/' "$T/bin/orca" >"$T/bin/orca-live"; chmod +x "$T/bin/orca-live"
echo running >"$T/dstate"; ORCA_CLI_COMMAND="$T/bin/orca-live" box sweep; echo succeeded >"$T/dstate"; pass
check 'a question no one answered holds it' "$(facts) $(count)" 'open 📥 1 talk'
box settled o-q1 'answered in its session'; pass
check 'one settled does not' "$(facts)" closed

exit "$fail"
