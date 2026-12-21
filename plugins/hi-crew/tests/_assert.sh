#!/usr/bin/env bash
# Minimal assertion helpers for hi bash tests. Source from a *_test.sh file.
# Intentionally no 'set -e' — a test must keep running after a failed assertion.
: "${ASSERT_PASS:=0}"
: "${ASSERT_FAIL:=0}"

_assert_ok()  { ASSERT_PASS=$((ASSERT_PASS + 1)); printf '  ok   %s\n' "$1"; }
_assert_bad() { ASSERT_FAIL=$((ASSERT_FAIL + 1)); printf '  FAIL %s\n' "$1"; }

# py_sqlite: python3 with its sqlite3 module — what every profile-state.db fixture is built with
# and what hi reads Orca's database through. A box without one skips those cases, saying so.
py_sqlite() { python3 -I -c 'import sqlite3' >/dev/null 2>&1; }
skip() { printf '  skip %s\n' "$1"; }

# assert_eq <desc> <expected> <actual>
assert_eq() {
  if [ "$2" = "$3" ]; then _assert_ok "$1"; else _assert_bad "$1 — expected [$2] got [$3]"; fi
}

# assert_contains <desc> <haystack> <needle>
assert_contains() {
  case "$2" in
    *"$3"*) _assert_ok "$1" ;;
    *)      _assert_bad "$1 — [$3] not found" ;;
  esac
}

# assert_not_contains <desc> <haystack> <needle>
assert_not_contains() {
  case "$2" in
    *"$3"*) _assert_bad "$1 — [$3] unexpectedly present" ;;
    *)      _assert_ok "$1" ;;
  esac
}

# assert_status <desc> <expected-code> <actual-code>
assert_status() {
  if [ "$2" = "$3" ]; then _assert_ok "$1"; else _assert_bad "$1 — expected exit [$2] got [$3]"; fi
}

# Call at the end of a test file: prints a per-file summary, exits non-zero on any failure.
assert_summary() {
  printf '  --- %d passed, %d failed ---\n' "$ASSERT_PASS" "$ASSERT_FAIL"
  [ "$ASSERT_FAIL" -eq 0 ]
}

# shq <s>: <s> quoted the way the scripts quote a word in a line built for a shell (wt.sh _q):
# bare when safe, single-quoted otherwise. Expectations built with it hold under the suite's
# HOME and TMPDIR, whose paths carry a space (tests/run.sh).
shq() {
  case "$1" in
    ''|*[!A-Za-z0-9._/:@=+-]*) printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")" ;;
    *) printf '%s' "$1" ;;
  esac
}
