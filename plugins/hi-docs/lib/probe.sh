#!/usr/bin/env bash
# probe.sh — the stock probes of an authority list (lib/authority.sh): read-only questions to the
# forge about the cwd's repo, through gh's own login (the token a worker uses). A rung names one
# as `{{PROBE}} <name>`.
#
#   probe.sh merge          allowed when the login may merge into the repo (push, maintain or
#                           admin); blocked when not
#   probe.sh review         blocked when the trunk takes no merge without an approving review (a
#                           ruleset's pull_request rule, or classic protection's review rule);
#                           allowed when it does
#   probe.sh scope <name>   allowed when the token carries the OAuth scope <name>; blocked when not
#
# Out: one line, allowed or blocked, exit 0. A probe that cannot tell (no gh, no GitHub origin, a
# rule only an admin can read, a token with no scope list: fine-grained and app tokens) says why on
# stderr and exits 1, which the check shows as failed, never as either answer. Only GET requests:
# no -f/-F, which would turn gh api into a POST.
set -uo pipefail

fail() { printf 'probe: %s\n' "$*" >&2; exit 1; }
command -v gh >/dev/null 2>&1 || fail 'no gh on PATH'
api() { gh api -X GET "$@"; }
yes_no() { if [ "$1" = true ]; then echo "$2"; else echo "$3"; fi; }

case "${1:-}" in
  merge)
    v=$(api 'repos/{owner}/{repo}' --jq '.permissions // {} | (.admin or .maintain or .push)' 2>&1) \
      || fail "could not read the repo's permissions: $v"
    case "$v" in true|false) yes_no "$v" allowed blocked ;; *) fail "unexpected answer: $v" ;; esac ;;
  review)
    b=$(api 'repos/{owner}/{repo}' --jq .default_branch 2>&1) || fail "could not read the repo: $b"
    n=$(api "repos/{owner}/{repo}/rules/branches/$b" \
      --jq '[.[] | select(.type == "pull_request") | .parameters.required_approving_review_count // 0] | max // 0' 2>&1) \
      || fail "could not read the rules of $b: $n"
    [ "${n:-0}" -gt 0 ] 2>/dev/null && { echo blocked; exit 0; }
    p=$(api "repos/{owner}/{repo}/branches/$b" --jq '.protected' 2>&1) || fail "could not read $b: $p"
    [ "$p" = true ] || { echo allowed; exit 0; }
    n=$(api "repos/{owner}/{repo}/branches/$b/protection/required_pull_request_reviews" \
      --jq '.required_approving_review_count // 0' 2>&1) && { [ "${n:-0}" -gt 0 ] 2>/dev/null && echo blocked || echo allowed; exit 0; }
    case "$n" in *'HTTP 404'*) echo allowed ;; *) fail "$b is protected; its review rule needs admin to read: $n" ;; esac ;;
  scope)
    [ -n "${2:-}" ] || fail 'usage: probe.sh scope <name>'
    h=$(api -i user 2>&1) || fail "could not read the token: $(printf '%s' "$h" | tail -1)"
    s=$(printf '%s\n' "$h" | tr -d '\r' | awk 'tolower($0) ~ /^x-oauth-scopes:/ { sub(/^[^:]*:[ ]*/, ""); print; f = 1 } END { if (!f) exit 1 }') \
      || fail 'the token lists no scopes (a fine-grained or app token): cannot tell'
    case ", $s," in *", $2,"*) echo allowed ;; *) echo blocked ;; esac ;;
  *) sed -n '2,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
