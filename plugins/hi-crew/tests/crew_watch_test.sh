#!/usr/bin/env bash
# crew.sh watch (_crew_watch.sh): who is woken — the worker by a round to its Dispatch, the
# coordinator when a person is needed — and how review bots are held until they stand still.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_crew_watch.sh"

# --- who is woken: the worker by a round to its Dispatch, the coordinator when a person is needed
mkdir -p "$W/ws5"; WS5=$(cd "$W/ws5" && pwd -P)
bash "$C" watch; bash "$C" events --ack; : >"$SENT"  # settle the closed PR above
export FAKE_WORKERS="$(jq -nc --arg ws "ws-id::$WS5" '{ok:true,result:{workers:[
  {dispatchId:"ctx_other",liveness:"live",workspace:"ws-id::/elsewhere"},
  {dispatchId:"ctx_old",liveness:"exited",workspace:$ws},
  {dispatchId:"ctx_new",liveness:"live",workspace:$ws}]}}')"
bash "$C" record W-5 "{\"pr\":\"https://forge/pr/5\",\"run\":\"run_w1\",\"root\":\"$WR\",\"workspace\":\"$WS5\",\"dispatch\":\"ctx_old\"}"
# A pass every 10 minutes, on the clock CLK: review bots are held until the counts stand still for
# crew.bot_quiet (15 min by default), so a change reaches the worker on the second still pass.
CLK=$(date +%s)
st5() { printf '%s\n' "$1" >"$WR/state-5.json"; CLK=$((CLK + 600)); HI_NOW=$CLK bash "$C" watch; }
st5 '{"state":"open","ci":"pending","head":"c1","people":0}'
st5 '{"state":"open","ci":"pending","head":"c1","people":0,"findings":4,"approvals":["lead"]}'
check 'findings and approvals appearing are no event' "$(bash "$C" events)$(cat "$SENT")" ''
st5 '{"state":"open","ci":"failure","head":"c1c1c1c1c1","people":0,"findings":4,"approvals":["lead"]}'
check 'CI failure wakes the worker' "$(bash "$C" events | cut -f2,5,6)" "$(printf 'W-5\tCI failed on c1c1c1c1\tworker')"
case "$(cat "$SENT")" in *'send --to dispatch:ctx_new --from term_coord --type status --subject W-5: CI failed on c1c1c1c1'*) ok 'a round to the live Dispatch in its workspace' ;; *) no "worker round: $(cat "$SENT")" ;; esac
check 'the coordinator is not woken for it' "$(grep -c 'run:run_w1' "$SENT")" 0
check 'the Dispatch found is recorded' "$(bash "$C" get W-5 | jq -r .dispatch)" ctx_new
st5 '{"state":"open","ci":"failure","head":"c1c1c1c1c1","people":0,"findings":4,"approvals":["lead"]}'
check 'the same failure is told once' "$(bash "$C" events | wc -l | tr -d ' ')" 1
st5 '{"state":"open","ci":"failure","head":"c2c2c2c2c2","people":0,"findings":4,"approvals":["lead"]}'
check 'a failure on a new head is told again' "$(bash "$C" events | tail -1 | cut -f5)" 'CI failed on c2c2c2c2'
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead"]}'
check 'a bot finding is held while the bots may still be posting' "$(bash "$C" events | grep -c 'review bots')" 0
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead"]}'; st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead"]}'
check 'review bot findings wake the worker' "$(bash "$C" events | tail -1 | cut -f5,6)" "$(printf '2 new finding(s) from review bots\tworker')"
bash "$C" events --ack; : >"$SENT"
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead","rev"]}'
check 'an approval wakes the coordinator' "$(bash "$C" events | cut -f5,6)" "$(printf 'approved by rev\tcoordinator')"
case "$(cat "$SENT")" in *'send --to run:run_w1 --from term_coord --type status --subject W-5: approved by rev'*) ok 'the approval goes to the Run' ;; *) no "approval send: $(cat "$SENT")" ;; esac
# The author's own label change, a cross-reference, a resolve: none is in the state, so it stays.
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead","rev"]}'
check 'an approval is told once' "$(bash "$C" events | wc -l | tr -d ' ')" 1
cp "$HIGHNESS_CONFIG" "$W/cfg.bak"
jq '.crew.merge = "on_green"' "$W/cfg.bak" >"$HIGHNESS_CONFIG"
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead","new"]}'
check 'on_green: an approval wakes the worker, who merges' "$(bash "$C" events | grep 'approved by new' | cut -f5,6)" "$(printf 'approved by new\tworker')"
check 'on_green: an approval lost is still the coordinator'"'"'s' "$(bash "$C" events | tail -1 | cut -f5,6)" "$(printf 'approval by rev no longer counts\tcoordinator')"
mv "$W/cfg.bak" "$HIGHNESS_CONFIG"
# The merge rung of a declared authority list routes it the same way (highness-233), crew.merge unset.
printf '{"authority":[{"id":"merge","can":"merge my own PR","degree":"veto"}]}' >"$HIGHNESS_CONFIG"
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead","new","third"]}'
check 'authority merge rung at veto: an approval wakes the worker' "$(bash "$C" events | grep 'approved by third' | cut -f5,6)" "$(printf 'approved by third\tworker')"
# The clone the ticket is worked in says never: a person's, whatever the root gives (highness#616).
git -C "$WS5" init -q; mkdir -p "$WS5/.claude"; printf '{"crew":{"merge":"never"}}' >"$WS5/.claude/highness.json"
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead","new","third","kidlead"]}'
check "the clone's own never: an approval wakes the coordinator" "$(bash "$C" events | grep 'approved by kidlead' | cut -f5,6)" "$(printf 'approved by kidlead\tcoordinator')"
rm -rf "$WS5/.claude" "$WS5/.git"
printf '{"authority":[{"id":"merge","can":"merge my own PR","degree":"wild"}]}' >"$HIGHNESS_CONFIG"
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead","new","third","kidlead","fourth"]}'
check 'an invalid list: the approval is a person'"'"'s, the watch goes on' "$(bash "$C" events | grep 'approved by fourth' | cut -f5,6)" "$(printf 'approved by fourth\tcoordinator')"
rm -f "$HIGHNESS_CONFIG"
st5 '{"state":"open","ci":"success","head":"c3","people":0,"findings":6,"approvals":["lead","new"]}'
bash "$C" events --ack; : >"$SENT"
FAKE_SEND_FAIL=1 st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":0,"findings":6,"approvals":["lead","new"]}'
check 'a refused round wakes the coordinator instead' "$(bash "$C" events | cut -f5,6)" "$(printf 'CI failed on c4c4c4c4\tcoordinator')"
check 'refused round: the coordinator got it' "$(grep -c 'send --to run:run_w1 .*W-5: CI failed on c4c4c4c4' "$SENT")" 1
check 'the note carries its version' "$(jq -r .v "$W/state/crew/watch/W-5.json")" 2
# A note written before v2 counted an approval's text as a comment: the switch is silent, and the
# next real comment still wakes.
bash "$C" events --ack
echo '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":3,"people_at":"2026-01-05T00:00:00Z","findings":6,"approvals":["lead","new"]}' >"$W/state/crew/watch/W-5.json"
st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":2,"people_at":"2026-01-04T00:00:00Z","findings":6,"approvals":["lead","new"]}'
check 'an old note: the new count is no event' "$(bash "$C" events)" ''
st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":3,"people_at":"2026-01-06T00:00:00Z","findings":6,"approvals":["lead","new"]}'
check 'an old note: the next comment wakes' "$(bash "$C" events | cut -f5)" '1 new comment(s) from people'
# crew.finding_patterns set or changed: the findings it recounts on the PR are no round; the next
# new one is.
bash "$C" events --ack; : >"$SENT"
cp "$WR/.claude/highness.local.json" "$W/cfg.bak"
jq '.crew.finding_patterns = ["Outside the diff"]' "$W/cfg.bak" >"$WR/.claude/highness.local.json"
st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":3,"people_at":"2026-01-06T00:00:00Z","findings":9,"approvals":["lead","new"]}'
check 'new finding patterns: the recount is no event' "$(bash "$C" events)$(cat "$SENT")" ''
check 'the note keeps the patterns' "$(jq -c .fp "$W/state/crew/watch/W-5.json")" '["Outside the diff"]'
st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":3,"people_at":"2026-01-06T00:00:00Z","findings":10,"approvals":["lead","new"]}'; st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":3,"people_at":"2026-01-06T00:00:00Z","findings":10,"approvals":["lead","new"]}'; st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":3,"people_at":"2026-01-06T00:00:00Z","findings":10,"approvals":["lead","new"]}'
check 'then a new finding wakes the worker' "$(bash "$C" events | cut -f5,6)" "$(printf '1 new finding(s) from review bots\tworker')"
mv "$W/cfg.bak" "$WR/.claude/highness.local.json"
bash "$C" events --ack; : >"$SENT"
st5 '{"state":"open","ci":"failure","head":"c4c4c4c4c4","people":3,"people_at":"2026-01-06T00:00:00Z","findings":8,"approvals":["lead","new"]}'
check 'patterns removed: no event' "$(bash "$C" events)$(cat "$SENT")" ''
# A review asked again and an approval that stops counting reach the coordinator, whoever asked.
s5() { st5 "{\"state\":\"open\",\"ci\":\"failure\",\"head\":\"c4c4c4c4c4\",\"people\":3,\"people_at\":\"2026-01-06T00:00:00Z\",\"findings\":8,$1}"; }
s5 '"approvals":["lead","new"],"rerequested":[]'
check 're-requests appearing are no event' "$(bash "$C" events)$(cat "$SENT")" ''
s5 '"approvals":["lead"],"rerequested":["new"]'
check 'an approver asked again wakes the coordinator' "$(bash "$C" events | cut -f5,6)" \
  "$(printf 'review re-requested from new: their approval no longer counts\tcoordinator')"
