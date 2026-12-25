#!/usr/bin/env bash
# lib/wt.sh sweep, (wt-sweep.sh): a workspace whose work has landed goes, whatever it is for, never by force; one with
# unsaved or unlanded work stays with its reason.
. "$(cd "$(dirname "$0")" && pwd)/_wt_sweep.sh"


# ── what goes ────────────────────────────────────────────────────────────────
A=$(landed plain)
B="$SANDBOX/byhand"; git worktree add -q -b byhand "$B" origin/main; land "$B" byhand.txt
C=$(mkw squash); (cd "$C" && echo 1 > s.txt && git add s.txt && git commit -qm s1 && echo 2 >> s.txt && git commit -qam s2)
git pull -q --ff-only origin main; git merge -q --squash work/squash; git commit -qm squashed; echo l > later.txt; git add later.txt; git commit -qm later; git push -q origin main
SHA=$(git commit-tree -p origin/main -m pr "origin/main^{tree}"); git push -q origin "$SHA:refs/pull/7/head"
V=$(bash "$WT" create --kind review --key 7 --name 'review #7' --detach "$SHA" 2>/dev/null | cut -f1)
git merge -q --ff-only "$SHA"; git push -q origin main
D=$(mkw openwork); (cd "$D" && echo mine > mine.txt && git add mine.txt && git commit -qm mine)

reset_log
dry=$(sweep --dry-run)
assert_eq "dry run: says what would go" would "$(row "$dry" "$A" | cut -f1)"
assert_contains "dry run: and why" "$(row "$dry" "$A")" "its work is in origin/main"
assert_eq "dry run: removes nothing" "yes yes yes yes" "$(there "$A") $(there "$B") $(there "$C") $(there "$V")"
assert_not_contains "dry run: no teardown" "$(logged)" teardown
assert_eq "dry run: no log of removals" no "$(there "$ST/workspaces/removed.tsv")"

out=$(sweep)
assert_eq "landed, no ticket: removed" "removed no" "$(row "$out" "$A" | cut -f1) $(there "$A")"
assert_contains "landed: the teardown ran in it first" "$(logged)" "teardown $A"
assert_eq "made by hand with git: removed" "removed no" "$(row "$out" "$B" | cut -f1) $(there "$B")"
assert_eq "squashed, the trunk moved on: removed" "removed no" "$(row "$out" "$C" | cut -f1) $(there "$C")"
assert_eq "a review of what is merged: removed" "removed no" "$(row "$out" "$V" | cut -f1) $(there "$V")"
assert_eq "unlanded work: stays" "stays yes" "$(row "$out" "$D" | cut -f1) $(there "$D")"
assert_contains "the log keeps the way back" "$(cat "$ST/workspaces/removed.tsv")" "$A	plain	work/plain	"
drop "$D"

# a merged pull request at its head, by a merge that left other commits in the trunk
P=$(mkw prhead); (cd "$P" && echo p > p.txt && git add p.txt && git commit -qm p && git push -q origin HEAD)
pr work/prhead MERGED 8 "$(git -C "$P" rev-parse HEAD)"
assert_contains "at a merged PR's head: removed" "$(row "$(sweep)" "$P")" "its pull request #8 is merged"

# ── what stays ───────────────────────────────────────────────────────────────
P=$(landed dirty); echo x > "$P/new.txt"; stays "dirty" "$P" "uncommitted: new.txt"; drop "$P"
P=$(landed quietcfg); git -C "$P" config status.showUntrackedFiles no; echo x > "$P/new.txt"
stays "untracked, and the config hides it" "$P" "uncommitted: new.txt"; git config --unset status.showUntrackedFiles; drop "$P"
P=$(landed hidden); (cd "$P" && git update-index --assume-unchanged hidden.txt && echo more >> hidden.txt)
stays "a change git was told to overlook" "$P" "overlook changes in hidden.txt"; drop "$P"
P=$(landed badindex); echo junk > "$(git -C "$P" rev-parse --absolute-git-dir)/index"
stays "git cannot read its status" "$P" "could not say whether it is clean"; drop "$P"
P=$(landed locked); git worktree lock "$P"; stays "locked" "$P" "locked"; drop "$P"
P=$(landed midway); : > "$(git -C "$P" rev-parse --absolute-git-dir)/MERGE_HEAD"
stays "a merge under way" "$P" "under way"; drop "$P"
P=$(mkw unpushed); (cd "$P" && echo u > u.txt && git add u.txt && git commit -qm u)
stays "unlanded, no PR" "$P" "it has no pull request"
pr work/unpushed CLOSED 9 "$(git -C "$P" rev-parse HEAD)"; stays "its PR closed unmerged" "$P" "closed without a merge"
pr work/unpushed OPEN 9 "$(git -C "$P" rev-parse HEAD)"; stays "its PR open" "$P" "is open"
pr work/unpushed MERGED 9 "$(git rev-parse origin/main)"; stays "new work past its merged PR" "$P" "was merged without"
echo 1 > "$FX/gh.rc"; stays "the forge does not answer" "$P" "does not say"; rm -f "$FX/gh.rc"; drop "$P"
P=$(mkw netzero); (cd "$P" && echo try > try.txt && git add try.txt && git commit -qm try && git revert --no-edit HEAD >/dev/null)
stays "an experiment and its revert, nowhere else" "$P" "it has no pull request"; drop "$P"
P=$(landed leftcommit); (cd "$P" && git checkout -q --detach && echo o > o.txt && git add o.txt && git commit -qm o && git checkout -q work/leftcommit)
stays "a commit left on no branch" "$P" "is on no branch"; drop "$P"
P=$(landed dropped); (cd "$P" && echo o > o.txt && git add o.txt && git commit -qm o && git reset -q --hard origin/main)
stays "a commit dropped by a reset" "$P" "is on no branch"; drop "$P"
P=$(landed amended); (cd "$P" && echo o > am.txt && git add am.txt && git commit -qm o && echo o2 > am.txt && git commit -qa --amend -m o2 && git pull -q --no-rebase --no-edit origin main && git push -q origin HEAD:main)
assert_eq "a commit replaced by an amend: goes" would "$(row "$(sweep --dry-run)" "$P" | cut -f1)"; drop "$P"
P=$(landed inside)
assert_contains "this session is in it: stays" "$(row "$(cd "$P" && bash "$WT" sweep 2>/dev/null)" "$P")" "this session is inside it"; drop "$P"

assert_summary
