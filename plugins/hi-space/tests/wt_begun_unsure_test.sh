#!/usr/bin/env bash
# lib/wt.sh begun, continued (_wt_begun.sh): what cannot be told changes nothing, what another entry holds is left to it, and
# the timer goes over every repo only behind the person's own setting.
. "$(cd "$(dirname "$0")" && pwd)/_wt_begun.sh"

branch old; begun 4 >/dev/null

# ── what cannot be told ──────────────────────────────────────────────────────
branch dark; echo 1 >"$FX/gh.rc"; out=$(begun 4)
assert_eq "the forge is silent: nothing is added" "" "$(of dark .id)"
assert_contains "and that is said" "$out" "whether branch dark has landed could not be told"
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

# ── every repo, by the timer ─────────────────────────────────────────────────
mkdir -p "$ST/workspaces"; printf '%s\n' "$R" >"$ST/workspaces/repos"; branch late
timer() { (cd "$SANDBOX" && HI_NOW=$((NOW + $1 * DAY)) bash "$WT" begun --timer 2>&1); }
mkdir -p "$R/.claude"; echo '{"begun":{"enabled":true}}' >"$R/.claude/highness.json"
timer 5 >/dev/null; assert_eq "off, though a repo's file says on: nothing" "no no" "$([ -e "$ST/begun/last.json" ] && echo yes || echo no) $([ -n "$(of late .id)" ] && echo yes || echo no)"
rm -r "$R/.claude"; echo '{"begun":{"enabled":true}}' >"$HIGHNESS_CONFIG"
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
rm "$ST/register/bad.json"
assert_summary
