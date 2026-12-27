#!/usr/bin/env bash
# forge.sh — one interface to a pull request's forge (GitHub or Forgejo), so a script asks about a
# PR once, whatever host it is on.
#
#   forge.sh [--root DIR] status               can we talk to the origin's forge, and as whom:
#                                              {kind, host, user}
#   forge.sh [--root DIR] pr view <url>        the PR at that url, on any forge
#   forge.sh [--root DIR] pr view --head <branch>
#                                              the newest PR from that branch in the origin's repo (one
#                                              from a fork with the same branch name only when the repo
#                                              itself has none)
#   forge.sh [--root DIR] pr view --number <n> PR <n> of the origin's repo (always the backend's
#                                              answer: a team's own pr_view command takes a url)
#   forge.sh [--root DIR] pr mine              the open PRs of the person (whose login it is) in the origin's
#                                              repo, an array of what pr view prints, each with `updated`;
#                                              always the backend's answer
#   forge.sh [--root DIR] repo                 what the origin is, asking no forge: {kind, host, repo}
#                                              (kind github | forgejo | unknown, repo owner/name)
#   forge.sh [--root DIR] sections             the pulse's built-in sections, always GitHub's
#                                              (forge/github.sh, which describes them)
#
# With HI_FORGE_SINCE=<UTC time>, pr view --head leaves out a PR that was merged or closed before it (crew.sh
# find_pr: an earlier round's on a branch of the same name). One whose end the forge does not tell stays.
#
# pr view prints one object: state (open | merged | closed), number, url, head (the head commit),
# base (the base branch), branch (the head branch), draft, title, fork (its branch is in another repo;
# null when the team's own command does not say). Two more states are answers too, exit 0:
#   {"state": "none"}                          the forge says there is no such PR
#   {"state": "unknown", "reason": "..."}      a host no one configured ("unknown forge <host>"):
#                                              nothing was asked, so never read it as gone
# status says {"kind": "unknown", host, reason} for such a host. A repo the credential cannot see
# is a failure, not "none": a forge answers "not found" for both.
#
# The host decides: the PR url's, else the origin's (an ssh alias is resolved the way ssh does).
# github.com is GitHub, through gh's own login. Any other host is read from the person's own file,
# top level only, so neither a repo nor a remote name picks where a token goes:
#   "forges": {"<host>": {"kind": "forgejo | github", "token_command": "...", "token_env": "VAR",
#                         "base_url": "https://<host>", "allow_http": false}}
#   kind       forgejo: the REST API with the token; github (GitHub Enterprise): gh's own login
#   base_url   where the forge answers, when it is not https://<host> (a port, a path)
# The credential's keys are lib/http.sh's.
#
# A team's own script can answer instead of a backend: `forge.commands.<verb>` (lib/config.sh;
# verbs status, pr_view, sections), a shell command run at the root, with {{PR}} (the url, empty by
# branch), {{BRANCH}} (empty by url) and {{ROOT}} filled in, quoted. It prints what the verb prints.
# By branch, a pr_view command may add `ended`, when a merged or closed PR ended, for HI_FORGE_SINCE.
# A pr_view command without the placeholder for what was asked leaves that question to the backend.
# It is read from the person's file, an umbrella's team file, or the file at a --root the caller
# names; never from the clone the cwd happens to be in. So pass --root the coordinator's root, as
# crew.sh does, never a workspace whose branch someone else wrote.
#
# Exit: 0 an answer · 1 no credential · 2 credential rejected · 3 usage, or a tool is missing ·
# 4 no or bad config · 5 forge error (network, HTTP, an answer that makes no sense). The reason is
# the last line on stderr. sections always exits 0.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"

die() { printf 'forge: %s\n' "$2" >&2; exit "$1"; }
usage() { die 3 'usage: forge.sh [--root DIR] status | pr view <url> | pr view --head <branch> | pr view --number <n> | pr mine | repo | sections'; }

