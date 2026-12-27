#!/usr/bin/env bash
# lib/wt.sh begun (wt-begun.sh): begun work left lying in a clone gets an entry of the register once it is quiet, and is not
# touched; it leaves when it landed or is gone; what cannot be told adds nothing and finishes nothing.
. "$(cd "$(dirname "$0")" && pwd)/_wt_begun.sh"

# ── what is found, and that it is only looked at ─────────────────────────────
branch left; echo half >"$R/half.txt"
print() { (cd "$R" && find . -type f ! -path './.git/hi/*' -exec cksum {} + | sort; git for-each-ref; git status --porcelain); }
before=$(print)
out=$(begun 1); assert_eq "touched a day ago: nothing yet" "" "$out"
assert_eq "dry run: says what it would add" "add add" "$(begun 4 --dry-run | cut -f1 | tr '\n' ' ' | sed 's/ $//')"
assert_eq "dry run: adds nothing" "" "$(found)"
out=$(begun 4)
assert_eq "a quiet branch by hand is an entry" "add" "$(did "$out" "branch left: 1 commit not in origin/main")"
assert_eq "so is a change not committed" "add" "$(did "$out" "branch main: 1 file not committed")"
assert_eq "it says what would show it is over" "its commits are in origin/main, or its branch is deleted" "$(of left .ends)"
assert_eq "a pointer with no key, refs or goal" "pointer inbox false false" "$(of left '"\(.kind) \(.parent) \(has("key")) \(has("refs"))"')"
assert_eq "nothing in the clone changed" "$before" "$(print)"
assert_eq "again: the same two, nothing new" "keep keep" "$(begun 4 | cut -f1 | tr '\n' ' ' | sed 's/ $//')"
assert_eq "it never rises, however long it waits" "" "$(HIGHNESS_NOW=2099-01-01T00:00:00Z reg rises | jq -r 'select(.id | startswith("begun-")) | .id')"

# ── how it leaves ────────────────────────────────────────────────────────────
rm "$R/half.txt"; squash left; begun 4 >/dev/null
assert_eq "the change is gone: done" "done clean" "$(ended main)"
branch merged; pr merged MERGED 5 "$(git -C "$R" rev-parse merged)"
assert_eq "at the head of a merged pull request: not begun work" "" "$(did "$(begun 4)" "branch merged")"
git -C "$R" checkout -q merged; echo more >>"$R/merged.txt"; git -C "$R" commit -qam more; git -C "$R" checkout -q main
out=$(begun 4); assert_eq "a commit made after the merge is" add "$(did "$out" "#5 was merged at another commit")"
tip=$(git -C "$R" rev-parse merged); git -C "$R" branch -qD merged; begun 4 >/dev/null
assert_eq "its branch deleted: given up, the log keeps the tip" "dropped deleted $tip" "$(ended merged) $(reg log read --kind decision | jq -r 'select(.facts.branch == "merged") | .facts.tip' | tail -1)"

# ── given up by the person ───────────────────────────────────────────────────
branch old; begun 4 >/dev/null
reg add K-9 '{"kind":"pointer","parent":"inbox","key":"K-9"}'; begun 0 --drop K-9 >/dev/null
reg finish "$(of old .id)" '{"state":"done","overdue":"done"}'; begun 4 >/dev/null
assert_eq "called over by the person, the branch still there: not brought again" "" "$(of old .id)"
reg add "$(reg log read --kind decision | jq -r 'select(.facts.branch == "old") | .entry' | tail -1)" "$(reg log read --kind decision | jq -c 'select(.facts.branch == "old") | .facts' | tail -1)"
assert_eq "--drop takes only begun work" K-9 "$(reg get K-9 | jq -r .id)"
begun 0 --drop "$(of old .id)" >/dev/null; assert_eq "--drop: it leaves, the branch stays" "dropped person yes" "$(ended old) $(git -C "$R" rev-parse -q --verify old >/dev/null && echo yes)"
assert_eq "given up: the same commits are not brought again" given-up "$(did "$(begun 4)" "branch old")"
git -C "$R" checkout -q old; git -C "$R" commit -q --allow-empty -m new; echo n >"$R/n.txt"; git -C "$R" add n.txt; git -C "$R" commit -qm n; git -C "$R" checkout -q main
assert_eq "new ones are" add "$(did "$(begun 4)" "branch old")"
assert_eq "and it is open again" open "$(reg state "$(of old .id)" | jq -r .state)"
mine old 8 0; echo x >"$R/x.txt"; git -C "$R" checkout -q old; begun 4 >/dev/null
assert_eq "commits, changes and an open pull request of one branch are one entry, with all three" "app, branch old: 3 commits not in origin/main, 1 file not committed, pull request #8 is open" "$(of old .title)"
begun 0 --drop "$(of old .id)" >/dev/null
echo '[]' >"$FX/prs/.json"; assert_eq "given up, then its pull request closed: it stays given up" given-up "$(did "$(begun 4)" "branch old")"
rm "$R/x.txt"; assert_eq "then its changes thrown away: the same" given-up "$(did "$(begun 4)" "branch old")"
git -C "$R" checkout -q main

# ── what became of it ────────────────────────────────────────────────────────
branch re; begun 4 >/dev/null; git -C "$R" branch -qf re origin/main; begun 4 >/dev/null
assert_eq "its branch set to other commits, all landed: not called deleted" "done replaced" "$(ended re)"
git -C "$R" worktree add -q "$SANDBOX/gone" -b gone origin/main; echo g >"$SANDBOX/gone/g.txt"; begun 4 >/dev/null
rm -rf "$SANDBOX/gone"; out=$(begun 4)
assert_eq "the folder is not there, git lists it: the entry stays" yes "$([ -n "$(of gone .id)" ] && echo yes)"
branch away; git -C "$R" worktree add -q "$SANDBOX/away" away; echo a >"$SANDBOX/away/a.txt"; begun 4 >/dev/null
was=$(of away '"\(.dirty) \(.path) \(.tip)"'); mv "$SANDBOX/away" "$SANDBOX/away.off"; begun 4 >/dev/null
assert_eq "with commits too: nothing of the entry is lost" "$was" "$(of away '"\(.dirty) \(.path) \(.tip)"')"
mv "$SANDBOX/away.off" "$SANDBOX/away"
git -C "$R" worktree add -q --detach "$SANDBOX/off" origin/main; echo o >"$SANDBOX/off/o.txt"; git -C "$SANDBOX/off" add .; git -C "$SANDBOX/off" commit -qm o; begun 4 >/dev/null
mv "$SANDBOX/off" "$SANDBOX/off.off"; begun 4 >/dev/null
assert_eq "commits on no branch, their checkout away: the entry stays" yes "$(found | jq -r --arg p "$SANDBOX/off" 'select(.path == $p and .tip != null) | "yes"')"
mv "$SANDBOX/off.off" "$SANDBOX/off"
git -C "$R" worktree prune; begun 4 >/dev/null
assert_eq "git lists it no more: the changes are gone, never clean" "dropped deleted" "$(ended gone)"
assert_summary
