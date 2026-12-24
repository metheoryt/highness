#!/usr/bin/env bash
# `authority offer` (_inbox.sh; lib/offer.jq, highness#583): at most one kind of decision is offered to move, on what
# the person's yes changed and what was taken back, and only their yes moves it.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
LIST='[{"id":"deploy","can":"deploy","degree":"veto"},{"id":"store","can":"the store","degree":"pick"},{"id":"logs","can":"the logs","degree":"pick"},{"id":"money","can":"money","degree":"pick","held":"a budget is a person'"'"'s"},{"id":"list","can":"this list","degree":"person"}]'
start() { fresh; jq -nc --argjson l "$LIST" '{crew: {inbox: true, pr_state: "echo {}"}, authority: $l}' >"$HIGHNESS_CONFIG"; mkdir -p "$T/state/crew/answers"; }
at() { jq -nr --argjson d "$1" --argjson m "${2:-0}" 'now - $d * 86400 + $m * 60 | floor | todate'; }
log() { bash "$HERE/../lib/register.sh" log append "$1" >/dev/null; }
# ans <rung> <n> <days ago> <minutes waited> [<picked>] [<key>]: the person's answer q-<rung>-<n>, A recommended.
ans() { jq -nc --arg k "${6:-K-1}" --arg r "$1" --arg q "q-$1-$2" --arg a "$(at "$3")" --arg b "$(at "$3" "$4")" --arg p "${5:-A}" '{key: $k, ask: $q, action: null, at: $b, status: "delivered",
  choices: [{rung: $r, took: "option", picked: $p, recommended: "A", asked_at: $a, at: $b, question: "?", ask: $q}]}' >>"$T/state/crew/answers/${6:-K-1}.jsonl"; }
# done_on <id> <on> <days ago> [<rung>] [<key>]
done_on() { log "$(jq -nc --arg i "$1" --arg o "$2" --arg a "$(at "$3")" --arg g "${4:-}" --arg r "$T/root" --arg k "${5:-K-1}" '{kind: "report", crew: "did", entry: $k, id: $i, did: "change \($i)", where: "x", on: $o, back: "y", root: $r, at: $a} + (if $g != "" then {rung: $g} else {} end)')"; }
undo() { log "$(jq -nc --arg i "$1" --arg a "$(at "$2")" '{kind: "report", crew: "undone", entry: "K-1", change: $i, did: "it broke", at: $a}')"; }
offer() { bash "$C" authority offer --root "$T/root" "$@" 2>&1; }
# earned <rung> [<minutes waited>]: five answers and three changes on them, all old enough
earned() { local n; for n in 1 2 3 4 5; do ans "$1" "$n" $((40 - n)) "${2:-300}"; done; for n in 1 2 3; do done_on "d-$1-$n" "q-$1-$n" $((38 - n)); done; }

echo '--- to the agent'
start; check 'no record: nothing' "$(offer)" ''
for n in 1 2 3 4 5 6 7 8 9; do ans store "$n" $((45 - n)) 300; done; check 'agreement alone: nothing' "$(offer)" ''
start; earned store; out=$(offer)
has 'a kind that only waited, and whose changes stood: offered' "$out" 'let agents do it and tell you after: the store?'
has 'on what' "$out" 'asked 5 times, and the work waited 5 hours'; has 'what stood' "$out" '3 things done on those answers have stood three weeks'
check 'the pulse shows it, once' "$(offer --section | jq -r '"\(.section) \(.group)"')" 'authority later'
has 'through its sections' "$(cd "$T/root" && bash "$C" sections 2>/dev/null)" 'let agents do it and tell you after: the store?'
earned logs 3000; out=$(offer); has 'two earn it: the one that waited longer' "$out" 'the logs?'; hasnt 'one at a time' "$out" 'the store'
start; earned store; ans store 6 5 300 B; check 'an answer that changed it: nothing' "$(offer)" ''
start; earned store; undo d-store-2 3; check 'a change taken back: nothing' "$(offer)" ''
start; earned store 5; check 'it delays nobody: nothing' "$(offer)" ''
start; earned money; check 'held on purpose: never' "$(offer)" ''
start; for n in 1 2 3 4 5; do ans store "$n" 10 300; done; for n in 1 2 3; do done_on "d-$n" "q-store-$n" 9; done; check 'not yet three weeks: nothing' "$(offer)" ''
start; earned store; bash "$C" record K-1 '{"model":"old"}'; ticket K-2 "$T/root" ctx_a; bash "$C" record K-2 '{"model":"new"}'; ans store 9 2 300 A K-2; check 'another model since: the record starts again' "$(offer)" ''
start; earned store; ans store 7 70 300 B; has 'one that changed it more than eight weeks ago does not bar it for good' "$(offer)" 'the store?'
start; earned store; for n in 1 2; do log "$(jq -nc --arg a "$(at 30)" '{kind: "report", crew: "watch", entry: "K-1", did: "the PR was merged", result: "PR merged: https://forge/1", at: $a}')"; done
check 'a merged ticket counts once, its lines not beside it: nothing' "$(offer)" ''
start; for n in 1 2 3; do ticket "K-1$n" "$T/root" ctx_a; ans store "$n" 40 300 A "K-1$n"; ans store "9$n" 39 300 A "K-1$n"
  log "$(jq -nc --arg k "K-1$n" --arg a "$(at 30)" '{kind: "report", crew: "watch", entry: $k, did: "the PR was merged", result: "PR merged: https://forge/\($k)", at: $a}')"; done
