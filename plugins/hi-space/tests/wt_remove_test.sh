#!/usr/bin/env bash
# lib/wt.sh remove / remove-if-safe / sweep — guards first, then removal judged by the filesystem.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
pr() { printf '[{"state":"%s","number":%s,"headRefOid":"%s"}]\n' "$2" "$3" "$4" > "$FX/prs/$(printf '%s' "$1" | tr '/' '_').json"; }
mk() { bash "$WT" create --kind ticket --key "$1" --name "$1 · $2" --base main --branch "task/dev/$1-$2" 2>/dev/null | cut -f1; }
done_pr() { (cd "$2" && git commit -q --allow-empty -m w && git push -q origin HEAD); pr "task/dev/$1" MERGED "$3" "$(git -C "$2" rev-parse HEAD)"; }
count_wt() { git -C "$R" worktree list | wc -l | tr -d ' '; }

mk_repo; cd "$R"
OTHER="$SANDBOX/other"; git init -q "$OTHER"; git -C "$OTHER" commit -q --allow-empty -m x

# guards: nothing that is not a workspace of this repo is ever removed
n=$(count_wt); reset_log
for t in '' "$R" "$OTHER" "$SANDBOX" "$R/.git"; do
  bash "$WT" remove "$t" >/dev/null 2>&1; rc=$?
  assert_status "remove guard [${t:-<empty>}]: exit 2" 2 "$rc"
  bash "$WT" remove-if-safe "$t" >/dev/null 2>&1; rc=$?
  assert_status "remove-if-safe guard [${t:-<empty>}]: exit 2" 2 "$rc"
done
assert_eq "guards: no worktree removed" "$n" "$(count_wt)"
assert_not_contains "guards: no removal call" "$(logged)" "worktree rm"
assert_eq "guards: the other repo is intact" yes "$([ -d "$OTHER/.git" ] && echo yes || echo no)"

# the workspace this session stands in is never removed, even on an explicit remove
P=$(mk AB-101 here); done_pr AB-101-here "$P" 11
out=$(cd "$P" && bash "$WT" remove "$P" 2>&1); rc=$?
assert_status   "remove from inside: exit 2" 2 "$rc"
assert_contains "remove from inside: says why" "$out" "inside it"
assert_eq "remove from inside: still there" yes "$([ -d "$P" ] && echo yes || echo no)"

# remove-if-safe refuses with reasons; nothing removed
P=$(mk AB-102 dirty); done_pr AB-102-dirty "$P" 12; echo x > "$P/new.txt"
out=$(bash "$WT" remove-if-safe "$P" 2>/dev/null); rc=$?
assert_status "unsafe: exit 3" 3 "$rc"
assert_eq "unsafe: reason line" "unsafe	dirty	uncommitted changes" "$out"
assert_eq "unsafe: still there" yes "$([ -d "$P" ] && echo yes || echo no)"

# remove-if-safe on a safe git workspace: teardown in the tree, removal, record, merged branch deleted
P=$(mk AB-103 gone); done_pr AB-103-gone "$P" 13
bash "$WT" rec set --ticket AB-103 session s-103
reset_log
bash "$WT" remove-if-safe "$P" 2>"$SANDBOX/err"; rc=$?
assert_status "safe: exit 0" 0 "$rc"
assert_eq "safe: directory gone" no "$([ -e "$P" ] && echo yes || echo no)"
assert_contains "safe: teardown ran inside the tree first" "$(logged)" "teardown $P"
assert_not_contains "safe: no gortex call (highness-303)" "$(logged)" "gortex"
assert_eq "safe: branch merged at its head is deleted" "" "$(git branch --list task/dev/AB-103-gone)"
assert_contains "safe: announce names the way back" "$(cat "$SANDBOX/err")" "branch task/dev/AB-103-gone deleted, its work is merged (back: git branch task/dev/AB-103-gone"
out=$(bash "$WT" rec get --ticket AB-103 workspace); rc=$?
assert_status "safe: record workspace unset" 1 "$rc"
assert_contains "safe: announce names the resume command" "$(cat "$SANDBOX/err")" "claude --resume s-103"

