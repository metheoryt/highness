#!/usr/bin/env bash
# turns.sh: a reader over quiet sessions. It keeps what would otherwise be lost when one goes
# still: the person's corrections of the agents, in their own words (`feedback` records in the
# log), and loose ends (pointers in the register, under the live goal they serve or the inbox).
# It also looks for what went out of step: work, or a newer decision, against the plan of a goal at
# work or a recorded decision still in force (findings.sh). All are written through register.sh (hi-crew's reference/register.md).
#
#   turns.sh run                 one run: read the sessions that are due, at most turns.max_sessions
#   turns.sh rescan --days N     go back: read what was said in the last N days too, then one run
#                                (the sessions over its cap are left to the next runs)
#   turns.sh hook-stop           Stop hook: starts a run in the background, at most one in 5 minutes
#   turns.sh tick [<config dir>] the same from the hi-crew watch; the Claude account to read with
#
# Off until the person's own config says `turns.enabled: true` (never a repo's file: it spends
# their plan and reads every session on the machine). Also theirs alone: turns.quiet_minutes
# (30), turns.max_sessions (5, model calls in a run), turns.model (sonnet).
#
# A session is due when its transcript, under any Claude config dir on the box (meet.sh sources),
# has something new and has been still for turns.quiet_minutes. So the scan is the queue: a session
# missed by one run is due for the next. Headless sessions are not read. What was said before the
# reader was turned on is not read either: `since` is stamped by its first run, and cleared when it
# finds itself off. One session is one model call in a run, over what is new since its last one; a
# part longer than HI_TURNS_MAX_CHARS (150000) goes on in the next run. A dispatched worker's
# session in which the person said nothing new costs no call: its ticket carries its ends.
#
# The model has no tools, and what it says is checked here: a correction is logged
# in words copied from the turn it names, which the person typed (turns.jq), the whole turn when
# the model did not copy them exactly; a goal only when it is live; an
# item only when none open has its title; its refs in full (`repo#12` when one clone of the project
# has that name), without those already closed, since the live check finishes an item once all of its
# refs are; a contradiction only when both its quotes are found word for word, what was said in the
# activity (the person's or the agent's words, never a program's) and what stands in the plan or the
# decision as it is after the call. Everything is written before the session's offset moves,
# and writing it again changes nothing, so a run cut anywhere loses and doubles nothing.
#
# A model that cannot be reached (a usage limit) ends the run, and the next half hour's do
# nothing. A reply that does not parse is tried three times, then that part is passed over.
#
# State, under $STATE/turns/:
#   since         lines older than this are not read
#   sessions.tsv  session, offset (bytes read), since (read from), done_from and done_to (a rescan
#                 under way: what it must not read twice, the lines from that time before that
#                 byte; - when none), tries (failed calls in a row)
#   parts.jsonl   one line per model call: at, session, what came of it, the refs it touched, cost
#   looked, idle_reported, retry_at   when a hook last started a run; an idle run was last
#                 reported; the model may be called again
#
# A recurring job (job.sh): entry `turns`, due a day. Each run that calls the model reports, and an
# idle one once an hour.
#
# Exit: 0 done or nothing to do, 1 the run failed, 2 refused.
# Seams: HI_MEET_DIRS (meet.sh), HI_NOW (epoch seconds), HI_TURNS_MAX_CHARS, HI_TURNS_TIMEOUT
# (seconds for one call, 600). bash 3.2, BSD tools, jq 1.7.
set -uo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
DIR="$STATE/turns"
TAB=$(printf '\t')
MAX_CHARS=${HI_TURNS_MAX_CHARS:-150000}
BACKOFF=1800
W=''     # this run's temp dir
DID=''   # what this run did, in words

