# hi-lib.sh — what lets several copies of highness share one box. Sourced, never run.
#
# Edit shared/hi-lib.sh, then copy it into plugins/hi/lib, plugins/hi-crew/lib and
# plugins/hi-threads/lib (tests/config_copies_test.sh checks the copies).
#
# A box can run several copies of highness at once, all sharing one state dir: a session keeps
# the version it started with until it restarts, however long it lives (across an account switch
# too), and a project-scope pin (a repo that enables the plugin in its .claude/settings.json) stays
# at its version when the marketplace updates. Two things keep them from tripping on each other:
#
#   hi_lib <file>      the path of hi's lib/<file> for this copy: the repo or marketplace layout
#                      (plugins/hi beside this plugin), else the plugin cache
#                      (cache/<marketplace>/hi/<version>) at this plugin's own version, else the
#                      highest version there. Not found: exit 1, printing the repo-layout path,
#                      so a caller's "not found at <path>" still reads. A caller's own override
#                      (HI_WT_SH and the like) is the caller's to check first.
#   hi_lib <plugin> <file>
#                      the same for another highness plugin's lib/<file> (hi's meet.sh finds
#                      hi-crew's prefs.sh with `hi_lib hi-crew prefs.sh`).
#   hi_state_format    the state dir's format against HI_STATE_FORMAT, the one this copy knows. A
#                      state at a higher format was written by a newer copy: say to restart the
#                      session (and, for a project pin, how to update the pin), and exit 1, so
#                      the caller stops
#                      rather than misread it (an older copy once reported "no open facts" for
#                      tickets a newer one had moved into the register). Absent or lower: this
#                      copy's format is written there.
#
# Bump HI_STATE_FORMAT with any change to the state's shape, together with what moves the old
# shape to the new one. bash 3.2, BSD tools.

HL_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HI_STATE_FORMAT=1

# _hl_field <name>: a string field of this plugin's plugin.json, without jq (hooks run this too).
_hl_field() {
  sed -n "s/^[[:space:]]*\"$1\":[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$HL_HERE/../.claude-plugin/plugin.json" 2>/dev/null | head -1
}

hi_lib() {
  local p=hi f=$1 v r best=''
  [ $# -ge 2 ] && { p=$1; f=$2; }
  for r in "$HL_HERE/../../$p/lib/$f" "$HL_HERE/../../../$p/$(_hl_field version)/lib/$f"; do
    case "$r" in */"$p"//lib/*) continue ;; esac
    [ -f "$r" ] && { printf '%s/%s\n' "$(cd "$(dirname "$r")" && pwd)" "$f"; return 0; }
  done
  best=$(for r in "$HL_HERE"/../../../"$p"/*/lib/"$f"; do
           [ -f "$r" ] || continue
           v=$(basename "$(dirname "$(dirname "$r")")")
           # A version folder, never a commit sha (no `case` here: bash 3.2 misparses one in $()).
           [ -n "$v" ] && [ -z "$(printf '%s' "$v" | tr -d '0-9.')" ] || continue
           printf '%s\t%s\n' "$v" "$r"
         done | sort -t. -k1,1n -k2,2n -k3,3n | tail -1 | cut -f2)
  [ -n "$best" ] && { printf '%s/%s\n' "$(cd "$(dirname "$best")" && pwd)" "$f"; return 0; }
  printf '%s\n' "$HL_HERE/../../$p/lib/$f"
  return 1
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
