#!/usr/bin/env bash
# authority.sh — the context's authority list: what agents are meant to decide, read from the
# config, followed by the worker spec and the watch, and checked against the enforcers.
#
#   authority.sh [--root R] list              the effective list, one JSON object: {set, rungs,
#                                             ignored, errors, unnamed, unmerged, ask_all}. set: a
#                                             list is configured (not only highness's default)
#   authority.sh [--root R] merge             the merge rung's degree; exit 2 when the list or
#                                             crew.merge is invalid (said on stderr)
#   authority.sh [--root R] ask               the Asking lines of the worker spec; with no list
#                                             set, exactly the sentence the spec always had
#   authority.sh [--root R] ids               the rungs an agent decides now, `<id> (<degree>), …`
#   authority.sh [--root R] ask-all-file      where "ask about everything" (below) is kept
#   authority.sh [--root R] check [--repo D] [--json|--section]
#                                             the list for chat, every probe run in D (default the
#                                             cwd): allowed or blocked, both mismatch directions,
#                                             `unchecked` for a rung with no probe. Exit 1 when a
#                                             rung mismatches. --json: one object per rung.
#                                             --section: the pulse's lines (mismatches and failed
#                                             probes); when no list is set, only an umbrella's
#                                             rights that are not in force
#   authority.sh [--root R] conflicts         denial lines (denials.jsonl) on stdin; prints each
#                                             one that hit inside a rung the list gives the agent
#                                             (alone or veto), matched by the rung's `match`
#   --clone D, after --root and before the verb: the clone the ticket is worked in, when it is
#   another repo than the root's (an umbrella's child). Its own files may only narrow what the root
#   says (highness#616). `check` takes its --repo as that clone. `--clone -`: it is not known which, so
#   its own never cannot be read, and merging is a person's.
#
# The list: `authority` in the config, an array of rungs ordered from atomic work up to strategy:
#   id      a short name, to find a rung across sources (`merge` is the merge rung)
#   can     the kind of work or decision, in plain words (rendered into the worker spec)
#   degree  alone | veto (the agent acts, records and reports; a person may reverse) |
#           pick (a person picks from the agent's options: an ask) | person
#   why     why the rung stands where it does
#   held    a reason when the limit is deliberate; null when it is simply not reached yet
#   probe   optional: a read-only command printing `allowed` or `blocked`; `{{PROBE}}` is this
#           plugin's lib/probe.sh (stock probes: merge, review, scope <name>)
#   match   optional: a regex (jq's) over a denial's command, path or input: which rung the denial hit
#
# Where it is read from, at the root (the cwd, or --root):
#   - the base: the team file of an umbrella the person names (`config.sh trusted`), else the
#     person's own config (its top level or a `repos.<owner>` overlay: a list per context), else
#     highness's default (lib/authority.json: the asks the worker spec always listed). The list of
#     an umbrella they do not name counts as a clone's own (below), and `unnamed` in the effective
#     list is the line that says how to name it, else null;
#   - the merge rung, when the base has none: derived from crew.merge (never: person; on_green:
#     alone), read from the same sources. A clone's own file may only set never (highness#401): its
#     on_green is listed under `ignored`, and while the person's own file has no crew.merge (either
#     value is their answer), one line says what to add: `unnamed` for an umbrella, `unmerged` for
#     any other file;
#   - a never in the repo's file, an umbrella's included, or in the local file holds over every merge
#     rung, whosever list it is in (highness#612);
#   - a clone's own file (a team file that is not an umbrella's) may only narrow: a rung of the
#     base's id takes a lower degree (and its why and held) from it; a new rung only at pick or
#     person; its probes never run. Anything wider is listed under `ignored`. A repo must not
#     grant itself rights. The local file (.claude/highness.local.json) narrows the same way; beside
#     the file of an umbrella the person names, its list comes first;
#   - the --clone's own files narrow that way whoever's the root is: its shared file as it is in D and
#     in its main checkout (a branch cut before a never does not lift it), and its local file. Its
#     never holds; its on_green says nothing.
#
# Over all of it, last: "ask about everything" (highness#583), the person's one word for a place of
# work (`crew.sh authority ask-all on|off`). While it is on, every rung at alone or veto reads as pick
# for every reader, and keeps what it was in `was`; `ask_all` is since when. It is a file in the
# person's own state, $STATE/crew/ask-all/, never in a list: a list may be a team's.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"
DEFAULT="$HERE/authority.json"
WIDTH=100

