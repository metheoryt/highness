#!/usr/bin/env bash
# lib/domain.sh — where a repo's domain model and its form are, and when its owner is due a
# clarification session (`/hi:domain-model clarify`). It reads the config and git, and keeps
# no state: the newest person's mark in the model is the last session.
#
# Usage:
#   domain.sh file [<dir>]      <abs path>TAB<source> of the model of the repo at <dir> (default:
#                               the cwd): `domain.file` (source `setting`), else the path the
#                               pointer line in CLAUDE.md or AGENTS.md names (`pointer`), else
#                               docs/domain.md (`default`). A relative path is against the git
#                               toplevel; `~/` is the home directory.
#   domain.sh form [<dir>]      the path of the form the model follows: `domain.form` (the repo's
#                               own form document), else the default form carried in this lib/.
#   domain.sh [--root R] due [--section]
#                               for the repo at R (default: the cwd) and, when R is an umbrella,
#                               each clone it lists (lib/umbrella.sh): one row per repo whose model
#                               is on origin's trunk (origin/HEAD, else HEAD):
#                               dir TAB model path in the repo TAB last TAB changes TAB items TAB due
#                               - last: the newest person's mark, `(<login>, <YYYY-MM-DD>)`, in the
#                                 model on the trunk (a `Fact:` line's measured date is not one);
#                                 with none, the day the model's first commit landed;
#                               - changes: first-parent commits on the trunk after that day that
#                                 touched the model, one per merged pull request (a squash or a
#                                 merge commit); the session's own same-day changes do not count;
#                               - items: new ideas since the end of that day: the open idea tickets
#                                 opened after it (GitHub Issues, one query: tracker.sh ideas) plus
#                                 the list items the ideas list gained, for a repo that keeps one
#                                 (`domain.ideas`, a path in the repo; default ROADMAP.md; a list
#                                 that shrank counts 0). A forge that fails, or gives no answer in
#                                 HI_IDEAS_TIMEOUT seconds (20), counts no tickets, said on stderr;
#                               - due: `yes` when changes or items reach 5.
#                               --section: one pulse section line (crew.sh sections) per due repo,
#                               nothing for the rest.
# A repo's own form may mark a decision another way: the count then runs from the model's first
# commit, as for a model with no mark, and the line says no mark was found.
# bash 3.2 floor; jq for --section and the idea tickets.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG="$HERE/config.sh"
. "$HERE/hi-lib.sh"
THRESHOLD=5

die() { echo "domain.sh: $*" >&2; exit 2; }

# The git toplevel of <dir>, physical.
top_of() { (cd "$1" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null); }

# A configured path made absolute: ~/ is home, relative is against <top>.
resolve() { # <top> <path>
  case "$2" in
    '~/'*) printf '%s\n' "$HOME/${2#\~/}" ;;
    /*) printf '%s\n' "$2" ;;
    *) printf '%s\n' "$1/$2" ;;
  esac
}

cmd_file() { # [<dir>]
  local dir=${1:-.} top v f
  top=$(top_of "$dir") || die "not in a git repo: $dir"
  if v=$(cd "$top" && bash "$CONFIG" get .domain.file 2>/dev/null) && [ -n "$v" ]; then
    printf '%s\t%s\n' "$(resolve "$top" "$v")" setting; return 0
  fi
  for f in CLAUDE.md AGENTS.md; do
    [ -f "$top/$f" ] || continue
    v=$(sed -n 's/.*`\([^`]*\)` is the domain model.*/\1/p' "$top/$f" | sed -n 1p)
    [ -n "$v" ] && { printf '%s\t%s\n' "$(resolve "$top" "$v")" pointer; return 0; }
  done
  printf '%s\t%s\n' "$top/docs/domain.md" default
}

cmd_form() { # [<dir>]
  local dir=${1:-.} top v
  top=$(top_of "$dir") || die "not in a git repo: $dir"
  if v=$(cd "$top" && bash "$CONFIG" get .domain.form 2>/dev/null) && [ -n "$v" ]; then
    resolve "$top" "$v"; return 0
  fi
  printf '%s\n' "$HERE/domain-model-form.md"
}

# List items in a file at a revision: `- x`, `* x`, `+ x`, `1. x`, at any indent.
items_at() { # <top> <rev> <path>
  [ -n "$2" ] || { echo 0; return; }
  git -C "$1" show "$2:$3" 2>/dev/null | grep -cE '^[[:space:]]*([-*+]|[0-9]+[.)])[[:space:]]' || true
}

# How many open idea tickets of the repo at <top> were opened after <day> (in this box's time zone).
# Exit 1, with the reason on stderr, when the forge did not say. A tracker that holds no ideas
# (tracker.sh skips it) has 0.
tickets_since() { # <top> <day>
  local w rc why s=${HI_IDEAS_TIMEOUT:-20}
  w=$(mktemp -d "${TMPDIR:-/tmp}/hi-domain.XXXXXX") || return 1
  # In a subshell: a redirect on the function itself leaves the caller's stdout open in timed's
  # watcher.
  (timed "$s" bash "$HERE/tracker.sh" --root "$1" ideas --one) </dev/null >"$w/out" 2>"$w/err"; rc=$?
  if [ "$rc" -eq 0 ]; then
    jq -s --arg d "$2" '[.[] | select(.created != null)
      | select((.created | fromdateiso8601 | strflocaltime("%Y-%m-%d")) > $d)] | length' "$w/out" 2>"$w/err"; rc=$?
  fi
  if [ "$rc" -ne 0 ]; then
    why=$(tail -1 "$w/err"); [ "$rc" -ne 124 ] || why="no answer in $s s"
    echo "domain.sh: $1: idea tickets not counted: ${why:-exit $rc}" >&2
  fi
  rm -rf "$w"
  [ "$rc" -eq 0 ]
}

