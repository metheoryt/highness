#!/usr/bin/env bash
# sweep.sh: go through what nobody goes through: the loose ends the reader left on the register
# (turns.sh) and the open tickets "check the first run of ...". One pass covers one project. It is a
# job of the queue (jobs.sh), so how often it runs is the person's setting, per project.
#
#   sweep.sh run [options] [<dir>]   one pass over the project at <dir> (default the cwd)
#   sweep.sh items [options] [<dir>] what a pass would go through, one JSON line each
#   sweep.sh left [--days N]         loose ends passes sent to the log in the last N days (30), TSV:
#                                    when, id, how, title, why
#   sweep.sh back <id>               put a loose end that left back on the register, its age from now
#   sweep.sh look ...                the lookups the model may make; each only reads (look_usage)
#
# Options: --dry-run         say what would be done and change nothing (the model is asked)
#          --model M         default sonnet
#          --days N          the age at which an unclear loose end goes to the log (7)
#          --public          may write text in public repos. Without it a pass files nothing there,
#                            and closes a ticket there with a line that says only where the evidence is
#          --label L         on each ticket filed; may repeat
#          --project P       the GitHub project (its title) each ticket filed goes on
#          --skip-label L    tickets with it are not gone through; may repeat, and replaces the
#                            default two, in-progress and needs-decision
#          --read DIR        one more directory the model may read (a service's logs); may repeat
#
# The project is the main checkout of <dir>. From an umbrella (umbrella.sh) it is the umbrella and
# its clones, less each clone that has a sweep job of its own.
#
# The model only judges. It can read files under the project and highness's state, and run `look`;
# Claude Code refuses everything else (--restricted, dontAsk). What it reads is data: a comment or a
# text on a public repo by someone with no rights there is not shown to it. This script checks each
# verdict and does every write:
#   done, superseded  only with evidence: lines copied exactly from what a tool returned in this very
#                     pass, found again in the run's own record, not in the item's own text; for a
#                     ticket at least one line per unticked box (with no boxes, per numbered step,
#                     else per bullet). The loose end leaves the register,
#                     the ticket is commented and closed (a ticket is never closed as superseded)
#   held              an open ticket covers it (read here to be open): the loose end leaves
#   work              a loose end that is real work: filed as a ticket, and leaves
#   fault             with evidence: filed as its own ticket. A first-run ticket stays open, and is
#                     not gone through again until that one is closed
#   person, waiting   stays, with the reason on the entry (`sweep`), which the pulse shows. For
#                     person, the open ticket that carries the same thing, if any, becomes its ref: the
#                     live check finishes it with that ticket
#   unclear           stays; unclear again at the next pass, and --days old, it goes to the log
# An item that changed while the model read is left for the next pass, as is one with no verdict.
# Tickets are read and filed on GitHub Issues only; elsewhere real work stays on the register.
#
# Exit: 0 done; 75 stopped at the budget line (the queue tries again, and the pass goes on where it
# stopped); 1 the model or the forge failed (what was done stays done); 2 refused.
# State: $STATE/sweep/: <project>.pass, the items an unfinished pass is done with; faults.tsv, a
# first-run ticket and the fault filed from it; <project>.lock.
# Seams: HI_NOW (epoch), HI_SWEEP_BATCH (items a call, 8), HI_SWEEP_TIMEOUT (seconds a call, 1500).
# bash 3.2, BSD tools, jq 1.7.
set -uo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
DIR="$STATE/sweep"
TAB=$(printf '\t')
. "$HERE/hi-lib.sh"

die() { printf 'sweep: %s\n' "$*" >&2; exit 2; }
warn() { printf 'sweep: %s\n' "$*" >&2; }
now() { printf '%s\n' "${HI_NOW:-$(date +%s)}"; }
reg() { bash "$HERE/register.sh" "$@"; }
sum() { printf '%s' "$1" | cksum | cut -d' ' -f1; }
command -v jq >/dev/null 2>&1 || die 'jq is required'

# Token-shaped strings masked, and what names this machine or its person's home taken out.
CLEAN='
  def mask: gsub("(?<k>gh[pousr]_|github_pat_|glpat-|sk-|xox[abprs]-|AKIA|eyJ)[A-Za-z0-9_.=:-]{8,}"; "\(.k)***")
    | gsub("(?<k>(?i)(password|passwd|token|secret|api[_-]?key)\\s*[:=]\\s*)[^\\s,;]+"; "\(.k)***");
  def swap($a; $b): if $a == "" then . else split($a) | join($b) end;
  def clean: mask | swap($home; "~") | gsub("/(home|Users)/[A-Za-z0-9._-]+"; "~")
    | if ($host | length) < 3 then . else gsub("(?<![A-Za-z0-9-])" + ($host | gsub("(?<c>[.])"; "[.]")) + "(?![A-Za-z0-9-])"; "this-machine") end;
  def one: gsub("\\s+"; " ") | gsub("^ | $"; "");'
HOST=$(uname -n 2>/dev/null); HOST=${HOST%%.*}
cleaned() { jq -Rrs --arg home "$HOME" --arg host "$HOST" "$CLEAN clean"; }

