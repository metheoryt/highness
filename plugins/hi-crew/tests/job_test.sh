#!/usr/bin/env bash
# job.sh run: the command runs as itself (output, stdin, exit status), and each run leaves one
# report about its entry in the log.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
J="$HERE/../lib/job.sh"
R="$HERE/../lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state"

command -v jq >/dev/null || { skip 'no jq'; exit 0; }

last() { bash "$R" log read --entry "$1" --kind report | tail -1; }
field() { last "$1" | jq -r "$2"; }

bash "$R" add nightly '{"kind":"recurring-job","parent":"person","due":"1d"}'

echo '--- a run that succeeds'
out=$(bash "$J" run nightly -- sh -c 'echo to-out; echo to-err >&2' 2>"$T/err"); rc=$?
assert_status 'exit 0 passes through' 0 "$rc"
assert_eq 'stdout stays stdout' 'to-out' "$out"
assert_eq 'stderr stays stderr' 'to-err' "$(cat "$T/err")"
assert_eq 'one report about the entry' 1 "$(bash "$R" log read --entry nightly --kind report | wc -l | tr -d ' ')"
assert_eq 'result exit 0, confirmed by exit' 'exit 0 exit 0' "$(field nightly '[.result, .confirmed_by, .exit] | join(" ")')"
assert_eq 'a duration and a start time' 'true true' \
  "$(field nightly '[(.duration_s | type == "number"), (.started_at | test("^[0-9-]{10}T[0-9:]{8}Z$"))] | map(tostring) | join(" ")')"
assert_eq "no tails on success" "null null" "$(field nightly "[.stdout_tail, .stderr_tail] | map(tostring) | join(\" \")")"
assert_contains 'did says it ran' "$(field nightly .did)" 'ran for '
assert_eq 'the report moves the dues' "$(field nightly .at)" "$(bash "$R" state nightly | jq -r .reported_at)"

echo '--- a run that fails'
bash "$J" run nightly -- sh -c 'i=0; while [ $i -lt 30 ]; do i=$((i+1)); echo "line $i"; done; echo boom >&2; exit 3' >/dev/null 2>&1
assert_status 'its exit status passes through' 3 $?
assert_eq 'result exit 3, confirmed by exit' 'exit 3 exit 3' "$(field nightly '[.result, .confirmed_by, .exit] | join(" ")')"
assert_eq 'stderr has its own tail' 'boom' "$(field nightly .stderr_tail)"
tail_=$(field nightly .stdout_tail)
assert_contains 'stdout has its own tail, its last lines' "$tail_" 'line 30'
assert_eq 'the tail is the last 20 lines' 'line 11' "$(printf '%s\n' "$tail_" | head -1)"
assert_eq 'and no more' 20 "$(printf '%s\n' "$tail_" | wc -l | tr -d ' ')"

echo '--- the exit codes a queue and systemd rely on'
bash "$J" run nightly -- sh -c 'exit 75' >/dev/null 2>&1
assert_status '75 passes through' 75 $?
bash "$J" run nightly -- no-such-command-hi-job >/dev/null 2>&1
assert_status 'a missing command is 127, and reported' 127 $?
assert_eq 'reported as exit 127' 'exit 127' "$(field nightly .result)"

echo '--- stdin reaches the command'
assert_eq 'stdin' 'piped' "$(printf 'piped\n' | bash "$J" run nightly -- cat 2>/dev/null)"

echo '--- a big failure tail is capped'
bash "$J" run nightly -- sh -c 'head -c 200000 /dev/zero | tr "\0" x; echo; exit 1' >/dev/null 2>&1
assert_status 'exit 1' 1 $?
assert_eq 'the tail is at most 4000 bytes' 'true' "$(field nightly '.stdout_tail | length <= 4000')"

echo '--- bookkeeping never breaks a job'
err=$(bash "$J" run unknown-job -- true 2>&1 >/dev/null); rc=$?
assert_status 'no entry: the job still runs and exits as it did' 0 "$rc"
assert_contains 'and says so' "$err" "no entry 'unknown-job'"
assert_eq 'the report is filed anyway' 'exit 0' "$(field unknown-job .result)"
HI_REGISTER_SH="$T/nowhere.sh" bash "$J" run nightly -- sh -c 'exit 4' >/dev/null 2>"$T/err"
assert_status 'no register: the exit status still passes through' 4 $?
assert_contains 'and it warns' "$(cat "$T/err")" 'not reported'
printf '#!/bin/sh\nexit 9\n' >"$T/broken.sh"
HI_REGISTER_SH="$T/broken.sh" bash "$J" run nightly -- true >/dev/null 2>"$T/err"
assert_status 'a register that fails: exit status unchanged' 0 $?
assert_contains 'and it warns' "$(cat "$T/err")" 'could not be filed'

echo '--- a signal to job.sh alone'
n=$(bash "$R" log read --entry nightly --kind report | wc -l | tr -d ' ')
bash "$J" run nightly -- sh -c ': >"$1"; sleep 1; exit 0' - "$T/runs" >/dev/null 2>&1 &
p=$!
i=0; until [ -e "$T/runs" ] || [ $i -ge 600 ]; do sleep 0.1; i=$((i + 1)); done   # its command runs: the signal finds job.sh at work
kill -TERM "$p"
wait "$p"; rc=$?
assert_status 'the command finishes and its status passes through' 0 "$rc"
assert_eq 'the run is reported, the signal noted' "$((n + 1)) TERM" \
  "$(bash "$R" log read --entry nightly --kind report | wc -l | tr -d ' ') $(field nightly .signal)"

