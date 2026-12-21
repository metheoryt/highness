#!/usr/bin/env bash
# Nothing private leaks into a public repo: owner, companies, hosts, private paths; and the
# us plugin highness was extracted from is never referenced (highness never depends on it).
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAT='pagapay|jared|\boleg\b|\bcharlie\b|\bsierra\b|\bromeo\b|\balisa\b|\bMaxim\b|cyphy|qaz-code|personality/|0ccfa30e|paga\.team|thepureapp|\bpure\b|\bPure\b|backend-api|\bCFT-[0-9]|metheoryt/us\b|\$HOME/my/|~/my/|/Users/me\b|~/machines|\$HOME/machines|\bg15\b|\bg16\b|\bxps\b|\bus:[a-z]|asks\.sh|journal\.sh|profile\.sh|Romanyuk|romanyuk'
hits=$(cd "$ROOT" && git ls-files -co --exclude-standard | grep -v -E '^tests/conventions_test\.sh$' | while IFS= read -r f; do [ -f "$f" ] && grep -nHE "$PAT" "$f"; done)
# Self-check: the grep in use must understand the pattern (\b, alternation), or the scan passes vacuously.
probe=$(printf 'see backend-api\nStatus: ok\nrun /us:review\n' | grep -cE "$PAT")
[ "$probe" = 2 ] || { echo "  FAIL self-check: the pattern matched $probe of 2 known-bad lines (grep: $(command -v grep))"; exit 1; }
if [ -n "$hits" ]; then printf '  FAIL private names:\n%s\n' "$hits" | head -60; exit 1; fi
echo '  ok   no private names'

# A script reaches only files inside its own plugin root (highness#344): every plugin carries all
# of lib/, so nothing in lib, a skill, a reference, a hook or an agent climbs out of the plugin
# (../.., <root>/../, ../<a sibling plugin>). The plugin cache keeps each plugin alone. Nor does a
# script read its plugin's reference/ or skills/ (lib/../reference): only the plugin that owns
# them has them, while every plugin carries the script; what a script reads lives in lib/.
CLIMB='\.\./\.\.|(PLUGIN|PLUGIN_ROOT)[}"]*/\.\./|\.\./(hi|hi-space|hi-crew|hi-guard|hi-threads)(/|\b)|HERE[}"]*/\.\./(reference|skills|hooks|agents|commands)/'
probe=$(printf 'x="$HERE/../../hi/lib/wt.sh"\nC=$PLUGIN/../hi-crew/lib/crew.sh\nT="$HERE/../reference/x.md"\nv="$HL_HERE/../.claude-plugin/plugin.json"\n' | grep -cE "$CLIMB")
[ "$probe" = 3 ] || { echo "  FAIL self-check: the climb pattern matched $probe lines, want the 3 known-bad of 4"; exit 1; }
hits=$(cd "$ROOT" && for d in lib plugins/*/lib plugins/*/skills plugins/*/reference plugins/*/hooks plugins/*/agents plugins/*/commands; do
  [ -d "$d" ] && grep -rnHE "$CLIMB" "$d"; done)
if [ -n "$hits" ]; then printf '  FAIL a path climbs out of its plugin root:\n%s\n' "$hits" | head -30; exit 1; fi
echo '  ok   no path climbs out of a plugin root'

# A plugin works alone (highness#457): it may use another only when that one is enabled, never
# require it. So no text of a plugin (its skills, references, agents, hooks, manifest) sends the
# agent or the person to another plugin's /<plugin>: command unless the same paragraph names the
# check: "enabled", "installed", or the command being among the session's skills. lib/ is shared
# by every plugin, so it is not scanned.
LIVE='hi hi-space hi-crew hi-guard hi-threads'
have=$(cd "$ROOT/plugins" && ls -d */ | tr -d / | sort | tr '\n' ' ' | sed 's/ $//')
want=$(printf '%s\n' $LIVE | sort | tr '\n' ' ' | sed 's/ $//')
[ "$have" = "$want" ] || { echo "  FAIL plugins/ holds [$have], this test knows [$want]: add the new one to LIVE"; exit 1; }
XREF='
function flush(   m, s, hit) {
  if (para != "" && para !~ gate) {
    s = para
    while (match(s, "/(" others "):[a-z-]+")) {
      m = substr(s, RSTART, RLENGTH)
      if (m !~ "^/" own ":") { hit = m; break }
      s = substr(s, RSTART + RLENGTH)
    }
    if (hit != "") print pfile ":" start ": " hit
  }
  para = ""; start = 0
}
FNR == 1 { flush() }
/^[[:space:]]*$/ { flush(); next }
{ if (para == "") { start = FNR; pfile = FILENAME }; para = para " " $0 }
END { flush() }'
GATE="enabled|installed|among (this session's|the session's|your|its) skills|among this session|among the session|among your"
OTHERS=$(printf '%s' "$LIVE" | tr ' ' '|')
probe=$(printf 'Run /hi-crew:start now.\n\nWhen hi-crew is enabled, /hi-crew:start.\n\nOur own /hi:reflect.\n' >"${TMPDIR:-/tmp}/hi-xref.$$.md" &&
  awk -v own=hi -v others="$OTHERS" -v gate="$GATE" "$XREF" "${TMPDIR:-/tmp}/hi-xref.$$.md" | grep -c .); rm -f "${TMPDIR:-/tmp}/hi-xref.$$.md"
