#!/usr/bin/env bash
# The last known value of a source (threads-read.sh, th_check; highness#442): the live check keeps
# every state it reads with when and where it read it. A source that cannot be read now shows that
# last value apart, labelled with when it was read and from where, never as current: it closes no
# thread and finishes no linked work. A source that never answered still shows as unreadable. The
# label holds the time of the read, not an age, so the pulse line stays the same from one read to
# the next while nothing changes.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TR="$HERE/../lib/threads-read.sh"; REG="$HERE/../lib/register.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap '[ -n "${KEEP:-}" ] && echo "kept $T" || rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" STATES="$T/states" DOWN="$T/down"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

mkdir -p "$T/proj" "$T/bin" "$T/down" "$T/state/threads"; git -C "$T/proj" init -q
# The team's commands: one per kind, each down while $DOWN/<kind> exists.
cat >"$T/fake.sh" <<'EOF'
#!/bin/sh
[ -e "$DOWN/$1" ] && { echo 'connection refused' >&2; exit 1; }
[ -e "$DOWN/$1.junk" ] && { echo "not json"; exit 0; }
grep "^$2	" "$STATES" | cut -f2 | grep .
EOF
jq -n --arg f "$T/fake.sh" '{threads: {check: {pr: "sh \($f | @sh) pr {{PR}}", ticket: "sh \($f | @sh) ticket {{KEY}}"}}}' >"$T/user.json"
jq -n --arg p "$T/proj" '
  def th($id; $pr; $ticket): {id: $id, project: $p, title: $id, status: "waiting", waits_on: "person",
    next: "n", open_items: [], pr: $pr, ticket: $ticket, updated: "x", updated_epoch: 1};
  {threads: [th("open"; "svc#1"; ""), th("half"; "svc#3"; "AB-3"), th("never"; "svc#404"; "")]}' >"$T/state/threads/threads.json"
add() { bash "$REG" add "$1" "$(jq -nc --argjson r "$2" '{kind: "small-item", parent: "inbox", title: "item", refs: $r}')"; }
add half-item '["https://github.com/o/svc/pull/3","AB-3"]'
add never-item '["svc#404"]'
there() { bash "$REG" get "$1" >/dev/null && echo open || echo gone; }
st() { jq -r --arg id "$1" '.threads[] | select(.id == $id) | .status' "$T/state/threads/threads.json"; }
pulse() { (cd "$T/proj" && HI_THREADS_PULSE_TTL=0 bash "$TR" pulse); }
line() { printf '%s\n' "$1" | jq -c --arg t "$2" 'select(.title == $t and (.section // "") != "linked work")'; }

printf 'svc#1\t{"state":"open"}\nsvc#3\t{"state":"merged"}\nhttps://github.com/o/svc/pull/3\t{"state":"merged"}\nAB-3\t{"state":"In Review","resolved":false}\n' >"$STATES"

