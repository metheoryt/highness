# own-command.sh — a team's own script in place of a backend: the command template a verb of forge.sh
# or tracker.sh may be given in the config (`forge.commands.<verb>`, `tracker.commands.<verb>`).
# Sourced, never run.
#
# The sourcing script sets CONFIG (config.sh), NAMED (not empty when its caller named the root) and
# OWN_MAP (`forge` or `tracker`).
#   own_template <verb>   the template as configured; exit 1 when there is none that counts
#   q <value>             the value as one shell word
#
# A clone's own committed file does not count unless the caller named that root: the cwd may be any
# clone, and its file would run a command of its choosing. The person's file and an umbrella's team
# file always count.

own_template() { # <verb>
  local p=".$OWN_MAP.commands.$1 | strings" t
  if [ -n "$NAMED" ] || bash "$CONFIG" trusted 2>/dev/null; then
    bash "$CONFIG" get "$p" 2>/dev/null; return
  fi
  t=$(bash "$CONFIG" get --personal "$p" 2>/dev/null) && { printf '%s\n' "$t"; return 0; }
  ! bash "$CONFIG" get "$p" >/dev/null 2>&1 \
    || printf '%s: %s.commands.%s in this clone'"'"'s own .claude/highness.json is left out (name the root with --root to use it)\n' "$OWN_MAP" "$OWN_MAP" "$1" >&2
  return 1
}
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