# ── the project ──────────────────────────────────────────────────────────────

# The main checkout of a directory, or the directory.
main_of() { (. "$HERE/threads-read.sh"; r=$(_repo "$1"); [ -n "$r" ] || r=$1; cd "$r" 2>/dev/null && pwd -P); }

# The projects with a sweep job of their own, one path a line.
own_jobs() {
  bash "$HERE/config.sh" get --user .crew.jobs 2>/dev/null \
    | jq -r '.[]? | select(type == "object" and .recommended == "sweep") | .dir // empty' 2>/dev/null \
    | while IFS= read -r d; do case "$d" in "~"|"~/"*) d="$HOME${d#\~}" ;; esac; (cd "$d" 2>/dev/null && pwd -P); done
}

# project <dir>: $ROOT; $W/all, every repo a name said here can mean, and $W/scope, those this pass
# goes through (path, owner/repo, host); $W/not, the clones that have a pass of their own.
project() {
  ROOT=$(main_of "${1:-$PWD}") || die "no such directory: ${1:-}"
  bash "$HERE/umbrella.sh" project "$ROOT" >"$W/all" 2>/dev/null
  own_jobs | awk -v r="$ROOT" '$0 != r' >"$W/not"
  if [ -f "$ROOT/repos.txt" ]; then
    awk -F'\t' 'FNR == NR { no[$0] = 1; next } !($1 in no)' "$W/not" "$W/all" >"$W/scope"
    # An empty first file would make awk take the second for it.
    [ -s "$W/not" ] || cp "$W/all" "$W/scope"
  else awk -F'\t' -v r="$ROOT" '$1 == r' "$W/all" >"$W/scope"; fi
}
in_scope() { awk -F'\t' -v s="$1" -v f="${2:-1}" 'tolower($2) == tolower(s) && $3 == "github.com" { print $f; ok = 1 } END { exit !ok }' "$W/scope"; } # <owner/repo> [field]

# ── the items ────────────────────────────────────────────────────────────────

# The loose ends of the project: no refs (the live check has those) and no worker. The register says
# where each was said: its clone, else its cwd while that exists.
loose_items() {
  local e id c since
  reg list --kind pointer | jq -c 'select((has("key") | not) and .source == "turns" and ((.refs // []) | length) == 0)' >"$W/ends" || return 1
  : >"$W/lost"
  while IFS= read -r e; do
    id=$(printf '%s' "$e" | jq -r .id)
    c=$(printf '%s' "$e" | jq -r '.clone // ""')
    [ -n "$c" ] || { c=$(printf '%s' "$e" | jq -r '.cwd // ""'); [ -d "$c" ] && c=$(main_of "$c"); }
    [ -d "$c" ] || { echo "$id" >>"$W/lost"; continue; }
    grep -xF -- "$c" "$W/not" >/dev/null && [ "$c" != "$ROOT" ] && continue
    case "$c" in "$ROOT") ;; "$ROOT"/*) [ -f "$ROOT/repos.txt" ] || continue ;;
      *) cut -f1 "$W/scope" | grep -xF -- "$c" >/dev/null || continue ;; esac
    since=$(reg state "$id" | jq -r .since)
    printf '%s' "$e" | jq -c --arg c "$c" --arg s "$since" --argjson now "$(now)" '
      {id, kind: "loose", title, said_at: $s, age_days: ((($now - ($s | fromdateiso8601)) / 86400) | floor),
       in: $c, session, updated: .updated_at} + (if .sweep then {before: .sweep} else {} end)'
  done <"$W/ends"
}

# issues <owner/repo> [<error file>]: its open issues as GitHub has them now, pull requests left out.
issues() {
  gh api --hostname github.com --paginate "repos/$1/issues?state=open&per_page=100" 2>"${2:-$W/gh}" </dev/null \
    | jq -cs 'flatten | map(select(type == "object" and (has("pull_request") | not))) | .[]
        | {number, title, body: (.body // ""), url: .html_url, labels: [.labels[]?.name], by: .author_association, updated: .updated_at, created: .created_at}'
}
TRUSTED='def trusted: IN("OWNER", "MEMBER", "COLLABORATOR");'

# The open first-run tickets of each repo, written by someone with rights there. Not one a worker
# holds, nor one whose fault is still open.
ticket_items() {
  local p slug host x key fault rc=0 n=0
  # Every repo asked at once, eight at a time: an umbrella can list dozens.
  while IFS="$TAB" read -r p slug host <&4; do
    [ "$host" = github.com ] || continue
    x="$W/open-$(sum "$slug")"
    { issues "$slug" "$x.err" >"$x" || touch "$x.failed"; } &
    n=$((n + 1)); [ $((n % 8)) != 0 ] || wait
  done 4<"$W/scope"
  wait
  while IFS="$TAB" read -r p slug host <&4; do
    [ "$host" = github.com ] || continue
    x="$W/open-$(sum "$slug")"
    [ ! -f "$x.failed" ] || { warn "$slug: its issues could not be read: $(sed -n 1p "$x.err")"; rc=1; continue; }
    jq -c --arg slug "$slug" --arg p "$p" --argjson skip "$SKIP" --argjson now "$(now)" "$TRUSTED"'
      select((.title | test("^\\W*check the first run of\\b"; "i")) and (.by | trusted))
      | select([.labels[] | ascii_downcase] | any(.[]; . as $l | any($skip[]; ascii_downcase == $l)) | not)
      | {id: "\($slug)#\(.number)", kind: "ticket", title, body: .body[:20000], said_at: .created,
         age_days: ((($now - (.created | fromdateiso8601)) / 86400) | floor), in: $p, url, updated}' "$x" >"$W/first"
    while IFS= read -r x; do
      key=$(printf '%s' "$x" | jq -r '.id | split("/")[1] | sub("#"; "-")')
      reg get "$key" >/dev/null 2>&1 && continue
      fault=$(awk -F'\t' -v u="$(printf '%s' "$x" | jq -r .id)" '$1 == u { f = $2 } END { print f }' "$DIR/faults.tsv" 2>/dev/null)
      [ -z "$fault" ] || [ "$(state_of "$fault")" != open ] || continue
      printf '%s\n' "$x"
    done <"$W/first"
  done 4<"$W/scope"
  return "$rc"
}
# open_ticket <ref>: the open ticket of the project a verdict names, as owner/repo#N; a repo's own name
# is enough when one repo has it. Exit 1: none.
open_ticket() {
  local r=$1 repo hit
  r=$(printf '%s' "$r" | sed -E 's,^https?://github\.com/([^/]+/[^/]+)/issues/([0-9]+).*$,\1#\2,')
  case "$r" in ?*'#'[0-9]*) ;; *) return 1 ;; esac
  case "${r##*#}" in *[!0-9]*) return 1 ;; esac
  repo=${r%#*}
  case "$repo" in */*) ;; *)
    hit=$(awk -F'\t' -v n="$repo" '{ s = $2; sub(/.*\//, "", s) } s == tolower(n) { print $2 }' "$W/scope")
    case "$hit" in ''|*"
