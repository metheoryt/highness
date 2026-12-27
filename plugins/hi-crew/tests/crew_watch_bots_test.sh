#!/usr/bin/env bash
# crew.sh watch (_crew_watch.sh): a review bot's finding is told once, by its id, whatever a later
# look reads (highness#652). The cases run on what the watch compares by (bots_held, changes); the
# last one goes through the watch itself.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_crew_watch.sh"

eval "$(sed -n "/^BOTS_SEEN='/,/;'\$/p; /^bots_held()/,/^}/p; /^changes()/,/^}/p" "$C")"

# The state a look reads: ids <first>..<last> as findings and as bot comments.
state() { # <first> <last> [<more, as jq>]
  jq -nc --argjson a "$1" --argjson z "$2" '[range($a; $z + 1)] as $i
    | {state: "open", ci: "success", head: "h1", people: 0, findings: ($i | length), finding_ids: $i,
       bot_comments: ($i | length), bot_comment_ids: ($i | map("c\(.)"))}'" ${3:-}"
}
# A look every 10 minutes, the bots quiet after Q seconds; what each tells goes to $TOLD.
fresh() { NOTE='{"state":"open","ci":"success","head":"h1","people":0,"v":2,"fp":[],"ip":[]}'; T0=1000 Q=900 FP='[]' TOLD=''; }
look() { # <state>
  local h m
  T0=$((T0 + 600))
  h=$(printf '%s' "$NOTE" | bots_held "$1" "$FP" '[]' "$T0" "$Q") || { no "bots_held failed on $1"; return; }
  m=$(changes "$(printf '%s' "$h" | jq -c .before)" "$(printf '%s' "$h" | jq -c .after)" coordinator)
  TOLD="$TOLD$m"
  NOTE=$(printf '%s' "$h" | jq -c .note)
}
see() { look "$(state "$@")"; }
counts() { look "$(state 1 "$1" '| del(.finding_ids, .bot_comment_ids)')"; }
told() { check "$1" "$TOLD" "${2:+worker	$2 from review bots}"; TOLD=''; }
only='| del(.bot_comments, .bot_comment_ids)'

fresh
for z in 18 0 18 18 18; do see 1 "$z"; done
told 'one low read: nothing is new again'
for z in 0 0 0 0 18 18 18; do see 1 "$z"; done
told 'a low read that lasts: nothing either'

fresh
see 1 18 "$only"; see 1 18 "$only"; see 1 18 "$only"
see 2 19 "$only"
told 'one deleted, one added: held like any other'
see 2 19 "$only"; see 2 19 "$only"
told 'one deleted, one added: one new' '1 new finding(s)'

fresh
see 1 3; see 1 4; see 1 0; see 1 4; see 1 4; see 1 4
told 'a new one beside a low read is told' '1 new finding(s) and 1 new comment(s)'
see 1 4; see 1 4
told 'and once'

fresh
see 1 18; see 1 18; see 1 18
counts 0; see 1 18; see 1 18; see 1 18
told 'a look that brought no list forgets nothing'

# A note an older highness wrote has counts alone.
fresh
counts 18; counts 18; counts 18
see 1 18
told 'an old note: the first look tells nothing'
see 1 0; see 1 18; see 1 18; see 1 18
told 'an old note: a low read before the ids are taken'
check 'an old note: then the ids are kept' "$(printf '%s' "$NOTE" | jq '.finding_ids | length')" 18
see 1 0; see 1 18; see 1 18; see 1 18
told 'an old note: and a low read after'

fresh
counts 4; counts 6
see 1 6
told 'an old note with two held: not on the first look'
see 1 6; see 1 6
told 'an old note with two held: told after the wait' '2 new finding(s) and 2 new comment(s)'

# With no wait at all, the look that takes the ids of an old note may still be the low one.
fresh; Q=0
counts 18; see 1 0; see 1 18; see 1 18
told 'crew.bot_quiet 0: an old note, a low first read'
see 1 19
told 'crew.bot_quiet 0: a new one at once' '1 new finding(s) and 1 new comment(s)'

# Changed patterns recount what is there: taken as sent, and what was sent before stays so.
fresh
see 1 3 "$only"; see 1 3 "$only"; see 1 3 "$only"
FP='["x"]'
see 3 6 "$only"; see 1 6 "$only"; see 1 6 "$only"; see 1 6 "$only"
told 'changed patterns: nothing old is new'

# A state with counts alone goes by the count, as before.
fresh
counts 4; counts 6; counts 6; counts 6
told 'counts alone: two new' '2 new finding(s) and 2 new comment(s)'

# Through the watch: one low read, then one deleted and one added.
bash "$C" watch; bash "$C" events --ack
bash "$C" record W-20 "{\"pr\":\"https://forge/pr/20\",\"run\":\"run_w1\",\"root\":\"$WR\"}"
CLK=$(date +%s)
watch() { state "$@" >"$WR/state-20.json"; CLK=$((CLK + 600)); HI_NOW=$CLK bash "$C" watch; }
watch 1 18; watch 1 0; watch 1 18; watch 1 18; watch 1 18
check 'the watch: one low read tells nothing' "$(bash "$C" events)" ''
watch 2 19 "$only"; watch 2 19 "$only"; watch 2 19 "$only"
check 'the watch: one deleted, one added' "$(bash "$C" events | cut -f5)" '1 new finding(s) from review bots'
check 'crew.sh pr leaves the ids out' "$(bash "$C" pr W-20 | jq -c '[has("findings"), has("finding_ids"), has("bot_comment_ids")]')" '[true,false,false]'

exit $fail
