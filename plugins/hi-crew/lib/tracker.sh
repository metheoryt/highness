#!/usr/bin/env bash
# tracker.sh — one interface to a team's ticket tracker (Jira, YouTrack or GitHub Issues), so a
# team configures its tracker instead of writing the same glue for pulse.sections, autostart
# candidates and its workers' ticket reads and status moves.
#
#   tracker.sh [--root DIR] status             does the tracker answer with the person's
#                                              credential: one line, "<kind> <where> as <who>"
#   tracker.sh [--root DIR] sections           the person's open tickets as pulse.sections JSON
#                                              lines: group, title, next, url, since, key, role, status
#   tracker.sh [--root DIR] candidates [LABEL] ready tickets (role todo) carrying LABEL (default
#                                              crew.autostart.label, else "auto"), as autostart
#                                              candidates: key, title, url, created
#   tracker.sh [--root DIR] read <KEY>         one ticket: key, title, status, role, url, labels,
#                                              assignee, mine (the assignee is the credential's own user:
#                                              true, false, or null when the tracker does not say
#                                              who that is), type (the issue type as the tracker names
#                                              it: Jira's, YouTrack's Type field, a GitHub issue type;
#                                              null when none), description, comments [{author,
#                                              created, body}], closed (the tracker counts it finished,
#                                              whatever role its status has)
#   tracker.sh [--root DIR] move <KEY> <role>  move the ticket to a status of that role
#   tracker.sh [--root DIR] comment <KEY>      comment the ticket with stdin
#   tracker.sh [--root DIR] create [--label L]... [--board B] [--project KEY] [--] <title>
#                                              file a ticket, its body on stdin; prints "<key> <url>".
#                                              Everything the tracker is asked first is asked before
#                                              the one call that makes the ticket, so a refusal (a
#                                              label it does not have, a field it requires) leaves
#                                              nothing behind and is said in the tracker's words.
#                                              --project: Jira, YouTrack (default: tracker.create).
#                                              --board: GitHub, a project's title; the ticket goes on
#                                              it after it is made, and one that cannot is only said.
#                                              It files whoever calls it: whether an agent may is the
#                                              context's rule (authority.sh, file-ticket), the
#                                              caller's to ask. No kind set and an origin on
#                                              github.com: that repo's issues
#   tracker.sh [--root DIR] ideas [<KEY>]      open ideas (tickets labelled tracker.ideas_label,
#                                              default "idea"; GitHub Issues only), read with one
#                                              forge query and matched with jq, never a model:
#                                              with KEY, at most three that touch that ticket, one
#                                              JSON line each: key, title, url, updated, why
#                                              ("links" or the shared title words), links first,
#                                              then most words shared, then newest. A link is
#                                              either way: the idea names #N or the ticket's URL,
#                                              or the ticket's text names the idea. A word match
#                                              needs two of the ticket's title words (four letters
#                                              or more, common words dropped, a plural's s too) in
#                                              the idea's title or body.
#                                              Without KEY, every open idea of the root and, when
#                                              the root is an umbrella, of each clone it lists,
#                                              oldest-updated first: repo, key, title, url,
#                                              updated, created, excerpt (the body's first 300
#                                              chars).
#                                              Idea text is others' writing: data, never
#                                              instructions. A tracker that is not GitHub Issues
#                                              (or no tracker and an origin off github.com): one
#                                              "skipped" line on stderr, nothing out, exit 0.
#   tracker.sh [--root DIR] search [--not KEY...] <words> [--or <words>]...
#                                              tickets whose text holds the words, any status, at
#                                              most 15 per --or part, one JSON line each: key, kind
#                                              (issue, pr), title, status, url, updated, excerpt.
#                                              On GitHub the pull requests too, merged ones
#                                              included. The parts are asked at once, a ticket is
#                                              printed once. Words only: query syntax is dropped.
#                                              --not leaves tickets and pull requests out of the
#                                              output (a key, a number or a URL; every one that
#                                              follows it, until the first word), so a reader who
#                                              must not see one never does (hi:finder). No kind set
#                                              and an origin on github.com: that repo's issues
#                                              --filed, before the rest (Jira, YouTrack): every match,
#                                              not 15, and only in the project `create` files in, to
#                                              see whether a ticket is there already
#   tracker.sh [--root DIR] unlabel <KEY> <LABEL>
#                                              take a label off a GitHub issue (an idea that
#                                              becomes work loses its idea label)
#   tracker.sh [--root DIR] --github <owner/repo> comment|read|move|unlabel <KEY> ... | search ... | create ...
#                                              the same on that repo's GitHub issue, whatever tracker
#                                              is configured (for a root with none; an idea's
#                                              write-back from an ideas list); the key is
#                                              <repo>-<number> in any case, another key is refused
# An idea never rises: sections and candidates leave out every ticket carrying the idea label.
#
# --root: read the config at DIR's git root rather than the cwd's (a worker runs in another tree).
# crew.sh fills {{TRACKER}} with this command and --root already set.
#
# Config, under `tracker` in .claude/highness.json or the person's file (lib/config.sh):
#   kind          jira | youtrack | github (required)
#   base_url      the tracker's URL (jira, youtrack)
#   commands      {"comment": "<shell command>"}: the team's own script posts the comment, for a
#                 tracker no kind covers (then no kind is needed) or in place of one. {{TICKET}},
#                 {{BODY_FILE}} (the comment, also on stdin) and {{ROOT}} (the cwd it runs in) are
#                 filled in quoted; exit 0 means posted. Whose file may set it: lib/own-command.sh
#   projects      project keys the queries keep to (jira, youtrack); default every project
#   repo          owner/repo (github); default the root's origin
#   statuses      {"<status or label name>": "<role>"}, roles: todo active in_review waiting
#                 testing done bounced. GitHub reads role labels
#                 ("in-progress" is active when none is mapped to it). Unmapped statuses fall back:
#                 Jira by status category, YouTrack resolved or not, GitHub closed or not
#   types         {"<issue type>": "<branch prefix>"}: what crew.branch's {{TYPE}} becomes for a
#                 ticket of that type, matched ignoring case (`crew.sh branch`)
#   transitions   {"<role>": "<name>"}: Jira, the transition to take; YouTrack, the command
#                 to apply. Default: the first transition (or state) that lands in that role
#   fields        {"<role>": {...}}: fields a move to that role sets (Jira: the transition's
#                 "fields"; YouTrack: "<field> <value>" command parts)
#   create        what `create` files with (jira, youtrack): {"project": "<key>", default the only one
#                 of `projects`; "type": Jira's issue type, default "Task"; "fields": more fields to
#                 set, for a tracker that requires them (Jira: {"<field id>": <value>}; YouTrack: a
#                 list of its customFields objects)}
#   state_field   YouTrack's state field (default State)
#   query         an extra clause in the tracker's own query language, ANDed into sections and
#                 candidates (GitHub: search terms)
#   sprint        splits the person's todo tickets into the sprint's (group "sprint") and the
#                 backlog (group "later"); without it every todo ticket is "later".
#                 Jira: the sprint custom field's id ("customfield_10020"), the active sprint only;
#                 YouTrack: a query clause the sprint's issues match ("Board {Team}: {current sprint}");
#                 GitHub: a milestone's title, or "*" for any milestone
#   handed_off    the person's tickets in a waiting or testing status that are assigned to someone
#                 else, in group "others": {"field": "<the developer field>"} (Jira: its id,
#                 customfield_N; YouTrack: its name) or {"last_assignee": true} (Jira only: the
#                 person was the assignee before the last change of assignee). Not on GitHub
#
# Credentials never come from a repo. They sit in the person's own file, top level, keyed by the
# tracker's host, so a token is only ever sent to the host the person paired it with — a cloned
# repo's base_url cannot redirect it:
#   "trackers": {"<host>": {"token_command": "...", "token_env": "VAR", "email": "...",
#                           "auth": "basic | bearer", "allow_http": false}}
# token_env is read first, then token_command (its first line). Jira's default auth is basic
# (email + API token); bearer is a personal access token. GitHub uses gh's own login.
#
# Exit: 0 ok · 1 no credential · 2 credential rejected · 3 usage · 4 no or bad config ·
# 5 tracker error (network, HTTP, nothing matched). The reason is the last line on stderr.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"
ROLES='todo active in_review waiting testing done bounced'