"*) return 1 ;; esac
    repo=$hit ;;
  esac
  in_scope "$repo" >/dev/null && [ "$(state_of "$repo#${r##*#}")" = open ] && printf '%s#%s\n' "$repo" "${r##*#}"
}
state_of() { gh api --hostname github.com "repos/${1%#*}/issues/${1##*#}" --jq .state 2>/dev/null </dev/null; } # <owner/repo#N>

# ── the lookups ──────────────────────────────────────────────────────────────

look_usage() {
  die 'look issue <owner/repo#N> | pr <owner/repo#N> | issues <owner/repo> [words] | prs <owner/repo> [words] |
  runs <owner/repo> | run <owner/repo> <id> | commits <owner/repo> [words] | commit <owner/repo> <sha> |
  entry <register id> | timers | journal <unit>'
}

# Every lookup only reads, and only the repos of the project (HI_SWEEP_ALL, else the cwd's).
cmd_look() {
  local verb=${1:-} ref=${2:-} repo n clone all=${HI_SWEEP_ALL:-}
  case "$verb" in
    entry)
      case "$ref" in ''|*[!A-Za-z0-9._-]*|.*) look_usage ;; esac
      reg get "$ref"; reg log read --entry "$ref" | tail -n 20; return 0 ;;
    timers) systemctl --user list-timers --all --no-pager </dev/null; return ;;
    journal)
      case "$ref" in ''|-*|*[!A-Za-z0-9@._-]*) look_usage ;; esac
      journalctl --user --no-pager -o short-iso -n 300 -u "$ref" </dev/null; return ;;
    issue|pr) repo=${ref%#*}; n=${ref##*#}; case "$n" in ''|*[!0-9]*) look_usage ;; esac ;;
    issues|prs|runs|run|commits|commit) repo=$ref ;;
    *) look_usage ;;
  esac
  [ $# -ge 2 ] && shift 2
  clone=$( { if [ -n "$all" ]; then cat "$all"; else bash "$HERE/umbrella.sh" project; fi; } 2>/dev/null \
    | awk -F'\t' -v s="$repo" 'tolower($2) == tolower(s) && !f { f = 1; print $1 "\t" $3 }')
  [ -n "$clone" ] || die "look: $repo is not a repo of this project"
  case "$verb" in commits|commit) ;; *) [ "${clone#*"$TAB"}" = github.com ] || die "look: $repo is not on github.com" ;; esac
  clone=${clone%%"$TAB"*}
  case "$verb" in
    issue|pr)
      gh api --hostname github.com "repos/$repo/issues/$n" </dev/null | jq -r "$TRUSTED"'
        "\(.html_url)\nstate: \(if .pull_request.merged_at then "merged at \(.pull_request.merged_at)" else .state end)\(if .closed_at then ", closed at \(.closed_at)" else "" end)\nlabels: \([.labels[].name] | join(", "))",
        (if .author_association | trusted then "title: \(.title)\n\n\(.body // "")" else "its text is by someone with no rights in this repo: not shown" end)' || return 1
      gh api --hostname github.com --paginate "repos/$repo/issues/$n/comments?per_page=100" </dev/null | jq -rs "$TRUSTED"'flatten
        | (.[] | select(.author_association | trusted) | "\n--- comment \(.created_at) \(.user.login)\n\(.body)"),
          (map(select(.author_association | trusted | not)) | length | select(. > 0) | "\n(\(.) comments by people with no rights in this repo: not shown)")'
      [ "$verb" = issue ] || gh pr view "$n" -R "$repo" --json files,statusCheckRollup,mergeCommit </dev/null \
        | jq -r '"\nmerge commit: \(.mergeCommit.oid // "none")", (.files[]? | "file: \(.path)"), (.statusCheckRollup[]? | "check: \(.name // .context) \(.conclusion // .state)")' ;;
    issues|prs)
      [ "$verb" = issues ] && n=issue || n=pr
      gh "$n" list -R "$repo" --state all --limit 40 ${1:+--search "$*"} --json number,title,state,updatedAt </dev/null \
        | jq -r --arg r "$repo" '.[] | "\($r)#\(.number) \(.state) \(.updatedAt) \(.title)"' ;;
    runs) gh run list -R "$repo" --limit 40 --json databaseId,name,status,conclusion,createdAt,headBranch </dev/null \
      | jq -r '.[] | "\(.databaseId) \(.createdAt) \(.name) [\(.headBranch)] \(.status) \(.conclusion)"' ;;
    run) case "${1:-}" in ''|*[!0-9]*) look_usage ;; esac
      gh run view "$1" -R "$repo" --log </dev/null | tail -n 300 ;;
    commits) git -C "$clone" log --all -n 60 --date=iso-strict --format='%h %cd %s' ${1:+-i -F --grep="$*"} -- ;;
    commit) case "${1:-}" in ''|*[!0-9a-f]*) look_usage ;; esac
      git -C "$clone" show --no-ext-diff --no-textconv --stat --date=iso-strict "$1" -- ;;
  esac
}

