#!/usr/bin/env bash
# job.sh — a recurring job's runs, reported to the register's log (reference/job.md).
#
#   job.sh report <id> [--exit N] [--did TEXT] [--skipped TEXT] [--started UTC [--duration S]] [--log FILE] [--due P]
#              [--result-at UTC | --no-result TEXT]
#       one report about entry <id>, filed by whoever ran the job and holds its exit status (a job
#       queue, a systemd ExecStopPost=, a watch's exit trap): with --exit, `result: exit N`
#       confirmed by `exit`, and on a non-zero N the last lines of --log FILE; with an empty one
#       (the job never started, or its exit is unknown), a failed run with no exit code; without
#       --exit, an unconfirmed report. --started gives the run's start, and the duration is counted from it to
#       now, or given in seconds with --duration (a runner that keeps its own clock).
#       Where a check of the result's own source decides instead (jobs-look.sh): --result-at, when the result
#       appeared, `confirmed_by` check, and the due runs from that time; --no-result, a failed run in those words,
#       whatever its exit was.
#       --due P adds the entry when the register has none (a recurring-job under the person, due P);
#       an entry that exists is never changed. Exits 0 even when the report cannot be filed (it
#       warns on stderr), so bookkeeping never fails a job; 2 for bad usage only.
#   job.sh run <id> [--due P] -- <command> [args…]
#       for a job no runner reports: runs the command as if job.sh were not there (its stdin,
#       stdout and stderr are the job's own) and exits with its status, exactly; then reports it,
#       with the start, the duration and on a failure each stream's last lines.
#
# `run` and a signal: a TERM, INT or HUP sent to job.sh alone waits for the command to end and is
# noted in the report; one sent to the whole group (systemd's stop, ^C) ends the command too, and
# its exit is reported. A KILL leaves no report: the missed due is how that shows.
#
# HI_REGISTER_SH: the register.sh to report through (default: the one beside this script).
set -u
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REGISTER_SH="${HI_REGISTER_SH:-$HERE/register.sh}"
TAIL_LINES=20
TAIL_BYTES=4000
TOOK=''    # the run's duration in seconds, when --duration gives it
RESULT_AT='' # when a check found the result to have appeared
NOEXIT=''  # the result of a run --exit gives no number for: killed, or never started
USAGE='usage: job.sh report <id> [--exit N] [--did TEXT] [--skipped TEXT] [--started UTC [--duration S]] [--log FILE] [--due P]
              [--result-at UTC | --no-result TEXT]
       job.sh run <id> [--due P] -- <command> [args…]'

die() { printf 'job: %s\n' "$*" >&2; exit 2; }
warn() { printf 'job: %s\n' "$*" >&2; }
utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }

check_id() {
  case "$1" in
    ''|*[!A-Za-z0-9._-]*|.*|person) die "bad id: '$1'" ;;
  esac
}
check_due() { printf '%s' "$1" | grep -E '^[1-9][0-9]*[hdw]$' >/dev/null || die "bad due: '$1' (a period such as 1h, 1d, 1w)"; }

# tail_of <file>: its last lines, capped in bytes; nothing when the file is absent or empty.
tail_of() { [ -n "$1" ] && [ -s "$1" ] || return 0; tail -n "$TAIL_LINES" "$1" | tail -c "$TAIL_BYTES"; }

