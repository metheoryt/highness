# hi-lib.sh — what lets several copies of highness share one box. Sourced, never run.
#
# Every plugin carries the whole of lib/ (tests/sync-lib.sh), so a script reaches its peers as
# $HERE/<file>, at its own version, in every layout; nothing here locates another plugin.
#
# A box can run several copies of highness at once, all sharing one state dir: a session keeps
# the version it started with until it restarts, however long it lives (across an account switch
# too), and a project-scope pin (a repo that enables the plugin in its .claude/settings.json) stays
# at its version when the marketplace updates. So:
#
#   hi_state_format    the state dir's format against HI_STATE_FORMAT, the one this copy knows. A
#                      state at a higher format was written by a newer copy: say to restart the
#                      session (and, for a project pin, how to update the pin), and exit 1, so
#                      the caller stops
#                      rather than misread it (an older copy once reported "no open facts" for
#                      tickets a newer one had moved into the register). Absent or lower: this
#                      copy's format is written there.
#   hi_plugin_enabled <plugin>
#                      whether the person has that highness plugin enabled, for what needs more
#                      than its scripts (its hooks, its consent: hi-guard's probe, hi's deep review
#                      needing hi-crew's hooks). Exit 0 enabled, 1 not installed or disabled, 2
#                      unknown (no `claude`, or `claude plugin list --json` failed). HI_CLAUDE: the
#                      claude binary. A yes or no only: never a path to that plugin's files.
#
#   timed <seconds> <command...>
#                      the command's exit status, or 124 once it ran too long; it and what it
#                      started are then killed, as they are when the script that called it is gone.
#                      No `timeout` on macOS.
#
# Bump HI_STATE_FORMAT with any change to the state's shape, together with what moves the old
# shape to the new one. Any script may raise it first, so what moves the shape never asks it.
# 2 (highness#442): a register entry that was a `small-item` is a `pointer`; register.sh reads the
# old word as the new one (its FOLD) and rewrites no file for it. bash 3.2, BSD tools.
# 3 (highness#448): a register entry that was a `goal` with a `bar` and no `done_criterion` (a
# standing goal) is a `direction`, the inbox among them; register.sh's FOLD reads it so, the same way.

HL_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HI_STATE_FORMAT=3

# _hl_field <name>: a string field of this plugin's plugin.json, without jq (hooks run this too).
_hl_field() {
  sed -n "s/^[[:space:]]*\"$1\":[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$HL_HERE/../.claude-plugin/plugin.json" 2>/dev/null | sed -n 1p
}

# hi_claim <notice> <session id>: whether this caller is the first to speak <notice> in that
# session, for a SessionStart notice that several plugins register and one session hears once.
# The claim is $state/<notice>/<session id>, an atomic mkdir; claims older than two days go. Exit 0
# when this caller claimed it, or when there is no usable id (said rather than lost); 1 when
# another copy already claimed it.
hi_claim() {
  local d
  case "$2" in ''|*[!A-Za-z0-9_-]*) return 0 ;; esac
  case "$1" in ''|*[!A-Za-z0-9_-]*) return 0 ;; esac
  d="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/$1"
  mkdir -p "$d" 2>/dev/null && find "$d" -mindepth 1 -maxdepth 1 -type d -mtime +2 -exec rmdir {} + 2>/dev/null
  mkdir "$d/$2" 2>/dev/null && return 0
  [ -d "$d/$2" ] && return 1
  return 0
}

hi_plugin_enabled() {
  local out
  command -v jq >/dev/null 2>&1 || return 2
  out=$("${HI_CLAUDE:-claude}" plugin list --json 2>/dev/null) || return 2
  out=$(printf '%s' "$out" | jq -r --arg p "$1@" \
    'if type == "array" then any(.[]; ((.id // "") | startswith($p)) and .enabled != false) else "?" end' 2>/dev/null)
  case "$out" in true) return 0 ;; false) return 1 ;; *) return 2 ;; esac
}

timed() {
  local s=$1 p rc late; shift
  late=$(mktemp "${TMPDIR:-/tmp}/hi-timed.XXXXXX") || return 1
  # <&0: inside $(…) bash gives a background command no stdin, job control or not.
  set -m; "$@" <&0 & p=$!
  # The one that watches the clock has a group of its own too: it outlives a caller killed with its group.
  (i=0; while [ "$i" -lt "$s" ] && kill -0 "$$" 2>/dev/null; do sleep 1; kill -0 "$p" 2>/dev/null || exit 0; i=$((i + 1)); done
   if kill -0 "$$" 2>/dev/null; then echo late >"$late"; else rm -f "$late"; fi
   kill -TERM -- "-$p"; sleep 2; kill -KILL -- "-$p") </dev/null >/dev/null 2>&1 &
  set +m
  wait "$p" 2>/dev/null; rc=$?
  [ ! -s "$late" ] || rc=124
  rm -f "$late"
  return "$rc"
}

# _hl_pin: when this copy runs from a project or local pin (installed_plugins.json beside the cache
# it sits in lists its path under that scope), the line that updates that pin: a marketplace update
# never moves one, so a restart alone would load the same old copy again. Silent otherwise.
_hl_pin() {
  local cfg me id scope pp ip
  case "$HL_HERE" in */plugins/cache/*) cfg=${HL_HERE%%/plugins/cache/*} ;; *) return 0 ;; esac
  command -v jq >/dev/null 2>&1 && [ -f "$cfg/plugins/installed_plugins.json" ] || return 0
  me=$(cd "$HL_HERE/.." && pwd -P)
  jq -r '.plugins // {} | to_entries[] | .key as $k | .value[]?
      | select(.scope == "project" or .scope == "local")
      | [$k, .scope, (.projectPath // ""), (.installPath // "")] | @tsv' \
      "$cfg/plugins/installed_plugins.json" 2>/dev/null |
  while IFS="$(printf '\t')" read -r id scope pp ip; do
    [ -d "$ip" ] && [ "$(cd "$ip" && pwd -P)" = "$me" ] || continue
    printf "highness: this copy is %s's %s-scope pin of %s, which a marketplace update does not move; update it: cd '%s' && claude plugin update %s --scope %s\n" \
      "$pp" "$scope" "$id" "$pp" "$id" "$scope"
  done
  return 0
}

hi_state_format() {
  local s="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}" n cfg tmp
  n=$(head -1 "$s/FORMAT" 2>/dev/null | tr -d ' \r')
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  if [ "$n" -gt "$HI_STATE_FORMAT" ]; then
    printf 'highness: %s/FORMAT says %s, written by a newer highness than this session runs (%s %s, which knows format %s, from %s); it stops rather than misread the state. Restart this Claude Code session to load the newer highness.\n' \
      "$s" "$n" "$(_hl_field name)" "$(_hl_field version)" "$HI_STATE_FORMAT" "$(cd "$HL_HERE/.." && pwd)" >&2
    _hl_pin >&2
    return 1
  fi
  if [ "$n" -lt "$HI_STATE_FORMAT" ]; then
    tmp="$s/FORMAT.tmp.$$"
    { mkdir -p "$s" && printf '%s\n' "$HI_STATE_FORMAT" >"$tmp" && mv "$tmp" "$s/FORMAT"; } 2>/dev/null || rm -f "$tmp" 2>/dev/null
  fi
  return 0
}
