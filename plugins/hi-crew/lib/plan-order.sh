#!/usr/bin/env bash
# plan-order.sh: where a goal's plan and its tickets disagree (highness#595; docs/domain.md, Goal). The plan is the one
# home of the order of work, an ordered list of links to tickets; this shows what no longer fits it. No model. It reads
# and shows: no plan, no ticket and no entry is changed.
#
#   plan-order.sh check [<goal>]     read the tickets now and print what disagrees; without <goal>, every goal at work
#                                    (open or driven, not parked) that has a plan, and the result is kept for the pulse
#   plan-order.sh check --timer      the same, once in HI_PLAN_EVERY seconds (a day), and within the hour when a plan was
#                                    written or corrected since: the watch's part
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
# Its place is its step in the first sentence with arrows that names it (`#12 -> #13 and #14 -> #15`: those of one step have
# no order between them); in none, where it is first named. What stands in parentheses is an aside and no part of the list.
#
# State: $STATE/plan-order/last.json {at, goals: [{goal, plan, closed, lacks, order, unread}]}; tried, looked (epoch). A check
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
  # What stands in parentheses is an aside, but for the target of a markdown link: a url stands for the whole link, any other for nothing.
  def plain: gsub("\\[(?<x>(?:[^\\[\\]]|\\[[^\\[\\]]*\\])*)\\]\\((?<u>[^()\\s]+)\\)"; if .u | startswith("http") then " \(.u) " else .x end) | until(test("\\([^()]*\\)") | not; gsub("\\([^()]*\\)"; ""));
  def full($repos): ascii_downcase as $n | [$repos[] | select(. == $n or (split("/") | last) == $n)] | if length == 1 then .[0] else null end;
  def refs($repos; $own): [match("https?://github\\.com/(?<u>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/(?<w>issues|pull)/(?<un>[0-9]+)|https?://[^\\s)]*/(?:browse|issues?)/(?<uk>[A-Za-z][A-Za-z0-9_]*-[0-9]+)|https?://[^\\s)]+|(?<![A-Za-z0-9_./#-])(?<r>[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)?)?#(?<n>[0-9]+)(?![A-Za-z0-9_])|(?<![A-Za-z0-9_./#-])(?<k>[A-Za-z][A-Za-z0-9_.-]*-[0-9]+)(?![A-Za-z0-9_-])"; "g")
      | (.string | if startswith("http") then sub("[.,;:>\"]+$"; "") else . end) as $t | ([.captures[] | select(.name != null and .string != null) | {key: .name, value: .string}] | from_entries) as $c
      | if $c.un then (if $c.w == "pull" then empty else {t: $t, ref: "\($c.u | ascii_downcase)#\($c.un)"} end)
        elif $c.uk then {t: $t, ref: ($c.uk | ascii_downcase)}
          # A ticket of another forge is named as one that cannot be read; any other link is none.
        elif $t | test("^https?://") then (if $t | test("/issues/[0-9]") then {t: $t, ref: null} else empty end)
        elif $c.n then ($c.r // "") as $r | {t: $t, ref: ((if $r == "" then (if ($own | length) == 1 then $own[0] else null end)
            elif $r | contains("/") then ($r | ascii_downcase) else ($r | full($repos)) end) | if . then "\(.)#\($c.n)" else null end)}
        elif $c.k then ($c.k | capture("^(?<p>.*)-(?<n>[0-9]+)$")) as $k | ($k.p | full($repos)) as $f
          # A word with a number (`utf-8`, `gpt-5`) is a ticket by a repo or a project known here, or in capitals, as a tracker writes them.
          | if $f then {t: $t, ref: "\($f)#\($k.n)"} elif ($k.p | ascii_downcase | IN($keys[])) or ($k.p | test("^[A-Z][A-Z0-9_]+$") and (IN("UTF", "SHA", "ISO", "RFC", "GPT", "CVE", "HTTP", "TLS", "ADR") | not)) then {t: $t, ref: ($c.k | ascii_downcase)} else empty end
        else empty end]
    | reduce .[] as $x ([]; if any(.[]; .t == $x.t or (.ref != null and .ref == $x.ref)) then . else . + [$x] end);'

# read_tickets: the tickets named on stdin, one ref a line, into $W/tickets, {ref, state: open|closed|pr, text} a line. One that
# could not be read is not there. ASKED: a tracker was asked at all.
read_tickets() {
  local ref root q text
  sort -u >"$W/refs"; : >"$W/tickets"; ASKED=''
  grep '#' "$W/refs" | jq -Rnc '[inputs | capture("^(?<o>[^/]+)/(?<r>[^#]+)#(?<n>[0-9]+)$")] | range(0; length; 50) as $i | .[$i:$i + 50]' >"$W/chunks"
  while IFS= read -r q <&4; do
    ASKED=1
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
    ASKED=1
    bash "$HERE/tracker.sh" --root "$root" read "$(printf '%s' "$ref" | tr 'a-z' 'A-Z')" 2>/dev/null </dev/null \
      | jq -c --arg r "$ref" '{ref: $r, state: (if .closed == true or .role == "done" then "closed" else "open" end), text: (.description // "")}' 2>/dev/null >>"$W/tickets"
  done 4<"$W/refs"
  return 0
}

