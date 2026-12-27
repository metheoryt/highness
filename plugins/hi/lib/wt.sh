#!/usr/bin/env bash
# lib/wt.sh — one workspace layer over Orca worktrees and plain git worktrees.
#
# A workspace is the home of one piece of work: a ticket, a review, or work without a ticket.
# Orca is a layer over git worktrees, so the two backends behave the same; with Orca the
# workspace also shows in the sidebar with its lineage. Every verb prints TSV rows (see
# `list`) or nothing, and one human announce line on stderr.
#
# Rules carried over from orca.sh and an earlier review-tree script, each learned the hard way:
#   * Read TSV with `cut -f`, never `IFS=$'\t' read`: sel/parent/session/key can be empty,
#     and TAB is IFS whitespace, so `read` shifts every column after an empty one.
#   * The POSIX path (col 1) and Orca's selector (col 2) are separate values. On a Windows
#     Orca runtime with the checkout in WSL, Orca speaks UNC paths that `git -C` rejects.
#   * Never emit or interpolate an empty path: `git -C ""` and a bare `path:` selector both
#     target the CURRENT directory, and removal carries --force.
#   * Never run a bare `orca` on Linux (the GNOME screen reader): the binary comes from
#     `orca.sh resolve`.
#   * Orca `worktree create` answering runtime_unavailable is listed before any retry: a
#     blind retry duplicates the worktree. Orca's own replay, `--retry-launch <operationId>`,
#     is for a create that launches an agent (`--agent`; without it Orca 1.4.272 answers
#     invalid_argument), and wt.sh creates bare trees, so the list stays (highness#70).
#   * Orca removal passes --run-hooks, or the repo's archive hook (test-DB teardown) is
#     skipped. Success is judged by the filesystem, never by `ok`.
#
# Records live in <git-common-dir>/hi/ (shared by every worktree, never staged): <KEY>.md for a
# ticket, review-<n>.md, work-<slug>.md. A record is `field: value` lines; the last one wins
# and an empty value means unset. Orca's --comment is a one-line mirror, never read back.
# A record that exists only in <git-common-dir>/us/ (written by an older tool) is read from
# there; the first write copies it into hi/, so nothing it held is lost, and every write
# goes to hi/.
#
# `--repo <path>` (before the verb) runs the verb as if from <path>: how a session in an
# umbrella repo (umbrella.sh) works on one of its nested clones. The "this session is inside
# it" guards still read the caller's own cwd. `create` refuses in an umbrella itself unless
# given --umbrella: a change to a nested clone belongs in that clone's workspace, and only a
# change to the umbrella's own files (repos.txt, its docs) takes a workspace of the umbrella.
# A nested clone's workspace made from a workspace of the umbrella records it as `umbrella:`
# (a parent must be of the same repo), so the umbrella's task can find its nested trees.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ORCA_SH="$HERE/orca.sh"
# hi_path: one spelling of a path (symlinks resolved; C:/… on Git Bash, where `pwd` says /c/…
# and git and Orca say C:/…, highness#326). MAIN, every row's path and Orca's own are in it, so
# an equality between two of them holds whoever spelled the path.
. "$HERE/paths.sh"
. "$HERE/screen.sh"   # screen_question, screen_say: the confirm form on a screen, and its name; orca_terminal
. "$HERE/ws.sh"       # WS_PATH: a ticket's facts' `workspace` as a path (jq)
. "$HERE/hi-lib.sh"   # timed
. "$HERE/ignored.sh"  # ws_unknown: an ignored file that would be lost with the workspace
. "$HERE/wt-sweep.sh" # cmd_sweep: the workspaces whose work has landed go
. "$HERE/wt-begun.sh" # cmd_begun: begun work left lying gets an entry of the register
SS_SH="$HERE/session-state.sh"
NL='
'
UMBRELLA_SH="$HERE/umbrella.sh"
CLAUDE=${HI_CLAUDE:-claude}
ORCA=''
BACKEND=''
REPO_SEL=''
ORCA_DOWN=''

say() { printf 'wt: %s\n' "$*" >&2; }

usage() {
  cat >&2 <<'U'
usage: wt.sh [--repo PATH] <verb> …   (--repo: run as if from PATH, e.g. a clone in an umbrella)
       wt.sh rec get|set (--ticket K|--review N|--work S) <field> [<value> [<field> <value>]…]
       wt.sh list [--state]
       wt.sh find --branch B | --ticket K | --review N | --work S | --path P
U
  _create_usage '       '
  cat >&2 <<'U'
       wt.sh dispatch <path> --brief <file> [--name N] [--resume ID] [--config-dir D] [--pretool CMD]
                    (a live agent session there gets the brief; else a new terminal;
                    the main checkout: always a new terminal, a new session or --resume;
                    exit 3: that session is mid-turn, or already runs in the main checkout;
                    exit 5: typed into it, but not seen taken — look before resending;
                    exit 6: the new session opened on a dialog, e.g. folder trust — answer it)
       wt.sh land [<path>] [--test CMD]   (merge origin/<trunk>, test, check, fast-forward and push
                    the trunk; loops while the trunk moves. CMD default: config land.test;
                    refused when config land.via is pr)
       wt.sh sweep [--all] [--dry-run]   (every workspace whose work has landed goes, never by force; the
                    rest stays, each with its reason. --all: of every repo known on this machine.
                    --dry-run: only says what would go and why. One row each; see wt-sweep.sh)
       wt.sh begun [--all] [--dry-run] | --list | --drop <id>   (begun work that went quiet: uncommitted
                    changes, unlanded commits, your open pull requests. Each gets an entry of the register;
                    nothing else is touched. --list: the open ones; --drop: you give one up. See wt-begun.sh)
       wt.sh remove-if-safe <path> [--no-pr] | remove <path>
                (remove-if-safe never forces; --no-pr: work that ended with no pull request may go)
                (remove* take a workspace's path, or its folder or name when that names one;
                    a broken one, its `.git` gone: remove clears git's record and keeps the
                    folder; the other remove verbs, create, dispatch (exit 1) and land
                    (exit 3) refuse it; find warns on stderr)
       wt.sh review-head --pr N --base-ref B | waiting
       wt.sh trust [--config-dir D] [--grant | --dry-run]   (is the main checkout trusted in D's
                    Claude config, so a new workspace's session opens on no folder-trust dialog? exit 1:
                    no — ask the person; --grant records their yes; --dry-run writes nothing. See cmd_trust)
       wt.sh trust --here [--from D1] --config-dir D   (this directory's own trust, copied into D's
                    config for a session that moves there; never made)
exit: 0 ok · 1 not found or failed · 2 usage, not in a git work tree, or create in an umbrella
      · 3 refused (remove-if-safe; dispatch: a session is mid-turn there; land: land.via is pr, a dirty main checkout, a broken or review tree, no test command) · 4 removed, but the directory survived
      · 5 dispatch: the brief was typed into a live session, but no turn start was seen
      · 6 dispatch: the new session shows a dialog (folder trust, a permission) nobody answers
U
  exit 2
}

# MAIN: the main checkout (physical path). COMMON: the absolute git common dir. STORE: the
# record store; LEGACY: the older store it falls back to. REPO: the main checkout's basename
# (git-backend folder root).
_repo() {
  local top common first
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [ -n "$top" ] || return 1
  common=$(cd "$top" && git rev-parse --git-common-dir 2>/dev/null) || return 1
  [ -n "$common" ] || return 1
  case "$common" in /*) ;; *) common="$top/$common" ;; esac
  [ -d "$common" ] && COMMON=$(hi_path "$common") || return 1
  first=$(git -C "$top" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
  [ -n "$first" ] || return 1
  [ -d "$first" ] && MAIN=$(hi_path "$first") || return 1
  [ -n "$MAIN" ] || return 1
  # MAINP: the shell's own spelling (`pwd -P`, /c/… on Git Bash), for what Claude Code reads:
  # its folder-trust keys and deny rules take the path as a session there spells it.
  MAINP=$(cd "$MAIN" 2>/dev/null && pwd -P) || MAINP=$MAIN
  STORE="$COMMON/hi"
  LEGACY="$COMMON/us"
  REPO=${MAIN##*/}
}

_valid_id() {
  case "$1" in
    ticket) printf '%s' "$2" | grep -E '^([A-Za-z][A-Za-z0-9]*-[0-9]+|[a-z0-9][a-z0-9._-]*#[0-9]+)$' >/dev/null ;;
    review) case "$2" in ''|*[!0-9]*) return 1 ;; esac ;;
    work)   printf '%s' "$2" | grep -E '^[a-z0-9][a-z0-9-]*$' >/dev/null ;;
    *) return 1 ;;
  esac
}

# _id_rule <kind>: _valid_id's rule for that kind, in words for an error message. Keep in step.
_id_rule() {
  case "$1" in
    ticket) printf '%s' '^[A-Za-z][A-Za-z0-9]*-[0-9]+$ or <repo>#<n> (a ticket key, e.g. AB-123 or app#16)' ;;
    review) printf '%s' '^[0-9]+$ (a PR number)' ;;
    work)   printf '%s' '^[a-z0-9][a-z0-9-]*$ (lowercase letters, digits and dashes; no dots)' ;;
  esac
}

# _id_opt <--ticket|--review|--work> <value>: sets KIND and ID (the caller declares them local).
_id_opt() {
  case "${1:-}" in
    --ticket) KIND=ticket ;;
    --review) KIND=review ;;
    --work)   KIND=work ;;
    *) return 2 ;;
  esac
  ID="${2:-}"
  _valid_id "$KIND" "$ID" || return 2
}

_valid_field() {
  case "${1:-}" in
    ''|*[!a-z_]*) say "rec: bad field name [${1:-}]"; return 2 ;;
  esac
}

_rec_name() {
  case "$1" in
    ticket) printf '%s.md' "$2" ;;
    review) printf 'review-%s.md' "$2" ;;
    work)   printf 'work-%s.md' "$2" ;;
    *) return 1 ;;
  esac
}

# _rec_file <kind> <id>: the record to READ — hi/'s, else the older store's when only it has one.
_rec_file() {
  local n
  n=$(_rec_name "$1" "$2") || return 1
  if [ ! -f "$STORE/$n" ] && [ -f "$LEGACY/$n" ]; then printf '%s/%s' "$LEGACY" "$n"
  else printf '%s/%s' "$STORE" "$n"; fi
}

# _rec_files: every record file to read, one per line: all of hi/, then each of the older store
# whose name hi/ lacks.
_rec_files() {
  local f
  for f in "$STORE"/*.md; do [ -f "$f" ] && printf '%s\n' "$f"; done
  for f in "$LEGACY"/*.md; do [ -f "$f" ] && [ ! -f "$STORE/${f##*/}" ] && printf '%s\n' "$f"; done
  return 0
}

# _rec_get <kind> <id> <field>: prints the last value; exit 1 when absent or empty.
_rec_get() {
  local f v
  f=$(_rec_file "$1" "$2") || return 1
  [ -f "$f" ] || return 1
  v=$(awk -v k="$3: " 'index($0, k) == 1 { v = substr($0, length(k) + 1) } END { print v }' "$f")
  [ -n "$v" ] || return 1
  printf '%s\n' "$v"
}

# _rec_set <kind> <id> <field> <value> [<field> <value>]…: one append to hi/. A record only
# the older store has is copied first — its `field: value` lines, the rest of such a file
# (prose, headings) is not a record's.
_rec_set() {
  local kind="$1" id="$2" body='' f n nl='
'
  shift 2
  while [ $# -ge 2 ]; do
    _valid_field "$1" || return 2
    case "$2" in *"$nl"*) say 'rec: a value must be one line'; return 2 ;; esac
    body="$body$1: $2$nl"
    shift 2
  done
  [ $# -eq 0 ] || { say 'rec set: fields come in <field> <value> pairs'; return 2; }
  [ -n "$body" ] || { say 'rec set: nothing to set'; return 2; }
  mkdir -p "$STORE" || return 1
  n=$(_rec_name "$kind" "$id") || return 1
  f="$STORE/$n"
  if [ ! -f "$f" ]; then
    printf '# hi %s %s\n' "$kind" "$id" > "$f" || return 1
    [ -f "$LEGACY/$n" ] && { grep -E '^[a-z_]+: ' "$LEGACY/$n" >> "$f" || true; }
  fi
  printf '%s' "$body" >> "$f" || return 1
}

# Lowercase ASCII, runs of anything else → '-', trimmed, at most $2 (default 40) characters.
_slugify() {
  printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]' |
    LC_ALL=C sed 's/[^a-z0-9][^a-z0-9]*/-/g; s/^-*//; s/-*$//' | cut -c1-"${2:-40}" | sed 's/-*$//'
}

# The folder name of a ticket: the dashed key, then the slug of the title. The title is what
# follows "<key> · " in the name; a name that already starts with the key in any spelling
# ("x-1-foo", "x#1 foo") has that prefix dropped, so the key is not written twice.
_ticket_slug() {
  local dkey kslug part
  dkey=$(printf '%s' "$1" | tr '#' '-')
  kslug=$(_slugify "$dkey" 1000)
  part=$(_slugify "${2#* · }" 1000)
  case "$part" in
    "$kslug")   part='' ;;
    "$kslug"-*) part=${part#"$kslug"-} ;;
  esac
  part=$(_slugify "$part")
  printf '%s-%s' "$dkey" "$part"
}

cmd_rec() {
  local op="${1:-}" KIND ID
  [ $# -gt 0 ] && shift
  _id_opt "${1:-}" "${2:-}" || { say 'rec: need --ticket <KEY> | --review <n> | --work <slug> with a valid value'; return 2; }
  shift 2
  case "$op" in
    get) [ $# -eq 1 ] || { say 'rec get: exactly one <field>'; return 2; }
         _valid_field "$1" || return 2
         _rec_get "$KIND" "$ID" "$1" ;;
    set) _rec_set "$KIND" "$ID" "$@" ;;
    *) usage ;;
  esac
}

# _col <row> <n>: one field of a TSV row.
_col() { printf '%s\n' "$1" | cut -f"$2"; }

# Orca when it is reachable AND this repo is registered with it; git otherwise.
# HI_WT_BACKEND=git forces git; HI_WT_BACKEND=orca fails (exit 1) when Orca is unusable.
_backend() {
  [ -n "$BACKEND" ] && return 0
  BACKEND=git; REPO_SEL=''; ORCA=''
  case "${HI_WT_BACKEND:-}" in
    git) return 0 ;;
    orca|'') ;;
    *) say 'HI_WT_BACKEND must be git or orca'; exit 2 ;;
  esac
  local why
  why=$(bash "$ORCA_SH" available 2>/dev/null)
  case "$why" in outdated:*) say "${why#outdated: } (using plain git worktrees until then)" ;; esac
  if [ "$why" = ok ]; then
    REPO_SEL=$(bash "$ORCA_SH" repo-selector "$MAIN" 2>/dev/null) || REPO_SEL=''
    ORCA=$(bash "$ORCA_SH" resolve 2>/dev/null) || ORCA=''
    if [ -n "$REPO_SEL" ] && [ -n "$ORCA" ]; then BACKEND=orca; else REPO_SEL=''; ORCA=''; fi
  fi
  if [ "${HI_WT_BACKEND:-}" = orca ] && [ "$BACKEND" != orca ]; then
    say 'HI_WT_BACKEND=orca, but Orca is not available for this repo'; return 1
  fi
  return 0
}

# path<TAB>head<TAB>short-branch for every worktree except the first (the main checkout).
_git_rows() {
  git -C "$MAIN" worktree list --porcelain 2>/dev/null | awk '
    function out() { if (n > 1 && p != "") printf "%s\t%s\t%s\n", p, h, b }
    /^worktree / { out(); n++; p = substr($0, 10); h = ""; b = ""; next }
    /^HEAD /     { h = substr($0, 6); next }
    /^branch /   { b = substr($0, 8); sub(/^refs\/heads\//, "", b); next }
    END          { out() }' | _norm1
}

# _broken <path>: the folder is there but its `.git` is not, so git cannot read it (git marks the
# record `prunable`; a locked one not even that). No git runs inside such a folder: from one that
# sits in another repo's tree it would answer for that repo (highness#523).
_broken() { [ -d "$1" ] && [ ! -e "$1/.git" ]; }

# _broken_text <path>: what is wrong with a broken workspace and the two ways out, in one sentence.
_broken_text() {
  local q; q=$(_q "$1")
  printf '%s\n' "broken: its .git file is gone, so what is in it cannot be checked. \`git worktree repair $q\` in the main checkout brings it back; \`wt.sh remove $q\` clears git's record and leaves the folder"
}

# _refuse_broken <verb> <path>: exit 0, with the reason said, when the workspace is broken. A verb
# that works in a workspace asks this right after it finds the row, before any git runs there: in a
# folder inside another repo that git would read and change the other repo (highness#531).
_refuse_broken() {
  _broken "$2" || return 1
  say "$1: $2 is $(_broken_text "$2")"
}

# _broken_above <dir>: the broken workspace <dir> stands in, or exit 1. Git run there climbs past
# it to the checkout around it, if any. A checkout nearer to <dir> is the one it stands in.
_broken_above() {
  local d rows
  d=$(hi_path "$1"); rows=$(_git_rows | cut -f1)
  while [ -n "$d" ] && [ ! -e "$d/.git" ]; do
    printf '%s\n' "$rows" | grep -Fx -- "$d" >/dev/null && { printf '%s\n' "$d"; return 0; }
    case "$d" in */*) d=${d%/*} ;; *) return 1 ;; esac
  done
  return 1
}

# _prune_missing <path>: drop git's record of the worktree at <path> (as hi_path spells it) when its directory
# is gone. Never of another: its folder may be back tomorrow (a disk not mounted), and with no record its staged
# files and a detached HEAD's commits have no name. `git worktree prune` drops them all, broken ones too. A
# locked record stays: `remove --force` refuses it, as prune skips it.
_prune_missing() {
  local l p
  l=$(git -C "$MAIN" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
  while IFS= read -r p; do
    [ -n "$p" ] && [ ! -e "$p" ] && [ "$(hi_path "$p")" = "$1" ] &&
      git -C "$MAIN" worktree remove --force "$p" >/dev/null 2>&1
  done <<EOF
$l
EOF
  return 0
}

# _drop_record <path>: delete git's record of the worktree at <path> and nothing else (git has no
# verb for one broken tree). Exit 1: no record names it, or it could not be deleted; 2: locked; 3: a
# submodule's repository in it holds work that is nowhere else, or cannot be read (DROP_KEPT says which).
DROP_KEPT=''
_drop_record() {
  local e g d
  DROP_KEPT=''   # of an earlier look
  for e in "$COMMON"/worktrees/*; do
    [ -f "$e/gitdir" ] || continue
    g=$(sed -n 1p "$e/gitdir"); case "$g" in /*|?:*) ;; *) g="$e/$g" ;; esac
    d=${g%/.git}
    [ -d "$d" ] && [ "$(hi_path "$d")" = "$1" ] || continue
    [ ! -e "$e/locked" ] || return 2
    DROP_KEPT=$(_sub_unpushed "$e/modules"); [ -z "$DROP_KEPT" ] || return 3
    rm -rf "$e"; [ ! -e "$e" ]; return
  done
  return 1
}

# _sub_unpushed <a worktree record's modules dir>: what keeps it: the first submodule whose repository
# there has work no remote has (_only_here), or cannot be read. git keeps a worktree's submodule
# repositories in its record, so they go with it (highness#613).
_sub_unpushed() {
  local h m out
  [ -d "$1" ] || return 0
  find "$1" -type f -name HEAD 2>/dev/null | sort | while IFS= read -r h; do
    m=${h%/HEAD}
    [ -d "$m/objects" ] || continue
    out=$(_only_here "$m") || { printf 'the repository of its submodule %s cannot be read (%s)\n' "${m#"$1/"}" "$m"; break; }
    [ -z "$out" ] || { printf 'its submodule %s has commits, a tag or a stash that no remote has, kept only in %s\n' "${m#"$1/"}" "$m"; break; }
  done
}

# _only_here <git dir>: a commit of that repository no remote branch has, on its HEAD, a branch, the stash
# or a tag origin does not have the same. Exit 1: it cannot be read.
_only_here() {
  local g st out has
  g=(git --git-dir="$1" --work-tree="$1")   # the work tree its config names may be gone by now
  st="$("${g[@]}" rev-parse --verify --quiet HEAD 2>/dev/null) $("${g[@]}" rev-parse --verify --quiet refs/stash 2>/dev/null)"   # no HEAD when unborn
  # git only warns of a damaged ref and leaves it out, so any other word than a commit is "cannot be read".
  out=$("${g[@]}" rev-list -n 1 $st --branches --tags --not --remotes 2>&1) || return 1
  case "$out" in *[!0-9a-f]*) return 1 ;; '') return 0 ;; esac
  out=$("${g[@]}" rev-list -n 1 $st --branches --not --remotes 2>/dev/null) || return 1
  [ -z "$out" ] || { printf '%s\n' "$out"; return 0; }
  # A fetched tag may point at a commit no remote branch has. With no answer, it counts as only here.
  has=$(GIT_TERMINAL_PROMPT=0 timed 60 "${g[@]}" ls-remote --tags origin 2>/dev/null </dev/null) || has=''
  st=$({ printf '%s\n\n' "$has"; "${g[@]}" for-each-ref --format='%(objectname)%09%(refname)' refs/tags 2>/dev/null; } \
    | awk '!mine && $0 == "" { mine = 1; next } !mine { has[$0] = 1; next } !($0 in has) { print $1 }')
  for st in $st; do
    out=$("${g[@]}" rev-list -n 1 "$st" --not --remotes 2>/dev/null) || return 1
    [ -z "$out" ] || { printf '%s\n' "$out"; return 0; }
  done
}

# _norm1: the first tab-separated column of each line on stdin, as hi_path spells it.
_norm1() {
  local p rest t=$'\t'
  while IFS= read -r p; do
    case "$p" in *"$t"*) rest=${p#*"$t"}; p=${p%%"$t"*} ;; *) rest='' ;; esac
    [ -n "$p" ] && [ -e "$p" ] && p=$(hi_path "$p")
    if [ -n "$rest" ]; then printf '%s\t%s\n' "$p" "$rest"; else printf '%s\n' "$p"; fi
  done
}

# _siblings: Orca's rows for this repo (path<TAB>branch<TAB>id), the path in hi_path's spelling.
_siblings() { bash "$ORCA_SH" siblings "$REPO_SEL" 2>/dev/null | _norm1; }

# workspace-path<TAB>kind<TAB>key for every record that names a workspace.
_rec_index() {
  local f b kind key ws
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    b=${f##*/}; b=${b%.md}
    case "$b" in
      *.log)    continue ;;
      review-*) kind=review; key=${b#review-} ;;
      work-*)   kind=work;   key=${b#work-} ;;
      *)        kind=ticket; key=$b ;;
    esac
    ws=$(awk 'index($0, "workspace: ") == 1 { v = substr($0, 12) } END { print v }' "$f")
    [ -n "$ws" ] && printf '%s\t%s\t%s\n' "$ws" "$kind" "$key"
  done <<EOF | _norm1   # a record written before hi_path (Git Bash's /c/…) still meets its row
