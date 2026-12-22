#!/usr/bin/env bash
# lib/account-health.sh: the usage endpoint first; with no figures (401, 429, any error) one
# tiny `claude -p` probe, then the endpoint once more; a failing probe's line classified. Stub
# curl and claude on PATH play the endpoint and Claude Code (highness#115).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
H="$ROOT/lib/account-health.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }

export HI_NOW=2000000000 TMPDIR="$T" PATH="$T/bin:$PATH" STUB="$T"
unset HI_BUDGET_RESPONSE HI_BUDGET_REFRESH HI_BUDGET_KEYCHAIN
mkdir -p "$T/bin" "$T/acct"
echo '{"claudeAiOauth": {"accessToken": "sk-test"}}' >"$T/acct/.credentials.json"

# The endpoint: $STUB/code until a probe has run ($STUB/refreshed), then 200 with $STUB/figures.
cat >"$T/bin/curl" <<'S'
#!/bin/sh
cat >/dev/null
echo x >>"$STUB/curl.calls"
if [ -f "$STUB/refreshed" ] || [ "$(cat "$STUB/code")" = 200 ]; then cat "$STUB/figures"; printf '\n200'
else printf '{"error":{"type":"rate_limit_error","message":"Rate limited"}}\n%s' "$(cat "$STUB/code")"; fi
S
# Claude Code: $STUB/mode is ok (refreshes the token), pastdue, limit or broken. stderr always
# carries the sign-in warning, which the classification must not read.
cat >"$T/bin/claude" <<'S'
#!/bin/sh
echo x >>"$STUB/claude.calls"
printf '[%s]' "${CLAUDE_CONFIG_DIR-unset}" >"$STUB/claude.env"
echo 'Warning: this sign-in ends between 2033-05-20 and 2033-05-23 (in 5 days at the earliest). Run claude auth login before then.' >&2
case "$(cat "$STUB/mode")" in
  ok) touch "$STUB/refreshed"; echo ok ;;
  pastdue) echo "Claude Code can't use your Claude subscription, usually because a payment is past due · Pay or renew at https://claude.ai/settings/billing (if you just paid, try again shortly), or use an Anthropic API key instead"; exit 1 ;;
  limit) echo "You've hit your usage limit · resets 3pm"; exit 1 ;;
  *) echo 'API Error: socket hang up'; exit 1 ;;
esac
S
chmod +x "$T/bin/curl" "$T/bin/claude"

figures() { # <5h %> <7d %>
  jq -n --argjson now "$HI_NOW" --argjson a "$1" --argjson b "$2" '
    {five_hour: {utilization: $a, resets_at: ($now + 3600 | todate | sub("Z$"; ".5+00:00"))},
     seven_day: {utilization: $b, resets_at: null}}' >"$T/figures"
}
# run <first code> <probe mode>: state<TAB>detail; the counts of calls in $T/calls.
run() {
  rm -f "$T/refreshed" "$T/curl.calls" "$T/claude.calls"
  echo "$1" >"$T/code"; echo "$2" >"$T/mode"
  OUT=$(bash "$H" "$T/acct"); RC=$?
  CALLS="curl $(cat "$T/curl.calls" 2>/dev/null | wc -l | tr -d ' '), claude $(cat "$T/claude.calls" 2>/dev/null | wc -l | tr -d ' ')"
}

echo '== figures'
figures 37 34; run 200 ok
check 'figures: ok' "$(printf '%s' "$OUT" | cut -f1)" ok
check '…with the figures' "$(printf '%s' "$OUT" | cut -f2)" '5h 37%, 7d 34%'
check '…no probe spent' "$CALLS" 'curl 1, claude 0'
check '…exit 0' "$RC" 0
figures 100 34; run 200 ok
check 'a window at 100%: limited' "$(printf '%s' "$OUT" | cut -f1)" limited
check '…with its reset' "$(printf '%s' "$OUT" | cut -f2)" '5h window spent, resets in 1h00m'
check '…exit 1' "$RC" 1

