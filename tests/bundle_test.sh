#!/usr/bin/env bash
# plugins/highness is the one-command install: a manifest whose dependencies are the usual set, and
# nothing else. hi-threads stays out (a model call after every turn), and hi-guard (a choice).
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
B="$ROOT/plugins/highness"; rc=0
check() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got [$3] want [$2]"; rc=1; fi; }
check 'the bundle holds only its manifest' ./.claude-plugin/plugin.json "$(cd "$B" && find . -type f)"
check 'the bundle brings the usual set' 'hi hi-crew hi-space' "$(jq -r '.dependencies | sort | join(" ")' "$B/.claude-plugin/plugin.json")"
check 'every dependency is in the marketplace' '' "$(jq -r --slurpfile m "$ROOT/.claude-plugin/marketplace.json" \
  '.dependencies - [$m[0].plugins[].name] | join(" ")' "$B/.claude-plugin/plugin.json")"
exit $rc
