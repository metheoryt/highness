#!/usr/bin/env bash
# weekly.sh: the weekly look (docs/domain.md, Weekly look; highness#601). Once a week, over the traces of the
# work in one project: where agents keep stumbling, which instructions no longer pay, where the person spent
# needless effort. It only proposes. A script counts and writes; a model that had no part in the work only judges.
#
#   weekly.sh run [options] [<dir>]    one pass over the project at <dir> (default the cwd). A job of the queue
#                                      (jobs.sh), off until the person adds it
#   weekly.sh traces [<dir>]           what is counted, with no model: works, cases, kind, tool, shape
#   weekly.sh sheet [<dir>]            the lines that wait for the person's word, the most important first
#   weekly.sh answer <line> yes|no ['<their words>']   the person's answer; a yes prints what is to be done
#   weekly.sh done <line> '<what was changed, where>'  a yes was carried out
#   weekly.sh show <fault or line>     all of it, with the cases of a fault. Stays on this machine
#   weekly.sh readout [<dir>]          what became of every proposal and fault, and what the passes cost
#   weekly.sh again '<json>'           a new mechanism is to be looked at again: {"name", "counts", "uses"?, "on"?}:
#                                      `counts` the `crew` mark of the log records it leaves at each use, `uses`
#                                      how many of them, `on` a date (YYYY-MM-DD); the first to come is due
#   weekly.sh stale '<file: what it says, what is so>'   stale text an agent met outside its change (claims.md): a
#                                      case for the next pass, never a ticket by itself
#   weekly.sh offer '<json>'           another part's line for the sheet: {"type": "goal" or "look", "key", "text", "do"}
#   weekly.sh section [<dir>]          the pulse's lines
#
# Options of run: --dry-run    ask the models, write and file nothing, say what would be done and show the sheet
#                 --model M    default opus
#                 --repo R     owner/repo for the tickets whose fix is in no repo of the project
#                 --public     may write text in public repos; without it such a ticket is a line of the sheet
#                 --label L, --project P   on each ticket filed; --label may repeat
#                 --read DIR   one more directory whose instructions are looked at; may repeat
#
# A fault is one cause seen in two separate pieces of work or more: a workspace is one piece, else a session.
# The model names which shapes and cases belong together; the count is this script's. It is filed as a
# GitHub ticket with its counts (never a quote: `show` has the cases), at most MAX_FILED a pass, the most widespread
# first; where that cannot be, it is a line of the sheet. Four weeks after the ticket closed the same shapes are counted again and
# the result is commented: helped, did not help (the ticket is opened again), or unknown.
#
# Everything for the person is one sheet a week: an item of the inbox with `crew.inbox` on, and always a section of
# the pulse, so nobody needs the inbox for it. No number bounds it: a last call reads all that was found and
# keeps what is worth their time (highness#685), the most important first, each with what it changes for them. A
# sheet with no line says that nothing was. What was not answered when the next one comes is archived. No line comes twice.
#
# Store: records in the register's log, each with its `root`: weekly-run, weekly-fault, weekly-recount, weekly-line,
# weekly-sheet, weekly-answer, weekly-done, weekly-dropped, weekly-again, stale. $STATE/weekly/<project>.pass: the steps an
# unfinished pass is done with. Of the person's words only corrections, which the log has already (turns.sh).
# Exit: 0 done; 75 stopped at the budget line, the queue tries again; 1 a model or the forge failed; 2 refused.
# Seams: HI_NOW (epoch), HI_MEET_DIRS (meet.sh), HI_WEEKLY_TIMEOUT (seconds a call, 1500). bash 3.2, BSD tools, jq 1.7.
set -uo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
DIR="$STATE/weekly"
TAB=$(printf '\t')
DAYS=28          # what a count covers: transcripts are deleted after 30 days by default
MAX_FILED=5      # tickets a pass
. "$HERE/hi-lib.sh"
. "$HERE/project.sh"

die() { printf 'weekly: %s\n' "$*" >&2; exit 2; }
warn() { printf 'weekly: %s\n' "$*" >&2; }
now() { printf '%s\n' "${HI_NOW:-$(date +%s)}"; }
iso() { jq -nr --argjson t "$1" '$t | todate'; }
reg() { bash "$HERE/register.sh" "$@"; }
cfg() { bash "$HERE/config.sh" get --user "$1" 2>/dev/null; }
own_jobs() { :; }
command -v jq >/dev/null 2>&1 || die 'jq is required'

# log <json>: one record of this project; with --dry-run it is kept for this pass alone.
log() {
  printf '%s' "$1" | jq -c --arg r "$ROOT" --arg at "$(iso "$(now)")" '{at: $at} + . + {root: $r}' \
    | if [ -n "$DRY" ]; then cat >>"$W/dry"; else reg log append -; fi || { warn 'the log could not be written'; return 1; }
}
records() { reg log read && cat "$W/dry"; }

# ── the view ─────────────────────────────────────────────────────────────────