case "$(cat "$SENT")" in *'send --to run:run_w1 --from term_coord --type status --subject W-5: review re-requested from new'*) ok 'the re-request goes to the Run' ;; *) no "re-request send: $(cat "$SENT")" ;; esac
bash "$C" events --ack; : >"$SENT"
s5 '"approvals":["lead"],"rerequested":["new","rev"]'
check 'a reviewer asked again' "$(bash "$C" events | cut -f5,6)" "$(printf 'review re-requested from rev\tcoordinator')"
bash "$C" events --ack
s5 '"approvals":[],"rerequested":["new","rev"]'
check 'an approval dismissed' "$(bash "$C" events | cut -f5,6)" "$(printf 'approval by lead no longer counts\tcoordinator')"
bash "$C" events --ack
s5 '"approvals":["new"],"rerequested":["rev"]'
check 'approved again after the re-request' "$(bash "$C" events | cut -f5)" 'approved by new'
bash "$C" events --ack; : >"$SENT"
# A crew.bots login's plain comment wakes the worker; a changed crew.bot_ignore_patterns recounts
# silently.
s5 '"approvals":["new"],"rerequested":["rev"],"bot_comments":1'
check 'bot comments appearing are no event' "$(bash "$C" events)$(cat "$SENT")" ''
s5 '"approvals":["new"],"rerequested":["rev"],"bot_comments":2'; s5 '"approvals":["new"],"rerequested":["rev"],"bot_comments":2'; s5 '"approvals":["new"],"rerequested":["rev"],"bot_comments":2'
check 'a bot comment wakes the worker' "$(bash "$C" events | cut -f5,6)" "$(printf '1 new comment(s) from review bots\tworker')"
case "$(cat "$SENT")" in *'send --to dispatch:ctx_new'*'W-5: 1 new comment(s) from review bots'*) ok 'the bot comment goes to the Dispatch' ;; *) no "bot comment send: $(cat "$SENT")" ;; esac
bash "$C" events --ack; : >"$SENT"
cp "$WR/.claude/highness.local.json" "$W/cfg.bak"
jq '.crew.bot_ignore_patterns = ["all clear"]' "$W/cfg.bak" >"$WR/.claude/highness.local.json"
s5 '"approvals":["new"],"rerequested":["rev"],"bot_comments":3'
check 'new ignore patterns: the recount is no event' "$(bash "$C" events)$(cat "$SENT")" ''
check 'the note keeps the ignore patterns' "$(jq -c .ip "$W/state/crew/watch/W-5.json")" '["all clear"]'
mv "$W/cfg.bak" "$WR/.claude/highness.local.json"
bash "$C" events --ack; : >"$SENT"
# A bot dripping findings over 40 minutes is one round, sent once the bots stand still; a CI
# failure and a person's comment on the way are not held; a push restarts the wait.
d5() { st5 "{\"state\":\"open\",\"ci\":\"$1\",\"head\":\"$2\",\"people\":$3,\"people_at\":\"2026-01-06T00:00:00Z\",\"findings\":$4,\"approvals\":[\"new\"],\"rerequested\":[\"rev\"],\"bot_comments\":$5}"; }
d5 success d1 3 9 3; d5 success d1 3 10 3; d5 success d1 3 11 4
check 'a drip: nothing while the bots post' "$(bash "$C" events | grep -c 'review bots')" 0
d5 failure d1 4 12 4
check 'a drip: CI and a person are not held' "$(bash "$C" events | cut -f5,6)" "$(printf 'CI failed on d1\tworker\n1 new comment(s) from people\tcoordinator')"
bash "$C" events --ack
d5 failure d1 4 12 4
check 'a drip: one still pass is not enough' "$(bash "$C" events)" ''
d5 failure d2 4 12 4
check 'a drip: a push restarts the wait' "$(bash "$C" events | grep -c 'review bots')" 0
d5 failure d2 4 12 4; d5 failure d2 4 12 4
check 'a drip: one round with all of it' "$(bash "$C" events | grep 'review bots' | cut -f5,6)" "$(printf '4 new finding(s) and 1 new comment(s) from review bots\tworker')"
d5 failure d2 4 12 4; d5 failure d2 4 12 4
check 'a drip: told once' "$(bash "$C" events | grep -c 'review bots')" 1
cp "$WR/.claude/highness.local.json" "$W/cfg.bak"
jq '.crew.bot_quiet = 0' "$W/cfg.bak" >"$WR/.claude/highness.local.json"
bash "$C" events --ack
d5 failure d2 4 13 4
check 'crew.bot_quiet 0: sent on the pass that sees it' "$(bash "$C" events | cut -f5)" '1 new finding(s) from review bots'
mv "$W/cfg.bak" "$WR/.claude/highness.local.json"
# A team's own crew.pr_state gets the bots and the finding patterns as JSON, and the marker.
cp "$WR/.claude/highness.local.json" "$W/cfg.bak"
jq '.crew.bots = ["gatekeeper"] | .crew.finding_patterns = ["Outside the diff"]
    | .crew.bot_ignore_patterns = ["all clear"]
    | .crew.bot_summons = ["@teambot recheck"]
    | .crew.pr_state = "jq -nc --argjson b {{BOTS}} --argjson p {{FINDING_PATTERNS}} --argjson i {{BOT_IGNORE_PATTERNS}} --argjson s {{BOT_SUMMONS}} --arg m {{MARKER}} '"'"'{state: \"open\", b: $b, p: $p, i: $i, s: any($s[]; . == \"@teambot recheck\"), n: ($s | length), m: $m}'"'"'"' \
  "$W/cfg.bak" >"$WR/.claude/highness.local.json"
bash "$C" record W-6 "{\"pr\":\"https://forge/pr/6\",\"run\":\"run_w1\",\"root\":\"$WR\"}"
bash "$C" watch
check 'a team pr_state gets {{BOTS}}, {{FINDING_PATTERNS}}, {{BOT_IGNORE_PATTERNS}}, {{BOT_SUMMONS}} and {{MARKER}}' \
  "$(jq -c '{b, p, i, s, n, m}' "$W/state/crew/watch/W-6.json")" \
  '{"b":["forgejo-actions","gatekeeper","gitea-actions","github-actions"],"p":["Outside the diff"],"i":["all clear"],"s":true,"n":3,"m":"[bot]"}'
mv "$W/cfg.bak" "$WR/.claude/highness.local.json"
bash "$C" close W-6 2>/dev/null
unset FAKE_WORKERS
bash "$C" close W-5 2>/dev/null; bash "$C" events --ack; : >"$SENT"

exit $fail
