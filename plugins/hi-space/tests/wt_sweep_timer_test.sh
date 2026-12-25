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
echo '{"ok":false}' > "$FX/ps.json"; stays "orca does not say which chats are open" "$P" "Orca did not say who is in it"; rm "$FX/ps.json"
printf '{"ok":true,"result":{"runtime":{"state":"starting","reachable":false}}}\n' > "$FX/status.json"
stays "orca is here and does not answer" "$P" "cannot be asked who is in it"; drop "$P"

# the repo's teardown, on Orca: through its archive hook, else by the sweep itself, never skipped
orca_on; mkdir -p "$R/.worktree"; printf '#!/bin/sh\necho "own $PWD" >> "$WT_TEST_LOG"\n' > "$R/.worktree/teardown.sh"; chmod +x "$R/.worktree/teardown.sh"
(cd "$R" && git pull -q --ff-only origin main && git add .worktree && git commit -qm td && git push -q origin main)
unset HI_WT_TEARDOWN
P=$(landed nohook); reset_log; FX_RM_PATH="$P" sweep >/dev/null
assert_contains "orca without an archive hook: the teardown runs before the removal" "$(logged | sed 's/worktree rm.*//')" "own $P"
assert_eq "orca without an archive hook: removed" no "$(there "$P")"
P=$(landed withhook); printf 'scripts:\n  archive: %s\n' "'\"\$HOME/.local/bin/highness\" worktree-teardown || true'" > "$R/orca.yaml"
printf '{"repos":[{"id":"R","path":"%s","gitRemoteIdentity":{"remoteUrl":"git@github.com:acme/app.git"}}]}\n' "$R" > "$SANDBOX/orca-data.json"
st=$(cd "$R" && HI_ORCA_DATA="$SANDBOX/orca-data.json" bash "$HERE/../lib/repo-setup.sh" status | awk -F'\t' '$1 == "orca-archive" { print $2 }')
assert_eq "orca with an archive hook: read as wired" WIRED "$st"
out=$(HI_ORCA_DATA="$SANDBOX/orca-data.json" HI_SWEEP_TEARDOWN=1 HI_WT_RM_WAIT=0 FX_RM_HANG=1 sweep)
assert_eq "orca with an archive hook that hangs: ended, a failed row" "failed yes" "$(row "$out" "$P" | cut -f1) $(there "$P")"
reset_log; HI_ORCA_DATA="$SANDBOX/orca-data.json" FX_RM_PATH="$P" sweep >/dev/null
assert_not_contains "orca with an archive hook: the teardown is Orca's, not run twice" "$(logged)" "own $P"
assert_eq "orca with an archive hook: removed" no "$(there "$P")"
P=$(landed otherhook); printf 'scripts:\n  archive: ./mine.sh\n' > "$R/orca.yaml"
out=$(HI_ORCA_DATA="$SANDBOX/orca-data.json" FX_RM_PATH="$P" sweep)
assert_contains "orca with another archive command: kept, the teardown may not run" "$(row "$out" "$P")" "teardown cannot be told"
assert_eq "orca with another archive command: still there" yes "$(there "$P")"
printf 'scripts: {archive: "./mine.sh"}\n' > "$R/orca.yaml"; out=$(HI_ORCA_DATA="$SANDBOX/orca-data.json" FX_RM_PATH="$P" sweep)
assert_contains "an orca.yaml that cannot be read: kept" "$(row "$out" "$P") $(there "$P")" "teardown cannot be told"; drop "$P"
rm "$R/orca.yaml"

# Orca was used here, but its CLI cannot be found (a timer's bare PATH): nothing goes, and the hour is not used up
P=$(landed barepath); rm "$ST/workspaces/last"; mkdir -p "$HOME/.config/orca/profiles"; export HI_ORCA="$SANDBOX/no-orca"
stays "Orca's CLI is not on the PATH" "$P" "its CLI is not on the PATH"
tick >/dev/null; assert_eq "the timer leaves it to one that finds Orca" "yes no" "$(there "$P") $(there "$ST/workspaces/last")"
rm -r "$HOME/.config/orca"
stays "a workspace here was made with Orca" "$P" "its CLI is not on the PATH"
orca_off
assert_summary
