#!/usr/bin/env bash
# crew.sh autostart (_autostart.sh): the off switch, slots, the label gate, no double start, no
# coordinator and failing starts — against a fake Orca and fake candidates.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

# --- the off switch
reset; echo '{}' >"$HIGHNESS_CONFIG"
check 'off: prints nothing' "$(bash "$C" autostart)" ''
check 'off: starts nothing' "$(starts)" 0
cfg '{"enabled": false}'
bash "$C" autostart >/dev/null
check 'enabled false: starts nothing' "$(starts)" 0
has 'off: a dry run still shows what it would do' "$(bash "$C" autostart --dry-run 2>/dev/null)" "would-start	AB-1"
check 'dry run: starts nothing and keeps no log' "$(starts) $(ls "$S/autostart" 2>/dev/null | wc -l | tr -d ' ')" '0 0'
# The settings are the user's own: a repo file cannot turn autostart on.
reset; echo '{}' >"$HIGHNESS_CONFIG"
mkdir -p "$T/clone/.claude"; git -C "$T/clone" init -q
jq -n --arg root "$T/root" '{crew: {autostart: {enabled: true, root: $root}}}' >"$T/clone/.claude/highness.json"
(cd "$T/clone" && bash "$C" autostart >/dev/null)
check 'a repo file cannot turn it on' "$(starts)" 0

# --- starts oldest first, into the free slots, under the coordinator's Run
reset; cfg '{}'
out=$(bash "$C" autostart)
check 'two slots: the two oldest start' "$(started_keys)" 'AB-1 AB-2 '
has 'start: under the Run, from its terminal' "$(head -1 "$T/starts")" '--run run_aaa111 --from term_1'
has 'start: a new top-level workspace from origin/main' "$(head -1 "$T/starts")" '--worktree new-top-level --repo path:'"$T/root"' --name AB-1 --base-branch origin/main --agent claude'
has 'start: a candidate'"'"'s repo wins' "$(sed -n 2p "$T/starts")" '--repo id:other'
check 'facts recorded' "$(bash "$C" get AB-1 | jq -r '[.dispatch, .run, .workspace, .root, .autostart] | map(tostring) | join(" ")')" "ctx_new1 run_aaa111 $T/ws/w1 $T/root true"
has 'one log line per start' "$out" "started	AB-1	$T/ws/w1"
has 'the coordinator hears of it' "$(cat "$T/starts.send")" '--to run:run_aaa111 --from term_1'

# --- no double start
bash "$C" autostart >/dev/null
check 'full slots: nothing more starts' "$(starts)" 2
cfg '{"max_active": 5}'
bash "$C" autostart >/dev/null
check 'open facts or a tried marker: never started twice' "$(started_keys)" 'AB-1 AB-2 AB-3 '
bash "$C" close AB-1; cfg '{"max_active": 9}'
bash "$C" autostart >/dev/null
check 'a closed ticket that keeps the label is not started again' "$(starts)" 3

# A person's own start leaves open facts and no tried marker (highness#539).
reset; cfg '{"max_active": 5}'
bash "$C" record AB-1 '{"dispatch":"ctx_hand","run":"run_aaa111","taken":"2026-01-01T00:00:00Z"}'
bash "$C" autostart >/dev/null
check 'a ticket started by hand: not started again' "$(started_keys)" 'AB-2 AB-3 '
check 'a ticket started by hand: its dispatch stays' "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_hand
check 'a ticket started by hand: no try spent' "$(ls "$S/autostart/tried")" "$(printf 'AB-2\nAB-3')"

