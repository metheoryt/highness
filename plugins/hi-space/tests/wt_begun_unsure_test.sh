#!/usr/bin/env bash
# lib/wt.sh begun, continued (_wt_begun.sh): what cannot be told changes nothing, what another entry holds is left to it, and
# the timer goes over every repo only behind the person's own setting.
. "$(cd "$(dirname "$0")" && pwd)/_wt_begun.sh"

branch old; begun 4 >/dev/null

# ── what cannot be told ──────────────────────────────────────────────────────
echo 1 >"$FX/gh.rc"; tip=$(git -C "$R" rev-parse old); git -C "$R" branch -qD old
assert_contains "the forge is silent about a branch that is gone: the clone is named as well" "$(begun 4)" "its forge did not answer about every branch"
git -C "$R" branch -q old "$tip"
branch dark; out=$(begun 4)
assert_eq "the forge is silent: nothing is added" "" "$(of dark .id)"
assert_contains "and that is said" "$out" "whether branch dark has landed could not be told"
assert_contains "and of the clone, so the pulse names it" "$out" "its forge did not answer about every branch"
assert_contains "the open pull requests too" "$out" "its open pull requests could not be read"
git -C "$R" branch -qD old; begun 4 >/dev/null; assert_eq "nor is what is known finished" "yes" "$([ -n "$(of old .id)" ] && echo yes)"
rm "$FX/gh.rc"; begun 4 >/dev/null; assert_eq "it answers: finished" "dropped deleted" "$(ended old)"
git -C "$R" remote set-head origin -d; branch2=$(begun 4)
assert_contains "no origin/HEAD: said" "$branch2" "origin/HEAD is not set"
assert_eq "no origin/HEAD: what is known stays" yes "$([ -n "$(of dark .id)" ] && echo yes)"
git -C "$R" remote set-head origin main

git -C "$R" branch -q -D dark; begun 4 >/dev/null; branch far-off; at=$(git -C "$R" config remote.origin.url)
git -C "$R" config remote.origin.url https://git.example.com/acme/app.git; out=$(begun 4)
assert_eq "a forge nobody knows: nothing is added on a guess" "" "$(of far-off .id)"
assert_contains "and the branch is named" "$out" "whether branch far-off has landed could not be told"
printf '{"forge":{"commands":{"pr_view":": {{BRANCH}}; printf \\"%%s\\" \\u0027{\\"state\\":\\"none\\"}\\u0027"}}}' >"$HIGHNESS_CONFIG"
assert_eq "with a command of the person's that answers for it, it is" add "$(did "$(begun 4)" "branch far-off")"
echo '{}' >"$HIGHNESS_CONFIG"; git -C "$R" config remote.origin.url "$at"; git -C "$R" branch -qD far-off; begun 4 >/dev/null; branch dark; begun 4 >/dev/null

# ── who has it already ───────────────────────────────────────────────────────
git -C "$R" worktree add -q "$SANDBOX/ws" dark
reg add K-1 "$(jq -nc --arg w "R::$SANDBOX/ws" '{kind: "pointer", parent: "inbox", key: "K-1", workspace: $w}')"
begun 4 >/dev/null; assert_eq "a worker took its workspace: the entry leaves for it" "joined held by K-1" "$(ended dark)"
assert_eq "and is not made while it has it" held "$(did "$(begun 4)" "branch dark")"
reg finish K-1 '{"state":"done"}'

# another person's branch, checked out to look at it
git -C "$R" checkout -q -b theirs origin/main; echo t >"$R/t.txt"; git -C "$R" add .; git -C "$R" -c user.email=o@o commit -qm t --author='o <o@o>'; sha=$(git -C "$R" rev-parse HEAD); git -C "$R" checkout -q main; git -C "$R" branch -qD theirs
git -C "$R" config user.email me@me; GIT_COMMITTER_EMAIL=o@o git -C "$R" branch theirs "$sha"
assert_eq "another person's branch is not the person's work" "" "$(did "$(begun 4)" "branch theirs")"
git -C "$R" config user.email t@t

