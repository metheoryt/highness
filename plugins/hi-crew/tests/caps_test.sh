#!/usr/bin/env bash
# The cap on what waits (_caps.sh): at five questions and prepared steps no new ticket starts, and at four it does by
# itself; what runs goes on.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_caps.sh"

busy; for k in A-1 A-2 A-3; do ask $k; done; ask A-4 talk
worker A-5; git -C "$T/ws/A-5" init -q; git -C "$T/ws/A-5" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one; a=$(bash "$C" action A-5 "$T/step.sh" "$T/it.json"); ready N-1
hasnt 'a step no yes was asked for yet does not count' "$(dry)" 'no new ticket'
bash "$C" ask A-5 --action "$a" >/dev/null 2>&1; auto
check 'five questions and steps, in either folder: a labelled ticket does not start' "$(new)" ''
check 'its one try is kept' "$([ -e "$S/autostart/tried/N-1" ] && echo spent)" ''
has 'the listing says so, by which cap, and what frees it' "$(box | sed -n 1p)" "5 or more questions and prepared steps wait for your decision in root: no new ticket starts there by itself until fewer than 5 do"
has 'so does the dry run' "$(dry)" "$(box | sed -n 1p)"
hasnt 'which starts nothing' "$(dry)" 'would-start'
has 'and the pulse' "$(bash "$C" held)" 'autostart skips N-1: 5 or more'
check 'no item and no mail for it' "$(stands)$(jq -r .body "$T/sent" | grep -c 'N-1\|no new ticket')" 0
auto; check 'said once in the log' "$(grep -c 'N-1' "$S/autostart/log")" 1
worker L-1; lost L-1; lk; lk; check 'a lost worker is resumed at the cap' "$(worked L-1)" 1
: >"$T/sent"; bash "$C" inbox answer "$(first question)" "$T/reply" >/dev/null 2>&1
has 'an answer goes at the cap, to the worker' "$(jq -r .to "$T/sent")" 'dispatch:ctx_A'
check 'four left: nothing is said to be held, before any look' "$(bash "$C" held)$(box | grep -c 'no new ticket')" 0
look; check 'and the ticket starts by itself at the next look' "$(new)" 'N-1 '

[ "$fail" = 0 ] && echo 'caps: all passed'
exit $fail
