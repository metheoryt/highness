#!/usr/bin/env bash
# Runs every plugins/*/tests/*_test.sh as an isolated subprocess, or a part of them (--only).
#
# Usage: bash tests/run.sh [-j N] [--plain] [--jq PATH] [--only "WORD..."] [--bash PATH]...
# --only runs the test files whose path holds one of the words ("inbox answer wt_state"), and always the
# cheap ones over the whole tree ($ALWAYS below). A word that matches no file is refused, so a typing
# mistake never passes for a green run. What to name before a merge: CLAUDE.md.
# The files run N at a time (highness#194): -j N, or HI_RUN_JOBS, else every slot of the pool (1 with
# --plain, whose files share the caller's HOME). The pool (highness#634) is one per person and machine,
# shared by all runs on it: a slot per core, less one in twenty for the person (HI_RUN_SLOTS sets the
# number, HI_RUN_POOL the directory). A file waits for a slot (tests/slot.pl), so runs started together
# share the cores instead of each taking all of them, and a killed run gives its slots back by itself.
# The files run at low priority (nice). To stop a run, end its own process id, never a name pattern:
# its tests end with it, and no other run is touched. Each file's
# output is printed whole, with its time, when it finishes; the slowest files come before the
# closing line. -j 1 runs them one after another in the listed order.
# Each --bash runs the whole suite again with that bash first on PATH, so the tests' own
# `bash x.sh` and every `#!/usr/bin/env bash` resolve to it too; none runs it once under the first
# bash on PATH. bash 3.2 is the floor (macOS): tests/build-bash32.sh builds one on Linux.
# --jq puts that jq first on PATH for every run. jq 1.7 is the floor (macOS's /usr/bin/jq is
# 1.7.1, whose parser rejects what 1.8 accepts, highness#337): tests/get-jq17.sh fetches one.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
USAGE='usage: tests/run.sh [-j N] [--plain] [--jq PATH] [--only "WORD..."] [--bash PATH]...'
ALWAYS='tests/conventions_test.sh tests/config_copies_test.sh tests/versions_test.sh'
tree_state() {
  git status --porcelain --untracked-files=all --ignored 2>&1
  git diff HEAD --binary 2>&1 | cksum
}

# --one <file>: run one test file, as the pool below calls it (internal). Its output goes to a file
# and is printed whole once it ends, under a lock, so the blocks of files running at once never mix.
if [ "${1:-}" = --one ]; then
  rel=$2; key=$(printf '%s' "$rel" | tr / _); out="$HI_RUN_OUT/$key"
  cd "$ROOT" || exit 1
  # Files running at once must not share a HOME or TMPDIR: each gets its own, of the same shapes.
  if [ "${HI_RUN_PATHS:-}" = set ]; then
    d="$HI_RUN_BASE/$key"
    mkdir -p "$d/home dir" "$d/tmp real" && ln -s "$d/tmp real" "$d/tmp link" || exit 1
    export HOME="$d/home dir" TMPDIR="$d/tmp link"
  fi
  [ "${HI_RUN_WATCH:-}" != file ] || before=$(tree_state)
  start=$SECONDS
  bash "$rel" >"$out.log" 2>&1 </dev/null; rc=$?
  secs=$((SECONDS - start))
  if [ "${HI_RUN_WATCH:-}" = file ]; then
    after=$(tree_state)
    if [ "$before" != "$after" ]; then
      rc=1
      { printf '  FAIL %s changed the working tree (git status, before/after):\n' "$rel"
        diff <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed 's/^/    /'; } >>"$out.log"
    fi
  fi
  printf '%s %s %s\n' "$secs" "$rc" "$rel" >"$out.res"
  # A reader that went away (`| head`) must not kill this one while it holds the lock: every other
  # file would then wait for it forever. Ignored, the write fails and the lock is still let go.
  trap '' PIPE
  until mkdir "$HI_RUN_OUT/.lock" 2>/dev/null; do sleep 0.1; done
  { printf '== %s (%ss)\n' "$rel" "$secs"; cat "$out.log"; } 2>/dev/null
  rmdir "$HI_RUN_OUT/.lock"
  exit 0
fi

if [ "${1:-}" = -j ]; then
  case "${2:-}" in ''|*[!0-9]*|0) echo 'tests/run.sh: -j wants a number of jobs, 1 or more' >&2; exit 2 ;; esac
  export HI_RUN_JOBS=$2; shift 2