# ── open pull requests ───────────────────────────────────────────────────────
mine far 9 0; assert_eq "an open pull request with no branch here" add "$(did "$(begun 4)" "branch far: pull request #9 is open")"
mine far 9 3; assert_eq "it moved since: the same entry, up to date" update "$(did "$(begun 4)" "branch far")"
reg add L-1 '{"kind":"pointer","parent":"inbox","refs":["acme/app#9"]}'; begun 4 >/dev/null
assert_eq "an entry that names it has it" "joined held by L-1" "$(ended far)"
reg finish L-1 '{"state":"done"}'; begun 9 >/dev/null; echo '[]' >"$FX/prs/.json"
echo '{"state":"CLOSED","number":9,"url":"u"}' >"$FX/prs/view-9.json"; begun 9 >/dev/null
assert_eq "closed without a merge: given up" "dropped closed" "$(ended far)"

# a local branch of another name than the one its pull request is from
branch near; git -C "$R" push -q origin near:other; git -C "$R" fetch -q
mine other 11 0 "$(git -C "$R" rev-parse near)"; begun 4 >/dev/null
prs() { found | jq -r 'select(.branch == "near" or .branch == "other") | "\(.branch) \(.pr // "" | sub(".*/"; "") | if . == "" then "-" else . end)"' | sort | tr '\n' ' '; }
assert_eq "tracking nothing: the branch and the pull request are two" "near - other 11 " "$(prs)"
git -C "$R" branch -q -u origin/other near
# Its head moved on the forge since, to a commit this clone does not have.
mine other 11 0 1234567890123456789012345678901234567890; out=$(begun 4)
assert_eq "one entry, with the pull request of the branch it tracks" "near 11 " "$(prs)"
assert_eq "the pull request's own one went over to it" "joined carried" "$(ended other)"
git -C "$R" checkout -q near; echo more >"$R/more.txt"; git -C "$R" add .; git -C "$R" commit -qm more; git -C "$R" checkout -q main
reg add W-1 '{"kind":"pointer","parent":"inbox","key":"W-1","pr":"https://github.com/acme/app/pull/11"}'; begun 4 >/dev/null
assert_eq "commits of its own beside that pull request, which a worker holds: still an entry" "near - " "$(prs)"
assert_eq "what is gone from an entry does not make it change each time" keep "$(did "$(begun 4)" "branch near")"
reg finish W-1 '{"state":"done"}'
echo '[]' >"$FX/prs/.json"; git -C "$R" branch -qD near; begun 4 >/dev/null

# a pull request known from this clone, then its branch found in another clone of the same repo
mine twin 14 0; begun 4 >/dev/null; git clone -q "$(git -C "$R" config remote.origin.url | sed "s|^https.*|$UP|")" "$SANDBOX/two" 2>/dev/null
git -C "$SANDBOX/two" config user.email t@t; git -C "$SANDBOX/two" config remote.origin.url "$(git -C "$R" config remote.origin.url)"
git -C "$SANDBOX/two" checkout -q -b twin; echo w >"$SANDBOX/two/w.txt"; git -C "$SANDBOX/two" add .; git -C "$SANDBOX/two" commit -qm w
mkdir -p "$ST/workspaces"; printf '%s\n' "$R" "$SANDBOX/two" >"$ST/workspaces/repos"; begun 4 --all >/dev/null
assert_eq "one entry for it, where the branch is" "$SANDBOX/two" "$(of twin .clone)"
rm -rf "$SANDBOX/two"; reg remove "$(of twin .id)"; echo '[]' >"$FX/prs/.json"; rm -r "$ST/begun"

