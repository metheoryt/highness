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
LIVE='hi hi-space hi-crew hi-guard hi-threads' # beside plugins/highness, which holds only its dependencies (bundle_test.sh)
have=$(cd "$ROOT/plugins" && ls -d */ | tr -d / | grep -vx highness | sort | tr '\n' ' ' | sed 's/ $//')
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
# call after each turn) and hi-space (a look at one stamp before each message, and the clones an agent
# reads refreshed when it has run out: highness#654). Every other plugin hooks at most SessionStart and SessionEnd, and
# FileChanged with a matcher: it runs only when that file is written (the plugins were updated).
PER_TURN='hi-guard hi-crew hi-threads hi-space'
bad=''
for p in $LIVE; do
  h="$ROOT/plugins/$p/hooks/hooks.json"; [ -f "$h" ] || continue
  ev=$(jq -r '.hooks as $h | $h | keys[] | select(. != "SessionStart" and . != "SessionEnd")
    | select(. != "FileChanged" or any($h.FileChanged[]; (.matcher // "") | IN("", "*")))' "$h" | tr '\n' ' ')
  case " $PER_TURN " in *" $p "*) ;; *) [ -z "$ev" ] || bad="$bad $p($ev)" ;; esac
done
[ -z "$bad" ] || { echo "  FAIL per-turn or per-tool hooks outside $PER_TURN:$bad"; exit 1; }
echo '  ok   per-turn and per-tool hooks only in hi-guard, hi-crew, hi-threads and hi-space'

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

# The same with any other reader that stops early (highness#481): head, an awk that exits before its
# END, sed q, grep -m. Read to the end instead: `sed -n 1p`, `sed -n 1,5p`, `awk 'NR <= n'`,
# `{ if (!f++) print }`. An awk program is read to its closing quote, over several lines. Not seen: a
# `while read` loop left by break. Tests are not scanned: their outputs are small and fixed.
EARLY='
function program(s,  n, a, i, r) { n = split(s, a, "\047"); for (i = 2; i <= n; i += 2) r = r " " a[i]; return r }
function no_end(s,  i, d, c, r) { # the program without its END block
  if (!match(s, /(^|[^A-Za-z0-9_])END[ \t]*\{/)) return s
  r = substr(s, 1, RSTART); i = RSTART + RLENGTH
  for (d = 1; d > 0 && i <= length(s); i++) { c = substr(s, i, 1); if (c == "{") d++; if (c == "}") d-- }
  return r " " substr(s, i) }
function hit(s) { print FILENAME ":" FNR ": " s }
function scan(s,  t) {
  if (s ~ (PIPE "head([^A-Za-z0-9_=-]|$)")) { hit(s); return }
  if (s ~ (PIPE "grep([ \t]+-[A-Za-z0-9-]+)*[ \t]+(-[A-Za-z0-9]*m|--max-count)")) { hit(s); return }
  if (s ~ (PIPE "sed[ \t][^|]*[ \t\047\";{0-9$/]q[ \t]*[0-9]*([;}\047\" \t)]|$)")) { hit(s); return }
  for (t = s; match(t, PIPE "awk[ \t]"); ) {
    t = substr(t, RSTART + RLENGTH)
    if (no_end(program(t)) ~ /(^|[^A-Za-z0-9_])exit([^A-Za-z0-9_]|$)/) { hit(s); return } } }
function open_awk(s) { return match(s, PIPE "awk[ \t]") && split(substr(s, RSTART), Q, "\047") % 2 == 0 }
BEGIN { PIPE = "(^|[^|])[|][ \t]*([A-Z_]+=[^ \t]*[ \t]+)*" }
FNR == 1 { held = "" }
/^[ \t]*#/ { next }
{ line = held $0; held = ""
  if (line ~ /[^|][|][ \t]*$/ || open_awk(line)) { held = line " "; next }
  if (line ~ /\\$/) { held = substr(line, 1, length(line) - 1); next }
  scan(line) }'
bad=$(cat <<'EOF'
a | head -1
a | head -n "$N" | b
x=$(a | LC_ALL=C head)
a |
  head -5
a \
  | head -c 3
a | grep -m1 x
a | grep -F -m 1 x
a | sed 5q
a | sed -n '/x/{p;q;}'
a | awk -F'\t' '$1 == 2 { print; exit }'
a | awk -v x="$y" '
  $1 == x { print; exit }
  END { print 1 }'
a | awk 'END { exit !f } /x/ { exit }'
EOF
)
good=$(cat <<'EOF'
head -1 f
a || head -1 f
a | sed -n 1p
a | sed 's/q/x/'
a | sed -n "1,${N}p"
a | awk 'NR <= n'
a | awk '{ f = 1 } END { exit !f }'
a | awk '
  { f = 1 }
  END { if (f) { print "x"; exit }
    print "y" }'
a | awk '{ print }' || exit 1
awk 'NF { print; exit }' f
a | header
# a | head -1
EOF
)
probe=$(printf '%s\n' "$bad" | awk "$EARLY" | grep -c .); clean=$(printf '%s\n' "$good" | awk "$EARLY")
[ "$probe" = 12 ] && [ -z "$clean" ] || { echo "  FAIL self-check: the early-reader scan flagged $probe lines, want the 12 known-bad, and of the known-good: [$clean]"; exit 1; }
hits=$(cd "$ROOT" && git ls-files -co --exclude-standard -- lib 'plugins/*/bin/*' 'plugins/*/hooks/*' |
  grep -v '\.md$' | while IFS= read -r f; do [ -f "$f" ] && awk "$EARLY" "$f"; done)
if [ -n "$hits" ]; then printf '  FAIL a pipe into a reader that stops early (read to the end: sed -n 1p, awk NR <= n):\n%s\n' "$hits" | sed -n 1,30p; exit 1; fi
echo '  ok   no pipe into a reader that stops early'

# One way to file a ticket (highness#597): tracker.sh create. No other script makes an issue itself.
MAKES='gh issue create|issue create -R|(-X|--method) *POST.*/issues["'"'"' ]'
printf '%s\n' 'url=$(gh issue create -R "$r")' | grep -E "$MAKES" >/dev/null || { echo '  FAIL self-check: the issue-create scan misses a known one'; exit 1; }
hits=$(cd "$ROOT" && git grep -nE --untracked "$MAKES" -- lib 'plugins/*/bin' 'plugins/*/hooks' ':!lib/tracker/' ':!lib/*.md')
if [ -n "$hits" ]; then printf '  FAIL a script that files a ticket itself (use tracker.sh create):\n%s\n' "$hits"; exit 1; fi
echo '  ok   only the tracker modules create an issue'
