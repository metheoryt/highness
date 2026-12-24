#!/usr/bin/env bash
# `inbox done` (_inbox.sh; lib/done.jq, highness#583): what was decided without the person, what left its ticket first,
# each with its way back, the rest counted by goal, a merge no one wrote down shown as that.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
fresh
jq -nc '{crew: {inbox: true, pr_state: "echo {}"}, authority: [{id: "merge", can: "merge it", degree: "veto"}, {id: "public", can: "merge in public", degree: "veto"}, {id: "deploy", can: "deploy", degree: "veto"}]}' >"$HIGHNESS_CONFIG"
done_() { box done --root "$T/root" "$@"; }
pr() { echo "https://github.com/o/r/pull/$1"; }
log() { bash "$HERE/../lib/register.sh" log append "$1"; }
work() { ticket "K-$1" "$T/root" ctx_a; bash "$C" record "K-$1" "$(jq -nc --arg p "$(pr "$1")" --arg m "$2" --arg g "$3" '{pr: $p, parent: $g} + (if $m != "" then {merges: $m} else {} end)')"; }
merged() { log "$(jq -nc --arg k "K-$1" --arg p "$(pr "$1")" '{kind: "report", crew: "watch", entry: $k, did: "the PR was merged", result: "PR merged: \($p)", confirmed_by: "forge"}')"; }
did() { jq -nc --arg o "authority: $2" --arg w "$3" --arg d "$4" --arg k "$1" '{what: "\($o) of \($k)", where: $w, on: $o, departs: $d, back: "undo \($k)"}' >"$T/did.json"; box did "K-$1" "$T/did.json"; }
line() { printf '%s\n' "$1" | grep -n -F -- "$2" | sed -n 1p | cut -d: -f1; }

check 'nothing yet' "$(done_)" 'nothing was decided or changed without you'
bash "$HERE/../lib/register.sh" add parser '{"kind":"goal","parent":"person","title":"Parser","due":"1w","done_criterion":"it parses"}' >/dev/null
for n in 2 3 4 5 6 7; do case $n in 4) m=person ;; 5) m='' ;; *) m=agent ;; esac; work "$n" "$m" "$([ "$n" = 7 ] && echo parser || echo inbox)"; done
did 2 merge "$(pr 2)" '' >/dev/null; did 3 merge "$(pr 3)" 'one switch, not one a kind' >/dev/null; did 7 public "$(pr 7)" '' >/dev/null; d=$(did 3 deploy 'app on this box' '')
for n in 2 3 4 5 6 7; do merged "$n"; done; merged 6
out=$(done_)
has 'counted by kind' "$out" 'decided without you 4 (merge 2, deploy 1, public 1)'
has 'a departure: said, with why' "$out" 'departs: one switch, not one a kind'; has 'with its way back' "$out" 'way back: undo 3'
check 'departures come first' "$([ "$(line "$out" 'left the ticket or the plan')" -lt "$(line "$out" 'changed outside a pull request')" ] && echo yes)" yes
has 'a change outside a pull request' "$out" "$d  K-3  authority: deploy of 3"
hasnt 'a merge that left nothing is only counted' "$out" 'authority: merge of 2'
has 'a merge no one wrote down is shown as that, once' "$out" "inbox: 5, NOTHING WRITTEN DOWN on 1: $(pr 6), 1 on a person's word, 1 by workers started before"
has 'by goal' "$out" 'parser: 1'
hasnt 'few enough to follow: no sign' "$out" 'MORE THAN ONE CAN FOLLOW'
all=$(done_ --all); has '--all: each merge with its way back' "$all" 'way back: undo 2'; has 'one in a public repo too' "$all" 'authority: public of 7'
box undone "$d" 'they asked' >/dev/null; out=$(done_); has 'taken back: counted' "$out" 'taken back 1'; has 'and said on its line' "$out" 'they asked'
check 'another place of work shows none of it' "$(done_ --root "$T/other")" 'nothing was decided or changed without you'

echo '--- more than one can follow'
for n in 1 2 3 4 5 6 7 8 9 10; do did 6 deploy "box $n" "$([ "$n" = 1 ] && echo 'an old departure')" >/dev/null; done
out=$(done_); has 'a sign, and the way to stop it' "$out" 'MORE THAN ONE CAN FOLLOW: 12 changes, 2 of them left the ticket or the plan. To have agents ask first'
check 'not a longer list' "$(printf '%s\n' "$out" | grep -c '^    way back: ')" 10; has 'the departures stay in it' "$out" 'an old departure'; has 'how many more' "$out" 'and 2 more: --all'
check '--all shows them' "$(done_ --all | grep -c 'way back: undo 6')" 10

echo '--- a week unless told otherwise; what was asked, by kind'
log '{"kind":"report","crew":"did","entry":"K-2","id":"d-old","did":"long ago","where":"x","on":"authority: merge","rung":"merge","departs":"much","back":"y","at":"2020-01-01T00:00:00Z"}'
hasnt 'older than a week: not shown' "$(done_)" 'long ago'; has 'asked for: shown' "$(done_ --since 2020-01-01 --all)" 'long ago'
bash "$C" record K-1 '{"asks":"file"}'; jq '.points[0].rung = "store"' "$T/q.json" >"$T/q2.json"; bash "$C" ask K-1 "$T/q2.json" >/dev/null 2>&1
box answer "$(id_of question)" "$T/reply" >/dev/null; has 'an answer under its kind' "$(done_)" 'asked 1 (store 1)'
exit "$fail"
