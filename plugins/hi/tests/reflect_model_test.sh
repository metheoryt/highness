#!/usr/bin/env bash
# hi:reflect lib/model.sh: the designer's model is the person's reflect.model, never a guess from the
# account's plan (highness#266); unset or any doubt gives the session's model (no output).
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

plan()  { printf '{"oauthAccount":{"organizationType":"%s"}}\n' "$1" > "$T/ccd/.claude.json"; }
user()  { printf '%s\n' "$1" > "$CFG"; }
run()   { HOME="$T/home" CLAUDE_CONFIG_DIR="$T/ccd" HIGHNESS_CONFIG="$CFG" XDG_CONFIG_HOME="$T/home" bash "$M"; }
is()    { got=$(run); r=$?; if [ "$r" = 0 ] && [ "$got" = "$2" ]; then ok "$1"; else fail "$1 (got '$got', exit $r, want '$2')"; fi; }

user '{}'
plan claude_team;       is 'a team plan alone gives the session model' ''
plan claude_enterprise; is 'an enterprise plan alone gives the session model' ''
plan claude_pro;        is 'pro plan gives the session model' ''
rm -f "$T/ccd/.claude.json";         is 'no .claude.json gives the session model' ''

plan claude_pro;  user '{"reflect":{"model":"opus"}}';    is 'the person names a model' opus
plan claude_team; user '{"reflect":{"model":"fable"}}';   is 'the person opts in to fable' fable
plan claude_team; user '{"reflect":{"model":"inherit"}}'; is 'inherit on team gives the session model' ''

user 'not json'; is 'an unreadable config gives the session model' ''
exit $rc