$(_rec_files)
EOF
  return 0
}

# _infer <path> <branch>: kind and key for a workspace no record names. Prints kind<TAB>key.
_infer() {
  local folder=${1##*/} last k r l n
  case "$folder" in
    review-[0-9]*|*-review-[0-9]*)
      k=${folder##*review-}
      case "$k" in *[!0-9]*) ;; *) printf 'review\t%s\n' "$k"; return ;; esac ;;
  esac
  last=${2##*/}
  # <repo>-<n> is the folder spelling of the GitHub Issues key <repo>#<n> (_ticket_slug), and a
  # branch named like the folder carries it: x/app-13-slug is app#13, not a Jira key APP-13
  # (highness#70). Read first, so a repo name with a dash (my-app-13) is matched whole.
  r=$(printf '%s' "$REPO" | LC_ALL=C tr '[:upper:]' '[:lower:]')
  l=$(printf '%s' "$last" | LC_ALL=C tr '[:upper:]' '[:lower:]')
  case "$l" in
    "$r"-[0-9]*)
      n=${l#"$r"-}; n=${n%%[!0-9]*}
      case "${l#"$r"-"$n"}" in
        ''|-*|_*) _valid_id ticket "$r#$n" && { printf 'ticket\t%s\n' "$r#$n"; return; } ;;
      esac ;;
  esac
  k=$(printf '%s' "$last" | sed -n 's/^\([A-Za-z][A-Za-z0-9]*-[0-9][0-9]*\).*/\1/p' | LC_ALL=C tr '[:lower:]' '[:upper:]')
  if [ -n "$k" ]; then printf 'ticket\t%s\n' "$k"; return; fi
  # A <repo>#<n> key rides the branch as a bare number (<n>-<slug>), and a number alone says
  # nothing: release/2026-notes is not issue 2026, even when that issue has a record. So such a
  # tree is a ticket only when hi's own record ties it: the record names this path (_rows reads
  # that before _infer), or the branch create recorded is this tree's branch (highness#12).
  k=$(_issue_key "$2") && { printf 'ticket\t%s\n' "$k"; return; }
  printf 'work\t%s\n' "$folder"
}

# _issue_key <branch>: the <repo>#<n> key whose record's `branch` is <branch>; exit 1 when none
# or more than one is. Records written before create stored `branch` have none: their tree is a
# ticket only while the record names its path.
_issue_key() {
  local f b hit='' n=0
  [ -n "$1" ] || return 1
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    b=${f##*/}; b=${b%.md}
    case "$b" in *'#'[0-9]*) ;; *) continue ;; esac
    _valid_id ticket "$b" || continue
    [ "$(_rec_get ticket "$b" branch 2>/dev/null)" = "$1" ] || continue
    hit=$b; n=$((n + 1))
  done <<EOF
$(_rec_files)
EOF
  [ "$n" -eq 1 ] || return 1
  printf '%s' "$hit"
}

# _rec_owns <kind> <key> <path>: may <path>'s row read that key's record? A record is per key and
# names one workspace: yes when it names <path>, or names no live tree (an inferred tree, one made
# outside wt.sh). No when it names another live tree of the same key — an old, landed tree
# beside a new one would borrow the new one's name, session and base.
_rec_owns() {
  local ws
  ws=$(_rec_get "$1" "$2" workspace 2>/dev/null) || return 0
  [ "$ws" = "$3" ] || [ ! -d "$ws" ]
}

_rows() {
  local idx omap line p h b hit kind key name parent session sel backend
  _backend || return 1
  idx=$(_rec_index)
  omap=''
  if [ "$BACKEND" = orca ]; then
    omap=$(_siblings | cut -f1,3)
  fi
  _git_rows | while IFS= read -r line; do
    p=$(_col "$line" 1); h=$(_col "$line" 2); b=$(_col "$line" 3)
    [ -n "$p" ] && [ -d "$p" ] || continue
    hit=$(printf '%s\n' "$idx" | awk -F'\t' -v p="$p" '$1 == p { if (!f++) print $2 "\t" $3 }')
    name=${p##*/}; parent=''; session=''
    if [ -n "$hit" ]; then
      kind=$(_col "$hit" 1); key=$(_col "$hit" 2)
      name=$(_rec_get "$kind" "$key" name 2>/dev/null) || name=${p##*/}
      parent=$(_rec_get "$kind" "$key" parent 2>/dev/null) || parent=''
      session=$(_rec_get "$kind" "$key" session 2>/dev/null) || session=''
    else
      hit=$(_infer "$p" "$b"); kind=$(_col "$hit" 1); key=$(_col "$hit" 2)
      if _rec_owns "$kind" "$key" "$p"; then
        name=$(_rec_get "$kind" "$key" name 2>/dev/null) || name=${p##*/}
        parent=$(_rec_get "$kind" "$key" parent 2>/dev/null) || parent=''
        session=$(_rec_get "$kind" "$key" session 2>/dev/null) || session=''
      fi
    fi
    sel=$(printf '%s\n' "$omap" | awk -F'\t' -v p="$p" '$1 == p { if (!f++) print $2 }')
    backend=git; [ -n "$sel" ] && backend=orca
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$p" "$sel" "$b" "$h" "$kind" "$key" "$name" "$parent" "$session" "$backend"
  done
}

# _find <--branch|--ticket|--review|--work|--path> <value>: the first matching row, or exit 1.
_find() {
  local by="${1:-}" v="${2:-}" phys='' ws='' hit
  [ -n "$v" ] || { say "find: $by needs a value"; return 2; }
  case "$by" in
    --branch) v=${v#refs/heads/} ;;
    --path)   phys=''; [ -d "$v" ] && phys=$(hi_path "$v") ;;
    --ticket|--review|--work) ws=$(_rec_get "${by#--}" "$v" workspace 2>/dev/null) || ws=''
      [ -n "$ws" ] && [ -d "$ws" ] && ws=$(hi_path "$ws") ;;
    *) say "find: unknown flag $by"; return 2 ;;
  esac
  # By key, the workspace the record names wins over another tree of the same key.
  hit=$(_rows | awk -F'\t' -v by="$by" -v v="$v" -v phys="$phys" -v ws="$ws" '
    done { next }
    (by == "--branch" && $3 == v) ||
    (by == "--path"   && ($1 == v || (phys != "" && $1 == phys))) { print; done = 1; next }
    ("--" $5 == by && $6 == v) {
      if (ws != "" && $1 == ws) { print; done = 1; next }
      if (first == "") first = $0 }
    END { if (!done && first != "") print first }')
  [ -n "$hit" ] || return 1
  printf '%s\n' "$hit"
}

# find still answers with a broken workspace, so it can be located, and says so.
cmd_find() {
  local row rc
  row=$(_find "$@"); rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  printf '%s\n' "$row"
  _refuse_broken find "$(_col "$row" 1)"
  return 0
}

cmd_list() {
  case "${1:-}" in
    '') _rows ;;
    --state) _rows_state ;;
    *) usage ;;
  esac
}

# The Orca worktree selector for a row's sel (Orca id) and path. `id:` is the form measured to
# work; every caller passes both values so a switch to `path:` is one line.
_osel() { printf 'id:%s' "$1"; }

# Does <branch> carry <KEY> as a whole token in its last path segment? (orca.sh's rule.)
_carries_key() {
  local last=${1##*/} k=$2
  case "$k" in *'#'*) k=${k##*#} ;; esac   # <repo>#<n> rides the branch as <n>
  case "$last" in "$k"|"$k"-*|"$k"_*) return 0 ;; esac
  return 1
}

# The worktree setup (worktree-setup.sh: local config links, the repo's committed
# setup and its local delegate), the same on both backends. Never blocks creation.
_setup() {
  local s="${HI_WT_SETUP:-$HERE/worktree-setup.sh}"
  if [ -f "$s" ]; then
    say "setup: $s"
    # HI_SETUP_NOTE: nobody works in it yet, so what appears meanwhile is the setup's own (ignored.sh).
    (cd "$1" && HI_SETUP_NOTE=1 bash "$s") >&2 || say "setup exited $? (non-fatal)"
  else
    say "setup: no script at $s — skipped"
  fi
}

# Git backend. Reads the caller's locals; sets WT (and leaves SEL empty).
_create_git() {
  local out
  WT="${HI_WT_ROOT:-$HOME/wt}/$REPO/$slug"
  mkdir -p "${WT%/*}" || return 1
  # An empty leftover directory is cleared; anything else is refused, never deleted: a
  # library does not remove a directory whose contents it cannot account for.
  [ -d "$WT" ] && rmdir "$WT" 2>/dev/null
  if [ -e "$WT" ]; then
    say "$WT already exists and is not empty — refusing to reuse or delete it; move it away and re-run"
    return 1
  fi
  if [ "$kind" = review ]; then
    out=$(git -C "$MAIN" worktree add --detach "$WT" "$detach" 2>&1)
  elif [ -n "$adopt" ]; then
    out=$(_twice git -C "$MAIN" fetch --quiet origin "$adopt" 2>&1) || { say "git fetch origin $adopt failed: $out"; return 1; }
    if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$adopt"; then
      out=$(git -C "$MAIN" worktree add "$WT" "$adopt" 2>&1)
    else
      out=$(git -C "$MAIN" worktree add --track -b "$adopt" "$WT" "origin/$adopt" 2>&1)
    fi
  elif git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch"; then
    out=$(git -C "$MAIN" worktree add "$WT" "$branch" 2>&1)
  elif git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    # Only on origin: track it, never start a second branch of that name at the base.
    out=$(git -C "$MAIN" worktree add --track -b "$branch" "$WT" "origin/$branch" 2>&1)
  else
    out=$(git -C "$MAIN" worktree add -b "$branch" "$WT" "$base" 2>&1)
  fi || { say "git worktree add failed: $out"; WT=''; return 1; }
}

# _land_orca: checks a fresh Orca tree is where the kind wants it, or moves it there. A new
# ticket or work branch is named at creation (`--branch`, _create_orca); an existing branch
# and an adopted origin branch are switched to here, and a review is detached. Reads
# _create_orca's locals (kind key branch adopt detach slug target WT MAIN auto named). 1 on failure.
_land_orca() {
  if [ -n "$named" ]; then
    [ "$auto" = "$branch" ] && return 0
    say "create: Orca put the tree on [$auto], not $branch"; return 1
  fi
  case "$kind" in
    ticket)
      if [ -n "$adopt" ]; then
        bash "$ORCA_SH" land-branch "$WT" --adopt "$adopt" --key "$key" || return 1
      else
        git -C "$WT" switch --quiet "$branch" || return 1
        [ -n "$auto" ] && git -C "$MAIN" branch -d "$auto" >/dev/null 2>&1
      fi ;;
    review)
      git -C "$WT" switch --detach --quiet "$detach" || return 1
      case "$auto" in
        '') ;;
        "$slug"|*/"$slug") git -C "$MAIN" branch -D "$auto" >/dev/null 2>&1 || say "could not delete Orca's branch $auto" ;;
        *) say "Orca put the tree on [$auto], not */$slug — leaving that branch alone" ;;
      esac ;;
  esac
  return 0
}

# Orca backend. `--setup skip`: wt.sh runs the setup itself on both backends.
# Reads the caller's locals; sets WT (POSIX) and SEL (Orca id, verbatim).
_create_orca() {
  local target js rc err errf code line auto had new named=''
  target=$base; [ "$kind" = review ] && target=$detach
  # A branch that does not exist yet is named at creation. An existing one is switched to
  # after (_land_orca): Orca reuses it only when it sits at the base, and otherwise cuts
  # `<name>-2` beside it (measured on Orca 1.4.252). A branch only on origin counts as taken
  # too (Orca 1.4.272): cmd_create turns a ticket's into --adopt; a work one is refused here.
  case "$kind" in ticket|work)
    [ -z "$adopt" ] && ! git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch" &&
      ! git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$branch" && named=$branch ;;
  esac
  if [ "$kind" = work ] && [ -z "$named" ]; then
    say "create: $branch already exists; pick another --branch"; return 1
  fi
  set -- worktree create --repo "$REPO_SEL" --name "$slug" --base-branch "$target" \
         --setup skip --comment "hi:$kind $key" --json
  [ -n "$named" ] && set -- "$@" --branch "$named"
  # Always an explicit parent (cmd_create guarantees psel): with no lineage flag Orca guesses from
  # the caller's worktree, and --no-parent is what left trees orphaned in the sidebar.
  set -- "$@" --parent-worktree "$(_osel "$psel" "$parent")"
  # What is there already, from git: an answer lost on the way must not turn one of these into the new tree.
  had=$(git -C "$MAIN" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' | _norm1 |
        while IFS= read -r line; do [ ! -d "$line" ] || printf '%s\n' "$line"; done) && [ -n "$had" ] || {
    say 'create: git cannot list the worktrees of this repo'; return 1; }
  errf=$(mktemp "${TMPDIR:-/tmp}/wt-create.XXXXXX") || return 1
  js=$("$ORCA" "$@" 2>"$errf"); rc=$?
  err=$(tr '\n' ' ' < "$errf" | cut -c1-200); rm -f "$errf"
  # Success is keyed on `ok`, never on rc: Orca answers a failed create with exit 1 AND a
  # well-formed {"ok":false,"error":{…}} on stdout, which carries the reason.
  if [ -n "$js" ] && [ "$(printf '%s' "$js" | jq -r '.ok // false' 2>/dev/null)" = true ]; then
    WT=$(bash "$ORCA_SH" posix "$(printf '%s' "$js" | jq -r '.result.worktree.path // ""' 2>/dev/null)")
    SEL=$(printf '%s' "$js" | jq -r '.result.worktree.id // ""' 2>/dev/null)
  else
    code=$(printf '%s' "$js" | jq -r '.error.code // empty' 2>/dev/null)
    if [ "$code" != runtime_unavailable ]; then
      say "orca worktree create failed: ${code:-${err:-no output}} (exit $rc)"; return 1
    fi
    # List before any retry: the create may have landed before the runtime dropped, and a
    # blind retry makes a second tree. One that was there before is another's, whatever its name.
    # What is new is asked of git, for Orca may still be down.
    new=$(git -C "$MAIN" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' | _norm1 | grep -vxF -- "$had" |
          while IFS= read -r line; do [ ! -d "$line" ] || printf '%s\n' "$line"; done)
    line=$(_siblings | NEW=$new awk -F'\t' 'BEGIN { n = split(ENVIRON["NEW"], a, "\n"); for (i = 1; i <= n; i++) new[a[i]] = 1 } $1 in new' | awk -F'\t' -v s="/$slug" 'substr($1, length($1) - length(s) + 1) == s { if (!f++) print }')
    WT=$(_col "$line" 1); SEL=$(_col "$line" 3)
    if [ -z "$WT" ] || [ ! -d "$WT" ]; then
      if [ -z "$new" ]; then say 'Orca answered runtime_unavailable; git lists no new tree, so nothing was created (not retried)'
      else say "Orca answered runtime_unavailable; Orca names no new tree $slug, so none is used (not retried). New since, and maybe this one: $(printf '%s' "$new" | tr '\n' ' ')"; fi
      WT=''; return 1
    fi
    say "Orca answered runtime_unavailable, but $WT exists — using it"
  fi
  if [ -z "$WT" ] || [ ! -d "$WT" ]; then
    say "Orca built the worktree somewhere this machine cannot reach: [$WT] — removing it on Orca's side"
    [ -n "$SEL" ] && "$ORCA" worktree rm --worktree "$(_osel "$SEL" "$WT")" --force --run-hooks --json >/dev/null 2>&1
    WT=''; return 1
  fi
  "$ORCA" worktree set --worktree "$(_osel "$SEL" "$WT")" --display-name "$name" --json >/dev/null 2>&1 ||
    say 'could not set the Orca display name (non-fatal)'
  # Land the tree where the kind wants it. A failure here
  # leaves a fresh tree on Orca's auto branch that holds no work: remove it, or a later create
  # would find it and hand it back on the wrong branch.
  auto=$(git -C "$WT" symbolic-ref --quiet --short HEAD 2>/dev/null) || auto=''
  if ! _land_orca; then
    say "create: could not land $WT on the requested branch — removing the fresh Orca tree (it holds no work)"
    "$ORCA" worktree rm --worktree "$(_osel "$SEL" "$WT")" --force --run-hooks --json >/dev/null 2>&1
    _prune_missing "$(hi_path "$WT")"
    ! _broken "$WT" || _drop_record "$(hi_path "$WT")"   # half removed: the record would hold the branch
    if [ -n "$auto" ] && git -C "$MAIN" show-ref --verify --quiet "refs/heads/$auto" &&
       [ "$(git -C "$MAIN" rev-parse "refs/heads/$auto")" = "$(git -C "$MAIN" rev-parse --verify --quiet "$target^{commit}")" ]; then
      git -C "$MAIN" branch -D "$auto" >/dev/null 2>&1
    fi
    [ -d "$WT" ] && say "the directory $WT survived the rollback; remove it by hand"
    WT=''; return 1
  fi
}