# --- slots: a merged PR or a worker that reported frees one, PR or not (one that waits on people)
reset; cfg '{"max_active": 3}'
mkdir -p "$S/watch"
bash "$C" record X-1 '{"pr":"https://f/pr/1","dispatch":"ctx_x1","run":"run_aaa111"}'; echo '{"state":"open"}' >"$S/watch/X-1.json"
bash "$C" record X-2 '{"pr":"https://f/pr/2","dispatch":"ctx_x2","run":"run_aaa111"}'; echo '{"state":"merged"}' >"$S/watch/X-2.json"
bash "$C" record X-3 '{"dispatch":"ctx_done","run":"run_aaa111"}'
bash "$C" record X-4 '{"dispatch":"ctx_running","run":"run_aaa111"}'
bash "$C" record X-5 '{"pr":"https://f/pr/5","dispatch":"ctx_done","run":"run_aaa111"}'; echo '{"state":"open"}' >"$S/watch/X-5.json"
has 'slots: open PR with a working worker and a running worker are busy; merged, reported, and an open PR whose worker reported are free' "$(bash "$C" autostart --dry-run)" "slots	1 free of 3	busy: X-1,X-4"
bash "$C" autostart >/dev/null
check 'slots: one start into the one free slot' "$(started_keys)" 'AB-1 '
# Its report has left Orca's last 500 messages; the log keeps it (highness#730).
bash "$C" close AB-1 2>/dev/null
bash "$HERE/../lib/register.sh" log append '{"kind":"report","crew":"worker_done","entry":"X-1","dispatch":"ctx_x1","message":"m_old","did":"done"}'
bash "$HERE/../lib/register.sh" log append '{"kind":"report","crew":"ask","entry":"X-4","dispatch":"ctx_running","message":"m_ask","did":"the worker asked: A?"}'
has 'slots: a report only the log still has frees one; a question does not' "$(bash "$C" autostart --dry-run)" 'slots	2 free of 3	busy: X-4'

# What was seen of a PR another one replaced frees no slot (highness#731).
reset; cfg '{"max_active": 3}'; mkdir -p "$S/watch"
bash "$C" record X-6 '{"pr":"https://f/pr/6","dispatch":"ctx_x6","run":"run_aaa111"}'; echo '{"state":"merged","pr":"https://f/pr/1"}' >"$S/watch/X-6.json"
bash "$C" record X-7 '{"pr":"https://f/pr/7","dispatch":"ctx_x7","run":"run_aaa111"}'; echo '{"state":"merged","pr":"https://f/pr/7"}' >"$S/watch/X-7.json"
has 'slots: merged is the PR before this one: busy' "$(bash "$C" autostart --dry-run)" "busy: X-6"

# --- the goal gate (highness#450): an unattended start is only on an open or driven goal, or under
# the inbox. A ticket linked to none is a pointer under the inbox and starts.
G="$HERE/../../hi/lib/goal.sh"
reset; cfg '{"max_active": 3}'
bash "$G" open later '{"done_criterion":"some day","appetite":"1w"}' >/dev/null
bash "$G" park later >/dev/null
bash "$G" open ship '{"done_criterion":"it ships","appetite":"2w"}' --drive >/dev/null
bash "$C" link AB-1 later 2>/dev/null
bash "$C" link AB-2 ship 2>/dev/null
out=$(bash "$C" autostart --dry-run)
has 'parked goal: the dry run shows the skip' "$out" 'not-live	AB-1	it serves goal later, which is parked'
hasnt 'parked goal: the dry run would not start it' "$out" 'would-start	AB-1'
has 'driven goal: the dry run would start it' "$out" 'would-start	AB-2'
has 'linked to none: under the inbox, the dry run would start it' "$out" 'would-start	AB-3'
out=$(bash "$C" autostart)
check 'a ticket linked to a parked goal does not start; a driven goal'"'"'s and the inbox'"'"'s do' "$(started_keys)" 'AB-2 AB-3 '
has 'parked goal: one log line' "$out" 'not-live	AB-1	it serves goal later, which is parked'
check 'parked goal: no try spent' "$(ls "$S/autostart/tried")" "$(printf 'AB-2\nAB-3')"
has 'parked goal: the pulse hears of it' "$(bash "$C" held)" 'autostart skips AB-1: it serves goal later'
check 'parked goal: the log line is not repeated every pass' "$(bash "$C" autostart | grep -c AB-1)" 0
bash "$G" drive later >/dev/null
bash "$C" autostart >/dev/null
check 'its goal driven: the ticket starts on the next pass' "$(started_keys)" 'AB-2 AB-3 AB-1 '
check 'its goal driven: the ticket takes the goal' "$(bash "$C" get AB-1 | jq -r .parent)" later