echo '--- report: filed by the runner that holds the exit status'
bash "$J" report nightly --exit 0 --started 2026-01-01T00:00:00Z 2>/dev/null
assert_status 'exit 0' 0 $?
assert_eq 'result, confirmed by exit, start, a duration' 'exit 0|exit|2026-01-01T00:00:00Z|true' \
  "$(field nightly '[.result, .confirmed_by, .started_at, (.duration_s > 0 | tostring)] | join("|")')"
printf 'old\nfailed here\n' >"$T/job.log"
bash "$J" report nightly --exit 3 --log "$T/job.log" 2>/dev/null
assert_status 'a failed job: report still exits 0' 0 $?
assert_eq 'exit 3, the log tail' 'exit 3|old
failed here' "$(field nightly '[.result, .stdout_tail] | join("|")')"
bash "$J" report nightly --exit 0 --log "$T/job.log" 2>/dev/null
assert_eq 'no tail on success' 'null' "$(field nightly .stdout_tail)"
bash "$J" report nightly --exit 75 --skipped 'not done: try again' 2>/dev/null
assert_eq 'skipped rides with the exit' 'exit 75|not done: try again' "$(field nightly '[.result, .skipped] | join("|")')"
bash "$J" report nightly --did 'handled a batch' 2>/dev/null
assert_eq 'no --exit: unconfirmed, did as given' 'handled a batch|none|none' \
  "$(field nightly '[.did, (.result // "none"), (.confirmed_by // "none")] | join("|")')"
bash "$J" report nightly --exit 0 --started 'not a time' 2>"$T/err"
assert_eq 'a bad start: no duration, still filed' 'exit 0|null' "$(field nightly '[.result, (.duration_s | tostring)] | join("|")')"
assert_contains 'and it warns' "$(cat "$T/err")" 'not a UTC time'

echo '--- report takes systemd $EXIT_STATUS as it comes'
bash "$J" report nightly --exit TERM --log "$T/job.log" 2>/dev/null
assert_eq 'a signal name: killed, confirmed by exit, with the tail' 'killed by TERM|exit|TERM|null|true' \
  "$(field nightly '[.result, .confirmed_by, .signal, (.exit | tostring), (.stdout_tail != null | tostring)] | join("|")')"
bash "$J" report nightly --exit '' --log "$T/job.log" 2>"$T/err"
assert_status 'empty (never started): exit 0' 0 $?
assert_eq 'a failed run, with no invented code, and the tail' \
  'never started, or its exit is unknown|exit|never started, or its exit is unknown|false|false|true' \
  "$(field nightly '[.result, .confirmed_by, .did, (has("exit") | tostring), (has("signal") | tostring), (.stdout_tail != null | tostring)] | join("|")')"
assert_contains 'and it warns' "$(cat "$T/err")" 'filed as a failed run'

echo '--- report --due adds a missing entry, never changes one'
bash "$J" report backup --exit 0 --due 1d 2>"$T/err"
assert_eq 'added: a recurring job under the person' 'recurring-job person 1d' \
  "$(bash "$R" get backup | jq -r '[.kind, .parent, .due] | join(" ")')"
assert_eq 'no warning' '' "$(cat "$T/err")"
bash "$R" add backup '{"due":"2d"}'
bash "$J" report backup --exit 0 --due 1d 2>/dev/null
assert_eq 'the due a person set stays' 2d "$(bash "$R" get backup | jq -r .due)"
bash "$J" run fresh --due 1h -- true 2>/dev/null
assert_eq 'run --due adds it too' 'recurring-job 1h exit 0' \
  "$(bash "$R" get fresh | jq -r '[.kind, .due] | join(" ")') $(field fresh .result)"
HI_REGISTER_SH="$T/broken.sh" bash "$J" report nightly --exit 1 >/dev/null 2>&1
assert_status 'a register that fails: report exits 0' 0 $?

echo '--- bad usage runs nothing'
for args in 'report' 'report nightly --exit' 'report nightly --exit x' 'report nightly --exit -1' \
  'report nightly --due 10m' 'report nightly --what 1' 'report ../x --exit 0' 'run nightly --due 10m -- true'; do
  # shellcheck disable=SC2086
  bash "$J" $args >/dev/null 2>&1
  assert_status "refused: job.sh $args" 2 $?
done
for args in 'run' 'run nightly' 'run nightly true' 'run nightly --' 'run ../x -- true' 'run person -- true' 'nope'; do
  # shellcheck disable=SC2086
  bash "$J" $args >/dev/null 2>&1
  assert_status "refused: job.sh $args" 2 $?
done
rm -f "$T/ran"
bash "$J" run 'bad id' -- touch "$T/ran" >/dev/null 2>&1
assert_eq 'a refused run never starts the command' 'no' "$([ -e "$T/ran" ] && echo yes || echo no)"

echo "job: $ASSERT_PASS passed, $ASSERT_FAIL failed"
[ "$ASSERT_FAIL" -eq 0 ]
