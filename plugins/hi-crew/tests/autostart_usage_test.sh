#!/usr/bin/env bash
# crew.sh autostart and usage (_autostart.sh): the usage check, a held autostart, the account
# whose budget counts, usage-save, and the watch running autostart.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

# --- usage: lib/budget.sh decides (its own rules are budget_test.sh)
now=$(date +%s)
usage() { jq -n --argjson now "$now" --argjson p5 "$1" --argjson p7 "$2" --argjson upd "${3:-$now}" \
  '{five_hour: {used_percentage: $p5, resets_at: ($now + 3600)}, seven_day: {used_percentage: $p7, resets_at: ($now + 86400)}, updated_at: $upd}' \
  >"$T/acct/highness-usage.json"; }
unknown_holds() { jq '.crew.budget = {on_unknown: "hold"}' "$HIGHNESS_CONFIG" >"$T/c" && mv "$T/c" "$HIGHNESS_CONFIG"; }
reset; cfg '{}'; usage 40 60
check 'usage: both windows read from the cache' "$(bash "$C" usage "$T/acct" | tr '\t\n' ': ')" 'five_hour:40 seven_day:60 '
reset; cfg '{}'; live 20 20
bash "$C" autostart >/dev/null
check 'usage under the line: starts' "$(starts)" 2
reset; cfg '{}'; live 20 90
out=$(bash "$C" autostart)
has 'usage over: one skip line naming the window' "$out" '7d 90% (agents up to 87%, resets in '
has 'usage over: marks the window' "$out" ') over on '
has 'usage over: says it holds' "$out" 'hold; nothing started'
check 'usage over: nothing starts' "$(starts)" 0
reset; cfg '{}'; live 20 90; jq '.crew.budget = {seven_day_reserve: 5}' "$HIGHNESS_CONFIG" >"$T/c" && mv "$T/c" "$HIGHNESS_CONFIG"
bash "$C" autostart >/dev/null
check 'usage: the reserve is configurable' "$(starts)" 2
reset; cfg '{}'
mkdir -p "$T/state/unknown"; U="$T/state/unknown/$(printf '%s' "$T/acct" | cksum | cut -d' ' -f1)"; echo /gone >"$U"
HI_BUDGET_RESPONSE=fail bash "$C" autostart --dry-run >/dev/null 2>&1
check 'usage unknown: a dry run takes no place' "$(starts) $(cat "$U")" '0 /gone'
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'usage unknown, none at work: one starts, not two' "$(starts)" 1
check '...and the place an ended worker held is kept for it' "$(cat "$U")" ''
out=$(HI_BUDGET_RESPONSE=fail bash "$C" autostart)
check 'usage unknown, one at work: no other starts' "$(starts)" 1
has '...and it says why' "$out" 'hold, one worker goes on; nothing started'
touch -t 200001010000 "$U"
HI_BUDGET_RESPONSE=fail bash "$C" autostart --dry-run >/dev/null 2>&1
CANDS=/dev/null HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'usage unknown, no ticket to start: the place is left to who needs it' "$(find "$U" -mmin +30)" "$U"
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'usage unknown, the busy one silent for half an hour (it waits for a person): another starts' "$(starts)" 2
reset; cfg '{}'; unknown_holds
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'usage unknown with on_unknown hold: holds' "$(starts)" 0
reset; cfg '{}'; usage 10 10
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'usage: the endpoint down, a fresh cache decides' "$(starts)" 2
reset; cfg '{}'; usage 10 10 $((now - 7200))
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'usage: a stale cache is unknown' "$(starts)" 1
reset; cfg '{}'; jq '.crew.budget = {on_unknown: "go"}' "$HIGHNESS_CONFIG" >"$T/c" && mv "$T/c" "$HIGHNESS_CONFIG"
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'usage unknown with on_unknown go: starts' "$(starts)" 2
reset; cfg '{}'
jq -n --argjson now "$now" '{five_hour: {used_percentage: 99, resets_at: ($now - 10)}, updated_at: $now}' >"$T/acct/highness-usage.json"
check 'usage: a window already reset is unknown' "$(bash "$C" usage "$T/acct")" ''
live 20 20

# --- a held autostart: kept with its first time, shown after an hour, cleared by a pass that goes
reset; cfg '{}'; unknown_holds
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'hold: the marker keeps the reason' "$(cut -f2 "$S/autostart/held")" "usage unknown on $T/acct (usage endpoint: fail; no probe ran); hold; nothing started"
since=$(cut -f1 "$S/autostart/held")
check 'hold: under an hour, the pulse line is quiet' "$(bash "$C" held)" ''
HI_NOW=$((since + 7300)) HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null
check 'hold: a later pass keeps the first time' "$(cut -f1 "$S/autostart/held")" "$since"
check 'hold: over an hour, the pulse line' "$(HI_NOW=$((since + 7300)) bash "$C" held)" \
  "autostart held 2 h: usage unknown on $T/acct (usage endpoint: fail; no probe ran); hold; nothing started"
