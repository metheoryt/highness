# ticket-route.sh — which tracker a ticket is in, from its facts: what crew.sh comments through and
# close takes the active label off through. Sourced, with HERE, CONFIG and WS_PATH (ws.sh) set.

fact() { printf '%s' "$1" | jq -r --arg k "$2" '.[$k] // empty | if type == "string" then . else tojson end'; }

# What a checkout's origin is, as forge.sh tells it without asking the forge (an ssh alias
# resolved): <kind><TAB><host><TAB><owner/repo><TAB><dir>, kind github, forgejo or unknown.
dir_origin() { # <dir>
  [ -d "$1" ] || return 1
  (cd "$1" && bash "$HERE/forge.sh" repo 2>/dev/null </dev/null) | jq -er --arg d "$1" '[.kind, .host, .repo, $d] | @tsv' 2>/dev/null
}

# The same for a repo value as the facts or a finding hold it: owner/repo itself, or what a
# coordinator may record for a clone: path:<dir> (autostart, adopt) or a bare /dir; id:…, name:…, a
# bare Orca repo id or a short clone name, asked of Orca, then a short name of the umbrella at
# <root>. The prefixes are matched before */*: path:/a/b has a slash too. An owner/repo says no
# host: it is the workspace's when that is a clone of it, else the PR's when that is in it, else that
# of the one Orca repo of that name, else GitHub's. With no checkout of it here the last field is
# empty. Nothing (exit 1) for a value naming no repo.
repo_origin() { # <value> [<root>] [<workspace>] [<pr url>]
  local v=$1 p o
  case "$v" in
    '') return 1 ;;
    path:*) dir_origin "${v#path:}" ;;
    /*) dir_origin "$v" ;;
    *:*|*/*)
      case "$v" in
        id:*|name:*) ;;
        *:*|*/*/*|*/|/*) return 1 ;;
        *)
          o=$(dir_origin "${3:-}") && [ "$(lower "$(printf '%s' "$o" | cut -f3)")" = "$(lower "$v")" ] && { printf '%s\n' "$o"; return 0; }
          o=$(pr_origin "${4:-}") && [ "$(lower "$(printf '%s' "$o" | cut -f3)")" = "$(lower "$v")" ] && { printf '%s\n' "$o"; return 0; }
          o=$(orca_clone "/$v") && { printf '%s\n' "$o"; return 0; }
          printf 'github\tgithub.com\t%s\t\n' "$v"; return 0 ;;
      esac
      orca_origin "$v" ;;
    *[!A-Za-z0-9._-]*) return 1 ;;
    *)
      orca_origin "$v" && return 0
      [ -n "${2:-}" ] && p=$(cd "$2" 2>/dev/null && bash "$HERE/umbrella.sh" resolve --issue "$v#1" 2>/dev/null </dev/null) \
        && dir_origin "$p" ;;
  esac
}
# The same for the repo a PR url is in: what is left to go by once the workspace is removed.
pr_origin() { # <pr url>
  local r k h
  printf '%s\n' "${1:-}" | grep -E '^https?://[^/]+/([^/]+/)*[^/]+/[^/]+/pulls?/[0-9]+' >/dev/null || return 1
  r=$(printf '%s\n' "$1" | sed -E 's#^https?://##; s#/pulls?/[0-9].*$##' | awk -F/ '{ print $1 "/" $(NF-1) "/" $NF }')
  orca_clone "$r" && return 0
  case "$r" in
    github.com/*) printf 'github\tgithub.com\t%s\t\n' "${r#*/}" ;;
    # A host the person named, as forge.sh reads it: with its port, else without.
    *) h=${r%%/*}
      k=$(bash "$CONFIG" get --user ".forges[$(printf '%s' "$h" | jq -R 'ascii_downcase')].kind" 2>/dev/null) \
        || k=$(bash "$CONFIG" get --user ".forges[$(printf '%s' "${h%%:*}" | jq -R 'ascii_downcase')].kind" 2>/dev/null) || k=unknown
      printf '%s\t%s\t%s\t\n' "$k" "${r%%/*}" "${r#*/}" ;;
  esac
}
# The same for the one Orca repo whose origin is <host>/<owner>/<repo>, or ends in /<owner>/<repo>.
# Exit 1 when there is none here, or several.
orca_clone() { # <host/owner/repo | /owner/repo>
  local o p
  o=$(bash "$HERE/crew.sh" orca 2>/dev/null) && [ -n "$o" ] || return 1
  p=$("$o" repo list --json 2>/dev/null </dev/null | jq -er --arg r "$(lower "$1")" '
    [.result.repos[]? | select(.gitRemoteIdentity.canonicalKey // "" | ascii_downcase
       | . == $r or (($r | startswith("/")) and endswith($r))) | .path // empty]
    | if length == 1 then .[0] else empty end' 2>/dev/null) || return 1
  dir_origin "$p"
}
# Whether tracker.sh has somewhere to comment at <dir>: a kind, or a comment command that counts
# there (own-command.sh: a shared one once accepted). <named> is no longer read (highness#437).
has_tracker() { # <dir> [<named>]
  [ -n "$1" ] && [ -d "$1" ] || return 1
  (cd "$1" && bash "$CONFIG" get '.tracker.kind' >/dev/null 2>&1) && return 0
  (cd "$1" && OWN_MAP=tracker && . "$HERE/own-command.sh" && own_template comment >/dev/null 2>&1)
}
# tracker.sh at <root>: with --root when <named>, else run from <root>; either reads <root>'s config.
root_tracker() { # <root> <named> <tracker.sh args...>
  local r=$1 n=$2; shift 2
  if [ -n "$n" ]; then bash "$HERE/tracker.sh" --root "$r" "$@"
  else (cd "$r" && bash "$HERE/tracker.sh" "$@"); fi
}
lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }
orca_origin() { # <repo selector>
  local o p
  # One executable, quoted: its path may hold a space (Windows' Program Files).
  o=$(bash "$HERE/crew.sh" orca 2>/dev/null) && [ -n "$o" ] || return 1
  p=$("$o" repo show --repo "$1" --json 2>/dev/null </dev/null \
    | jq -r '.result.repo | (.gitRemoteIdentity.canonicalKey // "" | select(startswith("github.com/")) | ltrimstr("github.com/")), .path // empty' 2>/dev/null)
  case "$p" in
    '') return 1 ;;
    /*) dir_origin "$p" ;;
    *) printf 'github\tgithub.com\t%s\t%s\n' "$(printf '%s\n' "$p" | sed -n 1p)" "$(printf '%s\n' "$p" | sed -n 2p)" ;;
  esac
}

# ticket_route <facts> <root> <named>: where the ticket <facts> is about lives. The root's tracker, else
# the one of the ticket's own clone, else the GitHub issues of the facts' repo. Sets ROUTE_DIR (the
# tree whose config is read), ROUTE_NAMED (root_tracker's <named>) and ROUTE_GH (owner/repo when it is
# GitHub with no tracker set); exit 1 with ROUTE_ERR when there is none.
ticket_route() {
  local o ws kind host repo clone key
  ROUTE_DIR=$2 ROUTE_NAMED=$3 ROUTE_GH='' ROUTE_ERR=''
  has_tracker "$2" "$3" && return 0
  key=$(fact "$1" key); ws=$(printf '%s' "$1" | jq -r "$WS_PATH")
  o=$(repo_origin "$(fact "$1" repo)" "$2" "$ws" "$(fact "$1" pr)") || o=$(dir_origin "$ws") || o=$(pr_origin "$(fact "$1" pr)") || {
    ROUTE_ERR="no tracker configured at $2, and the facts' repo '$(fact "$1" repo)' names no GitHub owner/repo: no clone of it was found"
    return 1
  }
  IFS="$(printf '\t')" read -r kind host repo clone <<<"$o"
  if has_tracker "$clone"; then
    # Not named: the clone's own file may have come with it.
    ROUTE_DIR=$clone ROUTE_NAMED=''
  elif [ "$kind" = github ]; then
    [ "$host" = github.com ] || repo="$host/$repo"
    ROUTE_GH=$repo
  else
    ROUTE_ERR="$key's repo $repo is on $host, not GitHub, and no tracker is configured at $2: set tracker.kind, or tracker.commands.comment to the team's own command"
    return 1
  fi
}
# ticket_clone <facts: workspace, repo, pr> [<root>]: the checkout the ticket is worked in, whose own
# file may forbid a merge (authority.sh --clone). Its workspace, with no question to Orca; before
# there is one, or once it is removed, the clone its repo or its pull request names. Exit 1: not known.
ticket_clone() {
  local d
  d=$(printf '%s' "$1" | jq -r "$WS_PATH")
  if [ -z "$d" ] || [ ! -d "$d" ]; then
    d=$(fact "$1" repo); d=${d#path:}
    case "$d" in /*) ;; *)
      d=$(repo_origin "$d" "${2:-}" '' "$(fact "$1" pr)" | cut -f4)
      [ -n "$d" ] || d=$(pr_origin "$(fact "$1" pr)" | cut -f4) ;;
    esac
  fi
  [ -n "$d" ] && [ -d "$d" ] && printf '%s\n' "$d"
}
# tracker.sh <args...> where ticket_route found the ticket.
route_tracker() {
  if [ -n "$ROUTE_GH" ]; then root_tracker "$ROUTE_DIR" "$ROUTE_NAMED" --github "$ROUTE_GH" "$@"
  else root_tracker "$ROUTE_DIR" "$ROUTE_NAMED" "$@"; fi
}
