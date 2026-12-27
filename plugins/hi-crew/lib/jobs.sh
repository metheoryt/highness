#!/usr/bin/env bash
# jobs.sh — one queue for the recurring background jobs (a nightly memory pass, a weekly digest):
# each runs once its interval has passed and the budget line allows it (highness#37, stage 2 of
# the budget gate in lib/budget.sh).
#
#   jobs.sh tick [--dry-run]      one pass: first a look at every job (jobs-look.sh: is its result there, who
#                                 repairs it, is it still needed), then pick the first due job that fits and
#                                 start it, detached; one line per job says why it runs or waits. The watch runs it
#                                 (crew.sh watch); a box without the watch runs it from one timer.
#                                 Beside the queue it starts `wt.sh sweep --timer`, when the person's
#                                 own file sets `workspaces.auto_remove` (see wt-sweep.sh), and
#                                 `wt.sh begun --timer`, when it sets `begun.enabled` (wt-begun.sh)
#   jobs.sh list                  TSV: name, state (overdue: it failed, or its period passed with no result), last
#                                 result (epoch or -), due at (epoch), size, what says it is done (check or
#                                 exit), the last run's 7-day spend (points or -)
#   jobs.sh add <name> <json>     declare or replace a job in the person's own file
#   jobs.sh remove <name>         drop it: out of the file and the register (its runs stay)
#   jobs.sh check <name>          is its result there, by its check: exit 0 when it is; changes nothing
#   jobs.sh failure <name>        what it runs, what went wrong and the end of its output, for whoever repairs it
#   jobs.sh answer <name> keep|narrow|drop '<their words>'   the person's answer to "is it still needed?"
#   jobs.sh sweeps                the jobs that sweep loose ends (sweep.sh), TSV: name, directory
#   jobs.sh section               the pulse's lines, where crew.inbox is off
#   jobs.sh runs                  every run, TSV (see RUNS below)
#
# This is anacron's model: a "weekly" job runs once 7 days passed since its last done run, not at a
# fixed time. A job is an entry of `crew.jobs` in the person's file, read with `config.sh get
# --user` only: an entry runs a command, so a cloned repo's file or an overlay never adds one.
#
#   "crew": {"jobs": {"weekly-digest": {
#       "run": "bash ~/jobs/digest.sh",      run with bash -c, in `dir` when set; without it a `check` is required
#       "every": "weekly",                    hourly | daily | weekly | <N>m | <N>h | <N>d (default daily)
#       "size": "short",                      short | long (default short)
#       "when": "1-6",                        preferred local hours, inclusive, "22-2" wraps, "1-3,5";
#                                             "off" = crew.queue.off_hours in their file (default "1-6");
#                                             default: "off" for a long job, any hour for a short one
#       "config_dir": "~/.claude",            the account it spends (default: crew.sh account)
#       "retry": "1h"                         after a failed run, wait this long (default 1h); a job with a
#                                             `repair` waits for its next time, or for the repair
#       "check", "repair", "rerun", "needed", "stop", "title": jobs-look.sh
#   }}}
#
# A tick: (1) a job is due when `every` has passed since its last result (or it never ran);
# (2) it is in its window when the hour matches `when`, or it has none, or it is overdue by a full
# interval more; (3) the due ones are ordered by how many of their periods they are late; (4) the first that
# fits the budget starts, and nothing else does while one runs (one job at a time per box). Fits:
#   - both windows under the line (`hold.sh mark` on the job's account: budget.sh check, and the
#     flag that stops a running job at the line is written). That line already lets a short job
#     use the leftover of a 5-hour window just before its reset, and only while the 7-day window is
#     under its own line: the weekly reserve gates the fill.
#   - a long job also needs a fresh 5-hour window: none running, or at least
#     crew.queue.long_window_left_min (default 240) minutes of it left, so a long run started near a
#     reset does not spill into the window the person is about to use. Being overdue does not lift
#     this.
#
# The job's contract. It runs with CLAUDE_CONFIG_DIR set to the account the tick measured (unset
# when that is Claude Code's default ~/.claude: set to it, Claude would read ~/.claude/.claude.json
# instead of ~/.claude.json, a second global config), and
# HI_HOLD_HOOK holding the PreToolUse hook line its `claude` takes in --settings (`hold.sh hook
# --worker`), so the budget line stops it mid-run too. Exit 0 = done, once its check says so (the interval restarts);
# 75 = not done, try again at the next tick (a lock elsewhere, a stop at the line, its own gate);
# anything else = failed, retried after `retry`.
#
# The register: each job is a recurring-job entry in the register, its name the entry's id, added
# when absent with a due from `every`; each finished run files one report about it through
# job.sh (its result by the check, or its exit; start, duration, its log's tail on failure; 75 as
# skipped). No register: none, and the queue runs as before (hi-crew/reference/job.md).
#
# RUNS: $STATE/jobs/runs.tsv, one line per finished run: name, start, end (epoch), exit code, then
# the 5-hour and 7-day used % before and after. A window that reset during the run reads "-" for
# after. The deltas include the person's own use at the time, so they are an upper bound.
#
# State: ${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/jobs: <name>.json (last
# result, last failure, running pid, what jobs-look.sh keeps), <name>.log (the job's output), jobs.log
# (each start and end), asks/ (what waits for the person), awake (the last tick, and since when they came).
# Fixtures: HI_NOW (epoch), HI_ACCOUNT (the default account), HI_JOBS_FOREGROUND=1 (run the job inline, for
# tests), HI_JOBS_SETSID=0 (start it the way a box without setsid does), HI_JOBS_LIMIT and HI_TRACKER_SH
# (jobs-look.sh), and budget.sh's. bash 3.2, BSD tools.
set -u
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
J="$STATE/jobs"
TEMPFAIL=75

