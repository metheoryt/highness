#!/usr/bin/env bash
# lib/worktree-setup.sh and lib/worktree-teardown.sh, against real git repos with linked
# worktrees. A stub `gortex` sits on PATH and logs every call: highness keeps no gortex setup
# (highness-303), so neither script may call it.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
export TMPDIR="$SANDBOX/tmp"; mkdir -p "$TMPDIR"
setup="$HERE/../lib/worktree-setup.sh"
teardown="$HERE/../lib/worktree-teardown.sh"
check() { if eval "$2"; then _assert_ok "$1"; else _assert_bad "$1"; fi; }

# A stub gortex that logs to $GORTEX_CALLS.
fb="$(mktemp -d)"; calls="$(mktemp)"; export GORTEX_CALLS="$calls"
printf '#!/usr/bin/env bash\necho "$*" >> "$GORTEX_CALLS"\n' > "$fb/gortex"; chmod +x "$fb/gortex"
run() { ( cd "$1" && PATH="$fb:$PATH" bash "$2" ); }

# --- Fixture: a main repo + one linked worktree. Echoes the one dir that holds them, as
# <base>/main and <base>/wt-feature: two paths in one string got split at a space in TMPDIR
# and sent a test's writes into the repo (highness#343).
mk_repo_with_worktree() {
  local base main wt
  # `pwd -P`: on macOS /var is a symlink to /private/var, and the scripts report git's
  # PHYSICAL path.
  base="$(cd "$(mktemp -d)" && pwd -P)"
  main="$base/main"
  git init -q "$main"
  ( cd "$main" && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m init )
  wt="$base/wt-feature"
  ( cd "$main" && git worktree add -q "$wt" -b feature >/dev/null 2>&1 )
  printf '%s' "$base"
}

# ============ SETUP ============

# Case 1: no gortex call from either script, in a worktree or the main checkout.
b="$(mk_repo_with_worktree)"; main="$b/main" wt="$b/wt-feature"
run "$wt" "$setup" >/dev/null 2>&1; run "$main" "$setup" >/dev/null 2>&1; run "$wt" "$teardown" >/dev/null 2>&1
check "neither script calls gortex" '[ ! -s "$calls" ]'
check "setup leaves no gortex files in the git dir" '! ls "$(cd "$wt" && git rev-parse --absolute-git-dir)" | grep gortex >/dev/null'
check "no hi script names gortex" '! grep -rli gortex "$HERE/../lib"'

# Case 6: repo-local setup script runs; first candidate wins.
touched="$(mktemp)"; rm -f "$touched"
mkdir -p "$wt/.orca" "$wt/docker"
printf '#!/usr/bin/env bash\necho orca > "%s"\n' "$touched" > "$wt/.orca/worktree-setup.sh"
printf '#!/usr/bin/env bash\necho docker > "%s"\n' "$touched" > "$wt/docker/worktree-setup.sh"
chmod +x "$wt/.orca/worktree-setup.sh" "$wt/docker/worktree-setup.sh"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup runs first repo-local candidate (.orca over docker)" '[ "$(cat "$touched")" = "orca" ]'
rm -rf "$wt/.orca" "$wt/docker"

# Case 6d: the local delegate (<git-common-dir>/hi/worktree-setup.sh, written by the
# repo-setup skill where nothing may be committed) runs AFTER the committed candidate.
order="$(mktemp)"; rm -f "$order"
mkdir -p "$wt/.orca" "$main/.git/hi"
printf '#!/usr/bin/env bash\necho committed >> "%s"\n' "$order" > "$wt/.orca/worktree-setup.sh"
printf '#!/usr/bin/env bash\necho local >> "%s"\n' "$order" > "$main/.git/hi/worktree-setup.sh"
chmod +x "$wt/.orca/worktree-setup.sh" "$main/.git/hi/worktree-setup.sh"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup runs the local delegate after the committed one" '[ "$(tr "\n" " " < "$order")" = "committed local " ]'

# Case 6e: the local delegate alone still runs, from the worktree root.
rm -rf "$wt/.orca"; rm -f "$order"
printf '#!/usr/bin/env bash\npwd -P >> "%s"\n' "$order" > "$main/.git/hi/worktree-setup.sh"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup runs the local delegate alone, from the worktree root" '[ "$(cat "$order")" = "$(cd "$wt" && pwd -P)" ]'

# Case 6f: an older <git-common-dir>/us/ delegate runs when hi/ has none, and never beside it.
rm -f "$order"
mkdir -p "$main/.git/us"
printf '#!/usr/bin/env bash\necho older >> "%s"\n' "$order" > "$main/.git/us/worktree-setup.sh"
chmod +x "$main/.git/us/worktree-setup.sh"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup runs hi/'s delegate, not also the older us/ one" '[ "$(cat "$order")" = "$(cd "$wt" && pwd -P)" ]'
rm -rf "$main/.git/hi"; rm -f "$order"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup falls back to the older us/ delegate" '[ "$(cat "$order")" = "older" ]'
rm -rf "$main/.git/us"

# Case 10: not inside a work tree -> both exit 0.
empty="$(mktemp -d)"
( cd "$empty" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 ); check "setup exits 0 outside a work tree" '[ "$?" -eq 0 ]'
( cd "$empty" && PATH="$fb:$PATH" bash "$teardown" >/dev/null 2>&1 ); check "teardown exits 0 outside a work tree" '[ "$?" -eq 0 ]'

