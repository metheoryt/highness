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
P=$(landed held); mkdir -p "$ST/workspaces/lock"; (exec -a "bash /x/wt.sh sweep" sleep 300) & H=$!; echo "$H" > "$ST/workspaces/lock/pid"
tick >/dev/null; assert_eq "another sweep runs: nothing" yes "$(there "$P")"; kill "$H"
# It was killed, and its id is another program's now (highness#730).
(exec -a unrelated sleep 300) & H=$!; echo "$H" > "$ST/workspaces/lock/pid"
tick >/dev/null; assert_eq "its id is another program's now: the sweep goes on" no "$(there "$P")"; kill "$H"; rm -rf "$ST/workspaces/lock"
P=$(landed held2)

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

# the repo's teardown, on Orca: by the sweep itself before the removal, whatever the archive hook is
orca_on; mkdir -p "$R/.worktree"; printf '#!/bin/sh\necho "own $PWD" >> "$WT_TEST_LOG"\n[ ! -e "$FX/td.fail" ] || exit 7\n' > "$R/.worktree/teardown.sh"; chmod +x "$R/.worktree/teardown.sh"
(cd "$R" && git pull -q --ff-only origin main && git add .worktree && git commit -qm td && git push -q origin main)
unset HI_WT_TEARDOWN
P=$(landed nohook); reset_log; FX_RM_PATH="$P" sweep >/dev/null
assert_contains "orca without an archive hook: the teardown runs before the removal" "$(logged | sed 's/worktree rm.*//')" "own $P"
assert_eq "orca without an archive hook: removed" no "$(there "$P")"
P=$(landed withhook); printf 'scripts:\n  archive: %s\n' "'\"\$HOME/.local/bin/highness\" worktree-teardown || true'" > "$R/orca.yaml"
printf '{"repos":[{"id":"R","path":"%s","gitRemoteIdentity":{"remoteUrl":"git@github.com:acme/app.git"}}]}\n' "$R" > "$SANDBOX/orca-data.json"
st=$(cd "$R" && HI_ORCA_DATA="$SANDBOX/orca-data.json" bash "$HERE/../lib/repo-setup.sh" status | awk -F'\t' '$1 == "orca-archive" { print $2 }')
assert_eq "orca with an archive hook: read as wired" WIRED "$st"
export HI_ORCA_DATA="$SANDBOX/orca-data.json"
: > "$FX/td.fail"; reset_log; out=$(FX_RM_PATH="$P" sweep)
assert_eq "orca with highness's archive hook, the teardown fails: a failed row, still there" "failed yes" "$(row "$out" "$P" | cut -f1) $(there "$P")"
assert_contains "orca with highness's archive hook, the teardown fails: says why" "$(row "$out" "$P" | cut -f4)" "teardown failed (exit 7)"
assert_not_contains "orca with highness's archive hook, the teardown fails: Orca is not asked to remove" "$(logged)" "worktree rm"
(cd "$P" && bash "$HERE/../bin/highness" worktree-teardown >/dev/null 2>&1); assert_status "the hook's own command still hides the failure from Orca" 0 "$?"
H=$(landed byhand); reset_log; FX_RM_PATH="$H" bash "$WT" remove "$H" >/dev/null 2>&1
assert_eq "by hand, the teardown would fail: removed all the same" "0 no" "$? $(there "$H")"
rm "$FX/td.fail"; reset_log; out=$(HI_SWEEP_TEARDOWN=5 HI_WT_RM_WAIT=0 FX_RM_HANG=1 sweep)
assert_eq "orca with an archive hook that hangs: ended, a failed row" "failed yes" "$(row "$out" "$P" | cut -f1) $(there "$P")"
assert_contains "orca with an archive hook that hangs: it was reached" "$(logged)" "worktree rm"
reset_log; FX_RM_PATH="$P" sweep >/dev/null
assert_contains "orca with an archive hook: the teardown runs before the removal, the hook with it" "$(logged)" "own $P;"
assert_contains "orca with an archive hook: it still runs" "$(logged | sed "s|.*own $P;||")" "--run-hooks"
assert_eq "orca with an archive hook: removed" no "$(there "$P")"
P=$(landed otherhook); printf 'scripts:\n  archive: ./mine.sh\n' > "$R/orca.yaml"
printf '%s\n' '{"ok":false,"error":{"code":"worktree_archive_hook_failed","message":"mine failed"}}' > "$FX/rm.json"; echo 1 > "$FX/rm.rc"
out=$(sweep); rm "$FX/rm.json" "$FX/rm.rc"
assert_contains "orca with another archive command that fails: kept, says why" "$(row "$out" "$P") $(there "$P")" "mine failed"
reset_log; out=$(FX_RM_PATH="$P" sweep)
assert_contains "orca with another archive command: the teardown runs all the same" "$(logged)" "own $P;"
assert_eq "orca with another archive command: removed" "removed no" "$(row "$out" "$P" | cut -f1) $(there "$P")"
unset HI_ORCA_DATA
rm "$R/orca.yaml"

# Orca was used here, but its CLI cannot be found (a timer's bare PATH): nothing goes, and the hour is not used up
P=$(landed barepath); rm "$ST/workspaces/last"; mkdir -p "$HOME/.config/orca/profiles"; export HI_ORCA="$SANDBOX/no-orca"
stays "Orca's CLI is not on the PATH" "$P" "its CLI is not on the PATH"
tick >/dev/null; assert_eq "the timer leaves it to one that finds Orca" "yes no" "$(there "$P") $(there "$ST/workspaces/last")"
rm -r "$HOME/.config/orca"
stays "a workspace here was made with Orca" "$P" "its CLI is not on the PATH"
orca_off
assert_summary
