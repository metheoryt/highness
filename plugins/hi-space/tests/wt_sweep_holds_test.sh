#!/usr/bin/env bash
# lib/wt.sh sweep, continued (_wt_sweep.sh): ignored files, the people in a workspace, fresh ones, a teardown that fails.
. "$(cd "$(dirname "$0")" && pwd)/_wt_sweep.sh"

# ignored files: an unknown one holds, a rebuildable, the main checkout's copy and the setup's own do not
P=$(landed env); echo SECRET=1 > "$P/.env"; stays "an ignored file nobody can rebuild" "$P" "git ignores .env"
echo SECRET=1 > "$R/.env"; assert_eq "the main checkout has the same file: goes" would "$(row "$(sweep --dry-run)" "$P" | cut -f1)"
echo SECRET=2 > "$R/.env"; stays "the main checkout's copy differs" "$P" "git ignores .env"; rm "$R/.env"; drop "$P"
P=$(landed deps); mkdir -p "$P/node_modules/x" "$P/tagged"; echo 1 > "$P/node_modules/x/a.js"
printf 'Signature: 8a477f597d28d172789f06886806bc55\n' > "$P/tagged/CACHEDIR.TAG"; echo 1 > "$P/tagged/blob"
assert_eq "dependencies and a marked cache: goes" removed "$(row "$(sweep)" "$P" | cut -f1)"
P=$(landed notes); mkdir "$P/notes"; echo idea > "$P/notes/a.md"; stays "notes in an ignored folder" "$P" "git ignores notes/a.md"; drop "$P"
# a clone inside it, which this repo ignores: what is in it counts, its own ignored files too
P=$(landed clone); mkdir "$P/notes"; git clone -q -b main "$UP" "$P/notes/app"
assert_eq "a clean clone inside, all of it on its remote: goes" would "$(row "$(sweep --dry-run)" "$P" | cut -f1)"
echo SECRET=1 > "$P/notes/app/.env"; stays "a clone inside with an ignored file" "$P" "git ignores notes/app/"; rm "$P/notes/app/.env"
git -C "$P/notes/app" worktree add -q --detach "$SANDBOX/of-inner"; stays "a clone inside with a worktree elsewhere" "$P" "git ignores notes/app/"
git -C "$P/notes/app" worktree remove "$SANDBOX/of-inner"
f=$(git -C "$P/notes/app" ls-files | sed -n 1p); git -C "$P/notes/app" update-index --assume-unchanged "$f"; echo more >> "$P/notes/app/$f"
stays "a clone inside with a change git was told to overlook" "$P" "git ignores notes/app/"
git -C "$P/notes/app" update-index --no-assume-unchanged "$f"; git -C "$P/notes/app" checkout -q -- "$f"
assert_eq "the same clone, clean again: goes" would "$(row "$(sweep --dry-run)" "$P" | cut -f1)"
(cd "$P/notes/app" && git checkout -q --detach && git commit -q --allow-empty -m left && git checkout -q main)
stays "a clone inside with a commit left on no branch" "$P" "git ignores notes/app/"
rm -rf "$P/notes/app"; git clone -q -b main "$UP" "$P/notes/app"
(cd "$P/notes/app" && git tag old "$(git commit-tree -m t 'HEAD^{tree}')")
assert_eq "a clone inside with a tag of its remote's on no branch: goes" would "$(row "$(sweep --dry-run)" "$P" | cut -f1)"
git -C "$P/notes/app" commit -q --allow-empty -m w; stays "a clone inside with an unpushed commit" "$P" "git ignores notes/app/"; drop "$P"
mkdir -p "$R/.git/hi"; printf '#!/bin/sh\necho PORT=1 > .env\n' > "$R/.git/hi/worktree-setup.sh"; chmod +x "$R/.git/hi/worktree-setup.sh"
P=$(HI_WT_SETUP="$HERE/../lib/worktree-setup.sh" landed setupmade)
assert_eq "what the setup made: goes" "PORT=1 would" "$(cat "$P/.env") $(row "$(sweep --dry-run)" "$P" | cut -f1)"
echo TOKEN=mine >> "$P/.env"; stays "what the setup made, edited since" "$P" "git ignores .env"; drop "$P"
P=$(landed hooksetup); (cd "$P" && bash "$HERE/../lib/worktree-setup.sh" >/dev/null 2>&1)
stays "the setup run by a hook, where an agent may write beside it: nothing is taken for its own" "$P" "git ignores .env"; drop "$P"
rm "$R/.git/hi/worktree-setup.sh"