# One row for the repo at <top>, or nothing when its model is not on the trunk. After the six
# columns: the new ideas in words, for the pulse line, and whether a person's mark was found.
due_row() { # <top>
  local top=$1 model rel ref last marked=yes changes ideas base now then items tickets said='' due
  model=$(cmd_file "$top" | cut -f1)
  case "$model" in "$top"/*) rel=${model#"$top"/} ;; *) return 0 ;; esac
  ref=$(git -C "$top" symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null) || ref=HEAD
  git -C "$top" cat-file -e "$ref:$rel" 2>/dev/null || return 0
  last=$(git -C "$top" show "$ref:$rel" | grep -v 'Fact:' \
    | grep -oE '\([^(),]+, [0-9]{4}-[0-9]{2}-[0-9]{2}\)' | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' \
    | sort | tail -1)
  if [ -z "$last" ]; then
    marked=no
    last=$(git -C "$top" log --first-parent --reverse --format=%cd --date=short "$ref" -- "$rel" | sed -n 1p)
  fi
  changes=$(git -C "$top" log --first-parent --format=%H --after="$last 23:59:59" "$ref" -- "$rel" | wc -l | tr -d ' ')
  ideas=$(cd "$top" && bash "$CONFIG" get .domain.ideas 2>/dev/null) || ideas=''
  [ -n "$ideas" ] || ideas=ROADMAP.md
  base=$(git -C "$top" rev-list -1 --first-parent --before="$last 23:59:59" "$ref" 2>/dev/null) || base=''
  now=$(items_at "$top" "$ref" "$ideas"); then=$(items_at "$top" "$base" "$ideas")
  items=$((now - then))
  [ "$items" -ge 0 ] || items=0
  [ "$items" -eq 0 ] || said=", $ideas gained $items items"
  if tickets=$(tickets_since "$top" "$last"); then
    [ "$tickets" -eq 0 ] || said=", $tickets new idea tickets$said"
    items=$((items + tickets))
  else
    said=", idea tickets not counted (no answer from the forge)$said"
  fi
  due=no
  [ "$changes" -ge "$THRESHOLD" ] || [ "$items" -ge "$THRESHOLD" ] && due=yes
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$top" "$rel" "$last" "$changes" "$items" "$due" "$said" "$marked"
}

cmd_due() { # <root> [--section]
  local root=$1 section=${2:-} top d row out n=0 i=0
  top=$(top_of "$root") || die "not in a git repo: $root"
  out=$(mktemp -d "${TMPDIR:-/tmp}/hi-due.XXXXXX") || die 'no temporary directory'
  # Every repo at once, printed in order: a forge that hangs costs its time limit once, not once a
  # clone.
  while IFS= read -r d; do
    d=$(top_of "$d") || continue
    n=$((n + 1))
    due_row "$d" </dev/null >"$out/$n" &
  done <<EOF
$({ printf '%s\n' "$top"; (cd "$top" && bash "$HERE/umbrella.sh" repos --paths 2>/dev/null); } | awk 'NF && !seen[$0]++')
EOF
  wait
  while [ "$i" -lt "$n" ]; do
    i=$((i + 1))
    row=$(cat "$out/$i")
    [ -n "$row" ] || continue
    if [ "$section" = --section ]; then
      [ "$(printf '%s' "$row" | cut -f6)" = yes ] || continue
      printf '%s\n' "$row" | jq -Rc 'split("\t") as [$dir, $rel, $last, $ch, $it, $due, $said, $marked]
        | ($dir | split("/") | last) as $name
        | {section: "domain model", group: "you", id: $dir,
           title: "\($name): clarify the domain model with its owner",
           next: ("/hi:domain-model clarify in \($dir): "
             + (if $marked == "yes" then "since the last session (\($last)), "
                else "since the model was written (\($last); no person'"'"'s mark yet), " end)
             + "\($ch) merged changes to \($rel)\($said)")}'
    else
      printf '%s\n' "$row" | cut -f1-6
    fi
  done
  rm -rf "$out"
}

ROOT=''
if [ "${1:-}" = --root ]; then [ -n "${2:-}" ] || die 'usage: --root <dir>'; ROOT=$2; shift 2; fi
case "${1:-}" in
  file) shift; cmd_file "$@" ;;
  form) shift; cmd_form "$@" ;;
  due) shift
       case "${1:-}" in ''|--section) ;; *) die 'usage: domain.sh [--root R] due [--section]' ;; esac
       cmd_due "${ROOT:-.}" "${1:-}" ;;
  *) echo 'usage: domain.sh file [<dir>] | form [<dir>] | [--root R] due [--section]' >&2; exit 2 ;;
esac
