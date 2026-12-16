#!/usr/bin/env bash
# lib/wt.sh acts on the workspace's own repo and reads the PR from its own forge (highness#363): an
# umbrella on GitHub with a child clone on Forgejo. The PR's url comes from the ticket's facts in a
# real register; the forge is a fake curl.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
LIB="$HERE/../lib"
col() { printf '%s\n' "$1" | cut -f"$2"; }
row() { (cd "$1" && bash "$WT" list --state 2>/dev/null) | awk -F'\t' -v p="$2" '$1 == p'; }
yes_dir() { [ -d "$1" ] && echo yes || echo no; }

# Fake curl: GET …/pulls/<n> → $FX/fj/<n>.json, …/pulls?head=<b> → $FX/fj/list.json, 404 without
# the file, no network at all while $FX/fj.down exists.
cat > "$STUB/curl" <<'SH'
#!/usr/bin/env bash
cat > /dev/null
[ ! -f "$FX/fj.down" ] || exit 7
url=''
for a; do case "$a" in https://*) url=$a ;; esac; done
printf 'curl %s\n' "$url" >> "$WT_TEST_LOG"
case "$url" in
  */pulls/*) f="$FX/fj/${url##*/}.json" ;;
  */pulls) f="$FX/fj/list.json" ;;
  *) f="$FX/fj/repo.json" ;;
esac
if [ -f "$f" ]; then cat "$f"; printf '\n200'; else printf '{}\n404'; fi
SH
chmod +x "$STUB/curl"; mkdir -p "$FX/fj"; echo '{"full_name":"team/api"}' > "$FX/fj/repo.json"
export FJ_TOKEN=t HIGHNESS_CONFIG="$SANDBOX/user.json"
echo '{"forges":{"git.example.com":{"kind":"forgejo","token_env":"FJ_TOKEN"}}}' > "$HIGHNESS_CONFIG"
# fj <n> <open|closed> <merged> <branch> <head sha>: that PR of team/api, also the only one listed
fj() {
  jq -cn --argjson n "$1" --arg s "$2" --argjson m "$3" --arg b "$4" --arg h "$5" '{number: $n, state: $s, merged: $m,
    html_url: "https://git.example.com/team/api/pulls/\($n)", draft: false, title: "t", base: {ref: "main", repo: {full_name: "team/api"}},
    head: {ref: $b, sha: $h, label: $b, repo: {full_name: "team/api"}}}' > "$FX/fj/$1.json"
  jq -cs . "$FX/fj/$1.json" > "$FX/fj/list.json"
}
PRS=https://git.example.com/team/api/pulls
# facts <KEY> <workspace> [<pr>]: the ticket's entry, as hi-crew records it
facts() {
  bash "$LIB/register.sh" add "$1" "$(jq -cn --arg k "$1" --arg w "$2" --arg p "${3:-}" --arg r "$U" \
    '{kind: "small-item", parent: "inbox", due: "1d", key: $k, workspace: $w, root: $r} + (if $p != "" then {pr: $p} else {} end)')" >/dev/null
}

# The umbrella U (github.com/acme/umb) lists one clone, api (git.example.com/team/api).
clone() { # <dir> <origin url> <bare>
  git init -q --bare "$3"; git init -q -b main "$1"
  git -C "$1" add -A; git -C "$1" commit -q --allow-empty -m base
  git -C "$1" remote add origin "$2"; git -C "$1" push -q origin main; git -C "$1" remote set-head origin main >/dev/null
}
U="$SANDBOX/umb"; A="$U/api"; mkdir -p "$U/.claude"
printf 'api git@git.example.com:team/api.git\n' > "$U/repos.txt"
printf 'api/\n' > "$U/.gitignore"
printf '{"land":{"test":"echo umbrella >> \\"%s\\""}}\n' "$SANDBOX/ran" > "$U/.claude/highness.json"
clone "$U" git@github.com:acme/umb.git "$FX_FORGE/acme/umb.git"
clone "$A" git@git.example.com:team/api.git "$FX_FORGE/team/api.git"
export FX_REPO="$A"
cd "$U"
mk() { bash "$WT" --repo "$A" create --kind ticket --key "$1" --name "$1 · t" --base main --branch "task/$1" 2>/dev/null | cut -f1; }
mku() { bash "$WT" create --umbrella --kind ticket --key "$1" --name "$1 · u" --base main --branch "task/$1" 2>/dev/null | cut -f1; }
work() { (cd "$1" && echo "$2" > "$2" && git add "$2" && git commit -q -m "$2"); }