# Case 12: `.env` is DELIBERATELY NOT linked. A repo that isolates worktrees writes its own
# .env from its setup script; through a symlink that write would land in the MAIN checkout's
# .env and every worktree would share one namespace. Both halves: no link in the worktree, and
# main's .env untouched.
b="$(mk_repo_with_worktree)"; main="$b/main" wt="$b/wt-feature"
printf 'SECRET=1\n' > "$main/.env"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup does not link .env into the worktree" '[ ! -L "$wt/.env" ] && [ ! -e "$wt/.env" ]'
check "setup leaves the main checkout .env untouched" '[ "$(cat "$main/.env")" = "SECRET=1" ]'

# Case 12b: end-to-end — a repo-local setup script that writes .env writes into the
# WORKTREE, never through a symlink into main. This is the behaviour case 12 protects.
mkdir -p "$wt/docker"
printf '#!/usr/bin/env bash\nprintf "WT_NS=x\\n" >> "$(git rev-parse --show-toplevel)/.env"\n' > "$wt/docker/worktree-setup.sh"
chmod +x "$wt/docker/worktree-setup.sh"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "a repo-local .env write lands in the worktree, not in main" \
  '[ ! -L "$wt/.env" ] && grep -q WT_NS "$wt/.env" && ! grep -q WT_NS "$main/.env"'
rm -rf "$wt/docker" "$wt/.env"

# Case 13: nested-path config is linked with its parent dir created.
mkdir -p "$main/.claude"; printf '{"x":1}\n' > "$main/.claude/settings.local.json"
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup symlinks nested .claude/settings.local.json" '[ -L "$wt/.claude/settings.local.json" ]'

# Case 14: a pre-existing dest file is NOT clobbered.
b="$(mk_repo_with_worktree)"; main2="$b/main" wt2="$b/wt-feature"
mkdir -p "$main2/.claude" "$wt2/.claude"
printf 'MAIN=1\n' > "$main2/.claude/settings.local.json"
printf 'LOCAL=1\n' > "$wt2/.claude/settings.local.json"
( cd "$wt2" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup does not clobber an existing dest file" \
  '[ ! -L "$wt2/.claude/settings.local.json" ] && grep -q LOCAL "$wt2/.claude/settings.local.json"'

# Case 15: idempotent — re-run exits 0 and leaves the link intact.
( cd "$wt" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 ); rc=$?
check "setup re-run is idempotent (exit 0, link intact)" \
  '[ "'$rc'" -eq 0 ] && [ -L "$wt/.claude/settings.local.json" ]'

# Case 16: link step is skipped in the main checkout (the linkable file stays a real
# file, not a symlink into itself).
b="$(mk_repo_with_worktree)"; main3="$b/main" wt3="$b/wt-feature"
mkdir -p "$main3/.claude"; printf 'X=1\n' > "$main3/.claude/settings.local.json"
( cd "$main3" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "link step skipped in main checkout (file not a symlink)" '[ ! -L "$main3/.claude/settings.local.json" ]'

# Case 17: only the listed config is linked: nothing else under .claude/ appears.
b="$(mk_repo_with_worktree)"; main4="$b/main" wt4="$b/wt-feature"
mkdir -p "$main4/.claude/memory"; printf 'P=1\n' > "$main4/.claude/memory/project.md"
( cd "$wt4" && PATH="$fb:$PATH" bash "$setup" >/dev/null 2>&1 )
check "setup links nothing else under .claude (no .claude/memory)" \
  '[ ! -e "$wt4/.claude/memory" ] && [ ! -L "$wt4/.claude/memory" ]'


# ============ TEARDOWN ============

# Case 18: teardown runs the repo's committed teardown, first candidate only, from the root.
b="$(mk_repo_with_worktree)"; main="$b/main" wt="$b/wt-feature"
order="$(mktemp)"; rm -f "$order"
mkdir -p "$wt/.orca" "$wt/docker"
printf '#!/usr/bin/env bash\npwd -P >> "%s"\n' "$order" > "$wt/.orca/worktree-teardown.sh"
printf '#!/usr/bin/env bash\necho docker >> "%s"\n' "$order" > "$wt/docker/worktree-teardown.sh"
chmod +x "$wt/.orca/worktree-teardown.sh" "$wt/docker/worktree-teardown.sh"
( cd "$wt/.orca" && PATH="$fb:$PATH" bash "$teardown" >/dev/null 2>&1 ); rc=$?
check "teardown runs the first candidate alone, from the worktree root" '[ "$(cat "$order")" = "$(cd "$wt" && pwd -P)" ]'
check "teardown exits 0" '[ "'$rc'" -eq 0 ]'

# Case 19: a failing repo teardown never fails teardown.
printf '#!/usr/bin/env bash\nexit 7\n' > "$wt/.orca/worktree-teardown.sh"
run "$wt" "$teardown" >/dev/null 2>&1; rc=$?
check "a failing repo teardown is non-fatal" '[ "'$rc'" -eq 0 ]'
HI_TEARDOWN_STRICT=1 run "$wt" "$teardown" >/dev/null 2>&1; rc=$?
check "strict (the sweep): the script's own exit status" '[ "'$rc'" -eq 7 ]'

assert_summary
