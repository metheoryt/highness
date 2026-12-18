#!/usr/bin/env bash
# lib/wt.sh list --state, continued (_wt_state.sh): reused branch names, landing past the PR's
# head, trunk merged in after a squash, a closed PR's lagging HEAD, a stdin-reading gh, and memory
# links into a shared store.
. "$(cd "$(dirname "$0")" && pwd)/_wt_state.sh"

# 14. an old merged PR on a reused branch name: HEAD is not that PR's head → never finished
P=$(mk AB-108 reuse); pr task/dev/AB-108-reuse MERGED 18 0123456789012345678901234567890123456789
s=$(st AB-108-reuse)
assert_eq "old PR on a reused branch: not safe" no "$(col "$s" 17)"
assert_contains "old PR on a reused branch: reason pr-stale" "$(col "$s" 18)" pr-stale
assert_contains "old PR on a reused branch: the owner reads why" "$(bash "$WT" remove-if-safe "$P" 2>/dev/null)" "PR #18 is merged, but HEAD"

# 15. landed by `wt.sh land`: HEAD is a merge of trunk past the PR's head, trunk was fast-forwarded
# to it and the branch was not pushed again → not stale, safe
P=$(mk AB-109 landed); (cd "$P" && git commit -q --allow-empty -m work && git push -q origin HEAD)
PH=$(git -C "$P" rev-parse HEAD); pr task/dev/AB-109-landed MERGED 19 "$PH"
(cd "$P" && git fetch -q origin && git checkout -q --detach origin/main &&
  git commit -q --allow-empty -m 'trunk moved' && git push -q origin HEAD:main &&
  git checkout -q task/dev/AB-109-landed && git fetch -q origin &&
  git merge -q --no-ff --no-edit origin/main && git push -q origin HEAD:main) 2>/dev/null
git -C "$R" fetch -q origin
assert_eq "landed past the PR head: setup merged past it" yes \
  "$([ "$(git -C "$P" rev-parse HEAD)" != "$PH" ] && git -C "$R" merge-base --is-ancestor "$(git -C "$P" rev-parse HEAD)" origin/main && echo yes || echo no)"
s=$(st AB-109-landed)
assert_eq "landed past the PR head: no pr-stale" "" "$(col "$s" 18 | grep -o pr-stale)"
assert_eq "landed past the PR head: safe" yes "$(col "$s" 17)"

# 16. highness#196: the PR squash-merged, then trunk merged into the branch in the workspace and
# not pushed → its tree is a trunk commit's, nothing to lose; a commit on top is still refused
git fetch -q origin && git merge -q --ff-only origin/main
P=$(mk AB-116 mergeback); (cd "$P" && echo b > b.txt && git add b.txt && git commit -qm b &&
  echo b2 >> b.txt && git commit -qam b2 && git push -q origin HEAD)
PH=$(git -C "$P" rev-parse HEAD); pr task/dev/AB-116-mergeback MERGED 116 "$PH"
git merge -q --squash task/dev/AB-116-mergeback && git commit -qm 'squash AB-116' && git push -q origin main &&
  git push -q origin --delete task/dev/AB-116-mergeback
(cd "$P" && git fetch -q origin && git merge -q --no-edit origin/main) 2>/dev/null
git commit -q --allow-empty -m 'trunk moved after' && git push -q origin main
s=$(st AB-116-mergeback)
assert_eq "merged trunk after the squash: setup HEAD is a local merge" no \
  "$([ -n "$(git -C "$P" branch -r --contains HEAD)" ] && echo yes || echo no)"
assert_eq "merged trunk after the squash: pushed yes" yes "$(col "$s" 12)"
assert_eq "merged trunk after the squash: no reasons" "" "$(col "$s" 18)"
assert_eq "merged trunk after the squash: safe" yes "$(col "$s" 17)"
(cd "$P" && echo c > c.txt && git add c.txt && git commit -qm 'new work')
s=$(st AB-116-mergeback)
assert_eq "merged trunk after the squash, new commit on top: not safe" no "$(col "$s" 17)"
assert_contains "merged trunk after the squash, new commit on top: unpushed" "$(col "$s" 18)" unpushed
# a fresh tree whose tree is trunk's, on a reused branch with an old PR it does not descend from
P=$(mk AB-118 reuse2); pr task/dev/AB-118-reuse2 MERGED 118 "$PH"
assert_contains "fresh tree, old PR it does not descend from: pr-stale" "$(col "$(st AB-118-reuse2)" 18)" pr-stale

