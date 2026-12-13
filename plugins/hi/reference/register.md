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
| `list [--kind K] [--parent P]` | every entry, one JSON line each, by id | 0 |
| `finish <id> <json>` | a finished entry leaves the register: its finishing decision, with the entry as `facts`, goes to the log, then the entry is deleted (below) | 0, 1 none, 2 refused |
| `remove <id>` | takes an entry out of the register with no decision; refused while another entry names it as parent | 0, 1 none, 2 refused |
| `state <id>` | `{"id","state","since"}` | 0, 1 none |
| `log append <json>` | appends one record | 0, 2 refused |
| `log read [--entry ID] [--kind K]` | the records, oldest first, one JSON line each | 0 |

`-` in place of `<json>` reads it from stdin, for an object too big to be an argument (128 KiB).

Every command first makes sure the **inbox** exists: the standing goal `inbox`, bar "settle small items",
parent `person`. A refused call writes nothing and says why on stderr.

## Finished entries leave the register

The register holds what is still moving; the log is the history. One rule for every kind: when an entry
is finished (a goal done, dropped or closed, a ticket closed, a small item done or dropped), the command
that finishes it calls `finish <id> <json>`, `<json>` being the decision's own fields (`state` and, say, a
`result` or `reason`). `finish` checks everything first (the entry exists, no entry names it as parent,
the record is valid), so a refused finish writes nothing; then it appends `{kind: "decision", entry: <id>,
…, facts: <the entry as it was>}` and deletes the entry. Should the delete fail after the append, it says
so and `remove <id>` finishes the job. So the open set is the register itself, read with no pass over the log, and a finished entry's facts are read
back from its last finishing decision. An id used again starts a new entry with only its new fields; its
command appends a decision with state `open` first, since `state` reads the last decision about the id.
`lib/goal.sh` and hi-crew's `crew.sh close` follow it.

## Entry

| Field | Rule |
|---|---|
| `id` | the file name: letters, digits, `.`, `_`, `-`, no leading dot (a hi-crew ticket key is an id unchanged). Set by `add`; `person` is reserved. |
| `kind` | `goal`, `small-item`, `recurring-job` or `channel`. Required. |
| `parent` | `person` or another entry's id; never the entry itself or one below it. Required. |
| `due` | how long after the last report the next one is owed: `<n>h`, `<n>d` or `<n>w`. Default `1d`. A period, not a time, so a report never edits an entry. |
| `done_criterion`, `appetite` | a goal with an end only: `done_criterion` is what makes it one. |
| `bar`, `budget` | a standing goal only: `bar` is what makes it one. A goal carries exactly one of `done_criterion` and `bar`. |
| `plan` | goals only: the path of steps and the decisions taken on it, rewritten in place. |
| `created_at`, `updated_at` | UTC times, set by `add`. |
| anything else | kept as given (hi-crew's ticket facts: `title`, `pr`, `workspace`, `dispatch`…). |

`state` is refused: it is never written.

## Log record

| Field | Rule |
|---|---|
| `kind` | `report`, `decision` or `feedback`. Required. |
| `at` | UTC time; added when absent, kept when given (a migrated record keeps its own). |
| `entry` | the id of the entry it is about. Optional; not checked against the register, since history may name an entry that is gone or not yet migrated. |
| `state` | a lowercase word, only on a `decision` with an `entry`: the state the entry moves to. |
| `past_bar` | a boolean, on a `report` about a standing goal: whether it is past its bar. The last report decides; hi-crew's agenda ranks a goal past its bar right after the driven ones. Nothing measures a bar yet, so nothing writes it. |
| anything else | kept as given. |

## State

`state <id>` is the `state` of the last `decision` about the entry that names one, `since` that record's `at`.
With none, it is `open` since the entry's `created_at`. The words (a goal's `driven`, `parked`, `done`,
`dropped`…) belong to the commands that write those decisions, not to this script.

A goal's words and the commands that write them are `lib/goal.sh` (reference/goal.md).