# named: the goals of $W/do, one a line, as {goal, plan, own: its tickets, list: the plan's, at: the place of each, the same for
# those of one step, lost: what names no ticket for sure}.
named() {
  jq -c --slurpfile reg "$W/reg" --argjson repos "$REPOS" --argjson keys "$KEYS" "$JQ_REFS"'
    def pull: test("/(pulls?|merge_requests)/[0-9]");
    .id as $g | (.plan | if type == "string" then . else tojson end) as $plan
    # The ticket an entry is: its url or key, or, linked with none, the first of its refs that is no pull request (judged).
    | ([$reg[] | select(.parent == $g and .kind == "pointer" and .source == null)
        | [([.url, .key] + (if .key then [] else .refs // [] end))[] | strings | select(. != "" and (pull | not))] as $said
        | select($said != []) | {url, tickets: [$said[] | refs($repos; [])[].ref | values], lost: [$said[] | select(all(refs($repos; [])[]; .ref == null))]}]) as $mine
    | ([$mine[].tickets[0] | values] | unique) as $own
    | ([$own[] | select(contains("#")) | split("#")[0]] | unique) as $o
    | ($plan | plain) as $text
    | ($text | refs($repos; $o)) as $all
    # Its place: sentence by sentence; the steps between arrows, or the tickets one by one.
    | (reduce ($text | splits("\n|\\.(?=\\s|$)")) as $line ({n: 0, step: {}, named: {}};
        [$line | splits("->|\u2192")] as $steps
        | if ($steps | length) > 1 then reduce $steps[] as $x (.; .n += 1 | .n as $n
              | reduce ($x | refs($repos; $o)[].ref | values) as $r (.; .step[$r] //= $n))
          else reduce ($line | refs($repos; $o)[].ref | values) as $r (.; .n += 1 | .named[$r] //= .n) end)) as $at
    | {goal: $g, plan: $plan, own: [$mine[] | select(.url == null or (.url | IN($all[].t) | not)) | {tickets, lost}],
       lost: ([$all[] | select(.ref == null) | .t] + (if $all == [] and ($plan | refs($repos; $o)) != [] then ["the plan: every ticket it names stands in parentheses"] else [] end) | unique),
       list: [$all[].ref | values], at: ($at.named + $at.step)}' "$W/do"
}

# judged: `named` lines on stdin against $W/tickets: what disagrees, one JSON object a goal.
judged() {
  jq -c --slurpfile t "$W/tickets" --argjson repos "$REPOS" --argjson keys "$KEYS" "$JQ_REFS"'
    ($t | map({key: .ref, value: .}) | from_entries) as $s
    | .list as $list | ([.own[] | . + {ticket: (.tickets | map(select($s[.].state != "pr"))[0])}]) as $mine | ([$mine[].ticket | values] | unique) as $own
    | .at as $at | def at($r): $at[$r];
      def open: $s[.].state == "open";
      # What a ticket says it comes after, and before.
      def says: . as $r | [$s[$r].text | split("\n")[] | plain | select(test("^\\s*(?:[-*]\\s+)?(?:\\*\\*After:?\\*\\*:?\\s|\\**After:?\\s+(?:https?://|[A-Za-z0-9_./-]*#[0-9]|[A-Za-z][A-Za-z0-9_]*-[0-9]))"))
          | sub("^\\s*(?:[-*]\\s+)?\\**After\\**:?\\s+"; "") | [splits("\\.(?=\\s|$)")][0] | [splits("\\bbefore\\b")]] as $l
        | ([$r | select(contains("#")) | split("#")[0]]) as $o
        | {after: [$l[][0] | refs($repos; $o)[].ref | values], before: [$l[][1:][] | refs($repos; $o)[].ref | values]};
    {goal, plan,
     closed: [$list[] | select($s[.].state == "closed")],
     lacks: [$own[] | select(open and (. as $r | $list | index([$r]) == null))],
     order: ([$list[] | select(open) | . as $t | says
       | (.after[] | select(open and at(.) != null and at(.) > at($t)) | {ticket: $t, after: .}),
         (.before[] | select(open and at(.) != null and at(.) < at($t)) | {ticket: ., after: $t})] | unique),
     unread: ([($list + $own)[] | select($s[.] == null)] + .lost + [$mine[] | select(.ticket == null) | .lost[]] | unique)}'
}

# live (jq): the goals at work that have a plan, by id, over what goal.sh list prints.
LIVE='def live: [.[] | select(.kind == "goal" and .state != "parked" and (.plan // "") != "")
    | {key: .id, value: (.plan | if type == "string" then . else tojson end)}] | from_entries;'

# texts (jq): the lines a goal's disagreements are told in; long lists are cut, with how many more.
TEXTS='def few: if length > 8 then (.[:8] | join(", ")) + " and \(length - 8) more" else join(", ") end;
  def texts: (if .closed != [] then "closed, still in the list: \(.closed | few)" else empty end),
    (if .lacks != [] then "open under it, not in the list: \(.lacks | few)" else empty end),
    (if .order != [] then "out of order: \([.order[] | "\(.ticket) stands before \(.after), which it comes after"] | few)" else empty end),
    (if .unread != [] then "could not be read or placed: \(.unread | few)" else empty end);'

# plans_moved: a goal at work has a plan the last check did not read as it is now.
plans_moved() {
  bash "$HERE/goal.sh" list | jq -se --slurpfile l <(cat "$P/last.json" 2>/dev/null) "$LIVE"'live as $live | any($live | keys[]; . as $g | any($l[0].goals // [] | .[]; .goal == $g and .plan == $live[$g]) | not)' >/dev/null 2>&1
}

cmd_check() {
  local only='' timer='' last every=${HI_PLAN_EVERY:-86400}
  case "${1:-}" in --timer) timer=1 ;; -*) die "unknown option $1" ;; *) only=${1:-} ;; esac
  if [ -n "$timer" ]; then
    last=$(cat "$P/looked" 2>/dev/null); case "$last" in ''|*[!0-9]*) last=0 ;; esac
    [ $(($(now) - last)) -ge 3600 ] || return 0
    mkdir -p "$P" && now >"$P/looked" || return 1
    last=$(cat "$P/tried" 2>/dev/null); case "$last" in ''|*[!0-9]*) last=0 ;; esac
    [ $(($(now) - last)) -ge "$every" ] || plans_moved || return 0
    now >"$P/tried" || return 1
  fi
  W=$(mktemp -d "${TMPDIR:-/tmp}/hi-plan.XXXXXX") || return 1
  trap 'rm -rf "$W"' EXIT
  reg list >"$W/reg" 2>"$W/err" && [ ! -s "$W/err" ] && bash "$HERE/goal.sh" list >"$W/goals" || { echo 'plan-order: the register could not be read' >&2; return 1; }
  REPOS=$(jq -sc '[.[] | (.url, .pr, (.refs // [])[]) | strings | ascii_downcase
      | (capture("^https?://github\\.com/(?<r>[^/]+/[^/]+)/(?:issues|pull)/[0-9]+") // capture("^(?<r>[a-z0-9_.-]+/[a-z0-9_.-]+)#[0-9]+$") // empty) | .r] | unique' "$W/reg") || return 1
  KEYS=$(jq -sc --argjson r "$REPOS" '[.[] | .key // empty | ascii_downcase | capture("^(?<p>.*)-[0-9]+$") // empty | .p] | unique - [$r[] | split("/") | last]' "$W/reg") || return 1
  jq -c --arg o "$only" 'select(.kind == "goal" and (if $o != "" then .id == $o else .state != "parked" end) and (.plan // "") != "")' "$W/goals" >"$W/do"
  [ -z "$only" ] || [ -s "$W/do" ] || die "no goal $only with a plan"
  named >"$W/named" && jq -r '.own[].tickets[], .list[]' "$W/named" >"$W/all" && read_tickets <"$W/all" || return 1
  if [ -n "$ASKED" ] && [ ! -s "$W/tickets" ]; then
    echo 'plan-order: no ticket could be read; the last check stands' >&2; return 1
  fi
  judged <"$W/named" >"$W/out" || return 1
  # Nobody has a plan: nothing to keep. All parked: the check ran all the same.
  if [ -z "$only" ] && jq -se 'any(.[]; .kind == "goal" and (.plan // "") != "")' "$W/goals" >/dev/null; then
    mkdir -p "$P" && jq -sc --argjson t "$(now)" '{at: ($t | todate), goals: .}' "$W/out" >"$P/last.json.$$" && mv "$P/last.json.$$" "$P/last.json" || return 1
  fi
  jq -r "$TEXTS"'. as $g | [texts] | if . == [] then "\($g.goal): the plan and its tickets agree" else "\($g.goal):", (.[] | "  " + .) end' "$W/out"
}

# Shown for the goals at work, by the plan the check read: one corrected since waits for the next, within the hour. A check that never ended,
# or stopped, is a line of its own: silence would read as agreement.
cmd_section() {
  local last
  last=$(jq -c 'objects' "$P/last.json" 2>/dev/null); [ -n "$last" ] || last=null
  bash "$HERE/goal.sh" list | jq -sc --argjson l "$last" --argjson now "$(now)" "$LIVE$TEXTS"'
    live as $live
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
  # A timed check that failed, whatever stopped it, is tried again at the next hourly look.
  check) cmd_check "$@" || { rc=$?; [ "${1:-}" != --timer ] || rm -f "$P/tried"; exit "$rc"; } ;;
  section) cmd_section ;;
  *) die 'usage: plan-order.sh check [<goal> | --timer] | section' ;;
esac
