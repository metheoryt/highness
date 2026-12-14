#!/usr/bin/env bash
# shared/paths.sh: one form for a path — symlinks resolved (macOS /var is /private/var), a space
# kept whole, Git Bash /c/… made C:/… by cygpath (a stub here plays Git Bash's) (highness#331).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
P="$ROOT/shared/paths.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/paths test.XXXXXX"); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got [$2] want [$3]"; fail=1; fi; }

R=$(cd "$T" && pwd -P)
mkdir -p "$R/real dir/sub"
ln -s "$R/real dir" "$R/link"
: >"$R/real dir/f.md"

check 'a directory through a symlink: the real one' "$(bash "$P" "$R/link/sub")" "$R/real dir/sub"
check 'a trailing slash goes' "$(bash "$P" "$R/link/")" "$R/real dir"
check 'a file: its directory resolved, its name kept' "$(bash "$P" "$R/link/f.md")" "$R/real dir/f.md"
check 'a missing file in a real directory: the directory resolved' "$(bash "$P" "$R/link/new.md")" "$R/real dir/new.md"
check 'a path that does not exist at all: as given' "$(bash "$P" /no/such/dir/)" /no/such/dir
check 'relative: from the cwd' "$(cd "$R/link" && bash "$P" sub)" "$R/real dir/sub"
check 'the root stays /' "$(bash "$P" /)" /
check 'two spellings of one directory compare equal' \
  "$( . "$P"; [ "$(hi_path "$R/link/sub/..")" = "$(hi_path "$R/real dir/")" ] && echo same)" same
bash "$P" >/dev/null 2>&1; check 'no argument: usage, exit 2' "$?" 2

# Git Bash: cygpath -m turns the POSIX form into the one git and Orca print.
mkdir -p "$T/bin"
cat >"$T/bin/cygpath" <<'S'
#!/bin/sh
[ "$1" = -m ] || exit 2
case "$2" in /c/*) printf 'C:/%s\n' "${2#/c/}" ;; *) printf '%s\n' "$2" ;; esac
S
chmod +x "$T/bin/cygpath"
check 'Git Bash /c/…: C:/…' "$(PATH="$T/bin:$PATH" bash "$P" /c/Users/someone/orca/workspace)" C:/Users/someone/orca/workspace
check 'C:/… stays C:/…' "$(PATH="$T/bin:$PATH" bash "$P" C:/Users/someone/orca/workspace)" C:/Users/someone/orca/workspace
exit $fail