[ "$probe" = 1 ] || { echo "  FAIL self-check: the cross-plugin scan flagged $probe of 1 known-bad paragraph"; exit 1; }
hits=$(cd "$ROOT" && for p in $LIVE; do
  fs=$(find "plugins/$p" -path "plugins/$p/lib" -prune -o -path "plugins/$p/tests" -prune -o -type f \( -name '*.md' -o -name '*.json' \) -print)
  [ -z "$fs" ] || awk -v own="$p" -v others="$OTHERS" -v gate="$GATE" "$XREF" $fs
done)
if [ -n "$hits" ]; then printf '  FAIL another plugin'"'"'s command with no check that it is enabled:\n%s\n' "$hits" | head -30; exit 1; fi
echo '  ok   no plugin sends anyone to another plugin'"'"'s command without checking it is enabled'

# A plugin with an every-turn or every-tool-call hook carries nothing beyond its own direction, so
# installing it is the only switch for that cost: hi-guard (one check before each Bash call),
# hi-crew (session state and the budget hold, which its workers need) and hi-threads (a model
# call after each turn). Every other plugin hooks at most SessionStart and SessionEnd.
PER_TURN='hi-guard hi-crew hi-threads'
bad=''
for p in $LIVE; do
  h="$ROOT/plugins/$p/hooks/hooks.json"; [ -f "$h" ] || continue
  ev=$(jq -r '.hooks | keys[] | select(. != "SessionStart" and . != "SessionEnd")' "$h" | tr '\n' ' ')
  case " $PER_TURN " in *" $p "*) ;; *) [ -z "$ev" ] || bad="$bad $p($ev)" ;; esac
done
[ -z "$bad" ] || { echo "  FAIL per-turn or per-tool hooks outside $PER_TURN:$bad"; exit 1; }
echo '  ok   per-turn and per-tool hooks only in hi-guard, hi-crew and hi-threads'

# Each plugin.json description ends with its install reason and its hooks' cost:
# "... Install it <why>. Hooks: <what they cost>."
bad=''
for f in "$ROOT"/plugins/*/.claude-plugin/plugin.json; do
  d=$(jq -r '.description // ""' "$f")
  printf '%s' "$d" | grep -E '\. Install [^.]+\. Hooks: [^.]+(\([^)]*\))?[^.]*\.$' >/dev/null || bad="$bad ${f#"$ROOT"/}"
done
[ -z "$bad" ] || { echo "  FAIL a description does not end with \"Install … . Hooks: … .\":$bad"; exit 1; }
echo '  ok   every plugin.json description ends with its install reason and its hooks'"'"' cost'

# No pipe into a quiet grep (highness#478): it quits at its first match, the writer dies of SIGPIPE,
# and under pipefail a value that is there reads as missing. `| grep … >/dev/null` reads to the end
# (measured on GNU and busybox grep). A quiet grep of a file has no writer to kill, and stays.
QUIET='
function scan(s) { if (s ~ /(^|[^|])\|[ \t]*grep([ \t]+-[A-Za-z0-9-]+)*[ \t]+(-[A-Za-z0-9]*q|--quiet|--silent)/) print FILENAME ":" FNR ": " s }
FNR == 1 { held = "" }
/^[ \t]*#/ { next }
{ line = held $0; held = ""
  if (line ~ /[^|]\|[ \t]*$/) { held = line; next }
  scan(line) }'
probe=$(printf 'a | grep -%s x\na | grep -F -%s x\na | grep --%s x\na |\n  grep -%s x\ngrep -q x f\na || grep -q x f\na | grep -F x >/dev/null\n# a | grep -q x\n' \
  q xqF quiet Eq | awk "$QUIET" | grep -c .)
[ "$probe" = 4 ] || { echo "  FAIL self-check: the quiet-grep scan flagged $probe lines, want the 4 known-bad"; exit 1; }
hits=$(cd "$ROOT" && git ls-files -co --exclude-standard -- lib tests 'plugins/*/tests/*' 'plugins/*/bin/*' 'plugins/*/hooks/*' |
  grep -v '\.md$' | grep -v '^tests/conventions_test\.sh$' | while IFS= read -r f; do [ -f "$f" ] && awk "$QUIET" "$f"; done)
if [ -n "$hits" ]; then printf '  FAIL a pipe into a quiet grep (drop the q, send its output to /dev/null):\n%s\n' "$hits" | head -30; exit 1; fi
echo '  ok   no pipe into a quiet grep'