die() { printf 'jobs: %s\n' "$*" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || die 'jq is required'

now() { printf '%s' "${HI_NOW:-$(date +%s)}"; }
log() { mkdir -p "$J" 2>/dev/null && printf '%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >>"$J/jobs.log" 2>/dev/null; :; }
user_file() { printf '%s\n' "${HIGHNESS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/highness/config.json}"; }
cfg() { bash "$CONFIG" get --user "$1" 2>/dev/null; }
jobs_json() { bash "$CONFIG" get --user '.crew.jobs' 2>/dev/null | jq -c 'if type == "object" then . else {} end' 2>/dev/null || echo '{}'; }
tilde() { case "$1" in ("~") printf '%s' "$HOME" ;; ("~/"*) printf '%s' "$HOME${1#\~}" ;; (*) printf '%s' "$1" ;; esac; }
# Local hour of an epoch, 0-23, through jq (no GNU date -d / BSD date -r split).
hour_of() { jq -n --argjson t "$1" '$t | strflocaltime("%H") | tonumber'; }

# seconds <spec> <default seconds>
seconds() {
  case "$1" in
    hourly) echo 3600 ;; daily) echo 86400 ;; weekly) echo 604800 ;;
    *[0-9]m) n=${1%m}; case "$n" in ''|*[!0-9]*) echo "$2" ;; *) echo $((n * 60)) ;; esac ;;
    *[0-9]h) n=${1%h}; case "$n" in ''|*[!0-9]*) echo "$2" ;; *) echo $((n * 3600)) ;; esac ;;
    *[0-9]d) n=${1%d}; case "$n" in ''|*[!0-9]*) echo "$2" ;; *) echo $((n * 86400)) ;; esac ;;
    *) echo "$2" ;;
  esac
}

# in_hours <hour> <spec: "1-6", "22-2", "1-3,5">; exit 0 when the hour is in it.
in_hours() {
  printf '%s\n' "$2" | tr ',' '\n' | awk -v h="$1" '
    { gsub(/ /, "") } $0 == "" { next }
    /^[0-9]+-[0-9]+$/ { split($0, r, "-"); lo = r[1] + 0; hi = r[2] + 0
      if ((lo <= hi && h >= lo && h <= hi) || (lo > hi && (h >= lo || h <= hi))) { f = 1 } next }
    /^[0-9]+$/ { if ($0 + 0 == h) f = 1 }
    END { exit !f }'
}

