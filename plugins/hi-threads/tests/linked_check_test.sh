#!/usr/bin/env bash
# The live check over the register's linked work (threads-read.sh, th_check): a small item with refs
# and no worker's key finishes, with a report, once every ref is merged, closed or resolved; one open
# or unreadable ref leaves it as it is, and an unreadable one is said once in the pulse. With no
# threads.check.* commands, GitHub is asked through forge.sh and gh. All of it with no journal.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TR="$HERE/../lib/threads-read.sh"; TH="$HERE/../lib/threads.sh"; REG="$HERE/../lib/register.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" ASKED="$T/asked" STATES="$T/states"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

mkdir -p "$T/proj" "$T/bin"; git -C "$T/proj" init -q
cat >"$T/fake.sh" <<'EOF'
#!/bin/sh
echo "$1 in $(pwd -P)" >>"$ASKED"
grep "^$1	" "$STATES" | cut -f2 | grep .
EOF
commands() {
  jq -n --arg f "$T/fake.sh" '{threads: {check: {pr: "sh \($f | @sh) {{PR}}", ticket: "sh \($f | @sh) {{KEY}}"}}}' >"$T/user.json"
}
add() { bash "$REG" add "$1" "$(jq -nc --argjson r "$2" --arg t "title of $1" '{kind: "small-item", parent: "inbox", title: $t, refs: $r}')"; }
there() { bash "$REG" get "$1" >/dev/null && echo open || echo gone; }
report() { bash "$REG" log read --entry "$1" --kind report | jq -r '[.confirmed_by, .result] | join(": ")'; }
run() { (cd "$T/proj" && PATH="$T/bin:$PATH" bash "$TR" "$@"); }

echo '--- no register: nothing is made'
commands; : >"$STATES"
run check --ttl 0
check 'no state dir appears' "$([ -e "$T/state" ] && echo made || echo none)" none

echo '--- the configured commands decide'
cat >"$STATES" <<'EOF'
https://github.com/o/svc/pull/5	{"state":"MERGED"}
https://github.com/o/svc/pull/6	{"state":"closed"}
https://github.com/o/svc/pull/7	{"state":"open"}
AB-1	{"state":"Done","resolved":true}
AB-2	{"state":"In Review","resolved":false}
AB-3	{"state":"Merged","resolved":false}
my-repo-12	{"state":"CLOSED","resolved":true}
o/svc#8	{"state":"CLOSED","resolved":true}
o/svc#9	{"state":"MERGED","resolved":false}
o/svc#10	{"state":"CLOSED","resolved":true}
EOF
add landed '["https://github.com/o/svc/pull/5/files","AB-1"]'
add prs '["https://github.com/o/svc/pull/5","https://github.com/o/svc/pull/6"]'
add issue '["https://github.com/o/svc/issues/8#issuecomment-1","https://jira.example.com/browse/AB-1","my-repo-12"]'
add short-pr '["o/svc#9"]'
add half '["https://github.com/o/svc/pull/5","AB-2"]'
add halfpr '["https://github.com/o/svc/pull/7"]'
add status-named-merged '["AB-3"]'
add unread '["https://github.com/o/svc/pull/5","AB-404"]'
add other-host '["https://git.example.com/o/svc/issues/8"]'
add bare '["#8"]'
bash "$REG" add AB-1 '{"kind":"small-item","parent":"inbox","key":"AB-1","refs":["AB-1"]}'
bash "$REG" add no-refs '{"kind":"small-item","parent":"inbox","title":"by hand"}'
before=$(bash "$REG" get unread)
out=$(run check --ttl 0)
check 'prints what it finished' "$(printf '%s\n' "$out" | sort | tr '\n' ' ')" 'issue landed prs short-pr '
check 'landed: finished' "$(there landed)" gone
check 'landed: one report, confirmed' "$(report landed)" 'forge: https://github.com/o/svc/pull/5 MERGED, AB-1 Done'
check 'landed: its decision carries the entry' "$(bash "$REG" log read --entry landed --kind decision | jq -r '[.state, .facts.title] | join(" ")')" 'done title of landed'
check 'prs: merged and closed both settle' "$(there prs)" gone
check 'issue: an issue url, a browse url and a dashed key are read whole' "$(report issue)" 'tracker: https://github.com/o/svc/issues/8 CLOSED, AB-1 Done, my-repo-12 CLOSED'
check 'short-pr: a merged PR named owner/repo#n' "$(there short-pr)|$(report short-pr)" 'gone|forge: o/svc#9 MERGED'
check 'one open ticket keeps it' "$(there half)|$(report half)" 'open|'
check 'one open PR keeps it' "$(there halfpr)" open
check 'a tracker status called Merged is not resolved' "$(there status-named-merged)" open
check 'an unreadable ref changes nothing' "$(bash "$REG" get unread)|$(report unread)" "$before|"
check 'an issue on another host is not asked as owner/repo#n' "$(there other-host)" open
check 'a bare number stays' "$(there bare)" open
check 'a worker ticket is left to crew.sh close' "$(there AB-1)" open
check 'an item with no refs stays' "$(there no-refs)" open

echo '--- the ttl'
n=$(wc -l <"$ASKED"); run check >/dev/null
check 'a fresh answer is reused; only the unread one is asked again' "$(( $(wc -l <"$ASKED") - n ))" 1

