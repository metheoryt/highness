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
  local f=${2:-strings} lf team v a h out yes
  # Each file is read on its own, so the value that runs is the one that was checked: a local value
  # the filter drops (a null, a wrong type) decides nothing, and the shared one still has to be
  # accepted (highness#612).
  lf=$(bash "$CONFIG" local 2>/dev/null) || lf=''
  [ -n "$lf" ] && v=$(jq -c ".$1" "$lf" 2>/dev/null) && _own_value "$v" "$f" && return 0
  team=$(bash "$CONFIG" team 2>/dev/null | sed -n 1p) || team=''
  [ -n "$team" ] \
    && v=$(jq -c --arg k "$1" 'getpath($k | split("."))' "$team" 2>/dev/null) && [ -n "$v" ] && [ "$v" != null ] \
    || { bash "$CONFIG" get --personal ".$1 | $f" 2>/dev/null; return; }   # a null in the shared file names none
  # The value read above is the one asked about and the one that runs.
  if h=$(bash "$ACCEPT" meet "$1" "$v" 2>/dev/null); then
    _own_value "$v" "$f" || bash "$CONFIG" get --personal ".$1 | $f" 2>/dev/null; return
  fi
  a=$(bash "$ACCEPT" value "$1" 2>/dev/null) || a=''
  # The line names the shared file's directory: run anywhere, it accepts there and nowhere else. It
  # names the value too, and shows it: what the person says yes to (highness#613).
  yes="on the person's yes: bash $(q "$ACCEPT") --root $(q "${team%/.claude/highness.json}") accept $1=$h (the value: $v)"
  if [ -n "$a" ] && out=$(printf '%s' "$a" | jq -er "$f" 2>/dev/null) && [ -n "$out" ]; then
    printf '%s: %s in %s is not accepted yet, so the last accepted one runs; %s\n' "$OWN_MAP" "$1" "$team" "$yes" >&2
    printf '%s\n' "$out"; return 0
  fi
  if out=$(bash "$CONFIG" get --personal ".$1 | $f" 2>/dev/null); then
    printf '%s: %s in %s is not accepted yet, so your own runs; %s\n' "$OWN_MAP" "$1" "$team" "$yes" >&2
    printf '%s\n' "$out"; return 0
  fi
  printf '%s: %s in %s is not accepted yet, so none runs; %s\n' "$OWN_MAP" "$1" "$team" "$yes" >&2
  return 1
}
_own_value() { # <json> <filter>: what the filter keeps of it, an empty value too; exit 1 when nothing
  printf '%s' "$1" | jq -r "[$2 | select(. != null)] | if length == 0 then error(\"unset\") else .[] end" 2>/dev/null
}
own_template() { own_key "$OWN_MAP.commands.$1"; } # <verb>
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
ACCEPT="$(dirname "$CONFIG")/accept.sh"
