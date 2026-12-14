#!/usr/bin/env bash
# hi-crew and hi-threads find hi's scripts in the plugin cache's layout, where each plugin sits
# under its own version folder (cache/<marketplace>/<plugin>/<version>), or under a commit sha when
# it declared none, never at ../../hi (highness#252). hi at this copy's own version wins over a
# higher one; with none at its version, the highest. crew.sh trust and release, and threads-read.sh
# relay, run from such a layout and reach hi's wt.sh.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

unset HI_WT_SH HI_ORCA_SH HI_REGISTER_SH HI_JOB_SH ORCA_CLI_COMMAND
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg"
export WT_LOG="$T/wt.log"
M="$T/cache/highness"
SHA=1ca8f674c559
V=$(jq -r .version "$ROOT/plugins/hi-crew/.claude-plugin/plugin.json")

# hi at three versions, its wt.sh a fake that logs which version ran and answers like wt.sh does.
for v in 0.0.9 "$V" 99.0.0; do
  mkdir -p "$M/hi/$v"; cp -R "$ROOT/plugins/hi/." "$M/hi/$v/"
  cat >"$M/hi/$v/lib/wt.sh" <<EOF
#!/bin/sh
printf '%s %s\n' "$v" "\$*" >>"\$WT_LOG"
case " \$* " in
  *' trust '*) printf 'trusted\t%s\tcfg\n' "\$2" ;;
  *' dispatch '*) printf 'sid\tsend\tterm_1\n' ;;
esac
exit 0
EOF
done
for p in hi-crew hi-threads; do
  for d in "$V" "$SHA"; do mkdir -p "$M/$p/$d"; cp -R "$ROOT/plugins/$p/." "$M/$p/$d/"; done
  # The cache keeps a plugin under a sha only when it declares no version.
  jq 'del(.version)' "$ROOT/plugins/$p/.claude-plugin/plugin.json" >"$M/$p/$SHA/.claude-plugin/plugin.json"
done
git init -q "$T/repo"; git -C "$T/repo" commit -q --allow-empty -m init
REPO=$(cd "$T/repo" && pwd -P)
ran() { cut -d' ' -f1 "$WT_LOG" 2>/dev/null | sort -u | tr '\n' ' '; }

# --- the resolver itself: same version first, else the highest; an override is used as given
L="$M/hi-crew/$V/lib"
check 'hi_lib: hi at the same version' "$(. "$L/hi-lib.sh"; hi_lib wt.sh)" "$M/hi/$V/lib/wt.sh"
check 'hi_lib: from a sha folder, the highest version' "$(. "$M/hi-crew/$SHA/lib/hi-lib.sh"; hi_lib wt.sh)" "$M/hi/99.0.0/lib/wt.sh"
check 'hi_lib: the repo layout first' "$(. "$ROOT/plugins/hi-crew/lib/hi-lib.sh"; hi_lib wt.sh)" "$ROOT/plugins/hi/lib/wt.sh"
check 'hi_lib: a file hi lacks is not found' "$(. "$L/hi-lib.sh"; hi_lib nope.sh >/dev/null; echo "rc=$?")" 'rc=1'

# --- crew.sh trust, from hi-crew at its version: hi's wt.sh at that version
: >"$WT_LOG"
out=$(bash "$L/crew.sh" trust "$T/repo" --config-dir "$T/cfg" 2>"$T/err"); rc=$?
check 'trust: hi found in the cache (exit 0)' "$rc" 0
check 'trust: the row from wt.sh' "$(printf '%s' "$out" | cut -f1)" trusted
check 'trust: hi at the same version ran' "$(ran)" "$V "

# --- crew.sh release, from hi-crew under a sha: the highest hi
mkdir -p "$T/ws" "$T/repo/.claude"
printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"}}' >"$T/repo/.claude/highness.json"
printf '{"state":"merged"}\n' >"$T/repo/state.json"
bash "$M/hi-crew/$SHA/lib/crew.sh" record K-1 "{\"pr\":\"https://github.com/a/b/pull/1\",\"workspace\":\"$T/ws\",\"root\":\"$REPO\"}" \
  || no 'record from the cache layout'
