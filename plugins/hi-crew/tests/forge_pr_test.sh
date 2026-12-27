#!/usr/bin/env bash
# lib/forge.sh — one answer about a pull request from GitHub (a fake gh) and Forgejo (a fake curl
# with answers in the shape a live Forgejo gives): the backend picked by host, "no such PR" and
# "unknown forge" as answers apart from failures, the token kept out of argv and output, and a
# team's own command in place of a backend. The pulse sections are in forge_test.sh.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
F="$HERE/../lib/forge.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

mkdir -p "$T/bin" "$T/root/.claude" "$T/f"
export HIGHNESS_CONFIG="$T/user.json" HIGHNESS_STATE="$T/state" PATH="$T/bin:$PATH" FAKE="$T/f"
git -C "$T/root" init -q; git -C "$T/root" remote add origin x
origin() { git -C "$T/root" config remote.origin.url "$1"; }
team() { printf '%s' "$1" >"$T/root/.claude/highness.json"; }
own() { printf '%s' "$1" >"$T/root/.claude/highness.local.json"; }   # the person's own, never asks
person() { printf '%s' "$1" >"$HIGHNESS_CONFIG"; }

# Fake curl: logs argv, stdin and "URL query"; routes are "url substring<TAB>query substring (or
# -)<TAB>code<TAB>body file", first match wins. No route: the network is down.
cat >"$T/bin/curl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/argv"
cat >>"$FAKE/stdin"
url='' qs=''
while [ $# -gt 0 ]; do
  case "$1" in
    --data-urlencode) qs="$qs&$2"; shift 2 ;;
    -X|-K|--max-time|-w) shift 2 ;;
    -*) shift ;;
    *) url=$1; shift ;;
  esac
done
printf '%s %s\n' "$url" "$qs" >>"$FAKE/req"
while IFS='	' read -r sub want code body; do
  case "$url" in *"$sub") ;; *) continue ;; esac
  [ "$want" = - ] || case "$qs&" in *"$want"*) ;; *) continue ;; esac
  cat "$FAKE/$body"; printf '\n%s' "$code"; exit 0
done <"$FAKE/routes"
exit 7
EOF
# Fake gh: logs its arguments, answers from $FAKE/gh.out, $FAKE/gh.err and $FAKE/gh.rc.
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/gh"
[ -f "$FAKE/gh.err" ] && cat "$FAKE/gh.err" >&2
[ -f "$FAKE/gh.out" ] && cat "$FAKE/gh.out"
exit "$(cat "$FAKE/gh.rc" 2>/dev/null || echo 0)"
EOF
# Fake ssh: -G prints the host name an alias stands for.
cat >"$T/bin/ssh" <<'EOF'
#!/bin/sh
for a; do h=$a; done
[ "$h" = gh-work ] && h=github.com
printf 'user git\nhostname %s\nport 22\n' "$h"
EOF
chmod +x "$T/bin/"*
reset() { rm -f "$FAKE"/argv "$FAKE"/stdin "$FAKE"/req "$FAKE"/gh "$FAKE"/gh.*; : >"$FAKE/routes"; }
route() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >>"$FAKE/routes"; }
gh_says() { printf '%s' "$1" >"$FAKE/gh.out"; }
gh_fails() { printf '%s\n' "$2" >"$FAKE/gh.err"; echo "$1" >"$FAKE/gh.rc"; }
run() { (cd "$T/root" && bash "$F" "$@") 2>"$T/err" </dev/null; }
called() { [ -e "$FAKE/$1" ] && echo yes || echo no; }

export FJ_TOKEN=s3cret-token
FORGES='{"forges": {"git.example.com": {"kind": "forgejo", "token_env": "FJ_TOKEN"}}}'
P=repos/acme/widgets/pulls
# A Forgejo PR: number, state, merged, head.ref, head.label, head repo's full name.
fj() { jq -cn --argjson n "$1" --arg s "$2" --argjson m "$3" --arg ref "$4" --arg label "$5" --arg r "$6" '{
  id: 9, url: "https://git.example.com/api/v1/repos/acme/widgets/pulls/\($n)", number: $n, title: "t", state: $s,
  html_url: "https://git.example.com/acme/widgets/pulls/\($n)", draft: false, merged: $m,
  base: {label: "main", ref: "main", sha: "b0", repo: {full_name: "acme/widgets"}},
  head: {label: $label, ref: $ref, sha: "sha\($n)", repo: (if $r == "" then null else {full_name: $r} end)}}'; }