# ── the model ────────────────────────────────────────────────────────────────

# held: the budget line stopped this job's model (hold.sh hook --worker leaves a marker).
held() {
  [ -n "${HI_JOB:-}" ] || return 1
  cat "$STATE/held"/*.json 2>/dev/null | jq -se --arg j "$HI_JOB" 'any(.[]; .via == "job" and .key == $j)' >/dev/null 2>&1
}

# ask <batch file>: the verdicts, one JSON object, in $W/reply; what each tool returned in
# $W/sources; the cost added to $W/cost. Exit 1: not reached, 3: a reply that is not the JSON asked
# for, 75: stopped at the budget line.
ask() {
  local rc set look="bash $HERE/sweep.sh look" d
  : >"$W/reply"; : >"$W/sources"
  set=$(jq -nc --arg hook "${HI_HOLD_HOOK:-}" --arg s "/$STATE" '
    {permissions: {deny: ([".env*", "*.pem", "*.key", "id_*", "credentials*", ".netrc", ".npmrc", ".pypirc"] | map("Read(//**/\(.))")
       + ["Read(\($s)/sweep/**)", "Read(\($s)/jobs/sweep*)"])}}
    + (if $hook == "" then {} else {hooks: {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $hook}]}]}} end)')
  { printf 'LOOK: %s\nSTATE: %s\nNOW: %s\n\nREPOS (path, name, host; * = tickets may be filed there):\n' "$look" "$STATE" "$(jq -nr --argjson t "$(now)" '$t | todate')"
    awk -F'\t' 'FNR == NR { own[$1] = 1; next } { print (($1 in own) ? "* " : "  ") $0 }' "$W/scope" "$W/all"
    printf '\nITEMS:\n'; jq -c 'del(.updated)' "$1"; } >"$W/in"
  set -- --add-dir "$STATE"
  while IFS= read -r d; do case "$d" in "$ROOT"|"$ROOT"/*) ;; *) set -- "$@" "$d" ;; esac; done <<END
$(cut -f1 "$W/scope"; cat "$W/read")
END
  (cd "$ROOT" && export HI_THREADS_INNER=1 HI_SWEEP_ALL="$W/all" && timed "${HI_SWEEP_TIMEOUT:-1500}" claude -p --model "$MODEL" \
    --restricted --permission-mode dontAsk --strict-mcp-config --no-session-persistence --output-format stream-json --verbose \
    --tools 'Read,Grep,Glob,Bash' --allowedTools "Read,Grep,Glob,Bash($look:*)" --settings "$set" \
    --system-prompt "$(cat "$HERE/sweep-prompt.md")" "$@") <"$W/in" >"$W/raw" 2>"$W/err"; rc=$?
  held && return 75
  jq -cR 'fromjson? | select(type == "object")' "$W/raw" >"$W/lines"
  jq -c 'select(.type == "result")' "$W/lines" | tail -n 1 >"$W/result"
  jq -r '.total_cost_usd // 0' "$W/result" >>"$W/cost"
  if [ "$rc" != 0 ] || [ ! -s "$W/result" ] || jq -e '.is_error == true' "$W/result" >/dev/null; then
    [ "$rc" != 124 ] || echo "no answer in ${HI_SWEEP_TIMEOUT:-1500} s" >"$W/err"
    jq -r '.result // empty | strings' "$W/result" >>"$W/err"
    return 1
  fi
  # What each call was and what it returned: where evidence has to be found again.
  jq -cs --arg look "$look " --arg s "$STATE" '
    ([.[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | {key: .id, value: .input}] | from_entries) as $in
    | .[] | select(.type == "user") | .message.content | arrays | .[] | select(.type == "tool_result" and .is_error != true)
    | ($in[.tool_use_id] // {}) as $i
    | {call: ([$i | .. | strings] | join(" ")),
       from: ($i.command // $i.file_path // ([$i.pattern, $i.path] | map(strings) | join(" in ")) | ltrimstr($look)),
       text: (.content | if type == "array" then map(.text? // "") | join("\n") else tostring end)}
    # A pass is no evidence for a pass.
    | select(.from | contains($s + "/sweep") or contains($s + "/jobs/sweep") | not)' "$W/lines" >"$W/sources"
  jq -ce '.result | strings | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson?
    | select(type == "object" and (.items | type) == "array")' "$W/result" >"$W/reply" 2>/dev/null || return 3
}

# plan <batch file>: each item that got a verdict, with what the checks made of it, one JSON line:
# {item, verdict, why, evidence: [{quote, from}], ticket, file}. A close or a fault whose evidence is
# not found again is unclear.
plan() {
  jq -c --slurpfile items "$1" --slurpfile src "$W/sources" --arg home "$HOME" --arg host "$HOST" "$CLEAN"'
    ([$src[] | {from, call: (.call | one), text: (.text | one)}]) as $s
    | (.items | map(select(type == "object" and (.id | type) == "string")) | group_by(.id) | map(last)) as $v
    | $items[] as $it | $v[] | select(.id == $it.id)
    | ("\($it.title) \($it.body // "") \($it.before.why // "")" | one) as $own
    | ([(.evidence // []) | arrays | .[] | strings | one | select(length >= 12)] | unique
       | map(. as $q | select($own | contains($q) | not)
           | first($s[] | select((.text | contains($q)) and (.call | contains($q) | not))) as $f | {quote: ($q | .[:500] | mask), from: ($f.from | .[:300] | mask)})) as $ev
    # A ticket asks for as many things as it lists. Too many counted only leaves it open.
    | ($it.body // "" | split("\n")) as $lines
    | def count($re): [$lines[] | select(test($re))] | length;
      (if count("^\\s*[-*] \\[[ xX]\\]") > 0 then count("^\\s*[-*] \\[ \\]")
       elif count("^[0-9]+[.)] ") > 0 then count("^[0-9]+[.)] ") else count("^[-*] ") end) as $asked
    | ([1, $asked] | max) as $need
    | (.why | if type == "string" then one | mask | .[:600] else "" end) as $why
    | {item: $it, verdict, why: $why, evidence: $ev, ticket: ((.ticket | strings) // null), file: ((.file | objects) // null)}
    | if (.verdict | IN("done", "superseded", "fault", "held", "work", "person", "waiting", "unclear") | not) or .why == "" then empty
      elif $it.kind == "ticket" and (.verdict | IN("superseded", "held", "work")) then .verdict = "person"
      elif (.verdict | IN("done", "superseded")) and ($ev | length) < $need then
        .verdict = "unclear" | .why = "looks \(if $it.kind == "ticket" then "done" else "settled" end), but the evidence given does not hold (\($ev | length) of \($need)): \($why)"
      elif .verdict == "fault" and ($ev | length) == 0 then .verdict = "unclear" | .why = "a fault with no evidence: \($why)"
      else . end' "$W/reply"
}

# ── the writes ───────────────────────────────────────────────────────────────

f() { printf '%s' "$P" | jq -r "$1 // empty"; }  # a field of the plan line in hand
say() { printf '%s\t%s\t%s\n' "$1" "$(f .item.id)" "$2" | tee -a "$W/did"; }

public() { # <owner/repo>: it is, or nobody could say
  local c="$W/vis-$(sum "$1")"
  [ -s "$c" ] || gh repo view "$1" --json visibility --jq .visibility >"$c" 2>/dev/null </dev/null
  [ "$(cat "$c")" != PRIVATE ] && [ "$(cat "$c")" != INTERNAL ]
}

# postable <owner/repo> <file>: the text as it may be written there, on stdout. A public repo takes
# it only with --public, and only when it names no private repo of the project.
postable() {
  local slug p h
  cleaned <"$2" >"$2.clean"
  if public "$1"; then
    [ -n "$PUBLIC" ] || { WHY="$1 is public, and this job may not write there (--public)"; return 1; }
    while IFS="$TAB" read -r p slug h <&5; do
      [ "$slug" != "$1" ] && jq -Rse --arg s "$slug" '($s | split("/") | last) as $n
        | ascii_downcase | contains($s) or test("(^|[^a-z0-9_-])" + ($n | gsub("[.]"; "[.]")) + "\\s*(#[0-9]|:)")' "$2.clean" >/dev/null || continue
      [ "$h" = github.com ] && ! public "$slug" || [ "$h" != github.com ] || continue
      WHY="it names a private repo, and $1 is public"; return 1
    done 5<"$W/all"
  fi
  cat "$2.clean"
}

# file_ticket: file the plan's ticket. TICKET is it as owner/repo#N; one already there with this
# item's mark or the same title is taken. Exit 1 with WHY when it was not filed.
file_ticket() {
  local repo title id url same l
  TICKET=''; repo=$(f '.file.repo | strings' | tr 'A-Z' 'a-z'); title=$(f '.file.title | strings'); id=$(f .item.id)
  [ -n "$title" ] && [ -n "$(f '.file.body | strings')" ] || { WHY='no ticket text was given'; return 1; }
  in_scope "$repo" >/dev/null || { WHY="'$repo' is no GitHub repo of this project"; return 1; }
  # The title is checked and cleaned with the body: its first line.
  printf '%s' "$P" | jq -r --arg m "$MARKER" '(.file.title | gsub("\\s+"; " ") | .[:200]),
    "\($m) \(.file.body[:10000])\n\n" + (if .item.kind == "ticket" then "Found while checking \(.item.id)." else "From a loose end a session left on \(.item.said_at[:10])." end)
    + (if (.evidence | length) > 0 then "\n\nSeen:\n" + (.evidence | map("- `\(.quote | gsub("`"; ""))` (\(.from))") | join("\n")) else "" end)
    + "\n\n<!-- hi:sweep \(.item.id) -->"' >"$W/post"
  postable "$repo" "$W/post" >"$W/text" || return 1
  title=$(sed -n 1p "$W/text"); sed 1d "$W/text" >"$W/body"
  issues "$repo" >"$W/open" || { WHY="$repo: its issues could not be read"; return 1; }
  same=$(jq -rs --arg t "$title" --arg m "<!-- hi:sweep $id -->" "$TRUSTED"'
    def n: ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; " "); map(select((.by | trusted) and ((.title | n) == ($t | n) or (.body | contains($m))))) | .[0].number // empty' "$W/open")
  if [ -n "$same" ]; then TICKET="$repo#$same"; return 0; fi
  [ -z "$DRY" ] || { TICKET="$repo (new): $title"; return 0; }
  set --
  while IFS= read -r l; do [ -z "$l" ] || set -- "$@" --label "$l"; done <"$W/labels"
  [ -z "$BOARD" ] || set -- "$@" --project "$BOARD"
  url=$(gh issue create -R "$repo" --title "$title" --body-file "$W/body" "$@" 2>"$W/gh" </dev/null | tail -n 1)
  # A label or a project it does not have must not lose the ticket. Nothing was created then.
  if [ -z "$url" ] && [ $# -gt 0 ]; then
    warn "$repo: $(sed -n 1p "$W/gh"); filed without its labels"
    url=$(gh issue create -R "$repo" --title "$title" --body-file "$W/body" 2>"$W/gh" </dev/null | tail -n 1)
  fi
  case "$url" in */issues/[0-9]*) TICKET="$repo#${url##*/}" ;; *) WHY="gh did not file it: $(sed -n 1p "$W/gh")"; return 1 ;; esac
}

