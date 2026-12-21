# own-command.sh — a team's own command named in the config: the template a verb of forge.sh or
# tracker.sh may be given in place of a backend (`forge.commands.<verb>`, `tracker.commands.<verb>`),
# and the ones brief.sh runs (`review.brief.source`, `review.brief.lens`). Sourced, never run.
#
# The sourcing script sets CONFIG (config.sh), NAMED (not empty when its caller named the root) and
# OWN_MAP (`forge` or `tracker`; for a script that only calls own_key, the name its lines start with).
#   own_template <verb>      the template of <OWN_MAP>.commands.<verb>; exit 1 when none counts
#   own_key <key> <remedy> [<filter>]
#                            the same for any dotted key; <remedy> ends the line that says a
#                            clone's command was left out; <filter> (jq, default `strings`) is
#                            what counts as a value, `arrays | tojson` for a list of commands
#   q <value>                the value as one shell word
#
# A clone's own committed file does not count unless the caller named that root: the cwd may be any
# clone, and its file would run a command of its choosing. The person's file always counts, and so
# does the team file of an umbrella they name (`umbrellas`, config.sh). One they do not name is left
# out like a clone's, and the line says how to name it, also when a command of theirs runs instead.

own_key() { # <key> <remedy> [<filter>]
  local p=".$1 | ${3:-strings}" t how rc=0
  [ -n "$NAMED" ] || how=$(bash "$CONFIG" trusted 2>/dev/null) || rc=$?
  if [ "$rc" = 0 ]; then bash "$CONFIG" get "$p" 2>/dev/null; return; fi
  if [ "$rc" = 3 ] && t=$(bash "$CONFIG" get "$p" 2>/dev/null) \
      && [ "$t" != "$(bash "$CONFIG" get --personal "$p" 2>/dev/null)" ]; then
    printf '%s: %s in the team file is left out: %s\n' "$OWN_MAP" "$1" "$how" >&2
  fi
  t=$(bash "$CONFIG" get --personal "$p" 2>/dev/null) && { printf '%s\n' "$t"; return 0; }
  [ "$rc" != 3 ] || return 1
  ! bash "$CONFIG" get "$p" >/dev/null 2>&1 \
    || printf '%s: %s in this clone'"'"'s own .claude/highness.json is left out (%s)\n' "$OWN_MAP" "$1" "$2" >&2
  return 1
}
own_template() { own_key "$OWN_MAP.commands.$1" 'name the root with --root to use it'; } # <verb>
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
