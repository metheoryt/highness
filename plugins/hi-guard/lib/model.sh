#!/usr/bin/env bash
# model.sh — the model /hi:reflect runs its designer on. Prints a model name, or nothing
# for the session's model. Never fails.
#
# 1. The person's reflect.model in their own file (config.sh get --user) wins; `inherit` means the
#    session's model.
# 2. Unset: `opus`. In a blind comparison on six past problems its designs ranked above Fable's in
#    every one and cost about a quarter less (highness#391, highness#496).
#
# The same on a subscription, an API key, a gateway or another provider: Claude Code resolves the
# alias on each. Where the account cannot use Opus the call ends with an error, and the skill makes
# it again on the session's model.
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

printf 'opus\n'
