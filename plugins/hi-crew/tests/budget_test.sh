#!/usr/bin/env bash
# lib/budget.sh: the reserve that shrinks toward each window's reset, the live answer's shape, the
# statusline cache as the fallback, and unknown = hold. No network: HI_BUDGET_RESPONSE stands in.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
B="$HERE/../lib/budget.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_CONFIG="$T/user.json" HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/live.json" HI_NOW=2000000000
echo '{}' >"$HIGHNESS_CONFIG"
mkdir -p "$T/acct"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# <5h %> <5h seconds left | null> <7d %> <7d seconds left | null>
live() {
  jq -n --argjson now "$HI_NOW" --argjson p5 "$1" --argjson l5 "$2" --argjson p7 "$3" --argjson l7 "$4" '
    def iso: if . == null then null else todate | sub("Z$"; ".214621+00:00") end;
    {five_hour: {utilization: $p5, resets_at: (if $l5 == null then null else $now + $l5 end | iso)},
     seven_day: {utilization: $p7, resets_at: (if $l7 == null then null else $now + $l7 end | iso)},
     extra_usage: {is_enabled: false}}' >"$T/live.json"
}
verdict() { bash "$B" check "$T/acct" >/dev/null 2>&1 && echo go || echo hold; }
line() { bash "$B" show "$T/acct" | awk -F'\t' -v w="$1" '$1 == w { printf "%d", $3 }'; }

# --- the line: 100 - reserve × left / length
live 10 18000 10 604800
check 'a fresh window: agents up to 100 - 50' "$(line five_hour)/$(line seven_day)" '50/50'
live 10 3600 10 86400
check 'an hour of 5 left: up to 90; a day of 7 left: up to 92' "$(line five_hour)/$(line seven_day)" '90/92'
live 40 18000 40 604800
check 'both under the line: go' "$(verdict)" go
live 60 18000 10 604800
check '5h over the line: hold' "$(verdict)" hold
live 10 18000 60 302400
check '7d under its line (75 at half the week): go' "$(verdict)" go
live 10 18000 80 302400
check '7d over its line at half the week: hold' "$(verdict)" hold
live 85 600 10 604800
check 'a high 5h figure ten minutes before its reset: go' "$(verdict)" go
live 50 18000 10 604800
check 'exactly on the line holds' "$(verdict)" hold

# --- the message
live 37 9660 34 371820
out=$(bash "$B" check "$T/acct")
check 'check says each window, its line and its reset' "$out" \
  "5h 37% (agents up to 73%, resets in 2h41m); 7d 34% (agents up to 69%, resets in 4d7h) on $T/acct [live]; go"
live 60 18000 10 604800
has 'a held window is marked' "$(bash "$B" check "$T/acct")" '5h 60% (agents up to 50%, resets in 5h00m) over'

# --- the reserve is configurable
echo '{"crew": {"budget": {"five_hour_reserve": 20, "seven_day_reserve": 0}}}' >"$HIGHNESS_CONFIG"
live 60 18000 99 604800
check 'reserve 20 and 0: 5h up to 80, 7d up to 100' "$(line five_hour)/$(line seven_day)" '80/100'
check 'with them, 60 and 99 go' "$(verdict)" go
echo '{}' >"$HIGHNESS_CONFIG"

# --- no window running, a window already reset
live 0 null 10 604800
check 'no 5h window running (utilization 0, no reset): go' "$(verdict)" go
check '…and its line is the fresh one' "$(line five_hour)" 50
live 95 -60 10 604800
check 'a window whose reset has passed starts from zero: go' "$(verdict)" go

# --- unknown holds
HI_BUDGET_RESPONSE=fail
check 'the endpoint failing, no cache: hold' "$(verdict)" hold
has '…and says unknown' "$(bash "$B" check "$T/acct")" 'usage unknown on'
echo '{"five_hour": {"utilization": "a lot"}}' >"$T/odd.json"; HI_BUDGET_RESPONSE="$T/odd.json"
check 'an answer of another shape: hold' "$(verdict)" hold
jq -n '{five_hour: {utilization: 10, resets_at: "2033-05-18T03:33:20+05:00"}, seven_day: {utilization: 10, resets_at: null}}' >"$T/odd.json"
check 'a reset not in UTC: hold' "$(verdict)" hold
echo '{"crew": {"budget": {"on_unknown": "go"}}}' >"$HIGHNESS_CONFIG"
HI_BUDGET_RESPONSE=fail
check 'on_unknown go: go' "$(verdict)" go
echo '{}' >"$HIGHNESS_CONFIG"

