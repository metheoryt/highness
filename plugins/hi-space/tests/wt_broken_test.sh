#!/usr/bin/env bash
# lib/wt.sh on a broken workspace: the folder is there, its `.git` file is gone (git says
# `prunable`). It is listed as broken, never read as safe, and only `remove` clears git's record;
# the folder and what is in it always stay (highness#523).
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
pr() { printf '[{"state":"%s","number":%s,"headRefOid":"%s"}]\n' "$2" "$3" "$4" > "$FX/prs/$(printf '%s' "$1" | tr '/' '_').json"; }
mk() { bash "$WT" create --kind ticket --key "$1" --name "$1 · $2" --base main --branch "task/dev/$1-$2" 2>/dev/null | cut -f1; }
done_pr() { (cd "$2" && git commit -q --allow-empty -m w && git push -q origin HEAD); pr "task/dev/$1" MERGED "$3" "$(git -C "$2" rev-parse HEAD)"; }
# A workspace that reads as safe (its PR merged at its head), holding a file, then broken.
broken() { local p; p=$(mk "$1" "$2"); done_pr "$1-$2" "$p" "$3"; echo mine > "$p/only-copy.txt"; rm "$p/.git"; printf '%s\n' "$p"; }
listed() { git -C "$R" worktree list --porcelain | grep -Fx "worktree $1" >/dev/null && echo yes || echo no; }
kept() { cat "$1/only-copy.txt" 2>/dev/null; }
row() { bash "$WT" list --state 2>/dev/null | awk -F'\t' -v p="$1" '$1 == p'; }

mk_repo; cd "$R"
P=$(broken AB-501 one 51)
Q=$(broken AB-502 two 52)

r=$(row "$P")
assert_eq "list: the row keeps its 18 columns" 18 "$(printf '%s\n' "$r" | awk -F'\t' '{print NF}')"
assert_eq "list: branch, kind and key stay in place" "task/dev/AB-501-one ticket AB-501" "$(printf '%s\n' "$r" | awk -F'\t' '{print $3, $5, $6}')"
assert_eq "list: never safe, reason broken" "no broken" "$(printf '%s\n' "$r" | awk -F'\t' '{print $17, $18}')"
assert_eq "list: nothing inside is read as clean" "- - -" "$(printf '%s\n' "$r" | awk -F'\t' '{print $11, $12, $13}')"

out=$(bash "$WT" remove-if-safe "$P" 2>/dev/null); rc=$?
assert_status "remove-if-safe: exit 3" 3 "$rc"
assert_contains "remove-if-safe: says broken" "$out" "unsafe	broken	"
assert_contains "remove-if-safe: names the repair" "$out" "git worktree repair"
assert_eq "remove-if-safe: record stays" yes "$(listed "$P")"
assert_eq "remove-if-safe: file stays" mine "$(kept "$P")"

out=$(bash "$WT" sweep 2>/dev/null)
assert_contains "sweep: keeps it and says why" "$(printf '%s\n' "$out" | grep "^stays	$P	")" "broken: its .git file is gone"
assert_eq "sweep: record stays" yes "$(listed "$P")"
assert_eq "sweep: file stays" mine "$(kept "$P")"

reset_log
head=$(git rev-parse task/dev/AB-501-one)
out=$(bash "$WT" remove "$P" 2>&1); rc=$?
assert_status "remove: exit 0" 0 "$rc"
assert_contains "remove: says the record is cleared" "$out" "cleared git's record"
assert_contains "remove: says the folder stays" "$out" "the folder $P stays"
assert_contains "remove: names the branch" "$out" "task/dev/AB-501-one"
assert_eq "remove: record gone" no "$(listed "$P")"
assert_eq "remove: file stays" mine "$(kept "$P")"
assert_eq "remove: branch stays, merged or not" "$head" "$(git rev-parse task/dev/AB-501-one)"
assert_not_contains "remove: no teardown in a broken tree" "$(logged)" "teardown "
assert_eq "remove: hi's record lets the path go" "" "$(bash "$WT" rec get --ticket AB-501 workspace 2>/dev/null)"
assert_eq "remove: the other broken record stays" yes "$(listed "$Q")"

# by name, and a detached tree names its commit
out=$(bash "$WT" remove "AB-502 · two" 2>&1); rc=$?
assert_status "remove by name: exit 0" 0 "$rc"
assert_eq "remove by name: record gone, file stays" "no mine" "$(listed "$Q") $(kept "$Q")"

git worktree add -q --detach "$SANDBOX/det" HEAD; rm "$SANDBOX/det/.git"; sha=$(git rev-parse HEAD)
out=$(bash "$WT" remove "$SANDBOX/det" 2>&1); rc=$?
assert_status "detached: exit 0" 0 "$rc"
assert_contains "detached: names the commit" "$out" "$sha"

