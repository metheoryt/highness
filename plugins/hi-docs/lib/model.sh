#!/usr/bin/env bash
# model.sh — the model /hi:reflect runs its designer on. Prints a model name, or nothing
# for the session's model. Never fails: any doubt prints nothing.
#
# 1. The person's reflect.model in their own file (config.sh get --user) wins; `inherit` means the
#    session's model.
# 2. Unset: `fable`, only when the account includes it now. The plan's usage endpoint
#    (account-health.sh, no tokens spent) tells: an account whose plan includes Fable has a weekly
#    window of its own for it in `limits`, one where Fable costs usage credits has none. Measured
#    2026-12-17, Claude Code 2.1.349, both with no credits left: a Team account with the window ran a
#    Fable turn, a Pro account without it got "out of usage credits" (429). A window that is spent
#    (Fable's, or the account's 5-hour or weekly one) would spend credits too: nothing.
#
# Not the plan's name: two Team accounts differ (highness#266). Not a trial call: with extra usage on,
# `claude -p` bills Fable to credits without asking (Claude Code's model-config page). Read live on
# every run, nothing remembered: the read is free, and a remembered answer outlives an account switch
# or a spent window (highness#390). Seam: HI_BUDGET_RESPONSE (account-health.sh).
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
m=$(bash "$here/config.sh" get --user .reflect.model 2>/dev/null) || m=''
case "$m" in inherit) exit 0 ;; ?*) printf '%s\n' "$m"; exit 0 ;; esac

# A config file that does not parse may say `inherit`.
while IFS= read -r f; do
  [ -z "$f" ] || jq -e . "$f" >/dev/null 2>&1 || exit 0
done <<EOF
$(bash "$here/config.sh" files --user 2>/dev/null)
EOF

# On an API key or another provider the session does not run on the account the figures are of.
[ -z "${ANTHROPIC_API_KEY:-}${ANTHROPIC_AUTH_TOKEN:-}${ANTHROPIC_BASE_URL:-}${CLAUDE_CODE_OAUTH_TOKEN:-}" ] || exit 0
[ -z "${CLAUDE_CODE_USE_BEDROCK:-}${CLAUDE_CODE_USE_VERTEX:-}${CLAUDE_CODE_USE_FOUNDRY:-}" ] || exit 0

. "$here/account-health.sh" 2>/dev/null || exit 0
ah_fetch "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" 2>/dev/null
[ "$AH_CODE" = 200 ] || exit 0
printf '%s' "$AH_BODY" | jq -e '
  [.limits[] | select(.kind != "weekly_scoped" or (.scope_key == "fable" and .scope.surface == null))]
  | any(.[]; .kind == "weekly_scoped")
    and all(.[]; (.percent | type) == "number" and .percent < 100)' >/dev/null 2>&1 && printf 'fable\n'
exit 0