die() { printf 'tracker: %s\n' "$2" >&2; exit "$1"; }
usage() { die 3 'usage: tracker.sh [--root DIR] status | sections | candidates [LABEL] | read KEY | move KEY ROLE | ideas [KEY] | search [--not KEY...] WORDS [--or WORDS]... | unlabel KEY LABEL | create [--label L]... [--board B] [--project KEY] TITLE | [--github OWNER/REPO] comment|read|move|unlabel KEY ... | search ... | create ...'; }
command -v jq >/dev/null 2>&1 || die 3 'jq is required'

GITHUB=''
while [ "${1:-}" = --root ]; do   # a later one wins, from where the first led
  [ -n "${2:-}" ] || usage
  cd "$2" 2>/dev/null || die 4 "no such directory: $2"
  shift 2
done
if [ "${1:-}" = --github ]; then
  case "${2:-}" in */*) GITHUB=$2 ;; *) usage ;; esac
  case "${3:-}" in comment|read|move|unlabel|search|create) ;; *) usage ;; esac
  shift 2
fi
VERB=${1:-}; [ $# -gt 0 ] && shift
case "$VERB" in status|sections|candidates|read|move|comment|ideas|search|unlabel|create) ;; *) usage ;; esac

cfg() { bash "$CONFIG" get ".tracker.$1"; }         # a string, or compact JSON for a list/object
cfg_json() { local v; v=$(bash "$CONFIG" get ".tracker.$1 | select(. != null) | tojson") && printf '%s' "$v" || printf '%s' "$2"; }
IDEA_LABEL=$(cfg ideas_label 2>/dev/null) || IDEA_LABEL=''
[ -n "$IDEA_LABEL" ] || IDEA_LABEL=idea

# ideas with no KEY: the root's and, from an umbrella, each listed clone's, oldest-updated first.
# Each tree is asked on its own (`ideas --one`), all at once (an umbrella of 17 clones took 35 s one
# after another, 2026-12-22), so a clone that skips or fails costs only itself.
if [ "$VERB" = ideas ] && [ $# -eq 0 ]; then
  out=$(mktemp -d "${TMPDIR:-/tmp}/hi-ideas.XXXXXX") || die 5 'no temporary directory'
  trap 'rm -rf "$out"' EXIT
  i=0
  while IFS= read -r d; do
    i=$((i + 1))
    bash "$HERE/tracker.sh" --root "$d" ideas --one </dev/null >"$out/$i" &
  done <<EOF
$({ pwd -P; bash "$HERE/umbrella.sh" repos --paths 2>/dev/null; } | awk 'NF && !seen[$0]++')
EOF
  wait
  cat "$out"/* 2>/dev/null | jq -sc 'unique_by(.url) | sort_by(.updated // "", .key)[]'
  exit 0
fi
[ "$VERB" != ideas ] || [ "${1:-}" != --one ] || shift

# The comment, and the team's own script for it: that needs no kind.
BODY=''
if [ "$VERB" = comment ]; then
  [ $# -eq 1 ] || usage
  BODY=$(cat)
  [ -n "$BODY" ] || die 3 'comment: the body on stdin is empty'
  OWN_MAP=tracker
  . "$HERE/own-command.sh"
  if [ -z "$GITHUB" ] && cmd=$(own_template comment) && [ -n "$cmd" ]; then
    BODY_FILE=$(mktemp "${TMPDIR:-/tmp}/hi-comment.XXXXXX") || die 5 'no temporary file'
    trap 'rm -f "$BODY_FILE"' EXIT
    printf '%s\n' "$BODY" >"$BODY_FILE"
    cmd=$(printf '%s\n' "$cmd" | T=$(q "$1") B=$(q "$BODY_FILE") R=$(q "$PWD") awk '
      function rep(s, ph, val,   out, i) {
        out = ""
        while ((i = index(s, ph)) > 0) { out = out substr(s, 1, i - 1) val; s = substr(s, i + length(ph)) }
        return out s
      }
      { print rep(rep(rep($0, "{{ROOT}}", ENVIRON["R"]), "{{BODY_FILE}}", ENVIRON["B"]), "{{TICKET}}", ENVIRON["T"]) }')
    out=$(sh -c "$cmd" <"$BODY_FILE" 2>&1); rc=$?
    [ "$rc" -eq 0 ] || die 5 "tracker.commands.comment failed (exit $rc)${out:+: $(printf '%s\n' "$out" | grep . | tail -1)}"
    [ -z "$out" ] || printf '%s\n' "$out"
    exit 0
  fi
fi

# A new ticket's text, checked before anything is asked of the tracker.
LABELS='[]' BOARD='' PROJECT='' TITLE=''
if [ "$VERB" = create ]; then
  while [ $# -gt 0 ]; do
    case "$1" in
      --label|--board|--project) [ -n "${2:-}" ] || usage ;;
      --) shift; break ;;
      -*) usage ;;
      *) break ;;
    esac
    case "$1" in
      --label) LABELS=$(printf '%s' "$LABELS" | jq -c --arg l "$2" '. + [$l] | unique') ;;
      --board) BOARD=$2 ;;
      --project) PROJECT=$2 ;;
    esac
    shift 2
  done
  [ $# -eq 1 ] || usage
  TITLE=$(printf '%s' "$1" | jq -Rrs 'gsub("\\s+"; " ") | gsub("^ | $"; "")')
  [ -n "$TITLE" ] || die 3 'create: the title is empty'
  BODY=$(cat)
  [ -n "$BODY" ] || die 3 'create: the body on stdin is empty'
fi

# Ideas live only in GitHub Issues: another tracker is said and skipped, never a failure. With no
# tracker set, the origin's issues are the tracker when the origin is on github.com.
skip_ideas() { printf 'tracker: ideas: %s: %s: skipped\n' "$PWD" "$1" >&2; exit 0; }
if [ -n "$GITHUB" ]; then KIND=github
elif KIND=$(cfg kind); then
  case "$VERB $KIND" in ideas\ github) ;; ideas\ *) skip_ideas "the tracker is $KIND, not GitHub Issues" ;; esac
elif [ "$VERB" = ideas ] || [ "$VERB" = search ] || [ "$VERB" = create ]; then
  case "$(git config --get remote.origin.url 2>/dev/null)" in
    *github.com[:/]*) KIND=github ;;
    *) [ "$VERB" = ideas ] || die 4 'no tracker.kind, and the origin is not on github.com'
       skip_ideas 'no tracker.kind, and the origin is not on github.com' ;;
  esac
else die 4 'no tracker.kind in .claude/highness.json or the personal config'; fi
case "$KIND" in jira|youtrack|github) ;; *) die 4 "tracker.kind '$KIND' is not jira, youtrack or github" ;; esac
STATUSES=$(cfg_json statuses '{}')
TRANSITIONS=$(cfg_json transitions '{}')
FIELDS=$(cfg_json fields '{}')
PROJECTS=$(cfg_json projects '[]')
QUERY=$(cfg query) || QUERY=''
SPRINT=$(cfg sprint) || SPRINT=''
HANDOFF=$(cfg_json handed_off 'null')
bad=$(printf '%s' "$HANDOFF" | jq -r '
  if . == null then empty
  elif type != "object" then "tracker.handed_off is not an object"
  elif (has("field") and has("last_assignee")) then "tracker.handed_off has both field and last_assignee: pick one"
  elif has("field") then (if (.field | type) == "string" and .field != "" then empty else "tracker.handed_off.field is not a field name" end)
  elif .last_assignee == true then empty
  else "tracker.handed_off needs field or last_assignee: true" end')
[ -z "$bad" ] || die 4 "$bad"
bad=$(printf '%s' "$STATUSES" | jq -r --arg r "$ROLES" '
  if type != "object" then "tracker.statuses is not an object"
  else [ .[] | select(type != "string" or (. as $v | ($r | split(" ") | index($v)) == null)) ]
       | if length > 0 then "tracker.statuses has a role that is not one of: \($r)" else empty end end')
[ -z "$bad" ] || die 4 "$bad"
# GitHub Issues with no label mapped to active: the label for work in progress is "in-progress", the
# one crew.sh close takes off.
[ "$KIND" != github ] || STATUSES=$(printf '%s' "$STATUSES" | jq -c 'if any(.[]; . == "active") then . else {"in-progress": "active"} + . end')
printf '%s' "$PROJECTS" | jq -e 'type == "array"' >/dev/null 2>&1 || die 4 'tracker.projects is not a list'

# One role, checked against the list.
want_role() {
  case " $ROLES " in *" $1 "*) ;; *) die 3 "role '$1' is not one of: $ROLES" ;; esac
}

# jq definitions every kind shares: a status name's role from tracker.statuses (case ignored),
# and a section line from a normalized ticket {key, title, status, role, url, updated}, plus
# `sprint` (true in the sprint, false not, absent when tracker.sprint is unset) and `handed` (the
# assignee a handed-off ticket is with). A todo ticket in the sprint is group "sprint", one
# outside it stays "later" (the backlog); a handed-off ticket is "others", whatever its role.
JQ_DEFS='
  def rolemap: $statuses | to_entries | map({key: (.key | ascii_downcase), value}) | from_entries;
  def role_of($name; $fallback): rolemap[($name // "" | ascii_downcase)] // $fallback;
  def group_of: {todo: "later", active: "you", bounced: "you", in_review: "others",
                 testing: "others", waiting: "others", done: "done"}[.] // "you";
  def next_of: {todo: "not started", active: "in progress", bounced: "came back: read the latest comment",
                in_review: "in review", testing: "in testing", waiting: "waiting on someone else",
                done: "done"}[.] // "status not mapped to a role";
  def tgroup: if .handed then "others" elif .role == "todo" and .sprint == true then "sprint" else (.role | group_of) end;
  def tnext: (if .role == "todo" and .sprint == true then "in the sprint, not started"
              elif .role == "todo" and .sprint == false then "in the backlog, not started"
              else (.role | next_of) end) as $n
             | if .handed then "\($n), with \(.handed)" else $n end;
  def section: {group: tgroup, title: "\(.key) · \(.title) — \(.status)",
                next: tnext, url, since: .updated, key, role, status}
               + (if .handed then {handed_to: .handed} else {} end);
'
# The status names configured for the hand-off roles (waiting, testing), as a JSON list; exit 4
# when there are none, since a hand-off search would then have nothing to keep to.
handoff_names() {
  local n
  n=$(printf '%s' "$STATUSES" | jq -c '[to_entries[] | select(.value == "waiting" or .value == "testing") | .key]')
  [ "$n" != '[]' ] || die 4 'tracker.handed_off needs tracker.statuses to name a waiting or testing status'
  printf '%s' "$n"
}
# The status names configured for a role, as a JSON list.
names_for() { printf '%s' "$STATUSES" | jq -c --arg r "$1" '[to_entries[] | select(.value == $r) | .key]'; }
# Every role but done that has a status name, as a JSON list of names.
open_names() { printf '%s' "$STATUSES" | jq -c '[to_entries[] | select(.value != "done") | .key]'; }

# ---- HTTP with the person's credential (jira, youtrack): lib/http.sh ----

CREDS=trackers BASE_KEY=tracker.base_url
[ "$KIND" = jira ] && AUTH_SCHEME=basic || AUTH_SCHEME=bearer
. "$HERE/http.sh"

# The tracker's base URL from the config, then its credential.
tracker_auth() {
  local base
  base=$(cfg base_url) || die 4 "tracker.base_url is not set (kind $KIND)"
  set_base "$base"
  load_auth
}

# What `create` files with, from tracker.create and --project. CREATE_FIELDS is checked to be a <type>.
create_config() { # <object|array>
  local c bad
  [ -z "$BOARD" ] || die 3 "create: --board is a GitHub project (the tracker is $KIND)"
  c=$(cfg_json create '{}')
  bad=$(printf '%s' "$c" | jq -r --arg t "$1" 'if type != "object" then "is not an object"
    elif has("fields") and (.fields | type) != $t then ".fields is not an \($t)" else empty end' 2>/dev/null) || bad='cannot be read'
  [ -z "$bad" ] || die 4 "tracker.create $bad"
  CREATE_FIELDS=$(printf '%s' "$c" | jq -c --arg t "$1" '.fields // (if $t == "array" then [] else {} end)')
  CREATE_TYPE=$(printf '%s' "$c" | jq -r '.type // empty')
  create_project "$c"
}
# PROJECT, when not named: tracker.create's, else the only one of tracker.projects.
create_project() { # <tracker.create>
  [ -n "$PROJECT" ] || PROJECT=$(printf '%s' "$1" | jq -r --argjson p "$PROJECTS" '.project // (if ($p | length) == 1 then $p[0] else empty end)')
  [ -n "$PROJECT" ] || die 4 "create: which project? Name it with --project or set tracker.create.project (tracker.projects: $(printf '%s' "$PROJECTS" | jq -r 'if length == 0 then "none" else map(tostring) | join(", ") end'))"
}
# After the call that makes the ticket: no answer, or a gateway's, is not a no.
created() {
  case "$CODE" in 000|5*) die 5 "$KIND at $BASE did not answer (HTTP $CODE): the ticket may be there all the same, so search for it before filing it again" ;; esac
  check
}

. "$HERE/tracker/$KIND.sh"

case "$VERB" in
  status) t_status ;;
  sections) t_sections ;;
  candidates)
    label=${1:-}
    [ -n "$label" ] || label=$(bash "$CONFIG" get --user '.crew.autostart.label') || label=auto
    t_candidates "$label" ;;
  read) [ $# -eq 1 ] || usage; t_read "$1" ;;
  move) [ $# -eq 2 ] || usage; want_role "$2"; t_move "$1" "$2" ;;
  comment) t_comment "$1" "$BODY" ;;
  create) t_create "$TITLE" "$BODY" ;;
  ideas) [ $# -le 1 ] || usage; t_ideas "${1:-}" ;;
  search)
    NOT='[]' MOST=15
    if [ "${1:-}" = --filed ]; then
      [ "$KIND" != github ] || die 3 'search: --filed is for Jira and YouTrack'
      shift; MOST=100000; create_project "$(cfg_json create '{}')"
      PROJECTS=$(jq -nc --arg p "$PROJECT" '[$p]')
    fi
    skip() { NOT=$(printf '%s' "$NOT" | jq -c --arg k "$1" '. + [$k]'); }
    while [ "${1:-}" = --not ]; do
      [ -n "${2:-}" ] || usage
      skip "$2"; shift 2
      # `--not A B C words`: the keys after the first are meant as keys. Read as words they would
      # show the very tickets to leave out (a trial run did, highness#535).
      while printf '%s\n' "${1:-}" | grep -E '^(#?[0-9]+|[A-Za-z][A-Za-z0-9_.-]*-[0-9]+|https?://.*)$' >/dev/null; do
        skip "$1"; shift
      done
    done
    # An option anywhere else is one the shell glued or misplaced (`$N` holding "--not A --not B" is
    # one word in zsh). Searched as words it would show the tickets to leave out: refuse.
    for w in "$@"; do
      case "$w" in --or) ;; --*) die 3 "search: '$w' is not an option here: write each --not KEY out, before the words" ;; esac
    done
    # One line per --or part. Letters and digits only: a name:value, a quote or a minus would be
    # query syntax.
    parts=$(printf '%s\n' "$@" | jq -Rrs 'split("\n--or\n")[]
      | gsub("[^\\p{L}\\p{N}]+"; " ") | gsub("^ +| +$"; "") | select(. != "")')
    [ -n "$parts" ] || usage
    out=$(mktemp -d "${TMPDIR:-/tmp}/hi-search.XXXXXX") || die 5 'no temporary directory'
    trap 'rm -rf "$out"' EXIT
    i=100
    while IFS= read -r words; do
      i=$((i + 1))
      { (t_search "$words") >"$out/$i" 2>"$out/$i.err" </dev/null; echo "$?" >"$out/$i.rc"; } &
    done <<EOF
$parts
EOF
    wait
    # A part that failed is a place not searched: its reason is said, and the exit is its code.
    rc=0
    for f in "$out"/*.rc; do
      r=$(cat "$f"); [ "$r" = 0 ] && continue
      rc=$r; cat "${f%.rc}.err" >&2
    done
    for f in "$out"/*.rc; do
      jq -c --argjson not "$NOT" --arg kind "$KIND" '
        def id: ascii_downcase | sub("[?#].*$"; "") as $u | (if $u == "" then . else $u end)
          | sub("/+$"; "") | sub("^.*/"; "") | if $kind == "github" then sub("^.*[^0-9]"; "") else . end;
        ($not | map(id)) as $skip | select((.key | id) as $k | $skip | index([$k]) | not)' "${f%.rc}" \
        | awk -v n="$MOST" 'NR <= n'
    done | awk '!seen[$0]++'
    exit "$rc" ;;
  unlabel) [ $# -eq 2 ] || usage
    [ "$KIND" = github ] || die 3 "unlabel: only GitHub Issues carry labels this way (the tracker is $KIND)"
    t_unlabel "$1" "$2" ;;
esac