# The off-hours: the person's own, else 1-6.
off_hours() { local o; o=$(cfg '.crew.queue.off_hours'); printf '%s\n' "${o:-1-6}"; }

# ── the register ─────────────────────────────────────────────────────────────

# Each job is a recurring-job entry in the register, its name the entry's id, and each finished run
# files one report about it through job.sh (hi-crew/reference/job.md). job.sh: HI_JOB_SH, else
# beside HI_REGISTER_SH, else the one beside this script. None found: the queue runs as before.
job_sh() {
  local r
  for r in "${HI_JOB_SH:-}" "${HI_REGISTER_SH:+$(dirname "${HI_REGISTER_SH:-.}")/job.sh}" "$HERE/job.sh"; do
    [ -n "$r" ] && [ -f "$r" ] && { printf '%s\n' "$r"; return 0; }
  done
  return 1
}

# due_of <seconds>: the entry's due for a job's interval — whole weeks, else whole days, else hours
# rounded up (the register's due has no minutes: a job every 10 minutes owes a report an hour).
due_of() {
  if [ $(($1 % 604800)) = 0 ]; then echo "$(($1 / 604800))w"
  elif [ $(($1 % 86400)) = 0 ]; then echo "$(($1 / 86400))d"
  else echo "$(( ($1 + 3599) / 3600 ))h"; fi
}

# report_run <name> <start> <end> <rc> (after load): one report about the job's entry, adding the
# entry when the register has none. Its exit status is the result; 75 is filed as skipped. job.sh's
# warnings go to the job's log; nothing here changes the run's outcome.
report_run() {
  local js started skipped=''
  js=$(job_sh) && load "$1" || return 0
  started=$(jq -rn --argjson t "$2" '$t | todate' 2>/dev/null) || started=''
  [ "$4" != "$TEMPFAIL" ] || skipped='not done: tries again at the next tick'
  bash "$js" report "$1" --exit "$4" --started "$started" --duration $(($3 - $2)) \
    --log "$J/$1.log" --due "$(due_of "$JEVERY")" --skipped "$skipped" >/dev/null 2>>"$J/$1.log"
  return 0
}

# report_as <name> <start> <end> <job.sh options…>: a report whose result is no exit status; no run, no start.
report_as() {
  local js n=$1 a=$2 b=$3; shift 3
  js=$(job_sh) || return 0
  [ -z "$a" ] || set -- "$@" --started "$(jq -rn --argjson t "$a" '$t | todate')" --duration "$((b - a))"
  bash "$js" report "$n" --due "$(due_of "$JEVERY")" "$@" >/dev/null 2>>"$J/$n.log"
  return 0
}
# report_result <name> [<start> <end>]: its check found the result, of RES. report_none <name> <why> [<start> <end>]
report_result() { report_as "$1" "${2:-}" "${3:-}" --result-at "$(jq -rn --argjson t "$RES" '$t | todate')"; }
report_none() { report_as "$1" "${3:-}" "${4:-}" --no-result "$2" --log "$J/$1.log"; }

# ── state ────────────────────────────────────────────────────────────────────

st() { jq -r "$2 // empty" "$J/$1.json" 2>/dev/null; }
st_set() { # <name> <jq update>
  local f="$J/$1.json" tmp
  mkdir -p "$J"; [ -f "$f" ] || echo '{}' >"$f"
  tmp="$f.tmp.$$"
  jq -c "$2" "$f" >"$tmp" 2>/dev/null && mv "$tmp" "$f" || rm -f "$tmp"
}
# running <name>: its recorded pid is alive.
# A pid started longer ago than crew.queue.max_run_hours (default 6) is taken as gone: after a
# reboot or a kill the number can belong to another process, and the queue would wait on it forever.
running() {
  local p s m
  p=$(st "$1" .pid); [ -n "$p" ] || return 1
  s=$(st "$1" .started); case "$s" in ''|*[!0-9]*) s=0 ;; esac
  # Its process writes its own id as it begins (cmd_exec).
  if [ "$p" = starting ]; then [ $(( $(now) - s )) -lt 600 ]; return; fi
  kill -0 "$p" 2>/dev/null || return 1
  m=$(cfg '.crew.queue.max_run_hours'); case "$m" in ''|*[!0-9]*) m=6 ;; esac
  [ $(( $(now) - s )) -lt $((m * 3600)) ]
}

