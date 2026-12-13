#!/usr/bin/env bash
# job.sh — one run of a recurring job, reported to the register's log (reference/job.md).
#
#   job.sh run <id> -- <command> [args…]
#
# Runs the command as if job.sh were not there: its stdin, stdout and stderr are the job's own, and
# job.sh exits with the command's exit status, exactly (a job queue's "try again" code and systemd's
# OnFailure keep working). When the command ends, one `report` about entry <id> goes to the log
# through register.sh: the exit status as its result, confirmed by `exit`, the start time and the
# duration, and on a failure the last lines of its output. Bookkeeping never breaks a job: a report
# that cannot be filed, or an <id> with no entry in the register, only warns on stderr.
#
# A TERM, INT or HUP sent to job.sh alone waits for the command to end and is noted in the report;
# one sent to the whole group (systemd's stop, ^C) ends the command too, and its exit is reported.
# A KILL leaves no report: the missed due is how that shows.
#
# Exit: the command's status; 2 for bad usage, before anything runs.
# HI_REGISTER_SH: the register.sh to report through (default: the one beside this script).
set -u
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REGISTER_SH="${HI_REGISTER_SH:-$HERE/register.sh}"
TAIL_LINES=20
TAIL_BYTES=4000

die() { printf 'job: %s\n' "$*" >&2; exit 2; }
warn() { printf 'job: %s\n' "$*" >&2; }
utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# tail_of <file>: its last lines, capped in bytes; nothing when the file is absent or empty.
tail_of() { [ -s "$1" ] || return 0; tail -n "$TAIL_LINES" "$1" | tail -c "$TAIL_BYTES"; }

# report <id> <rc> <started_at> <duration> <signal> <capture dir or empty>
report() {
  local id=$1 rc=$2 started=$3 took=$4 sig=$5 cap=$6 tout='' terr='' rec
  command -v jq >/dev/null 2>&1 || { warn "no jq: run of $id not reported"; return 0; }
  [ -f "$REGISTER_SH" ] || { warn "no register.sh at $REGISTER_SH: run of $id not reported"; return 0; }
  # Two tails, not one: the two streams are copied by two processes, so one file would hold them
  # in an order that is not the order they were written.
  if [ "$rc" != 0 ] && [ -n "$cap" ]; then
    tout=$(tail_of "$cap/out"); terr=$(tail_of "$cap/err")
  fi
  bash "$REGISTER_SH" get "$id" >/dev/null 2>&1 \
    || warn "no entry '$id' in the register: the report is filed anyway"
  rec=$(jq -cn --arg id "$id" --argjson rc "$rc" --arg started "$started" --argjson took "$took" \
    --arg sig "$sig" --arg tout "$tout" --arg terr "$terr" '
      {kind: "report", entry: $id, did: "ran for \($took)s", result: "exit \($rc)",
       confirmed_by: "exit", exit: $rc, started_at: $started, duration_s: $took}
      + (if $sig == "" then {} else {signal: $sig} end)
      + (if $terr == "" then {} else {stderr_tail: $terr} end)
      + (if $tout == "" then {} else {stdout_tail: $tout} end)') \
    || { warn "could not build the report of $id"; return 0; }
  # Through stdin: a failure tail must never meet the argv limit.
  printf '%s' "$rec" | bash "$REGISTER_SH" log append - >/dev/null \
    || warn "the report of $id could not be filed"
  return 0
}

cmd_run() {
  [ $# -ge 3 ] && [ "$2" = -- ] || die 'usage: job.sh run <id> -- <command> [args…]'
  local id=$1 cap='' started t0 rc sig=''
  shift 2
  case "$id" in
    ''|*[!A-Za-z0-9._-]*|.*|person) die "bad id: '$id'" ;;
  esac
  cap=$(mktemp -d "${TMPDIR:-/tmp}/hi-job.XXXXXX" 2>/dev/null) || cap=''
  started=$(utc); t0=$(date -u +%s)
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
  report "$id" "$rc" "$started" "$(( $(date -u +%s) - t0 ))" "$sig" "$cap"
  [ -z "$cap" ] || rm -rf "$cap"
  exit "$rc"
}

cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in
  run) cmd_run "$@" ;;
  *) die 'usage: job.sh run <id> -- <command> [args…]' ;;
esac
