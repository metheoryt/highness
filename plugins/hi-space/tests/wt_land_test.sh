#!/usr/bin/env bash
# lib/wt.sh land — merge the trunk in, test, check the trunk did not move, fast-forward, push.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"

mk_repo
printf 'base\n' > "$R/a.txt"; git -C "$R" add a.txt; git -C "$R" commit -q -m a; git -C "$R" push -q origin main
cd "$R"

# OTHER: another agent's clone; `other_push <file>` lands a commit on origin/main from it.
OTHER="$SANDBOX/other"; git clone -q -b main "$UP" "$OTHER"
other_push() { (cd "$OTHER" && git pull -q --no-rebase origin main && printf '%s\n' "$1" > "$1" &&
  git add "$1" && git commit -q -m "other $1" && git push -q origin main); }
mk() { bash "$WT" create --kind ticket --key "$1" --name "$1 · land" --base origin/main --branch "task/$1" 2>/dev/null | cut -f1; }
work() { (cd "$1" && printf '%s\n' "$2" > "$2" && git add "$2" && git commit -q -m "work $2"); }
origin_main() { git -C "$UP" rev-parse main; }
# A test command that counts its runs in $SANDBOX/runs.
RUNS="$SANDBOX/runs"
TEST_OK="echo run >> '$RUNS'"
runs() { [ -f "$RUNS" ] && wc -l < "$RUNS" | tr -d ' ' || echo 0; }

# --- main moved during the suite: land merges it in, tests again, then lands ----------------
P=$(mk AB-1); work "$P" w1; : > "$RUNS"
# The first run of the suite pushes another agent's commit, as if it landed meanwhile.
MOVE="echo run >> '$RUNS'; [ \$(wc -l < '$RUNS') -gt 1 ] || ( cd '$OTHER' && git pull -q --no-rebase origin main && echo m > moved && git add moved && git commit -q -m moved && git push -q origin main )"
out=$(bash "$WT" land "$P" --test "$MOVE" 2>"$SANDBOX/err"); rc=$?
err=$(cat "$SANDBOX/err")
assert_status   "moved: exit 0" 0 "$rc"
assert_eq       "moved: the suite ran again after the merge" 2 "$(runs)"
assert_contains "moved: says the trunk moved" "$err" "moved during the tests"
assert_not_contains "moved: caught before the main checkout moved (no refused push)" "$err" "was refused"
head=$(git -C "$P" rev-parse HEAD)
assert_eq       "moved: prints path, branch, sha" "$(printf '%s\ttask/AB-1\t%s' "$P" "$head")" "$out"
assert_eq       "moved: origin/main is the branch head" "$head" "$(origin_main)"
assert_eq       "moved: the main checkout is fast-forwarded" "$head" "$(git -C "$R" rev-parse HEAD)"
assert_eq       "moved: the other agent's commit is kept" yes \
  "$(git -C "$R" cat-file -e HEAD:moved 2>/dev/null && echo yes || echo no)"
assert_eq       "moved: the work is on main" yes "$(git -C "$R" cat-file -e HEAD:w1 2>/dev/null && echo yes || echo no)"

# --- the refresh of the clones holds a lock each time land needs it: tried again ----------------
# Every fetch of land fails once, and so does the fast-forward, while another agent's push gets in
# before land's own: the push is refused, and land goes round again.
P=$(mk AB-9); work "$P" w9; : > "$RUNS"; real=$(command -v git)
cat > "$SHIM/git" <<EOF
#!/usr/bin/env bash
once() { [ -e "$SANDBOX/lock.\$1" ] && { rm "$SANDBOX/lock.\$1"; return 1; }; : > "$SANDBOX/lock.\$1"; }
case " \$* " in
  *" fetch -q origin "*) ! once fetch || { echo "error: cannot lock ref 'refs/remotes/origin/main'" >&2; exit 1; } ;;
  *" merge -q --ff-only "*) if once merge; then
    [ -e "$SANDBOX/pushed" ] || { : > "$SANDBOX/pushed"; cd "$OTHER" && "$real" pull -q --no-rebase origin main &&
      echo n > got-in && "$real" add got-in && "$real" commit -q -m got-in && "$real" push -q origin main; }
    echo "fatal: Unable to create index.lock" >&2; exit 1; fi ;;
