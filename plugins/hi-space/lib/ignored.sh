# ignored.sh — the files git ignores in a workspace that somebody may still need. Sourced by wt.sh, which
# keeps a workspace that holds one, and by worktree-setup.sh, which writes down what the setup made.
#
# Git's own "clean" says nothing about ignored files, and a removal deletes them: an edited `.env`, notes
# in an ignored folder. So one holds a removal unless it is known that nothing is lost with it:
#   - it is under a folder of dependencies or a cache: by its name (IGN_DIRS), or by the mark such a folder
#     carries (CACHEDIR.TAG, a virtualenv's pyvenv.cfg), or it is a compiler's or system's by-product;
#   - it is a link: what it points at is elsewhere, or is an entry of its own;
#   - it is a clone with nothing in it that is only there (ws_repo_saved);
#   - the main checkout has the same file with the same content;
#   - the repo's setup made it and nobody has changed it since (<the worktree's git dir>/hi-setup-made).
# A build's output (`dist`, `build`) is not on the list: such a name says nothing sure. bash 3.2, BSD tools.

IGN_DIRS='node_modules .venv __pycache__ .pytest_cache .mypy_cache .ruff_cache .tox .nox .eggs .gradle .turbo .parcel-cache .next .nuxt .svelte-kit .cache'

# ws_ignored <workspace>: its ignored files, relative, one per line, without the rebuildable ones; a git
# repository inside it ends in a slash. A newline in a name reads as `?`, a file nobody knows. Exit 1: git
# could not say.
ws_ignored() {
  local all marks='' f
  all=$(set -o pipefail; git --no-optional-locks -C "$1" ls-files -o -i --exclude-standard -z 2>/dev/null | tr '\012\000' '?\012') || return 1
  [ -n "$all" ] || return 0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in
      */CACHEDIR.TAG) grep '^Signature: 8a477f597d28d172789f06886806bc55' "$1/$f" >/dev/null 2>&1 || continue ;;
    esac
    marks="$marks${f%/*}/
"
  done <<EOF
$(printf '%s\n' "$all" | grep -E '/(CACHEDIR\.TAG|pyvenv\.cfg)$')
EOF
  printf '%s\n' "$all" | IGN_DIRS=$IGN_DIRS IGN_MARKS=$marks awk '
    BEGIN { n = split(ENVIRON["IGN_DIRS"], a, " "); for (i = 1; i <= n; i++) known[a[i]] = 1
            m = split(ENVIRON["IGN_MARKS"], mark, "\n") }
    { p = $0; sub(/\/$/, "", p); c = split(p, s, "/")
      for (i = 1; i < c; i++) if ((s[i] in known) || s[i] ~ /\.egg-info$/) next
      for (i = 1; i <= m; i++) if (mark[i] != "" && index(p, mark[i]) == 1) next
      if ($0 !~ /\/$/ && s[c] ~ /(\.py[co]|\.tsbuildinfo)$|^(\.DS_Store|Thumbs\.db|\.coverage|\.eslintcache)$/) next
      print }'
}

# ws_unknown <workspace> <main checkout>: the first ignored file that would be lost with it. Exit 1: there
# is none; 2: that cannot be told.
ws_unknown() {
  local all f made
  all=$(ws_ignored "$1") || return 2
  made=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null) || return 2
  made="$made/hi-setup-made"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in */) ws_repo_saved "$1/${f%/}" "$2/${f%/}" && continue; printf '%s\n' "$f"; return 0 ;; esac
    [ -L "$1/$f" ] && continue
    # Not when the main checkout's is a link to this very file.
    [ -f "$2/$f" ] && [ ! "$1/$f" -ef "$2/$f" ] && cmp -s "$1/$f" "$2/$f" && continue
    [ -f "$made" ] && grep -Fx -- "$(_ign_line "$1" "$f")" "$made" >/dev/null && continue
    printf '%s\n' "$f"; return 0
  done <<EOF
$all
EOF
  return 1
}

# ws_repo_saved <repository inside a workspace> <the same path in the main checkout>: nothing in it is only
# there: a clone of its own (not a worktree of another repository), with no worktrees elsewhere and no submodule's
# repository, clean, no file git is told to overlook, no stash, each commit its HEAD was ever at on a remote
# (one left by a checkout, an amend or a reset too), no unknown ignored file. What git cannot say is a no.
ws_repo_saved() {
  local l
  [ -d "$1/.git" ] || return 1
  # A worktree of this clone, wherever it is, lives by this .git.
  [ -z "$(ls -A "$1/.git/worktrees" "$1/.git/modules" 2>/dev/null)" ] || return 1
  # assume-unchanged and skip-worktree: status says nothing of a change in these.
  l=$(set -o pipefail; git -C "$1" ls-files -v 2>/dev/null | sed -n '/^[a-zS] /p') && [ -z "$l" ] || return 1
  l=$(git --no-optional-locks -C "$1" status --porcelain --untracked-files=all --ignore-submodules=none 2>&1) && [ -z "$l" ] || return 1
  l=$(git -C "$1" stash list 2>&1) && [ -z "$l" ] || return 1
  l=$(git -C "$1" rev-list -g HEAD 2>/dev/null) || return 1
  l=$(git -C "$1" log -1 --format=%h HEAD --branches $l --not --remotes -- 2>&1) && [ -z "$l" ] || return 1
  ws_unknown "$1" "$2" >/dev/null; [ $? -eq 1 ]
}

# _ign_line <workspace> <file>: the file and its content, as the record of the setup holds them.
_ign_line() {
  local h
  h=$(git -C "$1" hash-object --no-filters -- "$1/$2" 2>/dev/null) || h=unreadable
  printf '%s\t%s\n' "$h" "$2"
}

# ws_note_setup <workspace> <what ws_ignored printed before the setup>: the files that are new since are the
# setup's own. One that was there before is not: a setup run again must not claim what somebody wrote.
ws_note_setup() {
  local all f made
  all=$(ws_ignored "$1") && made=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null) || return 1
  while IFS= read -r f; do
    [ -n "$f" ] && [ -f "$1/$f" ] && [ ! -L "$1/$f" ] || continue
    printf '%s\n' "$2" | grep -Fx -- "$f" >/dev/null || _ign_line "$1" "$f"
  done <<EOF >>"$made/hi-setup-made"
$all
EOF
}