# 17. highness#196: the PR closed unmerged, HEAD only lags its last head → safe, also with the
# branch gone from origin; a commit on top of the lagging HEAD is still refused
P=$(mk AB-117 behind); (cd "$P" && git commit -q --allow-empty -m a1 && git commit -q --allow-empty -m a2 &&
  git push -q origin HEAD)
pr task/dev/AB-117-behind CLOSED 117 "$(git -C "$P" rev-parse HEAD)"; git -C "$P" reset -q --hard HEAD~1
s=$(st AB-117-behind)
assert_eq "lags the closed PR's head: no reasons" "" "$(col "$s" 18)"
assert_eq "lags the closed PR's head: safe" yes "$(col "$s" 17)"
git push -q origin --delete task/dev/AB-117-behind; git fetch -q --prune origin
s=$(st AB-117-behind)
assert_eq "lags the closed PR's head, branch gone: pushed yes" yes "$(col "$s" 12)"
assert_eq "lags the closed PR's head, branch gone: safe" yes "$(col "$s" 17)"
(cd "$P" && git commit -q --allow-empty -m 'new work')
s=$(st AB-117-behind)
assert_eq "lagging HEAD, new commit on top: not safe" no "$(col "$s" 17)"
assert_contains "lagging HEAD, new commit on top: unpushed" "$(col "$s" 18)" unpushed
(cd "$P" && git push -q origin HEAD)
assert_contains "lagging HEAD, new commit on top, pushed: pr-stale" "$(col "$(st AB-117-behind)" 18)" pr-stale

# 13. a command that reads stdin must not eat the remaining rows
n=$(bash "$WT" list | grep -c .)
touch "$FX/gh.drain"
assert_eq "stdin-reading gh: every row still listed" "$n" "$(bash "$WT" list --state 2>/dev/null | grep -c .)"
rm -f "$FX/gh.drain"

# 14. memory: .claude/memory as a whole-directory link into a shared store, excluded via info/exclude
P=$(mk AB-109 dirlink); (cd "$P" && git commit -q --allow-empty -m w && git push -q origin HEAD)
pr task/dev/AB-109-dirlink MERGED 19 "$(git -C "$P" rev-parse HEAD)"
mkdir -p "$SANDBOX/store" "$SANDBOX/store-other"; echo shared > "$SANDBOX/store/project.md"
mv "$R/.claude/memory" "$SANDBOX/main-memory-real"; ln -s "$SANDBOX/store" "$R/.claude/memory"
rm -rf "$P/.claude/memory"; mkdir -p "$P/.claude"; ln -s "$SANDBOX/store" "$P/.claude/memory"
for g in "$R" "$P"; do printf '.claude/memory\n' >> "$(git -C "$g" rev-parse --git-path info/exclude)"; done
assert_eq "memory dir link to main's: ok" ok "$(col "$(st AB-109-dirlink)" 13)"
assert_eq "memory dir link to main's: safe" yes "$(col "$(st AB-109-dirlink)" 17)"
rm "$P/.claude/memory"; ln -s "$SANDBOX/store-other" "$P/.claude/memory"
assert_eq "memory dir link elsewhere: unique" unique "$(col "$(st AB-109-dirlink)" 13)"
# 15. the main checkout has no copy (memory linked per checkout from elsewhere): a link out of
# the tree loses nothing; one into it does
rm "$R/.claude/memory"
assert_eq "no main copy, dir link out of the tree: ok" ok "$(col "$(st AB-109-dirlink)" 13)"
assert_eq "no main copy, dir link out of the tree: safe" yes "$(col "$(st AB-109-dirlink)" 17)"
mkdir -p "$P/notes"; rm "$P/.claude/memory"; ln -s ../notes "$P/.claude/memory"
assert_eq "no main copy, link into the tree: unique" unique "$(col "$(st AB-109-dirlink)" 13)"
rm "$P/.claude/memory"; rmdir "$P/notes"; ln -s "$SANDBOX/store" "$P/.claude/memory"
mv "$SANDBOX/main-memory-real" "$R/.claude/memory"

assert_summary