: >"$WT_LOG"
bash "$M/hi-crew/$SHA/lib/crew.sh" release K-1 >/dev/null 2>"$T/err"; rc=$?
check 'release: hi found in the cache (exit 0)' "$rc|$(cat "$T/err")" '0|'
check 'release: the highest hi ran remove-if-safe' "$(cat "$WT_LOG")" "99.0.0 --repo $T/ws remove-if-safe $T/ws"

# --- threads-read.sh relay, from hi-threads at its version
printf 'Decided.\n' >"$T/brief.md"
: >"$WT_LOG"
out=$(HI_SESSIONS_DIRS='' bash "$M/hi-threads/$V/lib/threads-read.sh" relay "$T/repo" sid "$T/brief.md" 2>"$T/err"); rc=$?
check 'relay: hi found in the cache (sent, exit 0)' "$(printf '%s' "$out" | cut -f1)|$rc" 'sent|0'
check 'relay: hi at the same version ran' "$(ran)" "$V "

# --- hi's meet.sh prefs finds hi-crew's prefs.sh in the cache (highness#336): hi-crew at hi's own
# version first, else the highest; never `claude plugin list` while hi-crew sits in the cache.
for v in 0.0.9 99.0.0; do mkdir -p "$M/hi-crew/$v/lib"; : >"$M/hi-crew/$v/lib/prefs.sh"; done
mkdir -p "$M/hi/$SHA"; cp -R "$ROOT/plugins/hi/." "$M/hi/$SHA/"
jq 'del(.version)' "$ROOT/plugins/hi/.claude-plugin/plugin.json" >"$M/hi/$SHA/.claude-plugin/plugin.json"
# PATH without claude: the tools meet.sh runs, and a `claude` that logs if it is ever called.
mkdir -p "$T/bin"
for c in bash sh jq sed sort tail cut tr basename dirname head cat mkdir; do
  ln -s "$(command -v "$c")" "$T/bin/$c"
done
NOCLAUDE="$T/bin"
unset HI_PREFS HI_CLAUDE
prefs() { PATH="$NOCLAUDE" bash "$1/lib/meet.sh" prefs 2>"$T/err"; }
PH=$(cd "$M" && pwd -P)
check 'meet prefs: no claude on PATH' "$(PATH="$NOCLAUDE" command -v claude || echo none)" none
check 'meet prefs: hi-crew at hi'"'"'s version' "$(prefs "$M/hi/$V")" "$PH/hi-crew/$V/lib/prefs.sh"
check 'meet prefs: from hi under a sha, the highest hi-crew' "$(prefs "$M/hi/$SHA")" "$PH/hi-crew/99.0.0/lib/prefs.sh"
check 'meet prefs: HI_PREFS still wins over the cache' "$(HI_PREFS="$M/hi-crew/0.0.9/lib/prefs.sh" prefs "$M/hi/$V")" "$PH/hi-crew/0.0.9/lib/prefs.sh"
check 'hi_lib <plugin> <file>: hi-crew at the same version' "$(. "$M/hi/$V/lib/hi-lib.sh"; hi_lib hi-crew prefs.sh)" "$M/hi-crew/$V/lib/prefs.sh"
check 'hi_lib <plugin> <file>: a plugin not there is not found' "$(. "$M/hi/$V/lib/hi-lib.sh"; hi_lib hi-nope prefs.sh >/dev/null; echo "rc=$?")" 'rc=1'
# No hi-crew in the cache: meet.sh still falls back to `claude plugin list` (HI_CLAUDE).
rm -rf "$M/hi-crew"
printf '#!/bin/sh\nprintf "[{\\"id\\":\\"hi-crew@x\\",\\"installPath\\":\\"%s\\"}]\\n"\n' "$ROOT/plugins/hi-crew" >"$T/fake-claude"
chmod +x "$T/fake-claude"
check 'meet prefs: no hi-crew in the cache, claude plugin list' \
  "$(HI_CLAUDE="$T/fake-claude" PATH="$NOCLAUDE" bash "$M/hi/$V/lib/meet.sh" prefs 2>&1)" "$ROOT/plugins/hi-crew/lib/prefs.sh"

exit $fail
