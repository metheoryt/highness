#!/usr/bin/env bash
# A GitHub Enterprise host the person named in `forges` (highness#613): the tickets of its repos are found with no
# checkout left, and with no gh on the machine the watch says that it cannot read the pull request.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got [$2] want [$3]"; fail=1; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" ORCA_CLI_COMMAND="$T/no-orca"
unset ORCA_TERMINAL_HANDLE
echo '{"forges":{"ghe.example":{"kind":"github"}}}' >"$HIGHNESS_CONFIG"
mkdir -p "$T/root"; git -C "$T/root" init -q
PR=https://ghe.example/team/proj/pull/9

route() { ( CONFIG="$HERE/../lib/config.sh" HERE="$HERE/../lib"; . "$HERE/ws.sh"; . "$HERE/ticket-route.sh"
  ticket_route "$(jq -nc --arg p "$1" '{key: "K-1", pr: $p}')" "$T/root" ''; echo "$? $ROUTE_GH" ); }
check 'its ticket is in the issues of that repo' "$(route "$PR")" '0 ghe.example/team/proj'
check 'and with a port the config does not name' "$(route https://ghe.example:8443/team/proj/pull/9)" '0 ghe.example:8443/team/proj'
check 'a host no one named is still not GitHub' "$(route https://other.example/team/proj/pull/9)" '1 '

# Every tool of this PATH but gh.
mkdir -p "$T/bin"
printf '%s\n' "$PATH" | tr ':' '\n' | while IFS= read -r d; do
  for f in "$d"/*; do n=${f##*/}; [ "$n" = gh ] || [ -e "$T/bin/$n" ] || ln -s "$f" "$T/bin/$n" 2>/dev/null; done
done
bash "$C" record K-1 "$(jq -nc --arg p "$PR" --arg r "$T/root" '{run: "run_a", root: $r, pr: $p}')"
for i in 1 2 3; do PATH="$T/bin" bash "$C" watch >/dev/null 2>&1; done
check 'with no gh the pull request it cannot read is told' "$(bash "$C" events | grep -c 'cannot read the PR state since')" 1

# A Forgejo fork's clone: its pull request is in the upstream repo, which gh does not read.
W="$T/fork"; git init -q -b fix-1 "$W"; g() { git -C "$W" -c user.name=t -c user.email=t@example.com "$@"; }
g commit -q --allow-empty -m x; g remote add origin https://git.example/me/proj.git; g remote add upstream https://git.example/up/proj.git
mkdir -p "$T/lib" && cp -R "$HERE/../lib/." "$T/lib/"
# The forge's answer, by the repo it is asked of and the fork it is asked for.
cat >"$T/lib/forge/forgejo.sh" <<'EOF'
f_head() { if [ "$1 ${HI_FORGE_FROM:-}" = "up/proj $FJ_FROM" ]; then cat "$FJ"; else echo '{"state":"none"}'; fi; }
f_view() { cat "$FJ"; }
EOF
export FJ="$T/fj.pr" FJ_FROM=me/proj
jq -nc '{state: "open", number: 7, url: "https://git.example/up/proj/pulls/7", head: "1", branch: "fix-1", base: "main", draft: false, title: "T", fork: true}' >"$FJ"
found() { rm -rf "$T/state"; HIGHNESS_CONFIG="$T/fj2.json"; export HIGHNESS_CONFIG
  bash "$T/lib/crew.sh" record K-2 "$(jq -nc --arg w "$W" --arg r "$T/root" '{run: "run_a", root: $r, workspace: $w}')"
  bash "$T/lib/crew.sh" watch >/dev/null 2>&1; bash "$T/lib/crew.sh" get K-2 | jq -r '.pr // "none"'; }
echo '{"forges":{"git.example":{"kind":"forgejo"}}}' >"$T/fj2.json"
check "a Forgejo fork's pull request in the upstream repo is found" "$(found)" https://git.example/up/proj/pulls/7
FJ_FROM=ada/proj; check "another person's, from a branch of that name, is not taken for it" "$(found)" none
exit "$fail"
