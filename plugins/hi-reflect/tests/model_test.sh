#!/usr/bin/env bash
# hi-reflect lib/model.sh: the designer's model follows the person's override, else the account's
# plan (fable only on a plan that includes it), and any doubt gives the session's model (no output).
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
plan claude_team;       is 'team plan gives fable' fable
plan claude_enterprise; is 'enterprise plan gives fable' fable
plan claude_pro;        is 'pro plan gives the session model' ''
plan claude_max;        is 'an unmeasured plan gives the session model' ''
echo '{}' > "$T/ccd/.claude.json";   is 'no plan key gives the session model' ''
echo 'not json' > "$T/ccd/.claude.json"; is 'invalid .claude.json gives the session model' ''
rm -f "$T/ccd/.claude.json";         is 'no .claude.json gives the session model' ''

plan claude_pro;  user '{"reflect":{"model":"opus"}}';    is 'override wins on pro' opus
plan claude_team; user '{"reflect":{"model":"sonnet"}}';  is 'override wins on team' sonnet
plan claude_team; user '{"reflect":{"model":"inherit"}}'; is 'inherit on team gives the session model' ''

# The config dir: CLAUDE_CONFIG_DIR, else $HOME.
user '{}'; rm -f "$T/ccd/.claude.json"
printf '{"oauthAccount":{"organizationType":"claude_team"}}\n' > "$T/home/.claude.json"
got=$(HOME="$T/home" HIGHNESS_CONFIG="$CFG" XDG_CONFIG_HOME="$T/home" env -u CLAUDE_CONFIG_DIR bash "$M")
[ "$got" = fable ] && ok 'no CLAUDE_CONFIG_DIR reads $HOME/.claude.json' || fail "no CLAUDE_CONFIG_DIR: got '$got'"
plan claude_pro; is 'CLAUDE_CONFIG_DIR beats $HOME' ''
exit $rc
