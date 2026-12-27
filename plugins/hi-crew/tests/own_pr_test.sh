#!/usr/bin/env bash
# crew.sh: what is said of a ticket's pull request is about its own one, and the latest run of each check
# (highness#731): an older round's on a branch of the same name, a pull request replaced by another, a check run twice.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_crew_watch.sh"
P=https://forge/pr
said() { bash "$C" events | cut -f2,4,5 | grep -v 'closed with no merge seen'; bash "$C" events --ack; }   # but for the end of a ticket closed below
st() { printf '%s\n' "$2" >"$WR/state-$1.json"; }
snap() { jq -r "$2" "$W/state/crew/watch/$1.json" 2>/dev/null; }

# --- an older round's pull request, on a branch of the same name. $GHLIST: what gh lists of that branch.
mkdir -p "$W/ghbin" "$W/ws"; git -C "$W/ws" init -q; git -C "$W/ws" checkout -q -b feat
git -C "$W/ws" remote add origin https://github.com/o/r.git; WS=$(cd "$W/ws" && pwd -P)
export GHLIST="$W/ghlist"
cat >"$W/ghbin/gh" <<'EOF'
#!/bin/sh
[ "$1 $2" = "pr list" ] || exit 1
# With -R it is the origin that is asked, without it the parent of a fork.
case " $* " in *' -R '*) cat "$GHLIST" ;; *) cat "$GHLIST.parent" ;; esac
EOF
chmod +x "$W/ghbin/gh"
row() { # <number> <state> <closedAt, or empty> [<fork>]
  jq -nc --argjson n "$1" --arg s "$2" --arg c "$3" --argjson f "${4:-false}" '{number: $n, state: $s, url: "https://forge/pr/\($n)",
    closedAt: (if $c == "" then null else $c end), isCrossRepository: $f}'
}
list() { jq -cs . >"$GHLIST"; }
gwatch() { PATH="$W/ghbin:$PATH" bash "$C" watch; }
rec() { # <key>: a ticket started on 2026-05-01 that recorded no pull request; of two of them a session asked to hear
  bash "$C" record "$1" "$(jq -nc --arg r "$WR" --arg w "$WS" '{run: "run_w1", root: $r, workspace: $w, branch: "feat",
    created_at: "2026-05-01T00:00:00Z"}')"
  case "$1" in O-1|O-3) bash "$C" record "$1" '{"tell":["run_w9"]}' ;; esac
}
prof() { bash "$C" get "$1" | jq -r '.pr // "none"'; }

st 40 '{"state":"merged"}'; st 41 '{"state":"open"}'; st 42 '{"state":"merged"}'; st 43 '{"state":"closed"}'
rec O-1; row 40 MERGED 2026-04-01T00:00:00Z | list; gwatch
check 'merged before the ticket was started: not its pull request' "$(prof O-1)|$(snap O-1 .state)|$(said)" 'none||'
{ row 40 MERGED 2026-04-01T00:00:00Z; row 41 OPEN ''; } | list; gwatch
check 'its own, once there is one, is found' "$(prof O-1)|$(snap O-1 .state)" "$P/41|open"
rec O-2; { row 40 CLOSED 2026-04-01T00:00:00Z; row 39 OPEN ''; } | list; st 39 '{"state":"open"}'; gwatch
check 'an older one still open is its own, whatever ended above it' "$(prof O-2)" "$P/39"
rec O-3; row 42 MERGED 2026-05-02T00:00:00Z | list; gwatch
check 'one that merged since the start is its own, and told' "$(prof O-3)|$(said)" "$P/42|O-3	$P/42	PR merged (this session asked to hear of it once)"
rec O-4; row 42 MERGED '' | list; gwatch
check 'a forge that does not say when: as before' "$(prof O-4)" "$P/42"; said >/dev/null
# A fork's clone: its parent is asked too.
git -C "$W/ws" remote add upstream https://github.com/up/r.git
rec O-5; echo '[]' >"$GHLIST"; row 40 MERGED 2026-04-01T00:00:00Z | jq -cs . >"$GHLIST.parent"; gwatch
check "in a fork's parent: not its own either" "$(prof O-5)" none
{ row 40 MERGED 2026-04-01T00:00:00Z; row 42 MERGED 2026-05-02T00:00:00Z; } | jq -cs . >"$GHLIST.parent"; gwatch
check "in a fork's parent: its own is found" "$(prof O-5)" "$P/42"; said >/dev/null
git -C "$W/ws" remote remove upstream