fi
if [ "${1:-}" = --plain ]; then export HI_RUN_PATHS=plain; shift; fi
jqd=''; base=''; outd=''
trap 'rm -rf ${jqd:+"$jqd"} ${base:+"$base"} ${outd:+"$outd"}' EXIT
if [ "${1:-}" = --jq ]; then
  [ $# -ge 2 ] && [ -x "$2" ] && [ -f "$2" ] || { echo 'tests/run.sh: --jq wants an executable jq' >&2; exit 2; }
  jqd=$(mktemp -d "${TMPDIR:-/tmp}/hi-jq.XXXXXX") || exit 1
  ln -s "$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")" "$jqd/jq"
  export PATH="$jqd:$PATH"; shift 2
fi
# --bash calls this script again: the words go there through the environment.
if [ "${1:-}" = --only ]; then
  [ -n "$(printf '%s' "${2:-}" | tr -d '[:space:]')" ] || { echo 'tests/run.sh: --only wants the words to look for' >&2; exit 2; }
  export HI_RUN_ONLY=$2; shift 2
fi
if [ $# -gt 0 ]; then
  rc=0; done_with=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --bash) [ $# -ge 2 ] || { echo "$USAGE" >&2; exit 2; } ;;
      *) echo "$USAGE" >&2; exit 2 ;;
    esac
    b=$2; shift 2
    [ -x "$b" ] || { echo "tests/run.sh: $b is not an executable bash" >&2; exit 2; }
    d=$(mktemp -d "${TMPDIR:-/tmp}/hi-run.XXXXXX") || exit 1
    ln -s "$(cd "$(dirname "$b")" && pwd -P)/$(basename "$b")" "$d/bash"
    HI_RUN_PID=$$ PATH="$d:$PATH" "$d/bash" "$ROOT/tests/run.sh" || { rc=1; done_with="$done_with $b"; }
    rm -rf "$d"
  done
  [ "$rc" = 0 ] || printf '\nfailed under:%s\n' "$done_with"
  exit "$rc"
fi

# Path shapes the team meets on macOS and Windows and a plain Linux run never does (highness#331):
# HOME holds a space ("Application Support") and TMPDIR sits behind a symlink, as macOS's /var is
# one for /private/var; its name holds a space too, so a test's own temp HOME gets one. Each file
# gets its own pair under $base (--one). --plain, or HI_RUN_PATHS=plain, runs with the caller's
# HOME and TMPDIR instead.
if [ "${HI_RUN_PATHS:-}" != plain ]; then
  base=$(mktemp -d "${TMPDIR:-/tmp}/hi-run.XXXXXX") && base=$(cd "$base" && pwd -P) || exit 1
  export HI_RUN_BASE="$base" HI_RUN_PATHS=set