ROOT_BAD=''
if [ "${1:-}" = --root ]; then
  [ $# -ge 2 ] || usage
  cd "$2" 2>/dev/null || ROOT_BAD=$2
  shift 2
fi
VERB=${1:-}; [ $# -gt 0 ] && shift

# forge.commands.<verb> as configured: own_template, and q.
OWN_MAP=forge
. "$HERE/own-command.sh"

# The same with its placeholders filled from PR, BRANCH and the cwd.
own_command() { # <verb>
  local t
  t=$(own_template "$1") && [ -n "$t" ] || return 1
  printf '%s\n' "$t" | PR=$(q "$PR") BRANCH=$(q "$BRANCH") ROOT=$(q "$PWD") awk '
    function rep(s, ph, val,   out, i) {
      out = ""
      while ((i = index(s, ph)) > 0) { out = out substr(s, 1, i - 1) val; s = substr(s, i + length(ph)) }
      return out s
    }
    # One pass per placeholder, the fixed one first: a branch name may hold "{{PR}}".
    { print rep(rep(rep($0, "{{ROOT}}", ENVIRON["ROOT"]), "{{PR}}", ENVIRON["PR"]), "{{BRANCH}}", ENVIRON["BRANCH"]) }'
}
PR='' BRANCH=''

# ---- sections: no host, never an error exit (the pulse goes on without them) ----

if [ "$VERB" = sections ]; then
  [ -z "$ROOT_BAD" ] || exit 0
  command -v jq >/dev/null 2>&1 || exit 0
  # shellcheck source=forge/github.sh
  . "$HERE/forge/github.sh"
  [ "$(fget '')" = false ] && { cat >/dev/null; exit 0; }
  if cmd=$(own_command sections); then
    sh -c "$cmd" 2>/dev/null || jq -cn '{section: "forge", error: "forge.commands.sections failed"}'
    exit 0
  fi
  f_sections
  exit 0
fi

# ---- one PR, one forge ----

NUM='' MINE=''
case "$VERB" in
  status|repo) [ $# -eq 0 ] || usage ;;
  pr)
    [ "$*" != mine ] || MINE=1
    [ -n "$MINE" ] || [ "${1:-}" = view ] || usage
    [ -n "$MINE" ] || case "${2:-}" in
      --number) [ $# -eq 3 ] || usage; NUM=$3; case "$NUM" in ''|*[!0-9]*) usage ;; esac ;;
      --head) [ $# -eq 3 ] && [ -n "$3" ] || usage; BRANCH=$3 ;;
      *) [ $# -eq 2 ] && [ -n "$2" ] || usage; PR=$2 ;;
    esac ;;
  *) usage ;;
esac
[ -z "$ROOT_BAD" ] || die 4 "no such directory: $ROOT_BAD"
command -v jq >/dev/null 2>&1 || die 3 'jq is required'

