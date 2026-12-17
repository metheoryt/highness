#!/usr/bin/env bash
# hi:reflect lib/model.sh: the person's reflect.model wins; else fable, only when the account's usage
# figures show a Fable window of its own with room left (highness#390); any doubt gives the session's
# model (no output). Never the plan's name alone (highness#266). bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
M="$PLUGIN/lib/model.sh"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }

T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/ccd" "$T/home" "$T/bin"
CFG="$T/highness.json"
unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL CLAUDE_CODE_OAUTH_TOKEN \
  CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY HI_BUDGET_URL HI_BUDGET_KEYCHAIN

# A claude that leaves a mark: a trial call may spend credits, so none may ever run.
printf '#!/bin/sh\ntouch "%s/called"\n' "$T" > "$T/bin/claude"; chmod +x "$T/bin/claude"

user()  { printf '%s\n' "$1" > "$CFG"; }
# usage <file> <session%> <week%> [<scoped row>...]: the endpoint's answer, the shape measured 2026-12-17.
usage() {
  local f=$1 s=$2 w=$3 r rows=''; shift 3
  for r in "$@"; do rows="$rows,$r"; done
  printf '{"five_hour":{"utilization":%s,"resets_at":null},"seven_day":{"utilization":%s,"resets_at":null},"extra_usage":{"is_enabled":true},"limits":[{"kind":"session","percent":%s,"scope":null},{"kind":"weekly_all","percent":%s,"scope":null}%s]}\n' \
    "$s" "$w" "$s" "$w" "$rows" > "$T/$f"
}
scoped() { printf '{"kind":"weekly_scoped","percent":%s,"scope":{"model":{"id":null,"display_name":"X"},"surface":%s},"scope_key":"%s"}' "$2" "${3:-null}" "$1"; }
run()   { HOME="$T/home" CLAUDE_CONFIG_DIR="$T/ccd" HIGHNESS_CONFIG="$CFG" XDG_CONFIG_HOME="$T/home" \
            XDG_STATE_HOME="$T/state" PATH="$T/bin:$PATH" HI_BUDGET_RESPONSE="$R" bash "$M" 2>&1; }
is()    { got=$(run); r=$?; if [ "$r" = 0 ] && [ "$got" = "$2" ]; then ok "$1"; else fail "$1 (got '$got', exit $r, want '$2')"; fi; }

usage included 7 56 "$(scoped fable 15)"
usage credits 0 7

user '{}'
R=$T/included; is 'a Fable window with room: fable' fable
R=$T/credits;  is 'no Fable window (credits only), extra usage on: the session model' ''
R=$T/included; is 'a switch back to the account with Fable: fable' fable
R=$T/credits;  is 'a switch to the account without it: the session model, no remembered answer' ''

usage spent 7 56 "$(scoped fable 100)";       R=$T/spent;  is 'the Fable window is spent: the session model' ''
usage week 7 100 "$(scoped fable 15)";        R=$T/week;   is 'the weekly window is spent: the session model' ''
usage five 100 56 "$(scoped fable 15)";       R=$T/five;   is 'the 5-hour window is spent: the session model' ''
usage other 7 56 "$(scoped opus 15)";         R=$T/other;  is 'a window of another model: the session model' ''
usage surf 7 56 "$(scoped fable 15 '{"id":"x"}')"; R=$T/surf; is 'a Fable window of another surface only: the session model' ''
usage two 7 56 "$(scoped opus 100)" "$(scoped fable 0)"; R=$T/two; is 'another model spent, Fable unused: fable' fable
usage nan 7 56 "$(scoped fable null)";        R=$T/nan;    is 'a Fable window with no figure: the session model' ''

R=fail;       is 'no answer from the endpoint: the session model' ''
printf 'not json\n' > "$T/bad";               R=$T/bad;    is 'an answer that is not JSON: the session model' ''
printf '{"error":{"type":"x"}}\n' > "$T/err"; R=$T/err;    is 'an answer with no limits: the session model' ''
: > "$T/empty";                               R=$T/empty;  is 'an empty answer: the session model' ''

# A session on an API key or another provider does not run on the account those figures are of.
R=$T/included
for v in ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL CLAUDE_CODE_OAUTH_TOKEN \
         CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY; do
  export "$v=1"; is "$v set: the session model" ''; unset "$v"
done

user '{"reflect":{"model":"opus"}}';    is 'the person names a model: it wins' opus
user '{"reflect":{"model":"inherit"}}'; is 'inherit: the session model though Fable is included' ''
R=$T/credits
user '{"reflect":{"model":"fable"}}';   is 'the person names fable: it wins over the figures' fable

R=$T/included
user 'not json'; is 'an unreadable config may hold an inherit: the session model' ''
rm -f "$CFG";    is 'no config file at all: the figures decide' fable

[ -e "$T/called" ] && fail 'model.sh ran claude' || ok 'no trial call ever ran'
exit $rc