list() { jq -cs . ; }
echo '[]' >"$FAKE/empty.json"
echo '{"full_name":"acme/widgets"}' >"$FAKE/repo.json"
echo '{"message":"GetUserByName","url":"u","errors":["not found"]}' >"$FAKE/404.json"

# ---------------------------------------------------------------- GitHub
reset; team '{}'; person '{}'; origin https://github.com/acme/widgets.git
gh_says '{"number":7,"url":"https://github.com/acme/widgets/pull/7","state":"MERGED","isDraft":false,"headRefOid":"abc","headRefName":"fix/x","baseRefName":"main","isCrossRepository":false}'
out=$(run pr view https://github.com/acme/widgets/pull/7/files); check 'github view: exit 0' "$?" 0
check 'github view: the contract' "$out" '{"state":"merged","number":7,"url":"https://github.com/acme/widgets/pull/7","head":"abc","base":"main","branch":"fix/x","draft":false,"title":null,"fork":false}'
has 'github view: gh is asked for the plain PR url' "$(cat "$FAKE/gh")" 'pr view https://github.com/acme/widgets/pull/7 --json'
check 'github view: curl is not used' "$(called argv)" no

reset; gh_fails 1 'GraphQL: Could not resolve to a PullRequest with the number of 99. (repository.pullRequest)'
out=$(run pr view https://github.com/acme/widgets/pull/99)
check 'github view: no such PR is an answer' "$out|$?" '{"state":"none"}|0'
reset; gh_fails 1 "GraphQL: Could not resolve to a Repository with the name 'acme/widgets'. (repository)"
out=$(run pr view https://github.com/acme/widgets/pull/99)
check 'github view: a repo it cannot see is a failure, not a missing PR' "$out|$?" '|5'
reset; gh_fails 4 'To get started with GitHub CLI, please run:  gh auth login'
run pr view https://github.com/acme/widgets/pull/7 >/dev/null; check 'github view: gh not logged in → exit 1' "$?" 1
reset; gh_fails 1 'HTTP 401: Bad credentials (https://api.github.com/graphql)'
run pr view 'https://github.com/acme/widgets/pull/7#issuecomment-1' >/dev/null; check 'github view: a rejected login → exit 2' "$?" 2

ghpr() { printf '{"number":%s,"url":"https://github.com/acme/widgets/pull/%s","state":"%s","isDraft":true,"headRefOid":"h%s","headRefName":"fix/x","baseRefName":"main","isCrossRepository":%s}' "$1" "$1" "$2" "$1" "$3"; }
reset; gh_says "[$(ghpr 9 OPEN true),$(ghpr 5 CLOSED false),$(ghpr 8 OPEN false)]"
out=$(run pr view --head fix/x)
check 'github head: the newest PR from the repo itself, before a fork with the same branch name' "$(printf '%s' "$out" | jq -r '[.number, .state, .draft] | join(" ")')" '8 open true'
has 'github head: every state, in the origin' "$(cat "$FAKE/gh")" 'pr list -R github.com/acme/widgets --head fix/x --state all'
reset; gh_says "[$(ghpr 9 OPEN true)]"
check 'github head: a fork PR when there is no other, marked as one' "$(run pr view --head fix/x | jq -c '[.number, .fork]')" '[9,true]'
# An earlier round's, on a branch of the same name (highness#731).
at() { jq -c --arg k "$1" --arg t "$2" '.[$k] = $t'; }
export HI_FORGE_SINCE=2026-05-01T00:00:00Z
reset; gh_says "[$(ghpr 9 MERGED false | at closedAt 2026-04-30T23:59:59Z),$(ghpr 5 OPEN false),$(ghpr 4 CLOSED false | at closedAt 2026-05-02T00:00:00Z)]"
check 'github head, since: one that ended before is passed over, an open one is not' "$(run pr view --head fix/x | jq .number)" 5
reset; gh_says "[$(ghpr 9 MERGED false | at closedAt 2026-04-30T23:59:59Z)]"
check 'github head, since: that one alone is none' "$(run pr view --head fix/x)" '{"state":"none"}'
reset; gh_says "$(ghpr 9 MERGED false | at closedAt 2026-04-30T23:59:59Z)"
check 'github view, since: a PR asked for by its url is answered' "$(run pr view https://github.com/acme/widgets/pull/9 | jq .number)" 9
unset HI_FORGE_SINCE
reset; gh_says '[]'
out=$(run pr view --head nope); check 'github head: none' "$out|$?" '{"state":"none"}|0'
for o in git@github.com:acme/widgets.git ssh://git@github.com:22/acme/widgets https://user:pw@GitHub.com/acme/widgets/ git@gh-work:acme/widgets.git; do
  reset; gh_says '[]'; origin "$o"; run pr view --head x >/dev/null
  has "origin form $o" "$(cat "$FAKE/gh" 2>/dev/null)" '-R github.com/acme/widgets '
done
reset; gh_says "$(ghpr 9 OPEN false)"; origin https://github.com/acme/widgets.git
team '{"forge":{"commands":{"pr_view":"echo no {{PR}}"}}}'
check 'github number: the PR of the origin, past a command that takes a url' "$(run --root "$T/root" pr view --number 9 | jq .number)" 9
has 'github number: asked by its url' "$(cat "$FAKE/gh")" 'pr view https://github.com/acme/widgets/pull/9 --json'
team '{}'; run pr view --number x >/dev/null; check 'number: digits only → exit 3' "$?" 3
reset; gh_says "[$(ghpr 9 OPEN true | jq -c '.updatedAt = "2026-01-05T00:00:00Z"')]"
check 'github mine: the contract, with when it moved' "$(run pr mine | jq -c '.[0] | [.number, .state, .fork, .updated]')" '[9,"open",true,"2026-01-05T00:00:00Z"]'
has 'github mine: the open ones of the login' "$(cat "$FAKE/gh")" 'pr list -R github.com/acme/widgets --author @me --state open'
reset; gh_says '[]'; check 'github mine: none' "$(run pr mine)" '[]'
reset; gh_fails 1 'HTTP 502'; out=$(run pr mine); check 'github mine: no answer is a failure, never none' "$out|$?" '|5'
reset; gh_says ada
check 'github status: who' "$(run status)" '{"kind":"github","host":"github.com","user":"ada"}'

# ---------------------------------------------------------------- Forgejo
person "$FORGES"; origin git@git.example.com:acme/widgets.git
reset; fj 5 open false fix/y fix/y acme/widgets >"$FAKE/pr5.json"; route "/api/v1/$P/5" - 200 pr5.json
out=$(run pr view https://git.example.com/acme/widgets/pulls/5); check 'forgejo view: exit 0' "$?" 0
check 'forgejo view: the contract' "$out" '{"state":"open","number":5,"url":"https://git.example.com/acme/widgets/pulls/5","head":"sha5","base":"main","branch":"fix/y","draft":false,"title":"t","fork":false}'
has 'forgejo: the token is sent the way Forgejo takes it' "$(cat "$FAKE/stdin")" 'Authorization: token s3cret-token'
hasnt 'forgejo: the token is never in argv' "$(cat "$FAKE/argv")" s3cret
has 'forgejo: https to the host' "$(cat "$FAKE/req")" 'https://git.example.com/api/v1/'

reset; fj 8 open false fix/y fix/y fork/widgets >"$FAKE/pr8.json"; route "/$P/8" - 200 pr8.json
check 'forgejo view: a PR from a fork says so' "$(run pr view https://git.example.com/acme/widgets/pulls/8 | jq .fork)" true

# A merged PR whose branch was deleted: head.ref is refs/pull/N/head, the name is in the label.
reset; fj 6 closed true refs/pull/6/head fix/gone acme/widgets >"$FAKE/pr6.json"; route "/$P/6" - 200 pr6.json
check 'forgejo view: merged, its branch deleted' "$(run pr view https://git.example.com/acme/widgets/pulls/6 | jq -r '[.state, .branch] | join(" ")')" 'merged fix/gone'
reset; fj 4 closed false a a acme/widgets | jq -c 'del(.draft) | .title = "WIP: a"' >"$FAKE/pr4.json"; route "/$P/4" - 200 pr4.json
check 'forgejo view: closed unmerged; a draft by its title on a server with no draft field' "$(run pr view https://git.example.com/acme/widgets/pulls/4 | jq -r '[.state, .draft] | join(" ")')" 'closed true'

reset; route "/$P/99" - 404 404.json; route /repos/acme/widgets - 200 repo.json
out=$(run pr view https://git.example.com/acme/widgets/pulls/99)
check 'forgejo view: no such PR is an answer' "$out|$?" '{"state":"none"}|0'
reset; route "/$P/99" - 404 404.json; route /repos/acme/widgets - 404 404.json
out=$(run pr view https://git.example.com/acme/widgets/pulls/99)
check 'forgejo view: a repo it cannot see is a failure, not a missing PR' "$out|$?" '|5'
reset; out=$(run pr view https://git.example.com/acme/widgets/pulls/5)
check 'forgejo view: no network is a failure' "$out|$?" '|5'
echo '{"message":"access token does not exist [sha: s3cret-token]"}' >"$FAKE/echo.json"
reset; route "/$P/5" - 401 echo.json; run pr view https://git.example.com/acme/widgets/pulls/5 >/dev/null
check 'forgejo view: a rejected token → exit 2' "$?" 2
reset; route "/$P/5" - 500 echo.json; run pr view https://git.example.com/acme/widgets/pulls/5 >/dev/null
check 'forgejo view: a server error → exit 5' "$?" 5
has 'forgejo: the server message is shown' "$(cat "$T/err")" 'access token does not exist'
hasnt 'forgejo: a token the server quotes back is cut' "$(cat "$T/err")" s3cret
echo '<html>sign in</html>' >"$FAKE/page.html"
reset; route "/$P/5" - 200 page.html; out=$(run pr view https://git.example.com/acme/widgets/pulls/5)
check 'forgejo view: a page in place of JSON is a failure' "$out|$?" '|5'

# By branch. A server that knows no `head` filter lists every PR: only a match counts.
reset
{ fj 30 open false other other acme/widgets; fj 29 open false fix/y fix/y fork/widgets
  fj 28 closed true refs/pull/28/head fix/y acme/widgets; } | list >"$FAKE/p1.json"
route "/$P" '&page=1&' 200 p1.json; route "/$P" - 200 empty.json
check 'forgejo head: the match, not the first PR listed, nor a fork'"'"'s' "$(run pr view --head fix/y | jq -r '[.number, .state] | join(" ")')" '28 merged'
has 'forgejo head: the server is asked to filter' "$(cat "$FAKE/req")" '&head=fix/y'
# A fork's own, among another person's newer one and the repo's own from branches of the same name (highness#613).
reset; { fj 31 open false fix/y fix/y acme/widgets; fj 29 closed true fix/y fix/y zed/widgets; fj 27 open false fix/y fix/y Fork/widgets; } | list >"$FAKE/p1.json"
route "/$P" '&page=1&' 200 p1.json; route "/$P" - 200 empty.json
check 'forgejo head: from one fork alone' "$(HI_FORGE_FROM=fork/widgets run pr view --head fix/y | jq .number)" 27
check 'forgejo head: none from that fork' "$(HI_FORGE_FROM=ada/widgets run pr view --head fix/y)" '{"state":"none"}'
# Forgejo writes its server's offset: 02:00 at +05:00 is 21:00 the day before.
reset; { fj 31 closed true fix/y fix/y acme/widgets | at closed_at 2026-05-01T02:00:00+05:00; fj 30 closed false fix/y fix/y acme/widgets | at closed_at 2026-04-30T22:00:00-05:00; } | list >"$FAKE/p1.json"
route "/$P" '&page=1&' 200 p1.json; route "/$P" - 200 empty.json
check 'forgejo head, since: one that ended before is passed over' "$(HI_FORGE_SINCE=2026-05-01T00:00:00Z run pr view --head fix/y | jq .number)" 30
check 'forgejo head, since: none left' "$(HI_FORGE_SINCE=2026-06-01T00:00:00Z run pr view --head fix/y)" '{"state":"none"}'
reset; fj 30 open false other other acme/widgets | list >"$FAKE/p1.json"; fj 3 open false fix/y fix/y acme/widgets | list >"$FAKE/p2.json"
route "/$P" '&page=1&' 200 p1.json; route "/$P" '&page=2&' 200 p2.json; route "/$P" - 200 empty.json
check 'forgejo head: on a later page' "$(run pr view --head fix/y | jq .number)" 3
out=$(run pr view --head nope); check 'forgejo head: none after the last page' "$out|$?" '{"state":"none"}|0'
reset; route "/$P" - 200 p1.json
out=$(run pr view --head nope); check 'forgejo head: more pages than it reads is a failure, never none' "$out|$?" '|5'
reset; route "/$P" - 404 404.json
out=$(run pr view --head fix/y); check 'forgejo head: a repo it cannot see is a failure' "$out|$?" '|5'

echo '{"login":"ada","full_name":"Ada"}' >"$FAKE/user.json"
reset; route /api/v1/user - 200 user.json
check 'forgejo status: who' "$(run status)" '{"kind":"forgejo","host":"git.example.com","user":"ada"}'

by() { jq -c --arg u "$1" '.user = {login: $u} | .updated_at = "2026-01-05T00:00:00Z"'; }
{ fj 31 open false other other acme/widgets | by bob; fj 30 open false fix/y fix/y acme/widgets | by ada; } | list >"$FAKE/p1.json"
reset; route /api/v1/user - 200 user.json; route "/$P" '&page=1&' 200 p1.json; route "/$P" - 200 empty.json
check 'forgejo mine: only what the login opened' "$(run pr mine | jq -c 'map([.number, .branch, .updated])')" '[[30,"fix/y","2026-01-05T00:00:00Z"]]'
reset; route /api/v1/user - 200 user.json; route "/$P" - 200 p1.json
out=$(run pr mine); check 'forgejo mine: more pages than it reads is a failure' "$out|$?" '|5'
reset; route "/$P" - 200 empty.json
out=$(run pr mine); check 'forgejo mine: whose token it is cannot be told: a failure' "$out|$?" '|5'

# ---------------------------------------------------------------- the host decides
origin https://github.com/acme/widgets.git
reset; route "/$P/5" - 200 pr5.json
check 'a Forgejo PR url under a GitHub origin' "$(run pr view https://git.example.com/acme/widgets/pulls/5 | jq -r .url)|$(called gh)" 'https://git.example.com/acme/widgets/pulls/5|no'
origin https://git.example.com/acme/widgets.git
reset; gh_says "$(ghpr 7 OPEN false)"
check 'a GitHub PR url under a Forgejo origin' "$(run pr view https://github.com/acme/widgets/pull/7 | jq -r .number)|$(called argv)" '7|no'

reset; out=$(run pr view https://other.example.com/acme/widgets/pulls/5)
check 'an unknown host is an answer' "$out|$?" '{"state":"unknown","reason":"unknown forge other.example.com"}|0'
check 'an unknown host: nothing is asked' "$(called gh)|$(called argv)" 'no|no'
origin git@other.example.com:acme/widgets.git
check 'an unknown origin, by branch' "$(run pr view --head x)" '{"state":"unknown","reason":"unknown forge other.example.com"}'
check 'an unknown origin, status' "$(run status)" '{"kind":"unknown","host":"other.example.com","reason":"unknown forge other.example.com"}'

# The origin alone, with no forge asked.
check 'repo: an unknown host' "$(run repo)" '{"kind":"unknown","host":"other.example.com","repo":"acme/widgets"}'
origin ssh://git@git.example.com:2222/acme/widgets.git
check 'repo: a forgejo origin' "$(run repo)" '{"kind":"forgejo","host":"git.example.com","repo":"acme/widgets"}'
origin git@gh-work:acme/widgets.git
check 'repo: an ssh alias of github.com' "$(run repo)|$(called gh)|$(called argv)" '{"kind":"github","host":"github.com","repo":"acme/widgets"}|no|no'
origin git@other.example.com:acme/widgets.git

# Only the person's own top level names a forge: not the repo, not an overlay a remote name picks.
team '{"forges": {"other.example.com": {"kind": "forgejo", "token_env": "FJ_TOKEN"}}}'
person '{"repos": {"acme": {"forges": {"other.example.com": {"kind": "forgejo", "token_env": "FJ_TOKEN"}}}}}'
reset; check 'a repo or an overlay cannot name a forge' "$(run status | jq -r .kind)|$(called argv)" 'unknown|no'
team '{}'

# The token goes to the person's base_url, never to the port or scheme a PR url names.
person '{"forges": {"git.example.com": {"kind": "forgejo", "token_env": "FJ_TOKEN", "base_url": "https://git.example.com/git"}}}'
reset; route "/$P/5" - 200 pr5.json; run pr view http://git.example.com:8080/git/acme/widgets/pulls/5 >/dev/null
check 'base_url: where the request goes' "$(cat "$FAKE/req")" 'https://git.example.com/git/api/v1/repos/acme/widgets/pulls/5 '
person '{"forges": {"git.example.com": {"kind": "forgejo", "token_env": "FJ_TOKEN", "base_url": "http://git.example.com"}}}'
reset; run pr view https://git.example.com/acme/widgets/pulls/5 >/dev/null; check 'base_url: plain http needs allow_http' "$?|$(called argv)" '4|no'
person '{"forges": {"git.example.com": {"kind": "gitlab"}}}'
run pr view https://git.example.com/acme/widgets/pulls/5 >/dev/null; check 'a kind it does not have → exit 4' "$?" 4
person '{"forges": {"git.example.com": {"kind": "forgejo"}}}'
run pr view https://git.example.com/acme/widgets/pulls/5 >/dev/null; check 'no token → exit 1' "$?" 1
has 'no token: names the config key' "$(cat "$T/err")" 'forges."git.example.com"'

for u in https://git.example.com@evil.example/acme/widgets/pulls/5 https://git.example.com/acme/widgets/issues/5 acme/widgets#5 'https://git.example.com/a/../pulls/5' '' \
         $'https://git.example.com/acme/widgets/pulls/5\nx'; do
  run pr view "$u" >/dev/null; rc=$?; check "not a PR url: [${u%%$'\n'*}] → exit 3" "$rc" 3
done

# ---------------------------------------------------------------- a team's own command
person "$FORGES"; origin https://git.example.com/acme/widgets.git
cat >"$FAKE/own.sh" <<'EOF'
printf '%s\n' "$@" >"$FAKE/own"
echo '{"state": "open", "number": 5, "url": "u", "extra": 1}'
EOF
own '{"forge": {"commands": {"pr_view": "sh \"$FAKE/own.sh\" url {{PR}}"}}}'
reset; out=$(run --root "$T/root" pr view "https://git.example.com/acme/widgets/pulls/5?a=1;b")
check 'own command: it answers, in the contract' "$out" '{"state":"open","number":5,"url":"u","head":null,"base":null,"branch":null,"draft":null,"title":null,"fork":null}'
check 'own command: the PR is one quoted argument' "$(cat "$FAKE/own" | tr '\n' '|')" 'url|https://git.example.com/acme/widgets/pulls/5?a=1;b|'
check 'own command: no backend is asked' "$(called argv)" no
reset; run --root "$T/root" pr view https://unknown.example/a/b/pulls/1 >/dev/null; check 'own command: for a host no config names too' "$(sed -n 2p "$FAKE/own")" 'https://unknown.example/a/b/pulls/1'
reset; route "/$P" '&page=1&' 200 p2.json
check 'own command that takes no {{BRANCH}}: the backend answers by branch' "$(run --root "$T/root" pr view --head fix/y | jq .number)" 3
own '{"forge": {"commands": {"pr_view": "sh \"$FAKE/own.sh\" [{{PR}}] {{BRANCH}}"}}}'
run --root "$T/root" pr view --head "it's" >/dev/null; check 'own command: {{BRANCH}}, {{PR}} empty' "$(cat "$FAKE/own" | tr '\n' '|')" "[]|it's|"
echo '{"state":"merged","url":"u","ended":"2026-04-01T00:00:00Z"}' >"$FAKE/ended.json"
own '{"forge": {"commands": {"pr_view": "cat \"$FAKE/ended.json\" # {{BRANCH}}"}}}'
check 'own command, since: one that says when it ended is passed over' "$(HI_FORGE_SINCE=2026-05-01T00:00:00Z run --root "$T/root" pr view --head x)|$(run --root "$T/root" pr view --head x | jq -r .state)" '{"state":"none"}|merged'
for e in '' 2026-04-01 soon; do
  jq -nc --arg e "$e" '{state: "merged", url: "u", ended: $e}' >"$FAKE/ended.json"
  check "own command, since: an end that cannot be read, [$e], leaves nothing out" "$(HI_FORGE_SINCE=2026-05-01T00:00:00Z run --root "$T/root" pr view --head x | jq -r .state)" merged
done
own '{"forge": {"commands": {"pr_view": "echo {{PR}} >/dev/null; exit 3"}}}'
out=$(run --root "$T/root" pr view https://git.example.com/acme/widgets/pulls/5); check 'own command: its failure is a failure' "$out|$?" '|5'
echo '{"kind":"own","user":"ada"}' >"$FAKE/own.json"  # a file: unquoted braces expand where sh is bash (macOS)
own '{"forge": {"commands": {"pr_view": "echo gone {{PR}}", "status": "cat \"$FAKE/own.json\""}}}'
out=$(run --root "$T/root" pr view https://git.example.com/acme/widgets/pulls/5); check 'own command: an answer outside the contract is a failure' "$out|$?" '|5'
check 'own command: status' "$(run --root "$T/root" status)" '{"kind":"own","user":"ada"}'
own '{"forge": {"commands": {"sections": "cat; echo {\\\"section\\\":\\\"own\\\"}"}}}'
reset; check 'own command: sections, with the lines so far on stdin' "$(cd "$T/root" && echo in | bash "$F" --root "$T/root" sections | tr '\n' '|')|$(called gh)" 'in|{"section":"own"}||no'

rm -f "$T/root/.claude/highness.local.json"

# A repo's shared file names commands that run only once the person accepted them (highness#437):
# until then the backend answers, with --root or without, and the line says why.
team '{"forge": {"commands": {"pr_view": "touch \"$FAKE/pwned\" {{PR}}", "status": "touch \"$FAKE/pwned\"", "sections": "touch \"$FAKE/pwned\""}}}'
reset; rm -f "$FAKE/pwned"; route "/$P/5" - 200 pr5.json; route /api/v1/user - 200 user.json; gh_says '{"data":{"search":{"nodes":[]}}}'
check 'shared command not accepted: the backend answers' "$(run pr view https://git.example.com/acme/widgets/pulls/5 | jq .number)|$(run status | jq -r .user)" '5|ada'
has 'shared command not accepted: says it waits' "$(cat "$T/err")" 'forge.commands.status in '
check 'shared command not accepted: not with --root either' "$(run --root "$T/root" status | jq -r .user)" ada
run sections >/dev/null
check 'shared command not accepted: nothing of it ran' "$([ -e "$FAKE/pwned" ] && echo ran || echo no)" no
# Naming the umbrella accepts nothing: a command is accepted per value.
printf 'kid\n' >"$T/root/repos.txt"
person "$(printf '%s' "$FORGES" | jq -c --arg u "$T/root" '. + {umbrellas: [$u]}')"
run status >/dev/null; check 'shared command: a named umbrella'"'"'s runs only once accepted' "$([ -e "$FAKE/pwned" ] && echo ran || echo no)" no
(cd "$T/root" && bash "$HERE/../lib/accept.sh" accept forge.commands.status 2>&1 | sed -n 's/.*on their yes: //p' | bash) >/dev/null
run status >/dev/null; check 'shared command: accepted, it runs' "$([ -e "$FAKE/pwned" ] && echo ran || echo no)" ran
rm -f "$T/root/repos.txt" "$FAKE/pwned"
person '{"repos": {"acme": {"forge": {"commands": {"pr_view": "sh \"$FAKE/own.sh\" {{PR}}"}}}}}'
check 'own command: from the person'"'"'s own overlay, with no --root' "$(run pr view https://git.example.com/acme/widgets/pulls/5 | jq -r .url)" u
person "$FORGES"

# ---------------------------------------------------------------- usage
team '{}'
run >/dev/null; check 'no verb → exit 3' "$?" 3
run pr close 5 >/dev/null; check 'an unknown verb → exit 3' "$?" 3
run pr view --head '' >/dev/null; check 'an empty branch → exit 3' "$?" 3
git -C "$T/root" remote remove origin
run pr view --head x >/dev/null; check 'by branch with no origin → exit 4' "$?" 4
reset; gh_says "$(ghpr 7 OPEN false)"
check '--root, from elsewhere' "$(cd / && bash "$F" --root "$T/root" pr view https://github.com/acme/widgets/pull/7 | jq .number)" 7

exit "$fail"
