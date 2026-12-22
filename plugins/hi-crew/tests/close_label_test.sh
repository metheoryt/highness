#!/usr/bin/env bash
# crew.sh close on a ticket whose GitHub issue stays open: nobody works on it any more, so the label
# that says so comes off, through the GitHub adapter (highness#191).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

mkdir -p "$T/bin" "$T/root/.claude"
git -C "$T/root" init -q && git -C "$T/root" remote add origin https://github.com/team/proj.git
printf '#!/bin/sh\nexit 1\n' >"$T/bin/orca"
# One issue whose labels, state and comments are files; the PR's state comes from crew.pr_state.
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/gh.log"
[ ! -f "$FAKE/down" ] || { echo 'HTTP 502' >&2; exit 1; }
case "$1 $2" in
  "issue view") jq -nc --arg n "$3" --arg s "$(cat "$FAKE/state.txt")" --slurpfile l "$FAKE/labels" --slurpfile c "$FAKE/comments" \
    '{number: ($n | tonumber), title: "T", url: "https://github.com/team/proj/issues/\($n)", state: $s,
      labels: ($l[0] | map({name: .})), comments: $c[0], assignees: [], body: ""}' ;;
  "issue edit")
    [ ! -f "$FAKE/kill" ] || { rm -f "$FAKE/kill"; kill -9 "$CLOSE_PID"; exit 1; }
    while [ $# -gt 0 ]; do [ "$1" != --remove-label ] || rm=$2; shift; done
    jq -c --arg r "$rm" 'map(select(. != $r))' "$FAKE/labels" >"$FAKE/l" && mv "$FAKE/l" "$FAKE/labels" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh" "$T/bin/orca"
export PATH="$T/bin:$PATH" FAKE="$T" ORCA_CLI_COMMAND="$T/bin/orca"

setup() { # <root config> [<PR state>]
  rm -f "$T/down" "$T/gh.log"; : >"$T/gh.log"
  printf '%s' "$1" >"$T/root/.claude/highness.json"
  jq -n --arg s "${2:-merged}" '{crew: {pr_state: "echo \u0027{\"state\":\"\($s)\"}\u0027"}}' >"$HIGHNESS_CONFIG"
  echo OPEN >"$T/state.txt"
  echo '["in-progress","needs-decision","bug"]' >"$T/labels"; echo '[]' >"$T/comments"
}
rec() { # <KEY> [<more facts>]
  local x=${2:-}; [ -n "$x" ] || x='{}'
  bash "$C" record "$1" "$(jq -nc --arg r "$T/root" --argjson x "$x" \
    '{repo: "team/proj", root: $r, dispatch: "ctx_a", workspace: "/w/ws-a", pr: "https://github.com/team/proj/pull/9"} + $x')"
}
labels() { jq -r 'join(" ")' "$T/labels"; }
closed() { bash "$C" get "$1" >/dev/null 2>&1 && echo open || echo closed; }

setup '{}'; rec proj-7
out=$(bash "$C" close proj-7 2>&1)
check 'no tracker set: in-progress is off, the other labels stay' "$(labels)" 'needs-decision bug'
check 'no tracker set: the facts are closed' "$(closed proj-7)" closed
has 'says the issue stays open' "$out" 'proj-7 stays open'

setup '{"tracker": {"kind": "github", "statuses": {"Doing": "active", "needs-decision": "waiting"}}}'
echo '["doing","needs-decision","in-progress"]' >"$T/labels"; rec proj-8
bash "$C" close proj-8 2>/dev/null
check 'tracker.statuses: only the label mapped to active, in any case' "$(labels)" 'needs-decision in-progress'

# The tracker in the person's own block for the owner, a repo file that says nothing of it.
setup '{"docs": {}}'; echo '["doing","bug"]' >"$T/labels"; rec proj-20
jq '.repos.team.tracker = {kind: "github", statuses: {"Doing": "active"}}' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"
bash "$C" close proj-20 2>/dev/null
check "statuses in the person's own file: the mapped label is off" "$(labels)" bug

setup '{}'; rec proj-9 '{"pr": null}'
bash "$C" close proj-9 2>/dev/null
check 'no PR (a worker that built nothing): off too' "$(labels)" 'needs-decision bug'

setup '{}'; echo CLOSED >"$T/state.txt"; rec proj-10
bash "$C" close proj-10 2>/dev/null
check 'a closed issue is left alone' "$(grep -c 'issue edit' "$T/gh.log")" 0

setup '{}' open; rec proj-11
bash "$C" close proj-11 2>/dev/null
check 'the PR is still open: the label stays' "$(labels)" 'in-progress needs-decision bug'

# --- the work goes on in another worker
setup '{}'; rec proj-12; rec other-1 '{"repo": "team/other", "refs": ["https://github.com/team/proj/issues/12"]}'
bash "$C" close proj-12 2>/dev/null
check 'another open ticket names the issue: the label stays' "$(labels)" 'in-progress needs-decision bug'
bash "$C" close other-1 2>/dev/null

lock() { jq -nc --arg w "$1" --arg d "$2" --arg at "$3" '[{author: {login: "x"}, createdAt: $at,
  body: "(agent) hi-crew took this ticket for workspace \($w), dispatch \($d)."}]' >"$T/comments"; }
setup '{}'; lock ws-b ctx_b 2099-01-01T00:00:00Z; rec proj-13
bash "$C" close proj-13 2>/dev/null
check 'a later lock comment of another worker: the label stays' "$(labels)" 'in-progress needs-decision bug'
setup '{}'; lock ws-a ctx_a 2099-01-01T00:00:00Z; rec proj-14
bash "$C" close proj-14 2>/dev/null
check 'its own lock comment: off' "$(labels)" 'needs-decision bug'
setup '{}'; lock ws-b ctx_b 2020-01-01T00:00:00Z; rec proj-15
bash "$C" close proj-15 2>/dev/null
check 'a lock from before this worker: off' "$(labels)" 'needs-decision bug'

# --- cut off midway (highness#541): the same close again finishes it
setup '{}'; rec proj-21; : >"$T/kill"
(bash -c 'export CLOSE_PID=$$; exec bash "$0" close proj-21' "$C" >/dev/null 2>&1) 2>/dev/null
check 'a close cut off: the facts are still open' "$(closed proj-21) $(labels)" 'open in-progress needs-decision bug'
bash "$C" close proj-21 2>/dev/null; rc=$?
check 'the same close again: closed, the label off' "$rc $(closed proj-21) $(labels)" '0 closed needs-decision bug'

# --- never in the way of the close
setup '{}'; rec proj-16; : >"$T/down"
out=$(bash "$C" close proj-16 2>&1); rc=$?
check 'the forge is down: exit 0' "$rc" 0
check 'the forge is down: the facts are closed' "$(closed proj-16)" closed
has 'the forge is down: said' "$out" 'may still say it is worked on'

setup '{}'; rec proj-17 '{"take_failed": "2026-01-01T00:00:00Z"}'
bash "$C" close proj-17 2>/dev/null
check 'a ticket its worker never took: left as it was' "$(labels)" 'in-progress needs-decision bug'

setup '{"tracker": {"kind": "jira", "base_url": "https://jira.example"}}'; rec proj-18
bash "$C" close proj-18 2>/dev/null
check 'another tracker: GitHub is not touched' "$(grep -c '^issue' "$T/gh.log")" 0
setup '{"tracker": {"commands": {"comment": "true"}}}'; rec proj-19
bash "$C" close proj-19 2>/dev/null
check "a team's own comment script, no kind: GitHub is not touched" "$(grep -c '^issue' "$T/gh.log")" 0

exit "$fail"
