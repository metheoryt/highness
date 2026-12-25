#!/usr/bin/env bash
# lib/wt.sh sweep, continued (_wt_sweep.sh): no fetch, every repo by the timer behind the person's setting, and with Orca.
. "$(cd "$(dirname "$0")" && pwd)/_wt_sweep.sh"

# origin cannot be fetched: nothing goes
P=$(landed offline); mv "$UP" "$UP.away"; stays "no fetch" "$P" "could not be fetched"; mv "$UP.away" "$UP"

# ── every repo, and the timer ────────────────────────────────────────────────
tick() { (cd "$SANDBOX" && HI_SWEEP_EVERY=${1:-0} bash "$WT" sweep --timer 2>/dev/null); }
tick >/dev/null; assert_eq "timer, no setting: nothing" yes "$(there "$P")"
mkdir -p "$R/.claude"; echo '{"workspaces":{"auto_remove":true}}' > "$R/.claude/highness.json"
(cd "$R" && HI_SWEEP_EVERY=0 bash "$WT" sweep --timer >/dev/null 2>&1); assert_eq "timer, only the repo's file says so: nothing" yes "$(there "$P")"
rm -r "$R/.claude"
export HIGHNESS_CONFIG="$SANDBOX/user.json"; echo '{"workspaces":{"auto_remove":true}}' > "$HIGHNESS_CONFIG"
date +%s > "$ST/workspaces/last"; tick 3600 >/dev/null; assert_eq "timer, swept within the hour: nothing" yes "$(there "$P")"
out=$(tick); assert_eq "timer, the person's setting on: removed, from outside any repo" "removed no" "$(row "$out" "$P" | cut -f1) $(there "$P")"
P=$(landed held); mkdir -p "$ST/workspaces/lock"; echo "$$" > "$ST/workspaces/lock/pid"
tick >/dev/null; assert_eq "another sweep runs: nothing" yes "$(there "$P")"; rm -r "$ST/workspaces/lock"

# ── with Orca ────────────────────────────────────────────────────────────────
orca_on; reset_log; export FX_RM_PATH="$P"
out=$(sweep); assert_eq "orca: removed" removed "$(row "$out" "$P" | cut -f1)"
assert_contains "orca: through Orca, its hooks run" "$(logged)" "--run-hooks --json"
assert_not_contains "orca: never by force" "$(logged)" "--force"
unset FX_RM_PATH
P=$(landed agent); jq -n --arg p "$P" '{ok:true,result:{terminals:[{handle:"h1",connected:true,writable:true,worktreePath:$p,title:"t",agentIdentity:"claude",tabId:"T",leafId:"L"}]}}' > "$FX/terms.json"
reset_log; stays "orca: an idle agent in it" "$P" "an agent session is open"
assert_not_contains "orca: its terminal is not closed" "$(logged)" "terminal close"; rm "$FX/terms.json"
printf '{"ok":true,"result":{"runtime":{"state":"starting","reachable":false}}}\n' > "$FX/status.json"
stays "orca is here and does not answer" "$P" "cannot be asked who is in it"
orca_off
assert_summary