# commits and changes on no branch, while origin/HEAD is not set
git -C "$R" worktree add -q --detach "$SANDBOX/loose" origin/main; echo l >"$SANDBOX/loose/l.txt"; git -C "$SANDBOX/loose" add .; git -C "$SANDBOX/loose" commit -qm l; echo c >"$SANDBOX/loose/c.txt"; begun 4 >/dev/null
git -C "$R" remote set-head origin -d; begun 4 >/dev/null; git -C "$R" remote set-head origin main
assert_eq "its commits are not forgotten" yes "$(found | jq -r --arg p "$SANDBOX/loose" 'select(.path == $p and (.tip // "") != "") | "yes"')"
git -C "$R" worktree remove --force "$SANDBOX/loose"; begun 4 >/dev/null

# ── what the forge is asked ──────────────────────────────────────────────────
branch elsewhere; pr elsewhere MERGED 12 1234567890123456789012345678901234567890
out=$(begun 4)
assert_contains "merged at a commit this clone never had: it cannot be told" "$out" "whether branch elsewhere has landed could not be told"
assert_eq "that is said of the branch, not of the clone" unsure "$(printf '%s\n' "$out" | awk -F'\t' '/elsewhere/ { print $1 }')$(printf '%s\n' "$out" | grep '^unread')"
git -C "$R" branch -qD elsewhere
branch m1; pr m1 MERGED 13 "$(git -C "$R" rev-parse m1)"; branch m2
begun 4 >/dev/null; git -C "$R" for-each-ref --format='%(refname:lstrip=2)' refs/heads >"$SANDBOX/left"
: >"$WT_TEST_LOG"; begun 4 >/dev/null
assert_eq "a branch that landed is not asked about again" "0 1" "$(grep -c -- '--head m1 ' "$WT_TEST_LOG") $(grep -c -- '--head m2 ' "$WT_TEST_LOG")"
git -C "$R" branch -qD m1 m2; begun 4 >/dev/null
branch n1; branch n2; branch n3
# The first of them is held by a worker, so it never gets an entry and is asked about each time.
git -C "$R" worktree add -q "$SANDBOX/n1" n1; reg add N-1 "$(jq -nc --arg w "R::$SANDBOX/n1" '{kind: "pointer", parent: "inbox", key: "N-1", workspace: $w}')"
# dark is asked about first: it has an entry.
for i in 1 2 3 4; do HI_BEGUN_ASKS=1 begun 4 >"$SANDBOX/asked"; done
assert_eq "one ask a pass: four passes reach four branches" "n2 n3" "$(found | jq -r 'select(.branch | startswith("n")) | .branch' | sort | tr '\n' ' ' | sed 's/ $//')"
assert_contains "and what was put off is said" "$(cat "$SANDBOX/asked")" "too many branches to ask the forge about"
reg finish N-1 '{"state":"done"}'; git -C "$R" worktree remove --force "$SANDBOX/n1"; git -C "$R" branch -qD n1 n2 n3; begun 4 >/dev/null

# ── changes in a clone that is pulled every day ──────────────────────────────
echo keep >"$R/keep.txt"; touch -t 202006010000 "$R/keep.txt"
git -C "$R" commit -q --allow-empty -m up; git -C "$R" push -q origin main
begun 0 >/dev/null; assert_eq "the pull is not the person touching them: found" "2020" "$(of main '.touched[:4]')"
rm "$R/keep.txt"; begun 4 >/dev/null

# ── one pull request, two clones; and somebody else's branch of its name ─────
mine else 21 0; begun 4 >/dev/null; one=$(of else .id); url=$(git -C "$R" config remote.origin.url)
git clone -q "$R" "$SANDBOX/two" 2>/dev/null; git -C "$SANDBOX/two" config user.email t@t; git -C "$SANDBOX/two" config remote.origin.url "$url"
(R="$SANDBOX/two" begun 4 >/dev/null); assert_eq "a pull request with no branch here, held by an entry of another clone: once" "$one" "$(of else .id)"
branch bobs; git -C "$R" update-ref refs/remotes/bob/else bobs; git -C "$R" config remote.bob.url x; git -C "$R" config remote.bob.fetch '+refs/heads/*:refs/remotes/bob/*'
git -C "$R" config branch.bobs.remote bob; git -C "$R" config branch.bobs.merge refs/heads/else; begun 4 >/dev/null
assert_eq "a branch that tracks one of that name in another remote is not of that pull request" "none $one" "$(of bobs '.pr // "none"') $(of else .id)"
echo '[]' >"$FX/prs/.json"; git -C "$R" branch -qD bobs; git -C "$R" update-ref -d refs/remotes/bob/else; begun 4 >/dev/null