# --- the statusline cache when the endpoint fails
jq -n --argjson now "$HI_NOW" '{five_hour: {used_percentage: 30, resets_at: ($now + 9000)},
  seven_day: {used_percentage: 20, resets_at: ($now + 302400)}, updated_at: ($now - 60)}' >"$T/acct/highness-usage.json"
check 'a fresh cache decides' "$(verdict)" go
has '…and says so' "$(bash "$B" check "$T/acct")" '[cache]; go'
jq '.five_hour.used_percentage = 80' "$T/acct/highness-usage.json" >"$T/c" && mv "$T/c" "$T/acct/highness-usage.json"
check 'a fresh cache over the line: hold' "$(verdict)" hold
jq --argjson t $((HI_NOW - 3600)) '.updated_at = $t | .five_hour.used_percentage = 1' "$T/acct/highness-usage.json" >"$T/c" \
  && mv "$T/c" "$T/acct/highness-usage.json"
check 'a cache an hour old is unknown: hold' "$(verdict)" hold
live 10 18000 10 604800; HI_BUDGET_RESPONSE="$T/live.json"
check 'the live answer wins over the cache' "$(bash "$B" check "$T/acct" | sed 's/.*\[\(.*\)\].*/\1/')" live

# --- the token never goes on the command line
mkdir -p "$T/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/curl.args"; cat >>"%s/curl.stdin"; printf "{}\\n500"\n' "$T" "$T" >"$T/bin/curl"
chmod +x "$T/bin/curl"
echo '{"claudeAiOauth": {"accessToken": "sk-test-secret"}}' >"$T/acct/.credentials.json"
rm -f "$T/acct/highness-usage.json"
PATH="$T/bin:$PATH" HI_BUDGET_RESPONSE='' bash "$B" check "$T/acct" >/dev/null 2>&1
check 'curl was called' "$([ -f "$T/curl.args" ] && echo yes)" yes
check 'the token is not in its arguments' "$(grep -c 'sk-test-secret' "$T/curl.args")" 0
has 'the token goes in on stdin' "$(cat "$T/curl.stdin")" 'Authorization: Bearer sk-test-secret'

# --- the Keychain: a config dir's own entry, suffixed by its path's hash (AI-190)
rm -f "$T/acct/.credentials.json" "$T/curl.stdin"
sfx=$(printf '%s' "$T/acct" | shasum -a 256 | cut -c1-8)
# A fake `security` that knows two entries: the bare one (another account) and this dir's own.
printf '#!/bin/sh\ncase "$*" in\n  *"Claude Code-credentials-%s"*) echo "{\\"claudeAiOauth\\": {\\"accessToken\\": \\"sk-own\\"}}" ;;\n  *"Claude Code-credentials -w"*) echo "{\\"claudeAiOauth\\": {\\"accessToken\\": \\"sk-bare\\"}}" ;;\n  *) exit 44 ;;\nesac\n' "$sfx" >"$T/bin/security"
chmod +x "$T/bin/security"
PATH="$T/bin:$PATH" HI_BUDGET_KEYCHAIN=1 HI_BUDGET_RESPONSE='' bash "$B" check "$T/acct" >/dev/null 2>&1
has 'a profile dir reads its own suffixed entry' "$(cat "$T/curl.stdin" 2>/dev/null)" 'Bearer sk-own'
check 'and never the bare one (another account)' "$(grep -c 'sk-bare' "$T/curl.stdin" 2>/dev/null)" 0
rm -f "$T/curl.stdin"; mkdir -p "$T/home/.claude"
PATH="$T/bin:$PATH" HOME="$T/home" HI_BUDGET_KEYCHAIN=1 HI_BUDGET_RESPONSE='' bash "$B" check "$T/home/.claude" >/dev/null 2>&1
has '~/.claude reads the bare entry first' "$(cat "$T/curl.stdin" 2>/dev/null)" 'Bearer sk-bare'
# A .credentials.json left beside the Keychain holds a long-expired token: the Keychain wins there,
# and the file is only the fallback when no entry has one.
rm -f "$T/curl.stdin"
echo '{"claudeAiOauth": {"accessToken": "sk-stale-file"}}' >"$T/acct/.credentials.json"
PATH="$T/bin:$PATH" HI_BUDGET_KEYCHAIN=1 HI_BUDGET_RESPONSE='' bash "$B" check "$T/acct" >/dev/null 2>&1
has 'on the Keychain, its entry beats a stale file' "$(cat "$T/curl.stdin" 2>/dev/null)" 'Bearer sk-own'
check '…and the file is not read' "$(grep -c 'sk-stale-file' "$T/curl.stdin" 2>/dev/null)" 0
rm -f "$T/curl.stdin"; mkdir -p "$T/nokc"
echo '{"claudeAiOauth": {"accessToken": "sk-file-only"}}' >"$T/nokc/.credentials.json"
PATH="$T/bin:$PATH" HI_BUDGET_KEYCHAIN=1 HI_BUDGET_RESPONSE='' bash "$B" check "$T/nokc" >/dev/null 2>&1
has 'no Keychain entry: the file is the fallback' "$(cat "$T/curl.stdin" 2>/dev/null)" 'Bearer sk-file-only'
rm -f "$T/acct/.credentials.json" "$T/curl.stdin"
# The hold says why, so a hold that repeats every night can be told apart.
has 'unknown usage carries its detail' "$(HI_BUDGET_RESPONSE=fail HI_BUDGET_REFRESH=0 bash "$B" check "$T/acct")" 'usage unknown on '"$T/acct"' (usage endpoint: fail; no probe ran); hold'