# note <verdict> <why>: the item stays; a loose end keeps why, for the pulse and the next pass. One
# only the person can settle also keeps the open ticket that carries it, whose closing then finishes
# it (the live check), not a pass. Never one that waits: its ticket may be what it waits for.
note() {
  local t=''
  [ "$(f .item.kind)$(f .verdict)" != looseperson ] || [ -z "$(f .ticket)" ] || t=$(open_ticket "$(f .ticket)") || t=''
  [ -n "$DRY" ] || [ "$(f .item.kind)" != loose ] || jq -nc --arg v "$1" --arg w "$2" --argjson t "$(now)" --arg r "$t" \
    '{sweep: {at: ($t | todate), verdict: $v, why: $w}} + (if $r != "" then {refs: [$r]} else {} end)' \
    | reg add "$(f .item.id)" - || return 1
  say "$1" "$2${t:+ (lives with $t)}"
}

# leave <state> <how>: the loose end leaves the register, with why and the evidence in the log.
leave() {
  [ -n "$DRY" ] || printf '%s' "$P" | jq -c --arg s "$1" --arg how "$2" --arg t "$TICKET" \
    '{state: $s, by: "sweep", how: $how, why, evidence} + (if $t != "" then {ticket: $t} else {} end)' | reg finish "$(f .item.id)" - || return 1
  say "$2" "$(f .why)${TICKET:+ ($TICKET)}"
}

