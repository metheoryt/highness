#!/usr/bin/env bash
# worktree-teardown.sh — run inside a worktree before it is removed; the reverse of
# worktree-setup.sh. `wt.sh remove` runs it on the git backend; Orca runs it through a repo's
# orca.yaml archive script (`highness worktree-teardown`), or by hand.
#
# It runs the repo's committed teardown script: the first executable of $CANDIDATES.
#
# Always exits 0.
set -u
CANDIDATES='.orca/worktree-teardown.sh docker/worktree-teardown.sh .worktree/teardown.sh scripts/worktree-teardown.sh'

log() { printf '[worktree-teardown] %s\n' "$*" >&2; }

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
  log "not inside a git work tree; nothing to do"; exit 0;
}

wt_root=$(git rev-parse --show-toplevel)

for rel in $CANDIDATES; do
  cand="$wt_root/$rel"
  if [ -x "$cand" ]; then
    log "running repo-local teardown: $rel"
    ( cd "$wt_root" && "$cand" ) || log "repo-local teardown exited $? (non-fatal)"
    break
  fi
done

exit 0