# --- room: Orca's other accounts under their line (highness#106), read here from each one's cache
usage() { # <dir> <5h %>
  mkdir -p "$1"
  jq -n --argjson now "$HI_NOW" --argjson p "$2" '{five_hour: {used_percentage: $p, resets_at: ($now + 18000)},
    seven_day: {used_percentage: 5, resets_at: ($now + 604800)}, updated_at: ($now - 60)}' >"$1/highness-usage.json"
}
usage "$T/p/sel" 90; usage "$T/p/full" 70; usage "$T/p/free" 10
jq -n --arg t "$T/p" '{result: {claude: {activeAccountId: "sel", activeAccountIdsByRuntime: {host: "sel"}, accounts: [
  {id: "sel", email: "sel@x", home: "\($t)/sel"}, {id: "full", email: "full@x", home: "\($t)/full"},
  {id: "free", email: "free@x", home: "\($t)/free"}]}}}' >"$T/accounts.json"
printf '#!/bin/sh\n[ "$1 $2" = "account list" ] && cat "%s/accounts.json"\n' "$T" >"$T/bin/orca-stub"; chmod +x "$T/bin/orca-stub"
out=$(ORCA_CLI_COMMAND="$T/bin/orca-stub" HI_BUDGET_RESPONSE=fail bash "$B" room 2>/dev/null); rc=$?
check 'room: exit 0 when an account has room' "$rc" 0
check 'room: only the account under its line, the selected one left out' "$(printf '%s\n' "$out" | cut -f1-3)" "free@x	free	$T/p/free"
has 'room: with its check line' "$out" '5h 10% (agents up to 50%'
usage "$T/p/free" 80
ORCA_CLI_COMMAND="$T/bin/orca-stub" HI_BUDGET_RESPONSE=fail bash "$B" room >/dev/null 2>&1; rc=$?
check 'room: exit 1 when none has room' "$rc" 1

# --- the health check (highness#115): 429 is probed like 401; a dead account holds over the cache
# The endpoint answers $T/code until the probe has run ($T/refreshed); claude plays $T/mode.
printf '#!/bin/sh\ncat >/dev/null\nif [ -f "%s/refreshed" ]; then cat "%s/live.json"; printf "\\n200"; else printf "{}\\n%%s" "$(cat "%s/code")"; fi\n' \
  "$T" "$T" "$T" >"$T/bin/curl"
printf '#!/bin/sh\ncase "$(cat "%s/mode")" in ok) touch "%s/refreshed"; echo ok ;; *) echo "Claude Code can'"'"'t use your Claude subscription, usually because a payment is past due"; exit 1 ;; esac\n' \
  "$T" "$T" >"$T/bin/claude"