has 'a merged pull request is what came of an answer too' "$(offer)" 'the store?'
mkdir -p "$T/state/crew/inbox/K-1"; jq -nc --arg a "$(at 3)" '{id: "q-1", kind: "question", ticket: "K-1", points: [{question: "?", rung: "store"}], closed: {at: $a, how: "in chat", settled: true}}' >"$T/state/crew/inbox/K-1/q-1.json"
check 'one answered in chat, its words not known: nothing' "$(offer)" ''

echo '--- back to asking'
start; done_on d-9 'authority: deploy' 5 deploy; bash "$C" inbox undone d-9 'never ran' --not-done; check 'written down and never done is no miss' "$(offer)" ''
start; done_on d-9 'authority: deploy' 5 deploy; undo d-9 2; ticket K-2 "$T/root" ctx_a; bash "$C" record K-2 '{"model":"small"}'; done_on d-10 'authority: deploy' 1 deploy K-2; has 'a miss counts whatever model worked since' "$(offer)" 'deploy?'
start; done_on d-1 'authority: deploy' 5 deploy K-2; check 'nothing taken back: nothing' "$(offer)" ''
undo d-1 2; earned store; out=$(offer); has 'one taken back: offered, before any freeing' "$out" 'ask you first again about: deploy?'; has 'and which' "$out" 'change d-1'

echo '--- the word'
has 'not what is offered: refused' "$(offer yes store)" 'deploy is'
has "from a worker's workspace: refused" "$(cd "$T/ws" && offer yes deploy)" "a worker's"
has 'yes: what to change' "$(offer yes deploy)" 'set "degree": "pick" on "deploy"'
check 'and nothing moved by itself' "$(jq -c .authority "$HIGHNESS_CONFIG")" "$LIST"
has 'the next one after it' "$(offer)" 'the store?'
has 'no: it stays' "$(offer no store)" 'stays as it is'; check 'and is not asked again' "$(offer)" ''
bash "$C" authority ask-all --root "$T/root" on >/dev/null; start; earned store; bash "$C" authority ask-all --root "$T/root" on >/dev/null
check 'while everything is asked: no offer' "$(offer)" ''; bash "$C" authority ask-all --root "$T/root" off >/dev/null
check 'another place of work: none of it' "$(bash "$C" authority offer --root "$T/other")" ''
jq '.crew.inbox = false' "$HIGHNESS_CONFIG" >"$T/c.json"; cp "$T/c.json" "$HIGHNESS_CONFIG"; check 'the inbox off: nothing' "$(offer)" ''

echo "--- a list others share, or a repo's own"
start; mkdir -p "$T/root/.claude"; : >"$T/root/repos.txt"; jq -nc --argjson l "$LIST" '{authority: $l}' >"$T/root/.claude/highness.json"
jq -nc --arg u "$T/root" '{umbrellas: [$u], crew: {inbox: true, pr_state: "echo {}"}}' >"$HIGHNESS_CONFIG"; earned store
has 'a shared list: proposed there, not changed on one word' "$(offer yes store)" 'It holds for everyone who works there, so propose the change'
start; earned store; mkdir -p "$T/root/sub"; has 'from inside the place of work: its list' "$(bash "$C" authority offer --root "$T/root/sub" 2>&1)" 'the store?'
start; jq -nc '{authority: [{id: "tables", can: "the tables", degree: "pick"}]}' >"$T/root/.claude/highness.json"; earned tables
check "a kind the repo's own file holds back: nothing" "$(offer)" ''; rm -rf "$T/root/.claude" "$T/root/sub" "$T/root/repos.txt"

echo '--- the shipped list'
start; echo '{"crew":{"inbox":true}}' >"$HIGHNESS_CONFIG"; earned file-ticket; has 'the command names its place of work' "$(offer)" "offer --root '$T/root' yes|no file-ticket"
has 'no list of their own: the whole list goes there first' "$(offer yes file-ticket)" 'put the whole list there first'
echo '{}' >"$HIGHNESS_CONFIG"
has 'what judges the work: done, then said' "$(bash "$C" spec --key K-1 --title T --root "$T/root" --repo "path:$T/ws" --no-profile 2>/dev/null | tr '\n' ' ' | tr -s ' ')" 'so a person can reverse it: a change to what judges the work'
exit "$fail"