# --- a direction's budget (highness#450, #448): "<n>/<period>" unattended starts under it in the
# last period, counted from autostart's own start records; over it a ticket is skipped like one
# under a parked goal (no try spent, no slot taken). No budget, or one not in that form: no limit.
R="$HERE/../../hi/lib/register.sh"
now=$(date +%s)
reset; cfg '{"max_active": 5}'
bash "$R" add inbox '{"budget":"1/1d"}' >/dev/null
out=$(HI_NOW=$now bash "$C" autostart --dry-run)
has 'inbox budget 1/1d: the dry run would start the oldest' "$out" 'would-start	AB-1'
has 'and counts it, so it would skip the next' "$out" 'over-budget	AB-2	it serves inbox, whose budget of 1/1d unattended starts is spent'
out=$(HI_NOW=$now bash "$C" autostart)
check 'a ticket under the inbox starts only within its budget' "$(started_keys)" 'AB-1 '
has 'over the budget: one log line' "$out" 'over-budget	AB-2	it serves inbox, whose budget of 1/1d unattended starts is spent'
check 'over the budget: no try spent' "$(ls "$S/autostart/tried")" AB-1
has 'over the budget: the pulse hears of it' "$(bash "$C" held)" 'autostart skips AB-2, AB-3: it serves inbox, whose budget'
check 'over the budget: the log line is not repeated every pass' "$(HI_NOW=$((now + 3600)) bash "$C" autostart | grep -c AB-2)" 0
HI_NOW=$((now + 86401)) bash "$C" autostart >/dev/null
check 'the period rolls on: the next one starts' "$(started_keys)" 'AB-1 AB-2 '
bash "$G" open ops '{"kind":"direction","bar":"green","budget":"2/1w"}' >/dev/null
bash "$C" link AB-3 ops 2>/dev/null
HI_NOW=$((now + 86402)) bash "$C" autostart >/dev/null
check "another direction's budget is its own" "$(started_keys)" 'AB-1 AB-2 AB-3 '
check 'each start is recorded with the direction it served' "$(cut -f2,3 "$S/autostart/starts" | tr '\t\n' ': ')" 'AB-1:inbox AB-2:inbox AB-3:ops '
reset; cfg '{"max_active": 5}'
bash "$R" add inbox '{"budget":"2/1d"}' >/dev/null
out=$(HI_NOW=$now bash "$C" autostart --dry-run)
check 'budget 2/1d: the dry run would start two' "$(printf '%s\n' "$out" | grep '^would-start' | cut -f2 | tr '\n' ' ')" 'AB-1 AB-2 '
HI_NOW=$now bash "$C" autostart >/dev/null
check 'budget 2/1d: a real pass starts two, each counted once' "$(started_keys)" 'AB-1 AB-2 '
reset; cfg '{"max_active": 5}'
bash "$R" add inbox '{"budget":"1h a day"}' >/dev/null
out=$(bash "$C" autostart --dry-run)
has 'a budget not in the form: the dry run says it sets no limit' "$out" 'budget	inbox	1h a day is not <n>/<period> (such as 3/1d): no limit on its starts'
check 'and every ticket would start' "$(printf '%s\n' "$out" | grep -c '^would-start')" 3
reset; cfg '{"max_active": 5}'
bash "$C" autostart >/dev/null
check 'no budget: no limit, as before' "$(started_keys)" 'AB-1 AB-2 AB-3 '

# --- the label gate
reset; cfg '{"label": "agent-go"}'
bash "$C" autostart >/dev/null
check 'label: the command is asked for the configured label' "$(starts)" 0
WANT_LABEL=agent-go bash "$C" autostart >/dev/null
check 'label: tickets with it start' "$(starts)" 2

