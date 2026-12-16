#!/usr/bin/env bash
# model.sh — the model /hi:reflect runs its designer on. Prints a model name, or nothing
# for the session's model. Never fails: any doubt prints nothing.
#
# It is the person's choice: reflect.model in their own file (config.sh get --user), `inherit`
# meaning the session's, as unset does. Never guessed from the account's plan: two Team accounts
# differ in whether Fable is included (highness#266), and where it is not, Claude Code answers with an
# error or with a blocking dialog, which an unattended worker sits on until a person answers.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
m=$(bash "$here/config.sh" get --user .reflect.model 2>/dev/null) || m=''
case "$m" in ''|inherit) ;; *) printf '%s\n' "$m" ;; esac
exit 0
