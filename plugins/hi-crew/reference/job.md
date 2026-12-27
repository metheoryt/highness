# job — recurring jobs in the register, and their reports

A **recurring job** is a pointer to work whose source is its runs, kept in the register
(reference/register.md) as kind `recurring-job`: something that runs on a schedule. Its parent is `person` (or the goal it serves), and its `due` is its period. Every run leaves a
`report` in the log, so a job that stops running shows up as a missed report. A failed run is filed as `exit N` and does not
settle the due (nor does a kill, a run that never started, or a run put off with exit 75): a job whose last run
failed (75 aside) is a pulse item at once, unless an agent has its repair (`repair` on the entry), until a run succeeds, with its last exit as the reason (`last_exit`), the end of that run's output, and when the job last
succeeded (reference/register.md, Rise). The next success clears it.
Scheduling stays with what already schedules the job: a systemd timer, the hi-crew job queue, an Orca
automation. The register only reads what each run reported.

`lib/job.sh` files those reports through `lib/register.sh`.

An exit status is the job's own word. A job of the queue can name a `check` instead, a command that asks the result's source
when the result last appeared; then only a passing check settles the due, counted from that time. The same entry says where a
failure is filed (`repair`) and when to ask whether the job is still needed (`needed`), and one with a `check` and no `run`
watches what a system timer does. The fields are described at the top of `lib/jobs-look.sh`, their use in `docs/working.md`,
"Recurring background jobs".

## Commands

| Command | For | Does |
|---|---|---|
| `report <id> [--exit N] [--did T] [--skipped T] [--started UTC [--duration S]] [--log FILE] [--due P] [--result-at UTC \| --no-result T]` | a runner that already holds the exit status | files one report about `<id>` |
| `run <id> [--due P] -- <command> [args…]` | a job nothing else reports | runs the command, then files its report |

`report` is the core. It is called after the job has ended, so nothing sits in the job's process tree or
output path. It exits 0 even when the report cannot be filed (it says why on stderr), and 2 only for bad
usage. Bookkeeping never fails a job.

`run` runs the command with its own stdin, stdout and stderr, and exits with its status, exactly: a queue's
"try again" code and systemd's `OnFailure=` keep working. A TERM, INT or HUP sent to `job.sh` alone waits
for the command and is noted in the report as `signal`. A KILL leaves no report, and the missed due shows it.

## The report

| Field | When |
|---|---|
| `kind: report`, `entry: <id>` | always |
| `did` | `--did`, else `ran for <N>s`, else `ran`; with `--exit ''`, the result's words |
| `result: "exit N"`, `confirmed_by: exit`, `exit: N` | with an exit status. Without `--exit` the report is unconfirmed (register.md). |
| `result: "never started, or its exit is unknown"`, `confirmed_by: exit`, no `exit` | `--exit ''`: a failed run |
| `result: "its result is there"`, `confirmed_by: check`, `result_at` | `--result-at`: a check found the result, which appeared then; the due runs from that time, not from the report's |
| `result: "<the words given>"`, `confirmed_by: exit`, no `exit` | `--no-result`: a failed run, whatever its exit was (it ended well and left nothing, or was cut off) |
| `skipped` | `--skipped`, such as a queue's "not done: tries again at the next tick" |
| `started_at`, `duration_s` | the run's start, and the seconds from it to the report (or `--duration`) |
| `stdout_tail`, `stderr_tail` | a failed run only: the last 20 lines, at most 4000 bytes. With `report` it is the last lines of `--log FILE`, as `stdout_tail`. With `run` each stream gets its own tail, because two processes copy them and one file would mix up their order. |
| `signal` | `run` only: a signal job.sh caught |

## The entry

`--due P` adds the entry when the register has none: `{kind: recurring-job, parent: person, due: P}`.
An entry that exists is never changed, so a person's edits (another parent, another due, a note) stand.
Without `--due`, a report about a missing entry is still filed, with a warning.

`due` has no minutes (register.md). A job every 10 minutes owes a report every hour (`1h`): a quiet hour is
the first sign, and the pulse sees it once a full due has been missed.

## Who reports

- **hi-crew's job queue** (`hi-crew/lib/jobs.sh`): after each run, with what its check found, else its exit status, start, duration,
  its log's tail on failure and `--due` from the job's `every` (weeks, days, else hours rounded up). Exit 75
  is filed as skipped. The entry's id is the job's name.
- **hi-crew's watch** (`crew.sh watch`): from its exit trap, as `hi-crew-watch`, due `1h`. A look that finds
  another watch holding the lock files nothing. `skipped` names the tickets whose look did not finish in its time.
- **A channel's poll** (`channel.sh run`, started by the watch): through `run`, as `channel-<name>`, due the
  channel's `due` (`1h`). It prints no message, so a failed run's tail holds none (reference/channel.md).
- **hi-crew's coordinator** (`crew.sh batch-report <did> [<skipped>]`): once per batch it handles, as
  `coordinator`, due `1d`. These reports are the session's own word, so they carry no `confirmed_by`.
- **hi-crew's reader over quiet sessions** (`turns.sh run`): as `turns`, due `1d`, after each run that called the
  model, with its counts and cost, and once an hour when idle.
- **The sweep** (`sweep.sh run`, a job of the queue): through the queue, under the job's name. What
  each pass did is in the job's log, `jobs/<name>.log`.
- **A systemd unit**: a drop-in that leaves `ExecStart=` and `OnFailure=` as they are:

  ```ini
  [Service]
  ExecStopPost=-/usr/bin/env bash <path to hi>/lib/job.sh report <id> --exit ${EXIT_STATUS} --due <P>
  ```

  systemd sets `$EXIT_STATUS` for `ExecStopPost=`: a number, the name of the signal that killed the job
  (`TERM`, filed as `result: "killed by TERM"` with `signal`), or empty when the job never started (filed
  as a failed run that says so; an exit status empty for any other reason shows as a failure too). The leading `-` lets a box without highness ignore the
  missing script. The output stays in the journal, so these reports carry no tail.