chmod +x "$T/bin/curl" "$T/bin/claude"
echo '{"claudeAiOauth": {"accessToken": "sk-test"}}' >"$T/acct/.credentials.json"
hc() { rm -f "$T/refreshed"; echo "$1" >"$T/code"; echo "$2" >"$T/mode"
  PATH="$T/bin:$PATH" HI_BUDGET_RESPONSE='' HI_BUDGET_REFRESH=1 bash "$B" check "$T/acct"; }
live 20 18000 10 604800
out=$(hc 429 ok); rc=$?
check '429, refreshed by the probe: go' "$rc" 0
has '…from live figures' "$out" '[live]; go'
out=$(hc 401 ok)
has '401 likewise' "$out" '[live]; go'
# highness#511: the endpoint at 429 even after the probe: the probe's turn has the figures of now.
turn() { # <5h 0..1>
  jq -nc --argjson u "$1" --argjson now "$HI_NOW" '{type: "rate_limit_event", rate_limit_info: {unifiedWindows:
    {five_hour: {utilization: $u, resetsAt: ($now + 18000)}, seven_day: {utilization: 0.1, resetsAt: ($now + 604800)}}}}, {type: "result", result: "ok"}' >"$T/turn"
}
cp "$T/bin/claude" "$T/claude.was"; printf '#!/bin/sh\ncat "%s/turn"\n' "$T" >"$T/bin/claude"
jq -n --argjson now "$HI_NOW" '{five_hour: {used_percentage: 1, resets_at: ($now + 9000)},
  seven_day: {used_percentage: 1, resets_at: ($now + 302400)}, updated_at: ($now - 60)}' >"$T/acct/highness-usage.json"
turn 0.49; out=$(hc 429 ok); rc=$?
check '429 throughout, the turn under the reserve: go' "$rc" 0
has '…named as the turn'"'"'s figures' "$out" '[turn]; go'
turn 0.5; out=$(hc 429 ok); rc=$?
check '429 throughout, the turn at the reserve: hold, over an older figure with room' "$rc $(printf '%s' "$out" | cut -c1-6)" '1 5h 50%'
rm "$T/acct/highness-usage.json"
# Signed in by the environment alone: the turn runs with it, and its figures are not taken for the dir's.
mv "$T/acct/.credentials.json" "$T/creds"
printf '#!/bin/sh\n[ -n "$CLAUDE_CODE_OAUTH_TOKEN" ] || { echo "Not logged in · Please run /login"; exit 1; }\ncat "%s/turn"\n' "$T" >"$T/bin/claude"
has 'no sign-in in the dir, one in the environment: unknown, not dead' "$(CLAUDE_CODE_OAUTH_TOKEN=t hc 429 ok)" 'usage unknown on'
echo '{"crew": {"budget": {"on_unknown": "go"}}}' >"$HIGHNESS_CONFIG"
out=$(CLAUDE_CODE_OAUTH_TOKEN=t hc 429 ok); rc=$?
check '…and on_unknown go still goes' "$rc" 0
echo '{}' >"$HIGHNESS_CONFIG"; mv "$T/creds" "$T/acct/.credentials.json"
cp "$T/claude.was" "$T/bin/claude"
jq -n --argjson now "$HI_NOW" '{five_hour: {used_percentage: 1, resets_at: ($now + 9000)},
  seven_day: {used_percentage: 1, resets_at: ($now + 302400)}, updated_at: ($now - 60)}' >"$T/acct/highness-usage.json"
echo '{"crew": {"budget": {"on_unknown": "go"}}}' >"$HIGHNESS_CONFIG"
out=$(hc 429 pastdue); rc=$?
check 'past due: hold, over a fresh cache and on_unknown go' "$rc" 1
has '…and says dead, with the reason' "$out" 'account dead on '"$T/acct"' (payment past due: Claude Code can'
echo '{}' >"$HIGHNESS_CONFIG"
rm -f "$T/acct/highness-usage.json" "$T/acct/.credentials.json"
# room leaves a dead account out and says why on stderr.
usage "$T/p/free" 10; echo '{"claudeAiOauth": {"accessToken": "sk-test"}}' >"$T/p/free/.credentials.json"
rm -f "$T/refreshed"; echo 429 >"$T/code"; echo pastdue >"$T/mode"
out=$(PATH="$T/bin:$PATH" ORCA_CLI_COMMAND="$T/bin/orca-stub" HI_BUDGET_RESPONSE='' HI_BUDGET_REFRESH=1 bash "$B" room 2>"$T/room.err"); rc=$?
check 'room: a past-due account with a fresh cache is not offered' "$rc/$out" '1/'
has 'room: stderr names it dead' "$(cat "$T/room.err")" 'no room on free@x (free): account dead on'

