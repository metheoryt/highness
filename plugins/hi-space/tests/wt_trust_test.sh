#!/usr/bin/env bash
# lib/wt.sh trust — before a worker starts in a new workspace Orca creates (no _pretrust there),
# is the repo's main checkout trusted in the worker's Claude config? Untrusted is the person's
# call: nothing is written without --grant. The person's own answer in another config is copied.
# (highness#197)
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
col() { printf '%s\n' "$1" | cut -f"$2"; }

mk_repo; cd "$R"
RP=$(cd "$R" && pwd -P)
row=$(bash "$WT" create --kind work --key other --name other --base main --branch work/other 2>/dev/null)
O=$(cd "$(col "$row" 1)" && pwd -P)
D="$SANDBOX/acct"; mkdir -p "$D"; F="$D/.claude.json"
cfg() { local f=$1; shift
  jq -n --args '{numStartups: 3, projects: ($ARGS.positional | map({key: ., value: {hasTrustDialogAccepted: true, allowedTools: ["x"]}}) | from_entries)}' "$@" > "$f"
  chmod 600 "$f"; }
trusted() { jq -r --arg k "$2" '.projects[$k].hasTrustDialogAccepted // false' "$1"; }
# run from elsewhere: --repo names the repo, as crew.sh calls it
tr_() { (cd "$SANDBOX" && bash "$WT" --repo "$R" trust --config-dir "$D" "$@" 2>"$SANDBOX/err"); }

# --- the main checkout is trusted: exit 0, nothing written
cfg "$F" "$RP"; before=$(cat "$F")
out=$(tr_); rc=$?
assert_eq "trusted: exit 0" 0 "$rc"
assert_eq "trusted: the row" "$(printf 'trusted\t%s\t%s' "$RP" "$F")" "$out"
assert_eq "trusted: nothing written" "$before" "$(cat "$F")"

# --- nothing of the repo is trusted: exit 1, nothing written, the person's call said
cfg "$F" /elsewhere; before=$(cat "$F")
out=$(tr_); rc=$?
assert_eq "untrusted: exit 1" 1 "$rc"
assert_eq "untrusted: the row" "$(printf 'untrusted\t%s\t%s' "$RP" "$F")" "$out"
assert_eq "untrusted: nothing written" "$before" "$(cat "$F")"
assert_contains "untrusted: says it is the person's decision" "$(cat "$SANDBOX/err")" "the person's decision"
assert_not_contains "untrusted: no sibling note" "$(cat "$SANDBOX/err")" "covered only through"

# --- only a sibling workspace is trusted: a new workspace is not covered by it, so still asks
cfg "$F" "$O"; before=$(cat "$F")
out=$(tr_); rc=$?
assert_eq "sibling only: exit 1" 1 "$rc"
assert_eq "sibling only: nothing written" "$before" "$(cat "$F")"
assert_contains "sibling only: says why it does not count" "$(cat "$SANDBOX/err")" "covered only through the main checkout"

# --- a trusted parent folder is not the repo's trust (Claude Code stops at the git root)
cfg "$F" "$(dirname "$RP")"
tr_ >/dev/null; assert_eq "parent dir: exit 1" 1 "$?"

# --- --grant: the person said yes — the main checkout key, other keys and the mode kept
cfg "$F" /elsewhere
out=$(tr_ --grant); rc=$?
assert_eq "grant: exit 0" 0 "$rc"
assert_eq "grant: the row" "$(printf 'granted\t%s\t%s' "$RP" "$F")" "$out"
assert_eq "grant: main checkout trusted" true "$(trusted "$F" "$RP")"
assert_eq "grant: Claude Code's entry shape" '[]' "$(jq -c --arg k "$RP" '.projects[$k].mcpContextUris' "$F")"
assert_eq "grant: other projects kept" '["x"]' "$(jq -c '.projects["/elsewhere"].allowedTools' "$F")"
assert_eq "grant: other keys kept" 3 "$(jq -r .numStartups "$F")"
assert_eq "grant: mode kept" 600 "$(stat -c %a "$F" 2>/dev/null || stat -f %Lp "$F")"
assert_eq "grant: no lock left" no "$([ -e "$F.lock" ] && echo yes || echo no)"
assert_eq "grant: then trusted" trusted "$(tr_ | cut -f1)"
# an existing entry keeps its fields
jq --arg k "$RP" '.projects[$k] = {allowedTools: ["y"], hasTrustDialogAccepted: false}' "$F" > "$F.t" && mv "$F.t" "$F"
tr_ --grant >/dev/null
assert_eq "grant: existing entry kept" '["y"] true' "$(jq -r --arg k "$RP" '.projects[$k] | "\(.allowedTools | tojson) \(.hasTrustDialogAccepted)"' "$F")"