echo '== no figures: probe, then the endpoint once more'
figures 12 5; run 401 ok
check '401, then ok after the refresh' "$OUT" "ok	5h 12%, 7d 5%"
check '…one probe, two reads' "$CALLS" 'curl 2, claude 1'
run 429 ok
check '429, then ok after the refresh' "$OUT" "ok	5h 12%, 7d 5%"
check '…one probe, two reads' "$CALLS" 'curl 2, claude 1'
run 500 ok
check 'any other error probes too' "$(printf '%s' "$OUT" | cut -f1)" ok

echo '== a failing probe'
run 429 pastdue
check '429 persisting, the probe says payment past due: dead' "$(printf '%s' "$OUT" | cut -f1)" dead
has '…with the reason' "$OUT" 'payment past due: Claude Code can'"'"'t use your Claude subscription'
check '…the sign-in warning on stderr is not the reason' "$(printf '%s' "$OUT" | grep -c 'sign-in ends')" 0
check '…one read only: no retry after a failing probe' "$CALLS" 'curl 1, claude 1'
check '…exit 1' "$RC" 1
run 429 limit
check 'the probe says usage limit: limited' "$(printf '%s' "$OUT" | cut -f1)" limited
has '…with its line' "$OUT" 'usage limit reached: You'"'"'ve hit your usage limit'
run 429 broken
check 'another failure: unknown' "$(printf '%s' "$OUT" | cut -f1)" unknown
has '…naming the endpoint and the probe' "$OUT" 'usage endpoint: 429; the probe failed (exit 1): API Error: socket hang up'

echo '== no probe allowed, or a probe that does not help'
HI_BUDGET_REFRESH=0 bash "$H" "$T/acct" >"$T/o"; check 'HI_BUDGET_REFRESH=0 and no figures: unknown' "$(cut -f1 "$T/o")" unknown
rm -f "$T/refreshed" "$T/claude.calls"; echo 429 >"$T/code"; echo ok >"$T/mode"
printf '#!/bin/sh\ncat >/dev/null\nprintf "{}\\n429"\n' >"$T/bin/curl"
out=$(bash "$H" "$T/acct")
check 'the probe runs, the endpoint still 429: unknown' "$(printf '%s' "$out" | cut -f1)" unknown
has '…and says so' "$out" 'the probe ran, but the usage endpoint still answers 429'

echo '== the probe on the account it checks'
figures 37 34; run 429 ok
check 'the probe runs with CLAUDE_CONFIG_DIR set to the account' "$(cat "$T/claude.env")" "[$T/acct]"
# highness-91: on Claude Code's default ~/.claude, none (it would read ~/.claude/.claude.json).
mkdir -p "$T/home"; ln -sfn "$T/acct" "$T/home/.claude"
rm -f "$T/refreshed"; echo 429 >"$T/code"; echo ok >"$T/mode"
HOME="$T/home" CLAUDE_CONFIG_DIR="$T/other" bash "$H" "$T/home/.claude/" >/dev/null
check 'the probe on the default ~/.claude runs with no CLAUDE_CONFIG_DIR' "$(cat "$T/claude.env")" '[unset]'

echo '== the classification'
. "$H"
check 'disabled' "$(ah_classify 'Your account has been disabled.')" "dead	account disabled"
check 'not logged in' "$(ah_classify 'Invalid API key · Please run /login')" "dead	not logged in"
check 'usage limit, other wording' "$(ah_classify 'Claude AI usage limit reached|2000003600')" limited
check 'a busy endpoint is not a verdict' "$(ah_classify 'API Error: 429 rate limited')" unknown