# --- starts: what a manual start shows (highness#174). Never a hold: exit 1 only warns.
export HI_BUDGET_RESPONSE="$T/live.json" HI_BUDGET_REFRESH=0
echo '{}' >"$HIGHNESS_CONFIG"
st() { bash "$B" starts "$1" "$T/acct"; }
live 37 9660 34 371820
out=$(st 1); rc=$?
check 'starts: one fits, exit 0' "$rc" 0
check '…each window, its remainder and the fit, then the verdict' "$out" "5h 37% used, agents up to 73% (resets in 2h41m): 36 points left, room for 1 start at ~20 each
7d 34% used, agents up to 69% (resets in 4d7h): 35 points left, room for 17 starts at ~2 each
1 start on $T/acct [live] fit under your reserve."
out=$(st 3); rc=$?
check 'starts: three where one fits, exit 1' "$rc" 1
has '…says how many the remainder fits' "$out" "3 starts on $T/acct [live] would pass your reserve: the remainder fits 1. Starting anyway is your call."
live 10 18000 10 604800
check 'starts: a fresh window (50 points left) fits two of five' "$(st 5 | tail -1)" \
  "5 starts on $T/acct [live] would pass your reserve: the remainder fits 2. Starting anyway is your call."
live 60 18000 10 604800
out=$(st 1); rc=$?
check 'starts: already over the line, exit 1' "$rc" 1
has '…0 points left' "$out" '5h 60% used, agents up to 50% (resets in 5h00m): 0 points left, room for 0 starts'
has '…fits none' "$out" 'the remainder fits none'
live 95 -60 10 604800
has 'starts: a window already reset starts from zero' "$(st 1)" '5h 0% used, agents up to 50%: 50 points left'
live 10 18000 97 3600
has 'starts: the week binds when it is the tighter window' "$(st 2 | tail -1)" 'the remainder fits 1'
echo '{"crew": {"budget": {"five_hour_per_start": 10, "seven_day_per_start": 0}}}' >"$HIGHNESS_CONFIG"
live 10 18000 97 3600
out=$(st 4); rc=$?
check 'starts: per-start costs configurable; 0 counts nothing against the week' "$rc" 0
has '…5h at ~10' "$out" 'room for 4 starts at ~10 each'
case "$out" in *'7d'*'room for'*) no '…7d has no fit at cost 0' ;; *) ok '…7d has no fit at cost 0' ;; esac
echo '{"crew": {"budget": {"on_unknown": "go"}}}' >"$HIGHNESS_CONFIG"
HI_BUDGET_RESPONSE=fail
out=$(st 1); rc=$?
check 'starts: unknown usage warns, exit 1, whatever on_unknown says' "$rc" 1
has '…and says unknown' "$out" "usage unknown on $T/acct: cannot say what is left of the plan. Starting anyway is your call."
echo '{}' >"$HIGHNESS_CONFIG"
bash "$B" starts x "$T/acct" >/dev/null 2>&1; check 'starts: a count that is not a number is a usage error' "$?" 2

# --- side by side on one account, their turns go one after another (highness#562): two would refresh one token
mkdir -p "$T/one" "$T/turns"
cat >"$T/turns/claude" <<'EOS'
#!/bin/sh
echo turn >>"$T/turned"; mkdir "$T/turning" 2>/dev/null || : >"$T/turns.together"
sleep 1; rmdir "$T/turning" 2>/dev/null; echo ok
EOS
chmod +x "$T/turns/claude"
export T
for i in 1 2 3; do PATH="$T/turns:$PATH" HI_BUDGET_REFRESH=1 HI_BUDGET_RESPONSE=fail bash "$B" check "$T/one" >/dev/null 2>&1 & done; wait
check 'three checks at once: their turns never overlap' "$(wc -l <"$T/turned" | tr -d ' ') $(ls "$T/turns.together" "$T/one" 2>/dev/null | grep -v :)" '3 '

exit $fail
