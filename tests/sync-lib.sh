#!/usr/bin/env bash
# Copies the one script tree, lib/, whole and byte-identical into every plugins/<p>/lib/, so each
# plugin carries every script at its own version in every layout (the plugin cache keeps each
# plugin alone under cache/<marketplace>/<plugin>/<version>/) and no script reaches another plugin.
# Edit lib/, never a plugin's copy, then run this.
#
# Usage: bash tests/sync-lib.sh            copy lib/ into every plugin
#        bash tests/sync-lib.sh --check    exit 1 when a plugin's copy differs (tests/config_copies_test.sh)
# A file in a plugin's lib/ that lib/ lacks stops the copy before anything changes: it was added
# to the copy instead of lib/ (move it there) or is a leftover (delete it).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/lib"
[ -d "$SRC" ] || { echo "sync-lib: no $SRC" >&2; exit 2; }
# plugins/highness only brings the others by its dependencies: no script, so no copy.
DIRS=(); for d in "$ROOT"/plugins/*/; do [ "$(basename "$d")" = highness ] || DIRS+=("$d"); done

if [ "${1:-}" = --check ]; then
  rc=0
  for d in "${DIRS[@]}"; do
    p=$(basename "$d")
    if out=$(diff -r "$SRC" "$d/lib" 2>&1); then echo "  ok   plugins/$p/lib"
    else
      echo "  FAIL plugins/$p/lib differs from lib/ (bash tests/sync-lib.sh):"
      printf '%s\n' "$out" | head -5 | sed 's/^/         /'
      rc=1
    fi
  done
  exit $rc
fi
[ $# -eq 0 ] || { echo 'usage: tests/sync-lib.sh [--check]' >&2; exit 2; }

stray=''
for d in "${DIRS[@]}"; do
  [ -d "$d/lib" ] || continue
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [ -e "$SRC/$f" ] || stray="$stray plugins/$(basename "$d")/lib/$f"
  done <<EOF
$(cd "$d/lib" && find . -type f | sed 's#^\./##')
EOF
done
if [ -n "$stray" ]; then
  echo "sync-lib: not in lib/, so a copy would delete them; move each to lib/ or delete it:" >&2
  for f in $stray; do echo "  $f" >&2; done
  exit 1
fi
for d in "${DIRS[@]}"; do
  rm -rf "$d/lib" && cp -Rp "$SRC" "$d/lib" || { echo "sync-lib: copy into $d failed" >&2; exit 1; }
done
echo "sync-lib: lib/ copied into ${#DIRS[@]} plugins"
