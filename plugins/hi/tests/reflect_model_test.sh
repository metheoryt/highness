#!/usr/bin/env bash
# hi:reflect lib/model.sh: the person's reflect.model wins; else opus, whatever the session runs on
# (highness#496). A config that does not parse gives the session's model (no output).
# bash 3.2 compatible.
set -uo pipefail
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
M="$PLUGIN/lib/model.sh"
rc=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; rc=1; }

T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/ccd" "$T/home"
CFG="$T/highness.json"
unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL CLAUDE_CODE_OAUTH_TOKEN \
  CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY

user()  { printf '%s\n' "$1" > "$CFG"; }
run()   { HOME="$T/home" CLAUDE_CONFIG_DIR="$T/ccd" HIGHNESS_CONFIG="$CFG" XDG_CONFIG_HOME="$T/home" \
            XDG_STATE_HOME="$T/state" bash "$M" 2>&1; }
is()    { got=$(run); r=$?; if [ "$r" = 0 ] && [ "$got" = "$2" ]; then ok "$1"; else fail "$1 (got '$got', exit $r, want '$2')"; fi; }

is 'no config file at all: opus' opus
user '{}'; is 'no reflect.model: opus' opus

for v in ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL CLAUDE_CODE_OAUTH_TOKEN \
         CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY; do
  export "$v=1"; is "$v set: opus" opus; unset "$v"
done

user '{"reflect":{"model":"fable"}}';   is 'the person names a model: it wins' fable
user '{"reflect":{"model":"inherit"}}'; is 'inherit: the session model' ''
user 'not json'; is 'an unreadable config may hold an inherit: the session model' ''

exit $rc
