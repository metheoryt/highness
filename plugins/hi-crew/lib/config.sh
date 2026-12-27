#!/usr/bin/env bash
# config.sh — highness configuration, read by every highness plugin.
#
# Each plugin ships its own byte-identical copy at plugins/<name>/lib/config.sh (a plugin is
# installed on its own, so it cannot reach a sibling's files); tests/config_copies_test.sh keeps
# the copies equal to lib/config.sh, the one to edit (tests/sync-lib.sh copies it).
#
# Two JSON files, both optional:
#   user   ${HIGHNESS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/highness/config.json}
#   repo   <git toplevel of the cwd>/.claude/highness.json   (committed by a team); when the
#          toplevel has none, the file of the nearest umbrella above the clone: a checkout with
#          .claude/highness.json and a repos.txt that lists the clone (relative to it, or to its
#          `umbrella.dir`; see lib/umbrella.sh). A clone the umbrella does not list gets none.
#   local  <git toplevel>/.claude/highness.local.json   (the person's own, git-ignored; else the main
#          checkout's, else the one beside the team file); read before the team file and with it,
#          never by --user or --personal. Not counted when it came with the clone (_local_in).
# The user file may also hold per-repo overlays, for repos a team cannot or will not commit a
# file to: `repos.<owner/repo>` and `repos.<owner>`, keyed by the cwd's `origin` (host ignored,
# lowercase, no .git), each an object of the same keys:
#   {"repos": {"acme": {"docs": {"conventions": "~/notes/acme-docs.md"}}}}
# A key is taken from the first source that sets it: local file, repo file, user `repos.<owner/repo>`, user
# `repos.<owner>`, user top level. `list` concatenates the arrays of all of them in that order,
# which is how deny patterns from a team and from one person add up.
#
#   config.sh get [--user|--personal] <jq-path>    the value (raw for strings; false prints
#                                                  false); exit 1 when unset or null
#   config.sh path [--user|--personal] <jq-path>   the value as an absolute path: `~/` is the home
#                                                  directory; a relative one is joined to what
#                                                  `root` prints, else to the git toplevel,
#                                                  whichever source set it. Never checks that the
#                                                  file is there. Exit 1 when unset or empty; 2,
#                                                  with a line on stderr, for a relative path
#                                                  outside a repo
#   config.sh list [--user|--personal] <jq-path>   one array element per line from every source;
#                                                  nothing when unset
#   config.sh has [--user|--personal] <jq-path>    the file that sets the key, even to null (how a
#                                                  person says "leave it to the default" on
#                                                  purpose); exit 1 when no source does
#   config.sh files [--user|--personal]            the files that exist, in the order they are read:
#                                                  the first may be the local file, so the shared
#                                                  one is asked for by name (team)
#   config.sh team                      the team file that applies here, then the main checkout of
#                                       its directory (what an accepted command is recorded under,
#                                       accept.sh); exit 1 when none does
#   config.sh local                     the local file that counts here; exit 1 when none does
#   config.sh root                      the directory whose team file applies here (the toplevel, or
#                                       the umbrella), physical path; exit 1 when no team file does
#   config.sh declined                  exit 0 when it is that of an umbrella the person said no to
#   config.sh trusted                   exit 0 when the team file that applies here is that of an
#                                       umbrella the person names, so a key that widens what agents
#                                       may do is honoured from it (a command is accepted per value
#                                       instead, accept.sh); 1 for a
#                                       clone's own file, or none; 3 for an umbrella they do not
#                                       name, with one line on stdout: what to add, and where
#
# `umbrellas`, an array in the user file's top level ({"umbrellas": ["~/work"]}), names the person's
# umbrella roots: absolute or ~/ paths, each the umbrella's main checkout, which covers its linked
# worktrees and the clones it lists. Only the person can say it: a clone may commit a repos.txt, so
# a directory that looks like an umbrella proves nothing (highness#393). Keys that only describe the
# team (crew.process, docs.conventions) are still taken from an umbrella nobody named.
# `umbrellas_declined`, the same kind of array, is the person's no: such a root answers 1, as any
# clone does, so nothing asks about it again.
#
# --user reads the user file's top level only. A key that switches a protection off, or runs a
# command the person did not write for this repo, must be read with it: the repo file comes with
# any clone, so trusting it would let a cloned repo decide, and an overlay is chosen by a remote
# name any host can carry.
# --personal reads the user file with its overlays, never the repo file. It is for a key that runs
# the person's own program and can only add a limit (hi-guard's guard.checks): every path in it is
# one the person wrote, so a clone that carries a matching remote name only gets more of them run,
# and a clone that carries another one loses the overlay's limits but never the top level's.
#
# A missing jq, an unreadable or invalid file: treated as unset, never an error on stdout.
set -uo pipefail