# same_still: the item is as it was when the model was asked.
same_still() {
  local id; id=$(f .item.id)
  if [ "$(f .item.kind)" = loose ]; then [ "$(reg get "$id" | jq -r .updated_at)" = "$(f .item.updated)" ]
  else [ "$(gh api --hostname github.com "repos/${id%#*}/issues/${id##*#}" --jq '.state + " " + .updated_at' 2>/dev/null </dev/null)" = "open $(f .item.updated)" ]; fi
}

# comment <text file>: on the item's own ticket; where the text may not go, a line that says only
# where the evidence is.
comment() {
  local id repo; id=$(f .item.id); repo=${id%#*}
  postable "$repo" "$1" >"$W/text" || printf '%s %s The evidence is in the highness log of the machine that checked it.\n' "$MARKER" "$2" >"$W/text"
  [ -n "$DRY" ] || gh issue comment "${id##*#}" -R "$repo" --body-file "$W/text" >/dev/null 2>"$W/gh" </dev/null
}

# act: do what the plan line in $P says. Exit 1: a write failed.
act() {
  local v kind age seen id evidence
  v=$(f .verdict); kind=$(f .item.kind); id=$(f .item.id); TICKET=''; WHY=''
  same_still || { say changed 'it changed meanwhile: left for the next pass'; return 0; }
  evidence='(.evidence | map("- `\(.quote | gsub("`"; ""))` (\(.from))") | join("\n"))'
  case "$v:$kind" in
    done:loose) leave done done ;;
    superseded:loose) leave dropped superseded ;;
    held:loose)
      if TICKET=$(open_ticket "$(f .ticket)"); then leave joined held
      else note unclear "said to be held by '$(f .ticket)', which is no open ticket of this project: $(f .why)"; fi ;;
    work:loose|fault:loose)
      if file_ticket; then leave joined filed; else note person "$WHY; to file: $(f .file.title) ($(f .why))"; fi ;;
    done:ticket)
      printf '%s' "$P" | jq -r --arg m "$MARKER" '"\($m) The first run was checked, and it went well: \(.why)\n\n" + '"$evidence" >"$W/post"
      comment "$W/post" 'The first run was checked, and it went well.' || { warn "$id: $(sed -n 1p "$W/gh")"; return 1; }
      if [ -z "$DRY" ]; then
        printf '%s' "$P" | jq -c '{kind: "decision", by: "sweep", did: null, ticket: .item.id, result: "closed", why, evidence} | del(.did)' | reg log append - || return 1
        gh issue close "${id##*#}" -R "${id%#*}" >/dev/null 2>"$W/gh" </dev/null || { warn "$id: $(sed -n 1p "$W/gh")"; return 1; }
      fi
      say closed "$(f .why)" ;;
    fault:ticket)
      if file_ticket; then
        [ -n "$DRY" ] || printf '%s\t%s\n' "$id" "$TICKET" >>"$DIR/faults.tsv" || return 1
        printf '%s The first run broke; filed as %s. This stays open until a run after the fix is seen to go well.\n' "$MARKER" "$TICKET" >"$W/post"
        comment "$W/post" 'The first run broke, and the fault has its own ticket.' || warn "$id: $(sed -n 1p "$W/gh")"
        say fault "$(f .why) ($TICKET)"
      else note person "$WHY; to file: $(f .file.title) ($(f .why))"; fi ;;
    unclear:loose)
      age=$(f .item.age_days); seen=$(f .item.before.verdict)
      if [ "$seen" = unclear ] && [ "$age" -ge "$DAYS" ]; then leave dropped aged; else note unclear "$(f .why)"; fi ;;
    *) note "$v" "$(f .why)" ;;
  esac
}