# _create_leftover <path>: the tree was removed while create ran. A leftover holding only
# .claude/ is what the setup dispatcher writes (links, settings) and is cleared; anything else
# is named and left: a library does not delete what it cannot account for.
_create_leftover() {
  local left
  if [ ! -e "$1" ]; then
    say "create: $1 was removed while setup ran (it is no longer a worktree) — no record written"
    return 0
  fi
  left=$(ls -A "$1" 2>/dev/null | tr '\n' ' ')
  if [ "$left" = '.claude ' ] && rm -rf "$1" 2>/dev/null; then
    say "create: $1 was removed while setup ran — cleared the .claude/ setup left there; no record written"
  else
    say "create: $1 was removed while setup ran, but the directory remains with: ${left:-nothing readable} — not deleted, no record written; remove it by hand"
  fi
}

# The one text of create's per-kind rules: `create --help` prints it, and so does the top-level
# usage, so the two cannot drift (highness#195: the top-level line showed --base/--branch as
# optional). $1 starts the first line: "usage: " here, the usage block's indent there.
_create_usage() {
  printf '%s' "${1:-usage: }" >&2
  cat >&2 <<'U'
wt.sh create --kind work   --key SLUG --name N --base REF --branch B
       wt.sh create --kind ticket --key KEY  --name N --base REF (--branch B | --adopt B) [--slug S]
                    (--name is "<KEY> · <title>"; the folder is <KEY with # as ->-<slug of title>)
       wt.sh create --kind review --key PR#  --name N --detach SHA [--tests (set the tree up)]
                    any kind: [--parent PATH (default: the workspace it runs in)] [--umbrella
                    (in an umbrella repo, a workspace of the umbrella itself: its own files)]
U
}

cmd_create() {
  local kind='' key='' b0='' bn='' name='' base='' branch='' adopt='' detach='' parent='' psel='' slug='' ufrom='' uhome='' \
        tests=0 hit prev prow row WT='' SEL='' nl='
' tab='	'
  while [ $# -gt 0 ]; do
    case "$1" in
      --kind)   kind="${2:-}";   shift 2 ;;
      --key)    key="${2:-}";    shift 2 ;;
      --name)   name="${2:-}";   shift 2 ;;
      --base)   base="${2:-}";   shift 2 ;;
      --branch) branch="${2:-}"; shift 2 ;;
      --adopt)  adopt="${2:-}";  shift 2 ;;
      --detach) detach="${2:-}"; shift 2 ;;
      --parent) parent="${2:-}"; shift 2 ;;
      --slug)   slug="${2:-}";   shift 2 ;;
      --tests)  tests=1;         shift ;;
      --umbrella) shift ;;   # read by the dispatcher
      -h|--help) _create_usage; return 0 ;;
      *) say "create: unknown flag $1 (every argument is a flag)"; _create_usage; return 2 ;;
    esac
  done
  case "$kind" in
    ticket|review|work) ;;
    '') say 'create: --kind is required: ticket, review or work'; return 2 ;;
    *)  say "create: unknown --kind $kind (want ticket, review or work)"; return 2 ;;
  esac
  [ -n "$key" ] || { say "create: --kind $kind needs --key, format $(_id_rule "$kind")"; return 2; }
  _valid_id "$kind" "$key" || { say "create: --key $key is not a valid $kind key, want $(_id_rule "$kind")"; return 2; }
  [ -n "$name" ] || { say 'create: --name is required'; return 2; }
  case "$name" in *"$nl"*|*"$tab"*) say 'create: --name must be one line with no TAB'; return 2 ;; esac
  case "$kind" in
    ticket)
      [ -n "$base" ] || { say 'create: a ticket needs --base'; return 2; }
      if [ -n "$branch" ] && [ -n "$adopt" ]; then say 'create: --branch and --adopt are mutually exclusive'; return 2; fi
      [ -n "$branch$adopt" ] || { say 'create: a ticket needs --branch or --adopt'; return 2; }
      _carries_key "${branch:-$adopt}" "$key" || {
        say "create: ${branch:-$adopt} does not carry $key — refusing to put one ticket on another ticket's branch"; return 2; }
      # The folder spells a <repo>#<n> key as <repo>-<n>: no '#' in a path.
      [ -n "$slug" ] || slug=$(_ticket_slug "$key" "$name")
      slug=${slug%-} ;;
    review)
      [ -n "$detach" ] || { say 'create: a review needs --detach <sha>'; return 2; }
      detach=$(git -C "$MAIN" rev-parse --verify --quiet "$detach^{commit}") || {
        say "create: --detach is not a commit in this repo"; return 2; }
      slug="review-$key" ;;
    work)
      [ -n "$base" ] && [ -n "$branch" ] || {
        say "create: work needs --base and --branch (missing:$([ -n "$base" ] || printf ' --base')$([ -n "$branch" ] || printf ' --branch'))"
        return 2; }
      slug="$key" ;;
  esac
  printf '%s' "$slug" | grep -E '^[A-Za-z0-9][A-Za-z0-9._-]*$' >/dev/null || { say "create: bad folder name [$slug]"; return 2; }
  # Every workspace wt.sh makes has a parent (his rule, 2026-09-26). Without --parent it is the
  # workspace this call stands in: a linked tree — ours, or one made in Orca's UI — or the main
  # checkout itself, which Orca also lists and nests under.
  [ -n "$parent" ] || parent=$(git rev-parse --show-toplevel 2>/dev/null) || parent=''
  [ -n "$parent" ] || { say 'create: cannot tell which workspace this runs in'; return 2; }
  _backend || return 1
  # A bare trunk name as --base means the remote trunk (highness#16): Orca, handed the local
  # branch name with a new --branch, put the tree on [main] and create failed. origin/<trunk> is
  # also the fresh trunk, not a local copy the sync may not have moved yet.
  if [ -n "$base" ] && [ "$(_trunk)" = "origin/$base" ] &&
     git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$base"; then
    base="origin/$base"
  fi
  # A ticket's --branch that lives only on origin is that branch, adopted (highness#70): Orca
  # counts the origin branch as taken and cut `<branch>-2`, which create then removed, and git
  # would start a new branch of that name at the base, beside the work already on origin.
  # The tracking ref can be stale: a merged PR's branch deleted on origin, fetched without
  # --prune. Orca counts that as taken too, and an adopt would fetch nothing, so origin is asked
  # (exit 2 is "no such branch"; any other failure is left to the fetch, which says why).
  if [ "$kind" != review ] && [ -n "$branch" ] &&
     ! git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch" &&
     git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    git -C "$MAIN" ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1
    if [ $? -eq 2 ]; then
      say "create: origin/$branch is stale (the branch is gone from origin) — run git fetch --prune origin, then create again"
      return 1
    fi
    if [ "$kind" = ticket ]; then
      say "create: $branch exists only on origin — adopting it"
      adopt=$branch; branch=''
    fi
  fi
  if [ -d "$parent" ] && [ "$(hi_path "$parent")" = "$MAIN" ]; then
    parent=$MAIN
    if [ "$BACKEND" = orca ]; then
      psel=$(_siblings | awk -F'\t' -v p="$MAIN" '$1 == p { if (!f++) print $3 }')
    fi
  else
    prow=$(_find --path "$parent") || { say "create: --parent $parent is not a workspace of this repo"; return 2; }
    parent=$(_col "$prow" 1); psel=$(_col "$prow" 2)
  fi
  if [ "$BACKEND" = orca ] && [ -z "$psel" ]; then
    say "create: Orca does not list the parent $parent — refusing to make a workspace with no parent"
    return 1
  fi

  # Find first: a workspace is reused, never duplicated.
  # A hit is handed back only when it matches the request: a ticket by its branch, work on its
  # branch, a review re-detached at the asked head (clean trees only).
  case "$kind" in
    ticket) hit=$(_find --branch "${branch:-$adopt}" 2>/dev/null) || hit='' ;;
    review) hit=$(_find --review "$key" 2>/dev/null) || hit='' ;;
    work)   hit=$(_find --work "$key" 2>/dev/null) || hit='' ;;
  esac
  if [ -n "$hit" ]; then
    _refuse_broken create "$(_col "$hit" 1)" && return 1
    if [ "$kind" = work ] && [ "$(_col "$hit" 3)" != "$branch" ]; then
      say "create: $(_col "$hit" 1) is the workspace for $key, but it is on [$(_col "$hit" 3)], not $branch — refusing to hand it back"
      return 1
    fi
    if [ "$kind" = review ] && [ "$(_col "$hit" 4)" != "$detach" ]; then
      if [ -n "$(git -C "$(_col "$hit" 1)" status --porcelain 2>/dev/null)" ]; then
        say "create: review $key's workspace has uncommitted changes — not moving it to $detach"
        return 1
      fi
      if ! _kept "$(_col "$hit" 4)" "$detach"; then
        say "create: HEAD $(_col "$hit" 4 | cut -c1-8) of review $key's workspace is on no branch, and no pull request is known to hold it — not moving it to $detach. Keep it first: git -C $(_q "$(_col "$hit" 1)") branch <name>"
        return 1
      fi
      git -C "$(_col "$hit" 1)" switch --detach --quiet "$detach" || { say "create: could not move review $key's workspace to $detach"; return 1; }
      _rec_set review "$key" head "$detach" || say 'create: moved, but the record could not be written'
      say "moved \"$(_col "$hit" 7)\" to the new head ${detach%"${detach#????????}"}"
      hit=$(_find --path "$(_col "$hit" 1)") || return 1
    fi
    say "reusing \"$(_col "$hit" 7)\" → $(_col "$hit" 1)"
    printf '%s\n' "$hit"; return 0
  fi

  # The record is per key and names one tree: a second tree of this key takes it over.
  prev=$(_find "--$kind" "$key" 2>/dev/null) || prev=''
  [ -n "$prev" ] &&
    say "create: $key already has a workspace, \"$(_col "$prev" 7)\" at $(_col "$prev" 1) on [$(_col "$prev" 3)]; the record moves to the new one, the old tree is listed by its folder name"

  "_create_$BACKEND" || return 1
  [ -n "$WT" ] && [ -d "$WT" ] || { say 'create: no workspace directory came back'; return 1; }
  WT=$(hi_path "$WT")   # the record holds the spelling every row is compared in
  if [ "$kind" != review ] || [ "$tests" = 1 ]; then _setup "$WT"; fi
  # Setup can run for minutes (a repo's own setup script), and the tree can be removed
  # meanwhile: a caller timed out and the work landed and was cleaned up. Then no record is written, and
  # what setup left behind in the dead path is cleared when it is only setup's own .claude/.
  if ! _is_wt "$WT" && ! _is_wt "$(cd "$WT" 2>/dev/null && pwd -P)"; then
    _create_leftover "$WT"
    return 1
  fi

  set -- workspace "$WT" name "$name" backend "$BACKEND"
  set -- "$@" parent "$parent"
  [ "$kind" = review ] && set -- "$@" head "$detach"
  ufrom=$(cd "$CALLER_PWD" && bash "$UMBRELLA_SH" root 2>/dev/null) &&
    uhome=$(cd "$CALLER_PWD" && bash "$UMBRELLA_SH" home 2>/dev/null) &&
    [ "$ufrom" != "$uhome" ] && [ "$MAIN" != "$uhome" ] && set -- "$@" umbrella "$ufrom"
  # base: the commit the workspace started at, so `landed` can tell finished work from a fresh tree.
  b0=$(git -C "$WT" rev-parse --verify -q HEAD 2>/dev/null) && [ "$kind" != review ] && set -- "$@" base "$b0"
  # branch: what ties a tree to a <repo>#<n> key once the record names another path (_issue_key).
  bn=$(git -C "$WT" symbolic-ref -q --short HEAD 2>/dev/null) && [ "$kind" != review ] && set -- "$@" branch "$bn"
  _rec_set "$kind" "$key" "$@" || say 'create: the workspace exists, but its record could not be written'
  row=$(_find --path "$WT") || { say "create: made $WT but cannot list it"; return 1; }
  say "created \"$name\" → $WT ($BACKEND)"
  sw_note_repo
  printf '%s\n' "$row"
}

# _live_agent <wt> <sel>: the handle of an idle agent terminal in that workspace (exit 0),
# `busy` (exit 3) when an agent runs there but none is idle, `chat` (exit 4) when the only
# idle agent is a chat — Orca's CLI cannot type into a chat — or nothing (exit 1). Only Orca
# reports agents; a bare shell never counts. Orca's status says which terminal is idle; the
# one we would type into is confirmed with a tui-idle wait first, since typing into a
# running turn could answer a permission prompt.
_live_agent() {
  local h kind v busy=0 chat=0
  [ -n "$2" ] && [ -n "$ORCA" ] || return 1
  while IFS="$(printf '\t')" read -r h kind v; do
    [ -n "$h" ] || continue
    case "$kind:$v" in
      terminal:busy) busy=1 ;;
      terminal:*) if _tui_idle "$h"; then printf '%s' "$h"; return 0; fi; busy=1 ;;
      chat:idle) chat=1 ;;
      *) busy=1 ;;
    esac
  done <<AGENTS
$(bash "$ORCA_SH" agents "$1" 2>/dev/null </dev/null)
AGENTS
  [ "$busy" = 1 ] && { printf busy; return 3; }
  [ "$chat" = 1 ] && { printf chat; return 4; }
  return 1
}

# _tui_idle <handle>: exit 0 when that agent terminal's TUI goes idle within 2 s.
_tui_idle() {
  [ "$(orca_terminal "$ORCA" wait --terminal "$1" --for tui-idle --timeout-ms 2000 |
       jq -r '.ok // false' 2>/dev/null)" = true ]
}

# _screen_awk <want>: reads a rendered screen's rows on stdin and prints `<where> <count> <state>`
# as _screen_echo describes them, then the rows above the composer (all rows, when there is
# none). want must not be empty; pass a byte the screen never shows to ask only for the state.
_screen_awk() {
  local rows form
  rows=$(cat)
  form=$(printf '%s\n' "$rows" | screen_question)
  printf '%s\n' "$rows" | awk -v want="$1" -v form="$form" '
      { line[NR] = $0; t = $0; gsub(/[ \t]/, "", t); r = t; gsub(/─/, "", r)
        if (t != "" && r == "") { a = b; b = NR }
        if (t != "") nb[++k] = NR }
      END {
        st = state()
        if (!a) { print "none 0", st; for (i = 1; i <= NR; i++) print line[i]; exit }
        box = ""; rest = ""
        for (i = 1; i <= NR; i++) { t = line[i]; gsub(/[ \t]/, "", t)
          if (i > a && i < b) box = box t; else rest = rest t }
        n = 0; while ((p = index(rest, want)) > 0) { n++; rest = substr(rest, p + length(want)) }
        print (index(box, want) ? "composer" : "out"), n, st
        for (i = 1; i < a; i++) print line[i]
      }
      # What one read says the session is doing: blocked (a dialog waits for an answer),
      # working (the mode line says a turn runs), else idle. A confirm form ("enter to confirm")
      # is screen_question'"'"'s to tell (form). The other dialog rules are herdr'"'"'s Claude
      # Code detection manifest (version 2026.10.11.1, highness#24), cut to what BSD awk can
      # match byte by byte. Their form (an "esc to cancel" footer) is read below the last rule
      # line, or on the whole screen when there is none; a permission question and the mode
      # line in the last 12 non-blank rows. A dialog wins over a turn, as there. The spinner
      # line is not matched: its words change with Claude Code releases (highness#27), and a
      # turn redraws it every second, which _moved sees.
      function state(   i, s, d, q, low, yes) {
        d = ""; q = ""; yes = 0
        for (i = (b ? b + 1 : 1); i <= NR; i++) d = d " " tolower(line[i])
        for (i = (k > 12 ? k - 11 : 1); i <= k; i++) { low = tolower(line[nb[i]]); q = q " " low
          if (low ~ /^[ \t]*(❯[ \t]*)?(1\.[ \t]*)?yes([^a-z]|$)/ || low ~ /^[ \t]*(❯[ \t]*)?[23]\.[ \t]*(yes|no)([^a-z]|$)/) yes = 1 }
        if (form != "") return "blocked"
        if (index(d, "esc to cancel") && index(d, "enter to select") && index(d, "to navigate")) return "blocked"
        if (index(d, "esc to cancel") && (index(d, "requests your input") || index(d, "run a dynamic workflow?"))) return "blocked"
        if (index(q, "do you want to proceed?") && yes) return "blocked"
        if (index(q, "waiting for permission") || index(q, "do you want to allow this connection?")) return "blocked"
        for (i = (k > 12 ? k - 11 : 1); i <= k; i++) { s = line[nb[i]]
          if (s ~ /^[ \t]*(⏸|⏵).*esc to interrupt([ \t]|·|$)/) return "working" }
        return "idle"
      }'
}

# _screen_echo <handle> <prompt>: read that terminal's rendered screen once and set
# _ECHO to `<where> <count> <state>`: where is `composer` when the prompt sits in the composer (the box between
# the last two rule lines — a swallowed Enter), else `out`, or `none` when there is no rendered
# screen or no composer box; count is how often the prompt shows outside the composer; state is
# what this one read shows — `blocked` (a dialog), `working` (the mode line says a turn runs),
# `idle`, or `none` with no rendered screen. A running turn is told by motion instead (_moved).
# Whitespace is dropped before comparing, so a prompt wrapped over several rows still matches.
# The rows above the composer (all rows, when there is none) are left in _ABOVE for _moved, and
# the last few non-blank rows in _SEND_SCREEN for the report. Globals, not stdout: a command
# substitution would lose them.
_SEND_SCREEN='' _ECHO='' _ABOVE=''
_screen_echo() {
  local js want out
  _ECHO='none 0 none' _ABOVE=''
  want=$(printf '%s' "$2" | tr -d ' \t\n')
  js=$(orca_terminal "$ORCA" read --terminal "$1" --screen) || return 0
  # Only a rendered screen counts: an accumulated stream has no composer box to tell apart.
  [ "$(printf '%s' "$js" | jq -r '.result.terminal.source // ""' 2>/dev/null)" = screen ] || return 0
  _SEND_SCREEN=$(printf '%s' "$js" | jq -r '.result.terminal.tail // [] | .[]' 2>/dev/null |
                 awk 'NF { l[++k] = $0 } END { for (i = (k > 8 ? k - 7 : 1); i <= k; i++) print l[i] }')
  out=$(printf '%s' "$js" | jq -r '.result.terminal.tail // [] | .[]' 2>/dev/null | _screen_awk "$want")
  _ECHO=${out%%"$NL"*}
  case "$out" in *"$NL"*) _ABOVE=${out#*"$NL"} ;; esac
  [ -n "$_ECHO" ] || _ECHO='none 0 none'
}