for k in O-1 O-2 O-3 O-4 O-5; do bash "$C" close "$k" >/dev/null 2>&1; done; bash "$C" events --ack

# --- a pull request replaced by another: nothing is compared with the old one
on() { bash "$C" record "$1" "{\"pr\":\"$P/$2\",\"run\":\"run_w1\",\"root\":\"$WR\"}"; }
results() { jq -r --arg k "$1" 'select(.kind == "report" and .crew == "watch" and .entry == $k) | .result' "$W/state/log.jsonl"; }
st 50 '{"state":"open","ci":"success","head":"aaaaaaaaaa","people":4,"approvals":["ann"],"rerequested":[]}'
st 51 '{"state":"open","ci":"success","head":"bbbbbbbbbb","people":2,"approvals":[],"rerequested":[]}'
on R-1 50; bash "$C" watch; check "a ticket's first pull request: its first look is silent" "$(said)" ''
on R-1 51; bash "$C" watch
check 'the new one: its own comments, and no approval of the old one lost' "$(said)" "R-1	$P/51	2 new comment(s) from people"
check 'the log has it as first seen, not as a push' "$(results R-1 | tail -1)" "PR open: $P/51"
bash "$C" watch; check 'and a second look tells nothing' "$(said)" ''
st 52 '{"state":"merged","ci":"failure","head":"cccccccccc","people":1,"approvals":["ann"],"rerequested":[],"findings":1,"finding_ids":["z"]}'
N=$(date +%s); on R-1 52; HI_NOW=$N bash "$C" watch
check 'one already merged when first seen: its end and what people wrote' "$(said)" "R-1	$P/52	PR merged
R-1	$P/52	1 new comment(s) from people"
for i in 600 1200 1800; do HI_NOW=$((N + i)) bash "$C" watch; done
check 'and nothing for the worker, then or later' "$(said)" ''
st 53 '{"state":"merged","head":"dddddddddd","people":0}'
on R-1 53; bash "$C" watch
check 'merged after a merged one: told too' "$(said)" "R-1	$P/53	PR merged"
check 'and in the log as a merge' "$(results R-1 | tail -1)" "PR merged: $P/53"
bash "$C" watch; check 'once' "$(said)" ''
# What review bots wrote on it before its first look is held and told like any other.
st 55 '{"state":"open","ci":"success","people":0,"approvals":["ann"],"rerequested":[]}'
on R-1 55; bash "$C" watch
check 'an open one already approved: told' "$(said)" "R-1	$P/55	approved by ann"
st 54 '{"state":"open","head":"eeeeeeeeee","ci":"failure","people":0,"findings":2,"finding_ids":["a","b"],"bot_comments":0,"bot_comment_ids":[]}'
on R-1 54; N=$(date +%s); HI_NOW=$N bash "$C" watch
check "a failed CI is told; the bots' findings wait" "$(said)" "R-1	$P/54	CI failed on eeeeeeee"
for i in 600 1200 1800; do HI_NOW=$((N + i)) bash "$C" watch; done
check 'then they are told once' "$(said)" "R-1	$P/54	2 new finding(s) from review bots"
# A note of an older highness names no pull request: it is of this one.
jq -c 'del(.pr)' "$W/state/crew/watch/R-1.json" >"$W/n" && mv "$W/n" "$W/state/crew/watch/R-1.json"
HI_NOW=$((N + 2400)) bash "$C" watch; check 'a note that names none: nothing is told again' "$(said)" ''