# load <name>: the job as JSON into JOB, its fields into JEVERY (seconds) JSIZE JWHEN JACCT JRETRY (seconds) JRUN
# JDIR JCHECK JSTOP; exit 1 when no such job. One jq per field: an empty field must not shift the others.
load() {
  local j
  j=$(jobs_json | jq -c --arg n "$1" '.[$n] // empty | select(type == "object")')
  [ -n "$j" ] || return 1
  JOB=$j
  JCHECK=$(printf '%s' "$j" | jq -r '.check // "" | strings')
  JSTOP=$(printf '%s' "$j" | jq -r '.stop // "" | strings')
  JEVERY=$(seconds "$(printf '%s' "$j" | jq -r '.every // "daily"')" 86400)
  JSIZE=$(printf '%s' "$j" | jq -r 'if .size == "long" then "long" else "short" end')
  JWHEN=$(printf '%s' "$j" | jq -r '.when // "" | tostring')
  JACCT=$(printf '%s' "$j" | jq -r '.config_dir // ""')
  JRETRY=$(seconds "$(printf '%s' "$j" | jq -r '.retry // "1h"')" 3600)
  # With an agent on the repair, trying the same again each hour only spends.
  [ "$(printf '%s' "$j" | jq '(.repair | type) == "object"')" != true ] || [ "$JRETRY" -ge "$JEVERY" ] || JRETRY=$JEVERY
  JRUN=$(printf '%s' "$j" | jq -r '.run // "" | tostring')
  JDIR=$(printf '%s' "$j" | jq -r '.dir // ""')
}

# due_at <name> (after load): when it is due, epoch; 0 = never ran. A run that ended well with no result, or with one
# not known yet, is not run again before its time.
due_at() {
  local last fail due
  last=$(jq -r '[.last_ok, .ran_at, .pending] | max // empty' "$J/$1.json" 2>/dev/null); fail=$(st "$1" .failed_at)
  if [ -n "$last" ]; then due=$((last + JEVERY)); else due=0; fi
  if [ -n "$fail" ] && [ $((fail + JRETRY)) -gt "$due" ]; then due=$((fail + JRETRY)); fi
  printf '%s\n' "$due"
}

account() { local d=$1; [ -n "$d" ] || d=${HI_ACCOUNT:-$(bash "$HERE/crew.sh" account 2>/dev/null)}; tilde "${d%/}"; }

# used % per window for runs.tsv: "5h<TAB>reset5<TAB>7d<TAB>reset7", "-" for each unknown.
usage() {
  bash "$HERE/budget.sh" show "$1" 2>/dev/null | awk -F'\t' '
    $1 == "five_hour" { u5 = $2; r5 = $4 } $1 == "seven_day" { u7 = $2; r7 = $4 }
    END { printf "%s\t%s\t%s\t%s\n", (u5 == "" ? "-" : u5), (r5 == "" ? "-" : r5), (u7 == "" ? "-" : u7), (r7 == "" ? "-" : r7) }'
}

# ── the run (the detached part) ──────────────────────────────────────────────