# file <id> <due> <exit> <did> <skipped> <started> <signal> <stdout tail> <stderr tail>: build the
# report and append it. Every failure warns and returns 0.
file() {
  local id=$1 due=$2 rc=$3 did=$4 skipped=$5 started=$6 sig=$7 tout=$8 terr=$9 took=${TOOK:-} rec
  command -v jq >/dev/null 2>&1 || { warn "no jq: run of $id not reported"; return 0; }
  [ -f "$REGISTER_SH" ] || { warn "no register.sh at $REGISTER_SH: run of $id not reported"; return 0; }
  if ! bash "$REGISTER_SH" get "$id" >/dev/null 2>&1; then
    if [ -n "$due" ]; then
      bash "$REGISTER_SH" add "$id" "{\"kind\":\"recurring-job\",\"parent\":\"person\",\"due\":\"$due\"}" >/dev/null \
        || warn "could not add the entry '$id'"
    else
      warn "no entry '$id' in the register: the report is filed anyway"
    fi
  fi
  if [ -z "$took" ] && [ -n "$started" ]; then
    took=$(jq -rn --arg s "$started" 'try (now - ($s | fromdateiso8601) | floor) catch ""')
    [ -n "$took" ] || warn "--started '$started' is not a UTC time: no duration"
  fi
  rec=$(jq -cn --arg id "$id" --arg rc "$rc" --arg did "$did" --arg sk "$skipped" --arg started "$started" \
    --arg took "$took" --arg sig "$sig" --arg noexit "$NOEXIT" --arg ra "$RESULT_AT" --arg tout "$tout" --arg terr "$terr" '
      def opt($k; $v): if $v == "" then {} else {($k): $v} end;
      {kind: "report", entry: $id}
      + (if $did != "" then {did: $did} elif $noexit != "" and $sig == "" then {did: $noexit} elif $took != "" then {did: "ran for \($took)s"} else {did: "ran"} end)
      + opt("skipped"; $sk)
      + (if $ra != "" then {result: "its result is there", confirmed_by: "check", result_at: $ra} elif $rc != "" then {result: "exit \($rc)", confirmed_by: "exit", exit: ($rc | tonumber)}
         elif $noexit != "" then {result: $noexit, confirmed_by: "exit"} else {} end)
      + opt("started_at"; $started)
      + (if $took == "" then {} else {duration_s: ($took | tonumber)} end)
      + opt("signal"; $sig) + opt("stderr_tail"; $terr) + opt("stdout_tail"; $tout)') \
    || { warn "could not build the report of $id"; return 0; }
  # Through stdin: a failure tail must never meet the argv limit.
  printf '%s' "$rec" | bash "$REGISTER_SH" log append - >/dev/null \
    || warn "the report of $id could not be filed"
  return 0
}

cmd_report() {
  [ $# -ge 1 ] || die "$USAGE"
  local id=$1 rc='' sig='' did='' skipped='' started='' log='' due='' tail=''
  shift
  check_id "$id"
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "$USAGE"
    case "$1" in
      # A number, or the signal that killed it as systemd's $EXIT_STATUS names it (TERM, KILL…);
      # empty, as $EXIT_STATUS is for a unit that never started, is a failed run with no number.
      --exit) rc='' sig='' NOEXIT=''
        case "$2" in
          '') NOEXIT='never started, or its exit is unknown'
            warn "empty exit status: the run of $id is filed as a failed run" ;;
          *[!0-9]*) case "$2" in *[!A-Z0-9]*) die "bad exit status: '$2'" ;; esac
            sig=${2#SIG}; NOEXIT="killed by $sig" ;;
          *) rc=$((10#$2)) ;;
        esac ;;
      --result-at) printf '%s' "$2" | jq -Re 'fromdateiso8601' >/dev/null 2>&1 || die "bad time: '$2'"; RESULT_AT=$2 ;;
      --no-result) [ -n "$2" ] || die "$USAGE"; NOEXIT=$2 ;;
      --did) did=$2 ;;
      --skipped) skipped=$2 ;;
      --started) started=$2 ;;
      --duration) case "$2" in ''|*[!0-9]*) die "bad duration: '$2'" ;; esac; TOOK=$((10#$2)) ;;
      --log) log=$2 ;;
      --due) check_due "$2"; due=$2 ;;
      *) die "$USAGE" ;;
    esac
    shift 2
  done
  # Only a failure carries a tail, and only of a log the caller named.
  if { [ -n "$rc" ] && [ "$rc" != 0 ]; } || [ -n "$NOEXIT" ]; then tail=$(tail_of "$log"); fi
  file "$id" "$due" "$rc" "$did" "$skipped" "$started" "$sig" "$tail" ''
  exit 0
}

cmd_run() {
  [ $# -ge 1 ] || die "$USAGE"
  local id=$1 due='' cap='' started rc sig=''
  shift
  check_id "$id"
  if [ "${1:-}" = --due ]; then [ $# -ge 2 ] || die "$USAGE"; check_due "$2"; due=$2; shift 2; fi
  [ "${1:-}" = -- ] && [ $# -ge 2 ] || die "$USAGE"
  shift
  cap=$(mktemp -d "${TMPDIR:-/tmp}/hi-job.XXXXXX" 2>/dev/null) || cap=''
  started=$(utc)
  # Caught, so job.sh outlives a signal meant for it alone and still reports; the command, in a
  # subshell, gets the default disposition back.
  trap 'sig=TERM' TERM; trap 'sig=INT' INT; trap 'sig=HUP' HUP
  if [ -n "$cap" ]; then
    # stdout and stderr each go where they went, and a copy of each into $cap for the tails. Both
    # tees are pipeline members, so they have flushed when PIPESTATUS is read; the inner subshell
    # exits with the command's own status.
    ( "$@" 2>&1 1>&3 3>&- | tee "$cap/err" 1>&2 3>&-; exit "${PIPESTATUS[0]}" ) 3>&1 | tee "$cap/out"
    rc=${PIPESTATUS[0]}
  else
    warn 'no temp dir: the run is reported without its output'
    "$@"; rc=$?
  fi
  trap - TERM INT HUP
  # Two tails, not one: the two streams are copied by two processes, so one file would hold them
  # in an order that is not the order they were written.
  if [ "$rc" != 0 ] && [ -n "$cap" ]; then
    file "$id" "$due" "$rc" '' '' "$started" "$sig" "$(tail_of "$cap/out")" "$(tail_of "$cap/err")"
  else
    file "$id" "$due" "$rc" '' '' "$started" "$sig" '' ''
  fi
  [ -z "$cap" ] || rm -rf "$cap"
  exit "$rc"
}

cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in
  report) cmd_report "$@" ;;
  run) cmd_run "$@" ;;
  *) die "$USAGE" ;;
esac