esac
exec "$real" "\$@"
EOF
chmod +x "$SHIM/git"
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
rm "$SHIM/git"; hash -r
assert_status   "locks held: landed all the same" 0 "$rc"
assert_contains "locks held: the refused push is told for what it is" "$out" "was refused"
assert_eq       "locks held: the suite ran once more for the other push alone" 2 "$(runs)"
assert_eq       "locks held: the main checkout is at the trunk" "$(origin_main)" "$(git -C "$R" rev-parse HEAD)"

# --- main checkout dirty: refused before anything runs ------------------------------------------
P=$(mk AB-2); work "$P" w2; : > "$RUNS"; before=$(origin_main)
printf 'local edit\n' >> "$R/a.txt"
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_status   "dirty main: refused (exit 3)" 3 "$rc"
assert_contains "dirty main: says why" "$out" "uncommitted changes"
assert_eq       "dirty main: the suite did not run" 0 "$(runs)"
assert_eq       "dirty main: nothing pushed" "$before" "$(origin_main)"
assert_eq       "dirty main: the edit is untouched" 'local edit' "$(tail -1 "$R/a.txt")"
git -C "$R" checkout -q -- a.txt

# --- the main checkout gets dirty during the suite: refused before the fast-forward ----------
: > "$RUNS"
out=$(bash "$WT" land "$P" --test "echo run >> '$RUNS'; echo x >> '$R/a.txt'" 2>&1); rc=$?
assert_status   "dirtied during the suite: exit 3" 3 "$rc"
assert_eq       "dirtied during the suite: nothing pushed" "$before" "$(origin_main)"
git -C "$R" checkout -q -- a.txt

# --- the main checkout is not on the trunk ---------------------------------------------------
git -C "$R" checkout -q -b side
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_status   "main off trunk: exit 3" 3 "$rc"
assert_contains "main off trunk: says so" "$out" "is not on main"
git -C "$R" checkout -q main

# --- no test command: refused; land.test from the repo's config is used ----------------------
out=$(bash "$WT" land "$P" 2>&1); rc=$?
assert_status   "no test command: exit 3" 3 "$rc"
assert_contains "no test command: names the key" "$out" "land.test"
# the person's own local file sets it, with no shared file there (highness#613)
: > "$RUNS"; mkdir -p "$R/.claude"
printf '{"land":{"test":"echo mine >> \\"%s\\""}}\n' "$RUNS" > "$R/.claude/highness.local.json"
bash "$WT" land "$P" >/dev/null 2>&1; rc=$?
assert_status   "local land.test, no shared file: exit 0" 0 "$rc"
assert_eq       "local land.test, no shared file: it ran" mine "$(cat "$RUNS")"
rm "$R/.claude/highness.local.json"
mkdir -p "$P/.claude"; printf '{"land":{"test":"echo cfg >> \\"%s\\""}}\n' "$RUNS" > "$P/.claude/highness.json"
(cd "$P" && git add .claude/highness.json && git commit -q -m cfg)
: > "$RUNS"
out=$(bash "$WT" land "$P" 2>/dev/null); rc=$?
assert_status   "config land.test: exit 0" 0 "$rc"
assert_eq       "config land.test: it ran" cfg "$(cat "$RUNS")"
assert_eq       "config land.test: landed" "$(git -C "$P" rev-parse HEAD)" "$(origin_main)"

# --- from inside the workspace, no path -------------------------------------------------------
P=$(mk AB-3); work "$P" w3
out=$(cd "$P" && bash "$WT" land --test true 2>/dev/null); rc=$?
assert_status   "no path, from inside: exit 0" 0 "$rc"
assert_eq       "no path, from inside: landed" "$(git -C "$P" rev-parse HEAD)" "$(origin_main)"

# --- failing tests: nothing lands --------------------------------------------------------------
P=$(mk AB-4); work "$P" w4; before=$(origin_main)
out=$(bash "$WT" land "$P" --test false 2>&1); rc=$?
assert_status   "tests fail: exit 1" 1 "$rc"
assert_eq       "tests fail: nothing pushed" "$before" "$(origin_main)"
assert_eq       "tests fail: main checkout untouched" "$before" "$(git -C "$R" rev-parse HEAD)"

# --- a conflict: the merge is aborted -------------------------------------------------------------
P=$(mk AB-5); (cd "$P" && echo mine > a.txt && git commit -q -am mine)
(cd "$OTHER" && git pull -q --no-rebase origin main && echo theirs > a.txt && git commit -q -am theirs && git push -q origin main)
before=$(origin_main)
out=$(bash "$WT" land "$P" --test true 2>&1); rc=$?
assert_status   "conflict: exit 1" 1 "$rc"
assert_contains "conflict: says so" "$out" "conflicts"
assert_eq       "conflict: the merge is aborted" "" "$(git -C "$P" status --porcelain)"
assert_eq       "conflict: nothing pushed" "$before" "$(origin_main)"