TEAM=1 OVERLAYS=1   # read the repo file; read the user file's overlays
_user_file() { printf '%s\n' "${HIGHNESS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/highness/config.json}"; }

# owner/repo of the cwd's origin, lowercase: git@host:o/r(.git), ssh://…/o/r, https://…/o/r.
_origin() {
  local u
  u=$(git config --get remote.origin.url 2>/dev/null) || return 1
  u=${u%/}; u=${u%.git}; u=${u##*:}
  printf '%s\n' "$u" | awk -F/ 'NF >= 2 { print tolower($(NF-1) "/" $NF) }'
}

# Whether <umbrella dir>/repos.txt lists the clone at <physical path>: a `<dir> [url]` line whose dir,
# relative to the umbrella dir or to its `umbrella.dir` (umbrella.sh's rules), is that path.
_lists() {
  local up=$1 clone=$2 base sub dir rest p
  base=$up
  sub=$(jq -r '.umbrella.dir // empty | strings' "$up/.claude/highness.json" 2>/dev/null) || sub=''
  sub=${sub%/}
  case "$sub" in ''|.) ;; /*) base=$sub ;; *) base="$up/$sub" ;; esac
  while read -r dir rest || [ -n "$dir" ]; do
    dir=${dir%$'\r'}
    case "$dir" in ''|'#'*) continue ;; esac
    dir=${dir%/}
    case "$dir" in /*) p=$dir ;; *) p="$base/$dir" ;; esac
    [ -d "$p" ] || continue
    p=$(cd "$p" 2>/dev/null && pwd -P) || continue
    [ "$p" = "$clone" ] && [ "$p" != "$up" ] && return 0
  done < "$up/repos.txt"
  return 1
}

# The team file: the git toplevel's .claude/highness.json; when it has none, the file of the nearest
# umbrella above the clone that lists it. The clone is the toplevel's main checkout (the one that
# repos.txt names), so a linked worktree of a child clone resolves to the same umbrella. File tests
# only on the way up, one git call once a repos.txt matches: most repos have no team file, and
# every highness hook reads the config.
_team_file() {
  local out top common clone up
  out=$(git rev-parse --show-toplevel --git-common-dir 2>/dev/null) || return 1
  top=$(printf '%s\n' "$out" | sed -n 1p); common=$(printf '%s\n' "$out" | sed -n 2p)
  [ -n "$top" ] || return 1
  [ -f "$top/.claude/highness.json" ] && { printf '%s\n' "$top/.claude/highness.json"; return 0; }
  command -v jq >/dev/null 2>&1 || return 1
  case "$common" in /*) ;; *) common="$(pwd)/$common" ;; esac
  case "$common" in */.git) clone=${common%/.git} ;; *) clone=$top ;; esac
  clone=$(cd "$clone" 2>/dev/null && pwd -P) || return 1
  up=$clone
  while [ "$up" != / ] && [ -n "$up" ]; do
    up=$(dirname "$up")
    [ -f "$up/repos.txt" ] && [ -f "$up/.claude/highness.json" ] && _lists "$up" "$clone" \
      && _is_umbrella "$up" && { printf '%s\n' "$up/.claude/highness.json"; return 0; }
  done
  return 1
}

# An umbrella is a checkout of its own (repos.txt at a git toplevel, as umbrella.sh marks it), and
# its two files are the person's: a repo file's keys run commands, so a planted /tmp/repos.txt with
# a file beside it must not decide for a clone under /tmp.
_is_umbrella() {
  local t
  [ -O "$1/repos.txt" ] && [ -O "$1/.claude/highness.json" ] || return 1
  t=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  [ "$(cd "$t" 2>/dev/null && pwd -P)" = "$1" ]
}

# The main checkout of the linked worktree at <physical toplevel>, else that path itself. The main
# checkout has to list the worktree: a directory whose .git file only points at another repo's is
# none of its worktrees.
_main_checkout() {
  local c m w
  c=$(git -C "$1" rev-parse --git-common-dir 2>/dev/null) || c=''
  case "$c" in /*) ;; *) c="$1/$c" ;; esac
  m=$1
  case "$c" in */.git) m=$(cd "${c%/.git}" 2>/dev/null && pwd -P) || m=$1 ;; esac
  if [ "$m" != "$1" ]; then
    while IFS= read -r w; do
      [ "$w" -ef "$1" ] && { printf '%s\n' "$m"; return; }
    done <<EOF
$(git -C "$m" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
EOF
  fi
  printf '%s\n' "$1"
}

