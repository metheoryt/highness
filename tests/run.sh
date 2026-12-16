#!/usr/bin/env bash
# Runs every plugins/*/tests/*_test.sh as an isolated subprocess. Run before every commit to main.
#
# Usage: bash tests/run.sh [--plain] [--jq PATH] [--bash PATH]...
# Each --bash runs the whole suite again with that bash first on PATH, so the tests' own
# `bash x.sh` and every `#!/usr/bin/env bash` resolve to it too; none runs it once under the first
# bash on PATH. bash 3.2 is the floor (macOS): tests/build-bash32.sh builds one on Linux.
# --jq puts that jq first on PATH for every run. jq 1.7 is the floor (macOS's /usr/bin/jq is
# 1.7.1, whose parser rejects what 1.8 accepts, highness#337): tests/get-jq17.sh fetches one.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ "${1:-}" = --plain ]; then export HI_RUN_PATHS=plain; shift; fi
jqd=''
if [ "${1:-}" = --jq ]; then
  [ $# -ge 2 ] && [ -x "$2" ] && [ -f "$2" ] || { echo 'tests/run.sh: --jq wants an executable jq' >&2; exit 2; }
  jqd=$(mktemp -d "${TMPDIR:-/tmp}/hi-jq.XXXXXX") || exit 1
  trap 'rm -rf "$jqd"' EXIT
  ln -s "$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")" "$jqd/jq"
  export PATH="$jqd:$PATH"; shift 2
fi
if [ $# -gt 0 ]; then
  rc=0; done_with=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --bash) [ $# -ge 2 ] || { echo 'usage: tests/run.sh [--plain] [--jq PATH] [--bash PATH]...' >&2; exit 2; } ;;
      *) echo 'usage: tests/run.sh [--plain] [--jq PATH] [--bash PATH]...' >&2; exit 2 ;;
    esac
    b=$2; shift 2
    [ -x "$b" ] || { echo "tests/run.sh: $b is not an executable bash" >&2; exit 2; }
    d=$(mktemp -d "${TMPDIR:-/tmp}/hi-run.XXXXXX") || exit 1
    ln -s "$(cd "$(dirname "$b")" && pwd -P)/$(basename "$b")" "$d/bash"
    PATH="$d:$PATH" "$d/bash" "$ROOT/tests/run.sh" || { rc=1; done_with="$done_with $b"; }
    rm -rf "$d"
  done
  [ "$rc" = 0 ] || printf '\nfailed under:%s\n' "$done_with"
  exit "$rc"
fi

# Path shapes the team meets on macOS and Windows and a plain Linux run never does (highness#331):
# HOME holds a space ("Application Support") and TMPDIR sits behind a symlink, as macOS's /var is
# one for /private/var; its name holds a space too, so a test's own temp HOME gets one. --plain,
# or HI_RUN_PATHS=plain, runs with the caller's HOME and TMPDIR instead.
if [ "${HI_RUN_PATHS:-}" != plain ] && [ "${HI_RUN_PATHS:-}" != set ]; then
  base=$(mktemp -d "${TMPDIR:-/tmp}/hi-run.XXXXXX") && base=$(cd "$base" && pwd -P) || exit 1
  trap 'rm -rf "$base" ${jqd:+"$jqd"}' EXIT
  mkdir -p "$base/home dir" "$base/tmp real" && ln -s "$base/tmp real" "$base/tmp link" || exit 1
  export HOME="$base/home dir" TMPDIR="$base/tmp link" HI_RUN_PATHS=set
fi
# An agent's session names its account in CLAUDE_CONFIG_DIR, and a test that runs the watch wrote a
# budget pause there: real workers on that account stopped. The suite never sees the caller's.
unset CLAUDE_CONFIG_DIR
printf 'bash %s (%s), %s (%s)\n' "$BASH_VERSION" "$(command -v bash)" "$(jq --version 2>/dev/null)" "$(command -v jq)"
[ "${HI_RUN_PATHS:-}" = set ] && printf 'HOME=%s TMPDIR=%s\n' "$HOME" "$TMPDIR"
# A test writes only under its own temp dirs. One that wrote to a relative path left files in the
# repo, and they got committed (highness#343). So each test file runs from the repo root, and a
# change to the working tree across it fails that file: new, deleted or changed paths, ignored
# ones too (a person's global gitignore hides some, such as .claude/settings.local.json), and the
# tracked content. Compared with the state before the file, so a dirty tree is fine.
cd "$ROOT" || exit 1
tree_state() {
  git status --porcelain --untracked-files=all --ignored 2>&1
  git diff HEAD --binary 2>&1 | cksum
}
watch=''; git rev-parse --is-inside-work-tree >/dev/null 2>&1 && watch=1
fail=0; n=0; failed=''
for t in "$ROOT"/tests/*_test.sh "$ROOT"/plugins/*/tests/*_test.sh; do
  [ -e "$t" ] || continue
  n=$((n + 1))
  printf '== %s\n' "${t#"$ROOT"/}"
  [ -z "$watch" ] || before=$(tree_state)
  ok=1; bash "$t" || ok=''
  if [ -n "$watch" ]; then
    after=$(tree_state)
    if [ "$before" != "$after" ]; then
      ok=''
      printf '  FAIL %s changed the working tree (git status, before/after):\n' "${t#"$ROOT"/}"
      diff <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed 's/^/    /'
    fi
  fi
  [ -n "$ok" ] || { fail=$((fail + 1)); failed="$failed ${t#"$ROOT"/}"; }
done
[ "$n" -gt 0 ] || { echo 'tests/run.sh: no *_test.sh found'; exit 1; }
# The failed files go on the closing line itself: output piped through tail/grep loses the '== ' headers.
if [ "$fail" -ne 0 ]; then printf '\n%d test file(s) failed under bash %s:%s\n' "$fail" "$BASH_VERSION" "$failed"; exit 1; fi
printf '\nAll %d test files passed under bash %s.\n' "$n" "$BASH_VERSION"
