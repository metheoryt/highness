# goal — the life of a goal or a direction on the register

Two levels of work: a **direction** is long-lived, held to a `bar` (the level it is held to) with a `budget`
(what it may spend: `<n>/<period>`, at most n unattended starts of tickets linked directly to it in a rolling period, reference/register.md), and closes only when it is no longer relevant; the inbox is one. A **goal** always has an
end: a `done_criterion`, an `appetite` and a `plan`. Until highness#448 a direction was a goal with a `bar`, a
standing goal; such an entry is read as a direction (reference/register.md, `kind`).

`lib/goal.sh` moves a goal or a direction through its life. It writes only through `lib/register.sh` (reference/register.md):
the entry with `add`, and every transition as one `decision` record in the log, naming the goal (`entry`) and the
state it moves to (`state`). The state is never written: `register.sh state` reads it from the last such record.

Every transition is the person's word. The caller (the start tab, the coordinator) asks him and runs the command
once he has said it; the script does not check who is speaking.

## Commands

| Command | Does | From |
|---|---|---|
| `open <id> <json> [--drive]` | a new goal: `done_criterion` and `appetite`; or, with `"kind": "direction"`, a new direction: `bar` and `budget`. `parent` defaults to `person`, other fields are kept. Logs `open`; with `--drive` (a goal only), then `driven`. | no entry with that id |
| `drive <id>` | `driven`: one of the goals he works himself. | open, parked |
| `park <id>` | `parked`: put aside where it stopped. | open, driven |
| `done <id> <result>` | a goal `done`, with the result that confirms the done criterion (`result` in the record); it leaves the register. | open, driven, parked |
| `drop <id> <reason>` | a goal `dropped`, a direction `closed`, with the reason (`reason` in the record). It leaves the register. | open, driven, parked |
| `list [--state S]` | every live goal and direction, one JSON line each, by id: the entry (its `kind` says which) plus `state` and `since`. | — |

Exit: 0 done, 1 no such goal (a finished one included, and it says so), 2 refused (bad usage, a move its
state or kind does not allow). A refused call writes nothing and says why on stderr.

## Rules

- `done`, `dropped` and `closed` are final: the goal leaves the register through `register.sh finish`
  (reference/register.md, "Finished entries leave the register"). Its finishing decision carries the goal as
  it was, as `facts`; every other command answers that there is no such goal, and when it finished. `open` with its id starts a new goal.
- A goal that another entry names as its parent is neither done nor dropped: finish or move that entry
  first.
- A move to the state the goal is in already (`drive` a driven goal, `park` a parked one) is refused.
- `drive` and `park` are for a goal. A direction is held to its bar: it is open until `drop` closes it, and
  never counts as driven.
- `done` is for a goal only: a direction has no done criterion.
- The inbox is never closed: pointers to work land there.
- Any number of goals may be driven: driven and parked mark his focus, and `drive` (or `open --drive`)
  never warns about a count.