# remove (owner said yes) works on an unsafe tree
bash "$WT" remove "$(bash "$WT" find --ticket AB-102 | cut -f1)" 2>/dev/null; rc=$?
assert_status "remove: exit 0 on a dirty tree" 0 "$rc"

# remove (owner said yes) of unproven work keeps its branch
P=$(mk AB-104 wip); (cd "$P" && git commit -q --allow-empty -m wip)
out=$(bash "$WT" remove "$P" 2>&1)
assert_eq "unproven: branch kept" task/dev/AB-104-wip "$(git branch --list task/dev/AB-104-wip | tr -d ' *')"
assert_contains "unproven: announced kept" "$out" "branch task/dev/AB-104-wip kept"

# no PR, fast-forwarded into origin/main: safe, and its branch goes with it
P=$(mk AB-105 landed); (cd "$P" && git commit -q --allow-empty -m work && git push -q origin HEAD:main)
out=$(bash "$WT" remove-if-safe "$P" 2>&1); rc=$?
assert_status "landed: removed" 0 "$rc"
assert_eq "landed: branch deleted" "" "$(git branch --list task/dev/AB-105-landed)"
git merge -q --ff-only origin/main

# squash-merged with no PR: its commits are off trunk, but a trunk commit carries its exact tree
P=$(mk AB-106 squash); (cd "$P" && echo a > a.txt && git add a.txt && git commit -qm a &&
  echo b > b.txt && git add b.txt && git commit -qm b && git push -q origin HEAD)
out=$(bash "$WT" remove-if-safe "$P" 2>/dev/null); rc=$?
assert_status "squash, not yet merged: refused" 3 "$rc"
assert_contains "squash, not yet merged: no-pr" "$out" "no-pr"
git merge -q --squash task/dev/AB-106-squash && git commit -qm squash && git push -q origin main
out=$(bash "$WT" remove-if-safe "$P" 2>&1); rc=$?
assert_status "squash-merged: removed" 0 "$rc"
assert_eq "squash-merged: branch deleted" "" "$(git branch --list task/dev/AB-106-squash)"

# review removal drops the private ref
SHA=$(git rev-parse HEAD); git update-ref refs/hi-review/7 "$SHA"
V=$(bash "$WT" create --kind review --key 7 --name 'review #7' --detach "$SHA" 2>/dev/null | cut -f1)
bash "$WT" remove "$V" 2>/dev/null
assert_eq "review: ref dropped" "" "$(git for-each-ref refs/hi-review/7)"

# Orca removal: --run-hooks, never --allow-failed-archive-hook; filesystem decides
orca_on
P=$(mk AB-201 orca); done_pr AB-201-orca "$P" 21
export FX_RM_PATH="$P"; reset_log
bash "$WT" remove-if-safe "$P" 2>/dev/null; rc=$?
assert_status "orca: exit 0" 0 "$rc"
assert_contains "orca: rm argv" "$(logged)" "orca worktree rm --worktree id:R::"
assert_contains "orca: --run-hooks" "$(logged)" " --run-hooks --json"
assert_not_contains "orca: remove-if-safe never forces" "$(logged)" "--force"
assert_not_contains "orca: never waives the archive hook" "$(logged)" "allow-failed-archive-hook"
assert_not_contains "orca: no teardown dispatcher (Orca's hook runs it)" "$(logged)" "teardown "

P=$(mk AB-202 hook); done_pr AB-202-hook "$P" 22
export FX_RM_PATH="$P" FX_RM_KEEP=1
printf '%s\n' '{"ok":false,"error":{"code":"worktree_archive_hook_failed","message":"db busy"}}' > "$FX/rm.json"; echo 1 > "$FX/rm.rc"
out=$(bash "$WT" remove-if-safe "$P" 2>&1); rc=$?
assert_status   "archive hook failed: exit 1" 1 "$rc"
assert_contains "archive hook failed: surfaced" "$out" "db busy"
assert_eq "archive hook failed: still there" yes "$([ -d "$P" ] && echo yes || echo no)"
unset FX_RM_KEEP

printf '%s\n' '{"ok":false,"error":{"code":"weird"}}' > "$FX/rm.json"
bash "$WT" remove "$P" 2>/dev/null; rc=$?
assert_status "ok:false but the tree is gone: success" 0 "$rc"
rm -f "$FX/rm.json" "$FX/rm.rc"

