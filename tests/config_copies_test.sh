#!/usr/bin/env bash
# Every plugin's lib/ is a byte-identical copy of the one script tree, lib/ (highness#344): edit
# lib/, then run `bash tests/sync-lib.sh`.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bash "$ROOT/tests/sync-lib.sh" --check
