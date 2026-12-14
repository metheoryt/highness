#!/usr/bin/env bash
# lib/wt.sh on Git Bash (highness#326): `pwd -P` says /c/Users/…, Orca and git say C:/Users/….
# Linux has no such pair, so it is built: "$SANDBOX/C:" is a symlink to the sandbox, Orca lists
# every path through it, and a cygpath stub turns a resolved sandbox path into that spelling, as
# `cygpath -m` turns /c/… into C:/…. Before the fix, create from the main checkout refused:
# "Orca does not list the parent".
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
col() { printf '%s\n' "$1" | cut -f"$2"; }

mk_repo; cd "$R"; orca_on
W="$SANDBOX/C:"; ln -s "$SANDBOX" "$W"
export FX_ORCA_FROM="$SANDBOX" FX_ORCA_TO="$W"
cat > "$SHIM/cygpath" <<SH
#!/usr/bin/env bash
[ "\$1" = -m ] || exit 1
case "\$2" in $(printf '%q' "$SANDBOX")/*) printf '%s\n' $(printf '%q' "$W")/"\${2#$(printf '%q' "$SANDBOX")/}" ;; *) printf '%s\n' "\$2" ;; esac
SH
chmod +x "$SHIM/cygpath"

out=$(bash "$WT" create --kind ticket --key AB-326 --name 'AB-326 · git bash' \
        --base main --branch task/AB-326 2>"$SANDBOX/err"); rc=$?
assert_status "git bash: create from the main checkout, exit 0" 0 "$rc"
assert_not_contains "git bash: the parent is found in Orca's list" "$(cat "$SANDBOX/err")" "does not list the parent"
assert_contains "git bash: parent passed as the main checkout's Orca id" "$(logged)" "--parent-worktree id:R::"
assert_eq "git bash: the parent is in Orca's spelling" "$W/app" "$(col "$out" 8)"
assert_eq "git bash: the record names the workspace in Orca's spelling" "$W/orca-ws/AB-326-git-bash" \
  "$(bash "$WT" rec get --ticket AB-326 workspace 2>/dev/null)"
assert_eq "git bash: the row is the record's" 'AB-326 · git bash' "$(col "$out" 7)"

# --parent spelled either way finds the same workspace
P=$(col "$out" 1)
for spell in "$P" "$SANDBOX/${P#"$W"/}"; do
  reset_log
  out2=$(bash "$WT" create --kind work --key "child-${#spell}" --name "child ${#spell}" --base main \
          --branch "work/child-${#spell}" --parent "$spell" 2>"$SANDBOX/err"); rc=$?
  assert_status "git bash: --parent $spell, exit 0" 0 "$rc"
  assert_contains "git bash: --parent $spell, lineage to its Orca id" "$(logged)" "--parent-worktree id:R::"
done

# find --path in the shell's own spelling finds the Orca row
row=$(bash "$WT" find --path "$SANDBOX/${P#"$W"/}" 2>/dev/null); rc=$?
assert_status "git bash: find --path in the shell's spelling, exit 0" 0 "$rc"
assert_eq "git bash: and the row is an Orca one" orca "$(col "$row" 10)"

# board - names the workspace in the shell's spelling
reset_log
printf '%s\tqa\n' "$SANDBOX/${P#"$W"/}" | bash "$WT" board - >/dev/null 2>"$SANDBOX/err"; rc=$?
assert_status "git bash: board - in the shell's spelling, exit 0" 0 "$rc"
assert_contains "git bash: board - moved it in Orca" "$(logged)" "--workspace-status"

# a record written before the fix, in the shell's spelling, still meets its row
bash "$WT" rec set --ticket AB-326 workspace "$SANDBOX/${P#"$W"/}" >/dev/null
assert_eq "git bash: an old record's name still shows" 'AB-326 · git bash' "$(col "$(bash "$WT" find --ticket AB-326)" 7)"

# remove, from a row in Orca's spelling
reset_log
FX_RM_PATH="$SANDBOX/${P#"$W"/}" bash "$WT" remove "$P" >/dev/null 2>"$SANDBOX/err"; rc=$?
assert_status "git bash: remove, exit 0" 0 "$rc"
assert_eq "git bash: and the tree is gone" gone "$([ -d "$P" ] && echo there || echo gone)"

assert_summary