# _moved <before> <after>: exit 0 when the rows above the composer changed between two reads
# (_ABOVE of each): a running turn redraws its spinner and timer every second, even while a
# tool or a shell hangs; an idle session or an open dialog stays still. Only the rows above the
# composer count: a custom status line below it (a clock, a usage bar) changes while idle. One
# side being the other with rows gone from the top is the composer growing or shrinking, not
# motion. Two empty reads are still.
_moved() {
  [ "$1" = "$2" ] && return 1
  case "$1" in *"$NL$2") return 1 ;; esac
  case "$2" in *"$NL$1") return 1 ;; esac
  return 0
}

# _hook_state <workspace> <session id>: the session's state from its own hook events
# (session-state.sh, written by hi-crew's hooks): state<TAB>epoch<TAB>session<TAB>kind…, or
# nothing (exit 1) when there is no line to believe — no hi-crew, a session started before
# it, another agent — and the screen has to decide.
_hook_state() {
  local l
  [ -f "$SS_SH" ] || return 1
  l=$(bash "$SS_SH" get "$1" ${2:+"$2"} 2>/dev/null </dev/null) || return 1
  # Asked for a session with no line, `get` answers for the one other session there. In the main
  # checkout that is somebody else's (highness#265).
  [ "$1" != "$MAIN" ] || [ "$(_col "$l" 3)" = "${2:-}" ] || return 1
  printf '%s\n' "$l"
}

# _session_live <session id>: exit 0 when that session runs now in the main checkout (its hook line)
# or anywhere on this machine (Claude Code's own list, <config>/sessions/<pid>.json, in every
# Claude config dir threads-read.sh knows): resuming it then would run it twice.
_session_live() {
  local d f s pid
  _hook_state "$MAIN" "$1" >/dev/null && return 0
  s=$(printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]')
  while IFS= read -r d; do
    for f in "$d"/*.json; do
      [ -n "$d" ] && [ -f "$f" ] || continue
      jq -e --arg s "$s" '((.sessionId // "") | ascii_downcase) == $s' "$f" >/dev/null 2>&1 || continue
      pid=${f##*/}; kill -0 "${pid%.json}" 2>/dev/null && return 0
    done
  done <<EOF
$(. "$HERE/threads-read.sh" && _th_session_dirs)
EOF
  return 1
}

# _send_taken <receipt-json> <handle> <prompt> <count-before> <workspace> <session id> <sent-at>:
# exit 0 when the prompt typed into that agent terminal was taken. In order: Orca's receipt says
# the turn started; the session's hook line, written at or after <sent-at> (epoch), says working
# or blocked; the screen shows one more copy of the prompt outside the composer than before the
# send, and none inside; the rows above the composer moved since the read before (the first
# compare is against the read before the send, left in _ABOVE); or the screen shows a dialog or
# the mode line of a turn (the session showed neither before the send: dispatch refuses those;
# herdr's `agent prompt --wait` takes working or blocked as the start). The count matters:
# every dispatch into a workspace types the same line, so an earlier one's echo may still be on
# screen. The screen is read up to HI_SEND_READS times (default 5), a second apart.
# _SEND_STATE keeps the last state seen (blocked: the turn opened a dialog at once).
_SEND_STATE=''
_send_taken() {
  local n=0 reads=${HI_SEND_READS:-5} where count state prev=$_ABOVE hs
  _SEND_SCREEN='' _SEND_STATE=''
  [ "$(printf '%s' "$1" | jq -r '(.result.send.prompt.stages // []) | index("turn_started") != null' 2>/dev/null)" = true ] && return 0
  while [ "$n" -lt "$reads" ]; do
    [ "$n" -gt 0 ] && sleep 1
    n=$((n + 1))
    if hs=$(_hook_state "$5" "$6"); then
      case "$(_col "$hs" 1)" in
        working|blocked) if [ "$(_col "$hs" 2)" -ge "${7:-0}" ] 2>/dev/null; then _SEND_STATE=$(_col "$hs" 1); return 0; fi ;;
      esac
    fi
    _screen_echo "$2" "$3"
    read -r where count state <<EOF
$_ECHO
EOF
    _SEND_STATE=$state
    # a swallowed Enter leaves the brief in the composer whatever else the screen shows
    if [ "$where" != composer ]; then
      case "$state" in working|blocked) return 0 ;; esac
      [ "$where" = out ] && _moved "$prev" "$_ABOVE" && { _SEND_STATE=working; return 0; }
    fi
    [ "$where" = out ] && [ "${count:-0}" -gt "${4:-0}" ] && return 0
    prev=$_ABOVE
  done
  return 1
}

# Extra `claude` flags for a dispatched session.
DISPATCH_FLAGS=''

# The plugin root this wt.sh runs from (physical; every plugin carries wt.sh, so hi-crew's when
# its hold resumes a worker, hi-threads' on a relay): its reference/*.md, which a dispatched
# worker may be told to read, live under it. HI_PLUGIN_DIR overrides it.
_plugin_dir() {
  [ -n "${HI_PLUGIN_DIR:-}" ] && { printf '%s' "$HI_PLUGIN_DIR"; return; }
  (cd "$HERE/.." && pwd -P)
}

# _read_dirs <workspace>: the extra read-only dirs a dispatched worker gets (highness#22), one
# physical path per line, from the config key dispatch.read_dirs — the user's own file only:
# it opens reads outside the workspace, and a repo's file comes with any clone. `~/` is expanded.
# A dir that is missing, holds the workspace or lies inside it is left out, and said: the edit
# deny that comes with it would cover the worker's own tree.
_read_dirs() {
  local w d p
  w=$(cd "$1" 2>/dev/null && pwd -P) || w=$1
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    case "$d" in '~') d=$HOME ;; '~/'*) d="$HOME/${d#'~/'}" ;; esac
    p=$(cd "$d" 2>/dev/null && pwd -P) || { say "dispatch: dispatch.read_dirs: $d is not a directory — left out"; continue; }
    case "$w/" in "$p/"*) say "dispatch: dispatch.read_dirs: $p holds the workspace — left out"; continue ;; esac
    case "$p/" in "$w/"*) say "dispatch: dispatch.read_dirs: $p is inside the workspace — left out"; continue ;; esac
    printf '%s\n' "$p"
  done <<EOF
$(bash "$HERE/config.sh" list --user '.dispatch.read_dirs' 2>/dev/null)
EOF
}

# _deny_edits <workspace> [<read dirs>]: the `--settings` JSON that denies Edit and Write (an Edit
# rule covers both) under the plugin root, the repo's main checkout (highness#14) and each extra
# read-only dir (newline-separated, from _read_dirs; highness#22). --add-dir grants
# writes as well as reads: a worker in highness itself, whose plugin root IS the main checkout,
# edited it with no prompt. A deny rule holds in every permission mode, bypass included (measured
# 2026-10-09; on a path with a space 2026-11-09). A dir that holds the workspace is left out, or
# the worker could edit nothing.
_deny_edits() {
  local w d rules=''
  w=$(cd "$1" 2>/dev/null && pwd -P) || w=$1
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    case "$w/" in "$d/"*) continue ;; esac
    rules="$rules${rules:+,}$(jq -cn --arg d "$d" '"Edit(/" + $d + "/**)"')"
  done <<EOF
$(_plugin_dir)
$(cd "$MAIN" 2>/dev/null && pwd -P)
${2:-}
EOF
  printf '{"permissions":{"deny":[%s]}}' "$rules"
}

# _pretrust <workspace> <config dir or empty> <kind>: make sure the new session there does not stop on
# a start-up dialog the person has already answered for this repo, since nobody watching a
# dispatched terminal answers it. Two dialogs, both kept in the config file above (measured on
# Claude Code 2.1.322 and again on 2.1.328):
# - folder trust ("Is this a project you created or one you trust?", highness#9):
#   projects[<path>].hasTrustDialogAccepted, keyed by the physical path; a worktree counts as
#   trusted when its own path or its repo's main checkout is; a trusted folder above a git repo
#   does not count (so trusting a workspaces root does nothing for the worktrees under it).
# - "Allow external CLAUDE.md file imports" (highness#64): projects[<main checkout>] only —
#   a worktree's session reads and writes its repo's main checkout key, never its own.
#   hasClaudeMdExternalIncludesWarningShown true is an answer (Approved says which); a key with
#   both false is what Claude Code writes when nobody was asked, so it is no answer.
# Both are the person's decisions about this repo, so they are copied, never made: from the
# session's config, the dispatcher's own, Claude Code's default one and each of Orca's Claude
# profiles (_claude_configs) into the session's config. Trust: the workspace's key is written
# when the main checkout or another worktree of the repo is trusted in one of them. Imports: the
# main checkout's answer is copied when every config that has one gives the same. A review tree
# holds someone else's branch, whose .claude/ settings and CLAUDE.md the dialogs guard: for it
# only the main checkout's trust counts, as it does for Claude Code itself, and only a "no" to
# imports is copied — the branch can import files the person never approved.
# Otherwise the session asks, and dispatch reports the dialog. The write is _config_write's.
_pretrust() {
  local w f c keys k tw='' srcs MAIN=$MAINP
  w=$(cd "$1" 2>/dev/null && pwd -P) || return 0
  f=$(_claude_json "$2")
  [ -f "$f" ] || { say "dispatch: no Claude Code config at $f — the session may stop on the folder-trust dialog"; return 0; }
  srcs=$(_claude_configs "$f")
  keys=$( { printf '%s\n' "$MAIN"
            [ "${3:-}" = review ] ||
            git -C "$MAIN" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' |
              while IFS= read -r k; do (cd "$k" 2>/dev/null && pwd -P); done; } |
          jq -Rsc 'split("\n") | map(select(. != "")) | unique')
  if ! _trust_has "$f" "$(jq -cn --arg w "$w" --arg m "$MAIN" '[$w, $m]')"; then
    while IFS= read -r c; do
      [ -n "$c" ] && _trust_has "$c" "$keys" && { tw=$w; break; }
    done <<EOF
$srcs
EOF
    [ -n "$tw" ] || say "dispatch: this repo is not trusted in $f — the session will ask whether to trust $w"
  fi
  if [ -n "$tw" ]; then
    if _config_write "$f" '.projects[$w] = ((.projects[$w] // {}) + {hasTrustDialogAccepted: true})' --arg w "$tw"; then
      say "dispatch: trusted $w in $f, as its repo already is"
    elif [ "$_CW_ERR" = locked ]; then
      say "dispatch: $f.lock is held — $w not prepared; the session may ask"
    else
      say "dispatch: could not write $f — $w not prepared; the session may ask"
    fi
  fi
  _imports_copy dispatch "$f" "$srcs" "${3:-}"
  return 0
}

# _imports_copy <verb> <config file> <config files to copy from> <kind>: put the person's answer to
# the external-imports dialog for $MAIN into that config, by the rules _pretrust's header gives.
# Both that start a session use it: a dispatch, and `trust --here` for one relaunched on another
# account. <verb> opens what it says.
_imports_copy() {
  local f=$2 c ans imp
  [ -z "$(_imports_answer "$f")" ] || return 0
  ans=$(while IFS= read -r c; do [ -n "$c" ] && _imports_answer "$c"; done <<EOF | sort -u
$3
EOF
)
  case "$ans" in
    yes) if [ "$4" = review ]; then
           say "$1: external CLAUDE.md imports are approved for $MAIN, but not copied for a review tree — the session may ask"
           return 0
         fi
         imp=true ;;
    no) imp=false ;;
    '') return 0 ;;
    *) say "$1: Claude Code configs disagree on external CLAUDE.md imports for $MAIN — not copied; the session may ask"
       return 0 ;;
  esac
  # A main checkout key Claude Code has not written yet starts from its own defaults, so the
  # entry has the shape it expects; keys already there win, and trust is never touched there.
  if _config_write "$f" '.projects[$m] = ($defaults + {hasTrustDialogAccepted: false} + (.projects[$m] // {})
         + {hasClaudeMdExternalIncludesApproved: $imp, hasClaudeMdExternalIncludesWarningShown: true})' \
       --arg m "$MAIN" --argjson imp "$imp"; then
    say "$1: $([ "$imp" = true ] && echo allowed || echo declined) external CLAUDE.md imports for $MAIN in $f, as the person already answered"
  elif [ "$_CW_ERR" = locked ]; then
    say "$1: $f.lock is held — the answer on external CLAUDE.md imports not copied; the session may ask"
  else
    say "$1: could not write $f — the answer on external CLAUDE.md imports not copied; the session may ask"
  fi
}

# _imports_here <config dir> <old config dir>: the same for the directory of `trust --here`. Outside
# git there is no main checkout that keeps the answer, so nothing is copied.
_imports_here() {
  local f p kind
  f=$(_claude_json "$1")
  [ -n "$MAIN" ] && [ -f "$f" ] || return 0
  p=$(hi_path "$(git rev-parse --show-toplevel 2>/dev/null)") || return 0
  kind=$(_rec_index | awk -F'\t' -v p="$p" '$1 == p { if (!f++) print $2 }')
  [ -n "$kind" ] || kind=$(_col "$(_infer "$p" '')" 1)
  _imports_copy trust "$f" "$([ -z "$2" ] || { _claude_json "$2"; echo; }; _claude_configs "$f")" "$kind"
}

# _config_write <config file> <jq program> [jq options…]: apply the program to a Claude Code config
# file, under the lock Claude Code and Orca take (<file>.lock, a directory; Orca treats it as stale
# only after days, so it is removed on any exit), keeping the file's mode. The program sees
# $defaults, the fields Claude Code gives a new projects entry, and runs only when .projects is an
# object or absent. Exit 1 with _CW_ERR=locked (the lock stayed held) or write; the file is
# unchanged then.
_CW_ERR=''
_config_write() {
  local f=$1 prog=$2 n=0 tmp rc=0
  shift 2
  _CW_ERR=''
  while ! mkdir "$f.lock" 2>/dev/null; do
    n=$((n + 1))
    [ "$n" -ge "${HI_TRUST_TRIES:-10}" ] && { _CW_ERR=locked; return 1; }
    sleep 0.2
  done
  tmp="$f.hi-trust.$$"
  trap "rm -f $(_q "$tmp"); rmdir $(_q "$f.lock") 2>/dev/null" EXIT
  trap "rm -f $(_q "$tmp"); rmdir $(_q "$f.lock") 2>/dev/null; exit 130" INT TERM
  if cp -p "$f" "$tmp" 2>/dev/null &&
     jq --argjson defaults '{"allowedTools": [], "mcpContextUris": [], "mcpServers": {},
           "enabledMcpjsonServers": [], "disabledMcpjsonServers": []}' "$@" '
       if (.projects // {} | type) != "object" then error("projects is not an object") else . end
       | '"$prog" "$f" > "$tmp" 2>/dev/null &&
     mv "$tmp" "$f"; then :
  else
    rm -f "$tmp"; _CW_ERR=write; rc=1
  fi
  rmdir "$f.lock" 2>/dev/null
  trap - EXIT INT TERM
  return $rc
}

# trust [--config-dir D] [--grant]: whether a session started in a NEW workspace of this repo under
# config dir D (empty: Claude Code's default) opens on the folder-trust dialog (highness#197). Such
# a session is trusted through its own path or its repo's main checkout, and a workspace Orca
# creates itself (orchestration worker-start) gets no _pretrust, so only the main checkout's key
# counts here: a trusted sibling workspace does not. Prints state<TAB>main checkout<TAB>config file:
# - trusted (exit 0): the main checkout is trusted in D's config;
# - copied (exit 0): it was not, but is in another of the person's Claude configs
#   (_claude_configs) — the same answer for the same folder, so it is copied into D's;
# - untrusted (exit 1): neither. Trusting a folder is the person's decision: ask them, and only
#   on their yes run it again with --grant;
# - granted (exit 0): --grant recorded the main checkout as trusted in D's config.
# --dry-run writes nothing: where it would copy, it prints `would-copy` (exit 0) (highness#575).
# Exit 1 also when D has no config file yet, or the write failed (said on stderr, nothing printed).
#
# trust --here [--from D1] --config-dir D: the same for a session that already ran in this directory
# (`--repo <dir>`, a git tree or not) and is relaunched on another account, whose config lacks the
# trust the person gave it (highness#324). The folder counts as trusted through the directory, its
# work tree or the main checkout; the first of them that is trusted in the session's old config D1
# or another of the person's configs is copied as that same key. Never made: no --grant here, and
# a trusted sibling workspace is not an answer about this one. Same row and exits. Whatever the
# trust, the person's answer on external CLAUDE.md imports is copied too (_imports_copy, highness#353).
cmd_trust() {
  local d='' grant='' here='' from='' dry='' f m c src='' tree rc MAIN=${MAINP:-}
  while [ $# -gt 0 ]; do
    case "$1" in
      --config-dir) d=${2:-}; shift 2 ;;
      --grant) grant=1; shift ;;
      --dry-run) dry=1; shift ;;
      --here) here=1; shift ;;
      --from) from=${2:-}; shift 2 ;;
      *) say "trust: unknown argument '$1'"; return 2 ;;
    esac
  done
  [ -z "$here" ] || [ -z "$grant" ] || { say 'trust: --here only copies; it takes no --grant'; return 2; }
  [ -z "$dry" ] || [ -z "$grant$here" ] || { say 'trust: --dry-run takes no --grant or --here'; return 2; }
  if [ -n "$here" ]; then
    _trust_here "$d" "$from"; rc=$?
    _imports_here "$d" "$from"
    return $rc
  fi
  f=$(_claude_json "$d")
  [ -f "$f" ] || { say "trust: no Claude Code config at $f — a session there starts on Claude Code's first-run screens"; return 1; }
  m=$(jq -cn --arg m "$MAIN" '[$m]')
  if _trust_has "$f" "$m"; then printf 'trusted\t%s\t%s\n' "$MAIN" "$f"; return 0; fi
  if [ -z "$grant" ]; then
    while IFS= read -r c; do
      [ -n "$c" ] && [ "$c" != "$f" ] && _trust_has "$c" "$m" && { src=$c; break; }
    done <<EOF
$(_claude_configs "$f")
EOF
    if [ -z "$src" ]; then
      printf 'untrusted\t%s\t%s\n' "$MAIN" "$f"
      tree=$(git -C "$MAIN" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' |
        while IFS= read -r c; do (cd "$c" 2>/dev/null && pwd -P); done |
        jq -Rsc 'split("\n") | map(select(. != ""))')
      _trust_has "$f" "$tree" && say "trust: a workspace of $MAIN is trusted in $f, but a new one is covered only through the main checkout"
      say "trust: $MAIN is not trusted in $f — a new session in a workspace of it stops on the folder-trust dialog. Trusting it is the person's decision: on their yes, run trust --grant"
      return 1
    fi
  fi
  if [ -n "$dry" ]; then printf 'would-copy\t%s\t%s\n' "$MAIN" "$f"; return 0; fi
  if ! _config_write "$f" '.projects[$m] = ($defaults + {hasTrustDialogAccepted: false} + (.projects[$m] // {}) + {hasTrustDialogAccepted: true})' \
       --arg m "$MAIN"; then
    if [ "$_CW_ERR" = locked ]; then say "trust: $f.lock is held — $MAIN not trusted; try again"
    else say "trust: could not write $f — $MAIN not trusted"; fi
    return 1
  fi
  if [ -n "$src" ]; then
    say "trust: trusted $MAIN in $f, as it already is in $src"
    printf 'copied\t%s\t%s\n' "$MAIN" "$f"
  else
    say "trust: trusted $MAIN in $f, on the person's yes"
    printf 'granted\t%s\t%s\n' "$MAIN" "$f"
  fi
}

# _trust_here <config dir> <old config dir>: cmd_trust's --here.
_trust_here() {
  local f c k w keys src='' key=''
  w=$(pwd -P)
  f=$(_claude_json "$1")
  [ -f "$f" ] || { say "trust: no Claude Code config at $f — a session there starts on Claude Code's first-run screens"; return 1; }
  keys=$(printf '%s\n' "$w" "$(git rev-parse --show-toplevel 2>/dev/null)" "$MAIN" | awk 'NF && !seen[$0]++')
  while IFS= read -r k; do
    if _trust_has "$f" "$(jq -cn --arg k "$k" '[$k]')"; then printf 'trusted\t%s\t%s\n' "$k" "$f"; return 0; fi
  done <<EOF
$keys
EOF
  while IFS= read -r c; do
    [ -n "$c" ] && [ -f "$c" ] && [ "$c" != "$f" ] || continue
    while IFS= read -r k; do
      _trust_has "$c" "$(jq -cn --arg k "$k" '[$k]')" && { src=$c key=$k; break 2; }
    done <<EOF
$keys
EOF
  done <<EOF
$([ -z "$2" ] || _claude_json "$2")
$(_claude_configs "$f")
EOF
  if [ -z "$src" ]; then
    printf 'untrusted\t%s\t%s\n' "$w" "$f"
    say "trust: no Claude config of the person's trusts $w — a session there asks; trusting it is their decision"
    return 1
  fi
  if ! _config_write "$f" '.projects[$k] = ($defaults + (.projects[$k] // {}) + {hasTrustDialogAccepted: true})' --arg k "$key"; then
    if [ "$_CW_ERR" = locked ]; then say "trust: $f.lock is held — $key not trusted there; the session may ask"
    else say "trust: could not write $f — $key not trusted there; the session may ask"; fi
    return 1
  fi
  say "trust: trusted $key in $f, as it already is in $src"
  printf 'copied\t%s\t%s\n' "$key" "$f"
}

# _trust_has <config file> <JSON array of paths>: exit 0 when any of them is trusted there.
_trust_has() {
  jq -e --argjson ks "$2" '. as $r | any($ks[]; . as $k | $r.projects[$k].hasTrustDialogAccepted? == true)' \
    "$1" >/dev/null 2>&1
}

# _imports_answer <config file>: yes or no when the person answered the external-imports dialog
# for the main checkout there, nothing when they never did.
_imports_answer() {
  jq -r --arg m "$MAIN" '.projects[$m] // {} | if .hasClaudeMdExternalIncludesApproved == true then "yes"
    elif .hasClaudeMdExternalIncludesWarningShown == true then "no" else empty end' "$1" 2>/dev/null
}

# _claude_configs <session's config file>: the config files that hold the person's own answers,
# one per line, the session's first: the dispatcher's own (CLAUDE_CONFIG_DIR), Claude Code's
# default and each Orca Claude profile's (<orca data>/claude-profiles/*/home). Existing files
# only, each once.
_claude_configs() {
  local c o p seen=''
  {
    printf '%s\n' "$1"
    _claude_json "${CLAUDE_CONFIG_DIR:-}"; echo
    _claude_json ''; echo
    for o in "$HOME/Library/Application Support/orca" "$HOME/.config/orca" "$HOME/AppData/Roaming/orca"; do
      for p in "$o"/claude-profiles/*/home; do [ -d "$p" ] && { _claude_json "$p"; echo; }; done
    done
  } | while IFS= read -r c; do
    [ -n "$c" ] && [ -f "$c" ] || continue
    case "$seen" in *"
$c
"*) continue ;; esac
    seen="$seen
$c
"
    printf '%s\n' "$c"
  done
}

# _launch_screen <via> <target>: the rows a new session's terminal shows now, or nothing — an
# Orca terminal's rendered screen (never its accumulated stream), or a tmux pane.
_launch_screen() {
  case "$1" in
    orca) orca_terminal "$ORCA" read --terminal "$2" --screen |
            jq -r 'select(.result.terminal.source == "screen") | .result.terminal.tail // [] | .[]' 2>/dev/null ;;
    tmux) "${HI_TMUX:-tmux}" capture-pane -p -t "$2" 2>/dev/null </dev/null ;;
  esac
}

# _launch_watch <via> <target>: watch a new session's screen, up to HI_LAUNCH_READS reads
# (default 10) a second apart. Exit 6 when it shows a dialog: the session waits for an answer
# nobody gives (highness#9). The screen tail is left in _SEND_SCREEN, and the question's kind
# (screen_question; empty for a dialog that is no confirm form) in _LAUNCH_ASKS. Exit 0 once a
# turn runs — the session's hook line (<workspace> <session id>, written at or after
# <started-at>) says working, or the screen's mode line does — or when no dialog was seen.
# Folder trust comes before any hook runs, so the screen is read either way.
_LAUNCH_ASKS=''
_launch_watch() {
  local n=0 reads=${HI_LAUNCH_READS:-10} scr st hs
  _LAUNCH_ASKS='' _SEND_SCREEN=''
  [ -n "$2" ] || return 0
  while [ "$n" -lt "$reads" ]; do
    [ "$n" -gt 0 ] && sleep 1
    n=$((n + 1))
    if [ -n "${3:-}" ] && hs=$(_hook_state "$3" "${4:-}"); then
      [ "$(_col "$hs" 1)" = working ] && [ "$(_col "$hs" 2)" -ge "${5:-0}" ] 2>/dev/null && return 0
    fi
    scr=$(_launch_screen "$1" "$2")
    [ -n "$scr" ] || continue
    st=$(printf '%s\n' "$scr" | _screen_awk "$(printf '\001')" | sed -n '1s/^[^ ]* [^ ]* //p')
    case "$st" in
      working) return 0 ;;
      blocked)
        _SEND_SCREEN=$(printf '%s\n' "$scr" | awk 'NF { l[++k] = $0 } END { for (i = (k > 8 ? k - 7 : 1); i <= k; i++) print l[i] }')
        _LAUNCH_ASKS=$(printf '%s\n' "$scr" | screen_question)
        return 6 ;;
    esac
  done
  return 0
}

# Shell-quote for a line a human reads (and may paste): bare when safe, single-quoted otherwise.
_q() {
  case "$1" in
    ''|*[!A-Za-z0-9._/:@=+-]*) printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")" ;;
    *) printf '%s' "$1" ;;
  esac
}

_uuid() {
  local u="${HI_UUID:-}"
  [ -n "$u" ] || u=$(uuidgen 2>/dev/null) || u=''
  [ -n "$u" ] || u=$(cat /proc/sys/kernel/random/uuid 2>/dev/null) || u=''
  printf '%s' "$u" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

cmd_dispatch() {
  local before hs src above where sent sstate path="${1:-}" brief='' name='' resume='' cfg='' pretool='' env='' row wt sel kind key dst dirs rdirs d uuid line via=print handle='' wid='' js T rc tmp state
  [ -n "$path" ] || { say 'dispatch: <path> is required'; return 2; }
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --brief) brief="${2:-}"; shift 2 ;;
      --name)  name="${2:-}";  shift 2 ;;
      --resume) resume="${2:-}"; shift 2 ;;
      --config-dir) cfg="${2:-}"; shift 2 ;;
      --pretool) pretool="${2:-}"; shift 2 ;;
      *) say "dispatch: unknown flag $1"; return 2 ;;
    esac
  done
  [ -n "$brief" ] && [ -f "$brief" ] || { say 'dispatch: --brief <existing file> is required'; return 2; }
  if [ -n "$resume" ]; then
    printf '%s' "$resume" | grep -E '^[0-9a-fA-F-]{8,64}$' >/dev/null || { say 'dispatch: --resume takes a session id'; return 2; }
  fi
  # --config-dir runs the session on another Claude account;
  # `env` works whether the terminal runs the line through a shell or execs it.
  # Without it, the session runs on the dispatcher's own account: a tmux window gets the tmux
  # server's environment, not the caller's (measured on tmux 3.8), so a CLAUDE_CONFIG_DIR the
  # caller has is named on the line — and folder trust is read from that account's config.
  if [ -n "$cfg" ]; then
    [ -d "$cfg" ] || { say "dispatch: --config-dir $cfg is not a directory"; return 2; }
  elif [ -n "${CLAUDE_CONFIG_DIR:-}" ] && [ -d "$CLAUDE_CONFIG_DIR" ]; then
    cfg=$CLAUDE_CONFIG_DIR
  fi
  [ -n "$cfg" ] && env="env CLAUDE_CONFIG_DIR=$(_q "$cfg") "
  # The main checkout is no workspace. A session for the person opens there, where the session that
  # spawns it runs (highness#465), and makes its own workspace when it later edits; one that ran
  # there can go on (--resume, highness#265). Always in a terminal of its own: the live agents
  # there are other sessions (a coordinator often), and typing the brief into one would hand it
  # to the wrong chat.
  if [ -d "$path" ] && [ "$(hi_path "$path")" = "$MAIN" ]; then
    if [ -n "$resume" ] && _session_live "$resume"; then
      printf '%s\t%s\t%s\n' "$resume" busy ''
      say "dispatch: session $resume already runs — not resuming it twice; give it the brief there: $brief"
      return 3
    fi
    sel=''; [ "$BACKEND" = orca ] && sel=$(_siblings | awk -F'\t' -v p="$MAIN" '$1 == p { if (!f++) print $3 }')
    row=$(printf '%s\t%s\t\t\tmain\t\t%s\t\t\t' "$MAIN" "$sel" "$REPO")
  else
    row=$(_find --path "$path") || { say "dispatch: $path is not a workspace of this repo"; return 1; }
    _refuse_broken dispatch "$(_col "$row" 1)" && return 1   # not 3: that reads as busy, try later
  fi
  wt=$(_col "$row" 1); sel=$(_col "$row" 2); kind=$(_col "$row" 5); key=$(_col "$row" 6)
  [ -n "$name" ] || name=$(_col "$row" 7)
  [ -n "$name" ] || name=${wt##*/}
  if [ "$kind" = main ]; then   # several sessions share this tree: the brief is named after its own
    if [ -n "$resume" ]; then
      uuid=$(printf '%s' "$resume" | LC_ALL=C tr '[:upper:]' '[:lower:]')
    else
      uuid=$(_uuid)
      [ -n "$uuid" ] || { say 'dispatch: cannot make a session id (no HI_UUID, uuidgen or /proc uuid)'; return 1; }
    fi
  fi
  mkdir -p "$STORE/briefs" || return 1
  dst="$STORE/briefs/${wt##*/}.md"
  [ "$kind" != main ] || dst="$STORE/briefs/${wt##*/}-$uuid.md"
  [ "$brief" -ef "$dst" ] || cp "$brief" "$dst" || return 1
  # A workspace with a live agent session gets the brief in that session, never a second one
  # beside it (a second session overwrote the recorded one). Busy → refuse: typing into
  # a running turn could answer a permission prompt. --resume too: resuming a session that is
  # live elsewhere would run it twice.
  if [ "$kind" = main ]; then rc=1; else handle=$(_live_agent "$wt" "$sel"); rc=$?; fi
  if [ "$rc" = 0 ]; then
    uuid=${resume:-$(_col "$row" 9)}
    tmp=$(mktemp "${TMPDIR:-/tmp}/hi-send.XXXXXX") || return 1
    printf 'Read %s and follow it.' "$dst" > "$tmp"
    # Orca's idle is not the session's: a dialog or a running turn means typing now could answer
    # that dialog. Refused like a busy session (highness#24). The session's own hook line decides
    # first (highness#27); without one the screen does: rows above the composer that move between
    # two reads HI_MOTION_WAIT seconds apart (default 2) are a running turn; on a still screen the
    # dialog rules tell a dialog from idle. The last read is the echo count before the send.
    # A hook line may only add caution: when it says idle, a dialog or the mode line of a turn on
    # the one screen read still refuses — a dialog no hook reports (a server approval, a trust
    # prompt) would take the brief's Enter as its answer.
    _screen_echo "$handle" "Read $dst and follow it."
    if hs=$(_hook_state "$wt" "$uuid"); then
      state=$(_col "$hs" 1); src=hooks
      if [ "$state" = idle ]; then
        read -r _ _ sstate <<EOF
$_ECHO
EOF
        case "$sstate" in blocked|working) state=$sstate; src=veto ;; esac
      fi
    else
      above=$_ABOVE; sleep "${HI_MOTION_WAIT:-2}"
      _screen_echo "$handle" "Read $dst and follow it."
      read -r where _ state <<EOF