# git keeps a worktree's submodule repositories in the record `remove` clears: a commit that is only there
# would go with it (highness#613).
git init -q --bare "$SANDBOX/lib.git"; git clone -q "$SANDBOX/lib.git" "$SANDBOX/lib-src" 2>/dev/null
(cd "$SANDBOX/lib-src" && git checkout -q -b main && git commit -q --allow-empty -m l1 && git push -q origin main) 2>/dev/null
git --git-dir="$SANDBOX/lib.git" symbolic-ref HEAD refs/heads/main
sub_ws() { # <key>: a workspace with that submodule checked out
  local p; p=$(mk "$1" sub)
  (cd "$p" && git -c protocol.file.allow=always submodule add -q "$SANDBOX/lib.git" vendor/lib && git commit -q -m sub) >/dev/null 2>&1
  printf '%s\n' "$p"
}
P=$(sub_ws AB-520); m=$(git -C "$P/vendor/lib" rev-parse --absolute-git-dir)
git -C "$P/vendor/lib" commit -q --allow-empty -m only-here; c=$(git -C "$P/vendor/lib" rev-parse HEAD); rm "$P/.git"
out=$(bash "$WT" remove "$P" 2>&1); rc=$?
assert_status "submodule with an unpushed commit: exit 1" 1 "$rc"
assert_contains "submodule with an unpushed commit: names it" "$out" "vendor/lib"
assert_eq "submodule with an unpushed commit: the commit is kept" commit "$(git --git-dir="$m" cat-file -t "$c" 2>/dev/null)"
assert_eq "submodule with an unpushed commit: the record stays" yes "$(listed "$P")"
git --git-dir="$m" reset -q --soft HEAD~1 2>/dev/null || git --git-dir="$m" update-ref --no-deref HEAD HEAD~1
git --git-dir="$m" update-ref refs/heads/main refs/remotes/origin/main; git --git-dir="$m" update-ref refs/stash "$c"
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "submodule with a stash: exit 1" 1 "$rc"
git --git-dir="$m" update-ref -d refs/stash
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "submodule with everything pushed: exit 0" 0 "$rc"
assert_eq "submodule with everything pushed: the record goes" no "$(listed "$P")"
# A tag: one the remote has too is not this workspace's work, though no branch there has its commit; one that is
# only here is.
P=$(sub_ws AB-521); m=$(git -C "$P/vendor/lib" rev-parse --absolute-git-dir); rm "$P/.git"
G=(git --git-dir="$m" --work-tree=/ -c protocol.file.allow=always)
"${G[@]}" tag released "$("${G[@]}" commit-tree -m r 'HEAD^{tree}')"
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "submodule with a tag that is only here: exit 1" 1 "$rc"
"${G[@]}" push -q origin released 2>/dev/null
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "submodule with a tag the remote has: exit 0" 0 "$rc"
# More tags on the remote than one argument or variable of a command holds.
P=$(sub_ws AB-526); m=$(git -C "$P/vendor/lib" rev-parse --absolute-git-dir); rm "$P/.git"
G=(git --git-dir="$m" --work-tree=/ -c protocol.file.allow=always); c=$("${G[@]}" rev-parse HEAD)
awk -v c="$c" 'BEGIN { for (i = 0; i < 2500; i++) print "create refs/tags/a-release-of-this-library-" i " " c }' | git --git-dir="$SANDBOX/lib.git" update-ref --stdin
"${G[@]}" tag mine "$("${G[@]}" commit-tree -m r 'HEAD^{tree}')"
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "submodule with its own tag, thousands on the remote: exit 1" 1 "$rc"
"${G[@]}" tag -d mine >/dev/null
# A damaged ref: git only warns of it and leaves it out.
echo >"$m/refs/heads/work"
out=$(bash "$WT" remove "$P" 2>&1); rc=$?
assert_status "submodule with a damaged ref: exit 1" 1 "$rc"
assert_contains "submodule with a damaged ref: says it cannot be read" "$out" "cannot be read"
rm "$m/refs/heads/work"; bash "$WT" remove "$P" >/dev/null 2>&1
# On a branch with no commit yet, all else pushed.
P=$(sub_ws AB-525); git -C "$P/vendor/lib" checkout -q --orphan new; rm "$P/.git"
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "submodule on an unborn branch, everything pushed: exit 0" 0 "$rc"
# The submodule's folder is gone too: its repository is still read.
P=$(sub_ws AB-522); rm -rf "$P/.git" "$P/vendor"
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "submodule folder gone, everything pushed: exit 0" 0 "$rc"
# One that cannot be read is said to be that, not to hold commits.
P=$(sub_ws AB-523); m=$(git -C "$P/vendor/lib" rev-parse --absolute-git-dir); rm "$P/.git"; echo junk >"$m/HEAD"
out=$(bash "$WT" remove "$P" 2>&1); rc=$?
assert_status "submodule that cannot be read: exit 1" 1 "$rc"
assert_contains "submodule that cannot be read: says so" "$out" "cannot be read"
# A removal that stops halfway, its .git gone: the record stays, and why is said.
P=$(sub_ws AB-524); git -C "$P/vendor/lib" commit -q --allow-empty -m only-here
printf 'rm -f .git\n' >"$SANDBOX/td"
out=$(HI_WT_TEARDOWN="$SANDBOX/td" bash "$WT" remove "$P" 2>&1); rc=$?
assert_status "removal cut halfway over an unpushed submodule: exit 1" 1 "$rc"
assert_contains "removal cut halfway over an unpushed submodule: says why" "$out" "vendor/lib has commits"
assert_eq "removal cut halfway over an unpushed submodule: the record stays" yes "$(listed "$P")"