P=$(mk AB-203 leak); done_pr AB-203-leak "$P" 23
export FX_RM_PATH="$P" FX_RM_LEAK=1
out=$(bash "$WT" remove "$P" 2>&1); rc=$?
assert_status   "leak: exit 4" 4 "$rc"
assert_contains "leak: sudo hint" "$out" "sudo rm -rf $(shq "$P")"
unset FX_RM_LEAK FX_RM_PATH; rm -rf "$P"

P=$(mk AB-209 stuck); done_pr AB-209-stuck "$P" 29
export FX_RM_PATH="$P" FX_RM_KEEP=1
printf '%s\n' '{"ok":false,"error":{"code":"weird","message":"boom"}}' > "$FX/rm.json"; echo 1 > "$FX/rm.rc"
out=$(bash "$WT" remove "$P" 2>&1); rc=$?
assert_status   "a tree that stays: exit 1" 1 "$rc"
assert_contains "a tree that stays: Orca's error is named" "$out" "still a worktree after 0s (orca: weird boom)"
rm -f "$FX/rm.json" "$FX/rm.rc"; unset FX_RM_KEEP
bash "$WT" remove "$P" >/dev/null 2>&1; unset FX_RM_PATH

# Orca keeps the branch on rm: an unproven one stays, a merged one is deleted by wt.sh.
P=$(mk AB-205 keep); (cd "$P" && git commit -q --allow-empty -m wip)
export FX_RM_PATH="$P"
out=$(bash "$WT" remove "$P" 2>&1)
assert_contains "orca rm: an unproven branch is kept" "$out" "branch task/dev/AB-205-keep kept"
P=$(mk AB-206 merged); done_pr AB-206-merged "$P" 26
export FX_RM_PATH="$P"
out=$(bash "$WT" remove-if-safe "$P" 2>&1)
assert_eq "orca rm: a merged branch is deleted" "" "$(git branch --list task/dev/AB-206-merged)"
unset FX_RM_PATH

# an idle Orca terminal is Orca's to stop: closed here first, it would be gone when Orca then refuses
P=$(mk AB-204 idle); done_pr AB-204-idle "$P" 24
unc() { printf '%s%s' '\\wsl.localhost\d' "$(printf '%s' "$1" | tr '/' '\\')"; }
jq -n --arg p "$(unc "$P")" '{ok:true,result:{terminals:[{handle:"h7",connected:true,writable:true,worktreePath:$p,title:"t"}]}}' > "$FX/terms.json"
export FX_RM_PATH="$P"; reset_log
bash "$WT" remove-if-safe "$P" 2>/dev/null; rc=$?
assert_status "idle terminal: removed" 0 "$rc"
assert_not_contains "idle terminal: not closed before Orca agreed" "$(logged)" "terminal close"
rm -f "$FX/terms.json"; unset FX_RM_PATH; orca_off

# remove <name>: a bare word is the folder or the record's (Orca's) name; a path is only a path
N1=$(bash "$WT" create --kind work --key den --name 'quiet den' --base main --branch work/den 2>/dev/null | cut -f1)
N2=$(bash "$WT" create --kind work --key nook --name 'reading corner' --base main --branch work/nook 2>/dev/null | cut -f1)
D1="$SANDBOX/twin/a/twin"; D2="$SANDBOX/twin/b/twin"; mkdir -p "${D1%/*}" "${D2%/*}"
git worktree add -q -b twin-a "$D1" main; git worktree add -q -b twin-b "$D2" main
bash "$WT" remove "${N1##*/}" 2>/dev/null; rc=$?
assert_status "remove <folder>: exit 0" 0 "$rc"
assert_eq "remove <folder>: the work workspace is gone" no "$([ -e "$N1" ] && echo yes || echo no)"
bash "$WT" remove 'reading corner' 2>/dev/null; rc=$?
assert_status "remove <record name>: exit 0" 0 "$rc"
assert_eq "remove <record name>: gone" no "$([ -e "$N2" ] && echo yes || echo no)"
n=$(count_wt)
out=$(bash "$WT" remove twin 2>&1); rc=$?
assert_status "remove <ambiguous name>: exit 2" 2 "$rc"
assert_contains "remove <ambiguous name>: lists one" "$out" "$D1"
assert_contains "remove <ambiguous name>: lists the other" "$out" "$D2"
assert_eq "remove <ambiguous name>: nothing removed" "$n" "$(count_wt)"
out=$(bash "$WT" remove no-such-ws 2>&1); rc=$?
assert_status "remove <unknown name>: exit 2" 2 "$rc"
assert_contains "remove <unknown name>: says what it takes" "$out" "path, folder or name"
out=$(bash "$WT" remove "$SANDBOX/twin" 2>&1); rc=$?
assert_status "remove <a path>: never matched by its basename" 2 "$rc"
assert_eq "remove <a path>: nothing removed" "$n" "$(count_wt)"