# --- the trunk never stops moving: gives up after HI_WT_LAND_TRIES ---------------------------
P=$(mk AB-6); work "$P" w6; : > "$RUNS"
ALWAYS="n=\$(date +%s)\$\$; echo run >> '$RUNS'; ( cd '$OTHER' && git pull -q --no-rebase origin main && echo \$n > \$n && git add \$n && git commit -q -m \$n && git push -q origin main )"
before_ff=$(git -C "$R" rev-parse HEAD)
out=$(HI_WT_LAND_TRIES=2 bash "$WT" land "$P" --test "$ALWAYS" 2>&1); rc=$?
assert_status   "always moving: exit 1" 1 "$rc"
assert_contains "always moving: gives up" "$out" "gave up after 2 tries"
assert_eq       "always moving: the suite ran twice" 2 "$(runs)"
assert_eq       "always moving: main checkout not moved" "$before_ff" "$(git -C "$R" rev-parse HEAD)"

# --- the trunk is changed only through pull requests (highness#247) ----------------------------
git -C "$R" fetch -q origin; git -C "$R" merge -q --ff-only origin/main
P=$(mk AB-7); work "$P" w7; : > "$RUNS"; before=$(origin_main)
export HIGHNESS_CONFIG="$SANDBOX/user.json"
echo '{"land":{"via":"pr"}}' > "$HIGHNESS_CONFIG"
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_status   "land.via pr: exit 3" 3 "$rc"
assert_contains "land.via pr: points at the PR flow" "$out" "push -u origin task/AB-7"
assert_eq       "land.via pr: the suite did not run" 0 "$(runs)"
echo '{"land":{"via":"email"}}' > "$HIGHNESS_CONFIG"
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_status   "land.via of another value: exit 2" 2 "$rc"
assert_eq       "land.via of another value: nothing pushed" "$before" "$(origin_main)"
unset HIGHNESS_CONFIG
# no key set, and the server refuses the push: said in words, with the way back, which works
printf '#!/bin/sh\necho "main is protected" >&2\nexit 1\n' > "$UP/hooks/pre-receive"; chmod +x "$UP/hooks/pre-receive"
was=$(git -C "$R" rev-parse HEAD)
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_status   "push refused by the server: exit 1" 1 "$rc"
assert_contains "push refused by the server: says what the server said" "$out" "main is protected"
assert_contains "push refused by the server: names the key" "$out" "set land.via to pr"
assert_eq       "push refused by the server: the suite ran once" 1 "$(runs)"
back=$(printf '%s\n' "$out" | sed -n 's/.*put it back with: //p'); eval "$back"
assert_eq       "push refused by the server: the named command puts main back" "$was" "$(git -C "$R" rev-parse HEAD)"
rm "$UP/hooks/pre-receive"

# --- a settings file that cannot be read may hold the ban: nothing lands -----------------------
P=$(mk AB-8); work "$P" w8; mkdir -p "$P/.claude"; before=$(origin_main); : > "$RUNS"
for bad in '{"land":{"via":"pr",}}' '<<<<<<< HEAD' '[]' '{"land":"pr"}' ''; do
  printf '%s' "$bad" > "$P/.claude/highness.json"; (cd "$P" && git add -f .claude/highness.json && git commit -q -m "cfg $bad")
  out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
  assert_eq       "settings [$bad]: exit 3, no test run, nothing pushed" "3 0 $before" "$rc $(runs) $(origin_main)"
  assert_contains "settings [$bad]: names the file" "$out" "$P/.claude/highness.json cannot be read"