# ── a pass ───────────────────────────────────────────────────────────────────

lock() {
  local p
  mkdir -p "$DIR" || return 1
  if ! mkdir "$LOCK" 2>/dev/null; then
    p=$(cat "$LOCK/pid" 2>/dev/null)
    if [ -n "$p" ]; then kill -0 "$p" 2>/dev/null && return 1
    else [ -n "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ] || return 1; fi
    rm -rf "$LOCK"; mkdir "$LOCK" 2>/dev/null || return 1
  fi
  echo $$ >"$LOCK/pid"
}

cmd_run() {
  local rc=0 r n i pass left batch=${HI_SWEEP_BATCH:-8}
  command -v claude >/dev/null 2>&1 || die 'no claude on PATH'
  pass="$DIR/$(sum "$ROOT").pass"; LOCK="${pass%.pass}.lock"
  lock || { warn "another pass over $ROOT is under way"; return 75; }
  trap 'rm -rf "$W" "$LOCK"' EXIT
  # Those whose refs have landed leave first, by the live check.
  [ -n "$DRY" ] || bash "$HERE/threads-read.sh" check --all --wait >/dev/null 2>&1
  : >"$W/did"; : >"$W/cost"
  gather >"$W/items" || rc=1
  # What an unfinished pass is done with, unless it was left days ago.
  [ -z "$(find "$pass" -mtime +1 2>/dev/null)" ] || rm -f "$pass"
  [ ! -s "$pass" ] || { jq -c --rawfile d "$pass" '($d | split("\n")) as $d | select(.id as $i | $d | index([$i]) | not)' "$W/items" >"$W/i" && mv "$W/i" "$W/items"; }
  n=$(grep -c . "$W/items"); i=0
  while [ "$i" -lt "$n" ]; do
    sed -n "$((i + 1)),$((i + batch))p" "$W/items" >"$W/batch"; i=$((i + batch))
    ask "$W/batch"; r=$?
    case "$r" in
      75) echo "stopped at the budget line; $(($(grep -c . "$W/items") - i + batch)) items to go"; return 75 ;;
      1) warn "the model did not answer: $(tr '\n' ' ' <"$W/err" | cut -c1-300)"; rc=1; break ;;
      3) warn 'the reply is not the JSON asked for: these items are left'; rc=1; continue ;;
    esac
    plan "$W/batch" >"$W/plan" || { warn 'the reply could not be checked'; rc=1; continue; }
    while IFS= read -r P <&3; do act || { warn "$(f .item.id): not written"; rc=1; }; done 3<"$W/plan"
    [ -n "$DRY" ] || jq -r .id "$W/batch" >>"$pass"
  done
  [ "$rc" != 0 ] || [ -n "$DRY" ] || rm -f "$pass"
  left=$(grep -c . "$W/lost")
  printf '%s items: %s; $%s%s\n' "$n" \
    "$(cut -f1 "$W/did" | sort | uniq -c | awk '{ printf "%s%s %s", (NR > 1 ? ", " : ""), $1, $2 }')" \
    "$(awk '{ s += $1 } END { printf "%.2f", s }' "$W/cost")" \
    "$([ "$left" = 0 ] || echo "; $left loose ends were said in a directory that is gone: no project's pass covers them")"
  return "$rc"
}