$_ECHO
EOF
      src=screen
      [ "$where" != none ] && [ "$state" = idle ] && _moved "$above" "$_ABOVE" && state=working
    fi
    read -r _ before _ <<EOF
$_ECHO
EOF
    if [ "$state" = blocked ] || [ "$state" = working ]; then
      rm -f "$tmp"
      printf '%s\t%s\t%s\n' "$uuid" busy ''
      if [ "$state" = blocked ]; then
        say "dispatch: the session in $wt (terminal $handle) $(case "$src" in (hooks) echo 'is on a dialog (its hooks say so)' ;; (veto) echo 'shows a dialog its hooks did not report' ;; (*) echo 'shows a dialog' ;; esac) waiting for an answer — not typing into it; answer it, then rerun dispatch; brief: $dst"
      else
        say "dispatch: a session is mid-turn in $wt ($(case "$src" in (hooks) echo 'its hooks say a turn runs' ;; (veto) echo 'its screen shows a turn its hooks did not report' ;; (*) echo 'its screen shows a turn running' ;; esac), terminal $handle) — not starting a second one; give it $dst when it is idle, or rerun dispatch then"
      fi
      [ -n "$_SEND_SCREEN" ] && say "  screen tail:" && printf '%s\n' "$_SEND_SCREEN" | sed 's/^/    /' >&2
      return 3
    fi
    sent=$(date +%s)
    js=$(HI_CONFIRMED=1 bash "$ORCA_SH" send "$handle" "$tmp" 2>/dev/null </dev/null | unsurrogate)
    rm -f "$tmp"
    if [ "$(printf '%s' "$js" | jq -r 'if .ok == true and .result.send.accepted != false then "y" else "n" end' 2>/dev/null)" = y ]; then
      # Accepted is not taken: a swallowed Enter leaves the brief in the composer (highness#14).
      # Never resend here: a send Orca could not observe has landed before, and a second one
      # submits the brief twice.
      if _send_taken "$js" "$handle" "Read $dst and follow it." "${before:-0}" "$wt" "$uuid" "$sent"; then
        _rec_set "$kind" "$key" dispatched send || say 'dispatch: could not record the dispatch'
        printf '%s\t%s\t%s\n' "$uuid" send "$handle"
        say "dispatched \"$name\" into its live session (terminal $handle)${uuid:+ — resume: cd $wt && claude --resume $uuid}"
        [ "$_SEND_STATE" = blocked ] && say "  it opened a dialog at once — look at that terminal"
        return 0
      fi
      _rec_set "$kind" "$key" dispatched unconfirmed || say 'dispatch: could not record the dispatch'
      printf '%s\t%s\t%s\n' "$uuid" unconfirmed "$handle"
      say "dispatch: typed the brief into the live session in $wt (terminal $handle), but neither Orca nor its screen shows it was taken (Orca: $(printf '%s' "$js" | jq -r '[(.result.send.prompt.stages // [] | join(" -> ")), (.result.send.prompt.observation // empty)] | map(select(. != "")) | join(", ") | if . == "" then "no receipt" else . end' 2>/dev/null)). Look at that terminal before sending again — a resend can submit it twice; brief: $dst"
      [ -n "$_SEND_SCREEN" ] && say "  screen tail:" && printf '%s\n' "$_SEND_SCREEN" | sed 's/^/    /' >&2
      return 5
    fi
    say "dispatch: sending to the live session in $wt (terminal $handle) failed — not starting a second one; brief: $dst"
    return 1
  elif [ "$rc" = 3 ]; then
    uuid=${resume:-$(_col "$row" 9)}
    printf '%s\t%s\t%s\n' "$uuid" busy ''
    say "dispatch: a session is mid-turn in $wt — not starting a second one; give it $dst when it is idle, or rerun dispatch then"
    return 3
  elif [ "$rc" = 4 ]; then
    uuid=${resume:-$(_col "$row" 9)}
    printf '%s\t%s\t%s\n' "$uuid" chat ''
    say "dispatch: a chat session is open in $wt and Orca cannot type into a chat from the CLI — not starting a second one; paste \"Read $dst and follow it.\" into that chat, or close it and rerun dispatch"
    return 3
  fi
  handle=''
  # A new session is always an agent terminal, whatever the person's Chat/CLI setting
  # (`orca agent launch` would follow it): the next dispatch must be able to type into it,
  # and Orca's CLI cannot reach a chat — orchestration mail reaches only worker-start
  # workers, which are supervised, not handed off — nor give one --session-id or --add-dir.
  # Measured on Orca 1.4.252 (highness#10).
  # The worker's first Reads are the brief and the plugin's references (reference/*.md),
  # both outside its workspace: with blockReadsOutsideWorkingDirectories
  # each one is a permission prompt nobody watches. --add-dir takes several values, so
  # it goes before --session-id/--resume: an option ends its list, the prompt would not.
  # Both are read, never written: --settings denies edits there (_deny_edits). So are the
  # extra read-only dirs of dispatch.read_dirs (another plugin's files, highness#22).
  rdirs=$(_read_dirs "$wt")
  dirs="--add-dir $(_q "$STORE/briefs") --add-dir $(_q "$(_plugin_dir)")"
  while IFS= read -r d; do
    [ -n "$d" ] && dirs="$dirs --add-dir $(_q "$d")"
  done <<EOF
