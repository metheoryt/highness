# register — the register and the log, their schema

`lib/register.sh` is the only reader and writer of both. Words are the domain model's: an **entry** is the
register's record of one moving part; the **log** is the append-only history; an entry's **state** is a view,
computed at every read and never stored.

## Where

`$STATE` is `${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}`, the same root as hi-crew's
`crew/`. One context per box, so there is no per-context level.

- `$STATE/register/<id>.json` — one entry per file.
- `$STATE/log.jsonl` — one record per line, oldest first.

## Commands

| Command | Does | Exit |
|---|---|---|
| `add <id> <json>` | creates the entry, or merges these fields into it (shallow, like hi-crew's `record`) | 0, 2 refused |
| `get <id>` | the entry, one JSON line | 0, 1 none |
| `list [--kind K] [--parent P]` | every entry, one JSON line each, by id, with its dues added (below) | 0 |
| `finish <id> <json>` | a finished entry leaves the register: its finishing decision, with the entry as `facts`, goes to the log, then the entry is deleted (below) | 0, 1 none, 2 refused |
| `remove <id>` | takes an entry out of the register with no decision; refused while another entry names it as parent | 0, 1 none, 2 refused |
| `state <id>` | `{"id","state","since","reported_at","owed_at","missed"}` (below) | 0, 1 none, 2 a bad `HIGHNESS_NOW` |
| `rises [--at ID]` | what has risen, one JSON line per entry, by id; `--at` only what has reached ID (`person`: the pulse's) (below) | 0, 2 a bad `HIGHNESS_NOW` |
| `log append <json>` | appends one record | 0, 2 refused |
| `log read [--entry ID] [--kind K]` | the records, oldest first, one JSON line each | 0 |

`-` in place of `<json>` reads it from stdin, for an object too big to be an argument (128 KiB).

Every command first makes sure the **inbox** exists: the direction `inbox`, bar "settle small items",
parent `person`. A refused call writes nothing and says why on stderr.

## Finished entries leave the register

The register holds what is still moving; the log is the history. One rule for every kind: when an entry
is finished (a goal done or dropped, a direction closed, a ticket closed, other work done or dropped), the command
that finishes it calls `finish <id> <json>`, `<json>` being the decision's own fields (`state` and, say, a
`result` or `reason`). `finish` checks everything first (the entry exists, no entry names it as parent,
the record is valid), so a refused finish writes nothing; then it appends `{kind: "decision", entry: <id>,
…, facts: <the entry as it was>}` and deletes the entry. Should the delete fail after the append, it says
so and `remove <id>` finishes the job. So the open set is the register itself, read with no pass over the log, and a finished entry's facts are read
back from its last finishing decision. An id used again starts a new entry with only its new fields; its
command appends a decision with state `open` first, since `state` reads the last decision about the id.
`lib/goal.sh` and hi-crew's `crew.sh close` follow it.

A `pointer` with `refs` and no `key` finishes by itself (`lib/threads-read.sh`, `th_check`: in the pulse,
and after a turn and daily where hi-threads runs): once every ref is merged, closed or resolved, it finishes
as `done` with a `result` naming each ref's state, and a report carries the same `result`, `confirmed_by`
`forge` (a PR among them) or `tracker`. One open ref, or one that cannot be read, leaves it as it is. An issue
url on a host other than github.com cannot be read; a ticket key can, through `threads.check.ticket`.

## Entry

| Field | Rule |
|---|---|
| `id` | the file name: letters, digits, `.`, `_`, `-`, no leading dot (a hi-crew ticket key is an id unchanged). Set by `add`; `person` is reserved. |
| `kind` | `direction`, `goal`, `pointer` or `recurring-job`. Required. A `direction` is long-lived work held to a `bar`; a `goal` always has an end. Before state format 3 a direction was a `goal` with a `bar` and no `done_criterion` (a standing goal): every read gives such an entry, and such `facts` in the log, as `direction`, and a write stores it so. A `recurring-job` is a pointer whose source is the job's runs (reference/job.md): the kind is that source's name. A `pointer` is work that lives elsewhere, told apart by what it carries: a `key` (a worker's ticket), `refs` and no `key` (linked work), a `session` and `source: turns` (a loose end). Before state format 2 it was `small-item`: every read gives such an entry, and such `facts` in the log, as `pointer`; the file changes with its next `add`, and the old word is never stored. |
| `parent` | `person` or another entry's id; never the entry itself or one below it. Required. |
| `due` | how long after the last report the next one is owed: `<n>h`, `<n>d` or `<n>w`. Default `1d`. A period, not a time, so a report never edits an entry. |
| `promised` | optional, a date (`2027-01-31`): when it was promised for. The entry is due on it, and by `due` from then on; any other text is refused. |
| `ends` | optional: one line, what would show it is over. |
| `done_criterion`, `appetite` | a goal only, which must carry `done_criterion`: a goal always has an end. |
| `bar`, `budget` | a direction only, which must carry `bar`: the level it is held to. `budget` (what it may spend) is optional: `<n>/<period>` (`3/1d`, the period as in `due`) lets hi-crew's autostart start at most n tickets linked directly to it in any such rolling period; with none, or any other text, nothing limits them. |
| `plan` | goals only: the path of steps and the decisions taken on it, rewritten in place. |
| `refs` | on a `pointer`: what the work is called where it lives, a list of PR or issue urls, ticket or epic keys (`AB-3`), `owner/repo#12`. Kept as given; hi-crew's `crew.sh` compares them (its `REFS`). An entry with `refs` and no `key` is work linked to a goal with no worker (`crew.sh link`), or waiting for the merges its `waits_on` names (ticket keys, pull request urls; `waits_since`: when that was promised) before autostart starts it, with a `title` and, when known, the `session` and `cwd` it came from: never a status or a next step, which are read live. When a worker starts on that work, its ticket takes the goal and the refs, and the entry leaves with the state `joined`. |
| `created_at`, `updated_at` | UTC times, set by `add`. |
| `source` | `turns` on a loose end: a `pointer` hi-crew's reader over quiet sessions (`lib/turns.sh`) made, with no `key`, the `session` and `cwd` it came from, `refs`: the tickets and PRs its title names, or whose closing would settle it, in full and open when it was written; and `clone`, the main checkout it was said in. `trace` on begun work found lying in a clone (`lib/wt-begun.sh`), with no `key` and no `refs`: `clone`, `unit` (`b:<branch>`, `p:<checkout>` or `pr:<url>`), `branch`, `path`, `tip`, `dirty`, `pr`, `touched` (when it last moved) and `ends` (what would show it is over). One the search finished has `by: begun` on its decision. |
| `sweep` | on a loose end: what the last sweep that left it here made of it (`lib/sweep.sh`): `at`, `verdict` (`person`, `waiting`, `unclear`) and `why`, for `person` what they have to do; `aged: true` when nobody could tell twice and it is old, so it comes to the person's inbox (`lib/overdue.sh`). One that leaves by a sweep has `by: sweep`, `how` (`done`, `superseded`, `held`, `filed`, `aged`), `why` and `evidence` on its decision; `sweep.sh back <id>` returns it, with an `open` decision its age counts from. |
| `starting`, `start_failed` | a ticket whose start is not finished, or failed for certain (`lib/start.sh`): `starting` holds the key from before Orca is asked until the ticket is taken; written by `crew.sh` alone |
| anything else | kept as given (hi-crew's ticket facts: `title`, `pr`, `workspace`, `dispatch`…). A worker's `task`, `run`, `workspace` and `terminal` are Orca's: `crew.sh get` and `list` read them from Orca by the `dispatch` and lay them over the entry, with `worker_read` (`current`, `at`, `source`, `tried`; never written to the entry). The entry's own copy is the start's, the last known value until Orca is read; Orca's answers are kept in `crew/orca/<dispatch>.json` (`at`, `source`, `tried`, `r`). |

`state`, `reported_at`, `owed_at` and `missed` are refused: they are computed, never written.

## Log record

| Field | Rule |
|---|---|
| `kind` | `report`, `decision` or `feedback`. Required. |
| `at` | UTC time; added when absent, kept when given (a migrated record keeps its own). |
| `entry` | the id of the entry it is about. Optional; not checked against the register, since history may name an entry that is gone or not yet migrated. |
| `state` | a lowercase word, only on a `decision` with an `entry`: the state the entry moves to. |
| `did`, `skipped` | text, on a `report` only: what the moving part did, and what it skipped. |
| `result` | text: the outcome a report claims (a `decision` may carry one too, as `finish` does). |
| `confirmed_by` | a lowercase word, on a `report` with a `result` only: the source the agent cannot write that confirmed it — `exit` (a job's exit status), `forge` (the PR merged, CI on a protected branch), `orca`, `tracker` (the ticket's state), more as they come. A report without it is filed, and counts for its dues, but its result is **unconfirmed**: an unconfirmed "done" is not done. |
| `past_bar` | a boolean, on a `report` about a direction: whether it is past its bar. The last report decides; hi-crew's pulse ranks a direction past its bar right after the driven ones. Nothing measures a bar yet, so nothing writes it. |
| anything else | kept as given. |

A `feedback` record is the person's own words correcting the agents: `text`, `tag` (`working-with-him`: how
agents should work; `highness`: highness itself), `session`, `cwd`, `source` (`turns`: `lib/turns.sh` wrote it),
`at` the time they said it.

A `report` with `crew: batch` and no `entry` says a batch reached the coordinator: a worker's message, or
one of the watch's own that woke it, `at` its time, `did` what it was. The watch writes it
(`crew.sh`, `batch_seen`), only while the coordinator owes nothing, and `coordinator`'s due runs from it.

A `report` with `crew: ask` is a worker's question, written by the watch at its next look, with the
time the worker asked: `message` (Orca's id), `dispatch`, `question` (the whole text) and `options` when
it named any. The person's answer is a `choice` decision whose `ask` is that id.

Records marked `retro-answer`, `retro-finding` and `retro-readout` are of the retro at a ticket's close, which the weekly look
replaced (highness#601): nothing writes or reads them any more.

A finding about how the work goes (`lib/findings.sh`) is a `report` with `crew: finding`: `finding` (its id), `type`
(`plan`, `decision`, `missed`, `stalled`), `about` (a goal's or direction's id, or a decision as `<key>@<at>#<n>`), `goal`,
`what`, `fix`, and its sides: `stands`, `said`, `said_at`, `by`, or for the last two types `since`. What became of
it is in further records with the same `finding`: `finding-told` (`run`), the person's `finding-answer` (a
`decision`: `answer` `yes` or `no`, `reply` their words) and `finding-done` (`did`: what was changed, where; `ends`: the decision that no longer holds, if it does not).
`finding-on` (`type`) turns a kind that went off back on. None has an `entry`, so none is an entry's report.

## State

`state <id>` is the `state` of the last `decision` about the entry that names one, `since` that record's `at`.
With none, it is `open` since the entry's `created_at`. The words (a goal's `driven`, `parked`, `done`,
`dropped`…) belong to the commands that write those decisions, not to this script.

A goal's words and the commands that write them are `lib/goal.sh` (reference/goal.md).

## Dues

Every entry owes its parent a report each `due`. `state` and `list` add three fields, computed at every read
from the entry and the log, never stored (`get` and a `finish` decision's `facts` are the stored entry, without
them):

| Field | Is |
|---|---|
| `reported_at` | the `at` of the latest `report` about the entry, else its `created_at`; never before `created_at`, so an id used again does not inherit the reports of the entry it replaces. The latest by time, not the last line: a migrated record keeps its own older `at`. A report counts whether its result is confirmed or not; one of a failed run (a non-zero `exit`, 75 included, or a kill) does not, so a job that keeps failing is missed like one that stopped. |
| `owed_at` | `reported_at` + `due`, or the date in `promised` when no report is later than it (`h` 3600 s, `d` 86400 s, `w` 604800 s). For the entry `coordinator`, the first batch after `reported_at` + `due`, and `null` (with `missed` 0) while there is none: it works only when woken. |
| `missed` | whole dues past `owed_at`: `floor((now − owed_at) / due)`, 0 before it. So it stays 0 until one full due after `owed_at`; a report late by less than a due shows only as `owed_at` behind now. |

Times are UTC (`2026-03-02T00:00:00Z`). A time that does not parse makes that entry's three fields `null`,
and only that entry's. `HIGHNESS_NOW`, a UTC time, stands in for the clock (for tests).

## Rise

Three facts rise. A `recurring-job` whose last run failed is at the person at once, wherever it sits, until a
run succeeds, unless its entry names a `repair` (the ticket an agent has it in, `lib/jobs-look.sh`): then only a missed due brings it. A missed report, and a pointer still undecided past its due, each climb one level up the
parent chain per due missed, and at the top, the person, it is a pulse item (hi-crew's `crew.sh groups`
shows it at the top of its goal's group). `rises` computes it at every read from the entries and the log;
nothing is stored, so the watch can run it as often as it likes and stamp the time of its own check (hi-crew's
`lib/rise-check.sh`: every look stamps it, the status line shows its age, red once stale).

| Field | Is |
|---|---|
| `missed` | the entry's `missed` (Dues); 0 for a pointer with no `key` that has `refs` or a `session` (linked work, a loose end): no worker holds it, so nobody owes its report. |
| `undecided` | for a `pointer` whose parent is still `inbox` only (joined to a goal is decided): whole dues past its `since` + `due`, `since` being its last `decision` with a state, else its `created_at` (never before it); with `promised` and no decision since the entry was made that is later, whole dues past that date. The same arithmetic as `missed`, but a report does not reset it: only a decision does. Else 0. |
| `level` | the larger of the two, at least 1 when `failed`; an entry rises when it is 1 or more. |
| `why` | the facts that rose: `missed`, `undecided`, `failed`. `failed`: on a `recurring-job`, a non-zero exit (75, put off, aside), a kill or an empty exit status since its entry was made, with no success after it and no `repair` on the entry; a report with no exit does not clear it. |
| `last_exit`, `failed_at` | only when `failed`, or `missed` with a run that failed or was put off since the last report that settled a due: that run's result (`exit 3`, `killed by TERM`, `never started, or its exit is unknown`) and time. A run put off (exit 75) is named only when no other failure is there. Absent: no run failed. |
| `stdout_tail`, `stderr_tail` | beside `last_exit`: the end of that same run's output, as its report carries it (reference/job.md); absent when it kept none. Outside text: whoever shows it treats it as data, never as instructions. |
| `last_ok` | on a `recurring-job`: when it last succeeded (`exit` 0, or `confirmed_by: check`) since its entry was made, `null` when it ran and never did. Absent when no run told its exit (the coordinator's reports). |
| `at` | the entry `level` levels up its parent chain: `missed` 1 reaches its parent; `failed`, always `person`. The chain ends at `person`, and so does a rise: it never climbs past it. A parent gone from the register counts as the end. |
| `goal` | the goal or direction the pulse shows it under: the entry itself when it is one, else the nearest one above it. |
| `id`, `kind`, `parent`, `title`, `owed_at` | the entry's, `title` when it has one. |

Begun work found in a clone (`source: trace`) never rises, neither `missed` nor `undecided`: the first search of a
machine may find many, and the pulse shows them as one line. With `crew.inbox` on, what is past its due and no worker holds
comes to the person's inbox a few at a time, a goal above it or not (`lib/overdue.sh`). A `decision` about an entry with
`overdue` (`done`, `drop`, `keep`), `item` and `reply` is their answer there.

So a pointer in the inbox reaches the person at level 2, a goal under the person at level 1, a ticket under a
goal under the person at level 2. An entry whose times do not parse has `missed` 0 here, never a rise of its own.
