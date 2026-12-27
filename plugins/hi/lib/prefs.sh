#!/usr/bin/env bash
# prefs.sh — a person's working preferences: where they live, and what a ticket's choices propose.
#
# highness reads the person's own store; it does not own one. The personal config key
# `preferences` (the user file's top level only, never a repo file or an overlay: it picks where
# lines get written) is one entry or a list of them. Three layers:
#   1. every context: a string, a file or a directory (its *.md files, followed through symlinks);
#   2. one context: an object {"context": "<dir>", "path": "<file or dir>", "authority": "<a>"},
#      which applies when the root (below) is <dir> or lies under it; of several, the deepest
#      <dir> wins. `path` is optional, and relative to <dir> when it does not start with / or ~.
#      It is the person's own layer: in a team's workspace, a gitignored path;
#   3. the team: `authority` is the person's say over the team's rules in that context: `write`
#      (they are the team: nothing to promote), `pr` (a drafted rule goes to the team's rules file
#      as a pull request, merged on their yes), `draft` (proposal text only, for them to raise; the
#      line stays in layer 2). Unset: `pr`.
# `~` and `~/…` are expanded; any other relative path is skipped with a warning. Unset: one
# default file, ${XDG_CONFIG_HOME:-~/.config}/highness/preferences.md.
#
# --root R (first, before the command) is the context's root: the coordinator root, as
# `crew.sh root` gives it, when left out.
#
#   prefs.sh paths                    the preference files that exist, one absolute path per line:
#                                     what the worker spec and the ask cite (never their text)
#   prefs.sh targets                  where lines may be written: every file entry (existing or
#                                     not), each directory's *.md files, the context's file, and
#                                     the default file
#   prefs.sh layers                   where a confirmed line goes, TSV: `every <file>` (one per
#                                     layer-1 file, else the default file), `context <file>` or
#                                     `context -`, `team <authority> <rules file or none>`
#   prefs.sh propose <KEY>            proposed lines from the ticket's choice records, grouped
#                                     under "## <target file>": the file the picked option leans on
#                                     when it names one of the targets, else the first target. Raw
#                                     material: the coordinator rewords them before the diff
#   prefs.sh diff <file> <lines> [--under '<heading>']
#                                     what write would change, as a unified diff; writes nothing
#   prefs.sh write <file> <lines> [--under '<heading>']
#                                     add the lines (those not already in the file) at the end, or
#                                     at the end of the section under <heading> (created at the
#                                     end when missing). Only to a file `targets` lists. Run only
#                                     on the person's yes to the diff
#   prefs.sh repeats [--min N]        a choice repeated across N (default 2) or more tickets, TSV:
#                                     basis, value, tickets, keys (comma-separated). basis
#                                     `leans_on`: the picked options lean on the same line of one
#                                     of the person's preference files; `picked`: the same option
#                                     name was picked; `trade_off`: the same side of a
#                                     `no rule: <favours> vs <gives up>` was taken, value `<x> over <y>`
#                                     (the picked option's leans_on names <x> first; an option
#                                     not picked names what was given up first). Only choices that
#                                     took an offered option, and only a repeat no ticket went
#                                     against (offered that option or line and picked another, or
#                                     took the other side of the trade-off). A bare `no rule`, one
#                                     with no `vs`, or none gives no trade_off
#   prefs.sh pending [--min N] [--json|--section]
#                                     the repeats still to confirm (no verdict recorded), each
#                                     with its id (`<basis>:<value>`), a raw proposed line, the
#                                     evidence (ticket, date, question, what was picked over what)
#                                     and the layers. --section: the pulse's lines, section
#                                     "preferences to confirm", group you
#   prefs.sh verdict <id> yes|no [--layer every|context|team]
#                                     remember the person's answer, so the repeat is never
#                                     proposed again, a no even when a new ticket repeats it. It
#                                     writes no line: that stays diff, the person's yes, write
#   prefs.sh draft-rule <basis> <value> [--root R]
#                                     a team-rule proposal for one repeat, by the context's
#                                     authority: `write` refuses (nothing to promote); `pr` and
#                                     `draft` print `authority: <a>`, then `target: <file>`
#                                     (crew.team_rules read at the root; `none` when unset, and
#                                     always for `draft`: text to raise, never a PR), then the
#                                     rule and its evidence. Never the person's verbatim replies,
#                                     never a home path: it goes to the team
#
# Nothing here leaves the machine: the person's own sync carries the files from there. The
# verdicts are kept in the crew state dir (prefs-verdicts.jsonl), beside the choices.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"
CREW="$HERE/crew.sh"
# shellcheck source=paths.sh
. "$HERE/paths.sh"
. "$HERE/words.sh"
DEFAULT="${XDG_CONFIG_HOME:-$HOME/.config}/highness/preferences.md"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/crew"
US=$(printf '\037')