# --- a clone's own PR on Forgejo, found by the branch -----------------------------------------
P=$(mk AB-1); work "$P" one; H=$(git -C "$P" rev-parse HEAD)
fj 1 open false task/AB-1 "$H"
assert_eq "forgejo, by branch: open" 'open#1 pr-open' "$(s=$(row "$A" "$P"); echo "$(col "$s" 14) $(col "$s" 18)")"
fj 1 closed true task/AB-1 "$H"
s=$(row "$A" "$P")
assert_eq "forgejo, by branch: merged" 'merged#1' "$(col "$s" 14)"
assert_eq "forgejo, by branch: safe" yes "$(col "$s" 17)"
touch "$FX/fj.down"; s=$(row "$A" "$P")
assert_eq "forge down: unknown, not safe" 'unknown no' "$(col "$s" 14) $(col "$s" 17)"
rm "$FX/fj.down"; cp "$HIGHNESS_CONFIG" "$SANDBOX/keep.json"; echo '{}' > "$HIGHNESS_CONFIG"; s=$(row "$A" "$P")
assert_eq "a host no one configured: unknown, not safe" 'unknown no' "$(col "$s" 14) $(col "$s" 17)"
out=$(bash "$WT" remove-if-safe "$P" 2>/dev/null)
assert_contains "a host no one configured: says where to add it" "$out" '`forges`'
cp "$SANDBOX/keep.json" "$HIGHNESS_CONFIG"

# --- remove-if-safe by absolute path, from the umbrella root: the clone owns it -----------------
bash "$WT" remove-if-safe "$P" 2>"$SANDBOX/err"; rc=$?
assert_status "remove-if-safe from the umbrella root: exit 0" 0 "$rc"
assert_eq "remove-if-safe from the umbrella root: gone" no "$(yes_dir "$P")"
assert_eq "remove-if-safe from the umbrella root: merged branch deleted" "" "$(git -C "$A" branch --list task/AB-1)"
P=$(mk AB-2)
(cd "$SANDBOX" && bash "$WT" remove "$P" 2>/dev/null)
assert_eq "remove from outside any repo: gone" no "$(yes_dir "$P")"
P=$(mk AB-3); bash "$WT" remove "$A" >/dev/null 2>&1
assert_status "remove of a clone's main checkout is still refused" 2 "$?"
(cd "$P" && bash "$WT" remove "$P" >/dev/null 2>&1)
assert_status "remove of the caller's own workspace is still refused" 2 "$?"
assert_eq "refused: both still there" "yes yes" "$(yes_dir "$A") $(yes_dir "$P")"

# --- the PR in another repo than the workspace: the facts' url -----------------------------------
W=$(mku AB-10); facts AB-10 "R::$W" "$PRS/10"
fj 10 open false feat/x aaaa; s=$(row "$U" "$W")
assert_eq "facts' PR elsewhere, open: not safe" 'open#10 pr-open' "$(col "$s" 14) $(col "$s" 18)"
assert_not_contains "facts' PR: the branch is not asked" "$(logged)" "gh pr list -R github.com/acme/umb --head task/AB-10"
touch "$FX/fj.down"
assert_eq "facts' PR elsewhere, unreadable: unknown" 'unknown pr-unknown' "$(s=$(row "$U" "$W"); echo "$(col "$s" 14) $(col "$s" 18)")"
# the umbrella's trunk moved and the tree follows it: that says nothing of the PR elsewhere
echo t > t && git add t && git commit -qm t && git push -q origin main; git -C "$W" merge -q --ff-only main
assert_eq "unreadable elsewhere, HEAD in this trunk: still unknown" 'unknown no' "$(s=$(row "$U" "$W"); echo "$(col "$s" 14) $(col "$s" 17)")"
rm "$FX/fj.down"
fj 10 closed true feat/x aaaa
assert_eq "facts' PR elsewhere, merged: safe" 'merged#10 yes' "$(s=$(row "$U" "$W"); echo "$(col "$s" 14) $(col "$s" 17)")"
# the PR's clone made inside the workspace, where the umbrella ignores it: git status here never
# shows it, and its work would go with the tree
git clone -q "$FX_FORGE/team/api.git" "$W/api" 2>/dev/null
assert_eq "merged elsewhere, a clean nested clone: safe" yes "$(col "$(row "$U" "$W")" 17)"
work "$W/api" inner
out=$(bash "$WT" remove-if-safe "$W" 2>/dev/null); rc=$?
assert_status "merged elsewhere, an unpushed commit in a nested clone: refused" 3 "$rc"
assert_contains "merged elsewhere, an unpushed commit in a nested clone: names it" "$out" "unsafe	nested	$W/api"
git -C "$W/api" reset -q --hard origin/main; echo x > "$W/api/new"
assert_eq "merged elsewhere, a dirty nested clone: not safe" nested "$(col "$(row "$U" "$W")" 18)"
rm -rf "$W/api"
echo x > "$W/new"
assert_eq "merged elsewhere, dirty: not safe" dirty "$(col "$(row "$U" "$W")" 18)"
rm "$W/new"; work "$W" own
assert_contains "merged elsewhere, a commit of its own: not safe" "$(col "$(row "$U" "$W")" 18)" unpushed
git -C "$W" push -q origin HEAD
assert_eq "merged elsewhere, its own commit pushed but not landed: not safe" pr-stale "$(col "$(row "$U" "$W")" 18)"
git -C "$W" reset -q --hard HEAD~1
# closed facts (the log's copy) still say it: the pulse releases a workspace after the close too
bash "$LIB/register.sh" finish AB-10 '{"crew":"closed","state":"closed"}'
assert_eq "facts closed, merged elsewhere: safe" 'merged#10 yes' "$(s=$(row "$U" "$W"); echo "$(col "$s" 14) $(col "$s" 17)")"
bash "$WT" remove-if-safe "$W" 2>/dev/null
assert_eq "facts closed, merged elsewhere: removed" no "$(yes_dir "$W")"
# a fresh tree at the same path, made after the close: that PR is not its own
sleep 1.1
W2=$(mku AB-10)
assert_eq "same path again: setup" "$W" "$W2"
s=$(row "$U" "$W2")
assert_eq "a fresh tree on a reused path: the old PR is not its own" 'none no-pr' "$(col "$s" 14) $(col "$s" 18)"
# a new round's facts with no PR yet speak for the path, not the closed ones
facts AB-10b "$W2"
assert_eq "open facts with no PR: the branch is asked" none "$(col "$(row "$U" "$W2")" 14)"
bash "$WT" remove "$W2" >/dev/null 2>&1