# ── every repo, by the timer ─────────────────────────────────────────────────
mkdir -p "$ST/workspaces"; printf '%s\n' "$R" >"$ST/workspaces/repos"; branch late
timer() { (cd "$SANDBOX" && HI_NOW=$((NOW + $1 * DAY)) bash "$WT" begun --timer 2>&1); }
mkdir -p "$R/.claude"; echo '{"begun":{"enabled":true}}' >"$R/.claude/highness.json"
timer 5 >/dev/null; assert_eq "off, though a repo's file says on: nothing" "no no" "$([ -e "$ST/begun/last.json" ] && echo yes || echo no) $([ -n "$(of late .id)" ] && echo yes || echo no)"
rm -r "$R/.claude"; echo '{"begun":{"enabled":true}}' >"$HIGHNESS_CONFIG"
mkdir -p "$HOME/.config/orca/profiles" "$ST/begun"; echo $((NOW + 3 * DAY)) >"$ST/begun/tried"
blind() { (orca_on; HI_ORCA="$SANDBOX/none" timer "$1" >/dev/null); }
rm "$ST/begun/tried"; blind 4; assert_eq "the first of all: not a search by the one that cannot reach it, and the other's turn is now" "$((NOW + 3 * DAY)) no" "$(cat "$ST/begun/tried") $([ -e "$ST/begun/last.json" ] && echo yes || echo no)"
blind 4; assert_eq "a timer that cannot reach this machine's Orca leaves the day to one that can" $((NOW + 3 * DAY)) "$(cat "$ST/begun/tried")"
blind 5; assert_eq "nobody took it for a day more: it runs, and says what it could not read" Orca "$(jq -r '.unread[0].repo' "$ST/begun/last.json")"
rm -r "$HOME/.config/orca" "$ST/begun/tried"
timer 5 >/dev/null; assert_eq "on: found" yes "$([ -n "$(of late .id)" ] && echo yes)"
assert_eq "the pass is written down" "1 1 0" "$(jq -r '"\(.repos) \(.read) \(.unread | length)"' "$ST/begun/last.json")"
git -C "$R" branch -qD late; timer 5 >/dev/null; assert_eq "once a day" yes "$([ -n "$(of late .id)" ] && echo yes)"
line() { (cd "$SANDBOX" && HI_NOW=$((NOW + $1 * DAY)) bash "$WT" begun --section); }
assert_contains "the pulse has one line of it" "$(line 5)" 'pieces of begun work lie in the clones'
assert_contains "a search that stopped says so" "$(line 9)" 'it has stopped'
mv "$R" "$R.away"; timer 7 >/dev/null
assert_eq "a clone that is gone is unread, and its entries stay" "its folder is gone yes" "$(jq -r '.unread[0].why' "$ST/begun/last.json") $([ -n "$(of late .id)" ] && echo yes)"
mv "$R.away" "$R"
echo broken >"$ST/register/bad.json"; out=$(begun 9); rc=$?
assert_eq "the register cannot be read: it stops, and says so" "1 begun: the register cannot be read, so nothing was looked at" "$rc ${out#wt: }"
: >"$ST/register/bad.json"; out=$(begun 9); assert_eq "nor with an empty entry in it" "1 begun: the register cannot be read, so nothing was looked at" "$? ${out#wt: }"
rm "$ST/register/bad.json"
assert_summary