echo '--- the pulse says it'
add later '["o/svc#10"]'
p=$(HI_THREADS_PULSE_TTL=0 run pulse)
line() { printf '%s\n' "$p" | jq -r --arg t "title of $1" 'select(.title == $t) | [.section, .group, .next] | join("|")'; }
check 'a finished item is a done line, with its goal' "$(line later)|$(printf '%s\n' "$p" | jq -r 'select(.group == "done") | .goal')" 'linked work|done|closed by the live check: o/svc#10 CLOSED|inbox'
check 'an unreadable ref is said' "$(line unread)" 'linked work|you|cannot read AB-404: the item stays open until it can be read or you close it'
check 'a ref no command takes too' "$(line bare)" 'linked work|you|cannot read #8: the item stays open until it can be read or you close it'
check 'an open item says nothing' "$(line half)" ''
p2=$(HI_THREADS_PULSE_TTL=0 run pulse)
check 'said again on every pulse, the same line, while it stays unread' \
  "$(printf '%s\n' "$p2" | jq -c 'select(.id == "unread")')" "$(printf '%s\n' "$p" | jq -c 'select(.id == "unread")')"
check 'the finished one is not said again' "$(printf '%s\n' "$p2" | grep -c '"title of later"')" 0

echo '--- the project is where the item came from; a directory that is gone, the one at hand'
mkdir -p "$T/elsewhere"
bash "$REG" add from '{"kind":"small-item","parent":"inbox","refs":["XY-1"],"cwd":"'"$T/elsewhere"'"}'
bash "$REG" add from-gone '{"kind":"small-item","parent":"inbox","refs":["XY-2"],"cwd":"'"$T/removed"'"}'
run check --ttl 0 >/dev/null
check 'asked there' "$(grep -c "^XY-1 in $T/elsewhere\$" "$ASKED")" 1
check 'asked here' "$(grep -c "^XY-2 in $T/proj\$" "$ASKED")" 1

echo '--- the job after a turn and the sweep run it too'
mkdir -p "$T/state/threads"; echo '{"threads":[]}' >"$T/state/threads/threads.json"
add swept '["AB-1"]'
(cd "$T/proj" && bash "$TH" sweep >/dev/null)
check 'the sweep finishes it' "$(there swept)" gone

echo '--- no commands configured: GitHub through forge.sh and gh'
rm -rf "$T/state"; echo '{}' >"$T/user.json"
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
echo "$*" >>"$ASKED.gh"
pr() { printf '{"number":1,"url":"u","state":"%s","isDraft":false,"headRefOid":"h","headRefName":"b","baseRefName":"main","isCrossRepository":false,"title":"t"}\n' "$1"; }
case "$*" in
  *'pr view https://github.com/o/svc/pull/5 '*) pr MERGED ;;
  *'pr view https://github.com/o/svc/pull/7 '*) pr OPEN ;;
  *'pr view https://github.com/o/svc/pull/404 '*) echo 'GraphQL: Could not resolve to a PullRequest with the number of 404.' >&2; exit 1 ;;
  *repos/o/svc/issues/8*) echo '{"state":"closed"}' ;;
  *repos/o/svc/issues/9*) echo '{"state":"closed","pull_request":{"merged_at":"2026-01-01T00:00:00Z"}}' ;;
  *repos/o/svc/issues/11*) echo '{"state":"open"}' ;;
  *) echo 'HTTP 404' >&2; exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh"
add g-landed '["https://github.com/o/svc/pull/5","https://github.com/o/svc/issues/8"]'
add g-open '["https://github.com/o/svc/pull/7"]'
add g-open-issue '["https://github.com/o/svc/issues/11"]'
add g-none '["https://github.com/o/svc/pull/404"]'
add g-unknown '["https://git.example.com/o/svc/pulls/5"]'
add g-gone-issue '["https://github.com/o/svc/issues/404"]'
add g-short '["o/svc#9"]'
add g-key '["AB-1"]'
check 'only what GitHub says is settled' "$(run check --ttl 0)" g-landed
check 'its report' "$(report g-landed)" 'forge: https://github.com/o/svc/pull/5 merged, https://github.com/o/svc/issues/8 closed'
for e in g-open g-open-issue g-none g-unknown g-gone-issue g-short g-key; do check "$e stays" "$(there "$e")" open; done
n=$(wc -l <"$ASKED.gh"); run check >/dev/null
check 'a failed ask waits for the ttl too' "$(( $(wc -l <"$ASKED.gh") - n ))" 0
git -C "$T/proj" remote add origin https://github.com/o/other.git
check 'owner/repo#n is GitHub'"'"'s where the origin is' "$(run check --ttl 0)" g-short

echo '--- a thread too'
jq -n --arg p "$T/proj" '{threads: [{id: "th", project: $p, title: "t", status: "active", waits_on: "agent", next: "", open_items: [], pr: "https://github.com/o/svc/pull/5", ticket: "", updated: "x", updated_epoch: 1}]}' >"$T/state/threads/threads.json"
check 'a thread whose github.com PR merged closes with no commands' "$(run check --ttl 0)" th

exit "$fail"
