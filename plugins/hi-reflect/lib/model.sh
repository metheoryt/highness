#!/usr/bin/env bash
# model.sh — the model /hi-reflect:reflect runs its designer on. Prints a model name, or nothing
# for the session's model. Never fails: any doubt prints nothing.
#
# 1. reflect.model in the person's own file (config.sh get --user), `inherit` meaning the session's.
# 2. Otherwise `fable` when the Claude account's plan includes Fable, else nothing. On a plan where
#    Fable costs credits Claude Code does not fail the call: it shows a blocking dialog, which an
#    unattended worker sits on until a person answers. So only plans measured to include Fable get it.
#    The plan is .oauthAccount.organizationType in the Claude Code config dir's .claude.json (a file
#    on every OS; the credentials file is in the Keychain on macOS).
set -uo pipefail

# Plans that include Fable with no credits. Add one only once measured on an account of that plan.
FABLE_PLANS='claude_team claude_enterprise'

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if m=$(bash "$here/config.sh" get --user .reflect.model 2>/dev/null) && [ -n "$m" ]; then
  [ "$m" = inherit ] || printf '%s\n' "$m"
  exit 0
fi

plan=$(jq -r '.oauthAccount.organizationType // empty' "${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json" 2>/dev/null) || plan=
for p in $FABLE_PLANS; do
  [ "$plan" = "$p" ] && { echo fable; exit 0; }
done
exit 0
