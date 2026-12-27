#!/usr/bin/env bash
# An unknown figure stops nothing by itself (highness#604): the first worker to ask goes on, the others wait.
# hold.sh and budget.sh accounts, with no network: HI_BUDGET_RESPONSE stands in.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
H="$HERE/../lib/hold.sh"; B="$HERE/../lib/budget.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HIGHNESS_CONFIG="$T/user.json" HIGHNESS_STATE="$T/state" HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE=fail TZ=UTC
export HI_NOW=2000000000 HI_WT_SH="$T/wt.sh" HI_ORCA="$T/orca" ORCA_CLI_COMMAND="$T/orca" HOME="$T/home"
A="$T/acct"; mkdir -p "$A" "$T/w1" "$T/w2" "$HOME/.claude"
echo '{}' >"$HIGHNESS_CONFIG"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/wt.log"\nexit "${WT_RC:-0}"\n' "$T" >"$T/wt.sh"
printf '#!/bin/sh\n[ "$1 $2" = "account list" ] && cat "%s/accounts.json"\n' "$T" >"$T/orca"; chmod +x "$T/orca"
call() { # <workspace> [<job>]: that worker's next tool call: goes or stops
  printf '{"session_id":"s-%s","cwd":"%s"}' "$1" "$T/$1" | HI_JOB=${2:-} CLAUDE_CONFIG_DIR=$A CLAUDE_PROJECT_DIR=$T/$1 bash "$H" hook --worker \
    | jq -r '"stops"' | grep . || echo goes
}
held() { bash "$H" held | cut -f1 | sed 's|.*/||' | sort | paste -sd' ' -; }
slot() { ls "$T/state/unknown"/*; }
set_unknown() { jq -n --arg v "$1" '{crew: {budget: {on_unknown: $v}}}' >"$HIGHNESS_CONFIG"; }
figures() { # <config dir> <5h %> <5h seconds left> <7d %> <7d seconds left>
  jq -n --argjson now "$HI_NOW" --argjson p5 "$2" --argjson l5 "$3" --argjson p7 "$4" --argjson l7 "$5" '{updated_at: $now,
    five_hour: {used_percentage: $p5, resets_at: ($now + $l5)}, seven_day: {used_percentage: $p7, resets_at: ($now + $l7)}}' >"$1/highness-usage.json"
}

# --- one goes on
bash "$H" mark "$A" >/dev/null; check 'an unknown figure still says hold to who asks' "$?" 1
bash "$H" vacant "$A"; check 'nobody asked yet: the half hour has just begun' "$?" 1
touch -t 200001010000 "$(slot)"; bash "$H" mark "$A" >/dev/null; bash "$H" vacant "$A" look
check '...and is over though the flag is written anew' "$?" 0
bash "$H" vacant "$A"; bash "$H" vacant "$A"; check '...for one new worker, not two' "$?" 1
bash "$H" vacant "$A" back; bash "$H" vacant "$A"; check '...and for the next at once when that start did not come about' "$?" 0
check 'the first worker goes on' "$(call w1)" goes
check 'the second one stops' "$(call w2)" stops
check 'the first goes on at its next call too' "$(call w1)" goes
check 'a queued job never takes the place' "$(rm -f "$(slot)"; call w1 nightly)" stops
rm -rf "$T/state/held"; call w1 >/dev/null; call w2 >/dev/null
bash "$H" resume >/dev/null; check 'the paused one waits while the first works' "$(held)" w2
touch -t 200001010000 "$(slot)"
bash "$H" resume >/dev/null; check 'the first silent for half an hour: the paused one goes on in its place' "$(held)|$(grep -c "$T/w2" "$T/wt.log")" '|1'
check '...and the log names it in a column of its own' "$(awk -F'\t' '$2 == "resumed" { print $3 }' "$T/state/hold.log")" "$T/w2"
check '...and the first stops, should it come back' "$(call w1)" stops
rm -rf "$T/state/held" "$(slot)"; call w2 >/dev/null; call w1 >/dev/null; rm "$(slot)"
WT_RC=3 bash "$H" resume >/dev/null; check 'a resume that failed keeps no place' "$(held)|$(ls "$T/state/unknown")" 'w1|'
bash "$H" mark "$A" >/dev/null; echo "$T/w2" >"$(slot)"; touch -t 200001010000 "$(slot)"; WT_RC=3 bash "$H" resume >/dev/null
bash "$H" vacant "$A" look; check '...nor makes the place look taken anew' "$?|$(cat "$(slot)")" "0|$T/w2"
printf 'x\n' >"$(slot)"; jq -nr --argjson n "$(date +%s)" '$n - 2700 | strflocaltime("%Y%m%d%H%M")' | { read -r at; touch -t "$at" "$(slot)"; }
bash "$H" vacant "$A" look; check 'silent for 45 minutes, one paused: the paused one gets the place first' "$?" 1
jq '.via = "job"' "$T/state/held/"*.json >"$T/j"; rm "$T/state/held/"*.json; mv "$T/j" "$T/state/held/1.json"
bash "$H" vacant "$A" look; check "...but not a job of the queue, which never takes it" "$?" 0
rm -rf "$T/state/held"; bash "$H" vacant "$A" look; check '...none paused: a new worker may start' "$?" 0

# --- what the person set wins, and a known figure is no unknown one
rm -rf "$T/state/held"; set_unknown hold; bash "$H" mark "$A" >/dev/null
check 'on_unknown hold: every worker stops' "$(call w1) $(call w2)" 'stops stops'
rm -rf "$T/state/held"; set_unknown go; bash "$H" mark "$A" >/dev/null
check 'on_unknown go: every worker goes on' "$(call w1) $(call w2)" 'goes goes'
echo '{}' >"$HIGHNESS_CONFIG"; bash "$H" mark "$A" >/dev/null; call w1 >/dev/null
figures "$A" 95 18000 10 604800; bash "$H" mark "$A" >/dev/null
check 'a figure over the line: the first stops too' "$(call w1)|$(ls "$T/state/unknown")" 'stops|'
rm -rf "$T/state/held"; rm "$A/highness-usage.json"

# --- a check that never ends is an unknown figure as well
printf '#!/bin/sh\nexec sleep 600\n' >"$T/curl"; chmod +x "$T/curl"; echo '{"claudeAiOauth":{"accessToken":"t"}}' >"$A/.credentials.json"
(unset HI_BUDGET_RESPONSE; PATH="$T:$PATH" HI_HOLD_CHECK_LIMIT=1 bash "$H" mark "$A" >/dev/null)
has 'the check did not end: the flag says one goes on' "$(sed -n 1p "$A/highness-hold")" '(the check did not end); hold, one worker goes on'
check '...and one does' "$(call w1) $(call w2)" 'goes stops'

# --- one line per account
mkdir -p "$T/p/a" "$T/p/b" "$T/p/c"
jq -n --arg t "$T" '{result: {claude: {activeAccountId: "a", accounts: [{id: "a", email: "a@x", home: "\($t)/p/a"},
  {id: "b", email: "b@x", home: "\($t)/p/b"}, {id: "c", email: "c@x", home: "\($t)/p/c"}]}}}' >"$T/accounts.json"
figures "$T/p/a" 25 18000 10 604800; figures "$T/p/b" 91 18000 10 604800
out=$(bash "$B" accounts); rc=$?
check 'accounts: a line each, the selected one named, what is left' "$rc $(printf '%s\n' "$out" | sed -n 1p)" \
  '0 a@x (selected): agents may spend 60 points of the 5h window (resets 2033-05-18 08:33) and 75 of the 7d one (resets 2033-05-25 03:33)'
check 'accounts: one over its line: until when it stands' "$(printf '%s\n' "$out" | sed -n 2p)" \
  'b@x: agents stand until 2033-05-18 05:33: 5h 91%, over the 85% they may reach now'
check 'accounts: one with no figure' "$(printf '%s\n' "$out" | sed -n 3p)" 'c@x: usage unknown (usage endpoint: fail; no probe ran): one worker goes on'
check 'accounts: and no more' "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 3
figures "$T/p/b" 100 18000 10 604800
has 'accounts: a spent window stands until its reset' "$(bash "$B" accounts)" 'b@x: agents stand until 2033-05-18 08:33: 5h 100%, spent'
bash "$B" open +2h --week >/dev/null
has 'accounts: opened, the line says until when' "$(bash "$B" accounts)" 'a@x (selected): agents may spend 66 points of the 5h window'
has 'accounts: ...in a line of its own' "$(bash "$B" accounts)" 'open until 2033-05-18 05:33, the week too'
printf '#!/bin/sh\nexit 1\n' >"$T/orca"
CLAUDE_CONFIG_DIR="$T/p/a" bash "$B" accounts >"$T/one"; check 'accounts: no Orca: this session'"'"'s own' "$(sed 's/:.*//' "$T/one" | sed -n 1p)" "$T/p/a"

[ "$fail" = 0 ] && echo 'unknown figure: all passed'
exit $fail
