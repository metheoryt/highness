#!/usr/bin/env bash
# What is not landed and forgotten in a workspace comes up as one piece of work past its due: one question about the
# work, never about a folder (highness#595, taken over from #607; lib/wt-begun.sh, lib/overdue.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_wt_begun.sh"
C="$HERE/../lib/crew.sh"; E="$ST/crew/inbox/.entries"; echo '{"crew":{"inbox":true}}' >"$HIGHNESS_CONFIG"
mkdir -p "$ST/crew"
# Two workspaces, each with a commit, a changed file and a new one; a ticket's worker has the second.
for b in forgotten K-1; do
  d="$SANDBOX/ws/$b"; git -C "$R" worktree add -q -b "$b" "$d" origin/main; echo b >"$d/b"; git -C "$d" add b; git -C "$d" commit -qm "$b"
  echo c >>"$d/b"; echo n >"$d/n"; pr "$b" NONE 0 x; rm -f "$FX/prs/$b.json"
done
reg add K-1 "$(jq -nc --arg w "$SANDBOX/ws/K-1" --arg r "$R" '{kind: "pointer", parent: "inbox", title: "One", key: "K-1", branch: "K-1", workspace: $w, root: $r, due: "1d"}')"
day() { HIGHNESS_NOW=$(jq -nr --argjson n $((NOW + $1 * DAY)) '$n | todate'); export HIGHNESS_NOW; begun "$1" >/dev/null; bash "$C" inbox overdue 2>&1; }
items() { cat "$E"/*.json 2>/dev/null | jq -s length; }
day 20
assert_eq 'the commits and the changed files are one piece of work' 'forgotten true true' "$(found | jq -r '"\(.branch) \((.dirty // "") != "") \((.tip // "") != "")"')"
assert_eq 'not past its due: no question' 0 "$(items)"
day 35
assert_eq 'past its due: one question, and none for the ticket with a worker' 1 "$(items)"
S=$(bash "$C" inbox show "$(cat "$E"/*.json | jq -r .id)" 2>&1)
assert_contains 'it names the work' "$S" 'branch forgotten: 1 commit'
assert_contains 'and recommends' "$S" 'Recommended:'
assert_not_contains 'it does not open with a folder' "$(printf '%s\n' "$S" | sed -n 1,2p)" "$SANDBOX/ws"
day 36; assert_eq 'and stays one' 1 "$(items)"
assert_summary