# people: a process, a Claude session, an open entry of the register
P=$(landed proc); (cd "$P" && exec sleep 300) & pid=$!
stays "a process works in it" "$P" "pid $pid"; kill "$pid"; wait "$pid" 2>/dev/null; drop "$P"
P=$(landed noproc); mkdir -p "$SANDBOX/emptyproc"
printf '#!/bin/sh\nexit 1\n' > "$SHIM/lsof"; chmod +x "$SHIM/lsof"
out=$(HI_PROC="$SANDBOX/emptyproc" sweep); assert_contains "processes cannot be listed: stays" "$(row "$out" "$P")" "stays	$P	noproc	the processes"
rm "$SHIM/lsof"
printf '#!/bin/sh\nprintf "%%s\\n" "$2"\n' > "$SHIM/cygpath"; chmod +x "$SHIM/cygpath"
stays "Git Bash, where Windows programs are not seen" "$P" "the processes on this machine cannot be listed"; rm "$SHIM/cygpath"
mkdir -p "$ST/register"; printf '{"id":"t-1","kind":"goal","key":"AB-9","parent":"","workspace":"%s"}\n' "$P" > "$ST/register/t-1.json"
stays "an open entry of the register" "$P" "AB-9 is still open in the register"
echo '{ broken' > "$ST/register/t-1.json"; stays "the register cannot be read" "$P" "register of open work cannot be read"
rm -r "$ST/register"; drop "$P"

# fresh: with no work of its own it stays a day; then its ticket decides
F=$(mkw fresh)
out=$(HI_SWEEP_FRESH=1440 sweep); assert_contains "fresh, nothing done in it: stays" "$(row "$out" "$F")" "made or touched within a day"
age "$F"; out=$(HI_SWEEP_FRESH=1440 sweep); assert_eq "untouched for a day: removed" removed "$(row "$out" "$F" | cut -f1)"
F=$(landed justdone); out=$(HI_SWEEP_QUIET=60 sweep); assert_contains "landed a moment ago: stays for now" "$(row "$out" "$F")" "within the last hour"
age "$F"; out=$(HI_SWEEP_QUIET=60 sweep); assert_eq "landed, an hour quiet: removed" removed "$(row "$out" "$F" | cut -f1)"
printf '#!/bin/sh\n[ -s "$FX/role" ] || exit 1\nprintf '"'"'{"role":"%%s"}\\n'"'"' "$(cat "$FX/role")"\n' > "$STUB/tracker"
export HI_TRACKER_SH="$STUB/tracker"
printf '#!/bin/sh\nexit 3\n' > "$STUB/tracker3"; chmod +x "$STUB/tracker3"
T=$(bash "$WT" create --kind ticket --key AB-78 --name 'AB-78' --base origin/main --branch task/AB-78-x 2>/dev/null | cut -f1)
B="$SANDBOX/named"; git worktree add -q -b utf-8-fix "$B" origin/main
out=$(HI_TRACKER_SH="$STUB/tracker3" sweep)
assert_contains "the tracker refuses a recorded ticket's key: stays" "$(row "$out" "$T")" "AB-78 could not be read"
assert_eq "the tracker refuses what only the branch's name says: removed" removed "$(row "$out" "$B" | cut -f1)"; drop "$T"
T=$(bash "$WT" create --kind ticket --key AB-77 --name 'AB-77' --base origin/main --branch task/AB-77-x 2>/dev/null | cut -f1)
echo in_progress > "$FX/role"; stays "nothing done, its ticket open" "$T" "ticket AB-77 is open"
: > "$FX/role"; stays "nothing done, its ticket unreadable" "$T" "could not be read"
echo done > "$FX/role"; assert_eq "nothing done, its ticket done: removed" removed "$(row "$(sweep)" "$T" | cut -f1)"

# a teardown that fails, or that leaves something behind, keeps it; the timer then leaves it a day
P=$(landed badtd); printf '#!/bin/sh\nexit 7\n' > "$SANDBOX/td"
out=$(HI_WT_TEARDOWN="$SANDBOX/td" sweep); assert_eq "teardown failed: a failed row, still there" "failed yes" "$(row "$out" "$P" | cut -f1) $(there "$P")"
assert_contains "the timer does not try again the same day" "$(row "$(HI_SWEEP_TIMER=1 sweep)" "$P")" "failed within the last day"
printf '#!/bin/sh\nexec sleep 600\n' > "$SANDBOX/td"
out=$(HI_SWEEP_TEARDOWN=1 HI_WT_TEARDOWN="$SANDBOX/td" sweep); assert_contains "a teardown that hangs: ended, and kept" "$(row "$out" "$P") $(there "$P")" "did not end in 1s"
printf '#!/bin/sh\necho dump > dump.sql\n' > "$SANDBOX/td"
out=$(HI_WT_TEARDOWN="$SANDBOX/td" sweep); assert_contains "teardown left a file: kept" "$(row "$out" "$P")" "uncommitted: dump.sql"
assert_eq "teardown left a file: still there" yes "$(there "$P")"; drop "$P"
P=$(landed bgtd); printf '#!/bin/sh\ncd /; sleep 300 & echo $! > "%s/bg"\n' "$SANDBOX" > "$SANDBOX/td"
out=$(HI_WT_TEARDOWN="$SANDBOX/td" sweep); bg=$(cat "$SANDBOX/bg")
assert_eq "a teardown that leaves a process behind elsewhere: the sweep does not wait for it" "removed yes" "$(row "$out" "$P" | cut -f1) $(kill -0 "$bg" 2>/dev/null && echo yes)"; kill "$bg"

assert_summary