# removing another workspace never drops a broken record on the way
P=$(broken AB-503 three 53)
S=$(mk AB-504 sound); done_pr AB-504-sound "$S" 54
bash "$WT" remove-if-safe "$S" >/dev/null 2>&1; rc=$?
assert_status "another removal: exit 0" 0 "$rc"
assert_eq "another removal: the broken record stays" yes "$(listed "$P")"

# a folder inside the main checkout, where git run in it would answer for the main checkout
git worktree add -q -b inner "$R/.claude/worktrees/inner" main; rm "$R/.claude/worktrees/inner/.git"
assert_eq "nested: broken, not the main checkout's state" "no broken" \
  "$(row "$R/.claude/worktrees/inner" | awk -F'\t' '{print $17, $18}')"

# a folder inside another repo: git run from it names that repo, which must not take the call over
git init -q "$SANDBOX/foreign"; git -C "$SANDBOX/foreign" commit -q --allow-empty -m x; mkdir "$SANDBOX/foreign/sub"
git worktree add -q -b out "$SANDBOX/foreign/sub/out" main; rm "$SANDBOX/foreign/sub/out/.git"
bash "$WT" remove "$SANDBOX/foreign/sub/out" >/dev/null 2>&1; rc=$?
assert_status "inside another repo: exit 0" 0 "$rc"
assert_eq "inside another repo: record gone" no "$(listed "$SANDBOX/foreign/sub/out")"

# a locked broken tree: git does not call it prunable, and its lock holds
git worktree add -q -b locked "$SANDBOX/locked" main; git worktree lock "$SANDBOX/locked"; rm "$SANDBOX/locked/.git"
assert_eq "locked: listed as broken" broken "$(row "$SANDBOX/locked" | awk -F'\t' '{print $18}')"
out=$(bash "$WT" remove "$SANDBOX/locked" 2>&1); rc=$?
assert_status "locked: exit 1" 1 "$rc"
assert_contains "locked: says why" "$out" "git worktree unlock"
# crew.sh release asks from inside the workspace's folder
out=$(bash "$WT" --repo "$SANDBOX/locked" remove-if-safe "$SANDBOX/locked" 2>&1); rc=$?
assert_eq "release's call: never 0" no "$([ "$rc" -eq 0 ] && echo yes || echo no)"
assert_eq "release's call: record stays" yes "$(listed "$SANDBOX/locked")"
assert_eq "locked: record stays" yes "$(listed "$SANDBOX/locked")"

# the repair the reason names brings it back
git worktree repair "$P" >/dev/null 2>&1
assert_eq "repair: not broken any more" yes "$(row "$P" | awk -F'\t' '$18 !~ /broken/ {print "yes"}')"

# Orca: its rm would delete the folder, so it is never asked
orca_on
P=$(broken AB-505 orca 55)
export FX_RM_PATH="$P"; reset_log
bash "$WT" remove "$P" >/dev/null 2>&1; rc=$?
assert_status "orca: exit 0" 0 "$rc"
assert_not_contains "orca: never worktree rm" "$(logged)" "worktree rm"
assert_eq "orca: record gone, file stays" "no mine" "$(listed "$P") $(kept "$P")"
unset FX_RM_PATH; orca_off

# a folder that is really gone still reads as already gone
G=$(mk AB-506 gone); rm -rf "$G"
out=$(bash "$WT" remove "$G" 2>&1); rc=$?
assert_status "gone: exit 0" 0 "$rc"
assert_contains "gone: says so" "$out" "already gone"
assert_eq "gone: record dropped" no "$(listed "$G")"