cmd_exec() { # <name> <config dir>
  local name=$1 d=$2 rc start end b a b5 r5 b7 r7 a5 ar5 a7 ar7 T m
  T=$(printf '\t')
  load "$name" || return 2
  start=$(now); st_set "$name" ".started = $start | .pid = $$ | del(.wait)"; b=$(usage "$d")
  IFS=$T read -r b5 r5 b7 r7 <<EOF
$b
EOF
  log "start	$name	$d"
  rc=0
  (
    [ -z "$JDIR" ] || cd "$(tilde "$JDIR")" || exit 2
    if [ "${d%/}" = "$HOME/.claude" ]; then unset CLAUDE_CONFIG_DIR; else export CLAUDE_CONFIG_DIR="$d"; fi
    HI_HOLD_HOOK="bash $(printf '%q' "$HERE/hold.sh") hook --worker" HI_JOB="$name" \
      exec bash -c "$JRUN" </dev/null
  ) >>"$J/$name.log" 2>&1 || rc=$?
  # The hold markers the hook left for this job (via "job"): the job has read them by now.
  for m in "$STATE/held"/*.json; do
    [ -f "$m" ] || continue
    [ "$(jq -r 'select(.via == "job") | .key' "$m" 2>/dev/null)" = "$name" ] && rm -f "$m"
  done
  end=$(now); a=$(usage "$d")
  IFS=$T read -r a5 ar5 a7 ar7 <<EOF
$a
EOF
  # A window that reset during the run says nothing about the run: its after reads "-".
  [ "$ar5" = "$r5" ] || a5=-; [ "$ar7" = "$r7" ] || a7=-
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$start" "$end" "$rc" "$b5" "$a5" "$b7" "$a7" >>"$J/runs.tsv"
  # Dropped while it ran: no report, or its entry would come back.
  if ! load "$name"; then rm -f "$J/$name.json"
  elif [ "$rc" = "$TEMPFAIL" ]; then report_run "$name" "$start" "$end" "$rc"; st_set "$name" ".last_try = $end"
  else ran "$name" "$start" "$end" "$rc"; fi
  [ ! -f "$J/$name.json" ] || st_set "$name" 'del(.pid)'
  log "end	$name	rc=$rc"
  return 0
}

# detach <script> <args...>: in its own session where setsid exists: the watch runs inside a precheck
# with a timeout, and a long job outlives it. $! is its pid.
detach() {
  if [ "${HI_JOBS_SETSID:-1}" != 0 ] && command -v setsid >/dev/null 2>&1; then
    setsid nohup bash "$@" </dev/null >/dev/null 2>&1 &
  else
    # No setsid (macOS): job control puts the job in a process group of its own.
    set -m 2>/dev/null
    nohup bash "$@" </dev/null >/dev/null 2>&1 &
    set +m 2>/dev/null
  fi
}

start() { # <name> <config dir>
  mkdir -p "$J"
  if [ "${HI_JOBS_FOREGROUND:-}" = 1 ]; then cmd_exec "$1" "$2"; return; fi
  st_set "$1" ".started = $(now) | .pid = \"starting\""
  detach "$HERE/jobs.sh" exec "$1" "$2"
}

# The workspaces whose work has landed go (wt-sweep.sh, highness#607), only when the person's own file
# says so. No job of the queue: it spends no model budget, so neither the line nor a running job holds it.
sweep_workspaces() {
  [ "$(bash "$HERE/config.sh" get --user .workspaces.auto_remove 2>/dev/null)" = true ] || return 0
  if [ "${HI_JOBS_FOREGROUND:-}" = 1 ]; then (cd / && bash "$HERE/wt.sh" sweep --timer </dev/null >/dev/null 2>&1); return 0; fi
  # From outside any workspace, so that this pass is never the process that keeps one.
  local d=$PWD
  cd / && detach "$HERE/wt.sh" sweep --timer
  cd "$d" 2>/dev/null || :
}

# Begun work left lying gets an entry of the register (wt-begun.sh, highness#595), only when the person's own
# file says so. No job of the queue either: it asks no model.
find_begun() {
  [ "$(bash "$HERE/config.sh" get --user .begun.enabled 2>/dev/null)" = true ] || return 0
  if [ "${HI_JOBS_FOREGROUND:-}" = 1 ]; then bash "$HERE/wt.sh" begun --timer </dev/null >/dev/null 2>&1; return 0; fi
  detach "$HERE/wt.sh" begun --timer
}

# ── the tick ─────────────────────────────────────────────────────────────────

names() { jobs_json | jq -r '. as $j | keys[] | select(($j[.] | type) == "object" and test("^[A-Za-z0-9_.-]+$"))'; }

# waits <name> <why>: kept for the person, should it wait too long; nothing to say of one that is not due.
waits() { [ -n "$dry" ] || [ "$(st "$1" .wait)" = "$2" ] || st_set "$1" "$(jq -nr --arg w "$2" '".wait = \($w | tojson)"')"; }


# budget_ok <config dir>: hold.sh mark, once per account per tick (budget.sh check, and the flag
# that stops a running job at the line).
CHECKED=''
budget_ok() {
  case "$CHECKED" in *"|$1=go|"*) return 0 ;; *"|$1=hold|"*) return 1 ;; esac
  if bash "$HERE/hold.sh" mark "$1" >/dev/null 2>&1; then CHECKED="$CHECKED|$1=go|"; return 0; fi
  CHECKED="$CHECKED|$1=hold|"; return 1
}

# Minutes left in the 5-hour window, or "fresh" when none runs; empty when unknown.
window_left() { # <config dir> <now>
  bash "$HERE/budget.sh" show "$1" 2>/dev/null | awk -F'\t' -v now="$2" '$1 == "five_hour" {
    if ($4 == "-" || $4 <= now) print "fresh"; else print int(($4 - now) / 60) }'
}

cmd_tick() {
  local dry='' e n h d due late when rows lwl left T lock="$J/tick.lock" part
  T=$(printf '\t')
  [ "${1:-}" = --dry-run ] && dry=1
  [ -n "$dry" ] || { sweep_workspaces; find_begun; }
  # What was asked about a job that left the file by hand is asked no more.
  for e in "$J"/asks/*.json; do
    [ -n "$dry" ] || [ ! -f "$e" ] || load "$(jq -r '.job // ""' "$e" 2>/dev/null)" || rm -f "$e"
  done
  [ -n "$(names)" ] || return 0
  mkdir -p "$J"
  if ! mkdir "$lock" 2>/dev/null; then
    [ -n "$(find "$lock" -maxdepth 0 -mmin +10 2>/dev/null)" ] || return 0
    rm -rf "$lock"; mkdir "$lock" || return 0
  fi
  trap "rmdir '$lock' 2>/dev/null" EXIT
  n=$(now); h=$(hour_of "$n")
  # Before the queue, which stops at a running job: the look is owed to the others all the same.
  if [ -z "$dry" ]; then
    awake_stamp
    for e in $(names); do
      running "$e" || ! load "$e" || look "$e"
      touch "$lock" 2>/dev/null
    done
  fi
  # One job at a time: while one runs, keep its account's flag fresh (the hook stops it at the
  # line) and start nothing.
  for e in $(names); do
    running "$e" || continue
    load "$e" || continue
    d=$(account "$JACCT")
    if budget_ok "$d"; then printf '%s\trunning\ton %s\n' "$e" "$d"; else printf '%s\trunning\ton %s, over the budget line: its hook stops it\n' "$e" "$d"; fi
    return 0
  done
  # The due ones in their hours, as lateness in thousandths of a period<TAB>name; the others say why they wait.
  rows=''
  for e in $(names); do
    load "$e" || continue
    if [ -z "$JRUN" ]; then
      if [ -n "$JCHECK" ]; then printf '%s\twatch\ta system timer runs it\n' "$e"; else printf '%s\tskip\tno run command and no check\n' "$e"; fi; continue
    fi
    due=$(due_at "$e")
    [ "$n" -ge "$due" ] || { printf '%s\twait\tnot due for %s min\n' "$e" $(( (due - n + 59) / 60 )); continue; }
    if held "$e"; then printf '%s\twait\tdue, held until its repair is done\n' "$e"; waits "$e" 'no second run until the repair is done'; continue; fi
    late=$((n - due)); [ "$due" -gt 0 ] || late=$((n - $(num "$(st "$e" .since)")))  # never ran: overdue from when it was first seen
    [ "$due" -gt 0 ] || [ -n "$(st "$e" .since)" ] || late=0
    when=$JWHEN; [ -n "$when" ] || { [ "$JSIZE" = long ] && when=off; }
    [ "$when" = off ] && when=$(off_hours)
    if [ -n "$when" ] && ! in_hours "$h" "$when" && [ "$late" -lt "$JEVERY" ]; then
      printf '%s\twait\tdue, outside its hours (%s)\n' "$e" "$when"; waits "$e" 'the machine was not on in its hours'; continue
    fi
    part=$((late * 1000 / JEVERY))
    rows="$rows$part$T$e
"
  done
  rows=$(printf '%s' "$rows" | sort -t "$T" -k1,1nr)
  lwl=$(cfg '.crew.queue.long_window_left_min'); case "$lwl" in ''|*[!0-9]*) lwl=240 ;; esac
  while IFS=$T read -r part e; do
    [ -n "$e" ] || continue
    load "$e" || continue
    d=$(account "$JACCT")
    budget_ok "$d" || { printf '%s\twait\tdue, over the budget line on %s\n' "$e" "$d"; waits "$e" 'the limits of the plan hold it back'; continue; }
    if [ "$JSIZE" = long ]; then
      left=$(window_left "$d" "$n")
      if [ "$left" != fresh ] && { [ -z "$left" ] || [ "$left" -lt "$lwl" ]; }; then
        printf '%s\twait\tlong: the 5-hour window has %s min left, a start needs %s\n' "$e" "${left:-?}" "$lwl"; waits "$e" 'too little is left of the 5-hour window of the plan for a long run'; continue
      fi
    fi
    if [ -n "$dry" ]; then printf '%s\twould start\ton %s\n' "$e" "$d"; return 0; fi
    # The checks above can take minutes, and another tick may have taken this one's lock meanwhile.
    ! running "$e" || return 0
    start "$e" "$d"
    printf '%s\tstarted\ton %s\n' "$e" "$d"
    return 0
  done <<EOF
$rows
EOF
  return 0
}

# ── the list and the person's file ───────────────────────────────────────────

cmd_list() {
  local e last fail due state sp
  for e in $(names); do
    load "$e" || continue
    last=$(st "$e" .last_ok); fail=$(st "$e" .failed_at); due=$(due_at "$e")
    state=waiting; [ -z "$JRUN" ] || [ "$(now)" -lt "$due" ] || state=due
    [ -z "$fail" ] || state="$state, failed"
    # Its period passed with no result, whatever its runs said of themselves.
    [ -z "$(st "$e" .miss.at)" ] && [ "$(now)" -lt $(($(base "$e") + JEVERY)) ] || [ -z "$(st "$e" .since)" ] || state="overdue${fail:+, failed}"
    running "$e" && state=running
    sp=$(awk -F'\t' -v n="$e" '$1 == n && $7 != "-" && $8 != "-" { s = $8 - $7 } END { if (s == "") print "-"; else printf "%g\n", s }' "$J/runs.tsv" 2>/dev/null)
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$e" "$state" "${last:--}" "$due" "$JSIZE" "$([ -n "$JCHECK" ] && echo check || echo exit)" "${sp:--}"
  done
}

cmd_add() { # <name> <json>
  local u tmp bad had
  [ $# -eq 2 ] || die 'usage: jobs.sh add <name> <json>'
  case "$1" in ''|*[!A-Za-z0-9_.-]*) die "a job name is letters, digits, . _ -: $1" ;; esac
  bad=$(printf '%s' "$2" | jq -r 'def text: type == "string" and test("\\S");
    if type != "object" then "a job is a JSON object" else
      [ (if (.run | text) or (.check | text) then empty else "a \"run\" command, or a \"check\" for what a system timer runs" end),
        (if has("check") and (.check | text | not) then "\"check\": a command" else empty end),
        (if has("repair") and ((.repair | type) != "object" or (.repair.repo // "o/r" | tostring | test("^[^/\\s]+/[^/\\s]+$") | not) or (.repair.labels // [] | type) != "array")
          then "\"repair\": {\"repo\": \"owner/name\", \"labels\": [...], \"board\": \"...\"}" else empty end),
        (if .rerun == false and (.repair | type) != "object" then "\"repair\": with \"rerun\": false only a repair lets it run again" else empty end),
        (if has("needed") | not then empty
         elif (.needed | type) != "object" or (.needed.floor != null and ((.needed.floor | type) != "number" or (.needed.count | text | not)))
           or (.needed.on != null and (.needed.on | tostring | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$") | not)) then "\"needed\": {\"count\": \"<command>\", \"floor\": <number>, \"on\": \"<YYYY-MM-DD>\", \"every\": \"30d\"}"
         elif (.run | text | not) and (.stop | text | not) then "\"stop\": a command that ends it, since a system timer runs it" else empty end) ]
      | if . == [] then "" else "it lacks " + join("; ") end end' 2>/dev/null) || bad='a job is a JSON object'
  [ -z "$bad" ] || die "$bad"
  had=$(jobs_json | jq -r --arg n "$1" '.[$n] | type')
  u=$(user_file); mkdir -p "$(dirname "$u")"; [ -s "$u" ] || echo '{}' >"$u"
  tmp="$u.tmp.$$"
  jq --arg n "$1" --argjson j "$2" '.crew.jobs[$n] = $j' "$u" >"$tmp" && mv "$tmp" "$u" || { rm -f "$tmp"; die "could not write $u"; }
  # One that comes back starts anew: what an earlier job of its name left says nothing about it.
  [ "$had" = object ] || rm -f "$J/$1.json"
  echo "added: $1"
  printf '%s' "$2" | jq -e 'has("check")' >/dev/null || echo "jobs: $1 has no \"check\": its exit status alone will say that it is done (reference/job.md)" >&2
}

# cmd_remove <name> [<the person's words>]: out of the file first, so nothing starts it, then out of the register, or it
# would be missed for ever.
cmd_remove() {
  local u tmp f url
  [ $# -ge 1 ] || die 'usage: jobs.sh remove <name>'
  u=$(user_file); [ -f "$u" ] || return 0
  # Whoever repairs it hears that there is nothing left to repair, once the job is out.
  url=$(st "$1" .miss.ticket); load "$1" || url=''; [ -z "$(st "$1" .miss.closed)" ] || url=''
  tmp="$u.tmp.$$"
  jq --arg n "$1" 'if .crew.jobs then .crew.jobs |= del(.[$n]) else . end' "$u" >"$tmp" && mv "$tmp" "$u" || { rm -f "$tmp"; die "could not write $u"; }
  for f in late needed; do rm -f "$J/asks/$(ask_id "$1" "$f").json"; done
  if reg get "$1" >/dev/null 2>&1; then
    reg finish "$1" "$(jq -nc --arg r "${2:-}" '{state: "dropped"} + (if $r != "" then {job: "drop", reply: $r} else {} end)')" \
      || echo "jobs: $1 is out of your file, but its entry in the register stays: take it out with register.sh finish" >&2
  fi
  if [ -n "$url" ]; then
    printf '(agent) The job `%s` was stopped for good: there is nothing left to repair, so this can be closed.\n' "$1" \
      | TICKET=$url tracker comment "$(st "$1" .miss.key)" >/dev/null 2>&1 || echo "jobs: its repair ticket could not be told: $url" >&2
  fi
  running "$1" || rm -f "$J/$1.json"
  echo "removed: $1"
}

# The sweeps of loose ends: by the mark highness's offer once put on them, or by what they run.
cmd_sweeps() {
  jobs_json | jq -r 'to_entries[] | select(.value | type == "object" and (.recommended == "sweep" or (.run // "" | tostring | test("(^|[\\s/\"])(highness\"?\\s+sweep|sweep\\.sh\"?)\\s+run(\\s|$)"))))
    | [.key, (.value.dir // "")] | @tsv' | while IFS=$(printf '\t') read -r n d; do
      printf '%s\t%s\n' "$n" "$([ -z "$d" ] || (cd "$(tilde "$d")" 2>/dev/null && pwd -P))"; done
}

. "$HERE/hi-lib.sh"
. "$HERE/jobs-look.sh"

sub=${1:-}; [ $# -gt 0 ] && shift
case "$sub" in
  tick) cmd_tick "$@" ;;
  list) cmd_list ;;
  add) cmd_add "$@" ;;
  remove) cmd_remove "$@" ;;
  check) cmd_check "$@" ;;
  failure) cmd_failure "$@" ;;
  answer) cmd_answer "$@" ;;
  sweeps) cmd_sweeps ;;
  section) cmd_section ;;
  runs) cat "$J/runs.tsv" 2>/dev/null; : ;;
  exec) cmd_exec "$@" ;;
  *) die 'usage: jobs.sh tick [--dry-run] | list | add <name> <json> | remove <name> | check <name> | failure <name> | answer <name> keep|narrow|drop <words> | sweeps | section | runs' ;;
esac