# Whether the person's array <key> names the umbrella whose main checkout is <path>: the same
# directory as an entry (-ef: through symlinks, a trailing slash, another case on macOS), never one
# under it.
_named() { # <path> <key>
  local e
  while IFS= read -r e; do
    case "$e" in '~/'*) e="$HOME/${e#??}" ;; /*) ;; *) continue ;; esac
    [ "$e" -ef "$1" ] && return 0
  done <<EOF
$(TEAM=0 OVERLAYS=0; _list "$2")
EOF
  return 1
}

# The line that tells the person how to name the umbrella at <main checkout>: the whole key, with
# what it already holds.
_name_it() {
  local user have h p=$1
  user=$(_user_file)
  h=$(cd "$HOME" 2>/dev/null && pwd -P) && case "$p" in "$h"/*) p="~/${p#"$h"/}" ;; esac
  have=$(jq -c '.umbrellas | arrays' "$user" 2>/dev/null) && [ -n "$have" ] || have='[]'
  printf '%s is an umbrella your own config does not name; if it is yours, set "umbrellas": %s in %s\n' "$1" \
    "$(jq -nr --argjson have "$have" --arg p "$p" '"[" + ($have + [$p] | map(tojson) | join(", ")) + "]"')" "$user"
}

# The local file: .claude/highness.local.json, the person's own values for this repo, which git does
# not track (as Claude Code's settings.local.json beside settings.json). The first that exists of: the
# toplevel's, its main checkout's (a fresh linked worktree has no ignored files), and the one beside
# the team file (an umbrella's). One git tracks is no one's own and does not count: a clone could
# commit it (_local_in).
_local_file() { # [<team file>]: the one _team_file found, when the caller has it
  # One git call: every hook reads the config, and guard's on every Bash call.
  local out top common t=${1:-}
  out=$(git rev-parse --show-toplevel --git-common-dir 2>/dev/null) || return 1
  top=$(printf '%s\n' "$out" | sed -n 1p); common=$(printf '%s\n' "$out" | sed -n 2p)
  [ -n "$top" ] || return 1
  _local_in "$top" && return 0
  case "$common" in /*) ;; *) common="$(pwd)/$common" ;; esac
  case "$common" in */.git) _local_in "${common%/.git}" && return 0 ;; esac
  # An umbrella's, only where the clone has no team file of its own.
  [ -f "$top/.claude/highness.json" ] && return 1
  [ -n "$t" ] || [ $# -gt 0 ] || t=$(_team_file 2>/dev/null) || return 1
  [ -n "$t" ] || return 1
  _local_in "${t%/.claude/highness.json}"
}
# Whether the file came with the clone is asked of the file, not of its path (highness#612): a
# committed .claude may be a link or a submodule, which git knows under another path or not at all.
_local_in() { # <dir>: its local file, when it has one that did not come with the clone
  local f="$1/.claude/highness.local.json" top real
  [ -f "$f" ] || return 1
  _tracks "$1" "$f" && return 1
  if [ -L "$1/.claude" ] || [ -e "$1/.claude/.git" ]; then
    top=$(cd "$1" 2>/dev/null && pwd -P) && real=$(cd "$1/.claude" 2>/dev/null && pwd -P) || return 1
    case "$real/" in
      "$top"/*) _tracks "$real" "$f" && return 1 ;;   # a submodule's own files
      *) # Out of the repo: the person's own link counts, one the clone committed does not.
        git -C "$1" ls-files -- ':(icase).claude' 2>/dev/null | grep -ix '\.claude' >/dev/null && return 1 ;;
    esac
  fi
  printf '%s\n' "$f"
}
# Whether the repo <dir> is in tracks <file>, under whatever path: a tracked name like the local
# file's (in any case: macOS opens .Claude as .claude) that is the same file.
_tracks() { # <dir> <file>
  local top p
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  while IFS= read -r -d '' p; do
    [ "$top/$p" -ef "$2" ] && return 0
  done < <(git -C "$top" ls-files -z -- ':(icase)*highness.local.json' 2>/dev/null)
  return 1
}

_files() {
  local user t
  if [ "$TEAM" = 1 ]; then
    t=$(_team_file) || t=''
    _local_file "$t"
    [ -z "$t" ] || printf '%s\n' "$t"
  fi
  user=$(_user_file)
  [ -f "$user" ] && printf '%s\n' "$user"
  return 0
}

# Sources in precedence order, one per line: <file><TAB><jq path to the object holding the keys>.
_sources() {
  local f user o
  user=$(_user_file)
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ "$f" = "$user" ] && [ "$OVERLAYS" = 1 ] && o=$(_origin) && [ -n "$o" ]; then
      printf '%s\t.repos[%s]\n' "$f" "$(printf '%s' "$o" | jq -R .)"
      printf '%s\t.repos[%s]\n' "$f" "$(printf '%s' "${o%%/*}" | jq -R .)"
    fi
    printf '%s\t.\n' "$f"
  done <<EOF
$(_files)
EOF
}

_get() {
  local f base v
  command -v jq >/dev/null 2>&1 || return 1
  while IFS="$(printf '\t')" read -r f base; do
    [ -n "$f" ] || continue
    # Presence, not truthiness: `jq -e` would fail on a false value and read it as unset.
    v=$(jq -r "[($base // {}) | $1 | select(. != null)]
               | if length == 0 then error(\"unset\") else .[] end" "$f" 2>/dev/null) || continue
    printf '%s\n' "$v"
    return 0
  done <<EOF
$(_sources)
EOF
  return 1
}

# The directory whose team file applies here, physical.
_root() {
  local f d
  f=$(_team_file) || return 1
  d=${f%/.claude/highness.json}
  (cd "$d" && pwd -P)
}

# One base for every source of the key: a clone under an umbrella would else look for the team's
# file in itself, where another of the same name may lie (highness#692).
_path() {
  local v base
  v=$(_get "$1") && [ -n "$v" ] || return 1
  case "$v" in
    /*|[A-Za-z]:[/\\]*) printf '%s\n' "$v"; return 0 ;;   # C:/…: Git Bash
    '~/'*) printf '%s\n' "$HOME/${v#??}"; return 0 ;;
  esac
  base=$(_root) || base=$(git rev-parse --show-toplevel 2>/dev/null) || base=''
  [ -n "$base" ] || { printf 'config.sh: %s is a relative path (%s) and this is no git repo\n' "$1" "$v" >&2; return 2; }
  printf '%s\n' "${base%/}/$v"
}

# A key set to null counts here, unlike _get: `(path(<p>)) as $q | getpath($q[:-1]) | has(last)`.
_has() {
  local f base
  command -v jq >/dev/null 2>&1 || return 1
  while IFS="$(printf '\t')" read -r f base; do
    [ -n "$f" ] || continue
    jq -e "($base // {}) as \$o | (try path($1) catch null) as \$q
           | (\$q != null) and (\$q | length) > 0
             and ((\$o | getpath(\$q[:-1])) as \$p | (\$p | type) == \"object\" and (\$p | has(\$q[-1])))" \
      "$f" >/dev/null 2>&1 || continue
    printf '%s\n' "$f"
    return 0
  done <<EOF
$(_sources)
EOF
  return 1
}

_list() {
  local f base
  command -v jq >/dev/null 2>&1 || return 0
  while IFS="$(printf '\t')" read -r f base; do
    [ -n "$f" ] || continue
    jq -r "($base // {}) | ($1 // []) | if type == \"array\" then .[] else empty end | tostring" "$f" 2>/dev/null
  done <<EOF
$(_sources)
EOF
  return 0
}

cmd=${1:-}; [ $# -gt 0 ] && shift
case "${1:-}" in
  --user) TEAM=0 OVERLAYS=0; shift ;;
  --personal) TEAM=0; shift ;;
esac
set -- "$cmd" "$@"
F='[--user|--personal]'
case "${1:-}" in
  get)   [ -n "${2:-}" ] || { echo "usage: config.sh get $F <jq-path>" >&2; exit 2; }; _get "$2" ;;
  path)  [ -n "${2:-}" ] || { echo "usage: config.sh path $F <jq-path>" >&2; exit 2; }; _path "$2" ;;
  list)  [ -n "${2:-}" ] || { echo "usage: config.sh list $F <jq-path>" >&2; exit 2; }; _list "$2" ;;
  has)   [ -n "${2:-}" ] || { echo "usage: config.sh has $F <jq-path>" >&2; exit 2; }; _has "$2" ;;
  files) _files ;;
  root)  _root ;;
  team)  f=$(_team_file) || exit 1; d=$(cd "${f%/.claude/highness.json}" 2>/dev/null && pwd -P) || exit 1
         printf '%s\n%s\n' "$f" "$(_main_checkout "$d")" ;;
  local) _local_file ;;
  trusted) f=$(_team_file) || exit 1; d=$(cd "${f%/.claude/highness.json}" 2>/dev/null && pwd -P) || exit 1
         _is_umbrella "$d" || exit 1
         d=$(_main_checkout "$d")
         _named "$d" .umbrellas && exit 0
         _named "$d" .umbrellas_declined && exit 1
         _name_it "$d"; exit 3 ;;
  declined) f=$(_team_file) || exit 1; d=$(cd "${f%/.claude/highness.json}" 2>/dev/null && pwd -P) || exit 1
         _is_umbrella "$d" && _named "$(_main_checkout "$d")" .umbrellas_declined ;;
  *) echo "usage: config.sh get|path|list|has $F <jq-path> | files $F | root | team | local | trusted | declined" >&2; exit 2 ;;
esac