# already gone (highness#70): a removed workspace is said to be gone, not "not a workspace of this
# repo", and the remove succeeds: the end state it asks for holds
G=$(mk AB-501 byhand); git worktree remove --force "$G"
out=$(bash "$WT" remove-if-safe "$G" 2>&1); rc=$?
assert_status "already gone: remove-if-safe exit 0" 0 "$rc"
assert_contains "already gone: says so" "$out" "$G is already gone"
assert_not_contains "already gone: not 'not a workspace'" "$out" "not a workspace"
G=$(mk AB-502 rmrf); rm -rf "$G"   # gone from disk, still listed by git until a prune
out=$(bash "$WT" remove-if-safe "$G" 2>&1); rc=$?
assert_status "gone, not pruned: remove-if-safe exit 0" 0 "$rc"
assert_contains "gone, not pruned: says it is gone" "$out" "is already gone"
assert_not_contains "gone, not pruned: no unsafe lines" "$out" "unsafe"
out=$(bash "$WT" remove "$G" 2>&1); rc=$?
assert_status "gone: remove exit 0" 0 "$rc"
out=$(bash "$WT" remove "$OTHER" 2>&1); rc=$?
assert_status "an existing directory that is no workspace: still refused" 2 "$rc"
assert_contains "an existing directory that is no workspace: says so" "$out" "not a workspace of this repo"

# squash-merged with the trunk moved on, the branch deleted (highness#70, sweep): HEAD is neither the
# PR's final head nor on a remote branch, no trunk commit has its tree, and its two commits were
# squashed into one; but every file it touched reads the same in trunk, so it is removed
git checkout -q main && git pull -q --ff-only origin main
Q=$(mk AB-311 squashmoved)
(cd "$Q" && echo q1 > q1.txt && git add q1.txt && git commit -qm q1 && echo q2 > q2.txt && git add q2.txt && git commit -qm q2)
git merge -q --squash task/dev/AB-311-squashmoved && git commit -qm 'squash AB-311'
echo later > later.txt && git add later.txt && git commit -qm later && git push -q origin main
pr task/dev/AB-311-squashmoved MERGED 311 "$(git rev-parse HEAD~2)"
# … and one with a commit made after the squash: that content is in no trunk commit, so it stays
Q2=$(mk AB-312 changed)
(cd "$Q2" && echo mine > m.txt && git add m.txt && git commit -qm m1 && echo mine2 >> m.txt && git commit -qam m2)
git merge -q --squash task/dev/AB-312-changed && git commit -qm 'squash AB-312'
echo later2 > later2.txt && git add later2.txt && git commit -qm later2 && git push -q origin main
pr task/dev/AB-312-changed MERGED 312 "$(git rev-parse HEAD~2)"
(cd "$Q2" && echo mine3 >> m.txt && git commit -qam 'm3, after the merge')
bash "$WT" remove-if-safe "$Q" >/dev/null 2>&1
assert_eq "squash, trunk moved on: removed" no "$([ -e "$Q" ] && echo yes || echo no)"
out=$(HI_SWEEP_QUIET=0 bash "$WT" sweep 2>/dev/null)
assert_contains "squash, file changed since: the sweep keeps it" "$out" "stays	$Q2	AB-312 · changed	it has commits that pull request #312 was merged without"
assert_eq "squash, file changed since: still there" yes "$([ -d "$Q2" ] && echo yes || echo no)"
assert_summary