# A PR url → URL_HOST, SLUG (owner/repo), NUM. A whitelist, as in http.sh: no user info, so the host
# is the only thing that can be read as one.
if [ -n "$PR" ]; then
  case "$PR" in *$'\n'*) die 3 'a pull request url is one line' ;; esac
  printf '%s\n' "$PR" | grep -E '^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~-]+)*/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/pulls?/[0-9]+([/?#].*)?$' >/dev/null \
    || die 3 "'$PR' is not a pull request url"
  rest=$(printf '%s\n' "$PR" | sed -E 's,^https?://,,; s,(/pulls?/[0-9]+)[/?#].*$,\1,')
  URL_HOST=${rest%%/*}
  NUM=${rest##*/}
  SLUG=$(printf '%s\n' "$rest" | awk -F/ '{ print $(NF-3) "/" $(NF-2) }')
  case "/$rest/" in */../*|*/./*) die 3 "'$PR' is not a pull request url" ;; esac
fi

# The team's own command, its answer held to the verb's contract.
run_own() { # <verb> <jq filter that keeps a good answer>
  local cmd out
  cmd=$(own_command "$1") || return 0
  out=$(sh -c "$cmd" 2>/dev/null </dev/null) || die 5 "forge.commands.$1 failed (exit $?)"
  printf '%s' "$out" | jq -ce "$2" 2>/dev/null || die 5 "forge.commands.$1 did not print the answer forge.sh documents"
  exit 0
}
# past(t): a PR that ended at t is left out (HI_FORGE_SINCE); a time that cannot be read is none. Forgejo writes a time with its server's offset.
[ -n "$BRANCH" ] || unset HI_FORGE_SINCE
SINCE='def epoch: (try (capture("^(?<d>[0-9-]{10})T(?<h>[0-9:]{8})([.][0-9]+)?(Z|(?<s>[+-])(?<zh>[0-9]{2}):?(?<zm>[0-9]{2}))$")
    | ("\(.d)T\(.h)Z" | fromdateiso8601) - (if .s then (if .s == "-" then -1 else 1 end) * ((.zh | tonumber) * 3600 + (.zm | tonumber) * 60) else 0 end))
    catch null) // null;
  def past(t): (t | epoch) as $e | (env.HI_FORGE_SINCE | epoch) as $s | $e != null and $s != null and $e < $s;'
VIEW='{state, number, url, head, base, branch, draft, title, fork}'
if [ "$VERB" = status ]; then
  run_own status 'select(type == "object" and (.kind | type) == "string")'
elif [ -n "$PR$BRANCH" ]; then
  t=$(own_template pr_view) || t=''
  [ -n "$PR" ] && want='{{PR}}' || want='{{BRANCH}}'
  case "$t" in *"$want"*)
    run_own pr_view "$SINCE"" select(type == \"object\") | .state as \$s
      | if \$s == \"none\" or ((\$s == \"merged\" or \$s == \"closed\") and past(.ended)) then {state: \"none\"} elif \$s == \"unknown\" then {state, reason: (.reason // \"the team's command cannot tell\")}
        elif \$s == \"open\" or \$s == \"merged\" or \$s == \"closed\" then $VIEW else empty end" ;;
  esac
fi

# The origin → URL_HOST, SLUG. Never printed: it may carry a password.
if [ -z "$PR" ]; then
  # HI_FORGE_REMOTE: another remote than origin, a fork's upstream (crew.sh find_pr; HI_FORGE_FROM: forge/forgejo.sh).
  url=$(git remote get-url "${HI_FORGE_REMOTE:-origin}" 2>/dev/null) && [ -n "$url" ] || die 4 'this tree has no origin remote'
  url=${url%/}; url=${url%.git}
  ssh=''
  case "$url" in
    http://*|https://*) rest=${url#*://}; rest=${rest#"${rest%%/*}"}; URL_HOST=${url#*://}; URL_HOST=${URL_HOST%%/*}; URL_HOST=${URL_HOST##*@} ;;
    # The port of an ssh url is sshd's, not the forge's.
    ssh://*) ssh=1; rest=${url#ssh://}; URL_HOST=${rest%%/*}; rest=${rest#"$URL_HOST"}; URL_HOST=${URL_HOST##*@}; URL_HOST=${URL_HOST%%:*} ;;
    *://*|/*|.*) die 4 'the origin is not on a forge' ;;
    *:*) ssh=1; URL_HOST=${url%%:*}; URL_HOST=${URL_HOST##*@}; rest=/${url#*:} ;;
    *) die 4 'the origin is not on a forge' ;;
  esac
  SLUG=$(printf '%s\n' "$rest" | awk -F/ 'NF >= 3 { print $(NF-1) "/" $NF }')
  printf '%s\n' "$SLUG" | grep -E '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' >/dev/null || die 4 'the origin does not name owner/repo'
  printf '%s\n' "$URL_HOST" | grep -E '^[A-Za-z0-9][A-Za-z0-9._-]*(:[0-9]+)?$' >/dev/null || die 4 'the origin does not name a host'
fi

forge_cfg() { bash "$CONFIG" get --user ".forges[$(printf '%s' "$FHOST" | jq -R .)].$1"; }
# The kind of URL_HOST → KIND, FHOST (the host as configured: with its port, else without).
find_kind() {
  local h
  for h in "$URL_HOST" "${URL_HOST%%:*}"; do
    [ "$h" != github.com ] && [ "$h" != www.github.com ] || { FHOST=github.com KIND=github; return 0; }
    FHOST=$h
    KIND=$(forge_cfg kind) && return 0
  done
  return 1
}
URL_HOST=$(printf '%s' "$URL_HOST" | tr 'A-Z' 'a-z')
KIND='' FHOST=''
if ! find_kind && [ -n "${ssh:-}" ] && command -v ssh >/dev/null 2>&1; then
  # Maybe a Host alias of the person's ssh config.
  alias=$URL_HOST
  URL_HOST=$(ssh -G "$alias" 2>/dev/null </dev/null | awk '$1 == "hostname" { if (!f++) print tolower($2) }')
  [ "$URL_HOST" != ssh.github.com ] || URL_HOST=github.com
  { [ -n "$URL_HOST" ] && [ "$URL_HOST" != "$alias" ] && find_kind; } || { URL_HOST=$alias KIND=''; }
fi
if [ "$VERB" = repo ]; then
  jq -cn --arg k "${KIND:-unknown}" --arg h "${FHOST:-$URL_HOST}" --arg r "$SLUG" '{kind: $k, host: $h, repo: $r}'
  exit 0
fi
case "$KIND" in
  github|forgejo) ;;
  '')
    if [ -n "$MINE" ]; then die 4 "unknown forge $URL_HOST: its pull requests cannot be asked for"; fi
    if [ "$VERB" = status ]; then jq -cn --arg h "$URL_HOST" '{kind: "unknown", host: $h, reason: "unknown forge \($h)"}'
    else jq -cn --arg h "$URL_HOST" '{state: "unknown", reason: "unknown forge \($h)"}'; fi
    exit 0 ;;
  *) die 4 "forges.\"$FHOST\".kind '$KIND' is not forgejo or github" ;;
esac

# shellcheck source=forge/github.sh
. "$HERE/forge/$KIND.sh"
case "$VERB" in
  status) f_status ;;
  pr) if [ -n "$MINE" ]; then f_mine "$SLUG"
      elif [ -n "$NUM" ]; then f_view "$SLUG" "$NUM"; else f_head "$SLUG" "$BRANCH"; fi ;;
esac
