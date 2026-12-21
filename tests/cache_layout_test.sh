#!/usr/bin/env bash
# Each plugin runs alone in the plugin cache's layout, where it sits under its own version folder
# (cache/<marketplace>/<plugin>/<version>) with no sibling plugin beside it (highness#252, #336,
# #344): every plugin carries all of lib/, so its scripts reach their peers inside its own root.
# Run from such a layout with no `claude` on PATH: crew.sh trust and release, threads-read.sh relay,
# hi-crew's hi-guard probe (only where hi-guard is enabled) and hi-crew's meet.sh prefs.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

unset HI_WT_SH HI_ORCA_SH HI_REGISTER_SH HI_JOB_SH HI_PREFS HI_GUARD HI_CLAUDE ORCA_CLI_COMMAND
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg"
export WT_LOG="$T/wt.log"
V=$(jq -r .version "$ROOT/plugins/hi-crew/.claude-plugin/plugin.json")

# PATH without claude: links to the tools the scripts run.
mkdir -p "$T/bin"
for c in bash sh jq git sed awk grep sort tail cut tr basename dirname head cat mkdir mktemp rm mv cp \
         ls date wc printf env find tee paste uname id sleep touch ln chmod readlink cmp diff od; do
  p=$(command -v "$c" 2>/dev/null) && case "$p" in /*) ln -s "$p" "$T/bin/$c" ;; esac
done
export PATH="$T/bin"
check 'no claude on PATH' "$(command -v claude || echo none)" none

# install <plugin> <cache>: the plugin alone under <cache>/highness/<plugin>/<version>, its wt.sh a
# fake that logs which copy ran and answers like wt.sh does.
install() {
  local d="$2/highness/$1/$V"
  mkdir -p "$d"; cp -R "$ROOT/plugins/$1/." "$d/"
  cat >"$d/lib/wt.sh" <<EOF
#!/bin/sh
printf '%s %s\n' "$1" "\$*" >>"\$WT_LOG"
case " \$* " in
  *' trust '*) printf 'trusted\t%s\tcfg\n' "\$2" ;;
  *' dispatch '*) printf 'sid\tsend\tterm_1\n' ;;
esac
exit 0
EOF
  printf '%s\n' "$d"
}
git init -q "$T/repo"; git -C "$T/repo" commit -q --allow-empty -m init
REPO=$(cd "$T/repo" && pwd -P)

# --- every plugin alone: nothing beside it in its cache
for p in hi hi-space hi-crew hi-docs hi-guard hi-review hi-threads; do
  d=$(install "$p" "$T/alone-$p")
  check "$p alone: the whole lib/" "$(cd "$d/lib" && find . -type f | sort | tr '\n' ' ')" "$(cd "$ROOT/lib" && find . -type f | sort | tr '\n' ' ')"
done

# --- crew.sh trust and release, from hi-crew alone: its own wt.sh
C=$(cd "$T/alone-hi-crew/highness/hi-crew/$V" && pwd)
: >"$WT_LOG"
out=$(bash "$C/lib/crew.sh" trust "$T/repo" --config-dir "$T/cfg" 2>"$T/err"); rc=$?
check 'trust: exit 0' "$rc|$(cat "$T/err")" '0|'
check 'trust: the row from wt.sh' "$(printf '%s' "$out" | cut -f1)" trusted
check 'trust: hi-crew'"'"'s own wt.sh ran' "$(cut -d' ' -f1 "$WT_LOG" | sort -u)" hi-crew
mkdir -p "$T/ws" "$T/repo/.claude"
printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"}}' >"$T/repo/.claude/highness.local.json"
printf '{"state":"merged"}\n' >"$T/repo/state.json"
bash "$C/lib/crew.sh" record K-1 "{\"pr\":\"https://github.com/a/b/pull/1\",\"workspace\":\"$T/ws\",\"root\":\"$REPO\"}" \
  || no 'record from the cache layout'
: >"$WT_LOG"
bash "$C/lib/crew.sh" release K-1 >/dev/null 2>"$T/err"; rc=$?
check 'release: exit 0' "$rc|$(cat "$T/err")" '0|'
check 'release: its own wt.sh ran remove-if-safe' "$(cat "$WT_LOG")" "hi-crew --repo $T/ws remove-if-safe $T/ws"

# --- threads-read.sh relay, from hi-threads alone
printf 'Decided.\n' >"$T/brief.md"
: >"$WT_LOG"
out=$(HI_SESSIONS_DIRS='' bash "$T/alone-hi-threads/highness/hi-threads/$V/lib/threads-read.sh" relay "$T/repo" sid "$T/brief.md" 2>"$T/err"); rc=$?
check 'relay: sent, exit 0' "$(printf '%s' "$out" | cut -f1)|$rc" 'sent|0'
check 'relay: hi-threads'"'"'s own wt.sh ran' "$(cut -d' ' -f1 "$WT_LOG" | sort -u)" hi-threads

# --- meet.sh prefs, from hi-crew alone (highness#336, #457): its own prefs.sh, no claude needed
H=$(cd "$T/alone-hi-crew/highness/hi-crew/$V" && pwd -P)
check 'meet prefs: hi-crew'"'"'s own prefs.sh' "$(bash "$H/lib/meet.sh" prefs 2>&1)" "$H/lib/prefs.sh"
check 'meet prefs: HI_PREFS still wins' "$(HI_PREFS="$T/alone-hi/highness/hi/$V/lib/prefs.sh" bash "$H/lib/meet.sh" prefs 2>&1)" "$(cd "$T/alone-hi/highness/hi/$V/lib" && pwd -P)/prefs.sh"

# --- the hi-guard probe, from hi-crew alone: its own guard.sh, only where hi-guard is enabled
fake_claude() { # <hi-guard enabled: true|false|absent>
  local list='[]'
  [ "$1" = absent ] || list="[{\"id\":\"hi-guard@highness\",\"enabled\":$1}]"
  printf '#!/bin/sh\nprintf %%s %s\n' "'$list'" >"$T/claude-$1"; chmod +x "$T/claude-$1"
}
guard() { (HERE="$C/lib"; . "$C/lib/hi-lib.sh"; . "$C/lib/action.sh"; act_guard_path) 2>/dev/null; }
for e in true false absent; do fake_claude $e; done
check 'guard probe: hi-guard enabled, its own guard.sh' "$(HI_CLAUDE="$T/claude-true" guard)" "$C/lib/guard.sh"
check 'guard probe: hi-guard disabled, none' "$(HI_CLAUDE="$T/claude-false" guard; echo "rc=$?")" 'rc=1'
check 'guard probe: hi-guard not installed, none' "$(HI_CLAUDE="$T/claude-absent" guard; echo "rc=$?")" 'rc=1'
check 'guard probe: no claude (unknown), its own guard.sh' "$(guard)" "$C/lib/guard.sh"

exit $fail