rm -f "$S/handles/run_aaa111"
bash "$C" autostart >/dev/null
has 'hold: no coordinator is a hold too' "$(cut -f2 "$S/autostart/held")" 'no coordinator to start under'
echo term_1 >"$S/handles/run_aaa111"
HI_BUDGET_RESPONSE=fail bash "$C" autostart --dry-run >/dev/null 2>&1
has 'hold: a dry run writes nothing' "$(cut -f2 "$S/autostart/held")" 'no coordinator to start under'
bash "$C" autostart >/dev/null
check 'hold: a pass that starts clears it' "$(ls "$S/autostart/held" 2>/dev/null; bash "$C" held)" ''
HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null; cfg '{"enabled": false}'
bash "$C" autostart >/dev/null
check 'hold: autostart turned off clears it' "$(ls "$S/autostart/held" 2>/dev/null)" ''

# --- the account: Orca's active one, else the profile Orca launches on (selected-host), else
# crew.budget.config_dir, else the freshest usage cache among the profile homes
P="$T/profiles"; mkdir -p "$P/p-one/home" "$P/p-two/home" "$T/own"
acct() { (unset HI_ACCOUNT; CLAUDE_CONFIG_DIR="$T/own" bash "$C" account); }
export FAKE_ACCOUNTS="$T/accounts.json"
jq -n --arg h "$P/p-two/home" '{ok: true, result: {activeAccountId: "p-two", accounts: [{id: "p-one", home: "/nowhere"}, {id: "p-two", home: $h}]}}' >"$FAKE_ACCOUNTS"
check 'account: Orca'"'"'s active account (the flat result Orca prints)' "$(acct)" "$P/p-two/home"
jq '{ok, result: {claude: .result}}' "$FAKE_ACCOUNTS" >"$T/c" && mv "$T/c" "$FAKE_ACCOUNTS"
check 'account: an active account nested under result.claude' "$(acct)" "$P/p-two/home"
echo '{"ok":true,"result":{"activeAccountId":null,"accounts":[]}}' >"$FAKE_ACCOUNTS"
printf '%s' "$P/p-one/home" >"$P/selected-host"
check 'account: empty list, selected-host names a home (no newline)' "$(acct)" "$P/p-one/home"
echo p-two >"$P/selected-host"
check 'account: empty list, selected-host names an id' "$(acct)" "$P/p-two/home"
reset; cfg '{}'
jq -n --argjson now "$now" '{five_hour: {used_percentage: 5, resets_at: ($now + 3600)}, seven_day: {used_percentage: 5, resets_at: ($now + 86400)}, updated_at: $now}' >"$P/p-two/home/highness-usage.json"
cp "$T/acct/settings.json" "$P/p-two/home/settings.json"
(unset HI_ACCOUNT; CLAUDE_CONFIG_DIR="$T/own" HI_BUDGET_RESPONSE=fail bash "$C" autostart >/dev/null)
check 'account: autostart reads the budget of the selected profile and starts' "$(starts)" 2
echo /nowhere >"$P/selected-host"
jq --arg d "$T/own" '.crew.budget.config_dir = $d' "$HIGHNESS_CONFIG" >"$T/c" && mv "$T/c" "$HIGHNESS_CONFIG"
check 'account: selected-host names no dir; crew.budget.config_dir' "$(acct)" "$T/own"
cfg '{}'
jq -n --argjson t "$((now - 60))" '{updated_at: $t}' >"$P/p-one/home/highness-usage.json"
check 'account: then the freshest usage cache' "$(acct)" "$P/p-two/home"
jq -n --argjson t "$((now + 60))" '{updated_at: $t}' >"$P/p-one/home/highness-usage.json"
check 'account: the freshest wins' "$(acct)" "$P/p-one/home"
rm -f "$P"/*/home/highness-usage.json "$P/selected-host"
check 'account: nothing known, the config dir' "$(acct)" "$T/own"
unset FAKE_ACCOUNTS

# --- usage-save keeps the statusline's rate_limits
rm -f "$T/acct/highness-usage.json"
echo '{"model":{},"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":1}}}' | CLAUDE_CONFIG_DIR="$T/acct" bash "$C" usage-save
check 'usage-save writes the cache' "$(jq -r '.five_hour.used_percentage, (.updated_at | type)' "$T/acct/highness-usage.json" | tr '\n' ' ')" '12 number '
echo '{"model":{}}' | CLAUDE_CONFIG_DIR="$T/acct" bash "$C" usage-save
check 'usage-save: a session without rate_limits keeps the last figure' "$(jq -r '.five_hour.used_percentage' "$T/acct/highness-usage.json")" 12

# --- the watch runs autostart
reset; cfg '{}'
HI_WATCH_FOREGROUND=1 bash "$C" watch >/dev/null 2>&1
check 'watch: starts labelled tickets' "$(starts)" 2

exit $fail
