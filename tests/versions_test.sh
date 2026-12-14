#!/usr/bin/env bash
# Every plugin declares one version, the same in each plugin.json: the marketplace ships as one
# release. A plugin with no version is cached under a commit sha, so its scripts cannot find a
# sibling at the same version, and two profiles on one box can run different snapshots unnoticed.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rc=0; want=''
for f in "$ROOT"/plugins/*/.claude-plugin/plugin.json; do
  v=$(jq -r '.version // empty' "$f")
  rel=${f#"$ROOT"/}
  if [ -z "$v" ]; then echo "  FAIL $rel declares no version"; rc=1; continue; fi
  [ -n "$want" ] || { want=$v; first=$rel; }
  if [ "$v" = "$want" ]; then echo "  ok   $rel $v"
  else echo "  FAIL $rel is $v, $first is $want (one version for every plugin)"; rc=1; fi
done
exit $rc