$rdirs
EOF
  # --pretool <command>: a PreToolUse hook of this session only, in the same --settings — how the
  # budget hold reaches an autostarted worker and never the person's own sessions (highness#36).
  # A session it is typed into keeps the settings it was started with.
  if [ -n "$pretool" ]; then
    dirs="$dirs --settings $(_q "$(_deny_edits "$wt" "$rdirs" | jq -c --arg c "$pretool" '. + {hooks: {PreToolUse: [{hooks: [{type: "command", command: $c}]}]}}')")"
  else
    dirs="$dirs --settings $(_q "$(_deny_edits "$wt" "$rdirs")")"
  fi
  _pretrust "$wt" "$cfg" "$kind"
  if [ -n "$resume" ]; then
    uuid=$(printf '%s' "$resume" | LC_ALL=C tr '[:upper:]' '[:lower:]')
    line="$env$(_q "$CLAUDE") $dirs --resume $uuid${DISPATCH_FLAGS:+ $DISPATCH_FLAGS} $(_q "Read $dst and follow it.")"
  else
    [ "$kind" = main ] || uuid=$(_uuid)
    [ -n "$uuid" ] || { say 'dispatch: cannot make a session id (no HI_UUID, uuidgen or /proc uuid)'; return 1; }
    line="$env$(_q "$CLAUDE") $dirs --session-id $uuid --name $(_q "$name")${DISPATCH_FLAGS:+ $DISPATCH_FLAGS} $(_q "Read $dst and follow it.")"
  fi

  sent=$(date +%s)
  if [ -n "$sel" ] && [ -n "$ORCA" ]; then
    js=$(orca_terminal "$ORCA" create --worktree "$(_osel "$sel" "$wt")" --title "$name" --command "$line")
    if [ "$(printf '%s' "$js" | jq -r '.ok // false' 2>/dev/null)" = true ]; then
      via=orca
      handle=$(printf '%s' "$js" | jq -r '.result.terminal.handle // .result.handle // ""' 2>/dev/null)
    else
      say "orca terminal create failed ($(printf '%s' "$js" | jq -r '.error.code // "no output"' 2>/dev/null)) — trying tmux"
    fi
  fi
  T=${HI_TMUX:-tmux}
  if [ "$via" = print ] && [ "$T" != none ] && command -v "$T" >/dev/null 2>&1; then
    "$T" has-session -t hi 2>/dev/null || "$T" new-session -d -s hi -c "$HOME" 2>/dev/null || T=none
    if [ "$T" != none ] && wid=$("$T" new-window -d -P -F '#{window_id}' -t hi: -n "$name" -c "$wt" "$line" 2>/dev/null); then
      via=tmux; handle="hi:$name"
    fi
  fi
  if [ "$kind" = main ]; then :   # no workspace, no record
  elif [ -n "$cfg" ]; then
    _rec_set "$kind" "$key" session "$uuid" dispatched "$via" config_dir "$cfg" || say 'dispatch: could not record the session id'
  else
    _rec_set "$kind" "$key" session "$uuid" dispatched "$via" || say 'dispatch: could not record the session id'
  fi
  printf '%s\t%s\t%s\n' "$uuid" "$via" "$handle"
  [ "$via" = print ] && printf 'cd %s && %s\n' "$(_q "$wt")" "$line"
  say "dispatched \"$name\" ($via) — resume: cd $(_q "$wt") && ${cfg:+CLAUDE_CONFIG_DIR=$(_q "$cfg") }claude --resume $uuid"
  # A started terminal is not a working session: one that opens on a dialog (folder trust, an
  # MCP server's question) sits there until someone looks. A dialog the turn opens later (a
  # read outside the workspace) is past this watch, which ends at the first running turn.
  case "$via" in orca|tmux) ;; *) return 0 ;; esac
  [ "$via" = tmux ] && handle=${wid:-$handle}
  _launch_watch "$via" "$handle" "$wt" "$uuid" "$sent" && return 0
  case "$_LAUNCH_ASKS" in
    ''|dialog) say "dispatch: the new session in $wt opened a dialog and waits for an answer — look at that terminal" ;;
    *) say "dispatch: the new session in $wt stopped on $(screen_say "$_LAUNCH_ASKS") — nothing runs until someone answers it in that terminal$(case "$_LAUNCH_ASKS" in (trust) echo ' (or trusts the repo once, then dispatches again)' ;; (imports) echo " (or answers it once in $MAIN, then dispatches again)" ;; esac)" ;;
  esac
  [ -n "$_SEND_SCREEN" ] && say "  screen tail:" && printf '%s\n' "$_SEND_SCREEN" | sed 's/^/    /' >&2
  return 6
}

# _facts_load: FACTS, the tickets whose facts name a workspace (the register and, once closed, the
# log; hi-crew writes them), one per line: workspace<TAB>pr<TAB>root<TAB>closed at (empty: open).
# The closed ones come first, oldest to newest, then the open ones: the last line of a path is the
# one that speaks for it. Read once per run; nothing is created on a box that has no register.
FACTS=''
_facts_load() {
  local s="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}" row="($WS_PATH) as \$w | [\$w, (.pr // \"\"), (.root // \"\")"
  [ -d "$s/register" ] || return 0
  FACTS=$({
    bash "$HERE/register.sh" log read --kind decision |
      jq -r 'select(.crew == "closed" and (.facts | type) == "object") | (.at // "") as $at | .facts | '"$row"', $at] | @tsv'
    bash "$HERE/register.sh" list | jq -rs 'sort_by(.created_at // "") | .[] | select(has("key")) | '"$row"', ""] | @tsv'
  } 2>/dev/null </dev/null | _norm1)
}

# _facts_pr <workspace>: url<TAB>root of the PR its ticket's facts record; exit 1 when there is none.
# Facts closed before this tree was made (its first HEAD reflog entry) are about an earlier tree at
# the same path, so they say nothing about this one.
_facts_pr() {
  local f at born
  f=$(printf '%s\n' "$FACTS" | awk -F'\t' -v p="$1" '$1 == p { l = $0 } END { print l }')
  [ -n "$(_col "$f" 2)" ] || return 1
  at=$(_col "$f" 4)
  if [ -n "$at" ]; then
    ! _broken "$1" || return 1   # its reflog cannot be read, so closed facts do not speak for it
    at=$(jq -rn --arg t "$at" '$t | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601' 2>/dev/null) || return 1
    born=$(git -C "$1" reflog show --date=unix --format=%gd HEAD -- 2>/dev/null | tail -1 | sed 's/.*{\([0-9]*\)}$/\1/')
    [ -n "$born" ] && [ "$born" -le "$at" ] 2>/dev/null || return 1
  fi
  printf '%s\n' "$f" | cut -f2,3
}

# _elsewhere <pr url>: exit 0 when the PR is in another repo than origin's (owner/repo compared,
# the host ignored, as in config.sh).
_elsewhere() {
  local o u
  u=$(printf '%s\n' "$1" | sed -E 's,/pulls?/[0-9]+.*$,,' | awk -F/ 'NF >= 2 { print tolower($(NF-1) "/" $NF) }')
  o=$(git -C "$MAIN" config --get remote.origin.url 2>/dev/null) || o=''
  o=${o%/}; o=${o%.git}; o=${o##*:}
  [ -n "$u" ] && [ "$u" != "$(printf '%s\n' "$o" | awk -F/ 'NF >= 2 { print tolower($(NF-1) "/" $NF) }')" ]
}

# _nested_work <workspace>: the first git tree inside it with uncommitted changes or commits on no
# remote; exit 1 when there is none. Asked when the PR is in another repo: its clone may have been
# made in here, where this repo ignores it, and removing the workspace would take its work along.
_nested_work() {
  local g d
  while IFS= read -r g; do
    [ -n "$g" ] || continue
    d=${g%/.git}
    if [ -n "$(git -C "$d" status --porcelain 2>&1)" ] ||
       [ -n "$(git -C "$d" log -1 --format=%h HEAD --branches --not --remotes -- 2>&1)" ]; then
      printf '%s\n' "$d"; return 0
    fi
  done <<EOF
$(find "$1" -mindepth 2 -maxdepth 4 -name .git -prune 2>/dev/null)
EOF
  return 1
}

# _ask_pr <forge.sh arguments…>: the forge's answer as _pr prints it. Whatever cannot be read (no
# credential, a host no one configured, the network) is unknown, never none.
_ask_pr() {
  local js
  js=$(cd "$MAIN" && bash "$HERE/forge.sh" "$@" 2>/dev/null </dev/null) || { echo unknown; return; }
  printf '%s' "$js" | jq -er 'if .state == "none" or .state == "unknown" then .state
    else [.state, .number, .head] | @tsv end' 2>/dev/null || echo unknown
}

# _pr <kind> <key> <branch> <path>: state<TAB>number<TAB>head commit, or none/unknown, from the PR's
# own forge (forge.sh): by the url in the ticket's facts (that PR may be in another repo), else by
# the review's number or the branch. A fourth field, `elsewhere`, marks a PR of another repo.
_pr() {
  local f root
  if f=$(_facts_pr "$4"); then
    root=$(_col "$f" 2); f=$(_col "$f" 1)
    # The facts' root is the coordinator's, so its own forge command may answer (forge.sh).
    if [ -n "$root" ] && [ -d "$root" ]; then root=$(_ask_pr --root "$root" pr view "$f")
    else root=$(_ask_pr pr view "$f"); fi
    if _elsewhere "$f"; then
      printf '%s\t%s\t%s\telsewhere\n' "$(_col "$root" 1)" "$(printf '%s\n' "$root" | cut -s -f2)" "$(printf '%s\n' "$root" | cut -s -f3)"
    else printf '%s\n' "$root"; fi
    return
  fi
  if [ "$1" = review ]; then _ask_pr pr view --number "$2"; return; fi
  [ -n "$3" ] || { echo none; return; }
  # The PR's head is the branch on origin, which the local one may not be named after
  # (fix/x tracking origin/bug/x): the upstream's name first, then the local name.
  local up h t out=none
  up=$(git -C "$MAIN" for-each-ref --format='%(upstream:lstrip=3)' "refs/heads/$3" 2>/dev/null) || up=''
  # A branch cut from origin/main tracks it: the trunk is never a ticket's PR head (a release PR
  # from main would be read as this workspace's, and a fresh tree at its tip as merged).
  t=$(_trunk) && [ "$up" = "${t#origin/}" ] && up=''
  for h in $up "$3"; do
    out=$(_ask_pr pr view --head "$h")
    [ "$out" = none ] || break
    [ "$h" != "$3" ] || break
  done
  printf '%s\n' "$out"
}

# _terminal <wt> <name> <sel>: none | idle | busy (Orca) | open (a tmux window of that name) | unknown: Orca
# is on this machine and did not say (ORCA_DOWN: why it cannot be asked at all, set before `list --state` and
# remove-if-safe). Silence is never `none`.
# Orca agents are agent terminals and chats (orca.sh agents); a bare shell never counts. A
# terminal Orca gave no status for is waited on (tui-idle, 2 s), as before #10.
_terminal() {
  local h kind v ag st=none busy=0 T
  # A Claude session in its turn here, whatever it runs in: its own hooks say so (session-state.sh).
  ag=$(bash "$SS_SH" list 2>/dev/null </dev/null | P=$1 awk -F'\t' '($1 == "working" || $1 == "blocked") && ($8 == ENVIRON["P"] || index($8, ENVIRON["P"] "/") == 1)')
  [ -z "$ag" ] || { echo busy; return; }
  [ -z "$ORCA_DOWN" ] || { echo unknown; return; }
  # Asked with no Orca id too: a list that failed a moment ago leaves it empty.
  if [ -n "$ORCA" ]; then
    ag=$(HI_AGENTS_STRICT=1 bash "$ORCA_SH" agents "$1" 2>/dev/null </dev/null) || { echo unknown; return; }
    while IFS="$(printf '\t')" read -r h kind v; do
      [ -n "$h" ] || continue
      [ "$kind:$v" = terminal:unknown ] && { if _tui_idle "$h"; then v=idle; else v=busy; fi; }
      if [ "$v" = idle ]; then st=idle; else busy=1; fi
    done <<AGENTS
$ag
AGENTS
    [ "$busy" = 1 ] && st=busy
    [ -z "$3$ag" ] || { printf '%s\n' "$st"; return; }
  fi
  T=${HI_TMUX:-tmux}
  if [ "$T" != none ] && command -v "$T" >/dev/null 2>&1 &&
     "$T" list-windows -t hi -F '#{window_name}' 2>/dev/null | grep -Fx -- "$2" >/dev/null; then
    st=open
  fi
  printf '%s\n' "$st"
}

# _trunk: the remote trunk (origin/HEAD, e.g. origin/main); exit 1 when origin/HEAD is unset.
_trunk() { git -C "$MAIN" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null; }

# _in_trunk <sha>: exit 0 when <sha> is reachable from the remote trunk, or its tree is (a squash
# merge), so nothing on it is lost.
# _landed_past <pr head> <HEAD>: HEAD descends from the PR's final head and is itself in trunk.
_landed_past() {
  local t
  [ -n "$1" ] && t=$(_trunk) || return 1
  git -C "$MAIN" merge-base --is-ancestor "$1" "$2" 2>/dev/null &&
    git -C "$MAIN" merge-base --is-ancestor "$2" "$t" 2>/dev/null
}

# _behind_pr <pr head> <HEAD>: HEAD only lags the PR's final head (an ancestor of it, off trunk):
# all it holds is in that head, which the forge keeps (highness#196). A HEAD in trunk is left
# out: that is a fresh tree on a reused branch name, not work of this PR.
_behind_pr() {
  local t
  [ -n "$1" ] && [ "$1" != "$2" ] && t=$(_trunk) || return 1
  git -C "$MAIN" merge-base --is-ancestor "$2" "$1" 2>/dev/null &&
    ! git -C "$MAIN" merge-base --is-ancestor "$2" "$t" 2>/dev/null
}

# _merged_back <pr head> <HEAD>: HEAD descends from the PR's final head and its tree is exactly a
# trunk commit's made after the PR forked — the trunk merged into the branch after the PR's
# squash, with nothing of its own on top (highness#196). _in_trunk refuses this tree (it equals
# the fork point's, the merged trunk commit), so it is asked here, where descending from the PR
# head tells it from a fresh branch. Any commit with a change on top gives a tree no trunk
# commit has.
_merged_back() {
  local t tree
  [ -n "$1" ] && [ "$1" != "$2" ] && t=$(_trunk) || return 1
  git -C "$MAIN" merge-base --is-ancestor "$1" "$2" 2>/dev/null || return 1
  tree=$(git -C "$MAIN" rev-parse --verify --quiet "$2^{tree}") || return 1
  git -C "$MAIN" log --format=%T "$t" "^$1" -- 2>/dev/null | grep -Fx "$tree" >/dev/null   # no -q: see _is_wt
}

_in_trunk() {
  local t
  t=$(_trunk) || return 1
  git -C "$MAIN" merge-base --is-ancestor "$1" "$t" 2>/dev/null && return 0
  # A squash (or rebase) merge leaves <sha> off trunk, yet a trunk commit since their fork
  # point carries its exact tree: nothing on it is lost either. The tree must differ from the
  # fork point's, or a branch of empty commits would match any empty trunk commit.
  local mb tree
  mb=$(git -C "$MAIN" merge-base "$1" "$t" 2>/dev/null) || return 1
  tree=$(git -C "$MAIN" rev-parse --verify --quiet "$1^{tree}") || return 1
  [ "$tree" != "$(git -C "$MAIN" rev-parse "$mb^{tree}")" ] || return 1
  git -C "$MAIN" log --format=%T "$mb..$t" 2>/dev/null | grep -Fx "$tree" >/dev/null && return 0   # no -q: see _is_wt
  # Rebased onto trunk before it landed: new shas, so neither test above holds, yet
  # `git cherry` finds a patch-equivalent trunk commit for every one of them (all `-`). The
  # tree test above comes first: empty commits all share one patch id, so a branch of them
  # would match any empty trunk commit.
  local ch
  ch=$(git -C "$MAIN" cherry "$t" "$1" 2>/dev/null) || return 1
  # It says nothing of a merge commit, whose own changes (a conflict's resolution) may be nowhere else.
  [ -n "$ch" ] && ! printf '%s\n' "$ch" | grep -v '^- ' >/dev/null &&
    [ -z "$(git -C "$MAIN" rev-list -n 1 --merges "$t..$1" 2>&1)" ] && return 0
  # Squash-merged with the trunk moved on, then the branch deleted (highness#70): no trunk commit
  # carries the tree, and several commits squashed into one have no patch-equivalent. Yet when
  # every file the branch touched since the fork point reads the same in trunk as at <sha>,
  # nothing on it is lost. A branch that touched no file is left to the tests above (an empty
  # path list would make the second diff compare whole trees, and xargs may run it with none).
  # --no-renames: a rename lists its source too, so a file the branch moved away is checked gone.
  [ -n "$(git -C "$MAIN" diff --no-renames --name-only "$mb" "$1" 2>/dev/null)" ] || return 1
  git -C "$MAIN" diff --no-renames --name-only -z "$mb" "$1" 2>/dev/null |
    xargs -0 git --literal-pathspecs -C "$MAIN" diff --quiet "$t" "$1" -- 2>/dev/null
}

# _kept <sha> [<commit>…]: exit 0 when a removal, or a checkout, leaves <sha> with a name: it is on a ref (a HEAD
# is none), its work is in trunk, or it is in one of the commits given or in a pull request's head that `create`
# put a review on (a forced push leaves that one on no ref, and nobody here made it). What git cannot say is a no.
_kept() {
  local sha=$1 l c
  shift
  l=$(sw_git "$MAIN" rev-list -n 1 "$sha" --not --glob='refs/*' -- 2>/dev/null) || return 1
  [ -n "$l" ] && ! _in_trunk "$sha" || return 0
  for c in "$@" $(_rec_files | sed -n '/\/review-[0-9]*\.md$/p' | while IFS= read -r l; do sed -n 's/^head: \([0-9a-f]*\)$/\1/p' "$l"; done); do
    [ -n "$c" ] && git -C "$MAIN" merge-base --is-ancestor "$sha" "$c" 2>/dev/null && return 0
  done
  return 1
}

# _landed <kind> <key> <branch> <head> [<path>]: exit 0 when the work landed in trunk with no PR (a personal
# repo fast-forwards into main): HEAD is in origin/<trunk> AND moved past the commit the workspace
# started at. That start is the record's `base`, else the branch's oldest reflog entry (trees made
# before `base` was recorded); with neither it is not landed — a fresh tree is also in trunk.
# A detached HEAD (empty <branch>, e.g. a merge done on `checkout --detach origin/main`) has no
# reflog to fall back on, so only the record's base can tell. <path>: the record's base
# is read only when the record is this tree's (_rec_owns); another tree of the key started elsewhere.
_landed() {
  local base=''
  [ "$1" != review ] && [ -n "$4" ] || return 1
  _in_trunk "$4" || return 1
  if [ -z "${5:-}" ] || _rec_owns "$1" "$2" "$5"; then
    base=$(_rec_get "$1" "$2" base 2>/dev/null) || base=''
  fi
  [ -z "$base" ] && [ -n "$3" ] &&
    base=$(git -C "$MAIN" reflog show --format=%H "refs/heads/$3" -- 2>/dev/null | tail -1)
  [ -n "$base" ] && [ "$base" != "$4" ]
}

# _squashed_in <sha>: <sha> is off trunk, yet all it holds is in trunk (_in_trunk's later tests).
_squashed_in() {
  local t
  t=$(_trunk) || return 1
  ! git -C "$MAIN" merge-base --is-ancestor "$1" "$t" 2>/dev/null && _in_trunk "$1"
}

# _state <row>: dirty pushed ignored pr terminal age safe reasons (TSV). Read-only.
_state() {
  local row="$1" p b h kind key name sel pp dirty=0 pushed=- ignored=ok prs pr oid='' away='' term age now ct reasons=''
  p=$(_col "$row" 1); b=$(_col "$row" 3); h=$(_col "$row" 4); kind=$(_col "$row" 5)
  key=$(_col "$row" 6); name=$(_col "$row" 7); sel=$(_col "$row" 2)
  # A broken tree holds files nothing can account for: never safe, whatever its PR says.
  if _broken "$p"; then
    prs=$(_pr "$kind" "$key" "$b" "$p"); pr=$(_col "$prs" 1)
    case "$pr" in
      none|unknown) _landed "$kind" "$key" "$b" "$h" "$p" && pr=landed ;;
      *) pr="$pr#$(_col "$prs" 2)" ;;
    esac
    pp=$(cd "$p" 2>/dev/null && pwd -P)
    case "$CALLER_PWD/" in "$pp/"*) reasons='cwd;' ;; esac
    printf -- '-\t-\t-\t%s\t%s\t-\tno\t%sbroken\n' "$pr" "$(_terminal "$p" "$name" "$sel")" "$reasons"
    return
  fi
  # What git cannot say is as good as dirty.
  [ -z "$(sw_status "$p" || echo unreadable)" ] || dirty=1
  ws_unknown "$p" "$MAIN" >/dev/null; [ $? -eq 1 ] || ignored=unknown
  prs=$(_pr "$kind" "$key" "$b" "$p")
  case "$prs" in *"	elsewhere") away=1 ;; esac
  pr=$(_col "$prs" 1)
  case "$pr" in
    none|unknown) ;;
    *) pr="$pr#$(_col "$prs" 2)"; oid=$(_col "$prs" 3) ;;
  esac
  # An unreadable PR state does not block `landed`: the work is in trunk whatever a PR says, and a
  # forge no one configured never gives a state, so it would never be removable. Not when the PR is
  # in another repo: this trunk says nothing about that work.
  case "$away$pr" in none|unknown) _landed "$kind" "$key" "$b" "$h" "$p" && pr=landed ;; esac
  if [ "$kind" != review ]; then
    if [ -n "$oid" ] && [ "$h" = "$oid" ]; then pushed=yes
    elif [ -n "$(git -C "$p" branch -r --contains "$h" 2>/dev/null)" ]; then pushed=yes
    elif [ "$pr" = landed ] || _in_trunk "$h"; then pushed=yes   # its work is in trunk: nothing to lose
    elif _behind_pr "$oid" "$h" || _merged_back "$oid" "$h"; then pushed=yes   # in the PR head, or in trunk
    else pushed=no; fi
  elif ! _kept "$h" "$oid"; then pushed=no   # a commit made in the review, on no branch
  fi
  term=$(_terminal "$p" "$name" "$sel")
  now=$(date +%s); ct=$(git -C "$p" log -1 --format=%ct HEAD 2>/dev/null) || ct=$now
  age=$(( (now - ${ct:-$now}) / 86400 ))

  pp=$(cd "$p" 2>/dev/null && pwd -P)
  case "$CALLER_PWD/" in "$pp/"*) reasons="$reasons;cwd" ;; esac
  case "$pr" in
    open#*)  reasons="$reasons;pr-open" ;;
    unknown) reasons="$reasons;pr-unknown" ;;
    none)    if [ "$kind" = review ]; then reasons="$reasons;pr-unknown"; else reasons="$reasons;no-pr"; fi ;;
  esac
  [ "$dirty" = 1 ] && reasons="$reasons;dirty"
  [ "$pushed" = no ] && reasons="$reasons;unpushed"
  # A merged or closed PR finishes the work only at its own final head: a reused branch name
  # (a bounced ticket, an adopted branch, commits pushed after the merge) carries an old PR.
  # Past that head is fine when HEAD still holds it and HEAD is in trunk: `land` merges the trunk
  # into the branch and fast-forwards the trunk to that merge without pushing the branch.
  # Nor when HEAD has commits of its own off trunk and all they hold is in trunk (a squash merged
  # after the trunk moved on, highness#70). A HEAD already in trunk stays stale: that is a fresh
  # tree on a reused branch name, new work about to start. Nor when HEAD only lags the PR's head,
  # or is the trunk merged in after the PR's squash with nothing on top (highness#196). Nor when the
  # PR is in another repo (its facts name this tree) and HEAD is in trunk here: that head is never
  # this HEAD, and the tree holds nothing of its own.
  case "$pr" in
    merged#*|closed#*) [ "$kind" != review ] && [ "$pushed" = yes ] && [ "$h" != "$oid" ] &&
                       ! { [ -n "$away" ] && _in_trunk "$h"; } &&
                       ! _landed_past "$oid" "$h" && ! _squashed_in "$h" &&
                       ! _behind_pr "$oid" "$h" && ! _merged_back "$oid" "$h" && reasons="$reasons;pr-stale" ;;
  esac
  if [ -n "$away" ] && _nested_work "$p" >/dev/null; then reasons="$reasons;nested"
  elif [ "$ignored" = unknown ]; then reasons="$reasons;ignored"; fi
  case "$term" in busy) reasons="$reasons;busy" ;; unknown) reasons="$reasons;agent-unknown" ;; open) reasons="$reasons;open-window" ;; esac
  reasons=${reasons#;}
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$dirty" "$pushed" "$ignored" "$pr" "$term" "$age" \
    "$([ -z "$reasons" ] && echo yes || echo no)" "$reasons"
}

