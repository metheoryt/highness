# goal — a goal's life on the register

`lib/goal.sh` moves a goal through its life. It writes only through `lib/register.sh` (reference/register.md):
the entry with `add`, and every transition as one `decision` record in the log, naming the goal (`entry`) and the
state it moves to (`state`). The state is never written: `register.sh state` reads it from the last such record.

Every transition is the person's word. The caller (the start tab, the coordinator) asks him and runs the command
once he has said it; the script does not check who is speaking.

## Commands

| Command | Does | From |
|---|---|---|
| `open <id> <json> [--drive]` | a new goal: `done_criterion` and `appetite` (a goal with an end), or `bar` and `budget` (a standing goal); `parent` defaults to `person`, other fields are kept. Logs `open`; with `--drive`, then `driven`. | no entry with that id |
| `drive <id>` | `driven`: one of the goals he works himself. | open, parked |
| `park <id>` | `parked`: put aside where it stopped. | open, driven |
| `done <id> <result>` | `done`, with the result that confirms the done criterion (`result` in the record). | open, driven, parked |
| `drop <id> <reason>` | `dropped`, with the reason (`reason` in the record); a standing goal is `closed` instead. | open, driven, parked |
| `list [--state S]` | every goal, one JSON line each, by id: the entry plus `state` and `since`. | — |

Exit: 0 done, 1 no such goal, 2 refused (bad usage, a move its state or kind does not allow). A refused call
writes nothing and says why on stderr.

## Rules

- `done`, `dropped` and `closed` are final: nothing moves a goal out of them.
- A move to the state the goal is in already (`drive` a driven goal, `park` a parked one) is refused.
- `drive` and `park` are for a goal with an end. A standing goal is held to its bar: it is open until `drop`
  closes it, and never counts as driven.
- `done` is for a goal with an end only: a standing goal has no done criterion.
- The inbox is never dropped: small items land there.
- **He drives at most two goals.** Driving a third (`drive`, or `open --drive`) still drives it, exit 0, and warns
  on stderr with the two already driven, so the caller can offer to park one.