echo '== the endpoint at 429 throughout: the figures the probe turn itself carries'
# events <status> <5h 0..1> <7d 0..1 or null> <is_error> <text>: a turn's stream-json, as Claude Code 2.1.355 prints it.
events() {
  jq -nc --arg s "$1" --argjson a "$2" --argjson b "$3" --argjson e "$4" --arg t "$5" --argjson now "$HI_NOW" '
    {type: "system", subtype: "init"},
    {type: "rate_limit_event", rate_limit_info: {status: $s, overageDisabledReason: "org_level_disabled",
      unifiedWindows: ({five_hour: {utilization: $a, resetsAt: ($now + 3600)}}
        + (if $b == null then {} else {seven_day: {utilization: $b, resetsAt: ($now + 86400)}} end))}},
    {type: "result", is_error: $e, result: $t}' >"$T/events"
  rm -f "$T/refreshed"
}
printf '#!/bin/sh\nprintf "%%s" "${ANTHROPIC_API_KEY-unset}" >"%s/key"\ncat "%s/events"\nexit "$(cat "%s/rc")"\n' "$T" "$T" "$T" >"$T/bin/claude"
echo 0 >"$T/rc"; events allowed 0.29 0.07 false ok
check 'the turn has both windows: ok, from them' "$(ANTHROPIC_API_KEY=k bash "$H" "$T/acct")" "ok	5h 29%, 7d 7%"
check '…the turn runs on the plan, not on an API key' "$(cat "$T/key")" unset
events allowed 1 0.07 false ok
check 'a window at 100% in the turn: limited' "$(bash "$H" "$T/acct")" "limited	5h window spent, resets in 1h00m"
events allowed 0.29 null false ok
has 'one window only: no figures' "$(bash "$H" "$T/acct")" 'unknown	the probe ran, but the usage endpoint still answers 429'
echo 1 >"$T/rc"; events rejected 1 0.07 true "You've hit your session limit · resets 3pm"
check 'a refused turn: limited, by its own words' "$(bash "$H" "$T/acct")" "limited	usage limit reached: You've hit your session limit · resets 3pm"
events allowed 0.29 0.07 true 'API Error: socket hang up'
has 'a turn that failed: unknown, never dead over a word in its events' "$(bash "$H" "$T/acct")" 'unknown	usage endpoint: 429; the probe failed (exit 1): API Error: socket hang up'

echo '== the per-model windows: from the endpoint, else the ones it last gave'
export HI_BUDGET_REFRESH=0
answer() { # <fable %>
  figures 10 10
  jq --argjson f "$1" '.limits = [{kind: "weekly_all", percent: 10}, {kind: "weekly_scoped", percent: $f, scope: {surface: null}, scope_key: "fable"}]' "$T/figures" >"$T/answer"
}
K="$T/acct/highness-limits.json"
lim() { ( . "$H"; account_health "$T/acct"; ah_limits "$T/acct" fable; printf '%s %s' "$AH_LIMIT" "$AH_LIMIT_DETAIL" ); }
answer 11; export HI_BUDGET_RESPONSE="$T/answer"
check 'the endpoint answers: its own' "$(lim)" 'room '
check '…kept without the token' "$(grep -c 'sk-test' "$K")" 0
HI_BUDGET_RESPONSE=fail
check 'then it does not: the kept ones' "$(lim)" 'room read 0m ago'
HI_NOW=$((HI_NOW + 1800)); check '30 minutes old: still used' "$(lim)" 'room read 30m ago'
HI_NOW=$((HI_NOW + 1)); check 'older: not known' "$(lim | cut -d' ' -f1)" unknown
HI_NOW=$((HI_NOW - 1802)); check 'from the future: not known' "$(lim | cut -d' ' -f1)" unknown
HI_NOW=$((HI_NOW + 1))
for f in 79:room 80:near 100:near; do
  HI_BUDGET_RESPONSE="$T/answer"; answer "${f%:*}"; lim >/dev/null; HI_BUDGET_RESPONSE=fail
  check "kept at ${f%:*}%: ${f#*:}" "$(lim | cut -d' ' -f1)" "${f#*:}"
done
HI_BUDGET_RESPONSE="$T/answer"
answer 99; check 'live at 99%: room' "$(lim)" 'room '
answer 100; check 'live at 100%: spent' "$(lim)" 'spent '
cp "$T/figures" "$T/answer"; check 'live, no window of its own: none' "$(lim)" 'none '
answer 11; lim >/dev/null; HI_BUDGET_RESPONSE=fail
echo '{"claudeAiOauth": {"accessToken": "sk-other"}}' >"$T/acct/.credentials.json"
check 'kept for another account: not known' "$(lim | cut -d' ' -f1)" unknown
rm "$K"; check 'none kept: not known' "$(lim | cut -d' ' -f1)" unknown

exit $fail
