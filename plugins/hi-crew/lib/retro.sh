#!/usr/bin/env bash
# retro.sh — the short retro the coordinator runs on a ticket before `crew.sh close <KEY>`.
#
# The coordinator runs it in its own session (no headless job, no timer, no other account);
# reference/retro.md is the procedure. This script does the mechanical parts:
#
#   retro.sh gather <KEY>                 what to read, as one bounded bundle: the ticket's facts,
#                                         its spec, PR and ticket, every transcript of the worker
#                                         (a restarted or resumed one has several) and the
#                                         signals in them (tool errors, asks, interrupts,
#                                         usage-limit stops, stalls), the denial log's lines for
#                                         those sessions, the ticket's
#                                         choice records. Each part says "none" or "not found"
#                                         on its own: a missing part never stops the retro
#   retro.sh file <KEY> <findings.json>   file at most 3 findings, a JSON array of
#                                         {"kind": "tool|brief|decision", "title", "body",
#                                          "repo"?, "dup"?}. Each is filed once: deduplicated
#                                         against open items, else created. One line per finding,
#                                         kind<TAB>title<TAB>result, where result is the created
#                                         key or URL, "dup <key>", or "failed: <why>" (exit 1)
#   retro.sh comment <KEY> [<note file>]  post the retro comment on the ticket: its first line is
#                                         `<!-- hi:retro -->` (so a readout can count retros), then
#                                         the marker, what was filed (or "no findings") and the
#                                         note. Records retro_at in the facts; `crew.sh close` warns
#                                         when it is missing
#
# Where the comment goes: the config command crew.retro_comment, read at the ticket's root, with
# {{TICKET}} {{BODY_FILE}} {{ROOT}} replaced by shell-quoted values; exit 0 means posted. Else
# tracker.sh comment: the root's tracker when tracker.kind or tracker.commands.comment (a tracker
# no built-in kind covers, through the team's own script) is set there; else the same of the clone
# the facts' "repo" names (repo_origin; a workspace already removed: the repo of the facts' "pr"), whose config may come from another umbrella or the person's
# repos.<owner>; else, with that clone's origin on GitHub, its issue <repo>-<number>. A repo on
# another forge with no tracker set is refused, saying what to set.
#
# Where findings go: the config command crew.retro_sink, read at the ticket's root, with
# {{KIND}} {{TITLE}} {{BODY_FILE}} {{TICKET}} {{ROOT}} replaced by shell-quoted values. It prints
# the created key or URL, or `dup <key>` when an open item already says it (its last output line
# counts). Unset: GitHub issues through gh, deduplicated by title against the open issues, in
#   - the finding's own "repo" (owner/repo: a tool fault goes to the tool's repo);
#   - for kind "brief" (a gap in the worker spec), the repo this plugin came from;
#   - else the ticket's own repo (the facts' "repo": owner/repo, or an Orca selector such as
#     path:<clone>, resolved to that clone's owner/repo);
#   - else the root's own repo. Kind "decision" gets the label needs-decision when the repo has it.
# A finding with "dup" set (the coordinator found the open item itself) is not filed again.
# Bodies are measured facts, never a person's words; $HOME in them becomes ~ before filing.
#
# The denial log: JSON lines at ${HIGHNESS_STATE:-${XDG_STATE_HOME:-~/.local/state}/highness}/
# denials.jsonl (HI_RETRO_DENIALS overrides), written by hi-guard (lib/denials.sh: its own denies
# and asks, and Claude Code's PermissionDenied), one object per denial with "session" and "cwd"; the retro keeps the lines of the worker's session or workspace. Absent: "no denial log".
#
# Proposed preference lines and team-rule drafts from the choice records (the `choices` part of
# the bundle) are lib/prefs.sh's; this script only hands those records over.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"
CREW="$HERE/crew.sh"
. "$HERE/ws.sh"                        # WS_PATH: the facts' `workspace` as a path, either form
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
DIR="$STATE/crew"
MAX=3
LINES=${HI_RETRO_LINES:-20}            # at most this many lines per kind of signal
STALL=${HI_RETRO_STALL_MIN:-15}        # a gap of this many minutes in the transcript is a stall