# create, dispatch and land never use a broken workspace, and name both ways out (highness#531)
refused() { # <label> <want rc> <rc> <path> <output>
  local q=$4; case "$q" in *' '*) q="'$q'" ;; esac   # a path with a space is quoted, ready to paste
  assert_status "$1: exit $2" "$2" "$3"
  assert_contains "$1: names the repair" "$5" "git worktree repair $q\`"
  assert_contains "$1: names the removal" "$5" "wt.sh remove $q\`"
}
echo brief > "$SANDBOX/brief"
P=$(broken AB-507 seven 57)
out=$(bash "$WT" create --kind ticket --key AB-507 --name "AB-507 · seven" --base main --branch task/dev/AB-507-seven 2>"$SANDBOX/err"); rc=$?
refused "create, a ticket" 1 "$rc" "$P" "$(cat "$SANDBOX/err")"
assert_eq "create: no row handed out" "" "$out"
reset_log; out=$(bash "$WT" dispatch "$P" --brief "$SANDBOX/brief" 2>&1); rc=$?
refused "dispatch" 1 "$rc" "$P" "$out"
assert_not_contains "dispatch: no session started" "$(logged)" "new-window"
out=$(bash "$WT" land "$P" --test true 2>&1); rc=$?
refused "land" 3 "$rc" "$P" "$out"
out=$(bash "$WT" find --ticket AB-507 2>"$SANDBOX/err"); rc=$?
refused "find" 0 "$rc" "$P" "$(cat "$SANDBOX/err")"
assert_eq "find: still says where it is" "$P" "$(printf '%s\n' "$out" | cut -f1)"
git worktree repair "$P" >/dev/null 2>&1
out=$(bash "$WT" create --kind ticket --key AB-507 --name "AB-507 · seven" --base main --branch task/dev/AB-507-seven 2>&1); rc=$?
assert_status "create, repaired: exit 0" 0 "$rc"
assert_contains "create, repaired: reused" "$out" "reusing"

# inside another checkout, where git run in the folder reads and moves that checkout
O="$SANDBOX/other"; git clone -q -b main "$UP" "$O"; echo trees/ > "$O/.git/info/exclude"
old_root=$HI_WT_ROOT; export HI_WT_ROOT="$O/trees"
V=$(bash "$WT" create --kind review --key 9 --name r9 --detach "$(git rev-parse HEAD)" 2>/dev/null | cut -f1)
W=$(bash "$WT" create --kind work --key w1 --name w1 --base main --branch work/w1 2>/dev/null | cut -f1)
rm "$V/.git" "$W/.git"
git commit -q --allow-empty -m next; git push -q origin main; git -C "$O" fetch -q
was=$(git -C "$O" symbolic-ref HEAD)
out=$(bash "$WT" create --kind review --key 9 --name r9 --detach "$(git rev-parse HEAD)" 2>&1); rc=$?
refused "create, a review at a new head" 1 "$rc" "$V" "$out"
assert_eq "create, a review: the checkout around it keeps its branch" "$was" "$(git -C "$O" symbolic-ref HEAD 2>&1)"
out=$(bash "$WT" create --kind work --key w1 --name w1 --base main --branch work/w1 2>&1); rc=$?
refused "create, work" 1 "$rc" "$W" "$out"
out=$(bash "$WT" land "$W" --test "touch $SANDBOX/ran" 2>&1); rc=$?
refused "land inside another checkout" 3 "$rc" "$W" "$out"
assert_eq "land inside another checkout: no tests run" no "$([ -e "$SANDBOX/ran" ] && echo yes || echo no)"

# land with no path, from inside one: never the checkout around it, a workspace or the main one
A=$(mk AB-508 outer); export HI_WT_ROOT=$old_root
git worktree add -q -b in-ws "$A/in" main; rm "$A/in/.git"; mkdir "$A/in/deep"
out=$(cd "$A/in/deep" && bash "$WT" land --test true 2>&1); rc=$?
refused "land from inside, in a workspace" 3 "$rc" "$A/in" "$out"
out=$(cd "$A/in" && bash "$WT" --repo "$R" land --test true 2>&1); rc=$?
refused "land from inside, with --repo" 3 "$rc" "$A/in" "$out"
I="$R/.claude/worktrees/inner"; rm -f "$I/.git"   # `git worktree repair` above brought back every broken tree
out=$(cd "$I" && bash "$WT" land --test true 2>&1); rc=$?
refused "land from inside, in the main checkout" 3 "$rc" "$I" "$out"

assert_summary
