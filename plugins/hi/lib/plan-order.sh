#!/usr/bin/env bash
# plan-order.sh: where a goal's plan and its tickets disagree (highness#595; docs/domain.md, Goal). The plan is the one
# home of the order of work, an ordered list of links to tickets; this shows what no longer fits it. No model. It reads
# and shows: no plan, no ticket and no entry is changed.
#
#   plan-order.sh check [<goal>]     read the tickets now and print what disagrees; without <goal>, every goal at work
#                                    (open or driven, not parked) that has a plan, and the result is kept for the pulse
#   plan-order.sh check --timer      the same, at most once in HI_PLAN_EVERY seconds (a day): the watch's part
#   plan-order.sh section            the pulse's lines, from the last check, JSON; nothing when all agrees
#
# What it shows, a goal at a time:
#   closed   a closed ticket still in the list (a pull request named there is no step, and is left out)
#   lacks    an open ticket under the goal that the list does not name
#   order    a ticket that stands before one it says it comes after. A ticket says so in a line that opens with
#            "After", bold or with a ticket right behind it, and names the others up to its full stop:
#            `**After** #12 (why) and #13, before #15.`; one already closed is behind it anyway
#   unread   what could not be read or placed: it is not taken for agreement
# In a plan a ticket is a url, `owner/repo#12`, `repo#12`, `#12` (the one repo of the goal's tickets) or a key (`AB-3`).
# Its place is where it follows an arrow (`#12 -> #13`), the first such; one that follows none, where it is first named.
#
# State: $STATE/plan-order/last.json {at, goals: [{goal, plan, closed, lacks, order, unread}]}; tried (epoch). A check
# that could read no ticket at all keeps the last one, and is tried again in an hour.
# Tickets are read on github.com, 50 in one call, and a key through the tracker of a worker's ticket of the same
# project (tracker.sh). Seams: HIGHNESS_NOW, HI_PLAN_EVERY.
# Exit: 0 done, 1 the register or no ticket could be read, 2 refused. bash 3.2, BSD tools, jq 1.7.
set -uo pipefail
export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
. "$HERE/hi-lib.sh"
P="$STATE/plan-order"

die() { printf 'plan-order: %s\n' "$*" >&2; exit 2; }
reg() { bash "$HERE/register.sh" "$@"; }
now() { if [ -n "${HIGHNESS_NOW:-}" ]; then jq -nr 'env.HIGHNESS_NOW | fromdateiso8601'; else date +%s; fi; }

# JQ_REFS: `refs($repos; $own)`, the tickets a text names, in order, once each, as {t, ref}: `ref` is owner/repo#12 in lower case
# or a key, null when it cannot be told whose it is. $repos: every owner/repo known; $own: those of the goal's tickets.
JQ_REFS='
  def full($repos): ascii_downcase as $n | [$repos[] | select(. == $n or (split("/") | last) == $n)] | if length == 1 then .[0] else null end;
  def refs($repos; $own): [match("https?://github\\.com/(?<u>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/(?<w>issues|pull)/(?<un>[0-9]+)|https?://[^\\s)]*/(?:browse|issue)/(?<uk>[A-Za-z][A-Za-z0-9_]*-[0-9]+)|https?://[^\\s)]+|(?<![A-Za-z0-9_./#-])(?<r>[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)?)?#(?<n>[0-9]+)(?![A-Za-z0-9_])|(?<![A-Za-z0-9_./#-])(?<k>[A-Za-z][A-Za-z0-9_.-]*-[0-9]+)(?![A-Za-z0-9_-])"; "g")
      | .string as $t | ([.captures[] | select(.name != null and .string != null) | {key: .name, value: .string}] | from_entries) as $c
      | if $c.un then (if $c.w == "pull" then empty else {t: $t, ref: "\($c.u | ascii_downcase)#\($c.un)"} end)
        elif $c.uk then {t: $t, ref: ($c.uk | ascii_downcase)}
        elif $c.n then ($c.r // "") as $r | {t: $t, ref: ((if $r == "" then (if ($own | length) == 1 then $own[0] else null end)
            elif $r | contains("/") then ($r | ascii_downcase) else ($r | full($repos)) end) | if . then "\(.)#\($c.n)" else null end)}
        elif $c.k then ($c.k | capture("^(?<p>.*)-(?<n>[0-9]+)$")) as $k | ($k.p | full($repos)) as $f
          # A word with a number (`utf-8`, `gpt-5`) is a ticket only by a repo or a project known here.
          | if $f then {t: $t, ref: "\($f)#\($k.n)"} elif ($k.p | ascii_downcase | IN($keys[])) then {t: $t, ref: ($c.k | ascii_downcase)} else empty end
        else empty end]
    | reduce .[] as $x ([]; if any(.[]; .t == $x.t or (.ref != null and .ref == $x.ref)) then . else . + [$x] end);'