done
(cd "$P" && git rm -q .claude/highness.json && git commit -q -m nocfg)
export HIGHNESS_CONFIG="$SANDBOX/user.json"; echo '{"land":' > "$HIGHNESS_CONFIG"
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_eq       "the person's own file: the same" "3 $before" "$rc $(origin_main)"
assert_contains "the person's own file: named" "$out" "$HIGHNESS_CONFIG cannot be read"; unset HIGHNESS_CONFIG
# an umbrella's, whose clones it can no longer tell
mkdir -p "$SANDBOX/.claude"; echo app > "$SANDBOX/repos.txt"; echo '{"umbrella":{"dir":"x"},"land":{"via":"pr"},}' > "$SANDBOX/.claude/highness.json"
out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_eq       "an umbrella's file: the same" "3 $before" "$rc $(origin_main)"
rm -r "$SANDBOX/.claude" "$SANDBOX/repos.txt"
# the ban comes with the trunk merged in
P=$(mk AB-11); work "$P" w11
(cd "$OTHER" && git pull -q --no-rebase origin main && mkdir -p .claude && echo '{"land":{"via":"pr"}}' > .claude/highness.json && git add -f .claude && git commit -q -m ban && git push -q origin main)
before=$(origin_main); out=$(bash "$WT" land "$P" --test "$TEST_OK" 2>&1); rc=$?
assert_eq       "the trunk itself brings the ban: nothing pushed" "3 $before" "$rc $(origin_main)"
(cd "$OTHER" && git rm -q -r .claude && git commit -q -m unban && git push -q origin main)

# --- what is pushed is what was tested ------------------------------------------------------------
git -C "$R" fetch -q origin; git -C "$R" merge -q --ff-only origin/main
P=$(mk AB-9); work "$P" w9; : > "$RUNS"
ONCE="echo run >> '$RUNS'; [ \$(wc -l < '$RUNS') -gt 1 ] || { echo l > late && git add late && git commit -q -m late; }"
out=$(bash "$WT" land "$P" --test "$ONCE" 2>&1); rc=$?
assert_eq       "a commit made during the tests: tested before it lands" "0 2" "$rc $(runs)"
assert_contains "a commit made during the tests: said" "$out" "task/AB-9 moved during the tests"
assert_eq       "a commit made during the tests: landed then" "$(git -C "$P" rev-parse HEAD)" "$(origin_main)"
before=$(origin_main); : > "$RUNS"; work "$P" w9b
out=$(HI_WT_LAND_TRIES=2 bash "$WT" land "$P" --test "echo run >> '$RUNS'; git commit -q --allow-empty -m again" 2>&1); rc=$?
assert_eq       "tests that commit each time: given up, nothing pushed" "1 2 $before" "$rc $(runs) $(origin_main)"
assert_contains "tests that commit each time: says what moved" "$out" "task/AB-9 kept moving"
out=$(bash "$WT" land "$P" --test "git commit -q --allow-empty -m more; echo half >> w9" 2>&1); rc=$?
assert_eq       "a commit and an edit during the tests: refused" "3 $before" "$rc $(origin_main)"; git -C "$P" checkout -q -- w9
out=$(bash "$WT" land "$P" --test "git switch -q -c elsewhere" 2>&1); rc=$?
assert_eq       "the workspace left its branch during the tests: nothing pushed" "1 $before" "$rc $(origin_main)"
git -C "$P" switch -q task/AB-9
out=$(bash "$WT" land "$P" --test "echo half >> w9" 2>&1); rc=$?
assert_eq       "an edit during the tests, no commit: refused, the file named" "3 $before w9" "$rc $(origin_main) $(printf '%s' "$out" | sed -n 's/.*undo: \(w9\).*/\1/p')"
git -C "$P" checkout -q -- w9; echo n > "$P/forgotten"
out=$(bash "$WT" land "$P" --test 'test -e forgotten' 2>&1); rc=$?
assert_contains "a file nobody added: said aloud" "$out" "do not land: forgotten"
# commits of the main checkout itself are nobody's tested work
P=$(mk AB-10); git -C "$R" commit -q --allow-empty -m 'local only'; before=$(origin_main)
bash "$WT" land "$P" --test true >/dev/null 2>&1
assert_eq       "the main checkout's own commit is not pushed along" "$before" "$(origin_main)"
git -C "$R" reset -q --keep origin/main

# --- a review workspace and the main checkout are refused ------------------------------------
SHA=$(git -C "$R" rev-parse HEAD)
RV=$(bash "$WT" create --kind review --key 7 --name 'review #7 · x' --detach "$SHA" 2>/dev/null | cut -f1)
out=$(bash "$WT" land "$RV" --test true 2>&1); rc=$?
assert_status   "review workspace: exit 3" 3 "$rc"
assert_contains "review workspace: says why" "$out" "review workspace"
out=$(bash "$WT" land "$R" --test true 2>&1); rc=$?
assert_status   "main checkout as the target: exit 3" 3 "$rc"

assert_summary