# --- a check run twice on one commit: its latest run counts
eval "$(sed -n "/^CHECKS='/,/;'\$/p; /^gh_state()/,/^}/p; /^handover_review()/,/^}/p" "$C")"
cat >"$W/ghbin/gh" <<'EOF'
#!/bin/sh
[ "$1 $2" = "pr view" ] || exit 1
jq -c '{state: "OPEN", isDraft: false, headRefOid: "abc", statusCheckRollup: ., comments: [], reviews: [], latestReviews: [], reviewRequests: []}' "$ROLL"
EOF
export ROLL="$W/roll"
r() { # <name> <conclusion, or empty: not completed> <startedAt> [<workflow>]
  jq -nc --arg n "$1" --arg c "$2" --arg s "$3" --arg w "${4:-ci}" '{__typename: "CheckRun", name: $n, workflowName: $w, conclusion: $c,
    status: (if $c == "" then "QUEUED" else "COMPLETED" end), startedAt: $s}'
}
s() { jq -nc --arg s "$1" '{__typename: "StatusContext", context: "ext", state: $s, startedAt: "2026-01-01T00:00:00Z"}'; }
ci() { # <what> <gh_state's ci> <the handover's words>; the rollup on stdin
  jq -cs . >"$ROLL"
  check "$1" "$(PATH="$W/ghbin:$PATH" gh_state x '(agent)' | jq -r .ci)" "$2"
  check "$1: a handover says the same" "$(PATH="$W/ghbin:$PATH" handover_review https://github.com/o/r/pull/1 "$(jq -c '{statusCheckRollup: .}' "$ROLL")" | sed -n 1p)" "- CI: $3."
}
{ r t CANCELLED 2026-01-01T00:00:01Z; r t SUCCESS 2026-01-01T00:00:09Z; } | ci 'cancelled, then passed' success green
{ r t SUCCESS 2026-01-01T00:00:09Z; r t FAILURE 2026-01-01T00:00:01Z; } | ci 'failed, then passed, in any order' success green
{ r t SUCCESS 2026-01-01T00:00:01Z; r t FAILURE 2026-01-01T00:00:09Z; } | ci 'passed, then failed' failure 'failing (t)'
{ r t FAILURE 2026-01-01T00:00:01Z; r t '' 0001-01-01T00:00:00Z; } | ci 'failed, and queued again' pending pending
{ r t SUCCESS 2026-01-01T00:00:01Z; r t '' 0001-01-01T00:00:00Z; } | ci 'passed, and queued again' pending pending
{ r t CANCELLED 2026-01-01T00:00:01Z; r t SUCCESS 2026-01-01T00:00:01Z; } | ci 'started in the same second: the cancelled one is the old one' success green
{ r t FAILURE 2026-01-01T00:00:01Z; r t SUCCESS 2026-01-01T00:00:01Z; } | ci 'started in the same second, one failed: both count' failure 'failing (t)'
{ r t FAILURE 2026-01-01T00:00:01Z one; r t SUCCESS 2026-01-01T00:00:09Z two; } | ci 'the same name in two workflows: two checks' failure 'failing (t)'
r t CANCELLED 2026-01-01T00:00:01Z | ci 'cancelled alone' failure 'failing (t)'
for c in STARTUP_FAILURE ACTION_REQUIRED STALE TIMED_OUT; do r t "$c" 2026-01-01T00:00:01Z | ci "ended as $c" failure 'failing (t)'; done
{ r t SKIPPED 2026-01-01T00:00:01Z; r u NEUTRAL 2026-01-01T00:00:01Z; } | ci 'skipped and neutral' success green
s PENDING | ci 'a status still pending' pending pending
s EXPECTED | ci 'a status expected' pending pending
s ERROR | ci 'a status in error' failure 'failing (ext)'
printf '' | ci 'no checks' '' 'no checks reported'

exit $fail