# --- no coordinator, a failing start
reset; rm -f "$S/handles/run_aaa111"; cfg '{}'
has 'no coordinator terminal: one skip line' "$(bash "$C" autostart)" 'skip	-	no coordinator'
check 'no coordinator: nothing starts' "$(starts)" 0
# highness#210: a coordinator that exited leaves its handle file. Trusting the file, the pass
# started under it, Orca refused every start, and each refusal spent its ticket's single try.
reset; cfg '{}'
out=$(FAKE_BOUND='' bash "$C" autostart)
has 'coordinator not bound in Orca: one skip line' "$out" 'skip	-	no coordinator to start under (Orca has no live coordinator bound'
check 'coordinator not bound: nothing starts, no ticket spends its try' "$(starts) $(ls "$S/autostart/tried" 2>/dev/null | wc -l | tr -d ' ')" '0 0'
has 'coordinator not bound: the pass holds, so the pulse shows it' "$(cut -f2 "$S/autostart/held")" 'no coordinator to start under'
FAKE_BOUND='' bash "$C" autostart >/dev/null
check 'it comes back: the tickets start' "$(bash "$C" autostart >/dev/null; started_keys)" 'AB-1 AB-2 '
reset; cfg '{}'
echo term_2 >"$S/handles/run_bbb222"; touch -t 203001010000 "$S/handles/run_bbb222"
bash "$C" autostart >/dev/null
has 'the newest Run whose coordinator is gone: an older bound one is used' "$(head -1 "$T/starts")" '--run run_aaa111 --from term_1'
reset; cfg '{}'
echo term_2 >"$S/handles/run_bbb222"
FAKE_BOUND='term_2 run_ccc333' bash "$C" autostart >/dev/null
check 'a terminal bound to another Run is not that Run'"'"'s coordinator' "$(starts)" 0
# highness#555: asked from another tab, Orca refuses to answer for the holder's terminal. The pass
# speaks as the watch does, in no terminal, so dry and real passes see the same coordinator.
reset; cfg '{}'
out=$(ORCA_TERMINAL_HANDLE=term_other bash "$C" autostart --dry-run)
has 'another tab, dry run: what the watch would do' "$out" 'would-start	AB-1'
hasnt 'another tab, dry run: no false alarm' "$out" 'no coordinator'
ORCA_TERMINAL_HANDLE=term_other bash "$C" autostart >/dev/null
check 'another tab, a real pass: the tickets start under the holder' "$(started_keys)" 'AB-1 AB-2 '
reset; cfg '{}'
out=$(FAKE_BOUND='' ORCA_TERMINAL_HANDLE=term_other bash "$C" autostart --dry-run)
has 'another tab, the holder gone: still reported' "$out" 'no coordinator to start under (Orca has no live coordinator bound'
for deaf in mute runtime_unavailable; do
  reset; cfg '{}'
  out=$(FAKE_DEAF=$deaf bash "$C" autostart)
  has "Orca does not say ($deaf): cannot tell" "$out" 'skip	-	cannot tell who holds the Run'
  hasnt "Orca does not say ($deaf): no advice to take the Run" "$out" '--take'
  check "Orca does not say ($deaf): nothing starts, no try spent" "$(starts) $(ls "$S/autostart/tried" 2>/dev/null | wc -l | tr -d ' ')" '0 0'
done
reset; cfg '{"candidates": "echo NEED_TOKEN: set the token >&2; exit 1"}'
has 'candidates fail: the skip line keeps their last stderr line' "$(bash "$C" autostart)" \
  'the candidates command failed in '"$T/root"': NEED_TOKEN: set the token'
