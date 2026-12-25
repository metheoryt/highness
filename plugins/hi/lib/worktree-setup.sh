#!/usr/bin/env bash
# worktree-setup.sh — run inside a fresh worktree: what every workspace gets, then the repo's own
# setup. `wt.sh create` runs it on both backends; Orca runs it through a repo's orca.yaml
# (`highness worktree-setup`, see the repo-setup skill), or by hand from inside a worktree.
#
#   1. .claude/settings.local.json linked from the main checkout (a fresh worktree carries only
#      committed files).
#   2. the repo's committed setup script: the first executable of $CANDIDATES.
#   3. the local delegate <git-common-dir>/hi/worktree-setup.sh (written by the repo-setup skill
#      where nothing may be committed; never tracked, shared by every worktree), else an older
#      <git-common-dir>/us/worktree-setup.sh. It runs AFTER the committed one, not instead.
# Run by `wt.sh create` (HI_SETUP_NOTE), the ignored files 2 and 3 made are written down (ignored.sh), so they do
# not hold the removal of the workspace later; one that is edited afterwards does. Run by Orca's hook they are not:
# an agent may already write beside it, and its files must not pass for the setup's.
#
# Always exits 0: it never blocks a worktree's creation.
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ignored.sh"
CANDIDATES='.orca/worktree-setup.sh docker/worktree-setup.sh .worktree/setup.sh scripts/worktree-setup.sh'

log() { printf '[worktree-setup] %s\n' "$*" >&2; }

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
  log "not inside a git work tree; nothing to do"; exit 0;
}

wt_root=$(git rev-parse --show-toplevel)

# Main checkout = parent of the absolutized git common dir.
common=$(git rev-parse --git-common-dir)
case "$common" in
  /* | [A-Za-z]:* ) : ;;
  * ) common=$(cd "$wt_root" && cd "$common" && pwd) ;;
esac
main_root=$(dirname "$common")
gitdir=$(git rev-parse --absolute-git-dir)

# 1. Link gitignored local config from the main checkout into a fresh linked worktree.
#    Idempotent; never clobbers; a dangling symlink counts as already linked. Skipped in the
#    main checkout, where there is nothing distinct to link into.
#
#    `.env` is DELIBERATELY NOT linked. It is repo-semantic: a repo whose worktrees need their
#    own namespace (compose project, test databases) writes a per-worktree `.env` from its own
#    setup script below, and an append through a symlink would write INTO the main checkout's
#    `.env` and give every worktree one shared namespace, silently. A repo that wants main's
#    `.env` shared links it from its own script; this one cannot know which a repo means.
if [ "$gitdir" != "$common" ]; then
  for rel in .claude/settings.local.json; do
    src="$main_root/$rel"
    dst="$wt_root/$rel"
    if [ -e "$src" ] && [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
      mkdir -p "$(dirname "$dst")" && ln -s "$src" "$dst" \
        && log "linked $rel" \
        || log "WARN: failed to link $rel"
    fi
  done
fi

before='' note=''
if [ "$gitdir" != "$common" ] && [ -n "${HI_SETUP_NOTE:-}" ]; then before=$(ws_ignored "$wt_root") && note=1; fi

# 2. The repo's committed setup script (first executable candidate wins).
for rel in $CANDIDATES; do
  cand="$wt_root/$rel"
  if [ -x "$cand" ]; then
    log "running repo-local setup: $rel"
    ( cd "$wt_root" && "$cand" ) || log "repo-local setup exited $? (non-fatal)"
    break
  fi
done

# 3. The local delegate, after the committed one.
delegate="$common/hi/worktree-setup.sh"
[ -x "$delegate" ] || delegate="$common/us/worktree-setup.sh"
if [ -x "$delegate" ]; then
  log "running the local delegate: $delegate"
  ( cd "$wt_root" && "$delegate" ) || log "local delegate exited $? (non-fatal)"
fi

[ -z "$note" ] || ws_note_setup "$wt_root" "$before" || log 'WARN: could not write down what the setup made'

exit 0