fi
outd=$(mktemp -d "${TMPDIR:-/tmp}/hi-out.XXXXXX") || exit 1
export HI_RUN_OUT="$outd"
# An agent's session names its account in CLAUDE_CONFIG_DIR, and a test that runs the watch wrote a
# budget pause there: real workers on that account stopped. The suite never sees the caller's.
unset CLAUDE_CONFIG_DIR
cpus=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)
case "$cpus" in ''|*[!0-9]*|0) cpus=4 ;; esac
slots=${HI_RUN_SLOTS:-}
case "$slots" in ''|*[!0-9]*|0) slots=$((cpus - (cpus + 19) / 20)); [ "$slots" -ge 1 ] || slots=1 ;; esac
# Not under TMPDIR, which differs from one session to the next: every run must find the same pool.
pool=${HI_RUN_POOL:-/tmp/hi-tests-$(id -u)}; no_pool=''
if ! command -v perl >/dev/null 2>&1; then no_pool='no perl'
elif ! { mkdir -p -m 700 "$pool" 2>/dev/null; [ -d "$pool" ] && [ ! -L "$pool" ] && [ -O "$pool" ] && [ -w "$pool" ]; }; then no_pool="$pool is not a directory of yours"
fi
# The process to end to stop this run: under --bash, the one that goes through the bashes.
me=${HI_RUN_PID:-$$}; unset HI_RUN_PID
# --plain shares the caller's HOME among the files, so they run one at a time unless asked.
jobs=$slots; [ "${HI_RUN_PATHS:-}" = set ] || jobs=1
jobs=${HI_RUN_JOBS:-$jobs}
case "$jobs" in ''|*[!0-9]*|0) jobs=4 ;; esac
printf 'bash %s (%s), %s (%s), %s at a time\n' "$BASH_VERSION" "$(command -v bash)" "$(jq --version 2>/dev/null)" "$(command -v jq)" "$jobs"
if [ -z "$no_pool" ]; then printf 'run %s, %s slots shared by every run on this machine (%s)\n' "$me" "$slots" "$pool"
else printf 'run %s, its cores are not shared with other runs: %s\n' "$me" "$no_pool"; fi
[ "${HI_RUN_PATHS:-}" = set ] && printf 'HOME and TMPDIR per file under %s\n' "$base"
# A test writes only under its own temp dirs. One that wrote to a relative path left files in the
# repo, and they got committed (highness#343). So each test file runs from the repo root, and a
# change to the working tree fails the run: new, deleted or changed paths, ignored ones too (a
# person's global gitignore hides some, such as .claude/settings.local.json), and the tracked
# content. Compared with the state before, so a dirty tree is fine. Run one at a time (-j 1),
# each file is checked on its own and named; run at once, a file cannot be told from the others
# running beside it, so the check spans the whole run and the failure says to re-run with -j 1.
cd "$ROOT" || exit 1
watch=''
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if [ "$jobs" = 1 ]; then export HI_RUN_WATCH=file; else watch=run; unset HI_RUN_WATCH; before=$(tree_state); fi
fi
files=''; n=0; all=0; only=${HI_RUN_ONLY:-}; unset HI_RUN_ONLY
set -f; words=$(printf '%s ' $only); set +f
for w in $words; do
  hit=''
  for t in tests/*_test.sh plugins/*/tests/*_test.sh; do case "$t" in *"$w"*) hit=1; break ;; esac; done
  [ -n "$hit" ] || { echo "tests/run.sh: --only: no test file has \"$w\" in its path" >&2; exit 2; }
done
for t in tests/*_test.sh plugins/*/tests/*_test.sh; do
  [ -e "$t" ] || continue
  all=$((all + 1))
  if [ -n "$only" ]; then
    take=''
    for w in $words; do case "$t" in *"$w"*) take=1; break ;; esac; done
    case " $ALWAYS " in *" $t "*) take=1 ;; esac
    [ -n "$take" ] || continue
  fi
  files="$files$t
"; n=$((n + 1))
done
[ "$n" -gt 0 ] || { echo 'tests/run.sh: no *_test.sh found'; exit 1; }
# The slowest first, by the last run's times: a long file that starts late holds the whole run up
# (plugins/hi-space/ sorts late, and its wt_* files are among the longest). A file with no time yet goes
# first. The times live in the git dir, out of the working tree; no git dir, the listed order.
times=$(git rev-parse --git-path hi-run-times 2>/dev/null) || times=''
order=$files
[ "$jobs" = 1 ] || order=$(printf '%s' "$files" | awk -v tf="$times" '
  BEGIN { if (tf != "") while ((getline l < tf) > 0) { split(l, a, " "); t[a[2]] = a[1] } }
  { print (($0 in t) ? t[$0] : 999999) " " $0 }' | sort -rn -k1,1 | cut -d' ' -f2-)
start=$SECONDS
if [ -z "$no_pool" ]; then set -- perl "$ROOT/tests/slot.pl" "$$,$me" "$pool" "$slots"; else set --; fi
printf '%s\n' "$order" | nice -n 19 xargs -n 1 -P "$jobs" ${1+"$@"} bash "$ROOT/tests/run.sh" --one
took=$((SECONDS - start))
# A part of the files must not wipe the times of the rest.
[ -z "$times" ] || [ -n "$only" ] || cat "$outd"/*.res 2>/dev/null | awk '{ print $1, $3 }' >"$times" 2>/dev/null
fail=0; failed=''
for t in $files; do
  key=$(printf '%s' "$t" | tr / _)
  rc=$(cut -d' ' -f2 "$outd/$key.res" 2>/dev/null) || rc=''
  [ "$rc" = 0 ] && continue
  [ -n "$rc" ] || printf '\n== %s: no result (killed?)\n' "$t"
  fail=$((fail + 1)); failed="$failed $t"
done
if [ "$watch" = run ]; then
  after=$(tree_state)
  if [ "$before" != "$after" ]; then
    printf '\n  FAIL a test file changed the working tree (git status, before/after); bash tests/run.sh -j 1 names it:\n'
    diff <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed 's/^/    /'
    fail=$((fail + 1)); failed="$failed (working-tree)"
  fi
fi
printf '\nslowest:\n'
cat "$outd"/*.res 2>/dev/null | sort -rn | head -5 | awk '{ printf "  %4ss  %s\n", $1, $3 }'
printf 'whole run: %ss, %s at a time\n' "$took" "$jobs"
# The failed files go on the closing line itself: output piped through tail/grep loses the '== ' headers.
if [ "$fail" -ne 0 ]; then printf '\n%d test file(s) failed under bash %s:%s\n' "$fail" "$BASH_VERSION" "$failed"; exit 1; fi
if [ -n "$only" ]; then printf '\n%d of %d test files ran (--only "%s") and passed under bash %s.\n' "$n" "$all" "$only" "$BASH_VERSION"; exit 0; fi
printf '\nAll %d test files passed under bash %s.\n' "$n" "$BASH_VERSION"