# --- the person trusted the main checkout under another Claude config (an Orca profile): the
# same answer is copied without asking
cfg "$F" /elsewhere
OPF="$HOME/.config/orca/claude-profiles/p1/home"; mkdir -p "$OPF"; cfg "$OPF/.claude.json" "$RP"
out=$(tr_); rc=$?
assert_eq "copied: exit 0" 0 "$rc"
assert_eq "copied: the row" copied "$(col "$out" 1)"
assert_eq "copied: trusted in the worker's config" true "$(trusted "$F" "$RP")"
assert_contains "copied: says from where" "$(cat "$SANDBOX/err")" "as it already is in $OPF/.claude.json"
# only a sibling trusted there: not the main checkout's answer, nothing copied
cfg "$F" /elsewhere; cfg "$OPF/.claude.json" "$O"
tr_ >/dev/null; assert_eq "sibling elsewhere: exit 1" 1 "$?"
assert_eq "sibling elsewhere: not copied" false "$(trusted "$F" "$RP")"
rm -rf "$HOME/.config/orca"

# --- a held lock is never broken: the grant fails, prints nothing
cfg "$F" /elsewhere; mkdir "$F.lock"
out=$(HI_TRUST_TRIES=1 tr_ --grant); rc=$?
assert_eq "lock held: exit 1" 1 "$rc"
assert_eq "lock held: no row" "" "$out"
assert_eq "lock held: not written" false "$(trusted "$F" "$RP")"
assert_contains "lock held: said" "$(cat "$SANDBOX/err")" ".lock is held"
rmdir "$F.lock"

# --- no config file at all: exit 1, no row, nothing created
D2="$SANDBOX/empty"; mkdir -p "$D2"
out=$(cd "$SANDBOX" && bash "$WT" --repo "$R" trust --config-dir "$D2" --grant 2>"$SANDBOX/err"); rc=$?
assert_eq "no config: exit 1" 1 "$rc"
assert_eq "no config: no row" "" "$out"
assert_eq "no config: nothing created" no "$([ -e "$D2/.claude.json" ] && echo yes || echo no)"

# --- no --config-dir value: Claude Code's default, ~/.claude.json
cfg "$HOME/.claude.json" "$RP"
assert_eq "default config: ~/.claude.json" "$(printf 'trusted\t%s\t%s' "$RP" "$HOME/.claude.json")" \
  "$(cd "$SANDBOX" && bash "$WT" --repo "$R" trust --config-dir '' 2>/dev/null)"

# --- --here: this directory's own trust, carried to another account's config (highness#324)
OLD="$SANDBOX/old"; mkdir -p "$OLD" "$O/sub"
here() { local d=$1; shift; (cd "$SANDBOX" && bash "$WT" --repo "$d" trust --here --config-dir "$D" "$@" 2>"$SANDBOX/err"); }
rm -f "$HOME/.claude.json"
cfg "$OLD/.claude.json" "$O"; cfg "$F" /elsewhere
out=$(here "$O" --from "$OLD"); rc=$?
assert_eq "here: exit 0" 0 "$rc"
assert_eq "here: the row names the key copied" "$(printf 'copied\t%s\t%s' "$O" "$F")" "$out"
assert_eq "here: the workspace is trusted" true "$(trusted "$F" "$O")"
assert_eq "here: the main checkout is not" false "$(trusted "$F" "$RP")"
assert_eq "here: again, nothing to copy" trusted "$(here "$O" --from "$OLD" | cut -f1)"
cfg "$F" /elsewhere
assert_eq "here: in a folder of the work tree, through the tree" "$O" "$(here "$O/sub" --from "$OLD" | cut -f2)"
cfg "$F" /elsewhere; before=$(cat "$F")
out=$(here "$R" --from "$OLD"); rc=$?
assert_eq "here: only a sibling is trusted: exit 1" 1 "$rc"
assert_eq "here: only a sibling is trusted: untrusted" untrusted "$(col "$out" 1)"
assert_eq "here: only a sibling is trusted: nothing written" "$before" "$(cat "$F")"
out=$(here "$O" --grant); rc=$?
assert_eq "here: --grant is refused" 2 "$rc"
assert_eq "here: --grant wrote nothing" "$before" "$(cat "$F")"
mkdir "$F.lock"
HI_TRUST_TRIES=1 here "$O" --from "$OLD" >/dev/null; rc=$?
rmdir "$F.lock"
assert_eq "here: a held lock: exit 1" 1 "$rc"
assert_eq "here: a held lock: nothing written" "$before" "$(cat "$F")"