die() { printf 'turns: %s\n' "$*" >&2; exit 2; }
warn() { printf 'turns: %s\n' "$*" >&2; }
now() { printf '%s\n' "${HI_NOW:-$(date +%s)}"; }
iso() { jq -nr --argjson t "$1" '$t | todate'; }
cfg() { bash "$HERE/config.sh" get --user ".turns.$1" 2>/dev/null; }
num() { local v; v=$(cfg "$1"); case "$v" in ''|*[!0-9]*) v=$2 ;; esac; printf '%s\n' "$v"; }
reg() { bash "$HERE/register.sh" "$@"; }
enabled() { [ "$(cfg enabled)" = true ]; }

# --- one run at a time

# The lock names its run's pid: one whose process is gone is taken over.
lock() {
  local p
  mkdir -p "$DIR"
  if ! mkdir "$DIR/lock" 2>/dev/null; then
    p=$(cat "$DIR/lock/pid" 2>/dev/null)
    if [ -n "$p" ]; then kill -0 "$p" 2>/dev/null && return 1
    else [ -n "$(find "$DIR/lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] || return 1; fi
    mv "$DIR/lock" "$DIR/lock.$$" 2>/dev/null && rm -rf "$DIR/lock.$$"
    mkdir "$DIR/lock" 2>/dev/null || return 1
  fi
  echo $$ >"$DIR/lock/pid"
}

# --- which sessions

# Every transcript that may hold something new, each session once: mtime, size, path.
transcripts() { # <epoch the reading starts from>
  local days src fmt='-c'
  days=$((($(now) - $1) / 86400 + 2)); [ "$days" -gt 1 ] || days=2
  stat -c %Y / >/dev/null 2>&1 || fmt='-f'
  bash "$HERE/meet.sh" sources | while IFS= read -r src; do
    if [ "$fmt" = -c ]; then find -H "$src/projects/" -mindepth 2 -maxdepth 2 -name '*.jsonl' -mtime "-$days" -exec stat -c "%Y$TAB%s$TAB%n" {} + 2>/dev/null
    else find -H "$src/projects/" -mindepth 2 -maxdepth 2 -name '*.jsonl' -mtime "-$days" -exec stat -f "%m$TAB%z$TAB%N" {} + 2>/dev/null; fi
  done | awk -F'\t' '{ b = $3; sub(/.*\//, "", b) } !seen[b]++'
}

