# own-command.sh — a command named in the config: the template a verb of forge.sh or tracker.sh may
# be given in place of a backend (`forge.commands.<verb>`, `tracker.commands.<verb>`), the ones
# brief.sh runs (`review.brief.source`, `review.brief.lens`), and crew's, the pulse's and the
# threads check's. Sourced, never run.
#
# The sourcing script sets CONFIG (config.sh) and OWN_MAP (`forge` or `tracker`; for a script that
# only calls own_key, the name its lines start with).
#   own_template <verb>      the template of <OWN_MAP>.commands.<verb>; exit 1 when none counts
#   own_key <key> [<filter>] the same for any dotted key; <filter> (jq, default `strings`) is what
#                            counts as a value, `arrays | tojson` for a list of commands
#   q <value>                the value as one shell word
#
# A command from a repo's shared file (a clone's .claude/highness.json, or an umbrella's) runs once
# the person has accepted that value (accept.sh, highness#437). Until then a run takes the last
# accepted value, else the person's own, else none, and says so on one stderr line; the next attended
# session shows the change (accept.sh hook). The local file and the person's own file never ask.

own_key() { # <key> [<filter>]
  local f=${2:-strings} src team v a out
  src=$(bash "$CONFIG" has ".$1" 2>/dev/null) || src=''
  team=$(bash "$CONFIG" team 2>/dev/null | sed -n 1p) || team=''
  [ -n "$team" ] && [ "$src" = "$team" ] \
    && v=$(jq -c --arg k "$1" 'getpath($k | split("."))' "$team" 2>/dev/null) && [ "$v" != null ] \
    || { bash "$CONFIG" get ".$1 | $f" 2>/dev/null; return; }   # a null in the shared file names none
  bash "$ACCEPT" meet "$1" 2>/dev/null
  a=$(bash "$ACCEPT" value "$1" 2>/dev/null) || a=''
  if [ -n "$a" ] && [ "$a" = "$v" ]; then
    bash "$CONFIG" get ".$1 | $f" 2>/dev/null; return
  fi
  if [ -n "$a" ] && out=$(printf '%s' "$a" | jq -er "$f" 2>/dev/null) && [ -n "$out" ]; then
    printf '%s: %s in %s is not accepted yet, so the last accepted one runs; on the person'"'"'s yes: bash %s accept %s\n' \
      "$OWN_MAP" "$1" "$team" "$ACCEPT" "$1" >&2
    printf '%s\n' "$out"; return 0
  fi
  if out=$(bash "$CONFIG" get --personal ".$1 | $f" 2>/dev/null); then
    printf '%s: %s in %s is not accepted yet, so your own runs; on the person'"'"'s yes: bash %s accept %s\n' \
      "$OWN_MAP" "$1" "$team" "$ACCEPT" "$1" >&2
    printf '%s\n' "$out"; return 0
  fi
  printf '%s: %s in %s is not accepted yet, so none runs; on the person'"'"'s yes: bash %s accept %s\n' \
    "$OWN_MAP" "$1" "$team" "$ACCEPT" "$1" >&2
  return 1
}
own_template() { own_key "$OWN_MAP.commands.$1"; } # <verb>
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
ACCEPT="$(dirname "$CONFIG")/accept.sh"