_rows_state() {
  local rows row
  rows=$(_rows) || return 1
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    # </dev/null: gh and orca may read stdin, which here is the rest of the rows.
    printf '%s\t%s\n' "$row" "$(_state "$row" </dev/null)"
  done <<EOF
$rows
EOF
}

# _reason_text <code> <row> <state>: the sentence the owner reads.
_reason_text() {
  case "$1" in
    cwd)         echo 'this session is inside it' ;;
    broken)      _broken_text "$(_col "$2" 1)" ;;
    pr-open)     echo "PR #$(_col "$3" 4 | sed 's/^open#//') is open" ;;
    pr-unknown)  echo 'cannot read the PR state from its forge (no access, a host missing from `forges` in the highness config, or no such PR)' ;;
    no-pr)       echo 'no PR, and no commit of its own in origin/HEAD yet (a fresh workspace, or work not landed)' ;;
    pr-stale)    echo "PR #$(_col "$3" 4 | sed 's/^[a-z]*#//') is $(_col "$3" 4 | sed 's/#.*//'), but HEAD $(_col "$2" 4 | cut -c1-8) is not its final head (new work on a reused branch?)" ;;
    dirty)       echo 'uncommitted changes' ;;
    unpushed)    echo "HEAD $(_col "$2" 4 | cut -c1-8) is neither the PR's final head nor on any remote branch" ;;
    ignored)     echo "git ignores a file in it that nothing says can be made again: $(ws_unknown "$(_col "$2" 1)" "$MAIN")" ;;
    nested)      echo "$(_nested_work "$(_col "$2" 1)") inside it has uncommitted changes or commits on no remote" ;;
    busy)        echo 'an agent here is busy (a terminal or a chat)' ;;
    agent-unknown) echo "${ORCA_DOWN:-Orca did not say who is in it}" ;;
    open-window) echo "its tmux window (hi:$(_col "$2" 7)) is still open" ;;
    *)           echo "$1" ;;
  esac
}

# _guard_target <path>: sets TROW, or exit 2; exit 0 with TROW empty when <path> is already
# gone. Only a workspace of THIS repo, never the main checkout (the row list excludes it), never
# the workspace the caller stands in.
_guard_target() {
  local p="${1:-}" pp
  [ -n "$p" ] || { say 'refusing an empty path'; return 2; }
  # A tree whose directory is gone is still listed until a prune: drop the asked one first, so a path
  # removed by hand or by Orca reads as gone, not as a workspace to remove. A name finds no such tree.
  case "$p" in
    */*) _prune_missing "$(hi_path "$p")"
         TROW=$(_find --path "$p" 2>/dev/null) || TROW='' ;;
    *)   TROW=$(_find_name "$p") || return 2 ;;
  esac
  # A path that no longer exists was removed already (by another caller, a sweep, Orca's UI):
  # say so, not "not a workspace of this repo", which reads as a wrong path (highness#70).
  # The end state a remove asks for holds, so its caller gets 0 (TROW stays empty: nothing to do).
  if [ -z "$TROW" ] && [ "${p#*/}" != "$p" ] && [ ! -e "$p" ]; then
    say "$p is already gone (no such directory, and git no longer lists it as a worktree) — nothing to remove"
    return 0
  fi
  [ -n "$TROW" ] || {
    say "$p is not a workspace of this repo (the main checkout, another repo, or not a worktree; give its path, folder or name) — nothing removed"
    return 2; }
  pp=$(cd "$(_col "$TROW" 1)" 2>/dev/null && pwd -P)
  case "$CALLER_PWD/" in
    "$pp/"*) say "refusing to remove $(_col "$TROW" 1): this session is inside it"; return 2 ;;
  esac
  return 0
}

# _find_name <word>: the one row whose folder or record name (the name Orca shows) is <word>;
# nothing when none is. Two or more: says which, exit 1 — a name never picks one of several.
_find_name() {
  local hit
  hit=$(_rows | awk -F'\t' -v v="$1" '{ f = $1; sub(/.*\//, "", f) } f == v || $7 == v')
  case "$(printf '%s' "$hit" | grep -c .)" in
    0|1) printf '%s' "$hit"; return 0 ;;
  esac
  say "$1 names more than one workspace — give the path of one; nothing removed:"
  printf '%s\n' "$hit" | cut -f1 | sed 's/^/  /' >&2
  return 1
}

# grep reads to the end (no -q): under pipefail, `grep -q` quitting at its match kills git with
# SIGPIPE once the list outgrows a pipe write, and a live tree then reads as gone (highness#70:
# create called a fresh tree "removed while setup ran" in a repo with 43 worktrees).
# Git's own spelling or hi_path's: a row's path is the second, and may be gone by now.
_is_wt() {
  local l
  l=$(git -C "$MAIN" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
  printf '%s\n' "$l" | grep -Fx -- "$1" >/dev/null || printf '%s\n' "$l" | _norm1 | grep -Fx -- "$1" >/dev/null
}

# _gone <path> <secs>: prune until <path> is neither a directory nor a worktree, or <secs> pass.
# <path> is being removed, so a half-done removal that took its `.git` drops its record too.
_gone() {
  local end=$(( $(date +%s) + $2 ))
  while :; do
    _prune_missing "$1"
    ! _broken "$1" || _drop_record "$1"
    [ -d "$1" ] || _is_wt "$1" || return 0
    [ "$(date +%s)" -lt "$end" ] || return 1
    sleep 0.5
  done
}

# _forget_record <kind> <key> <path>: what any removal clears of hi's own.
_forget_record() {
  [ "$1" = review ] && git -C "$MAIN" update-ref -d "refs/hi-review/$2" >/dev/null 2>&1
  # The record is per key: clear it only when it names this tree, or removing an old tree of a
  # ticket would blank the live one's record.
  [ "$(_rec_get "$1" "$2" workspace 2>/dev/null)" = "$3" ] &&
    _rec_set "$1" "$2" workspace '' >/dev/null 2>&1
  return 0
}

# _remove_broken <path> <branch> <head> <kind> <key> <name> <session>: clear git's record of a
# broken tree and leave its folder. No Orca rm, which deletes the folder, and no teardown.
_remove_broken() {
  local rc=0 was
  _drop_record "$1" || rc=$?
  case "$rc" in
    2) say "$1 is broken and locked: \`git worktree unlock $(_q "$1")\`, then remove again — nothing removed"; return 1 ;;
    3) say "$1 is broken, and $DROP_KEPT. \`git worktree repair $(_q "$1")\` in the main checkout brings the workspace back; save what is there, then remove again — nothing removed"; return 1 ;;
    1) say "$1 is broken, but git's record of it could not be deleted — nothing removed"; return 1 ;;
  esac
  _forget_record "$4" "$5" "$1"
  if [ -n "$2" ]; then was="branch $2 is kept"; else was="it was detached at $3 (keep that commit: git branch <name> $3)"; fi
  say "cleared git's record of the broken workspace \"$6\": the folder $1 stays with everything in it — $was${7:+ — resume the chat: claude --resume $7}"
}

# _teardown <path>: the repo's own teardown in it. Exit 1 only for the sweep (GENTLE): it failed, or left
# something that holds the workspace.
_teardown() {
  local td="${HI_WT_TEARDOWN:-$HERE/worktree-teardown.sh}" rc=0 out
  if [ -z "$GENTLE" ]; then
    [ ! -f "$td" ] || (cd "$1" && bash "$td") >&2 || say "teardown exited $? (non-fatal)"
    return 0
  fi
  # A hung one would hold the sweep's lock, and with it every later sweep.
  # Its clock runs from here, not in the workspace: there it would be a process at work in it.
  # Its words go through a file: what it leaves running would keep a pipe open.
  if [ -f "$td" ]; then
    out=$(mktemp "${TMPDIR:-/tmp}/hi-teardown.XXXXXX") || { say "kept: no temporary file for the repo's teardown"; return 1; }
    timed "${HI_SWEEP_TEARDOWN:-900}" env HI_TEARDOWN_STRICT=1 bash -c 'cd "$1" && exec bash "$2"' _ "$1" "$td" >"$out" 2>&1 </dev/null || rc=$?
    cat "$out" >&2; rm -f "$out"
  fi
  [ "$rc" -ne 124 ] || { say "kept: the repo's teardown did not end in ${HI_SWEEP_TEARDOWN:-900}s"; return 1; }
  [ "$rc" -eq 0 ] || { say "kept: the repo's teardown failed (exit $rc)"; return 1; }
  ! sw_hold "$TROW" again || { say "kept after its teardown: $SW_TEXT"; return 1; }
}

# _do_remove: removes TROW's workspace. 0 removed (a broken one: its record cleared, the folder
# kept), 1 failed (nothing removed), 4 leaked. GENTLE (the sweep): without --force, so git and Orca
# refuse what they would lose, and asked once more after the teardown, which may run for minutes.
# UNFORCED (remove-if-safe): only without --force.
GENTLE='' UNFORCED=''
_do_remove() {
  local p sel b h kind key name session js code out n bnote wait force=--force rc=0
  [ -z "$GENTLE$UNFORCED" ] || force=''
  p=$(_col "$TROW" 1); sel=$(_col "$TROW" 2); b=$(_col "$TROW" 3); h=$(_col "$TROW" 4); kind=$(_col "$TROW" 5)
  key=$(_col "$TROW" 6); name=$(_col "$TROW" 7); session=$(_col "$TROW" 9)
  [ -n "$p" ] || { say 'refusing an empty path'; return 1; }
  if _broken "$p"; then _remove_broken "$p" "$b" "$h" "$kind" "$key" "$name" "$session"; return; fi
  if [ -n "$sel" ] && [ -n "$ORCA" ]; then
    # Orca runs the repo's teardown only through an archive hook, and says nothing when it has none.
    if [ -n "$GENTLE" ] && (cd "$p" && bash "$HERE/worktree-teardown.sh" --has) 2>/dev/null; then
      # An orca.yaml in flow style is not read there, so "nothing runs" may be wrong.
      case "$(cd "$MAIN" && bash "$HERE/repo-setup.sh" status 2>/dev/null </dev/null |
        awk -F'\t' '$1 == "orca-yaml" && /flow style/ { f = 1 } $1 == "orca-archive" { t = $2 } END { print (f && (t == "UNWIRED" || t == "ABSENT")) ? "UNKNOWN" : t }')" in
        WIRED|LEGACY|TWICE) ;;
        UNWIRED|ABSENT) _teardown "$p" || return 1 ;;
        # SHADOWED, CONFLICT: Orca runs another command, which may or may not run this one.
        *) say 'kept: whether Orca runs the repo'"'"'s teardown cannot be told (the orca-archive row of /hi-space:repo-setup)'; return 1 ;;
      esac
    fi
    # --run-hooks: without it the repo's archive hook (test-DB teardown) is skipped.
    # In the sweep with an end: a hook that hangs would hold its lock.
    js=$([ -z "$GENTLE" ] || { timed "${HI_SWEEP_TEARDOWN:-900}" "$ORCA" worktree rm --worktree "$(_osel "$sel" "$p")" --run-hooks --json 2>/dev/null; exit; }
      "$ORCA" worktree rm --worktree "$(_osel "$sel" "$p")" $force --run-hooks --json 2>/dev/null)
    code=$(printf '%s' "$js" | jq -r '.error.code // empty' 2>/dev/null)
    if [ "$code" = worktree_archive_hook_failed ]; then
      say "the repo's archive hook failed, so Orca removed nothing: $(printf '%s' "$js" | jq -r '.error.message // "no message"' 2>/dev/null). Fix what it names and remove again; wt.sh never passes --allow-failed-archive-hook."
      return 1
    fi
  else
    _teardown "$p" || return 1
    # It may have run for minutes, and git does not refuse over an ignored file, a hidden change or a lost commit.
    [ -z "$UNFORCED" ] || ! _unsaved_now || { say "kept after its teardown: $SW_TEXT"; return 1; }
    [ -z "$UNFORCED" ] || case "$(_terminal "$p" "$name" "$sel")" in busy|unknown|open) say 'kept after its teardown: an agent may be at work in it now'; return 1 ;; esac
    out=$(git -C "$MAIN" worktree remove $force "$p" 2>&1) || say "git worktree remove: $out"
  fi
  # The filesystem decides, never `ok`: Orca has answered ok:false for a removal that
  # happened, and root-owned files a container wrote survive both git and Orca. Both
  # backends answer once the tree is gone (Orca 1.4.245+, measured ~2.5 s on 1.4.252); the
  # short wait only covers a slow filesystem and ends as soon as the tree is gone.
  wait=${HI_WT_RM_WAIT:-15}
  DROP_KEPT=''
  _gone "$p" "$wait"
  if [ -d "$p" ]; then
    [ -z "$DROP_KEPT" ] || { say "removal stopped halfway: $p is broken now, and $DROP_KEPT. \`git worktree repair $(_q "$p")\` in the main checkout brings the workspace back"; return 1; }
    if _is_wt "$p"; then
      say "removal failed: $p is still a worktree after ${wait}s${code:+ (orca: $code $(printf '%s' "$js" | jq -r '.error.message // empty' 2>/dev/null))}"
      return 1
    fi
    n=$(find "$p" -type f 2>/dev/null | wc -l | tr -d ' ')
    say "LEAKED the directory $p ($n files): git no longer knows it, but files remain — usually root-owned files a container wrote. Clear it by hand: sudo rm -rf $(_q "$p")"
    rc=4
  fi
  _forget_record "$kind" "$key" "$p"
  # A branch whose work is proven in — its head is in origin/<trunk>, or its PR merged at that
  # head — is deleted: nothing is lost. Any other branch is kept: both backends leave it alone
  # (Orca keeps the branch on rm since 1.4.246 unless given --delete-branch, never passed here).
  bnote=''
  if [ -n "$b" ] && { _in_trunk "$h" || _merged_at "$kind" "$key" "$b" "$h" "$p"; }; then
    if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$b" &&
       [ "$(git -C "$MAIN" rev-parse "refs/heads/$b")" != "$h" ]; then bnote=" — branch $b kept (it moved past ${h%"${h#????????}"})"
    else
      git -C "$MAIN" branch -D "$b" >/dev/null 2>&1
      bnote=" — branch $b deleted, its work is merged (back: git branch $b ${h%"${h#????????}"})"
    fi
  elif [ -n "$b" ]; then
    if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$b"; then bnote=" — branch $b kept"
    else bnote=" — branch $b is gone; it was at $h: git branch $b $h"; fi
  fi
  say "removed \"$name\" ($p)$bnote${session:+ — resume the chat: claude --resume $session}"
  return "$rc"
}

# _merged_at <kind> <key> <branch> <head> <path>: exit 0 when the branch's PR merged at exactly <head>.
_merged_at() {
  local prs
  [ "$1" != review ] || return 1
  prs=$(_pr "$1" "$2" "$3" "$5" </dev/null)
  [ "$(_col "$prs" 1)" = merged ] && [ "$(_col "$prs" 3)" = "$4" ]
}

cmd_remove() {
  local TROW
  _guard_target "${1:-}" || return 2
  [ -n "$TROW" ] || return 0   # already gone
  _do_remove
}

# remove-if-safe <path> [--no-pr]: what `list --state` calls safe, asked again for what the sweep asks and that
# does not see (sw_unsaved), and nothing forced: a file written after the checks makes git or Orca refuse.
# --no-pr: the caller knows its work ended with no pull request, so with all of it in trunk that is no reason to stay.
cmd_remove_if_safe() {
  local TROW st reasons nopr=''
  [ "${2:-}" != --no-pr ] || nopr=1
  _guard_target "${1:-}" || return 2
  [ -n "$TROW" ] || return 0   # already gone
  st=$(_state "$TROW"); reasons=$(_col "$st" 8)
  [ -z "$nopr" ] || ! _in_trunk "$(_col "$TROW" 4)" || reasons=$(printf '%s' "$reasons" | tr ';' '\n' | grep -vx no-pr | paste -sd ';' -)
  # Last, for the state above waits on the forge.
  SW_CODE='' SW_TEXT=''
  if ! _broken "$(_col "$TROW" 1)" && _unsaved_now; then
    # Whether a commit is nowhere else rests on what origin has now, not at the last fetch.
    if [ "$SW_CODE" = left ] && git -C "$MAIN" remote get-url origin >/dev/null 2>&1; then
      if _twice sw_fetch; then SW_CODE='' SW_TEXT=''; _unsaved_now || :
      else sw_stay unknown "$SW_TEXT"; fi
    fi
  fi
  if [ -n "$SW_CODE" ]; then
    case ";$reasons;" in *";$SW_CODE;"*) SW_CODE='' ;; *) reasons="${reasons:+$reasons;}$SW_CODE" ;; esac
  fi
  _remove_unless "$reasons" "$st"
}