die() { printf 'authority: %s\n' "$*" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || die 'jq is required'
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

ROOT=''
if [ "${1:-}" = --root ]; then ROOT=${2:-}; shift 2; fi
CLONE='' CLONE_LOST=''
if [ "${1:-}" = --clone ]; then
  [ "${2:-}" != - ] || CLONE_LOST=1
  [ -z "${2:-}" ] || [ -n "$CLONE_LOST" ] || CLONE=$(cd "$2" 2>/dev/null && pwd -P) || CLONE=''
  shift 2
fi
if [ -n "$ROOT" ]; then cd "$ROOT" 2>/dev/null || die "no root directory: $ROOT"; fi
ROOT=$(pwd -P)

# A rung is valid with a `can` string and a known degree; the merge rung's text comes with it.
JQ_DEFS='
  def deg: {"person": 0, "pick": 1, "veto": 2, "alone": 3}[. // ""];
  def bad($src): to_entries[] | .key as $i | .value
    | if type != "object" then "\($src) rung \($i + 1): not an object"
      elif (.can | type) != "string" or .can == "" then "\($src) rung \($i + 1): no can"
      elif (.degree | deg) == null then "\($src) rung \($i + 1) (\(.can)): degree \(.degree | tojson) is not alone, veto, pick or person"
      else empty end;'

common_dir() { # <dir>; nothing when it is in no git repo
  (cd "$1" 2>/dev/null && c=$(git rev-parse --git-common-dir 2>/dev/null) && [ -n "$c" ] && cd "$c" 2>/dev/null && pwd -P)
}

# ask_all_file: where the person's "ask about everything" is kept for the root's place of work (the
# umbrella above its clone, else its main checkout), so every clone and workspace of it reads one file.
ask_all_file() {
  local place
  place=$( . "$HERE/threads-read.sh"; th_project "$ROOT")
  printf '%s/crew/ask-all/%s.json\n' "${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}" \
    "$(printf '%s' "$place" | cksum | cut -d' ' -f1)"
}

# The clone's own files, one per line. None when it is the root's own repo, whose file the root has
# already read, and never its umbrella's.
clone_files() {
  local top common main f
  [ -n "$CLONE" ] && top=$(git -C "$CLONE" rev-parse --show-toplevel 2>/dev/null) || return 0
  common=$(common_dir "$top")
  [ "$common" != "$(common_dir "$ROOT")" ] || return 0
  case "$common" in */.git) main=${common%/.git} ;; *) main=$top ;; esac
  f=$(cd "$top" && bash "$CONFIG" local 2>/dev/null) || f=''
  case "$f" in "$top"/*|"$main"/*) printf '%s\n' "$f" ;; esac
  [ ! -f "$top/.claude/highness.json" ] || printf '%s\n' "$top/.claude/highness.json"
  [ "$main" = "$top" ] || [ ! -f "$main/.claude/highness.json" ] || printf '%s\n' "$main/.claude/highness.json"
}

# The effective list (see the header).
effective() {
  local user team lf trusted=0 base='' src=default clone='' merge mrung how='' rc cmerge='' gfile='' never='' lost='' unmerged='' f m list files i=0 all=''
  user=${HIGHNESS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/highness/config.json}
  # The two files by name: the first line of `config.sh files` is either of them (highness#612).
  team=$(bash "$CONFIG" team 2>/dev/null | sed -n 1p) || team=''
  lf=$(bash "$CONFIG" local 2>/dev/null) || lf=''
  if [ -n "$team" ]; then
    how=$(bash "$CONFIG" trusted 2>/dev/null); rc=$?
    [ "$rc" = 0 ] && trusted=1
    [ "$rc" = 3 ] || how=''
  fi
  if [ "$trusted" = 1 ] && [ -n "$lf" ] \
      && base=$(jq -ce '.authority | select(type == "array")' "$lf" 2>/dev/null); then src=local
  elif [ "$trusted" = 1 ] \
      && base=$(jq -ce '.authority | select(type == "array")' "$team" 2>/dev/null); then src=team
  elif base=$(bash "$CONFIG" get --personal '.authority | select(type == "array") | tojson' 2>/dev/null) && [ -n "$base" ]; then src=personal
  else base=$(jq -c . "$DEFAULT" 2>/dev/null) || base='[]'; src=default
  fi
  if [ "$trusted" = 0 ]; then merge=$(bash "$CONFIG" get --personal '.crew.merge' 2>/dev/null) || merge=never
  else merge=$(bash "$CONFIG" get '.crew.merge' 2>/dev/null) || merge=never
  fi
  # What these two say themselves. A never holds over every other value and rung; where they only
  # narrow, a bad value is refused and an on_green counts for nothing. The clone's own only narrow.
  files=("$lf" "$team")
  while IFS= read -r f; do files+=("$f"); done < <(clone_files)
  for f in "${files[@]}"; do
    i=$((i + 1))
    [ -n "$f" ] || continue
    m=$(jq -r '.crew.merge | select(. != null)' "$f" 2>/dev/null) || m=''
    [ "$m" != never ] || never=$f
    [ "$trusted" = 0 ] || [ "$i" -gt 2 ] || continue
    case "$m" in ''|never) ;; on_green) [ "$i" -gt 2 ] || gfile=$f ;; *) merge=$m ;; esac
    list=$(jq -ce --arg f "$f" '.authority | select(type == "array") | [{file: $f, list: .}]' "$f" 2>/dev/null) || continue
    clone=$(printf '%s%s' "$clone" "$list" | jq -sc add)
    [ "$f" != "$team" ] || lost='the authority list'
  done
  case "$merge" in on_green) [ -z "$never" ] || merge=never ;; esac
  # An on_green that counts for nothing is said, unless a merge rung or a never has the word.
  [ -z "$gfile" ] || [ -n "$never" ] || [ "$merge" = on_green ] \
    || ! printf '%s' "$base" | jq -e 'any(.[]; type == "object" and .id == "merge") | not' >/dev/null 2>&1 || cmerge=on_green
  if [ -n "$cmerge" ] && ! bash "$CONFIG" has --personal '.crew.merge' >/dev/null 2>&1; then
    if [ -n "$how" ] && [ "$gfile" = "$team" ]; then lost="${lost:+$lost and }crew.merge on_green"
    # An umbrella the person said no to: nothing asks about it again.
    elif [ "$gfile" = "$team" ] && bash "$CONFIG" declined 2>/dev/null; then :
    else unmerged="crew.merge on_green in $gfile grants nothing: a repo's own file may only set never; if you want its workers to merge their own pull requests, set \"crew\": {\"merge\": \"on_green\"} under repos[\"<owner>/<repo>\"] (or at the top level, for every repo) in $user; \"never\" there ends this line"
    fi
  fi
  [ -n "$lost" ] || how=''
  case "$merge" in
    never) mrung='{"id":"merge","can":"merge the pull request","degree":"person","why":"crew.merge is never","held":null}' ;;
    on_green) mrung='{"id":"merge","can":"merge the pull request","degree":"alone","why":"crew.merge is on_green","held":null}' ;;
    *) mrung="{\"id\":\"merge\",\"can\":\"merge the pull request\",\"degree\":$(printf '%s' "$merge" | jq -Rc .),\"why\":\"crew.merge\",\"held\":null,\"error\":\"crew.merge '$merge' is not never or on_green\"}" ;;
  esac
  # The file being there is the word: one that does not read still says "ask".
  f=$(ask_all_file)
  [ ! -e "$f" ] || { all=$(jq -r '.at // empty' "$f" 2>/dev/null) && [ -n "$all" ] || all='a time not known'; }
  jq -nc --arg all "$all" --arg nowhere "$CLONE_LOST" --argjson base "$base" --arg src "$src" --argjson clone "${clone:-null}" --argjson m "$mrung" \
     --arg cfile "$team" --arg gfile "$gfile" --arg never "$never" --arg how "$how" --arg lost "$lost" --arg cmerge "$cmerge" --arg unmerged "$unmerged" "$JQ_DEFS"'
    ([$base | bad($src)] + [($clone // [])[].list | bad("repo file")]
     + (if $m.error then [$m.error] else [] end)) as $errors
    | [$base[] | select(type == "object") | . + {source: $src}] as $b
    | ($b + (if any($b[]; .id == "merge") then []
             else [$m | del(.error) + {source: "crew.merge", probe: "{{PROBE}} merge", match: "(gh pr|glab mr) merge"}] end)) as $b
    | reduce (($clone // [])[] | .file as $cf | .list[] | select(type == "object" and (.degree | deg) != null) | . + {_file: $cf}) as $c
        ({rungs: $b, ignored: (if $cmerge == "" then [] else
            ["\($gfile): crew.merge \($cmerge): a repo'"'"'s own file may only set never"] end)};
         ($c.id // null) as $id
         | (if $id == null then null else [.rungs[] | select(.id == $id)][0] end) as $have
         | if $have != null then
             if ($c.degree | deg) < ($have.degree | deg) then
               .rungs |= map(if .id == $id then . + {degree: $c.degree, source: "repo"}
                 + ($c | {why, held} | with_entries(select(.value != null))) else . end)
             elif ($c.degree | deg) > ($have.degree | deg) then
               .ignored += ["\($c._file): rung \($id) asks \($c.degree), wider than \($have.degree): a repo'"'"'s own file may only narrow"]
             else . end
           elif $id == null and any(.rungs[]; .id == null and .can == $c.can and .degree == $c.degree) then .
           elif ($c.degree | deg) <= 1 then .rungs += [$c | del(.probe, ._file) + {source: "repo"}]
           else .ignored += ["\($c._file): new rung \"\($c.can)\" at \($c.degree): a repo'"'"'s own file may add a rung only at pick or person"]
           end)
    | (if $never == "" then . else .rungs |= map(if .id == "merge" and .degree != "person"
         then . + {degree: "person", source: "repo", why: "crew.merge is never in \($never)", held: null} else . end) end)
    | (if $nowhere == "" then . else .rungs |= map(if .id == "merge" and .degree != "person"
         then . + {degree: "person", why: "the clone the ticket is worked in is not known", held: null} else . end) end)
    | {set: ($src != "default" or $clone != null), rungs, ignored, errors: $errors,
       unnamed: (if $how == "" then null else "\($lost) in \($cfile) grants nothing: \($how)" end),
       unmerged: (if $unmerged == "" then null else $unmerged end),
       ask_all: (if $all == "" then null else $all end)}
    | if .ask_all == null then . else .rungs |= map(if (.degree | deg) >= 2 then . + {was: .degree, degree: "pick"} else . end) end'
}

# Greedy word wrap of stdin at $WIDTH, continuation lines indented by two spaces.
wrap() {
  awk -v w="$WIDTH" '{
    n = split($0, a, " "); line = ""
    for (i = 1; i <= n; i++) {
      if (line == "") line = a[i]
      else if (length(line) + 1 + length(a[i]) <= w) line = line " " a[i]
      else { print line; line = "  " a[i] }
    }
    if (line != "") print line }'
}

cmd_list() { effective; }

cmd_merge() {
  local e; e=$(effective)
  printf '%s' "$e" | jq -e '.errors | length == 0' >/dev/null 2>&1 \
    || die "$(printf '%s' "$e" | jq -r '.errors | join("; ")')"
  printf '%s' "$e" | jq -r '[.rungs[] | select(.id == "merge")][0].degree'
}

cmd_ask() {
  local e; e=$(effective)
  printf '%s' "$e" | jq -e '.errors | length == 0' >/dev/null 2>&1 \
    || die "$(printf '%s' "$e" | jq -r '.errors | join("; ")')"
  printf '%s' "$e" | jq -r '
    def join_with($c): if length <= 1 then (.[0] // "")
      elif length == 2 then "\(.[0]) \($c) \(.[1])"
      else (.[:-1] | join(", ")) + ", \($c) " + .[-1] end;
    .set as $set | .ask_all as $all | [.rungs[] | select(.id != "merge")] as $r
    | ([$r[] | select(.degree == "pick") | .can]) as $pick
    | ([$r[] | select(.degree == "person") | .can]) as $person
    | ([$r[] | select(.degree == "alone") | .can]) as $alone
    | ([$r[] | select(.degree == "veto") | .can]) as $veto
    | (if $all then "- The person has turned everything to asking, since \($all). Go on with the work the ticket names, on your branch, but take no decision of your own: each choice you would have made and told of afterwards, and each change outside your branch, is an ask first. \"Everything else: decide\" does not hold until they turn it back." else empty end),
      (if ($pick | length) > 0 then "- Ask when the decision is a person'"'"'s: \($pick | join_with("or"))." else empty end),
      (if $set and ($person | length) > 0 then "- Never do these yourself, and never ask to: they are a person'"'"'s own: \($person | join_with("or"))." else empty end),
      (if $set and ($alone | length) > 0 then "- Yours to decide: \($alone | join_with("and"))." else empty end),
      (if ($veto | length) > 0 then "- Yours to do, then to say in the pull request what you did, so a person can reverse it: \($veto | join_with("and"))." else empty end),
      (if $set then "- When something outside blocks you on a decision the list above gives you (a hook, a permission rule, a forge right), do not work around it and do not quietly give up: ask it as a conflict, naming the decision and what blocked it, so a person fixes the list or the block." else empty end)' \
    | wrap
}

# Nothing while "ask about everything" is on.
cmd_ids() {
  effective | jq -r '[.rungs[] | select((.degree == "alone" or .degree == "veto") and (.id | type) == "string") | "\(.id) (\(.degree))"] | join(", ")'
}

# One rung's probe: allowed | blocked | failed: <why> | unchecked.
run_probe() { # <rung json> <dir>
  local p pc line out rc
  p=$(printf '%s' "$1" | jq -r '.probe // empty | strings')
  [ -n "$p" ] || { echo unchecked; return 0; }
  pc="bash $(q "$HERE/probe.sh")"
  line=$(printf '%s\n' "$p" | PC=$pc awk '{ s = $0; out = ""
    while ((i = index(s, "{{PROBE}}")) > 0) { out = out substr(s, 1, i - 1) ENVIRON["PC"]; s = substr(s, i + 9) }
    print out s }')
  out=$(cd "$2" && sh -c "$line" </dev/null 2>&1); rc=$?
  case "$rc $(printf '%s\n' "$out" | sed -n 1p)" in
    '0 allowed'|'0 blocked') printf '%s\n' "$out" | sed -n 1p ;;
    *) printf 'failed: exit %s%s\n' "$rc" "$(printf '%s' "$out" | grep . | tail -1 | sed 's/^/: /')" ;;
  esac
}

cmd_check() {
  local repo=$ROOT fmt=text e n i r res slug rc=0 rows='' urow
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo) repo=${2:-}; shift 2 ;;
      --json) fmt=json; shift ;;
      --section) fmt=section; shift ;;
      *) die "check: unknown argument '$1'" ;;
    esac
  done
  [ -d "$repo" ] || die "check: no directory: $repo"
  CLONE=$(cd "$repo" && pwd -P)
  e=$(effective)
  urow='(.unnamed // empty | {section: "authority", group: "you",
          title: "what this umbrella lets agents do is not in force", next: .}),
        (.ask_all // empty | {section: "authority", group: "later",
          title: "agents ask about everything here, on your word, since \(.)", next: "back to the list: crew.sh authority ask-all off"})'
  if [ "$fmt" = section ] && [ "$(printf '%s' "$e" | jq -r .set)" != true ]; then
    printf '%s' "$e" | jq -c "$urow"; return 0
  fi
  n=$(printf '%s' "$e" | jq '.rungs | length')
  i=0
  while [ "$i" -lt "$n" ]; do
    r=$(printf '%s' "$e" | jq -c ".rungs[$i]"); i=$((i + 1))
    res=$(run_probe "$r" "$repo")
    rows="$rows$(printf '%s' "$r" | jq -c --arg res "$res" '
      # The enforcers are set for the list itself, not for the "ask about everything" over it.
      (.was // .degree) as $deg | ($deg | {"person": 0, "pick": 1, "veto": 2, "alone": 3}[.] // 0) as $d
      | . + {result: $res,
             mismatch: (if $d >= 2 and $res == "blocked" then "the list gives it to the agent (\($deg)), the enforcer blocks it"
                        elif $d <= 1 and $res == "allowed" then "the list reserves it (\($deg)), the enforcer permits it"
                        else null end)}')
"
  done
  printf '%s' "$rows" | grep '"mismatch":"' >/dev/null && rc=1
  case "$fmt" in
    json) printf '%s' "$rows" ;;
    section)
      printf '%s' "$rows" | jq -c --arg repo "$repo" '
        if .mismatch then {section: "authority", group: "you", title: "\(.can): \(.mismatch)",
            next: "grant or remove the right, or move the rung (probes ran in \($repo))"}
        elif (.result | startswith("failed")) then {section: "authority", group: "others",
            title: "\(.can): the probe \(.result)", next: "fix the probe, or drop it to leave the rung unchecked"}
        else empty end'
      printf '%s' "$e" | jq -c "$urow"',
        (.errors[] | {section: "authority", error: .})' ;;
    *)
      slug=$(git -C "$repo" config --get remote.origin.url 2>/dev/null) || slug='no origin'
      printf 'Authority list at %s (%s). Probes ran in %s (%s).\n' "$ROOT" \
        "$(printf '%s' "$e" | jq -r 'if .set then "declared" else "none declared: highness'"'"'s default and crew.merge" end')" "$repo" "$slug"
      printf '%s' "$e" | jq -r '.ask_all // empty | "\nAsk about everything is on, since \(.): agents ask first about what the list gives them. Back to the list: crew.sh authority ask-all off"'
      printf '%s' "$rows" | jq -r '
        "\n\(.id // "-")  \(.degree)\(if .was then " (in the list: \(.was))" else "" end)  \(.can)  [\(.source)]",
        "  why: \(.why // "-")",
        "  held: \(if .held then .held else "no: simply not reached yet" end)",
        "  probe: \(.result)\(if .mismatch then "  MISMATCH: " + .mismatch else "" end)"'
      printf '%s' "$e" | jq -r '((.unnamed, .unmerged) // empty | "\nnot in force: " + .), (.ignored[] | "\nignored: " + .), (.errors[] | "\nerror: " + .)' ;;
  esac
  return "$rc"
}

cmd_conflicts() {
  local e; e=$(effective)
  jq -c --argjson rungs "$(printf '%s' "$e" | jq -c '[.rungs[] | .degree = (.was // .degree) | select((.degree == "alone" or .degree == "veto") and (.match | type) == "string" and .match != "")]')" '
    select(type == "object") | . as $d
    | ($d.command // $d.path // $d.input // "" | tostring) as $t
    | $rungs[] | select(. as $r | try ($t | test($r.match)) catch false)
    | "\(.id // "-") (\(.degree)): \(.can) — denied by \($d.by // "?") (\($d.rule // "?"))\(if $d.time then " at " + $d.time else "" end): \($t[0:200])"' 2>/dev/null
}

case "${1:-}" in
  list) cmd_list ;;
  merge) cmd_merge ;;
  ask) cmd_ask ;;
  ids) cmd_ids ;;
  ask-all-file) ask_all_file ;;
  check) shift; cmd_check "$@" ;;
  conflicts) cmd_conflicts ;;
  *) sed -n '2,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