since=$(cut -f1 "$S/autostart/held"); HI_NOW=$((since + 900)) bash "$C" autostart >/dev/null
check 'candidates fail: the hold keeps its first time across passes' "$(cut -f1 "$S/autostart/held")" "$since"
reset; cfg '{}'
told() { grep -c -- "--to run:run_aaa111 .*$1" "$T/starts.send" 2>/dev/null; }
out=$(FAKE_FAIL=1 bash "$C" autostart)
check 'failed start: the coordinator is told, with the reason' "$(told 'AB-1: an unattended start failed: worker-start: no such terminal')" 1
has 'failed start: logged with the reason' "$out" 'failed	AB-1	worker-start: no such terminal'
check 'failed start: no facts' "$(bash "$C" get AB-1 >/dev/null 2>&1 && echo yes || echo no)" no
bash "$C" autostart >/dev/null
check 'failed start: not retried' "$(started_keys)" 'AB-1 AB-2 AB-3 '
check 'failed start: told once' "$(told 'AB-1: an unattended start failed')" 1
# One that spends no try fails on every pass: told when its reason is new.
reset; cfg '{}'; cp "$T/root/.claude/highness.json" "$T/team.json"
jq '.crew.branch = "{{NOPE}}/{{KEY}}"' "$T/team.json" >"$T/root/.claude/highness.json"
out=$(bash "$C" autostart --dry-run)
check 'a start with no branch name, dry run: told to no one' "$(told 'an unattended start failed') $(ls "$S/watch" 2>/dev/null)" ' '
bash "$C" autostart >/dev/null; bash "$C" autostart >/dev/null
check 'a start with no branch name, every pass: told once' "$(told 'AB-1: an unattended start failed') $(starts)" '1 0'
cp "$T/team.json" "$T/root/.claude/highness.json"
# A start whose process died between its try and its outcome is told by the next look, once.
reset; cfg '{"enabled": false}'; mkdir -p "$S/autostart/starting"
printf '999999999\trun_aaa111\thttps://t/AB-1\n' >"$S/autostart/starting/AB-1"
printf '%s\trun_aaa111\thttps://t/AB-2\n' "$$" >"$S/autostart/starting/AB-2"
bash "$C" watch; bash "$C" watch
check 'a start cut off midway: told once; one still running is left' "$(told 'AB-1: an unattended start failed: the start was cut off')$(told 'AB-2')" 10
reset; cfg '{}'; bash "$C" autostart >/dev/null
check 'a start that ended leaves nothing to tell' "$(ls "$S/autostart/starting")" ''
# highness#324: Orca warns on stderr, exit 0, when it did not see the turn start. The ticket is
# started and recorded, and the coordinator hears the brief is not confirmed.
reset; cfg '{}'; rm -f "$T/starts.send"
out=$(FAKE_UNSEEN=1 HI_SCREEN_GAP=0 bash "$C" autostart)
has 'unseen start: started, not failed' "$out" 'started	AB-1'
has 'unseen start: recorded' "$(bash "$C" get AB-1 | jq -r .dispatch)" ctx_new
has 'unseen start: the coordinator is told' "$(cat "$T/starts.send")" 'did not see the worker take the brief'

# --- effort (highness#490): crew.effort goes on each start; a wrong one holds the pass, no try spent.
effort() { jq --arg e "$1" '.crew.effort = $e | .crew.model = "opus"' "$HIGHNESS_CONFIG" >"$T/c.new" && mv "$T/c.new" "$HIGHNESS_CONFIG"; }
reset; cfg '{}'
bash "$C" autostart >/dev/null
hasnt 'no crew.effort: no flag' "$(cat "$T/starts")" '--effort'
reset; cfg '{}'; effort low
bash "$C" autostart >/dev/null
has 'crew.effort: on the start' "$(head -1 "$T/starts")" '--agent claude --model opus --effort low'
check 'crew.effort: in the facts' "$(bash "$C" get AB-1 | jq -r .effort)" low
reset; cfg '{}'; effort lwo
out=$(bash "$C" autostart)
has 'a wrong crew.effort: the pass is held' "$out" "skip	-	effort 'lwo' is not one claude takes"
check 'a wrong crew.effort: nothing started, no try spent' "$(starts) $(ls "$S/autostart/tried" 2>/dev/null | wc -l | tr -d ' ')" '0 0'
has 'a wrong crew.effort: held says it' "$(HI_NOW=$(($(date +%s) + 7200)) bash "$C" held)" "effort 'lwo'"
effort low
bash "$C" autostart >/dev/null
check 'a wrong crew.effort: once fixed, the tickets start' "$(started_keys)" 'AB-1 AB-2 '

exit $fail