# read_tickets: the tickets named on stdin, one ref a line, into $W/tickets, {ref, state: open|closed|pr, text} a line. One that
# could not be read is not there.
read_tickets() {
  local ref root q text
  sort -u >"$W/refs"; : >"$W/tickets"
  grep '#' "$W/refs" | jq -Rnc '[inputs | capture("^(?<o>[^/]+)/(?<r>[^#]+)#(?<n>[0-9]+)$")] | range(0; length; 50) as $i | .[$i:$i + 50]' >"$W/chunks"
  while IFS= read -r q <&4; do
    # One ticket that is not there makes gh fail, with the others still in its answer.
    text=$(printf '%s' "$q" | jq -r '"query {" + ([to_entries[] | "t\(.key): repository(owner: \(.value.o | tojson), name: \(.value.r | tojson)) { x: issueOrPullRequest(number: \(.value.n)) { __typename ... on Issue { state body } } }"] | join(" ")) + "}"')
    gh api graphql --hostname github.com -f query="$text" 2>/dev/null </dev/null \
      | jq -c --argjson q "$q" '.data // {} | to_entries[] | select(.value.x.__typename != null) | $q[.key[1:] | tonumber] as $t
          | {ref: "\($t.o)/\($t.r)#\($t.n)", state: (if .value.x.__typename == "Issue" then .value.x.state | ascii_downcase else "pr" end), text: (.value.x.body // "")}' 2>/dev/null >>"$W/tickets"
  done 4<"$W/chunks"
  while IFS= read -r ref <&4; do
    case "$ref" in *'#'*) continue ;; esac
    root=$(jq -r --arg p "${ref%-*}-" 'select(.root != null and (.key // "" | ascii_downcase | startswith($p))) | .root' "$W/reg" | sed -n 1p)
    [ -n "$root" ] && [ -d "$root" ] || continue
    bash "$HERE/tracker.sh" --root "$root" read "$(printf '%s' "$ref" | tr 'a-z' 'A-Z')" 2>/dev/null </dev/null \
      | jq -c --arg r "$ref" '{ref: $r, state: (if .closed == true or .role == "done" then "closed" else "open" end), text: (.description // "")}' 2>/dev/null >>"$W/tickets"
  done 4<"$W/refs"
  return 0
}

# named: the goals of $W/do, one a line, as {goal, plan, own: its tickets, list: the plan's, in their order, lost: what names no ticket for sure}.
named() {
  jq -c --slurpfile reg "$W/reg" --argjson repos "$REPOS" --argjson keys "$KEYS" "$JQ_REFS"'
    .id as $g | (.plan | if type == "string" then . else tojson end) as $plan
    # The ticket an entry is: its url or key, or, linked with none, its first ref.
    | ([$reg[] | select(.parent == $g and .kind == "pointer" and .source == null)
        | [([.url, .key] + (if .key then [] else (.refs // [])[:1] end))[] | strings | refs($repos; [])[].ref | values][0] | values] | unique) as $own
    | ([$own[] | select(contains("#")) | split("#")[0]] | unique) as $o
    | [$plan | splits("->|\u2192")] as $steps
    | ([$steps[1:][] | refs($repos; $o)[0] | values | .ref | values]) as $chain
    | ($plan | refs($repos; $o)) as $all
    | (if ($steps | length) > 1 then [$steps[0] | refs($repos; $o)[].ref | values] else [] end) as $before
    | [$all[].ref | values] as $first
    # Where a chain ticket stands is its place in the chain; those named after the chain only, after it.
    | ($before - $chain) as $head
    | {goal: $g, plan: $plan, own: $own, lost: [$all[] | select(.ref == null) | .t],
       list: ($head + ($chain | reduce .[] as $x ([]; if index([$x]) then . else . + [$x] end)) | . + ($first - .))}' "$W/do"
}

# judged: `named` lines on stdin against $W/tickets: what disagrees, one JSON object a goal.
judged() {
  jq -c --slurpfile t "$W/tickets" --argjson repos "$REPOS" --argjson keys "$KEYS" "$JQ_REFS"'
    ($t | map({key: .ref, value: .}) | from_entries) as $s
    | .list as $list | .own as $own
    | def at($r): $list | index([$r]);
      def open: $s[.].state == "open";
      # What a ticket says it comes after, and before.
      def says: . as $r | [$s[$r].text | split("\n")[] | select(test("^\\s*(?:[-*]\\s+)?(?:\\*\\*After:?\\*\\*:?\\s|After:?\\s+(?:https?://|[A-Za-z0-9_./-]*#[0-9]|[A-Za-z][A-Za-z0-9_]*-[0-9]))"))
          | gsub("\\([^()]*\\)"; "") | sub("^\\s*(?:[-*]\\s+)?\\**After\\**:?\\s+"; "") | [splits("\\.(?=\\s|$)")][0] | [splits("\\bbefore\\b")]] as $l
        | ([$r | select(contains("#")) | split("#")[0]]) as $o
        | {after: [$l[][0] | refs($repos; $o)[].ref | values], before: [$l[][1:][] | refs($repos; $o)[].ref | values]};
    {goal, plan,
     closed: [$list[] | select($s[.].state == "closed")],
     lacks: [$own[] | select(open and at(.) == null)],
     order: ([$list[] | select(open) | . as $t | says
       | (.after[] | select(open and at(.) != null and at(.) > at($t)) | {ticket: $t, after: .}),
         (.before[] | select(open and at(.) != null and at(.) < at($t)) | {ticket: ., after: $t})] | unique),
     unread: ([($list + $own | unique)[] | select($s[.] == null)] + .lost)}'
}

# texts (jq): the lines a goal's disagreements are told in; long lists are cut, with how many more.
TEXTS='def few: if length > 8 then (.[:8] | join(", ")) + " and \(length - 8) more" else join(", ") end;
  def texts: (if .closed != [] then "closed, still in the list: \(.closed | few)" else empty end),
    (if .lacks != [] then "open under it, not in the list: \(.lacks | few)" else empty end),
    (if .order != [] then "out of order: \([.order[] | "\(.ticket) stands before \(.after), which it comes after"] | few)" else empty end),
    (if .unread != [] then "could not be read or placed: \(.unread | few)" else empty end);'

cmd_check() {
  local only='' timer='' last every=${HI_PLAN_EVERY:-86400}
  case "${1:-}" in --timer) timer=1 ;; -*) die "unknown option $1" ;; *) only=${1:-} ;; esac
  if [ -n "$timer" ]; then
    last=$(cat "$P/tried" 2>/dev/null); case "$last" in ''|*[!0-9]*) last=0 ;; esac
    [ $(($(now) - last)) -ge "$every" ] || return 0
    mkdir -p "$P" && now >"$P/tried" || return 1
  fi
  W=$(mktemp -d "${TMPDIR:-/tmp}/hi-plan.XXXXXX") || return 1
  trap 'rm -rf "$W"' EXIT
  reg list >"$W/reg" 2>"$W/err" && [ ! -s "$W/err" ] && bash "$HERE/goal.sh" list >"$W/goals" || { echo 'plan-order: the register could not be read' >&2; return 1; }
  REPOS=$(jq -sc '[.[] | (.url, .pr, (.refs // [])[]) | strings | ascii_downcase
      | (capture("^https?://github\\.com/(?<r>[^/]+/[^/]+)/(?:issues|pull)/[0-9]+") // capture("^(?<r>[a-z0-9_.-]+/[a-z0-9_.-]+)#[0-9]+$") // empty) | .r] | unique' "$W/reg") || return 1
  KEYS=$(jq -sc --argjson r "$REPOS" '[.[] | .key // empty | ascii_downcase | capture("^(?<p>.*)-[0-9]+$") // empty | .p] | unique - [$r[] | split("/") | last]' "$W/reg") || return 1
  jq -c --arg o "$only" 'select(.kind == "goal" and (if $o != "" then .id == $o else .state != "parked" end) and (.plan // "") != "")' "$W/goals" >"$W/do"
  [ -z "$only" ] || [ -s "$W/do" ] || die "no goal $only with a plan"
  named >"$W/named" && jq -r '.own[], .list[]' "$W/named" | read_tickets || return 1
  if [ -s "$W/refs" ] && [ ! -s "$W/tickets" ]; then
    [ -z "$timer" ] || echo $(($(now) - every + 3600)) >"$P/tried"
    echo 'plan-order: no ticket could be read; the last check stands' >&2; return 1
  fi
  judged <"$W/named" >"$W/out" || return 1
  if [ -z "$only" ] && [ -s "$W/do" ]; then
    mkdir -p "$P" && jq -sc --argjson t "$(now)" '{at: ($t | todate), goals: .}' "$W/out" >"$P/last.json.$$" && mv "$P/last.json.$$" "$P/last.json" || return 1
  fi
  jq -r "$TEXTS"'. as $g | [texts] | if . == [] then "\($g.goal): the plan and its tickets agree" else "\($g.goal):", (.[] | "  " + .) end' "$W/out"
}

# Shown for the goals at work, by the plan the check read: one corrected since waits for the next. A check that never ended,
# or stopped, is a line of its own: silence would read as agreement.
cmd_section() {
  local last
  last=$(jq -c 'objects' "$P/last.json" 2>/dev/null); [ -n "$last" ] || last=null
  bash "$HERE/goal.sh" list | jq -sc --argjson l "$last" --argjson now "$(now)" "$TEXTS"'
    ([.[] | select(.kind == "goal" and .state != "parked" and (.plan // "") != "")
      | {key: .id, value: (.plan | if type == "string" then . else tojson end)}] | from_entries) as $live
    | select($live != {})
    | {section: "plan order", group: "check"} as $line
    | (if $l == null then "No check of the plans against their tickets has ended yet"
       elif $now - ($l.at | fromdateiso8601) >= 259200 then "The check of the plans against their tickets has STOPPED, last on \($l.at[:10])"
       else empty end | $line + {id: "plan-order", title: ., next: "crew.sh plan-order check says why"}),
      ($l.goals // [] | .[] | select($live[.goal] == .plan) | [texts] as $t | select($t != [])
       | $line + {id: "plan-order-\(.goal)", title: "The plan of \(.goal) and its tickets disagree", next: ($t | join("; "))})'
}

hi_state_format || exit 2
command -v jq >/dev/null 2>&1 || die 'jq is required'
cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in
  check) cmd_check "$@" ;;
  section) cmd_section ;;
  *) die 'usage: plan-order.sh check [<goal> | --timer] | section' ;;
esac