echo '--- read now: current'
p=$(pulse); p0=$p
check 'a state read now is live' "$(line "$p" open | jq -r .live)" 'svc#1 open'
check 'and carries no last known value' "$(line "$p" open | jq -c '.last_known')" '[]'
t1=$(jq -r '.at' "$T"/state/threads/check/*-pr-svc_1.json)
check 'the read keeps where it came from' "$(jq -r '.source' "$T"/state/threads/check/*-pr-svc_1.json)" 'the threads.check.pr command'

echo '--- the forge cannot be read: the last value, labelled, never current'
touch "$DOWN/pr"
sleep 1
p=$(pulse)
check 'the last value is not live' "$(line "$p" open | jq -r .live)" ''
check 'it is shown apart, with when and where it was read' "$(line "$p" open | jq -c '.last_known')" \
  "[{\"id\":\"svc#1\",\"state\":\"open\",\"at\":$t1,\"source\":\"the threads.check.pr command\"}]"
check 'the journal keeps it out of the current links' "$(jq -c '.threads[] | select(.id == "open") | [(.check.links | length), (.check.last | length)]' "$T/state/threads/threads.json")" '[0,1]'
check 'a failed read keeps the last value and says when it was tried' \
  "$(jq -r '[.r.state, .at, (.tried > .at)] | @tsv' "$T"/state/threads/check/*-pr-svc_1.json)" "open	$t1	true"
check 'the line stays the same from one read to the next' "$(sleep 1; line "$(pulse)" open)" "$(line "$p" open)"
check 'the linked work line names the last value, its time and source' "$(printf '%s\n' "$p" | jq -c 'select(.section == "linked work" and .id == "half-item") | [.next, [.last_known[] | .ref + " " + .state + " " + .source], (.last_known[0].at > 0)]')" \
  '["cannot read https://github.com/o/svc/pull/3: the item stays open until it can be read or you close it",["https://github.com/o/svc/pull/3 merged the threads.check.pr command"],true]'

echo '--- a last value settles nothing'
printf 'svc#1\t{"state":"open"}\nsvc#3\t{"state":"merged"}\nhttps://github.com/o/svc/pull/3\t{"state":"merged"}\nAB-3\t{"state":"Done","resolved":true}\n' >"$STATES"
p=$(pulse)
check 'a thread whose merged PR is only last known stays open' "$(st half)" waiting
check 'linked work too' "$(there half-item)" open
check 'the ticket read now is live, the PR last known' "$(line "$p" "half (AB-3)" | jq -c '[.live, [.last_known[] | .id + " " + .state]]')" '["AB-3 Done",["svc#3 merged"]]'
check 'and says it on every pulse while the forge stays down' "$(printf '%s\n' "$p" | jq -c 'select(.id == "half-item") | .last_known[0].state')" '"merged"'
check 'linked work: still cannot read, nothing last known' "$(printf '%s\n' "$p" | jq -c 'select(.section == "linked work" and .id == "never-item") | .last_known')" '[]'

echo '--- a source that never answered is unreadable, with nothing last known'
check 'a thread: nothing live, nothing last known' "$(line "$p" never | jq -c '[.live, .last_known]')" '["",[]]'
check 'linked work: cannot read, nothing last known' "$(printf '%s\n' "$p0" | jq -c 'select(.section == "linked work" and .id == "never-item") | [.next, .last_known]')" \
  '["cannot read svc#404: the item stays open until it can be read or you close it",[]]'

echo '--- the forge is back: read now, and it settles'
rm -f "$DOWN/pr"
p=$(pulse)
check 'the thread closes' "$(st half)" done
check 'the linked work finishes' "$(there half-item)" gone
check 'the linked work line goes once its refs are read' "$(printf '%s\n' "$p" | jq -c 'select(.id == "half-item" and .group == "you")')" ''
check 'the open PR is live again' "$(line "$p" open | jq -c '[.live, .last_known]')" '["svc#1 open",[]]'
echo '--- an exit 0 with no state is no answer: the value past its ttl is only last known'
J="$T/state/threads/threads.json"
jq --arg p "$T/proj" '.threads += [{id: "junk", project: $p, title: "junk", status: "waiting", waits_on: "person",
  next: "n", open_items: [], pr: "svc#5", ticket: "AB-5", updated: "x", updated_epoch: 1}]' "$J" >"$J.n" && mv "$J.n" "$J"
printf 'svc#5\t{"state":"merged"}\nAB-5\t{"state":"In Review","resolved":false}\n' >>"$STATES"
pulse >/dev/null
sed -i.bak 's/^AB-5	.*/AB-5	{"state":"Done","resolved":true}/' "$STATES"
touch "$DOWN/pr.junk"; sleep 2
p=$(cd "$T/proj" && HI_THREADS_PULSE_TTL=1 bash "$TR" pulse)
check 'the thread stays open' "$(st junk)" waiting
check 'the PR is last known, not live' "$(line "$p" "junk (AB-5)" | jq -c '[.live, [.last_known[] | .id + " " + .state]]')" '["AB-5 Done",["svc#5 merged"]]'
rm -f "$DOWN/pr.junk"


echo '--- GitHub, with no commands: a failed ask keeps the last value'
echo '{}' >"$T/user.json"
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
[ -e "$DOWN/gh" ] && { echo 'HTTP 502' >&2; exit 1; }
printf '{"number":1,"url":"u","state":"OPEN","isDraft":false,"headRefOid":"h","headRefName":"b","baseRefName":"main","isCrossRepository":false,"title":"t"}\n'
EOF
chmod +x "$T/bin/gh"
add gh-item '["https://github.com/o/svc/pull/7"]'
(cd "$T/proj" && PATH="$T/bin:$PATH" bash "$TR" check --ttl 0 >/dev/null)
g1=$(jq -r '.at' "$T"/state/threads/check/*-pr-https___github.com_o_svc_pull_7.json)
touch "$DOWN/gh"; sleep 1
p=$(cd "$T/proj" && PATH="$T/bin:$PATH" HI_THREADS_PULSE_TTL=0 bash "$TR" pulse)
check 'the last value from github.com, with when it was read' \
  "$(printf '%s\n' "$p" | jq -c 'select(.id == "gh-item") | .last_known')" \
  "[{\"ref\":\"https://github.com/o/svc/pull/7\",\"state\":\"open\",\"at\":$g1,\"source\":\"github.com\"}]"

exit "$fail"
