#!/usr/bin/env bash
# budget.sh open, close, opened (highness#604): the person's word gives the agents their share until a
# time, always with an end, and the usual share comes back by itself. No network.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
B="$HERE/../lib/budget.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# 2033-05-18 03:33:20 UTC, and a zone two hours ahead of it: 05:33:20 for the person.
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/live.json" HI_NOW=2000000000 TZ=XXX-2
echo '{}' >"$HIGHNESS_CONFIG"; mkdir -p "$T/acct"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

live() { # <5h %> <5h seconds left | null> <7d %> <7d seconds left>
  jq -n --argjson now 2000000000 --argjson p5 "$1" --argjson l5 "$2" --argjson p7 "$3" --argjson l7 "$4" '
    {five_hour: {utilization: $p5, resets_at: (if $l5 == null then null else $now + $l5 | todate end)},
     seven_day: {utilization: $p7, resets_at: ($now + $l7 | todate)}}' >"$T/live.json"
}
lines() { bash "$B" show "$T/acct" | awk -F'\t' '{ printf "%s%d", (NR > 1 ? "/" : ""), $3 }'; }
until_of() { jq -r .until "$T/state/limits-open.json" 2>/dev/null; }
H=3600

live 10 $((5 * H)) 10 $((7 * 24 * H))
check 'the usual share' "$(lines)" 85/85

# --- the line while it is open
bash "$B" open +5h >/dev/null
check 'a 5-hour window that resets by the end is open in full; the week keeps the share of the time after' "$(lines)" 100/85
live 10 $((5 * H)) 10 $((24 * H))
bash "$B" open +12h >/dev/null
check 'the week resets 12 h after the end: 15 of 100 for 12 h of 168' "$(lines)" 100/98
bash "$B" open +2h >/dev/null
check 'the 5-hour window outlives the end by 3 h: it keeps 9' "$(lines | cut -d/ -f1)" 91
live 10 null 10 $((24 * H))
check 'no 5-hour window running: one begun now is counted the same' "$(lines | cut -d/ -f1)" 91
live 95 $((5 * H)) 10 $((24 * H)); bash "$B" open +5h >/dev/null
out=$(bash "$B" check "$T/acct"); rc=$?
check 'over the usual line and open: go' "$rc" 0
has '...and the line says until when' "$out" 'open until 2033-05-18 10:33 on '
live 100 $((5 * H)) 10 $((24 * H))
bash "$B" check "$T/acct" >/dev/null; check 'a spent window holds, open or not' "$?" 1

# --- the week too
live 10 $((5 * H)) 97 $((5 * 24 * H))
bash "$B" open +5h >/dev/null; bash "$B" check "$T/acct" >/dev/null; check 'the week over its line still holds' "$?" 1
bash "$B" open +5h --week >/dev/null; check '--week opens it in full' "$(lines)" 100/100
bash "$B" check "$T/acct" >/dev/null; check '...and agents go on' "$?" 0

# --- it ends by itself, and on their word
check 'past the end the usual share is back, the file still there' "$(HI_NOW=$((HI_NOW + 5 * H)) lines | cut -d/ -f2) $(ls "$T/state")" '89 limits-open.json'
check '...and it says so' "$(HI_NOW=$((HI_NOW + 5 * H)) bash "$B" opened)" 'not open: the usual reserve counts'
bash "$B" close >/dev/null; check 'close: at once' "$(lines)" 85/89
bash "$B" opened >/dev/null; check 'close: not open' "$?" 1
echo 'not json' >"$T/state/limits-open.json"; check 'a file that cannot be read opens nothing' "$(lines)" 85/89
echo '{"week":true}' >"$T/state/limits-open.json"; check 'nor does one with no end' "$(lines)" 85/89
rm "$T/state/limits-open.json"

# --- the end, as the person says it: their own time zone
bash "$B" open 8:00 >/dev/null; check '8:00 is the next one, today' "$(until_of)" $((HI_NOW + 8800))
bash "$B" open 05:00 >/dev/null; check '05:00 has passed: tomorrow' "$(until_of)" $((HI_NOW - 2000 + 86400))
bash "$B" open '2033-05-20 08:00' >/dev/null; check 'a date and a time' "$(until_of)" $((HI_NOW + 8800 + 2 * 86400))
check 'the answer says the end as a date' "$(bash "$B" open 8:00)" \
  'open until 2033-05-18 08:00; a window that resets later keeps your share of the time after that'
# The clocks go forward at 02:00 on 2033-03-13; 8:00 that morning is 12:00 UTC.
TZ=EST5EDT,M3.2.0,M11.1.0 HI_NOW=1994302800 bash "$B" open 8:00 >/dev/null
check 'over a change of the clocks, from that midnight' "$(until_of)" 1994328000
TZ=EST5EDT,M3.2.0,M11.1.0 HI_NOW=1994301000 bash "$B" open 8:00 >/dev/null
check '...and from 23:30 the evening before: the next morning, not the one after' "$(until_of)" 1994328000
# "The week too", said later: the end they gave stays.
bash "$B" open +3h >/dev/null; HI_NOW=$((HI_NOW + 3600)) bash "$B" open --week >/dev/null
check 'the week added an hour later keeps the end' "$(jq -c '[.until, .week]' "$T/state/limits-open.json")" "[$((HI_NOW + 3 * H)),true]"
bash "$B" open +4h >/dev/null
check 'another end, said while open, keeps the week' "$(jq -c '[.until, .week]' "$T/state/limits-open.json")" "[$((HI_NOW + 4 * H)),true]"
HI_NOW=$((HI_NOW + 5 * H)) bash "$B" open +1h >/dev/null
check 'opened anew after the end: the week is not carried over' "$(jq -c .week "$T/state/limits-open.json")" false
bash "$B" close >/dev/null; echo '{"until":1,"week":false}' >"$T/state/limits-open.json"
before=$(cat "$T/state/limits-open.json")
for e in '' eight 25:00 '2033-05-17 08:00' +200h '2033-05-20'; do
  bash "$B" open ${e:+"$e"} >/dev/null 2>&1; check "refused, nothing changed: [$e]" "$? $([ "$(cat "$T/state/limits-open.json")" = "$before" ] && echo same)" '2 same'
done
bash "$B" open --week >/dev/null 2>&1; check 'the week too needs an end as well' "$?" 2

# --- with nothing kept for them, there is nothing to give
echo '{"crew": {"budget": {"five_hour_reserve": 0, "seven_day_reserve": 0}}}' >"$HIGHNESS_CONFIG"
has 'both reserves 0: it says that nothing changes' "$(bash "$B" open 8:00)" 'It changes nothing: both reserves are 0'

exit $fail
