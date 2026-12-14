#!/usr/bin/env bash
# Fetches the jq 1.7.1 release binary (the jq macOS ships as /usr/bin/jq, jq-1.7.1-apple) for
# tests/run.sh --jq: its parser rejects programs jq 1.8 accepts (highness#337), so a run under it
# keeps every jq program here parsing on macOS. Checked against the release's sha256sum.txt.
#
# Usage: bash tests/get-jq17.sh <dest-dir>     → <dest-dir>/jq
# Needs curl and network access (github.com).
set -euo pipefail
[ $# -eq 1 ] || { echo 'usage: tests/get-jq17.sh <dest-dir>' >&2; exit 2; }
case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) asset=jq-linux-amd64 sum=5942c9b0934e510ee61eb3e30273f1b3fe2590df93933a93d7c58b81d19c8ff5 ;;
  Linux/aarch64|Linux/arm64) asset=jq-linux-arm64 sum=4dd2d8a0661df0b22f1bb9a1f9830f06b6f3b8f7d91211a1ef5d7c4f06a8b4a5 ;;
  Darwin/x86_64) asset=jq-macos-amd64 sum=4155822bbf5ea90f5c79cf254665975eb4274d426d0709770c21774de5407443 ;;
  Darwin/arm64) asset=jq-macos-arm64 sum=0bbe619e663e0de2c550be2fe0d240d076799d6f8a652b70fa04aea8a8362e8a ;;
  *) echo "get-jq17: no jq 1.7.1 release binary for $(uname -s)/$(uname -m)" >&2; exit 1 ;;
esac
mkdir -p "$1"; dest=$(cd "$1" && pwd -P)
curl -fsSL -o "$dest/jq.part" "https://github.com/jqlang/jq/releases/download/jq-1.7.1/$asset"
if command -v sha256sum >/dev/null; then got=$(sha256sum "$dest/jq.part"); else got=$(shasum -a 256 "$dest/jq.part"); fi
[ "${got%% *}" = "$sum" ] || { rm -f "$dest/jq.part"; echo "get-jq17: $asset: checksum mismatch" >&2; exit 1; }
chmod +x "$dest/jq.part" && mv "$dest/jq.part" "$dest/jq"
echo "got $("$dest/jq" --version): $dest/jq"