# The sessions due now, those that failed least first, then the longest still:
#   path, session, offset, since, done_from, done_to, tries
due() { # <since> <its epoch>
  touch "$DIR/sessions.tsv"
  transcripts "$2" | awk -F'\t' -v OFS='\t' -v since="$1" -v from="$2" -v till="$(($(now) - $(num quiet_minutes 30) * 60))" '
    FILENAME != "-" { off[$1] = $2; s[$1] = $3; df[$1] = $4; dt[$1] = $5; tries[$1] = $6; next }
    $1 < from || $1 > till { next }
    { b = $3; sub(/.*\//, "", b); sub(/\.jsonl$/, "", b)
      if (b !~ /^[A-Za-z0-9_-]+$/) next
      if (!(b in off)) { off[b] = 0; s[b] = since; df[b] = dt[b] = "-"; tries[b] = 0 }
      # Read from a later time than asked for now: over it again, less what was read.
      if (s[b] > since) { if (df[b] == "-") { df[b] = s[b]; dt[b] = off[b] }; off[b] = 0 }
      if ($2 > off[b]) print tries[b], $1, $3, b, off[b], since, df[b], dt[b] }' "$DIR/sessions.tsv" - \
    | sort -t "$TAB" -k1,1n -k2,2n | awk -F'\t' -v OFS='\t' '{ print $3, $4, $5, $6, $7, $8, $1 }'
}

mark() { # <session> <offset> <since> <done_from> <done_to> <tries>
  awk -F'\t' -v s="$1" '$1 != s' "$DIR/sessions.tsv" >"$DIR/sessions.new"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$@" >>"$DIR/sessions.new"
  mv "$DIR/sessions.new" "$DIR/sessions.tsv"
}

# Whether Orca dispatched the session: its first turn is a worker's brief (typed.jq's worker).
is_worker() { # <transcript>
  head -n 80 "$1" | jq -nRe -L "$HERE" 'include "typed"; [inputs | fromjson? | select(type == "object" and .type == "user" and .isMeta != true) | .message.content
    | if type == "string" then . elif type == "array" then map(.text? // "") | join("\n") else "" end | select(. != "")][0] // ""
    | worker' >/dev/null 2>&1
}

# --- reading one part

# part <transcript> <offset> <since> <done_from> <done_to>: the next part into $W/rows (one JSON
# row per line with something to read, the turns numbered) and $W/end (the offset after it).
part() {
  local prog dig end=$5
  if [ "$5" = - ] || [ "$2" -ge "$5" ]; then end=-; fi
  if [ "$end" = - ]; then tail -c +"$(($2 + 1))" "$1" >"$W/chunk"
  else head -c "$5" "$1" | tail -c +"$(($2 + 1))" >"$W/chunk"; fi
  # A last line still being written is left for the next run.
  if [ -s "$W/chunk" ] && [ -n "$(tail -c 1 "$W/chunk")" ]; then sed '$d' "$W/chunk" >"$W/c" && mv "$W/c" "$W/chunk"; fi
  prog=$(cat "$HERE/turns.jq"); dig=$(cat "$HERE/digest.jq")
  jq -cR -L "$HERE" "${prog%%\[DIGEST\]*}[
$dig
]${prog#*\[DIGEST\]}" "$W/chunk" >"$W/all" || return 1
  # Whole lines up to the size one call takes; `cut`: the first line left out.
  jq -cn --arg since "${3:0:19}" --arg df "${4:0:19}" --argjson gap "$([ "$end" = - ] && echo false || echo true)" --argjson max "$MAX_CHARS" '
    reduce inputs as $r ({size: 0, i: 0, rows: [], cut: null};
      ($r.at[:19]) as $at
      | if .cut or ($at != "" and ($at < $since or ($gap and $at >= $df))) or ($r.d | length) == 0 then .
        else ($r.d | map(length + 12) | add) as $len
          | if .size > 0 and .size + $len > $max then .cut = $r.n
            else .size += $len
              | (if $r.person then .i += 1 else . end) as $s
              | $s | .rows += [$r + (if $r.person then {i: $s.i} else {} end)] end end)
    | {cut}, .rows[]' "$W/all" >"$W/out" || return 1
  sed 1d "$W/out" >"$W/rows"
  end=$(sed -n 1p "$W/out" | jq -r '.cut // empty')
  if [ -n "$end" ]; then end=$(head -n "$((end - 1))" "$W/chunk" | wc -c); else end=$(wc -c <"$W/chunk"); fi
  echo $(($2 + end)) >"$W/end"
}

# The model's reply to $W/in, as one JSON object in $W/reply, its cost in $W/cost. Exit 1: not
# reached (its words in $W/err); 3: reached, and the reply is not what was asked for.
ask() {
  local model p w rc
  model=$(cfg model); model=${model:-sonnet}
  : >"$W/reply"; echo 0 >"$W/cost"
  (cd "$DIR" && HI_THREADS_INNER=1 exec claude -p --model "$model" --output-format json --no-session-persistence \
     --tools '' --strict-mcp-config --settings '{"disableAllHooks":true}' \
     --system-prompt "$(cat "$HERE/turns-prompt.md")" <"$W/in" >"$W/raw" 2>"$W/err") &
  p=$!
  # No `timeout` on macOS: a watchdog.
  (sleep "${HI_TURNS_TIMEOUT:-600}" & s=$!; trap 'kill $s' TERM; wait $s && kill "$p") >/dev/null 2>&1 &
  w=$!
  wait "$p"; rc=$?
  kill "$w" 2>/dev/null; wait "$w" 2>/dev/null
  jq -s 'flatten | map(select(type == "object" and .type == "result")) | last // empty' "$W/raw" >"$W/result" 2>/dev/null
  jq -r '.total_cost_usd // 0' "$W/result" 2>/dev/null | grep . >"$W/cost" || echo 0 >"$W/cost"
  if [ "$rc" != 0 ] || [ ! -s "$W/result" ] || jq -e '.is_error == true' "$W/result" >/dev/null; then
    jq -r '.result // empty | strings' "$W/result" 2>/dev/null >>"$W/err"
    [ -s "$W/err" ] || echo "claude exited $rc and said nothing" >"$W/err"
    return 1
  fi
  # The object, at times with a sentence or a code fence around it.
  jq -ce '.result | strings | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson?
    | select(type == "object" and (.feedback | type) == "array" and (.loose_ends | type) == "array")' "$W/result" >"$W/reply" 2>/dev/null || return 3
}

# What the checks share: token-shaped strings masked, a title compared by its words.
DEFS='
  def mask: gsub("(?<k>gh[pousr]_|github_pat_|glpat-|sk-|xox[abprs]-|AKIA|eyJ)[A-Za-z0-9_.=:-]{8,}"; "\(.k)***")
    | gsub("(?<k>(?i)(password|passwd|token|secret|api[_-]?key)\\s*[:=]\\s*)[^\\s,;]+"; "\(.k)***");
  def one: gsub("\\s+"; " ") | gsub("^ | $"; "");
  def words: ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; " ") | one;
  def ref: type == "string" and (test("^https?://[^\\s]+/[0-9]+/?$") or test("^https?://[^\\s]+/(browse|issue)/[A-Za-z][A-Za-z0-9_]*-[0-9]+$")
    or test("^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)+[#!][0-9]+$") or test("^[A-Za-z][A-Za-z0-9_.-]*-[0-9]+$"));
  def shortlist: if type == "array" then map(select(ref or (type == "string" and test("^[A-Za-z0-9_.-]+#[0-9]+$")))) | unique else [] end;
  def reflist: if type == "array" then map(select(ref)) | unique else [] end;'

# open_refs <cwd>: a list of refs on stdin, as a loose end keeps it: `repo#12` and `repo-12` in full
# when exactly one repo of the project has that name, a short name that fits none left out, and
# without what is closed or merged already: work named after a landed ticket is what is left of it,
# and the live check would finish it unread. A ref nothing here can ask about stays.
open_refs() {
  local r st kind
  { [ ! -d "$1" ] || bash "$HERE/umbrella.sh" project "$1" 2>/dev/null; } >"$W/repos"
  jq -r --rawfile repos "$W/repos" '
    ($repos | split("\n") | map(split("\t") | select(length == 3) | .[1]) | unique) as $all
    | .[] | . as $ref
    | (capture("^(?<name>[A-Za-z0-9_.-]+)#(?<n>[0-9]+)$") // capture("^(?<name>[A-Za-z0-9_.-]+)-(?<n>[0-9]+)$") // null) as $s
    | if $s == null then $ref
      else ($s.name | ascii_downcase) as $name
        | [$all[] | select((split("/") | last) == $name)] as $hit
        | if ($hit | length) == 1 then "\($hit[0])#\($s.n)" elif ($ref | contains("#")) then empty else $ref end end' \
    | awk '!seen[tolower($0)]++' | while IFS= read -r r; do
    kind=ticket; case "$r" in http*/pull/*|http*/merge_requests/*) kind=pr ;; esac
    st=''
    case "$r" in *'#'*|http*) [ ! -d "$1" ] || st=$(cd "$1" && timed 20 bash "$HERE/threads-read.sh" ask "$kind" "$r" 2>/dev/null </dev/null | jq -r '.state' 2>/dev/null) ;; esac
    case "$st" in closed|merged) ;; *) printf '%s\n' "$r" ;; esac
  done | jq -Rnc '[inputs]'
}

# contradictions <session> <cwd>: those in the reply whose `said` is in the activity, each through
# findings.sh, which checks the side it goes against. Prints how many were kept.
contradictions() {
  local rec id n=0
  jq -c --arg s "$1" --arg cwd "$2" --slurpfile rows "$W/rows" --slurpfile dec "$W/decisions" "$DEFS"'
    # A quote too short to mean anything alone is anywhere.
    def quote: type == "string" and (one | length) >= 12;
    [$rows[] | . as $r | .d[] | {at: $r.at, by: (if $r.person != null then "person" elif startswith("[CLAUDE] ") then "agent" else null end), t: one} | select(.by)] as $said
    | (.contradictions | if type == "array" then .[] else empty end) | select(type == "object")
    | select((.said | quote) and (.stands | quote) and all(.what, .fix; type == "string" and one != ""))
    # A secret in what stands could only be kept masked, and then never be found again.
    | select((.stands | mask) == .stands)
    | . as $c | (last($said[] | select(.t | contains($c.said | one))) // null) as $w | select($w != null)
    | (if (.goal | type) == "string" then {type: "plan", about: .goal}
       else first($dec[] | select(.n == $c.decision)) // null | if . == null then null else {type: "decision", about: .ref} end end) as $side
    | select($side != null)
    | $side + {stands: ($c.stands | one), said: ($c.said | one | mask), said_at: $w.at, by: $w.by,
        what: ($c.what | one | mask | .[:300]), fix: ($c.fix | one | mask | .[:500]), session: $s, cwd: $cwd}' "$W/reply" >"$W/contra" || return 1
  while IFS= read -r rec; do
    id=$(printf '%s' "$rec" | bash "$HERE/findings.sh" add -) || return 1
    [ -z "$id" ] || n=$((n + 1))
  done <"$W/contra"
  echo "$n"
}

# keep <session> <cwd>: the reply, checked, into the log and the register; what came of it on
# stdout as one JSON object. Exit 1 when something could not be written.
keep() {
  local rec id title goal clone refs n=0 k=0 c
  # The main checkout it was said in: a workspace is often gone by the time a pass reads the item.
  clone=$([ ! -d "$2" ] || (. "$HERE/threads-read.sh" && _repo "$2"))
  reg log read --kind feedback >"$W/told" || return 1
  jq -c --arg s "$1" --arg cwd "$2" --slurpfile rows "$W/rows" --slurpfile told "$W/told" "$DEFS"'
    ($rows | map(select(.i) | {key: "\(.i)", value: .}) | from_entries) as $turn
    | [.feedback[] | select(type == "object") | . as $f | $turn["\(.n)"] as $t
       | select($t != null and (.quote | type) == "string" and (.tag == "working-with-him" or .tag == "highness"))
       # Not copied exactly: the whole turn, so a correction is never lost to a paraphrase.
       | (.quote | one) as $q | ($t.person | one) as $said
       | (if $q != "" and ($said | contains($q)) then $q else $said | if length > 1000 then .[:1000] + " …" else . end end) as $q
       | {kind: "feedback", at: ($t.at | sub("\\.[0-9]+Z$"; "Z")), tag: .tag, text: ($q | mask), session: $s, cwd: $cwd, source: "turns"}
       | select(. as $r | any($told[]; .at == $r.at and .text == $r.text) | not)]
    | unique_by([.at, .text]) | .[]' "$W/reply" >"$W/fb" || return 1
  while IFS= read -r rec; do
    printf '%s' "$rec" | reg log append - || return 1
    n=$((n + 1))
  done <"$W/fb"
  jq -r --arg s "$1" --slurpfile open "$W/open" --slurpfile goals "$W/goals" "$DEFS"'
    ($open | map(.title // "" | words)) as $have | ($goals | map(.id)) as $live
    | [.loose_ends[] | select(type == "object" and (.title | type) == "string")
       | {title: (.title | one | mask | .[:200]), goal: (.goal as $g | if any($live[]; . == $g) then $g else "inbox" end), refs: (.refs | shortlist)}
         + (if (.ends | type) == "string" and (.ends | one) != "" then {ends: (.ends | one | mask | .[:200])} else {} end)
         + (if (.promised | type) == "string" and (.promised | . as $p | try (. + "T00:00:00Z" | fromdateiso8601 | todate[:10] == $p) catch false) then {promised} else {} end)
       | .words = (.title | words) | select(.words != "") | select(.words as $w | any($have[]; . == $w) | not)]
    | unique_by(.words) | .[] | [.words, .goal, (. | del(.words, .goal) | tojson)] | join("\t")' "$W/reply" >"$W/ends" || return 1
  while IFS="$TAB" read -r title goal rec; do
    # The same end of the same session is the same item: one settled already stays so.
    id="loose-$(printf '%.8s' "$1")-$(printf '%s %s' "$1" "$title" | cksum | cut -d' ' -f1)"
    reg get "$id" >/dev/null && continue
    [ -z "$(reg log read --entry "$id" --kind decision | sed -n 1p)" ] || continue
    refs=$(printf '%s' "$rec" | jq -c .refs | open_refs "$2")
    rec=$(printf '%s' "$rec" | jq -c --arg s "$1" --arg cwd "$2" --arg clone "$clone" --argjson refs "${refs:-[]}" '
      .refs = $refs | with_entries(select(.key == "ends" or .key == "promised")) + {kind: "pointer", title, session: $s, cwd: $cwd, source: "turns"}
      + (if $clone != "" then {clone: $clone} else {} end)
      + (if ($refs | length) > 0 then {refs: $refs} else {} end)') || return 1
    # The goal may have finished since it was shown.
    printf '%s' "$rec" | jq -c --arg g "$goal" '.parent = $g' | reg add "$id" - 2>/dev/null \
      || printf '%s' "$rec" | jq -c '.parent = "inbox"' | reg add "$id" - || return 1
    k=$((k + 1))
  done <"$W/ends"
  c=$(contradictions "$1" "$2") || return 1
  jq -c --argjson n "$n" --argjson k "$k" --argjson c "$c" "$DEFS"'{feedback: $n, loose_ends: $k, findings: $c,
    returned: {feedback: (.feedback | length), loose_ends: (.loose_ends | length)}, refs: (.refs | reflist)}' "$W/reply"
}

# read_session <path> <session> <offset> <since> <done_from> <done_to> <tries>: exit 0 read (its
# line in $W/did), 1 the model is out of reach or a write failed, 3 a reply that made no sense, 4
# nothing in it to ask about.
read_session() {
  local tr=$1 s=$2 off=$3 since=$4 df=$5 dt=$6 tries=$7 end cwd rc came
  case "$(grep -m1 -o '"entrypoint":"[^"]*"' "$tr" 2>/dev/null)" in
    *'"sdk-'*) mark "$s" "$(wc -c <"$tr" | tr -d ' ')" "$since" - - 0; return 4 ;;
  esac
  part "$tr" "$off" "$since" "$df" "$dt" || { echo "could not read $tr" >"$W/err"; return 1; }
  end=$(cat "$W/end")
  # A rescan's way through what was read before ends where that reading did.
  if [ "$dt" != - ] && [ "$end" -ge "$dt" ]; then df=-; dt=-; fi
  if [ ! -s "$W/rows" ] || { ! grep -q '"i":' "$W/rows" && is_worker "$tr"; }; then
    mark "$s" "$end" "$since" "$df" "$dt" 0; return 4
  fi
  cwd=$(jq -rn 'last(inputs | .cwd | select(. != "")) // ""' "$W/rows")
  bash "$HERE/goal.sh" list >"$W/g" && jq -c 'select(.id != "inbox") | {id, title, for: (.done_criterion // .bar)}
      + (if .state != "parked" and (.plan // "") != "" then {plan: (.plan | tostring | .[:12000])} else {} end)' "$W/g" >"$W/goals" \
    && bash "$HERE/findings.sh" decisions >"$W/d" && jq -cn '[inputs] | to_entries[] | {n: "D\(.key + 1)"} + .value | .text |= .[:1500]' "$W/d" >"$W/decisions" \
    && bash "$HERE/findings.sh" list >"$W/f" && jq -cn '[inputs | select(.status != "gone")] | .[-30:][] | {what, stands, said, answer: ({accepted: "yes", done: "yes", declined: "no"}[.status])}' "$W/f" >"$W/known" \
    && reg list --kind pointer >"$W/o" && jq -c 'select(.title and .source != "trace") | {title, goal: .parent}' "$W/o" >"$W/open" \
    || { echo 'could not read the register' >"$W/err"; return 1; }
  { printf 'GOALS:\n'; cat "$W/goals"; printf '\nOPEN:\n'; cat "$W/open"
    printf '\nDECISIONS:\n'; jq -c '{n, at, text}' "$W/decisions"; printf '\nFINDINGS:\n'; cat "$W/known"
    printf '\nSESSION: %s in %s, %s\n\nACTIVITY:\n' "$s" "$cwd" "$(jq -rn '[inputs | .at | strings | select(. != "") | .[:10]] | "written from \(min // "?") to \(max // "?")"' "$W/rows")"
    jq -r 'if .i then "[USER #\(.i)] \(.d[0])" else .d[] end' "$W/rows"; } >"$W/in"
  ask; rc=$?
  if [ "$rc" = 1 ]; then
    mark "$s" "$off" "$since" "$5" "$6" $((tries + 1)); return 1
  elif [ "$rc" = 3 ]; then
    came='{"error":"the reply is not the JSON asked for"}'
    if [ "$tries" -ge 2 ]; then mark "$s" "$end" "$since" "$df" "$dt" 0; came='{"error":"no usable reply in three tries: passed over"}'
    else mark "$s" "$off" "$since" "$5" "$6" $((tries + 1)); fi
  else
    came=$(keep "$s" "$cwd" 2>"$W/err") || { mark "$s" "$off" "$since" "$5" "$6" $((tries + 1)); return 1; }
    mark "$s" "$end" "$since" "$df" "$dt" 0
  fi
  printf '%s' "$came" | jq -c --arg at "$(iso "$(now)")" --arg s "$s" --arg cwd "$cwd" --argjson c "$(cat "$W/cost")" \
    '{at: $at, session: $s, cwd: $cwd} + . + {cost_usd: $c}' | tee -a "$DIR/parts.jsonl" >>"$W/did"
  return "$rc"
}

# --- a run

report() { # <exit> <did> <skipped> <started>
  bash "$HERE/job.sh" report turns --exit "$1" --did "$2" --skipped "$3" --started "$4" --log "$W/err" --due 1d
}

cmd_run() {
  local since epoch started max calls=0 rc=0 r n=0 left t
  if ! enabled; then rm -f "$DIR/since"; return 0; fi
  command -v claude >/dev/null 2>&1 || die 'no claude on PATH'
  lock || return 0
  W=$(mktemp -d "${TMPDIR:-/tmp}/hi-turns.XXXXXX") || { rm -rf "$DIR/lock"; die 'no temp dir'; }
  trap 'rm -rf "$W" "$DIR/lock"' EXIT
  trap 'exit 143' TERM; trap 'exit 130' INT; trap 'exit 129' HUP
  started=$(iso "$(date +%s)"); t=$(now); : >"$W/err"; : >"$W/did"
  [ -s "$DIR/since" ] || iso "$t" >"$DIR/since"
  since=$(cat "$DIR/since")
  epoch=$(jq -nr --arg s "$since" '$s | fromdateiso8601' 2>/dev/null) || die "$DIR/since is not a UTC time: $since"
  [ "$t" -ge "$(cat "$DIR/retry_at" 2>/dev/null || echo 0)" ] || return 0
  max=$(num max_sessions 5)
  due "$since" "$epoch" >"$W/due"
  while IFS="$TAB" read -r -a r <&3; do
    [ "$calls" -lt "$max" ] || break
    n=$((n + 1))
    read_session "${r[@]}" </dev/null
    case $? in
      4) ;;
      1) calls=$((calls + 1)); rc=1; echo $((t + BACKOFF)) >"$DIR/retry_at"; break ;;
      *) calls=$((calls + 1)) ;;
    esac
  done 3<"$W/due"
  left=$(($(wc -l <"$W/due") - n))
  DID=$(jq -rs 'def sum(f): map(f // 0) | add // 0; def s($n; $w): "\($n) \($w)\(if $n == 1 then "" else "s" end)";
    "read \(s(map(select(.error | not)) | length; "session")): \(s(sum(.feedback); "correction")), \(s(sum(.loose_ends); "loose end")), \(s(sum(.findings); "finding")), $\(sum(.cost_usd) * 10000 | round / 10000)"
    + (map(select(.error)) | if length > 0 then "; \(length) with no usable reply" else "" end)' "$W/did")
  left=$([ "$left" = 0 ] || echo "$left due sessions left to the next run")
  if [ "$calls" = 0 ]; then
    # Idle: said once an hour, so the log does not fill with it.
    [ "$((t - $(cat "$DIR/idle_reported" 2>/dev/null || echo 0)))" -ge 3600 ] || return 0
    echo "$t" >"$DIR/idle_reported"
  fi
  [ "$rc" != 0 ] || rm -f "$DIR/retry_at"
  report "$rc" "$DID" "$left" "$started"
  DID="$DID${left:+; $left}"
  [ "$rc" = 0 ] || warn "$(head -c 300 "$W/err")"
  return "$rc"
}

cmd_rescan() {
  local to
  [ "${1:-}" = --days ] && [ $# -eq 2 ] || die 'usage: rescan --days N'
  case "$2" in ''|0*|*[!0-9]*) die "rescan: --days wants a number, got '$2'" ;; esac
  enabled || die 'rescan: the reader is off; set turns.enabled to true in your own config first'
  mkdir -p "$DIR"
  to=$(iso "$(($(now) - $2 * 86400))")
  # Never forward: what was still to be read stays so.
  if [ ! -s "$DIR/since" ] || [[ "$to" < "$(cat "$DIR/since")" ]]; then echo "$to" >"$DIR/since"; fi
  rm -f "$DIR/retry_at"
  cmd_run || return $?
  printf 'turns: reading from %s; %s\n' "$(cat "$DIR/since")" "${DID:-another run is under way, the next one goes back}"
}

# A run of its own, outliving the hook or the watch that started it.
start() { mkdir -p "$DIR"; (nohup bash "$HERE/turns.sh" run </dev/null >/dev/null 2>&1 &); }

cmd_tick() {
  if ! enabled; then rm -f "$DIR/since"; return 0; fi
  # Claude Code's default dir is never named: that would give it a second global config.
  if [ "${1%/}" = "$HOME/.claude" ]; then unset CLAUDE_CONFIG_DIR; elif [ -n "${1:-}" ]; then export CLAUDE_CONFIG_DIR="$1"; fi
  start
}

cmd_hook_stop() {
  cat >/dev/null
  # Not from a run's own model call, nor from any headless session.
  [ -z "${HI_THREADS_INNER:-}" ] || return 0
  case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) return 0 ;; esac
  if ! enabled; then rm -f "$DIR/since"; return 0; fi
  [ -z "$(find "$DIR/looked" -mmin -5 2>/dev/null)" ] || return 0
  mkdir -p "$DIR" && touch "$DIR/looked"
  start
}

command -v jq >/dev/null 2>&1 || { [ "${1:-}" = hook-stop ] && exit 0; die 'jq is required'; }
cmd=${1:-}; [ $# -eq 0 ] || shift
# A state written by a newer highness: refused, never misread; a hook lets the session go on.
. "$HERE/hi-lib.sh"
if ! hi_state_format 2>/dev/null; then
  [ "$cmd" = hook-stop ] && exit 0
  hi_state_format; exit 2
fi
case "$cmd" in
  run) cmd_run ;;
  rescan) cmd_rescan "$@" ;;
  tick) cmd_tick "${1:-}" ;;
  hook-stop) cmd_hook_stop ;;
  *) die 'usage: turns.sh run | rescan --days N | hook-stop | tick [<config dir>]' ;;
esac
