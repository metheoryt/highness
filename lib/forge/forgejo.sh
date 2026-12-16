# forge/forgejo.sh — Forgejo's REST API (/api/v1), sourced by forge.sh, which holds the host; the
# credential and the calls are lib/http.sh's.

CREDS=forges BASE_KEY="forges.\"$FHOST\".base_url" AUTH_SCHEME=token
. "$HERE/http.sh"
AUTH_FIXED=1
FJ_PAGES=20   # pages of 50 PRs a search by branch reads before it gives up

fj_auth() {
  local base
  base=$(forge_cfg base_url) || base="https://$FHOST"
  set_base "$base"
  HOST=$FHOST   # the entry is the forge's, wherever base_url says it answers
  load_auth
}

# PRs (an array or one) → the contract's objects, one per line, with `fork` (from another repo). A
# PR whose branch was deleted has head.ref refs/pull/<n>/head and its branch's name in the label
# only. An older server has no `draft`: the title says it.
FJ_NORM='
  (if type == "array" then .[] else . end)
  | select((.number | type) == "number" and (.state | type) == "string")
  | {state: (if .merged == true then "merged" else .state end), number, url: .html_url,
     head: .head.sha, base: .base.ref,
     branch: (if (.head.ref // "" | startswith("refs/pull/")) then (.head.label // "" | sub("^[^:]*:"; "")) else .head.ref end),
     draft: (if has("draft") then .draft == true else (.title // "" | test("^(\\[WIP\\]|WIP:)"; "i")) end),
     fork: ((.head.repo.full_name // "" | ascii_downcase) != (.base.repo.full_name // "" | ascii_downcase))}'

fj_json() { # <jq type>: RESP is JSON of that type, or exit 5 (a proxy's page, say)
  printf '%s' "$RESP" | jq -e --arg t "$1" 'type == $t' >/dev/null 2>&1 || die 5 "forgejo at $BASE answered something that is not the API's"
}

f_status() {
  fj_auth
  http GET api/v1/user; check; fj_json object
  printf '%s' "$RESP" | jq -c --arg h "$FHOST" '{kind: "forgejo", host: $h, user: .login}'
}

# Exit 5 when the repo does not answer: Forgejo says 404 for a repo the token cannot see and for
# a PR that is not there.
fj_repo_seen() { # <owner/repo>
  http GET "api/v1/repos/$1"
  [ "$CODE" != 404 ] || die 5 "forgejo at $BASE has no repo $1, or the token cannot see it"
  check
}

f_view() { # <owner/repo> <number>
  fj_auth
  http GET "api/v1/repos/$1/pulls/$2"
  if [ "$CODE" = 404 ]; then
    fj_repo_seen "$1"
    echo '{"state":"none"}'; return 0
  fi
  check; fj_json object
  printf '%s' "$RESP" | jq -ce "$FJ_NORM | del(.fork)" || die 5 "forgejo at $BASE answered without a pull request"
}

# The newest first; `head` narrows the list on a server that knows it, and one that does not lists
# every PR, so the branch is compared here too.
f_head() { # <owner/repo> <branch>
  local page=1 hit fork=''
  fj_auth
  while [ "$page" -le "$FJ_PAGES" ]; do
    http GET "api/v1/repos/$1/pulls" '' -G --data-urlencode "state=all" --data-urlencode "page=$page" \
      --data-urlencode "limit=50" --data-urlencode "head=$2"
    [ "$CODE" != 404 ] || die 5 "forgejo at $BASE has no repo $1 with pull requests, or the token cannot see it"
    check; fj_json array
    hit=$(printf '%s' "$RESP" | jq -c --arg b "$2" "[$FJ_NORM | select(.branch == \$b)]
      | {end: false, own: ([.[] | select(.fork | not)] | max_by(.number)), fork: ([.[] | select(.fork)] | max_by(.number))}")
    if printf '%s' "$hit" | jq -e .own >/dev/null; then printf '%s' "$hit" | jq -c '.own | del(.fork)'; return 0; fi
    [ -n "$fork" ] || fork=$(printf '%s' "$hit" | jq -c '.fork // empty | del(.fork)')
    if [ "$(printf '%s' "$RESP" | jq length)" = 0 ]; then
      [ -n "$fork" ] || fork='{"state":"none"}'
      printf '%s\n' "$fork"; return 0
    fi
    page=$((page + 1))
  done
  die 5 "no pull request from $2 among the newest $((FJ_PAGES * 50)) of $1, and there are more: cannot tell"
}