die() { printf 'prefs: %s\n' "$*" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || die 'jq is required'

ROOT=''
if [ "${1:-}" = --root ]; then ROOT=${2:-}; shift 2; [ -n "$ROOT" ] || die '--root wants a directory'; fi

# The context's root, physical: --root, else the coordinator root (crew.sh root), else the cwd. Exit 2: crew.sh
# refused to name one, so whose preferences these are is not known, and the cwd is no stand-in (highness#729).
root() {
  local rc=0
  [ -n "$ROOT" ] || ROOT=$(bash "$CREW" root) || { rc=$?; ROOT=''; }
  [ "$rc" -ne 2 ] || exit 2
  [ -n "$ROOT" ] || ROOT=$(pwd -P)
  (cd "$ROOT" 2>/dev/null && pwd -P) || printf '%s\n' "$ROOT"
}

# An absolute path from a configured one: ~ expanded, a trailing / dropped; exit 1 when relative.
expand() {
  case "$1" in
    '') return 1 ;;
    '~') printf '%s\n' "$HOME" ;;
    '~/'*) printf '%s\n' "$HOME/${1#\~/}" | sed 's|/*$||' ;;
    /*) printf '%s\n' "$1" | sed 's|\(.\)/*$|\1|' ;;
    *) return 1 ;;
  esac
}

# The configured entries, one per line, fields split by US: `every<US>path` for a string,
# `context<US>dir<US>path<US>authority` for a context object; nothing when unset.
raw() {
  bash "$CONFIG" get --user '.preferences // empty | if type == "array" then . else [.] end | .[]
    | if type == "string" then "every\u001f" + .
      elif type == "object" and (.context | type) == "string"
      then "context\u001f" + .context + "\u001f" + (.path // "" | tostring) + "\u001f" + (.authority // "" | tostring)
      else empty end' 2>/dev/null
}

# The layer-1 entries, one absolute path per line.
entries() {
  local k e
  raw | while IFS=$US read -r k e; do
    [ "$k" = every ] || continue
    [ -n "$e" ] || continue
    expand "$e" || printf 'prefs: skipping relative path in preferences: %s\n' "$e" >&2
  done
}

# The context entry that applies at the root (the deepest dir the root is in or under):
# dir<US>path<US>authority, path absolute (or empty); nothing when none applies.
# (A function of its own: bash 3.2 cannot parse a `case` inside $( ).)
# The match compares one form of both paths (paths.sh: /var and /private/var on macOS are one
# directory); what is printed is the context as the person configured it (highness#317).
ctx_scan() {
  local r k d dr p a
  r=$(hi_path "$(root)")
  raw | while IFS=$US read -r k d p a; do
    [ "$k" = context ] || continue
    d=$(expand "$d") || { printf 'prefs: skipping relative context in preferences: %s\n' "$d" >&2; continue; }
    [ -d "$d" ] || continue
    dr=$(hi_path "$d")
    case "$r/" in "$dr/"*) ;; *) continue ;; esac
    case "$p" in '') ;; /*|'~'|'~/'*) p=$(expand "$p") ;; *) p="$d/${p%/}" ;; esac
    printf '%s\t%s%s%s%s%s\n' "${#dr}" "$d" "$US" "$p" "$US" "$a"
  done | LC_ALL=C sort -t "$(printf '\t')" -k1,1nr | sed -n 1p | cut -f2-
}
CTX_DONE='' CTX=''
ctx() {
  if [ -z "$CTX_DONE" ]; then
    CTX=$(ctx_scan)
    CTX_DONE=1
  fi
  [ -z "$CTX" ] || printf '%s\n' "$CTX"
}

ctx_path() { ctx | awk -F "$US" '{ print $2 }'; }

# The context's authority over the team's rules: write | pr | draft (default pr).
authority() {
  local a
  a=$(ctx | awk -F "$US" '{ print $3 }')
  case "$a" in
    '') echo pr ;;
    write|pr|draft) echo "$a" ;;
    *) die "preferences: authority is write, pr or draft, not '$a' (context $(ctx | awk -F "$US" '{ print $1 }'))" ;;
  esac
}

configured() { [ -n "$(entries 2>/dev/null)$(ctx_path)" ]; }

# A directory gives its *.md files, sorted; a file is kept as is.
expand_files() {
  local e
  while IFS= read -r e; do
    [ -n "$e" ] || continue
    if [ -d "$e" ]; then find -H "$e" -type f -name '*.md' 2>/dev/null | LC_ALL=C sort
    else printf '%s\n' "$e"; fi
  done
}

every_files() { entries | expand_files; }
ctx_files() { ctx_path | expand_files; }
files() { every_files; ctx_files; }

cmd_paths() {
  local f
  if configured; then files | awk '!seen[$0]++' | while IFS= read -r f; do [ -f "$f" ] && printf '%s\n' "$f"; done
  else [ -f "$DEFAULT" ] && printf '%s\n' "$DEFAULT"; fi
  return 0
}

cmd_targets() { { configured && files; printf '%s\n' "$DEFAULT"; } | awk '!seen[$0]++'; }

team_target() { (cd "$(root)" 2>/dev/null && bash "$CONFIG" get '.crew.team_rules' 2>/dev/null) || true; }

cmd_layers() {
  [ $# -eq 0 ] || die 'usage: layers'
  local a e c t
  a=$(authority) || exit 2
  e=$(every_files)
  [ -n "$e" ] || e=$DEFAULT
  printf '%s\n' "$e" | awk '{ print "every\t" $0 }'
  c=$(ctx_files | sed -n 1p)
  printf 'context\t%s\n' "${c:--}"
  t=$(team_target)
  printf 'team\t%s\t%s\n' "$a" "${t:-none}"
}

# --- propose

cmd_propose() {
  [ $# -eq 1 ] || die 'usage: propose <KEY>'
  local t
  t=$(cmd_targets | jq -Rsc 'split("\n") | map(select(. != ""))')
  bash "$CREW" choices "$1" | jq -rs --argjson t "$t" "$JQ_LOWER"'
    def norm: lower | gsub("[^\\p{L}\\p{N}]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
    def one: gsub("[\\s]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
    def q: ((.question // "") | if . == "" then null else . end)
           // ((.ask_body // "") | split("\n") | map(select(test("\\S"))) | first // "")
           | one;
    def opt: . as $c | ($c.options // []) | map(select((.name // "" | norm) == ($c.picked // "" | tostring | norm))) | first // {};
    def target: (opt.leans_on // "") as $l
      | ([ $t[] | . as $f | ($f | split("/") | last) as $b | select($l | contains($b)) ] | first) // $t[0];
    [ .[] | select(.took != null) | {target: target, line: (
        "- " + q + ": "
        + (if .took == "option" then "chose " + (.picked // "?" | tostring | one)
             + ((opt.leans_on // "") | if . != "" and (norm | startswith("no rule") | not) then " (leans on " + one + ")" else "" end)
           elif .took == "own" then "answered with their own option: " + (.reply // .picked // "" | tostring | one)
           else "rejected the framing: " + (.reply // "" | tostring | one) end)
        + " — " + .key) } ]
    | group_by(.target)[] | "## " + .[0].target, (.[] | .line), ""'
}

# --- diff / write

# The file with the lines added: <file> <lines> <heading or empty> -> stdout.
merged() {
  local file=$1 lines=$2 under=$3
  { [ -f "$file" ] && cat "$file"; true; } | awk -v linesf="$lines" -v under="$under" '
    BEGIN { while ((getline l < linesf) > 0) { if (l ~ /[^ \t]/) add[++n] = l } }
    { body[++m] = $0; have[$0] = 1 }
    END {
      k = 0
      for (i = 1; i <= n; i++) if (!(add[i] in have) && !(add[i] in dup)) { new[++k] = add[i]; dup[add[i]] = 1 }
      at = m; hdr = 0
      if (under != "") {
        for (i = 1; i <= m; i++) if (body[i] == under) { hdr = i; break }
        if (hdr) { at = hdr; for (i = hdr + 1; i <= m && body[i] !~ /^#/; i++) if (body[i] ~ /[^ \t]/) at = i }
      }
      for (i = 1; i <= at; i++) print body[i]
      if (k) {
        if (under != "" && !hdr) { if (m && body[m] ~ /[^ \t]/) print ""; print under; print "" }
        else if (!hdr && m && body[m] ~ /[^ \t]/ && body[m] !~ /^[-*] /) print ""
        for (i = 1; i <= k; i++) print new[i]
        if (hdr && at < m && body[at + 1] ~ /^#/) print ""
      }
      for (i = at + 1; i <= m; i++) print body[i]
    }'
}

parse_dw() { # sets FILE LINES UNDER from <file> <lines> [--under <heading>]
  FILE=''; LINES=''; UNDER=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --under) UNDER=${2:-}; shift 2 ;;
      -*) die "unknown argument '$1'" ;;
      *) if [ -z "$FILE" ]; then FILE=$1; elif [ -z "$LINES" ]; then LINES=$1; else die 'usage: diff|write <file> <lines> [--under <heading>]'; fi; shift ;;
    esac
  done
  [ -n "$FILE" ] && [ -n "$LINES" ] || die 'usage: diff|write <file> <lines> [--under <heading>]'
  [ -f "$LINES" ] || die "no lines file: $LINES"
  # diff refuses what write refuses, so a person never approves a change that cannot be applied.
  cmd_targets | grep -xF "$FILE" >/dev/null || die "$FILE is not one of the preference files (prefs.sh targets)"
}

cmd_diff() {
  parse_dw "$@"
  local tmp; tmp=$(mktemp "${TMPDIR:-/tmp}/hi-prefs.XXXXXX") || die 'no temp file'
  merged "$FILE" "$LINES" "$UNDER" >"$tmp"
  if [ -f "$FILE" ]; then diff -u "$FILE" "$tmp" | sed "2s|^+++ .*|+++ $FILE (proposed)|"
  else diff -u /dev/null "$tmp" | sed "1s|^--- .*|--- $FILE (new)|; 2s|^+++ .*|+++ $FILE (proposed)|"; fi
  rm -f "$tmp"
  return 0
}

cmd_write() {
  parse_dw "$@"
  local tmp; tmp=$(mktemp "${TMPDIR:-/tmp}/hi-prefs.XXXXXX") || die 'no temp file'
  merged "$FILE" "$LINES" "$UNDER" >"$tmp"
  if [ -f "$FILE" ] && cmp -s "$FILE" "$tmp"; then rm -f "$tmp"; echo 'nothing to add'; return 0; fi
  mkdir -p "$(dirname "$FILE")" || { rm -f "$tmp"; die "write: cannot create $(dirname "$FILE")"; }
  # cat into the file, not mv over it: a store reached through a symlink stays a symlink.
  cat "$tmp" >"$FILE" || { rm -f "$tmp"; die "write: cannot write $FILE"; }
  rm -f "$tmp"
  printf 'written: %s\n' "$FILE"
}

# --- repeats / draft-rule

# The person's preference file basenames, as a JSON array (what a personal leans_on names).
basenames() { cmd_targets | awk -F/ '{ print $NF }' | jq -Rsc 'split("\n") | map(select(. != ""))'; }

# Every choice that took an offered option, one JSON object per line: key, at, question, picked,
# over (the names of the options not picked), leans_on (the picked option's), `for` (what the
# choice took: [{basis, value, text}]) and `against` (what it was offered and did not take:
# [{basis, value}]). A generic option name ("A", "Yes", "Option 2", "Recommended") says nothing
# across tickets, so it gives no `picked` basis. A trade-off is `no rule: <x> vs <y>` on any
# option: on the picked one, <x> over <y>; on another, <y> over <x>; a choice that reads both ways
# gives neither. A leans_on that is not of that form (a bare `no rule`, no `vs`, null) gives none.
chosen() {
  bash "$CREW" choices | jq -sc --argjson b "$(basenames)" "$JQ_LOWER"'
    def norm: tostring | lower | gsub("[^\\p{L}\\p{N}]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
    def one: tostring | gsub("[\\s]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
    def generic: (length < 4) or test("^(option|variant|choice|вариант)? ?[\\p{L}0-9]$|^(yes|no|ok|okay|recommended|the recommended one|default)$");
    def prefline: . as $l | $l != "" and ($l | norm | startswith("no rule") | not) and any($b[]; . as $f | $l | contains($f));
    def tradeoff: [(. // "" | tostring) | capture("^\\s*no\\s+rule\\s*:\\s*(?<a>.*\\S)\\s+vs\\.?\\s+(?<b>\\S.*)$"; "i")]
      | first // null | if . == null or (.a | norm) == "" or (.b | norm) == "" then null else . end;
    def over($x; $y): {basis: "trade_off", value: (($x | norm) + " over " + ($y | norm)), text: (($x | one) + " over " + ($y | one)),
                       rev: (($y | norm) + " over " + ($x | norm))};
    [.[] | select(type == "object")] as $all
    | ([$all[] | select(.supersedes) | {key, at: .supersedes}]) as $gone
    | $all[]
    | . as $c
    | select(any($gone[]; .key == $c.key and .at == $c.at) | not)
    | select(.took == "option" and (.picked // "") != "")
    | ($c.picked | norm) as $p
    | (($c.options // []) | if type == "array" then map(select(type == "object")) else [] end) as $os
    | ($os | map(select((.name // "" | norm) == $p)) | first // {}) as $o
    | ($os | map(select((.name // "" | norm) != $p))) as $others
    | ($o.leans_on // "" | tostring) as $l
    | ([ $os[] | (.name // "" | norm) as $n | (.leans_on | tradeoff) as $t | select($t != null)
         | if $n == $p then over($t.a; $t.b) else over($t.b; $t.a) end ] | unique_by(.value)) as $t
    | ($t | map(.rev)) as $rev
    | ($t | map(select(.value as $v | any($rev[]; . == $v) | not))) as $t
    | {key, at: (.at // ""), picked: ($c.picked | tostring), leans_on: $l,
       over: [$others[] | .name // "" | tostring | select(. != "")],
       question: (($c.question // "") | if . == "" then (($c.ask_body // "") | split("\n") | map(select(test("\\S"))) | first // "") else . end | tostring),
       for: ((if ($p | generic) then [] else [{basis: "picked", value: $p, text: ($c.picked | one)}] end)
             + (if ($l | prefline) then [{basis: "leans_on", value: ($l | norm), text: ($l | one)}] else [] end)
             + $t),
       against: ([ $others[] | (.name // "" | norm) | select(generic | not) | {basis: "picked", value: .} ]
             + [ $others[] | (.leans_on // "" | tostring) | select(prefline) | norm | select(. != ($l | norm)) | {basis: "leans_on", value: .} ]
             + [ $t[] | {basis: "trade_off", value: .rev} ])}'
}

# The repeats as JSON, one per line: basis, value, text (as first written), keys, rows (the
# choices behind it). Only those on --min or more tickets that no ticket went against.
groups() { # <min>
  chosen | jq -cs --argjson min "$1" '
    . as $all
    | [ .[] | . as $c | .for[] | {basis, value, text, key: $c.key, row: ($c | {key, at, question, picked, over, leans_on})} ]
    | group_by([.basis, .value])[]
    | (map(.key) | unique) as $keys
    | .[0] as $g
    | select(($keys | length) >= $min and $g.value != "")
    | select([ $all[] | select(any(.against[]; .basis == $g.basis and .value == $g.value)) ] | length == 0)
    | {basis: $g.basis, value: $g.value, text: $g.text, keys: $keys, rows: map(.row)}'
}

min_arg() { case "$1" in ''|*[!0-9]*) die "--min wants a number, got '$1'" ;; esac; }

cmd_repeats() {
  local min=2
  case "${1:-}" in --min) min=${2:-}; shift 2 ;; esac
  [ $# -eq 0 ] || die 'usage: repeats [--min N]'
  min_arg "$min"
  groups "$min" | jq -r '[.basis, .value, (.keys | length), (.keys | join(","))] | @tsv'
}

# --- pending / verdict

VERDICTS="$STATE/prefs-verdicts.jsonl"

cmd_pending() {
  local min=2 fmt=text a c t seen
  while [ $# -gt 0 ]; do
    case "$1" in
      --min) min=${2:-}; shift 2 ;;
      --json) fmt=json; shift ;;
      --section) fmt=section; shift ;;
      *) die 'usage: pending [--min N] [--json|--section]' ;;
    esac
  done
  min_arg "$min"
  if ! a=$(authority 2>&1); then
    # The pulse shows a section's error in one line; an empty section would hide the bad config.
    [ "$fmt" != section ] || { jq -nc --arg e "${a#prefs: }" '{section: "preferences to confirm", error: $e}'; return 0; }
    printf '%s\n' "$a" >&2; exit 2
  fi
  c=$(ctx_files | sed -n 1p)
  t=$(team_target)
  seen=$(jq -sc 'map(.id // empty)' "$VERDICTS" 2>/dev/null) || seen='[]'
  [ -n "$seen" ] || seen='[]'
  groups "$min" | jq -c --argjson seen "$seen" --arg a "$a" --arg c "$c" --arg t "$t" '
    def one: tostring | gsub("[\\s]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
    (.basis + ":" + .value) as $id
    | select(any($seen[]; . == $id) | not)
    | {id: $id, basis, value,
       line: (if .basis == "leans_on" then "follow " + .text
              elif .basis == "picked" then "choose \"" + .text + "\""
              else .text end),
       keys,
       evidence: [.rows[] | {key, at: (.at[0:10]), question: (.question | one | .[0:140]), picked: (.picked | one),
                             over: (.over | map(one))}],
       layers: {context: (if $c == "" then null else $c end), authority: $a, team: (if $t == "" then null else $t end)}}' \
    | case "$fmt" in
        json) cat ;;
        section) jq -c '
          {section: "preferences to confirm", group: "you", id,
           title: "\(.line) (\(.keys | length) tickets: \(.keys | join(", ")))",
           evidence: (.evidence | map("\(.key) \(.at): \(.question) — \(.picked)\(if (.over | length) > 0 then " over " + (.over | join(" / ")) else "" end)") | join("; ")),
           next: ("yes: every context" + (if .layers.context then ", or this context only" else "" end)
                  + (if .layers.authority == "pr" then ", or a team rule (a pull request to \(.layers.team // "the team repo"))"
                     elif .layers.authority == "draft" then ", or a proposal to raise with the team (the line stays in this context)"
                     else "" end)
                  + "; no: never proposed again")}' ;;
        *) jq -r '
          .id, "  propose: " + .line, "  tickets: " + (.keys | join(", ")),
          (.evidence[] | "  - \(.key) \(.at)  \(.question) — \(.picked)\(if (.over | length) > 0 then " over " + (.over | join(" / ")) else "" end)"),
          "  layers: every\(if .layers.context then ", context " + .layers.context else "" end), team \(.layers.authority)", ""' ;;
      esac
}

cmd_verdict() {
  local id='' v='' layer=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --layer) layer=${2:-}; shift 2 ;;
      -*) die "unknown argument '$1'" ;;
      *) if [ -z "$id" ]; then id=$1; elif [ -z "$v" ]; then v=$1; else die 'usage: verdict <id> yes|no [--layer every|context|team]'; fi; shift ;;
    esac
  done
  case "$id" in picked:?*|leans_on:?*|trade_off:?*) ;; *) die "verdict: an id is <basis>:<value> from prefs.sh pending, not '$id'" ;; esac
  case "$v" in yes|no) ;; *) die "verdict: yes or no, not '$v'" ;; esac
  case "$layer" in ''|every|context|team) ;; *) die "verdict: --layer is every, context or team, not '$layer'" ;; esac
  mkdir -p "$STATE" || die "verdict: cannot create $STATE"
  jq -nc --arg id "$id" --arg v "$v" --arg l "$layer" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{id: $id, verdict: $v, layer: (if $l == "" then null else $l end), at: $at}' >>"$VERDICTS" \
    || die "verdict: cannot write $VERDICTS"
  printf 'remembered: %s %s\n' "$id" "$v"
}

cmd_draft_rule() {
  local basis='' value='' a target rows
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) ROOT=${2:-}; CTX_DONE=''; shift 2 ;;
      -*) die "unknown argument '$1'" ;;
      *) if [ -z "$basis" ]; then basis=$1; elif [ -z "$value" ]; then value=$1; else die 'usage: draft-rule <basis> <value> [--root R]'; fi; shift ;;
    esac
  done
  [ -n "$basis" ] && [ -n "$value" ] || die 'usage: draft-rule <basis> <value> [--root R]'
  ROOT=$(root) || exit 2
  case "$basis" in picked|leans_on|trade_off) ;; *) die "draft-rule: basis is picked, leans_on or trade_off, not '$basis'" ;; esac
  a=$(authority) || exit 2
  [ "$a" != write ] || die "draft-rule: your authority in this context is write: you are the team, so there is nothing to promote; confirm it as a line of your own (prefs.sh layers)"
  target=$(team_target)
  [ "$a" != draft ] || target=''
  rows=$(chosen | jq -sc --arg b "$basis" --arg v "$value" 'map(select(any(.for[]; .basis == $b and .value == $v)))')
  [ "$(printf '%s' "$rows" | jq length)" -gt 0 ] || die "draft-rule: no choice has $basis '$value' (prefs.sh repeats)"
  printf 'authority: %s\ntarget: %s\n\n' "$a" "${target:-none}"
  printf '%s' "$rows" | jq -r --arg b "$basis" --arg v "$value" '
    def one: tostring | gsub("[\\s]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
    (map(.key) | unique) as $keys
    | ([.[0].for[] | select(.basis == $b and .value == $v)] | first | .text) as $text
    | (if $b == "leans_on" then $text elif $b == "picked" then "choose \"" + $text + "\"" else $text end) as $rule
    | "## Proposed team rule",
      "",
      "- " + $rule,
      "",
      "## Why",
      "",
      "The same choice was made on \($keys | length) tickets (\($keys | join(", "))). One person choosing it each time is a preference; written here, it becomes the team'"'"'s, if the team agrees in review.",
      "",
      "| ticket | when | question | picked |",
      "|---|---|---|---|",
      (.[] | "| \(.key) | \(.at[0:10]) | \(.question | one | gsub("\\|"; "/") | .[0:140]) | \(.picked | one | gsub("\\|"; "/")) |")' \
    | awk -v h="$HOME" 'h != "" { while ((p = index($0, h)) > 0) $0 = substr($0, 1, p - 1) "~" substr($0, p + length(h)) } { print }'
}

# The root once, here: root() runs in subshells below, where what it sets is lost, and each
# `crew.sh root` asks Orca. draft-rule takes its own --root and resolves it then.
case "${1:-}" in paths|targets|propose|diff|write|repeats|layers|pending) ROOT=$(root) || exit 2 ;; esac

case "${1:-}" in
  paths) cmd_paths ;;
  targets) cmd_targets ;;
  propose) shift; cmd_propose "$@" ;;
  diff) shift; cmd_diff "$@" ;;
  write) shift; cmd_write "$@" ;;
  repeats) shift; cmd_repeats "$@" ;;
  layers) shift; cmd_layers "$@" ;;
  pending) shift; cmd_pending "$@" ;;
  verdict) shift; cmd_verdict "$@" ;;
  draft-rule) shift; cmd_draft_rule "$@" ;;
  *) sed -n '2,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