# _unsaved_now: exit 0, SW_CODE and SW_TEXT saying what, when a removal of TROW's workspace could lose something now.
_unsaved_now() {
  local p g by=git
  p=$(_col "$TROW" 1)
  g=$(sw_git "$p" rev-parse --absolute-git-dir 2>/dev/null) || { sw_stay unknown 'git cannot read it'; return; }
  [ "$(sw_git "$p" rev-parse --verify -q HEAD 2>/dev/null)" = "$(_col "$TROW" 4)" ] || { sw_stay moved 'its HEAD moved just now'; return; }
  [ -z "$(_col "$TROW" 2)" ] || [ -z "$ORCA" ] || by=orca
  sw_unsaved "$p" "$g" "$by"
}

# _remove_unless <reasons> <state>: TROW's workspace is removed, never by force, when <reasons> is empty; else
# one `unsafe` line per reason (SW_CODE's text is SW_TEXT), exit 3.
_remove_unless() {
  local reasons=$1 st=$2 code UNFORCED=1
  if [ -n "$reasons" ]; then
    for code in $(printf '%s' "$reasons" | tr ';' ' '); do
      if [ "$code" = "$SW_CODE" ]; then printf 'unsafe\t%s\t%s\n' "$code" "$SW_TEXT"
      else printf 'unsafe\t%s\t%s\n' "$code" "$(_reason_text "$code" "$TROW" "$st")"; fi
    done
    return 3
  fi
  _do_remove   # Orca stops the idle terminals itself, once nothing makes it refuse
}

# _tracked_dirty <path>: exit 0 when <path> has uncommitted changes to tracked files. Untracked
# files do not count: a fast-forward that would overwrite one fails on its own, loudly.
_tracked_dirty() { [ -n "$(git -C "$1" status --porcelain --untracked-files=no 2>/dev/null)" ]; }

# _land_allowed <workspace> <branch>: the settings let <branch> go straight to the trunk. Exit 3 or 2 with the reason
# said. config.sh takes a file it cannot read for one that sets nothing, and here that would lift a ban, so each
# is read first: those it lists, and an umbrella's above, which it may not find when it is damaged.
_land_allowed() {
  local f d via
  d=$MAIN
  while IFS= read -r f; do
    [ -n "$f" ] && ! jq -e 'type == "object" and ((.land // {}) | type == "object")' "$f" >/dev/null 2>&1 || continue
    say "land: the settings in $f cannot be read (not valid JSON, or no jq here), so whether $2 may go straight to the trunk is not known: nothing landed"
    return 3
  done <<EOF
$(cd "$1" && bash "$HERE/config.sh" files 2>/dev/null)
$(while [ -n "${d%/*}" ] && [ "$d" != "${d%/*}" ]; do d=${d%/*}; [ ! -f "$d/repos.txt" ] || [ ! -f "$d/.claude/highness.json" ] || printf '%s\n' "$d/.claude/highness.json"; done)
EOF
  via=$(cd "$1" && bash "$HERE/config.sh" get .land.via 2>/dev/null) || via=push
  case "$via" in
    push) return 0 ;;
    pr) say "land: this trunk is changed only through pull requests (land.via in the highness config): nothing landed. Push $2 and open a pull request: git -C $(_q "$1") push -u origin $(_q "$2")"
        return 3 ;;
    *) say "land: land.via must be push or pr (got [$via]): nothing landed"; return 2 ;;
  esac
}

# The refresh of the clones (clones.sh) may be at work in the same clone: git then fails on a lock.
_twice() { "$@" 2>/dev/null || { sleep 1; "$@"; }; }

# land [<path>] [--test CMD]: lands a workspace's branch on the trunk while other agents move it.
# Loop: fetch; merge origin/<trunk> into the branch; run the test command in the workspace; fetch
# again; when origin/<trunk> is no longer an ancestor of HEAD (it moved during the tests), loop
# from the merge. Then fast-forward <trunk> in the main checkout and push it; a push refused
# because the trunk moved again loops too. HI_WT_LAND_TRIES (default 5) caps the loop.
# The test command: --test, else `land.test` from the workspace's own .claude/highness.json or the
# person's local file in this repo, else from the person's file: a shell string run with bash in the workspace. None: refused. An
# umbrella's land.test tests the umbrella, so its clones do not take it (highness#190).
# `land.via: pr` (any source, an umbrella's file too: it only restricts) says the trunk is changed
# only through pull requests: refused before anything runs, --test or not.
# Stdout: path<TAB>branch<TAB>sha. Exit 1: a conflict (the merge is aborted), failing tests, the
# loop ran out, or git failed. Exit 3 refused: land.via, a settings file that cannot be read, a broken workspace, a review workspace or a detached HEAD, no
# test command, a dirty workspace, or a main checkout that is dirty or not on <trunk>.
# What is pushed is the commit the tests ran on: one made meanwhile, by an agent or by the tests, is tested first.
cmd_land() {
  local p='' tcmd='' row b kind t tb sha was out cr lf why='' n=0 max=${HI_WT_LAND_TRIES:-5}
  while [ $# -gt 0 ]; do
    case "$1" in
      --test) [ $# -ge 2 ] || usage; tcmd=$2; shift 2 ;;
      -*) usage ;;
      *) [ -z "$p" ] || usage; p=$1; shift ;;
    esac
  done
  case "$max" in ''|*[!0-9]*|0) say 'HI_WT_LAND_TRIES must be a positive number'; return 2 ;; esac
  if [ -z "$p" ]; then
    out=$(_broken_above "$(pwd -P)") && { _refuse_broken land "$out"; return 3; }
    p=$(git rev-parse --show-toplevel 2>/dev/null) || p=''
    # --repo <main checkout> with no path, from inside a workspace of that repo: that workspace.
    if [ -n "$REPO_FLAG" ] && [ "$(hi_path "$p")" = "$MAIN" ]; then
      out=$(_broken_above "$CALLER_PWD") && { _refuse_broken land "$out"; return 3; }
      out=$(cd "$CALLER_PWD" && git rev-parse --show-toplevel 2>/dev/null) &&
        _find --path "$out" >/dev/null 2>&1 && p=$out
    fi
  fi
  [ -n "$p" ] || { say 'land: no workspace given and none here'; return 2; }
  row=$(_find --path "$p" 2>/dev/null) || {
    say "land: $p is not a workspace of this repo (the main checkout is where it lands, not what)"; return 3; }
  p=$(_col "$row" 1); b=$(_col "$row" 3); kind=$(_col "$row" 5)
  _refuse_broken land "$p" && return 3
  if [ "$kind" = review ]; then
    say "land: $p is a review workspace (a detached PR head): nothing of its own to land"; return 3
  fi
  [ -n "$b" ] || { say "land: $p has a detached HEAD: land needs a branch"; return 3; }
  _land_allowed "$p" "$b" || return
  if [ -z "$tcmd" ]; then
    cr=$(cd "$p" && bash "$HERE/config.sh" root 2>/dev/null) && cr=$(hi_path "$cr") || cr=''
    if [ "$cr" = "$p" ]; then tcmd=$(cd "$p" && bash "$HERE/config.sh" get .land.test 2>/dev/null) || tcmd=''
    else
      # Not one beside an umbrella's file: its test is the umbrella's.
      lf=$(cd "$p" && bash "$HERE/config.sh" local 2>/dev/null) || lf=''
      case "$(hi_path "${lf%/.claude/*}")" in "$p"|"$MAIN") tcmd=$(jq -r '.land.test // empty | strings' "$lf" 2>/dev/null) || tcmd='' ;; esac
      [ -n "$tcmd" ] || tcmd=$(cd "$p" && bash "$HERE/config.sh" get --personal .land.test 2>/dev/null) || tcmd=''
    fi
  fi
  [ -n "$tcmd" ] || {
    say "land: no test command — set land.test in this repo's .claude/highness.json (or the personal config), or pass --test CMD"
    return 3; }
  t=$(_trunk) || { say 'land: origin/HEAD is unset (git remote set-head origin --auto)'; return 1; }
  tb=${t#*/}
  if [ "$(git -C "$MAIN" symbolic-ref -q --short HEAD 2>/dev/null)" != "$tb" ]; then
    say "land: the main checkout $MAIN is not on $tb: nothing landed"; return 3
  fi
  _tracked_dirty "$MAIN" && { say "land: the main checkout $MAIN has uncommitted changes: nothing landed"; return 3; }
  _tracked_dirty "$p" && { say "land: $p has uncommitted changes: commit them first"; return 3; }
  was=$(git -C "$MAIN" rev-parse HEAD)
  while :; do
    n=$((n + 1))
    if [ "$n" -gt "$max" ]; then
      say "land: gave up after $max tries: ${why:-$t} kept moving (raise HI_WT_LAND_TRIES, or try again)"
      [ -n "$(git -C "$MAIN" rev-list "$t..$tb" 2>/dev/null)" ] &&
        say "land: $tb in the main checkout holds commits not on $t yet; the next land pushes them"
      return 1
    fi
    _twice git -C "$p" fetch -q origin || { say 'land: git fetch failed'; return 1; }
    if ! git -C "$p" merge-base --is-ancestor "$t" HEAD; then
      git -C "$p" merge -q --no-edit "$t" >&2 || {
        git -C "$p" merge --abort >/dev/null 2>&1
        say "land: merging $t into $b conflicts; the merge is aborted — resolve it by hand, then land again"
        return 1; }
    fi
    sha=$(git -C "$p" rev-parse HEAD)
    say "land: try $n — running the tests in $p: $tcmd"
    (cd "$p" && bash -c "$tcmd") >&2 || { say 'land: the tests failed: nothing landed'; return 1; }
    [ "$(git -C "$p" symbolic-ref -q --short HEAD 2>/dev/null)" = "$b" ] || {
      say "land: $p left $b during the tests: nothing landed"; return 1; }
    # They may have passed because of an edit the commit does not have.
    _tracked_dirty "$p" && { say "land: files of $p were changed during the tests, so they did not run on the commit alone: nothing landed. Commit or undo: $(git -C "$p" status --porcelain --untracked-files=no | cut -c4- | tr '\n' ' ')"; return 3; }
    if [ "$(git -C "$p" rev-parse HEAD)" != "$sha" ]; then
      say "land: $b moved during the tests: testing it again"; why=$b; continue
    fi
    out=$(git -C "$p" ls-files -o --exclude-standard | sed -n 1,5p | tr '\n' ' ')
    [ -z "$out" ] || say "land: the tests saw files no commit holds, and they do not land: $out"
    _twice git -C "$p" fetch -q origin || { say 'land: git fetch failed'; return 1; }
    if ! git -C "$p" merge-base --is-ancestor "$t" "$sha"; then
      say "land: $t moved during the tests: merging it again"; why=$t; continue
    fi
    _land_allowed "$p" "$b" || return   # the trunk merged in may have brought the ban
    # The tests took a while: another session may have started editing the main checkout.
    _tracked_dirty "$MAIN" && { say "land: the main checkout $MAIN got uncommitted changes during the tests: nothing landed"; return 3; }
    _twice git -C "$MAIN" merge -q --ff-only "$sha" >&2 || {
      say "land: $tb in the main checkout cannot fast-forward to $sha (commits of its own?): nothing pushed"; return 1; }
    # LC_ALL=C: git translates the marker of a push the server refused.
    out=$(LC_ALL=C git -C "$MAIN" push -q origin "$sha:refs/heads/$tb" 2>&1) && break
    [ -z "$out" ] || printf '%s\n' "$out" >&2
    _twice git -C "$p" fetch -q origin && ! git -C "$p" merge-base --is-ancestor "$t" "$sha" || {
      case "$out" in *'[remote rejected]'*)
        say "land: the server refused the push to $tb, so nothing landed. When $tb is changed only through pull requests, open one for $b, and set land.via to pr in the highness config so land says so before the tests. $tb in the main checkout is ahead of $t now; put it back with: git -C $(_q "$MAIN") reset --keep $was"
        return 1 ;;
      esac
      say "land: pushing $tb failed, and not because $t moved: $tb in the main checkout is ahead of $t"; return 1; }
    say "land: pushing $tb was refused: $t moved, merging it again"; why=$t
  done
  printf '%s\t%s\t%s\n' "$p" "$b" "$sha"
  say "landed $b on $tb at $(git -C "$MAIN" rev-parse --short "$sha") (try $n)"
}

# review-head --pr N --base-ref B: fetch the PR head under a PRIVATE ref (never a branch, so it
# cannot collide with anyone's branches), forced so a force-push does not fail the review.
# Serves fork PRs too, through the base repo. Prints BASE<TAB>HEAD.
cmd_review_head() {
  local pr='' base_ref='' out head base
  while [ $# -gt 0 ]; do
    case "$1" in
      --pr)       pr="${2:-}";       shift 2 ;;
      --base-ref) base_ref="${2:-}"; shift 2 ;;
      *) say "review-head: unknown flag $1"; return 2 ;;
    esac
  done
  case "$pr" in ''|*[!0-9]*) say "review-head: --pr must be a plain PR number (got [$pr])"; return 2 ;; esac
  [ -n "$base_ref" ] || { say 'review-head: --base-ref <baseRefName> is required'; return 2; }
  base_ref=${base_ref#origin/}
  out=$(git -C "$MAIN" fetch --quiet origin "+pull/$pr/head:refs/hi-review/$pr" 2>&1) || {
    say "review-head: git fetch pull/$pr/head failed: $out"; return 1; }
  git -C "$MAIN" fetch --quiet origin "$base_ref" >/dev/null 2>&1 || true
  head=$(git -C "$MAIN" rev-parse --verify --quiet "refs/hi-review/$pr") || head=''
  [ -n "$head" ] || { say "review-head: refs/hi-review/$pr did not resolve"; return 1; }
  base=$(git -C "$MAIN" merge-base "$head" "origin/$base_ref" 2>/dev/null) || base=''
  [ -n "$base" ] || { say "review-head: no merge-base between $head and origin/$base_ref"; return 1; }
  printf '%s\t%s\n' "$base" "$head"
}

# waiting: n<TAB>name<TAB>workspace<TAB>session for every review whose record says `ready`.
cmd_waiting() {
  local f n
  while IFS= read -r f; do
    n=${f##*/}
    case "$n" in review-*.md) n=${n#review-}; n=${n%.md} ;; *) continue ;; esac
    case "$n" in ''|*[!0-9]*) continue ;; esac
    [ "$(_rec_get review "$n" status 2>/dev/null)" = ready ] || continue
    printf '%s\t%s\t%s\t%s\n' "$n" "$(_rec_get review "$n" name 2>/dev/null || echo "review #$n")" \
      "$(_rec_get review "$n" workspace 2>/dev/null)" "$(_rec_get review "$n" session 2>/dev/null)"
  done <<EOF
$(_rec_files)
EOF
  return 0
}

CALLER_PWD=$(pwd -P); REPO_FLAG=""
if [ "${1:-}" = --repo ]; then
  [ -n "${2:-}" ] && cd "$2" 2>/dev/null || { say "--repo: not a directory: [${2:-}]"; exit 2; }
  shift 2
  REPO_FLAG=1
fi
verb="${1:-}"; [ $# -gt 0 ] && shift
case "$verb" in
  rec|list|find|create|dispatch|land|remove-if-safe|remove|sweep|begun|review-head|waiting|trust) ;;
  *) usage ;;
esac
# Every command below reads /dev/null: the orca CLI (and gh) behind the verbs may drain stdin,
# and in a caller's `… | while read c; do wt.sh --repo "$c" sweep; done` that ate the rest of
# the clones, so the loop ran only the first (seen with the Orca backend only).
exec </dev/null
# dispatch, land, remove* <path>: the path names its own clone. With no --repo, run as if from that
# clone's main checkout, so a session in an umbrella (or in another repo) can act on a
# workspace it just made with `--repo <clone> create`. The path goes absolute first: the cd
# would break a relative one. A bare word is a name to remove* (_guard_target), never a directory.
own=''
case "$verb:${1:-}" in dispatch:*|land:*/*|remove*:*/*) own=1 ;; esac
if [ -n "$own" ] && [ -z "$REPO_FLAG" ] && [ -d "${1:-}" ] && ! _broken "$1"; then
  dp=$(cd "$1" && pwd) &&
    dm=$(git -C "$dp" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p') &&
    [ -n "$dm" ] && cd "$dm" 2>/dev/null && { shift; set -- "$dp" "$@"; }
fi
case "$verb $* " in 'sweep '*'--all '*|'sweep '*'--timer '*) cmd_sweep "$@"; exit ;; esac
case "$verb $* " in 'begun '*'--all '*|'begun '*'--timer '*|'begun --list '*|'begun --drop '*|'begun --section '*) cmd_begun "$@"; exit ;; esac
if ! _repo; then
  # A session runs in a plain directory too; its folder trust is still the person's answer.
  case "$verb $*" in (trust\ *--here*) MAINP='' ;; (*) say 'not inside a git work tree'; exit 2 ;; esac
fi
if [ "$verb" = create ] && U=$(bash "$UMBRELLA_SH" root 2>/dev/null); then
  case " $* " in
    *" --umbrella "*|*" -h "*|*" --help "*) ;;
    *) say "create: $U is an umbrella repo (repos.txt) — a change to a nested clone gets that clone's workspace: wt.sh --repo <clone> create … (umbrella.sh repos lists them). Only a change to the umbrella's own files takes create --umbrella."
       exit 2 ;;
  esac
fi
# In an umbrella, list shows only the umbrella's own workspaces; the nested clones' live in
# each clone. Say so on stderr, or an empty table reads as "no workspaces here".
if [ "$verb" = list ] && U=$(bash "$UMBRELLA_SH" root 2>/dev/null); then
  clones=$(bash "$UMBRELLA_SH" repos 2>/dev/null | cut -f1 | sed 's|.*/||' | tr '\n' ' ')
  [ -n "$clones" ] && say "list: $U is an umbrella — this lists only its own workspaces; each nested clone's: wt.sh --repo <clone> list (clones: ${clones% })"
fi
case "$verb" in rec|trust|begun) ;; *) _backend || exit 1 ;; esac
case "$verb $*" in remove*|sweep*|'list --state') _facts_load ;; esac
case "$verb $*" in remove-if-safe*|'list --state') sw_orca || ORCA_DOWN=$SW_TEXT ;; esac
case "$verb" in
  rec) cmd_rec "$@" ;;
  list) cmd_list "$@" ;;
  find) cmd_find "$@" ;;
  create) cmd_create "$@" ;;
  dispatch) cmd_dispatch "$@" ;;
  land) cmd_land "$@" ;;
  remove) cmd_remove "$@" ;;
  remove-if-safe) cmd_remove_if_safe "$@" ;;
  sweep) cmd_sweep "$@" ;;
  begun) cmd_begun "$@" ;;
  review-head) cmd_review_head "$@" ;;
  waiting) cmd_waiting ;;
  trust) cmd_trust "$@" ;;
esac