# --- --here carries the person's answer to "Allow external CLAUDE.md file imports?" too, by
# dispatch's rules: on the main checkout's key, only an answer somebody gave (highness#353)
# imp <file> <approved> <shown>: that answer, beside what the file already holds
imp() { jq --arg m "$RP" --argjson a "$2" --argjson s "$3" \
  '.projects[$m] = ((.projects[$m] // {}) + {hasClaudeMdExternalIncludesApproved: $a, hasClaudeMdExternalIncludesWarningShown: $s})' \
  "$1" > "$1.t" && mv "$1.t" "$1"; }
ans() { jq -c --arg m "$RP" '.projects[$m] // {} | [.hasClaudeMdExternalIncludesApproved, .hasClaudeMdExternalIncludesWarningShown]' "$F"; }
OF="$OLD/.claude.json"
cfg "$OF" "$O"; imp "$OF" true true; cfg "$F" /elsewhere
out=$(here "$O" --from "$OLD"); rc=$?
assert_eq "here imports: the row and exit are trust's" "0 $(printf 'copied\t%s\t%s' "$O" "$F")" "$rc $out"
assert_eq "here imports: a yes is copied" '[true,true]' "$(ans)"
assert_eq "here imports: the main checkout's trust is not made" false "$(trusted "$F" "$RP")"
cfg "$F" "$O"; here "$O" --from "$OLD" >/dev/null
assert_eq "here imports: copied when the folder was trusted already" '[true,true]' "$(ans)"
cfg "$OF" /x; imp "$OF" false true; cfg "$F" /elsewhere
out=$(here "$O" --from "$OLD"); rc=$?
assert_eq "here imports: untrusted stays untrusted, exit 1" "1 untrusted" "$rc $(col "$out" 1)"
assert_eq "here imports: a no is copied" '[false,true]' "$(ans)"
cfg "$OF" "$O"; imp "$OF" false false; cfg "$F" /elsewhere; here "$O" --from "$OLD" >/dev/null
assert_eq "here imports: nobody was asked, nothing copied" '[null,null]' "$(ans)"
imp "$OF" true true; cfg "$F" "$O"; imp "$F" false true; here "$O" --from "$OLD" >/dev/null
assert_eq "here imports: the answer already there is kept" '[false,true]' "$(ans)"
OPF="$HOME/.config/orca/claude-profiles/p3/home"; mkdir -p "$OPF"; cfg "$OPF/.claude.json"; imp "$OPF/.claude.json" false true
cfg "$F" "$O"; here "$O" --from "$OLD" >/dev/null
assert_eq "here imports: the configs disagree, nothing copied" '[null,null]' "$(ans)"
assert_contains "here imports: disagreement said" "$(cat "$SANDBOX/err")" "disagree on external CLAUDE.md imports"
rm -rf "$HOME/.config/orca"
# a review tree holds someone else's branch: only a no
RV=$(cd "$(col "$(bash "$WT" create --kind review --key 9 --name 'review 9' --detach "$(git -C "$R" rev-parse HEAD)" 2>/dev/null)" 1)" && pwd -P)
cfg "$F" /elsewhere; here "$RV" --from "$OLD" >/dev/null
assert_eq "here imports review: a yes is not copied" '[null,null]' "$(ans)"
assert_contains "here imports review: said" "$(cat "$SANDBOX/err")" "not copied for a review tree"
imp "$OF" false true; here "$RV" --from "$OLD" >/dev/null
assert_eq "here imports review: a no is copied" '[false,true]' "$(ans)"
# outside git there is no main checkout to keep it on: nothing copied, the trust still is
mkdir -p "$SANDBOX/plain"; PL=$(cd "$SANDBOX/plain" && pwd -P); cfg "$OF" "$PL"; imp "$OF" true true; cfg "$F" /elsewhere
assert_eq "here imports: outside git, the trust is copied" copied "$(here "$PL" --from "$OLD" | cut -f1)"
assert_eq "here imports: outside git, no answer is written" '["/elsewhere","'"$PL"'"]' "$(jq -c '.projects | keys | sort' "$F")"

assert_summary