die() { printf 'retro: %s\n' "$*" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || die 'jq is required'

# One shell word: 'it''s' -> 'it'\''s'.
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# The ticket's facts, open or the latest closed copy.
facts() { # <KEY>
  bash "$CREW" get --any "$1" 2>/dev/null
}
fact() { printf '%s' "$1" | jq -r --arg k "$2" '.[$k] // empty | if type == "string" then . else tojson end'; }

# owner/repo of a checkout's github.com origin; nothing for any other forge.
gh_slug() { # <dir>
  local u; u=$(git -C "$1" config --get remote.origin.url 2>/dev/null) || return 1
  case "$u" in *github.com[:/]*) ;; *) return 1 ;; esac
  u=${u%/}; u=${u%.git}; u=${u#*github.com}; u=${u#[:/]}
  case "$u" in */*) printf '%s\n' "$u" ;; *) return 1 ;; esac
}

# What a checkout's origin is, as forge.sh tells it without asking the forge (an ssh alias
# resolved): <kind><TAB><host><TAB><owner/repo><TAB><dir>, kind github, forgejo or unknown.
dir_origin() { # <dir>
  [ -d "$1" ] || return 1
  (cd "$1" && bash "$HERE/forge.sh" repo 2>/dev/null </dev/null) | jq -er --arg d "$1" '[.kind, .host, .repo, $d] | @tsv' 2>/dev/null
}

# The same for a repo value as the facts or a finding hold it: owner/repo itself, or what a
# coordinator may record for a clone: path:<dir> (autostart, adopt) or a bare /dir; id:…, name:…, a
# bare Orca repo id or a short clone name, asked of Orca, then a short name of the umbrella at
# <root>. The prefixes are matched before */*: path:/a/b has a slash too. An owner/repo says no
# host: it is the workspace's when that is a clone of it, else the PR's when that is in it, else that
# of the one Orca repo of that name, else GitHub's. With no checkout of it here the last field is
# empty. Nothing (exit 1) for a value naming no repo.
repo_origin() { # <value> [<root>] [<workspace>] [<pr url>]
  local v=$1 p o
  case "$v" in
    '') return 1 ;;
    path:*) dir_origin "${v#path:}" ;;
    /*) dir_origin "$v" ;;
    *:*|*/*)
      case "$v" in
        id:*|name:*) ;;
        *:*|*/*/*|*/|/*) return 1 ;;
        *)
          o=$(dir_origin "${3:-}") && [ "$(lower "$(printf '%s' "$o" | cut -f3)")" = "$(lower "$v")" ] && { printf '%s\n' "$o"; return 0; }
          o=$(pr_origin "${4:-}") && [ "$(lower "$(printf '%s' "$o" | cut -f3)")" = "$(lower "$v")" ] && { printf '%s\n' "$o"; return 0; }
          o=$(orca_clone "/$v") && { printf '%s\n' "$o"; return 0; }
          printf 'github\tgithub.com\t%s\t\n' "$v"; return 0 ;;
      esac
      orca_origin "$v" ;;
    *[!A-Za-z0-9._-]*) return 1 ;;
    *)
      orca_origin "$v" && return 0
      [ -n "${2:-}" ] && p=$(cd "$2" 2>/dev/null && bash "$HERE/umbrella.sh" resolve --issue "$v#1" 2>/dev/null </dev/null) \
        && dir_origin "$p" ;;
  esac
}
# The same for the repo a PR url is in: what is left to go by once the workspace is removed.
pr_origin() { # <pr url>
  local r
  printf '%s\n' "${1:-}" | grep -Eq '^https?://[^/]+/([^/]+/)*[^/]+/[^/]+/pulls?/[0-9]+' || return 1
  r=$(printf '%s\n' "$1" | sed -E 's#^https?://##; s#/pulls?/[0-9].*$##' | awk -F/ '{ print $1 "/" $(NF-1) "/" $NF }')
  orca_clone "$r" && return 0
  case "$r" in
    github.com/*) printf 'github\tgithub.com\t%s\t\n' "${r#*/}" ;;
    *) printf 'unknown\t%s\t%s\t\n' "${r%%/*}" "${r#*/}" ;;
  esac
}
# The same for the one Orca repo whose origin is <host>/<owner>/<repo>, or ends in /<owner>/<repo>.
# Exit 1 when there is none here, or several.
orca_clone() { # <host/owner/repo | /owner/repo>
  local o p
  o=$(bash "$CREW" orca 2>/dev/null) && [ -n "$o" ] || return 1
  p=$("$o" repo list --json 2>/dev/null </dev/null | jq -er --arg r "$(lower "$1")" '
    [.result.repos[]? | select(.gitRemoteIdentity.canonicalKey // "" | ascii_downcase
       | . == $r or (($r | startswith("/")) and endswith($r))) | .path // empty]
    | if length == 1 then .[0] else empty end' 2>/dev/null) || return 1
  dir_origin "$p"
}
# Whether tracker.sh has somewhere to comment at <dir>: a kind, or the team's own command. With
# <named> the dir is the coordinator's root; without it a clone's own committed command is left out,
# as tracker.sh leaves it out (own-command.sh).
has_tracker() { # <dir> [<named>]
  [ -n "$1" ] && [ -d "$1" ] || return 1
  (cd "$1" && bash "$CONFIG" get '.tracker.kind' >/dev/null 2>&1) && return 0
  (cd "$1" && NAMED=${2:-} OWN_MAP=tracker && . "$HERE/own-command.sh" && own_template comment >/dev/null 2>&1)
}
lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }
orca_origin() { # <repo selector>
  local o p
  # One executable, quoted: its path may hold a space (Windows' Program Files).
  o=$(bash "$CREW" orca 2>/dev/null) && [ -n "$o" ] || return 1
  p=$("$o" repo show --repo "$1" --json 2>/dev/null </dev/null \
    | jq -r '.result.repo | (.gitRemoteIdentity.canonicalKey // "" | select(startswith("github.com/")) | ltrimstr("github.com/")), .path // empty' 2>/dev/null)
  case "$p" in
    '') return 1 ;;
    /*) dir_origin "$p" ;;
    *) printf 'github\tgithub.com\t%s\t%s\n' "$(printf '%s\n' "$p" | head -1)" "$(printf '%s\n' "$p" | sed -n 2p)" ;;
  esac
}

# owner/repo of such a value on github.com; exit 1 for any other.
repo_slug() { # <value> [<root>] [<workspace>] [<pr url>]
  local o
  o=$(repo_origin "$@") || return 1
  [ "$(printf '%s' "$o" | cut -f1,2 | tr '\t' ' ')" = 'github github.com' ] && printf '%s' "$o" | cut -f3
}

# --- gather

# Every transcript of the worker, oldest first: a worker restarted or resumed (after a usage
# limit, an account switch) has one per session. The facts' own `transcript`, every session line
# whose cwd is the workspace, and every transcript Claude Code keeps for that directory in each
# known config dir (a restart on another account lands in another profile). One per session id
# (profiles can share a projects dir); ordered by each one's first entry, since an old session
# touched later has the newer mtime. Exit 1 when there is none.
transcripts() { # <facts json>
  local t ws f slug d
  {
    t=$(fact "$1" transcript); [ -n "$t" ] && printf '%s\n' "$t"
    ws=$(printf '%s' "$1" | jq -r "$WS_PATH")
    if [ -n "$ws" ]; then
      for f in "$STATE"/sessions/*; do
        [ -f "$f" ] || continue
        awk -F'\t' -v ws="$ws" '($8 == ws || index($8, ws "/") == 1) && $9 != "-" && $9 != "" { print $9 }' "$f"
      done
      # Claude Code's project directory: every character but a letter or a digit becomes `-`
      # (a space too: a workspace under "Application Support" or a spaced HOME).
      slug=$(printf '%s' "$ws" | sed 's|[^A-Za-z0-9]|-|g')
      # HI_RETRO_CONFIG_DIRS (tests): one directory per line, since a path may hold a space.
      d=${HI_RETRO_CONFIG_DIRS:-$(printf '%s\n' "${CLAUDE_CONFIG_DIR:-}" "$HOME/.claude" "${XDG_CONFIG_HOME:-$HOME/.config}"/orca/claude-profiles/*/home)}
      printf '%s\n' "$d" | while IFS= read -r d; do
        [ -n "$d" ] && [ -d "$d/projects/$slug" ] || continue
        for t in "$d/projects/$slug"/*.jsonl; do [ -f "$t" ] && printf '%s\n' "$t"; done
      done
    fi
  } | while IFS= read -r t; do
    [ -f "$t" ] || continue
    printf '%s\t%s\t%s\n' "$(grep -m1 -o '"timestamp":"[^"]*"' "$t" 2>/dev/null | cut -d'"' -f4)" "$(basename "$t" .jsonl)" "$t"
  done | awk -F'\t' '!seen[$2]++' | sort -t "$(printf '\t')" -k1,1 | cut -f3- | grep .
}

# The signals of the transcripts, read as one session in the order given, TSV: transcript (its
# number in that order, from 1), kind, time, tool, what, detail; at most $LINES lines per kind in
# all. Kinds: error (a tool call that failed: a denied or failed command), ask (a question to a
# person), interrupt, limit (a usage-limit stop: Claude Code's own assistant entry with apiError
# "usage_limit_reached", "You've hit your 5-hour limit · resets …"), stall (a gap of $STALL
# minutes or more between two entries, the gap from one transcript to the next included: that is
# how long a stopped worker waited for its restart).
signals() { # <transcript>...
  jq -rn --argjson stall "$STALL" --argjson n "$LINES" '
    def short($k): tostring | gsub("[\\s]+"; " ") | .[0:$k];
    def text: if type == "array" then map(.text? // "") | join(" ") else tostring end;
    def epoch: (. // "") | sub("\\.[0-9]+Z$"; "Z") | (try fromdateiso8601 catch null);
    ($ARGS.positional | to_entries | map({key: .value, value: (.key + 1)}) | from_entries) as $num
    | [ inputs | . + {_t: ($num[input_filename] // 0)} ] as $all
    | ([ $all[] | select(.type == "assistant") | ._t as $t | .message.content[]? | select(type == "object" and .type == "tool_use")
       | {key: .id, value: {t: $t, name, what: ((.input.command // .input.file_path // .input.question // .input) | short(160))}} ]
     | from_entries) as $use
    | ([ $all[] | select(.type == "user") | ._t as $t | .timestamp as $ts | .message.content[]?
         | select(type == "object" and .type == "tool_result" and .is_error == true)
         | ($use[.tool_use_id] // {name: "?", what: ""}) as $u
         | [$t, "error", ($ts // ""), $u.name, $u.what, (.content | text | short(240))] ] | .[0:$n][]),
      ([ $use[] | select(.name == "AskUserQuestion" or (.name == "Bash" and (.what | test("orchestration (ask|send .*escalation)"))))
         | [.t, "ask", "", .name, .what, ""] ] | .[0:$n][]),
      ([ $all[] | select(.type == "user") | ._t as $t | .timestamp as $ts | (.message.content | text)
         | select(test("\\[Request interrupted")) | [$t, "interrupt", ($ts // ""), "", "", short(120)] ] | .[0:$n][]),
      ([ $all[] | select(.type == "assistant" and (.apiError == "usage_limit_reached"
             or ((.isApiErrorMessage // false) and (.message.content | text | test("hit your .*limit"; "i")))))
         | [._t, "limit", (.timestamp // ""), "", "", (.message.content | text | short(160))] ] | .[0:$n][]),
      ([ $all[] | select(.timestamp != null) | {t: ._t, ts: .timestamp, e: (.timestamp | epoch)} | select(.e != null) ]
       | [ range(1; length) as $i | .[$i - 1] as $a | .[$i] as $b
           | select(($b.e - $a.e) >= $stall * 60)
           | [$b.t, "stall", $a.ts, "", "", "\((($b.e - $a.e) / 60) | floor) min until \($b.ts)"] ] | .[0:$n][])
    | @tsv' "$@" --args "$@" 2>/dev/null
}

denials() { # <facts json> <session ids, one per line, or empty>
  local log="${HI_RETRO_DENIALS:-$STATE/denials.jsonl}" ws
  [ -f "$log" ] || { echo "no denial log at $log"; return 0; }
  ws=$(printf '%s' "$1" | jq -r "$WS_PATH")
  jq -c --arg s "$2" --arg ws "$ws" '
    select(((.session // "") as $id | $id != "" and ($s | split("\n") | index([$id])) != null)
           or ($ws != "" and ((.cwd // "") == $ws or ((.cwd // "") | startswith($ws + "/")))))' "$log" 2>/dev/null \
    | head -n "$LINES" | grep . || echo none
}

cmd_gather() {
  [ $# -eq 1 ] || die 'usage: gather <KEY>'
  local f t sid root
  f=$(facts "$1") || die "no facts for $1"
  printf '# retro bundle: %s\n\n## facts\n%s\n\n' "$1" "$(printf '%s' "$f" | jq -c .)"
  # The facts' `spec` (recorded at start), else the copy crew.sh spec keeps for the key.
  printf '## spec\n%s\n\n' "$(t=$(fact "$f" spec); [ -n "$t" ] || t="$(bash "$CREW" dir)/specs/$1.md"
    [ -f "$t" ] && echo "$t" || echo 'not recorded: rebuild it with crew.sh spec, or read the worker'"'"'s first prompt in the transcript')"
  printf '## pr\n%s\n\n' "$(t=$(fact "$f" pr); [ -n "$t" ] && echo "$t (read its body, review threads and CI)" || echo none)"
  printf '## ticket\n%s (read it with its comments)\n\n' "$1"
  if t=$(transcripts "$f"); then
    sid=$(printf '%s\n' "$t" | while IFS= read -r x; do basename "$x" .jsonl; done)
    printf '## transcripts (oldest first; more than one: the worker was restarted or resumed)\n'
    printf '%s\n' "$t" | awk '{ print NR "\t" $0 }'
    printf '\n## signals (transcript, kind, time, tool, what, detail)\n'
    # Word splitting on newlines only: a path may hold a space, never a newline.
    (set -f; IFS='
'; signals $t) | grep . || echo none
  else
    sid=''
    printf '## transcripts\nnot found\n\n## signals\nnone (no transcript)\n'
  fi
  printf '\n## denials\n'; t=$(denials "$f" "$sid"); printf '%s\n' "$t"
  # A denial inside a rung the context's authority list gives the agent (alone or veto) is a
  # conflict between the list and an enforcer (lib/authority.sh conflicts, matched by `match`).
  printf '\n## authority conflicts (a denial inside a rung the list gives the agent)\n'
  root=$(fact "$f" root); [ -n "$root" ] && [ -d "$root" ] || root=$(pwd -P)
  printf '%s\n' "$t" | bash "$HERE/authority.sh" --root "$root" conflicts 2>/dev/null | grep . || echo none
  printf '\n## choices\n'; bash "$CREW" choices "$1" 2>/dev/null | grep . || echo none
}

# --- file

# stdin with the sink's placeholders replaced by $KIND $TITLE $BODY_FILE $TICKET $ROOT.
fill() {
  awk '
    function rep(s, ph, val,   out, i) {
      out = ""
      while ((i = index(s, ph)) > 0) { out = out substr(s, 1, i - 1) val; s = substr(s, i + length(ph)) }
      return out s
    }
    { s = $0
      s = rep(s, "{{KIND}}", ENVIRON["KIND"]); s = rep(s, "{{TITLE}}", ENVIRON["TITLE"])
      s = rep(s, "{{BODY_FILE}}", ENVIRON["BODY_FILE"]); s = rep(s, "{{TICKET}}", ENVIRON["TICKET"])
      print rep(s, "{{ROOT}}", ENVIRON["ROOT"]) }'
}


# The default sink: an open GitHub issue with the same title is a dup; else create one.
gh_file() { # <repo> <kind> <title> <body file>
  local hit url
  command -v gh >/dev/null 2>&1 || { echo 'failed: gh is not installed'; return 1; }
  hit=$(gh issue list -R "$1" --state open --search "$3 in:title" --json title,url --limit 30 2>/dev/null \
    | jq -r --arg t "$3" '
        def norm: ascii_downcase | gsub("[^a-z0-9]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
        ($t | norm) as $n | .[] | select((.title | norm) == $n) | .url' | head -1)
  [ -n "$hit" ] && { printf 'dup %s\n' "$hit"; return 0; }
  if [ "$2" = decision ]; then
    url=$(gh issue create -R "$1" --title "$3" --body-file "$4" --label needs-decision 2>/dev/null) \
      || url=$(gh issue create -R "$1" --title "$3" --body-file "$4" 2>&1) || { printf 'failed: %s\n' "$(printf '%s' "$url" | tail -1)"; return 1; }
  else
    url=$(gh issue create -R "$1" --title "$3" --body-file "$4" 2>&1) || { printf 'failed: %s\n' "$(printf '%s' "$url" | tail -1)"; return 1; }
  fi
  printf '%s\n' "$url" | tail -1
}

cmd_file() {
  [ $# -eq 2 ] || die 'usage: file <KEY> <findings.json>'
  local key=$1 f root sink n i x kind title repo dup body res line out rc fail=0 results='[]'
  f=$(facts "$key") || die "no facts for $key"
  [ -f "$2" ] || die "no findings file: $2"
  jq -e 'type == "array"' "$2" >/dev/null 2>&1 || die 'findings: not a JSON array'
  n=$(jq length "$2")
  [ "$n" -le "$MAX" ] || die "findings: $n given, at most $MAX: keep the ones that cost the most"
  x=$(jq -r 'to_entries[] | (.key + 1) as $i | .value
      | if type != "object" then "finding \($i): not an object"
        elif (.kind | IN("tool", "brief", "decision")) | not then
          "finding \($i): kind \(.kind | if . == null then "missing" else tojson end): give one of tool (a tool fault), brief (a worker-spec gap), decision (for a person)"
        elif (.title // "") == "" then "finding \($i): title missing"
        elif (.body // "") == "" then "finding \($i): body missing"
        else empty end' "$2" 2>/dev/null | head -1)
  [ -z "$x" ] || die "findings: $x"
  root=$(fact "$f" root); [ -n "$root" ] && [ -d "$root" ] || root=$(pwd -P)
  sink=$(cd "$root" && bash "$CONFIG" get '.crew.retro_sink' 2>/dev/null) || sink=''
  body=$(mktemp "${TMPDIR:-/tmp}/hi-retro.XXXXXX") || die 'no temp file'
  BODY_TMP=$body; trap 'rm -f "$BODY_TMP"' EXIT
  i=0
  while [ "$i" -lt "$n" ]; do
    x=$(jq -c ".[$i]" "$2"); i=$((i + 1))
    kind=$(fact "$x" kind); title=$(fact "$x" title); repo=$(fact "$x" repo); dup=$(fact "$x" dup)
    fact "$x" body | awk -v h="$HOME" 'h != "" { while ((p = index($0, h)) > 0) $0 = substr($0, 1, p - 1) "~" substr($0, p + length(h)) } { print }' >"$body"
    if [ -n "$dup" ]; then res="dup $dup"
    elif [ -n "$sink" ]; then
      line=$(printf '%s\n' "$sink" | KIND=$(q "$kind") TITLE=$(q "$title") BODY_FILE=$(q "$body") TICKET=$(q "$key") ROOT=$(q "$root") fill)
      out=$(cd "$root" && sh -c "$line" 2>&1); rc=$?
      res=$(printf '%s\n' "$out" | grep . | tail -1)
      if [ "$rc" -ne 0 ] || [ -z "$res" ]; then res="failed: crew.retro_sink exit $rc${res:+: $res}"; fi
    else
      if [ -n "$repo" ]; then repo=$(repo_slug "$repo") || repo=''
        [ -n "$repo" ] || { res="failed: the finding's repo '$(fact "$x" repo)' names no GitHub owner/repo"; repo=-; }
      fi
      if [ -z "$repo" ] && [ "$kind" = brief ]; then repo=${HI_RETRO_SPEC_REPO:-$(gh_slug "$HERE/..")}; fi
      [ -n "$repo" ] || repo=$(repo_slug "$(fact "$f" repo)" "$root" "$(printf '%s' "$f" | jq -r "$WS_PATH")") || repo=$(gh_slug "$root") || repo=''
      if [ "$repo" = - ]; then :
      elif [ -z "$repo" ]; then res='failed: no GitHub repo to file in (set crew.retro_sink, or give the finding a repo)'
      else res=$(gh_file "$repo" "$kind" "$title" "$body"); fi
    fi
    case "$res" in failed:*) fail=1 ;; esac
    printf '%s\t%s\t%s\n' "$kind" "$title" "$res"
    results=$(printf '%s' "$results" | jq -c --arg k "$kind" --arg t "$title" --arg r "$res" '. + [{kind: $k, title: $t, result: $r}]')
  done
  bash "$CREW" get "$key" >/dev/null 2>&1 && bash "$CREW" record "$key" "{\"retro_findings\": $results}"
  return "$fail"
}

# --- comment

cmd_comment() {
  [ $# -ge 1 ] && [ $# -le 2 ] || die 'usage: comment <KEY> [<note file>]'
  local key=$1 f root marker list o ws kind host repo clone msg rc cmd body line out
  f=$(facts "$key") || die "no facts for $key"
  root=$(fact "$f" root); [ -n "$root" ] && [ -d "$root" ] || root=$(pwd -P)
  marker=$(cd "$root" && bash "$CONFIG" get '.crew.marker' 2>/dev/null) || marker='(agent)'
  list=$(printf '%s' "$f" | jq -r '(.retro_findings // [])[] | "- \(.kind): \(.title) — \(.result)"')
  msg=$(
    echo '<!-- hi:retro -->'
    if [ -n "$list" ]; then printf '%s Retro of %s: what was filed.\n\n%s\n' "$marker" "$key" "$list"
    else printf '%s Retro of %s: no findings.\n' "$marker" "$key"; fi
    if [ $# -eq 2 ] && [ -s "$2" ]; then echo; cat "$2"; fi
  )
  cmd=$(cd "$root" && bash "$CONFIG" get '.crew.retro_comment' 2>/dev/null) || cmd=''
  if [ -n "$cmd" ]; then
    body=$(mktemp "${TMPDIR:-/tmp}/hi-retro.XXXXXX") || die 'no temp file'
    BODY_TMP=$body; trap 'rm -f "$BODY_TMP"' EXIT
    printf '%s\n' "$msg" >"$body"
    line=$(printf '%s\n' "$cmd" | KIND='' TITLE='' BODY_FILE=$(q "$body") TICKET=$(q "$key") ROOT=$(q "$root") fill)
    out=$(cd "$root" && sh -c "$line" </dev/null 2>&1); rc=$?
    [ "$rc" -eq 0 ] || die "comment: crew.retro_comment exit $rc${out:+: $(printf '%s\n' "$out" | grep . | tail -1)}"
  elif has_tracker "$root" 1; then
    printf '%s\n' "$msg" | bash "$HERE/tracker.sh" --root "$root" comment "$key"; rc=$?
  else
    ws=$(printf '%s' "$f" | jq -r "$WS_PATH")
    o=$(repo_origin "$(fact "$f" repo)" "$root" "$ws" "$(fact "$f" pr)") || o=$(dir_origin "$ws") || o=$(pr_origin "$(fact "$f" pr)") \
      || die "comment: no tracker configured at $root, and the facts' repo '$(fact "$f" repo)' names no GitHub owner/repo: no clone of it was found"
    IFS="$(printf '\t')" read -r kind host repo clone <<<"$o"
    if has_tracker "$clone"; then
      # No --root: the clone's own file may have come with it.
      printf '%s\n' "$msg" | (cd "$clone" && bash "$HERE/tracker.sh" comment "$key"); rc=$?
    elif [ "$kind" = github ]; then
      [ "$host" = github.com ] || repo="$host/$repo"
      printf '%s\n' "$msg" | bash "$HERE/tracker.sh" --root "$root" --github "$repo" comment "$key"; rc=$?
    else
      die "comment: $key's repo $repo is on $host, not GitHub, and no tracker is configured at $root: set tracker.kind, or tracker.commands.comment to the team's own command"
    fi
  fi
  [ "$rc" -eq 0 ] || die "comment: posting on $key failed (exit $rc)"
  bash "$CREW" get "$key" >/dev/null 2>&1 && bash "$CREW" record "$key" "{\"retro_at\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}"
  return 0
}

case "${1:-}" in
  gather) shift; cmd_gather "$@" ;;
  file) shift; cmd_file "$@" ;;
  comment) shift; cmd_comment "$@" ;;
  *) sed -n '2,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
