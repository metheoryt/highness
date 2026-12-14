#!/usr/bin/env bash
# paths.sh — one form for a path before two of them are compared (highness#331).
#
# Edit lib/paths.sh, then run tests/sync-lib.sh, which copies lib/ into every plugin
# (tests/config_copies_test.sh checks the copies).
#
#   . paths.sh               then: hi_path <path> prints its one form
#   paths.sh <path>          the same, as a command
#
# The same directory reaches a script in several spellings, and an equality test between two of
# them fails with no error, as "not found" or "not a workspace":
#   - a symlink: macOS's /var is /private/var, so mktemp's /var/folders/… and a `pwd -P` of it
#     differ (highness#250, #317);
#   - Git Bash on Windows: `pwd` says /c/Users/…, git and Orca say C:/Users/… (highness#326).
# The one form: symlinks resolved in every directory (`cd -P`; a file's last component is kept),
# then on Windows the mixed form, `cygpath -m` (C:/Users/…), which git and Orca print too.
# A path that does not exist, nor its directory, is only converted, never resolved. A trailing
# slash goes. Relative paths are taken from the cwd. Nothing here needs GNU readlink -f.

hi_path() {
  local p=${1:-} d
  [ -n "$p" ] || return 1
  [ "$p" = / ] || p=${p%/}
  if [ -d "$p" ]; then
    d=$(CDPATH='' cd -P -- "$p" 2>/dev/null && pwd -P) && p=$d
  else
    case "$p" in
      */*) d=$(CDPATH='' cd -P -- "${p%/*}/" 2>/dev/null && pwd -P) && p="${d%/}/${p##*/}" ;;
      *)   [ -e "$p" ] && p="$(pwd -P)/$p" ;;
    esac
  fi
  if command -v cygpath >/dev/null 2>&1; then
    d=$(cygpath -m "$p" 2>/dev/null) && [ -n "$d" ] && p=$d
  fi
  printf '%s\n' "$p"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  [ $# = 1 ] && [ -n "$1" ] || { printf 'usage: paths.sh <path>\n' >&2; exit 2; }
  hi_path "$1"
fi