# VIEW: the log to {lines, faults, sheet, runs, again, dropped} of this project. A line is waiting (not weighed
# yet), left (not worth a line), open (on the last sheet), archived, declined, accepted or done. One that says the
# same as another is `into` it and shares its fate, and is in the `covers` of that one. `heard`: its answer, for the models, null before the person could
# give one; `unsaid`: why it was left out, which may be in their words and so goes to the last call alone.
VIEW='
  def words: ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; " ") | gsub("^ | $"; "");
  def view: ($now - 56 * 86400 | todate) as $old | [.[] | select(.root == $root)] as $log
    | def of($c): $log | map(select(.crew == $c));
      (of("weekly-answer") | map({(.line): .}) | add // {}) as $a | (of("weekly-done") | map({(.line): .}) | add // {}) as $d
    | of("weekly-sheet") as $s | ($s | map(.lines[]) | unique) as $told | ($s[-1].lines // []) as $last
    | ($s | map(.worth) | add // {}) as $worth | ($s | map(.into) | add // {}) as $into | ($s | map(.left) | add // {}) as $left | ($s | map(.tells) | add // {}) as $tells
    | (($s[-1].at // "") > ($now - 6 * 86400 | todate)) as $young
    | (of("weekly-recount") | group_by(.fault) | map({(.[0].fault): .[-1]}) | add // {}) as $r
    | (of("weekly-line") | unique_by(.line) | sort_by(.at) | map(($into[.line] // .line) as $l | . + {answer: $a[$l], made: $d[$l], into: $into[.line], worth: $worth[.line], tells: $tells[.line],
         status: (if $a[$l].answer == "no" then "declined" elif $d[$l] then "done" elif $a[$l] then "accepted"
           elif $last | index([$l]) then "open" elif $told | index([$l]) then "archived" elif $left[$l] then "left" else "waiting" end)}
         | .heard = ({declined: "no", accepted: "yes", done: "yes", archived: "no answer", left: "not brought", open: (if $young then null else "no answer" end)}[.status])
         | .unsaid = (if .status == "left" then $left[$l] else null end))) as $lines
    | ($lines | map(.line as $l | . + {covers: [$lines[] | select(.into == $l) | .text]})) as $lines
    | ($lines | map(select(.type == "fault" and .status == "left") | .key)) as $unsaid
    # held: nothing new to say of it. One whose change helped, or of which too little was seen, is new again after eight
    # weeks, and so is one whose line was left out; one with no shape to count at once, since only reading can find it again.
    | def held: if .fault as $f | $unsaid | index([$f]) then .at > $old else .recount == null or (.recount.verdict | IN("helped", "unknown") | not) or (.recount.at > $old and .sigs != []) end;
    {sheet: ($s[-1] // null), runs: of("weekly-run"), dropped: of("weekly-dropped"),
       lines: $lines,
       faults: (of("weekly-fault") | map(. + {recount: $r[.fault]}) | map(. + {held: held})),
       again: (of("weekly-again") | unique_by(.name))};'
# see <jq args…> <program over the view>
see() {
  local p=${!#}
  set -- "${@:1:$(($# - 1))}"
  records | jq -cs --arg root "$ROOT" --argjson now "$(now)" "$@" "$VIEW view | $p"
}

# ── the traces ───────────────────────────────────────────────────────────────

# places: $W/where, for each directory a session began in: the piece of work it is, or `-` when each session
# there is one of its own (a main checkout), and the checkout whose settings
# held there: the workspace while it stands, else its clone. A directory of no repo of the project is left out. A
# workspace that is gone is known by the name of its repo in its path.
places() {
  local d m t
  while IFS= read -r d; do
    if [ -d "$d" ]; then
      m=$(main_of "$d") || continue
      case "$m" in "$ROOT"|"$ROOT"/*) ;; *) cut -f1 "$W/scope" | grep -xF -- "$m" >/dev/null || continue ;; esac
      t=$(git -C "$d" rev-parse --show-toplevel 2>/dev/null) && [ -n "$t" ] && t=$(cd "$t" && pwd -P) || t=$m
      if [ "$t" = "$m" ]; then printf '%s\t-\t%s\n' "$d" "$m"; else printf '%s\t%s\t%s\n' "$d" "$t" "$t"; fi
    else
      printf '%s\n' "$d" | awk -F'\t' -v OFS='\t' 'FNR == NR { n = $1; sub(/.*\//, "", n); is[n] = $1; next }
        { k = split($0, p, "/"); for (i = 2; i < k - 1; i++) if ((p[i] == "workspaces" || p[i] == "worktrees") && (p[i + 1] in is)) {
            w = ""; for (j = 2; j <= i + 2; j++) w = w "/" p[j]; print $0, w, is[p[i + 1]]; i = k } }' "$W/scope" -
    fi
  done
}

# gather: $W/rows, every trace of the last DAYS days in this project, each call once, with its `work`; $W/count,
# {of: the pieces of work, sessions}; $W/shapes, the shapes counted.
gather() {
  local src since till
  since=$(iso "$(($(now) - DAYS * 86400))"); till=$(iso "$(($(now) + 86400))")
  bash "$HERE/meet.sh" sources | while IFS= read -r src; do
    find -H "$src/projects/" -mindepth 2 -maxdepth 2 -name '*.jsonl' -mtime "-$((DAYS + 1))" 2>/dev/null
  done | awk '{ b = $0; sub(/.*\//, "", b) } !seen[b]++' >"$W/files"
  # Quoted for xargs, a path may hold a space or a quote. Four at a time, each into a file of its own.
  mkdir "$W/raw.d"
  [ ! -s "$W/files" ] || sed 's/[^A-Za-z0-9_./-]/\\&/g' "$W/files" \
    | xargs -n 25 -P 4 sh -c 'd=$1 l=$2 s=$3 t=$4; shift 4; exec jq -nRc -L "$l" --arg since "$s" --arg till "$t" -f "$l/traces.jq" "$@" >"$d/$$"' sh "$W/raw.d" "$HERE" "$since" "$till" || return 1
  find "$W/raw.d" -type f -exec cat {} + >"$W/raw.jsonl"; rm -rf "$W/raw.d"
  jq -r .cwd "$W/raw.jsonl" | sort -u | places >"$W/where"
  jq -cs --rawfile w "$W/where" '($w | split("\n") | map(select(. != "") | split("\t") | {(.[0]): .[1]}) | add // {}) as $w
    | map(select($w[.cwd]) | .work = (if $w[.cwd] == "-" then .s else $w[.cwd] end))
    | (map(select(.k == "seen"))[]), (map(select(.k != "seen")) | sort_by(.at) | unique_by(.id)[])' "$W/raw.jsonl" >"$W/rows" || return 1
  jq -cs '{of: (map(.work) | unique | length), sessions: (map(.s) | unique | length)}' "$W/rows" >"$W/count"
  # A message with next to no words says nothing.
  jq -cs 'map(select(.k != "seen" and (.sig | gsub("[^A-Za-z\\p{L}]"; "") | length) >= 8))
    | group_by([.k, .tool, .sig]) | map({kind: .[0].k, tool: .[0].tool, sig: .[0].sig, works: (map(.work) | unique), cases: length, cmd: .[-1].cmd,
        dates: (map(.at[:10]) | unique)}) | sort_by(-(.works | length), -.cases)[]' "$W/rows" >"$W/shapes"
}

# shapeless: $W/cases: corrections in the person's words (the reader's, turns.sh), reverts on the repos' trunks,
# changes an agent made that were taken back, and stale text an agent met. {n, kind, work, at, text}
shapeless() {
  local since p slug h
  since=$(iso "$(($(now) - DAYS * 86400))")
  reg log read | jq -cn --arg s "$since" '[inputs] as $log | ($log | map(select(.crew == "did") | {(.id): .}) | add // {}) as $did | $log[] | select(.at >= $s) | if .kind == "feedback" then {kind: "correction", cwd, s: .session, at, text}
    elif .crew == "undone" and .not_done != true then {kind: "undone", work: "change \(.change)", root: $did[.change].root, at, text: "\($did[.change].did): \(.did)"}
    elif .crew == "stale" then {kind: "stale", cwd, s: (.session // ""), at, text} else empty end' >"$W/log" || return 1
  jq -r 'select(.cwd) | .cwd' "$W/log" | sort -u | places >"$W/where2"
  while IFS="$TAB" read -r p slug h <&3; do
    git -C "$p" log -n 50 --since="$since" --grep='^Revert "' --format="%H$TAB%cI$TAB%s" "$(git -C "$p" symbolic-ref -q refs/remotes/origin/HEAD || echo HEAD)" -- 2>/dev/null </dev/null \
      | jq -Rc --arg r "$slug" 'split("\t") | {kind: "revert", work: .[0], at: .[1], text: "\($r): \(.[2])"}'
  done 3<"$W/scope" >"$W/reverts"
  jq -cs --rawfile w "$W/where2" --arg root "$ROOT" '($w | split("\n") | map(select(. != "") | split("\t") | {(.[0]): .[1]}) | add // {}) as $w
    | map(if .kind | IN("correction", "stale") then select($w[.cwd]) | .work = (if $w[.cwd] == "-" then .s else $w[.cwd] end)
          elif .kind == "undone" then select(.root == $root) else . end)
    | to_entries | map({n: "\({correction: "c", revert: "r", undone: "u", stale: "t"}[.value.kind])\(.key + 1)"} + (.value | {kind, work, at, text}))[]' "$W/log" "$W/reverts" >"$W/cases"
}

# talk: what the person typed in the last week in this project, each with the end of what came before it, the
# newest first up to a size one call takes. A worker's session holds its coordinator's words, not theirs.
talk() {
  local f since
  since=$(iso "$(($(now) - 7 * 86400))")
  jq -r 'select(.k == "seen") | .s' "$W/rows" | sort -u >"$W/ours"
  awk 'FNR == NR { is[$0] = 1; next } { b = $0; sub(/.*\//, "", b); sub(/\.jsonl$/, "", b) } b in is' "$W/ours" "$W/files" \
    | while IFS= read -r f; do
      [ -n "$(find "$f" -mtime -8 2>/dev/null)" ] || continue
      jq -nRc -L "$HERE" --arg since "$since" 'include "typed";
        foreach (inputs | fromjson? | select(type == "object" and .isSidechain != true)) as $r ({last: "", w: null}; .out = null
          | (if .w == null and $r.type == "user" and $r.isMeta != true then ($r.message.content | body | clean) as $b | if $b == "" then . else .w = ($b | worker) end else . end)
          | if .w == true then . elif $r.type == "assistant" then ([$r.message.content[]? | select(type == "object" and .type == "text") | .text] | join("\n")) as $t | (if $t != "" then .last = $t else . end)
            elif ($r.timestamp // "") >= $since then ($r | said | join("\n")) as $p | (if $p != "" then .out = {at: $r.timestamp, last, p: $p} else . end) else . end;
          .out | select(. != null)) | {at, t: "[CLAUDE] …\(.last | gsub("\\s+"; " ") | .[-400:])\n[USER] \(.p | gsub("\\s+"; " ") | .[:500])"}' "$f"
    done | jq -rs 'sort_by(.at) | reverse | unique_by(.t) | sort_by(.at) | reverse
      | reduce .[] as $x ({n: 0, t: []}; if .n > 120000 then . else .n += ($x.t | length) | .t += [$x.t] end) | .t | reverse | join("\n\n")' >"$W/talk"
}

# ── the models ───────────────────────────────────────────────────────────────

# room_left: the budget line, looked at between two calls: a call with no tools never meets the hook that stops one.
room_left() { [ -z "${HI_JOB:-}" ] || bash "$HERE/budget.sh" check ${CLAUDE_CONFIG_DIR:+"$CLAUDE_CONFIG_DIR"} >/dev/null 2>&1; }

# ask <prompt> <input> <the key the reply must have> [read]: the reply, one JSON object, in $W/reply. With `read`
# the model may read files of the project and nothing else. Exit 1 not reached, 3 no usable reply, 75 the budget line.
ask() {
  local rc set d
  room_left || return 75
  : >"$W/reply"
  set=$(jq -nc --arg hook "${HI_HOLD_HOOK:-}" --arg s "/$STATE" '
    {permissions: {deny: ([".env*", "*.pem", "*.key", "id_*", "credentials*", ".netrc", ".npmrc", ".pypirc"] | map("Read(//**/\(.))") + ["Read(\($s)/**)"])}}
    + (if $hook == "" then {disableAllHooks: true} else {hooks: {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $hook}]}]}} end)')
  if [ "${4:-}" = read ]; then
    set -- "$1" "$2" "$3" --restricted --permission-mode dontAsk --tools 'Read,Grep,Glob' --allowedTools 'Read,Grep,Glob' --add-dir "$ROOT"
    while IFS= read -r d; do case "$d" in ''|"$ROOT"|"$ROOT"/*) ;; *) set -- "$@" "$d" ;; esac; done <<END
$(cut -f1 "$W/scope"; cat "$W/read")
END
  else set -- "$1" "$2" "$3" --tools ''; fi
  local prompt=$1 in=$2 key=$3; shift 3
  (cd "$ROOT" && export HI_THREADS_INNER=1 && timed "${HI_WEEKLY_TIMEOUT:-1500}" claude -p --model "$MODEL" --strict-mcp-config --no-session-persistence \
    --output-format json --settings "$set" --system-prompt "$(cat "$HERE/$prompt")" "$@") <"$in" >"$W/raw" 2>"$W/err"; rc=$?
  jq -cs 'flatten | map(select(type == "object" and .type == "result")) | last // empty' "$W/raw" >"$W/result" 2>/dev/null
  jq -c '{cost: (.total_cost_usd // 0), tokens: ([.usage | objects | .input_tokens, .cache_creation_input_tokens, .cache_read_input_tokens, .output_tokens | numbers] | add // 0)}' "$W/result" >>"$W/cost" 2>/dev/null
  held && return 75
  if [ "$rc" != 0 ] || [ ! -s "$W/result" ] || jq -e '.is_error == true' "$W/result" >/dev/null; then
    [ "$rc" != 124 ] || echo "no answer in ${HI_WEEKLY_TIMEOUT:-1500} s" >"$W/err"
    jq -r '.result // empty | strings' "$W/result" >>"$W/err" 2>/dev/null
    return 1
  fi
  jq -ce --arg k "$key" '.result | strings | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson? | select(type == "object" and (.[$k] | type) == "array")' \
    "$W/result" >"$W/reply" 2>/dev/null || return 3
}

answered() { see '.lines[] | {type, text} + (if .heard then {answer: .heard} else {} end)'; }
language() { local l; l=$(cfg .session.language); printf '%s\n' "${l:-English}"; }

# ── what comes of it ─────────────────────────────────────────────────────────

name_of() { printf '%s' "$1" | git hash-object --stdin | cut -c1-8; }
say() { printf '%s\n' "$*" | tee -a "$W/did"; }

# line <json {type, key, text, do, …}>: a line for a sheet, unless one with that key ever was.
line() {
  local rec id
  rec=$(printf '%s' "$1" | jq -c "$CLEAN"' .text |= (one | mask | .[:300]) | .do |= (. // "" | one | mask | .[:600])') || return 1
  id="w-$(name_of "$ROOT$TAB$(printf '%s' "$rec" | jq -r '"\(.type) \(.key)"')")"
  [ "$(see --arg i "$id" 'any(.lines[]; .line == $i)')" != true ] || return 0
  log "$(printf '%s' "$rec" | jq -c --arg i "$id" '{kind: "report", crew: "weekly-line", line: $i} + .')" || return 1
  say "line	$(printf '%s' "$rec" | jq -r '"\(.type)\t\(.text)"')"
}

# A revert and a change taken back name no workspace, so each may be the trace of a piece of work counted already:
# the three are never added up, the largest counts.
# faults: the model's groups in $W/reply, counted here: {title, cause, change, how, displaces, repo, sigs, works, cases,
# dates}, the most widespread first. Said in the person's own words, a text goes no further than this machine.
faults() {
  jq -c --slurpfile sh "$W/named" --slurpfile ca "$W/cases" --rawfile talk "$W/talk" "$CLEAN"'
    def words: ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; " ") | gsub("^ | $"; "");
    def runs: words | split(" ") as $w | [range(0; ($w | length) - 5) as $i | $w[$i:$i + 6] | join(" ")];
    (($talk | split("\n") | map(select(startswith("[USER] ")))) + ($ca | map(select(.kind | IN("correction", "undone")) | .text)) | map(words) | join(" | ")) as $said
    | [.faults[] | select(type == "object" and all(.title, .cause, .change; type == "string" and test("\\S")) and (.of | type) == "array")
        | select(.how | IN("tool", "check", "reword", "rule")) | select(.how != "rule" or (.displaces | type == "string" and test("\\S")))
        | . as $f | [$sh[] | select(.n as $n | $f.of | index([$n]))] as $s | [$ca[] | select(.n as $n | $f.of | index([$n]))] as $c
        | {title: (.title | one | .[:200]), cause: (.cause | one | .[:1500]), change: (.change | one | .[:1000]), how, displaces: ((.displaces | strings | one | .[:300]) // null), repo: ((.repo | strings) // ""),
           sigs: ($s | map({kind, tool, sig})), 
           works: ([(($s | map(.works[])) + ($c | map(select(.kind | IN("correction", "stale")) | .work)) | unique | length), ($c | map(select(.kind == "revert") | .work) | unique | length), ($c | map(select(.kind == "undone") | .work) | unique | length)] | max),
           cases: (($s | map(.cases) | add // 0) + ($c | length)), shapeless: ($c | length), dates: (($s | map(.dates[])) + ($c | map(.at[:10])) | unique), refs: ($c | map({kind, at, work} + (if .kind == "stale" then {text} else {} end)))}
        | select(.works >= 2)
        | .quotes = any("\(.title) \(.cause) \(.change)" | runs[]; . as $r | $said | contains($r))]
    | sort_by(-.works, -.cases)[]' "$W/reply"
}

# file_fault <fault json> <its id>: a GitHub ticket; TICKET, or WHY not. Exit 3: it could be one, but this pass has
# filed its MAX_FILED (FILED).
file_fault() {
  local repo
  TICKET='' WHY=''
  repo=$(printf '%s' "$1" | jq -r '.repo | ascii_downcase'); [ -n "$repo" ] && in_scope "$repo" >/dev/null || repo=$REPO
  [ -n "$repo" ] || { WHY='its fix is in no GitHub repo of the project, and the job names none (--repo)'; return 1; }
  [ "$(printf '%s' "$1" | jq .quotes)" = false ] || { WHY='its text repeats words of yours'; return 1; }
  printf '%s' "$1" | jq -r --arg m "$MARKER" --arg id "$2" --argjson of "$(jq .of "$W/count")" --arg d "$DAYS" '
    def many($n; $w): "\($n) \($w)\(if $n == 1 then "" else "s" end)";
    .title, "\($m) \(.cause)\n\n**Seen** in \(.works) of \($of) separate pieces of work in \($d) days, \(many(.cases; "case")), on \(.dates | join(", ")). The cases stay on the machine that counted them: `weekly.sh show \($id)`.\n\n**Smallest change** (\({tool: "fix the tool, or remove the line that causes it", check: "a check", reword: "a line reworded", rule: "a new rule"}[.how])): \(.change)"
      + (if .displaces then "\n\n**It displaces:** \(.displaces)" else "" end)
      + "\n\nFour weeks after this closes the same count is run again, and its result is commented here.\n\n<!-- hi:weekly \($id) -->"' >"$W/post"
  file_in "$repo" "<!-- hi:weekly $2 -->" "$MAX_FILED"
}

# listed: a shape whose every denial was of what the person's authority list gives the agent says so, as `list`: the
# list and an enforcer disagree (authority.sh conflicts, by a rung's `match`). Each denial is held against the list as it
# is where it was, which may narrow it.
listed() {
  local c
  jq -c --rawfile w "$W/where" '($w | split("\n") | map(select(. != "") | split("\t") | {(.[0]): .[2]}) | add // {}) as $w
    | select(.k == "denied") | {clone: ($w[.cwd] // "-"), command: .full, rule: .id, by: "x"}' "$W/rows" >"$W/denied" || return 1
  jq -r .clone "$W/denied" | sort -u | while IFS= read -r c; do
    # Begun in an umbrella's root, it is not known which clone it was about: the strictest of them counts (`-`).
    set -- --clone "$c"
    if [ "$c" = "$ROOT" ]; then if [ -f "$ROOT/repos.txt" ]; then set -- --clone -; else set --; fi; fi
    jq -c --arg c "$c" 'select(.clone == $c)' "$W/denied" | bash "$HERE/authority.sh" --root "$ROOT" "$@" conflicts 2>/dev/null
  done | jq -c 'capture("^(?<rung>.*?) — denied by x \\((?<id>[^)]*)\\)")' >"$W/theirs"
  jq -c --slurpfile t "$W/theirs" --slurpfile r "$W/rows" '. as $s
    | if .kind != "denied" then . else
        [$r[] | select({k, tool, sig} == {k: $s.kind, tool: $s.tool, sig: $s.sig}) | .id] as $ids
        | [$t[] | select(.id as $i | $ids | index([$i]))] as $m
        | if ($m | map(.id) | unique | length) == ($ids | length) then .list = ($m | map(.rung) | unique | join("; ")) else . end end' "$W/named" >"$W/new" && mv "$W/new" "$W/named"
}

# step_faults: the first call: what keeps going wrong becomes tickets, and what would spare the person effort a line.
step_faults() {
  local r f id
  FILED=0
  talk; shapeless || return 1
  # A shape of a known fault is that fault's: it is counted again there.
  see '[.faults[] | select(.held) | .sigs[]]' >"$W/taken"
  see '[.faults[] | select(.held) | .refs[]?]' >"$W/told"
  # Two stale texts can be logged in one second, so their words tell them apart.
  jq -c --slurpfile t "$W/told" 'select(({kind, at, work} + (if .kind == "stale" then {text} else {} end)) as $k | $t[0] | index([$k]) | not)' "$W/cases" >"$W/new" && mv "$W/new" "$W/cases" || return 1
  jq -c --slurpfile t "$W/taken" 'select((.works | length) >= 2)
    | {kind, tool, sig} as $k | select($t[0] | index([$k]) | not)' "$W/shapes" | awk 'NR <= 80' | jq -cs 'to_entries[] | {n: "s\(.key + 1)"} + .value' >"$W/named" || return 1
  listed || return 1
  { printf 'LANGUAGE: %s\n\nREPOS:\n' "$(language)"; cut -f2 "$W/scope"
    printf '\nKNOWN:\n'; see '.faults[] | select(.held) | {title, ticket}'; printf '\nANSWERED:\n'; answered
    printf '\nSHAPES:\n'; jq -c '{n, kind, tool, works: (.works | length), cases, sig, cmd} + (if .list then {list} else {} end)' "$W/named"
    printf '\nCASES:\n'; jq -c '{n, kind, work: (.work | split("/") | last), at: .at[:10], text: .text[:600]}' "$W/cases"
    [ "$(cfg .turns.enabled)" = true ] || echo '(the reader of corrections is off here: there are none to show, which does not mean there were none)'
    printf '\nTALK:\n'; cat "$W/talk"; } >"$W/in"
  ask weekly-faults.md "$W/in" faults; r=$?; [ "$r" = 0 ] || return "$r"
  faults >"$W/faults" || return 3
  while IFS= read -r f <&4; do
    id=$(printf '%s' "$f" | jq -c '.sigs, .refs')
    # The same shapes filed anew, after its change was counted, are another fault.
    id="f-$(name_of "$ROOT$TAB$id$(see --argjson f "$f" '[.faults[] | select(.sigs == $f.sigs and .refs == $f.refs and (.held | not))] | length | select(. > 0)')")"
    file_fault "$f" "$id"; r=$?
    [ "$r" != 3 ] || { say "left	$(printf '%s' "$f" | jq -r .title) (the next pass finds it again)"; continue; }
    if [ "$r" != 0 ]; then
      line "$(printf '%s' "$f" | jq -c --arg id "$id" --arg w "$WHY" '{type: "fault", key: $id, text: "\(.title) (\(.works) pieces of work)", do: "\(.change) [no ticket was filed: \($w)]"}')" || return 1
    fi
    log "$(printf '%s' "$f" | jq -c --arg id "$id" --arg t "$TICKET" --argjson c "$(cat "$W/count")" --arg d "$DAYS" '{kind: "report", crew: "weekly-fault", fault: $id, ticket: $t,
      before: {works, cases, of: $c.of, days: ($d | tonumber)}} + del(.works, .cases, .quotes)')" || return 1
    say "fault	$id	$(printf '%s' "$f" | jq -r '"\(.works) works, \(.cases) cases\t\(.title)"')	${TICKET:-on the sheet: $WHY}"
  done 4<"$W/faults"
  jq -c '.ease | arrays | .[] | objects | select(all(.seen, .do; type == "string" and test("\\S"))) | {type: "ease", key: (.do | ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; " ")), text: "\(.seen) → \(.do)", do: .do, why: (.why // "")}' "$W/reply" >"$W/ease"
  while IFS= read -r f <&4; do line "$f" || return 1; done 4<"$W/ease"
}

# has_words <file> <words>: they stand in it, white space aside, and it is in a place that was looked at.
has_words() {
  local d f
  f=$(cd "$(dirname "$1")" 2>/dev/null && printf '%s/%s\n' "$(pwd -P)" "$(basename "$1")") && [ -f "$f" ] || return 1
  while IFS= read -r d; do case "$f" in "$d"/*) jq -Rse --arg q "$2" 'def one: gsub("\\s+"; " ") | gsub("^ | $"; ""); (one | contains($q | one)) and ($q | one | length) >= 12' "$f" >/dev/null; return ;; esac; done <<END
$ROOT
$(cut -f1 "$W/scope"; cat "$W/read")
END
  return 1
}

# A rule against something rare and costly is never proposed because nothing happened.
COSTLY='secret|token|password|credential|\bkeys?\b|publish|publicly|public repo|force-push|irreversib|cannot be undone|destroy|data loss|lose work|lost work|spend|money|payment|production|секрет|парол|токен|публик|необратим|деньг'

# step_rules: instructions to remove, each found word for word where the model says it stands.
step_rules() {
  local r d g why
  { printf 'LANGUAGE: %s\n\nPLACES:\n' "$(language)"; { echo "$ROOT"; cut -f1 "$W/scope"; cat "$W/read"; } | sort -u
    printf '\nDID NOT HELP:\n'; see '.faults[] | select(.recount.verdict == "did not help") | {fault, title, change}'; printf '\nANSWERED:\n'; answered; } >"$W/in"
  ask weekly-rules.md "$W/in" drops read; r=$?; [ "$r" = 0 ] || return "$r"
  jq -c '.drops[] | objects' "$W/reply" >"$W/drops"
  while IFS= read -r d <&4; do
    why=''; g=$(printf '%s' "$d" | jq -r '.ground | strings')
    if ! printf '%s' "$d" | jq -e '(.quote | type == "string" and length >= 20) and (.file | type) == "string" and (.why | type == "string" and test("\\S"))' >/dev/null; then why='no quote, file or reason'
    elif ! has_words "$(printf '%s' "$d" | jq -r .file)" "$(printf '%s' "$d" | jq -r .quote)"; then why='its words are not in that file'
    else case "$g" in
      stale|duplicate|replaced)
        if [ "$g" = stale ] && printf '%s' "$d" | jq -e '(.gone | type == "string" and length > 3) and (.gone as $g | .quote | contains($g))' >/dev/null; then
          r=$(printf '%s' "$d" | jq -r .gone); case "$r" in "~/"*) r="$HOME/${r#"~/"}" ;; esac
          { [ -e "$r" ] || [ -e "$ROOT/$r" ] || [ -e "$(dirname "$(printf '%s' "$d" | jq -r .file)")/$r" ] || cut -f1 "$W/scope" | while IFS= read -r p; do [ ! -e "$p/$r" ] || echo here; done | grep here >/dev/null; } && why="$r is still there"
        else
          printf '%s' "$d" | jq -e '(.other | type) == "object" and all(.other.file, .other.quote; type == "string") and ([.file, .quote] != [.other.file, .other.quote])' >/dev/null \
            && has_words "$(printf '%s' "$d" | jq -r .other.file)" "$(printf '%s' "$d" | jq -r .other.quote)" || why='what shows it is not where it is said to be'
        fi ;;
      no-help) [ "$(see --arg f "$(printf '%s' "$d" | jq -r '.fault // ""')" 'any(.faults[]; .fault == $f and .recount.verdict == "did not help")')" = true ] || why='no count shows that it did not help' ;;
      *) why="no ground of the four: $g" ;; esac
    fi
    case "$g" in stale|no-help) [ -n "$why" ] || ! printf '%s' "$d" | jq -r .quote | grep -iE "$COSTLY" >/dev/null || why='it guards against something rare and costly' ;; esac
    if [ -n "$why" ]; then say "not kept	$(printf '%s' "$d" | jq -r '.why // "a rule" | tostring | .[:100]'): $why"; continue; fi
    line "$(printf '%s' "$d" | jq -c '{type: "drop", key: "\(.file) \(.quote | gsub("\\s+"; " "))", text: "\(.why) (\(.ground))", do: "Remove from \(.file): \(.quote | gsub("\\s+"; " "))", file, quote, ground, other, fault}')" || return 1
  done 4<"$W/drops"
}

OCCASIONS='An oddity in our own numbers: something in NUMBERS or in the notes that does not fit what one would expect. Ask what it would mean if it were no accident.
What others tried: how other people and teams run many agents, or solve the need behind something here; what worked, and also what failed and why.
A constraint taken away: pick one thing everyone here takes for given (a person must read this, a session must end, one worker a ticket) and ask what the work would look like without it.
Another field: how a kitchen, a hospital ward, an editorial office, a workshop or an air crew handles the thing that costs the most here, and what of it would carry over.'

step_ideas() {
  local r i n
  n=$(see '.runs | length')
  { printf 'LANGUAGE: %s\n\nOCCASION: %s\n' "$(language)" "$(printf '%s\n' "$OCCASIONS" | sed -n "$((n % 4 + 1))p")"
    printf '\nNUMBERS:\n'; cat "$W/count"; jq -c '{kind, tool, sig, works: (.works | length), cases}' "$W/shapes" | awk 'NR <= 25'
    printf '\nPLACES:\n'; { echo "$ROOT"; cut -f1 "$W/scope"; cat "$W/read"; } | sort -u; printf '\nANSWERED:\n'; answered; see '.dropped[] | {type: "idea", text: .idea, answer: "dropped: \(.why)"}'; } >"$W/in"
  ask weekly-ideas.md "$W/in" ideas read; r=$?; [ "$r" = 0 ] || return "$r"
  jq -c '.ideas[] | objects | select((.idea | type) == "string" and (.idea | test("\\S")))
    | {type: "idea", key: (.idea | ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; " ")), text: (.idea + (if (.try | type) == "string" then " (\(.try))" else "" end)), do: "Try it: \(.try // .idea)", checked}' "$W/reply" >"$W/ideas"
  while IFS= read -r i <&4; do line "$i" || return 1; done 4<"$W/ideas"
  jq -c "$CLEAN"'.dropped // [] | arrays | .[:10][] | objects | select(all(.idea, .why; type == "string")) | {kind: "report", crew: "weekly-dropped", idea: (.idea | one | mask | .[:300]), why: (.why | one | mask | .[:300])}' "$W/reply" >"$W/ideas"
  while IFS= read -r i <&4; do log "$i" || return 1; done 4<"$W/ideas"
}

# ── with no model ────────────────────────────────────────────────────────────

# VERDICT: before and after as {works, of}, compared by the share of the pieces of work. helped: so few cases after
# the change would come by chance one time in twenty at most. did not help: no such drop, and a halving would
# have shown (four times in five), which takes about 47 cases before. Else unknown.
VERDICT='
  def at_most($k; $n; $p): if $p <= 0 then 1 elif $p >= 1 then (if $k >= $n then 1 else 0 end) else
    reduce range(0; $k + 1) as $i ({t: ($n * ((1 - $p) | log)), s: 0}; .s += (.t | exp) | .t += ((($n - $i) / ($i + 1)) | if . > 0 then log else -1e9 end) + (($p / (1 - $p)) | log)) | .s end;
  def verdict($b; $a): ($b.works + $a.works) as $n
    | if $n == 0 or $a.of == 0 or $b.of == 0 then "unknown" else ($a.of / ($a.of + $b.of)) as $p | (0.5 * $a.of / (0.5 * $a.of + $b.of)) as $half
      | if at_most($a.works; $n; $p) <= 0.05 then "helped"
        else (last(range(0; $n + 1) | select(at_most(.; $n; $p) <= 0.05)) // -1) as $crit
          | if $crit >= 0 and at_most($crit; $n; $half) >= 0.8 then "did not help" else "unknown" end end end;'

# step_recount: each fault whose change was made four weeks ago or more, counted again, once a change: a ticket opened
# again and closed by another one is counted again too. One closed as not planned had no change: it is let be, and
# not filed again. A ticket that cannot be read now waits for the next pass and holds up nothing.
step_recount() {
  local f id t at after v did='' days=$((DAYS * 86400))
  see '.faults[] | select(.recount == null or (.recount.verdict | IN("did not help", "no change was made")))' >"$W/due" || return 1
  while IFS= read -r f <&4; do
    id=$(printf '%s' "$f" | jq -r .fault); t=$(printf '%s' "$f" | jq -r .ticket)
    if [ -n "$t" ]; then
      at=$(gh api --hostname github.com "repos/${t%#*}/issues/${t##*#}" --jq 'if .state != "closed" then "" elif .state_reason == "not_planned" or .state_reason == "duplicate" then "no change" else .closed_at end' 2>"$W/gh" </dev/null) || { warn "$t could not be read: $(sed -n 1p "$W/gh")"; continue; }
      if [ "$at" = 'no change' ]; then
        [ "$(printf '%s' "$f" | jq -r '.recount.verdict // ""')" = "" ] || continue
        log "$(jq -nc --arg i "$id" '{kind: "report", crew: "weekly-recount", fault: $i, verdict: "no change was made", after: null}')" || return 1
        say "recount	$id	closed with no change	$t"; continue
      fi
    else
      did=$(see --arg k "$id" '[.lines[] | select(.type == "fault" and (.key == $k or (.key | startswith($k + " undo")))) | .made // empty] | max_by(.at) // {}')
      at=$(printf '%s' "$did" | jq -r '.at // ""'); did=$(printf '%s' "$did" | jq -r '.did // ""')
    fi
    # The change that was counted already.
    [ "$(jq -nr --argjson f "$f" --arg a "$at" '$f.recount == null or $a == "" or $a > $f.recount.at')" = true ] || continue
    [ -n "$at" ] && [ "$(jq -nr --arg a "$at" '$a | fromdateiso8601')" -le "$(($(now) - days))" ] || continue
    # What was said or reverted has no shape a script could look for again.
    after=$(jq -cs --argjson f "$f" --argjson c "$(cat "$W/count")" '[.[] | select(.k != "seen") | select({kind: .k, tool, sig} as $k | $f.sigs | index([$k]))] | {works: (map(.work) | unique | length), cases: length, of: $c.of}' "$W/rows")
    v=$(jq -nr --argjson f "$f" --argjson a "$after" "$VERDICT"' if $f.shapeless > 0 then "unknown" else verdict($f.before; $a) end')
    printf '%s' "$f" | jq -r --arg m "$MARKER" --argjson a "$after" --arg v "$v" '
      "\($m) Counted again four weeks after the change: **\($v)**.\n\nBefore: \(.before.works) of \(.before.of) pieces of work in \(.before.days) days (\(.before.cases) cases). After: \($a.works) of \($a.of) (\($a.cases) cases)."
      + (if $v == "did not help" then "\n\nUndo the change and try another kind: opened again for that."
         elif $v == "unknown" then "\n\n" + (if .shapeless > 0 then "Part of it was found by reading (\(.shapeless) of the cases before), which no script can count again." else "Too few cases to tell; it is not known to be fixed." end) else "" end)' >"$W/body"
    if [ -n "$t" ] && [ -z "$DRY" ]; then
      gh issue comment "${t##*#}" -R "${t%#*}" --body-file "$W/body" >/dev/null 2>"$W/gh" </dev/null || { warn "$t: $(sed -n 1p "$W/gh")"; continue; }
      [ "$v" != 'did not help' ] || gh issue reopen "${t##*#}" -R "${t%#*}" >/dev/null 2>"$W/gh" </dev/null || warn "$t was not opened again: $(sed -n 1p "$W/gh")"
    fi
    if [ -z "$t" ] && [ "$v" = 'did not help' ]; then
      line "$(printf '%s' "$f" | jq -c --arg id "$id" --arg did "$did" --argjson a "$after" '{type: "fault", key: "\($id) undo \(.recount.at // "")", text: "Did not help: \($did) (before in \(.before.works) of \(.before.of) pieces of work, after in \($a.works) of \($a.of))", do: "Undo it and try another kind of change", owed: true}')" || return 1
    fi
    log "$(jq -nc --arg i "$id" --arg v "$v" --argjson a "$after" '{kind: "report", crew: "weekly-recount", fault: $i, verdict: $v, after: $a}')" || return 1
    say "recount	$id	$v	${t:-on no ticket}"
  done 4<"$W/due"
}

# step_due: the mechanisms to look at again, and the kind of decision whose record says it should move.
step_due() {
  local a o
  records | jq -cs --arg root "$ROOT" --argjson now "$(now)" --arg today "$(iso "$(now)" | cut -c1-10)" "$VIEW"'. as $all | view.again[] | . as $m
    | ([$all[] | select(.crew == $m.counts and .at >= $m.at)] | length) as $n
    | select((.uses != null and $n >= .uses) or (.on != null and $today >= .on))
    | {type: "again", key: "\(.name) \(.at)", text: "\(.name): used \($n) time\(if $n == 1 then "" else "s" end) since \(.at[:10]). Extend it, leave it or remove it?", do: "yes: it stays as it is. Else say in the answer what changes, or that it goes, and make that a ticket", owed: true}' >"$W/again" || return 1
  while IFS= read -r a <&4; do line "$a" || return 1; done 4<"$W/again"
  o=$(bash "$HERE/crew.sh" authority offer --root "$ROOT" --section 2>/dev/null </dev/null)
  [ -n "$o" ] || return 0
  # Named by the kind and the last word on it: its counts change every week, and after a no its record starts again.
  line "$(records | jq -cs --arg root "$ROOT" --argjson o "$o" '([.[] | select((.crew == "offer" or .crew == "weekly-done") and .rung == $o.rung and .root == $root) | .at] | last // "") as $said
    | {type: "rung", key: "\($o.rung) \($o.to) \($said)", rung: $o.rung, text: $o.title, do: $o.next, owed: true}')"
}

# ── the sheet ────────────────────────────────────────────────────────────────

# step_sheet: the last call weighs every line that waits against the others and against the answers so far: what is
# worth the person's time, in their order, what says the same as another, and what is left out. A line another
# part is owed (`owed`: a second look, a kind of decision, a goal, a look that got worse, a change to undo) may be put in its place but not left
# out. One the reply does not name waits, unless it keeps none at all: then all are left out. Never two sheets with lines within six days: a pass run by hand adds to the next.
step_sheet() {
  local ids id s r
  s=$(see --arg t "$(iso "$(($(now) - 6 * 86400))")" 'if .sheet != null and .sheet.lines != [] and .sheet.at > $t then .sheet.at[:10] else "" end') || return 1
  [ "$s" = '""' ] || { say "the sheet of $(printf '%s' "$s" | jq -r .) is the week's: what is new waits for the next"; return 0; }
  # The cases of a line, for the last call to tell of: what the call or the count that found it kept beside it.
  see --arg d "$DAYS" '. as $v | [.lines[] | select(.status == "waiting")] | to_entries[] | {n: "l\(.key + 1)"} + .value
    | .cases = ((if .type == "fault" then (.key | split(" ")[0]) as $f | first($v.faults[] | select(.fault == $f))
          | "in \(.before.works) of \(.before.of) pieces of work in \(.before.days // $d) days, \(.before.cases) cases, on \(.dates | join(", ")). \(.cause)"
        elif .type == "drop" then {file, ground, other} else .why // .checked end) // null)' >"$W/cand" || return 1
  if [ -s "$W/cand" ]; then
    { printf 'LANGUAGE: %s\n\nANSWERED:\n' "$(language)"; see '.lines[] | select(.heard) | {type, text, answer: .heard} + (if .answer.reply then {words: .answer.reply} else {} end) + (if (.unsaid // "") != "" then {why: .unsaid} else {} end)'
      printf '\nLINES:\n'; jq -c '{n, type, text, do, owed: (.owed == true)} + (if .cases then {cases} else {} end)' "$W/cand"; } >"$W/in"
    ask weekly-sheet.md "$W/in" lines; r=$?; [ "$r" = 0 ] || return "$r"
  else echo '{"lines": []}' >"$W/reply"; fi
  jq -c --slurpfile c "$W/cand" --arg due 'It is due this week, whatever else there is.' "$CLEAN"'
    def cand($n): first($c[] | select(.n == $n)) // null;
    [.lines[] | objects | . as $k | cand(.is) | select(.) | . + {worth: (($k.worth | strings | one | mask | .[:300]) // ""), with: (($k.with | arrays) // []),
        tells: ({happened: $k.happened, proposed: $k.proposed, risk: $k.risk} | map_values((strings | one | mask | .[:600] | select(. != "")) // null) | with_entries(select(.value != null)))} | select(.owed or .worth != "")] as $k
    | (reduce $k[] as $x ([]; if any(.[]; .n == $x.n) then . else . + [$x | if .worth == "" then .worth = $due else . end] end)) as $k
    # Lines kept, but none it was given or none with a reason: no reply to say "nothing" on.
    | if .lines != [] and $k == [] then empty else .
    | ($k + [$c[] | select(.owed) | select(.n as $n | any($k[]; .n == $n) | not) | . + {worth: $due, with: [], tells: {}}]) as $k
    | def free: select(.) | select(.owed != true) | select(.n as $n | any($k[]; .n == $n) | not) | .line;
      [.lines[] | objects | .is] as $kept
    | (reduce ($k[] | select(.owed != true) | .line as $l | .with[] | cand(.) | free | {l: ., to: $l}) as $x ({}; .[$x.l] //= $x.to)) as $into
    | {lines: ($k | map(.line)), worth: ($k | map({(.line): .worth}) | add // {}), tells: ($k | map({(.line): .tells}) | add // {}), into: $into,
       left: ([(if .lines == [] then $c[] | {is: .n} else empty end), (.left | arrays | .[] | objects) | . as $o | select(.is as $n | $kept | index([$n]) | not) | cand(.is) | free | select($into[.] == null) | {(.): (($o.why | strings | one | mask | .[:200]) // "")}] | add // {})}
      end' "$W/reply" >"$W/sheet" || return 3
  [ -s "$W/sheet" ] || return 3
  ids=$(jq -c .lines "$W/sheet"); s="sheet-$(name_of "$ROOT$TAB$(now)$TAB$ids")"
  log "$(jq -c --arg s "$s" '{kind: "report", crew: "weekly-sheet", sheet: $s} + .' "$W/sheet")" || return 1
  say "sheet	$(printf '%s' "$ids" | jq length) lines, $(jq '.into | length' "$W/sheet") said by another, $(jq '.left | length' "$W/sheet") left out"
  [ -z "$DRY" ] || { cmd_sheet; return 0; }
  # The inbox's own file of it: only where it belongs, so its count reads no log (inbox.sh).
  [ "$(cfg .crew.inbox)" = true ] || return 0
  id="$STATE/crew/inbox/.week"; mkdir -p "$id" || return 1
  sheet_gone; [ "$ids" != '[]' ] || return 0
  jq -nc --arg s "$s" --arg r "$ROOT" --arg at "$(iso "$(now)")" --argjson l "$ids" --arg o "$OPENS" '{id: $s, kind: "sheet", opens: $o, root: $r, at: $at, folder: "week",
    title: "the weekly look at how your agents work: \($l | length) proposal\(if ($l | length) == 1 then "" else "s" end) for a yes or a no"}' >"$id/.new.$$" && mv "$id/.new.$$" "$id/$s.json"
}
# sheet_gone: this project's sheet leaves the inbox.
sheet_gone() {
  local f
  for f in "$STATE"/crew/inbox/.week/*.json; do
    [ ! -f "$f" ] || [ "$(jq -r .root "$f")" != "$ROOT" ] || rm -f "$f"
  done
}

cmd_run() {
  local rc=0 r s pass started; started=$(date +%s)
  command -v claude >/dev/null 2>&1 || die 'no claude on PATH'
  pass="$DIR/$(sum "$ROOT").pass"; LOCK="${pass%.pass}.lock"
  lock || { warn "another pass over $ROOT is under way"; return 75; }
  trap 'rm -rf "$W" "$LOCK"' EXIT
  : >"$W/did"; : >"$W/cost"
  gather || { warn 'the transcripts could not be read'; return 1; }
  # The pass itself is a mechanism like any other: four weeks after its first run it is looked at again.
  [ "$(see '.again | any(.name == "The weekly look")')" = true ] \
    || log "$(jq -nc --arg on "$(iso "$(($(now) + 28 * 86400))" | cut -c1-10)" '{kind: "report", crew: "weekly-again", name: "The weekly look", counts: "weekly-run", on: $on}')" || return 1
  [ -z "$(find "$pass" -mtime +1 2>/dev/null)" ] || rm -f "$pass"
  for s in recount faults rules ideas due sheet; do
    # What a stopped pass still has to say goes on the sheet of the one that ends it.
    [ "$s" != sheet ] || [ "$rc" = 0 ] || break
    [ ! -f "$pass" ] || ! grep -x "$s" "$pass" >/dev/null || continue
    "step_$s"; r=$?
    case "$r" in
      0) [ -n "$DRY" ] || echo "$s" >>"$pass" ;;
      75) echo "stopped at the budget line before $s"; rc=75; break ;;
      1) warn "$s: $(tr '\n' ' ' <"$W/err" 2>/dev/null | cut -c1-300)"; rc=1; break ;;
      *) warn "$s: the reply is not the JSON asked for"; rc=1 ;;
    esac
  done
  [ "$rc" != 0 ] || [ -n "$DRY" ] || rm -f "$pass"
  s=$(jq -cs --argjson c "$(cat "$W/count")" --argjson s "$(($(date +%s) - started))" '$c + {cost_usd: (map(.cost) | add // 0 | . * 100 | round / 100), tokens: (map(.tokens) | add // 0), calls: length, seconds: $s}' "$W/cost")
  [ "$rc" != 0 ] || log "$(printf '%s' "$s" | jq -c '{kind: "report", crew: "weekly-run"} + .')" || rc=1
  printf '%s' "$s" | jq -r '"\(.sessions) sessions, \(.of) pieces of work; \(.calls) calls, \(.tokens) tokens, $\(.cost_usd), \(.seconds) s"'
  return "$rc"
}

# ── what the person does with it ─────────────────────────────────────────────

# root_of_line <line id>: its project, from the log; `answer` and `done` are said from anywhere.
root_of() {
  local r; r=$(reg log read --kind report | jq -r --arg i "$1" 'select((.crew == "weekly-line" and .line == $i) or (.crew == "weekly-fault" and .fault == $i)) | .root' | sed -n 1p)
  [ -n "$r" ] || die "no line or fault '$1' (weekly.sh sheet)"
  ROOT=$r
}
status() { see --arg i "$1" '.lines[] | select(.line == $i)'; }

cmd_answer() {
  local l st gone=''
  { [ $# -eq 2 ] || [ $# -eq 3 ]; } && { [ "$2" = yes ] || [ "$2" = no ]; } || die "usage: answer <line> yes|no ['<their words>']"
  root_of "$1"; l=$(status "$1"); [ -n "$l" ] || die "$1 is a fault, not a line"
  [ "$(printf '%s' "$l" | jq -r .into)" = null ] || die "$1 is part of $(printf '%s' "$l" | jq -r .into): answer that one"
  st=$(printf '%s' "$l" | jq -r .status)
  # A second look: a no first and their words after it, or other words, are not the same answer.
  case "$st:$2:${3:+said}:$(printf '%s' "$l" | jq -r .type)" in declined:no:said:again)
    [ "$(reg log read --kind decision | jq -rs --arg i "$1" '[.[] | select(.crew == "weekly-answer" and .line == $i)] | last | .reply // ""')" = "$3" ] || st=open ;;
  esac
  case "$st:$2" in accepted:yes|done:yes|declined:no) echo 'answered so already'; return 0 ;; done:no) die "$1 was carried out already: $(printf '%s' "$l" | jq -r .made.did)" ;; esac
  # A kind of decision has its answer where its record is kept: that is what holds it back after a no.
  if [ "$(printf '%s' "$l" | jq -r .type)" = rung ]; then
    bash "$HERE/crew.sh" authority offer --root "$ROOT" "$2" "$(printf '%s' "$l" | jq -r .rung)" 2>"$W/err" || {
      grep 'is not what is offered now' "$W/err" >/dev/null || die "$1: not answered: $(cat "$W/err")"
      # Another kind took the one place, its record moved, or it was answered there. The word is kept; after a yes
      # it is a new line when it is offered again.
      echo 'not offered now: nothing moves'; gone=1
    }
  fi
  log "$(jq -nc --arg i "$1" --arg a "$2" --arg r "${3:-}" '{kind: "decision", crew: "weekly-answer", line: $i, answer: $a} + (if $r != "" then {reply: $r} else {} end)')" || exit 1
  [ "$(see 'any(.lines[]; .status == "open")')" = true ] || sheet_gone
  [ -z "$gone" ] || [ "$2" = no ] || { log "$(printf '%s' "$l" | jq -c '{kind: "report", crew: "weekly-done", line, rung, did: "nothing: it was not offered then"}')"; return; }
  [ "$2" = yes ] || {
    echo "no: $1 does not come back"
    # A second look: here a no by itself changes nothing, and what should change is in their words.
    [ "$(printf '%s' "$l" | jq -r .type)" != again ] || echo 'It stays as it is until somebody changes it: when their words say what changes, or that it goes, make that a ticket now'
    return 0
  }
  see --arg i "$1" '(.lines[] | select(.line == $i)), (.lines[] | select(.into == $i)) | .do' >"$W/do"
  printf '%s' "$l" | jq -r --slurpfile d "$W/do" '"yes: nothing is changed yet. To do: \($d | join("\nand: "))\nThen: crew.sh weekly done \(.line) '"'<what was changed, where>'"'"'
}

cmd_done() {
  [ $# -eq 2 ] && [ -n "$2" ] || die "usage: done <line> '<what was changed, where>'"
  root_of "$1"
  [ "$(status "$1" | jq -r 'select(.into == null) | .status')" = accepted ] || die "done: the person has not said yes to $1, or it is done"
  log "$(jq -nc --arg i "$1" --arg d "$2" '{kind: "report", crew: "weekly-done", line: $i, did: $d}')"
}

# ON_IT: the lines of the last sheet that are not answered, in its order.
ON_IT='(.sheet.lines // []) as $o | [.lines[] | select(.status == "open" and .into == null)] | sort_by(.line as $l | $o | index([$l]))'
NOTHING='Nothing worth your time this week'
# What the sheet is and what a word on it changes, for one read with nothing else at hand (highness#699).
OPENS='This is the weekly look at how your agents work, with what it proposes: on your yes to a line what it proposes is done, on your no the line does not come back, and what you leave unanswered changes nothing.'
# A line reads alone: what is proposed, what that changes for the person, what happened, what it risks. One from an older sheet, or a part
# the last call left out, is shown with what was kept of it.
cmd_sheet() {
  see --arg none "$NOTHING" --arg opens "$OPENS" '. as $v | ('"$ON_IT"') as $o | if $o != [] then $opens, "", "since \($v.sheet.at[:10]):", ($o[] | "  \(.line)  \(.tells.proposed // "\(.type)  \(.text)")", (.worth // empty | "      \(.)"),
      (.tells.happened // empty | "      What happened: \(.)"), (.tells.risk // empty | "      The risk: \(.)"), (select(.type == "again") | "      Here a yes leaves it as it is; to change it or take it away, say so in your own words."), (.covers[] | "      with it: \(.)"))
    elif $v.sheet != null and $v.sheet.lines == [] then "\($v.sheet.at[:10]): \($none)" else "nothing waits" end' | jq -r .
}

cmd_show() {
  [ $# -eq 1 ] || die 'usage: show <fault or line>'
  root_of "$1"
  local f; f=$(see --arg i "$1" '.faults[] | select(.fault == $i)')
  if [ -z "$f" ]; then status "$1" | jq .; return; fi
  printf '%s\n' "$f" | jq .
  # Its cases while their transcripts are there.
  reg log read | jq -c --argjson f "$f" '(if .kind == "feedback" then "correction" elif .crew == "stale" then "stale" else empty end) as $k
    | select(. as $r | any($f.refs[]?; .kind == $k and .at == $r.at and (.kind != "stale" or .text == $r.text))) | {at, session, text}'
  project "$ROOT"; gather || return 1
  jq -c --argjson f "$f" 'select(.k != "seen") | select({kind: .k, tool, sig} as $k | $f.sigs | index([$k])) | {at, session: .s, work, tool, cmd, sig}' "$W/rows"
}

cmd_readout() {
  see '. as $v | def n($s): map(select(.status == $s)) | length;
    "passes: \(.runs | length)\(if .runs == [] then "" else ", from \(.runs[0].at[:10]) to \(.runs[-1].at[:10]), $\(.runs | map(.cost_usd) | add * 100 | round / 100) and \(.runs | map(.seconds) | add / 60 | round) minutes in all" end)",
    "proposals: \(.lines | length) made, \([.lines[] | select(.status | IN("waiting", "left") | not)] | length) shown, \(.lines | n("left")) left out; yes \(.lines | n("accepted") + n("done")), no \(.lines | n("declined")), no answer \(.lines | n("archived") + n("open")), waiting to be weighed \(.lines | n("waiting"))",
    (.lines | group_by(.type)[] | "  \(.[0].type): \(length), yes \(n("accepted") + n("done"))"),
    "what they changed:", (([.lines[] | select(.status == "done") | "  \(.text): \(.made.did)"] | if . == [] then ["  nothing yet"] else . end)[]),
    "faults filed: \(.faults | length)", (.faults[] | "  \(.fault) \(if .ticket == "" then "(no ticket)" else .ticket end)  \(.before.works) of \(.before.of): \(if .recount then "\(.recount.verdict)\(.recount.after | if . then ", then \(.works) of \(.of)" else "" end)" else "not counted again yet" end)  \(.title)")' | jq -r .
}

cmd_again() {
  printf '%s' "${1:-}" | jq -e 'type == "object" and all(.name, .counts; type == "string" and test("\\S")) and (.uses != null or .on != null)
    and (.uses == null or ((.uses | type) == "number" and .uses > 0)) and (.on == null or (.on | type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")))' >/dev/null 2>&1 \
    || die "again wants {\"name\", \"counts\": the crew mark of the log records it leaves at each use, \"uses\": <number> or \"on\": \"YYYY-MM-DD\"}"
  [ "$(see --arg n "$(printf '%s' "$1" | jq -r .name)" 'any(.again[]; .name == $n)')" != true ] || { echo 'known already'; return 0; }
  log "$(printf '%s' "$1" | jq -c '{kind: "report", crew: "weekly-again"} + {name, counts} + (if .uses then {uses} else {} end) + (if .on then {on} else {} end)')"
}

cmd_stale() {
  [ $# -eq 1 ] && [ -n "$(printf '%s' "$1" | tr -d '[:space:]')" ] || die "usage: stale '<file: what it says, what is so>'"
  log "$(jq -nc --arg t "$1" --arg c "$(pwd -P)" --arg s "${CLAUDE_CODE_SESSION_ID:-}" "$CLEAN"'{kind: "report", crew: "stale", cwd: $c, session: $s, text: ($t | one | mask | .[:600])}')" || return 1
  # The look is off until the person adds it: then nothing reads the line.
  [ "$(see --arg s "$(iso "$(($(now) - DAYS * 86400))")" 'any(.runs[]; .at >= $s)')" = true ] \
    || echo "logged, but no weekly look ran here in the last $DAYS days to read it: name it in your pull request or report as well"
}

cmd_offer() {
  printf '%s' "${1:-}" | jq -e 'type == "object" and (.type | IN("goal", "look")) and all(.key, .text, .do; type == "string" and test("\\S"))' >/dev/null 2>&1 || die 'offer wants {"type": "goal" or "look", "key", "text", "do"}'
  : >"$W/did"; line "$(printf '%s' "$1" | jq -c '{type, key, text, do, owed: true}')"
}

# A sheet with nothing on it is told for two days: it waits for no word.
cmd_section() {
  see '. as $v | ('"$ON_IT"') + [$v.lines[] | select(.status == "accepted" and .into == null)] | .[]
    | {section: "weekly look", group: "you", id: "weekly-\(.line)", goal: "inbox", title: (.tells.proposed // .text),
       next: ((if .status == "open" then "\([.worth, (.tells.happened // empty | "What happened: \(.)"), (.tells.risk // empty | "The risk: \(.)")] | map(select(. != null and . != "")) | map(. + " ") | join(""))Yes or no (crew.sh weekly answer \(.line) yes|no): " else "Accepted, not done yet: " end) + .do + (.covers | map("\nWith it: \(.)") | join(""))), since: .at}'
  see --arg none "$NOTHING" --arg t "$(iso "$(($(now) - 2 * 86400))")" '.sheet | select(. != null and .lines == [] and .at > $t) | {section: "weekly look", group: "done", id: "weekly-none", goal: "inbox", title: $none, next: "", since: .at}'
}

hi_state_format || exit 2
cmd=${1:-}; [ $# -eq 0 ] || shift
W=$(mktemp -d "${TMPDIR:-/tmp}/hi-weekly.XXXXXX") || die 'no temp dir'
trap 'rm -rf "$W"' EXIT; trap 'exit 143' TERM; trap 'exit 130' INT; trap 'exit 129' HUP
DRY='' MODEL=opus REPO='' PUBLIC='' BOARD='' ROOT='' LOCK='' at=''
: >"$W/dry"; : >"$W/labels"; : >"$W/read"; : >"$W/err"
here() { ROOT=$(. "$HERE/threads-read.sh"; th_project "${1:-$PWD}"); [ -n "$ROOT" ] || die "no such directory: ${1:-}"; }
case "$cmd" in
  run)
    while [ $# -gt 0 ]; do
      case "$1" in
        --dry-run) DRY=1; shift; continue ;;
        --public) PUBLIC=1; shift; continue ;;
        --model|--repo|--label|--project|--read) [ -n "${2:-}" ] || die "$1 wants a value" ;;
        -*) die "unknown option $1" ;;
        *) [ -z "$at" ] || die 'one directory a pass'; at=$1; shift; continue ;;
      esac
      case "$1" in
        --model) MODEL=$2 ;;
        --repo) REPO=$(printf '%s' "$2" | tr 'A-Z' 'a-z') ;;
        --label) printf '%s\n' "$2" >>"$W/labels" ;;
        --project) BOARD=$2 ;;
        --read) (cd "$2" 2>/dev/null && pwd -P) >>"$W/read" || die "--read: no such directory: $2" ;;
      esac
      shift 2
    done
    here "$at"; project "$ROOT"
    MARKER=$(cd "$ROOT" && bash "$HERE/config.sh" get '.crew.marker' 2>/dev/null) || MARKER='(agent)'
    cmd_run ;;
  traces) here "${1:-}"; project "$ROOT"; gather || die 'the transcripts could not be read'
    jq -r '[(.works | length), .cases, .kind, .tool, .sig] | @tsv' "$W/shapes" ;;
  sheet) here "${1:-}"; cmd_sheet ;;
  section) here "${1:-}"; cmd_section ;;
  readout) here "${1:-}"; cmd_readout ;;
  again) here; cmd_again "$@" ;;
  stale) here; cmd_stale "$@" ;;
  offer) here; cmd_offer "$@" ;;
  answer) cmd_answer "$@" ;;
  done) cmd_done "$@" ;;
  show) cmd_show "$@" ;;
  *) die 'usage: weekly.sh run [options] [<dir>] | traces | sheet | answer | done | show | readout | again | stale | offer | section' ;;
esac