# --- land: the clone's own command, never the umbrella's ----------------------------------------
P=$(mk AB-20); work "$P" two; before=$(git -C "$FX_FORGE/team/api.git" rev-parse main)
out=$(cd "$P" && bash "$WT" land 2>&1); rc=$?
assert_status "land, the clone has no command: exit 3" 3 "$rc"
assert_contains "land, the clone has no command: says so" "$out" "no test command"
assert_eq "land: the umbrella's command did not run" no "$([ -f "$SANDBOX/ran" ] && echo yes || echo no)"
assert_eq "land: nothing pushed" "$before" "$(git -C "$FX_FORGE/team/api.git" rev-parse main)"
jq --arg c "echo person >> \"$SANDBOX/ran\"" '. + {land: {test: $c}}' "$SANDBOX/keep.json" > "$HIGHNESS_CONFIG"
out=$(bash "$WT" land "$P" 2>/dev/null); rc=$?
assert_status "land by path from the umbrella, the person's command: exit 0" 0 "$rc"
assert_eq "land: the person's command ran" person "$(cat "$SANDBOX/ran" 2>/dev/null)"
assert_eq "land: on the clone's trunk" "$(git -C "$P" rev-parse HEAD)" "$(git -C "$FX_FORGE/team/api.git" rev-parse main)"
P=$(mk AB-21); mkdir -p "$P/.claude"; printf '{"land":{"test":"echo clone >> \\"%s\\""}}\n' "$SANDBOX/ran" > "$P/.claude/highness.json"
(cd "$P" && git add .claude && git commit -qm cfg); rm -f "$SANDBOX/ran"
out=$(cd "$P" && bash "$WT" --repo "$A" land 2>&1); rc=$?
assert_status "--repo <main checkout> land from inside the workspace: exit 0" 0 "$rc"
assert_eq "land: the clone's own command ran" clone "$(cat "$SANDBOX/ran" 2>/dev/null)"
P=$(mk AB-22); work "$P" three; rm -f "$SANDBOX/ran"
bash "$WT" --repo "$A" land "$P" >/dev/null 2>&1
assert_status "--repo <main checkout> land <workspace>: exit 0" 0 "$?"
out=$(bash "$WT" --repo "$A" land 2>&1); rc=$?
assert_status "--repo <main checkout> land from elsewhere: exit 3" 3 "$rc"
W=$(mku AB-23); work "$W" four; rm -f "$SANDBOX/ran"
(cd "$W" && bash "$WT" land >/dev/null 2>&1)
assert_status "land of the umbrella's own workspace: exit 0" 0 "$?"
assert_eq "land: the umbrella's command ran for it" umbrella "$(cat "$SANDBOX/ran" 2>/dev/null)"

# --- land.via: pr from the umbrella's file covers its clones ---------------------------------------
P=$(mk AB-24); git -C "$P" rm -q -r .claude; git -C "$P" commit -qm 'no file of its own'; rm -f "$SANDBOX/ran"
printf '{"land":{"via":"pr"}}\n' > "$U/.claude/highness.json"
out=$(bash "$WT" land "$P" --test "touch \"$SANDBOX/ran\"" 2>&1); rc=$?
assert_status "land.via pr in the umbrella's file: exit 3" 3 "$rc"
assert_contains "land.via pr: points at the pull request" "$out" "open a pull request"
assert_eq "land.via pr: nothing ran" no "$([ -f "$SANDBOX/ran" ] && echo yes || echo no)"

assert_summary