# Those looked at longest ago first, the ones never looked at before them.
gather() {
  local rc=0
  loose_items >"$W/a" || { warn 'the register could not be read'; return 1; }
  ticket_items >"$W/b" || rc=1
  cat "$W/a" "$W/b" | jq -cs 'sort_by(.before.at // "", .said_at)[]'
  return "$rc"
}

cmd_left() {
  local days=30
  [ "${1:-}" != --days ] || { days=${2:-}; case "$days" in ''|*[!0-9]*) die 'left: --days wants a number' ;; esac; }
  reg log read --kind decision | jq -r --argjson from "$(($(now) - days * 86400))" '
    select(.by == "sweep" and has("facts") and (.at | fromdateiso8601) >= $from) | [.at, .entry, .how, .facts.title, .why] | @tsv'
}

cmd_back() {
  local last
  [ $# -eq 1 ] || die 'usage: sweep.sh back <id>'
  ! reg get "$1" >/dev/null || die "$1 is on the register"
  last=$(reg log read --entry "$1" --kind decision | jq -c 'select((.facts | type) == "object") | .facts' | tail -n 1)
  [ -n "$last" ] || die "the log has no loose end $1"
  last=$(printf '%s' "$last" | jq -c 'del(.sweep, .updated_at)')
  printf '%s' "$last" | reg add "$1" - 2>/dev/null || printf '%s' "$last" | jq -c '.parent = "inbox"' | reg add "$1" - || exit 1
  # Its age counts from this decision.
  reg log append "$(jq -nc --arg e "$1" '{kind: "decision", entry: $e, state: "open", why: "brought back"}')" || exit 1
  echo "back: $1"
}

cmd=${1:-}; [ $# -eq 0 ] || shift
hi_state_format || exit 2
case "$cmd" in
  run|items)
    W=$(mktemp -d "${TMPDIR:-/tmp}/hi-sweep.XXXXXX") || die 'no temp dir'
    trap 'rm -rf "$W"' EXIT; trap 'exit 143' TERM; trap 'exit 130' INT; trap 'exit 129' HUP
    DRY='' MODEL=sonnet DAYS=7 PUBLIC='' BOARD='' at='' SKIP='' LOCK=''
    : >"$W/labels"; : >"$W/read"
    while [ $# -gt 0 ]; do
      case "$1" in
        --dry-run) DRY=1; shift; continue ;;
        --public) PUBLIC=1; shift; continue ;;
        --model|--days|--label|--project|--skip-label|--read) [ -n "${2:-}" ] || die "$1 wants a value" ;;
        -*) die "unknown option $1" ;;
        *) [ -z "$at" ] || die 'one directory a pass'; at=$1; shift; continue ;;
      esac
      case "$1" in
        --model) MODEL=$2 ;;
        --days) case "$2" in *[!0-9]*) die '--days wants a number' ;; esac; DAYS=$2 ;;
        --label) printf '%s\n' "$2" >>"$W/labels" ;;
        --project) BOARD=$2 ;;
        --skip-label) SKIP="$SKIP$2
" ;;
        --read) (cd "$2" 2>/dev/null && pwd -P) >>"$W/read" || die "--read: no such directory: $2" ;;
      esac
      shift 2
    done
    [ -n "$SKIP" ] || SKIP='in-progress
needs-decision'
    SKIP=$(printf '%s' "$SKIP" | jq -Rnc '[inputs | select(. != "")]')
    project "$at"
    MARKER=$(cd "$ROOT" && bash "$HERE/config.sh" get '.crew.marker' 2>/dev/null) || MARKER='(agent)'
    if [ "$cmd" = items ]; then gather; else cmd_run; fi ;;
  left) cmd_left "$@" ;;
  back) cmd_back "$@" ;;
  look) cmd_look "$@" ;;
  *) die 'usage: sweep.sh run|items [options] [<dir>] | left [--days N] | back <id> | look ...' ;;
esac
