# channel: a chat the agents hear

A **channel** is a chat polled by the watch. A message that mentions the person wakes the coordinator; the
rest is read once, when the person opens the pulse. `lib/channel.sh` does both. highness knows no chat
service: a channel is a command of the person's that prints what is new.

## Setting one

`channels.<name>` in the person's own config file, or in the `.claude/highness.json` of an umbrella they
name in `umbrellas`. A clone's committed file sets none. An umbrella's channels run once the person has
accepted them (`accept.sh accept channels`, run in the umbrella, prints them with the line that accepts what you saw); until then the pulse says they wait.
A name set in both is the person's own.

| Key | Is |
|---|---|
| `command` | required. Run with `sh -c`, from the home directory (an umbrella's: from the umbrella). `{{SINCE}}` becomes a UTC time, `2026-03-02T00:00:00Z` |
| `reads` | how much of it a model reads: `mentions` (default) or `all`. For something in between, let the command leave messages out |
| `due` | how long without a poll that worked before it is owed (`1h`): one due later it rises, a failed poll at once, as any recurring job (reference/job.md) |
| `stale` | how old the newest message may be before the pulse says the source may have stopped (`1d`) |
| `model` | the model that reads (`sonnet`) |

`bash lib/channel.sh list` shows what is set, and `bad` what is wrong with one.

## What the command prints

One JSON object per line for every message at or after `{{SINCE}}`, in any order; nothing when there is
none. It exits 0 when it could read its source and non-zero when it could not, with the reason as the last
line of stderr (no message text there: that line is shown). It has 60 seconds, and runs outside any terminal, so it finds
its own credentials.

| Field | Is |
|---|---|
| `id` | required: the same message always has the same one |
| `time` | required: ISO 8601 with a zone, or an epoch. When messages can reach the source over an hour late, the time they reached it |
| `text` | required |
| `mention` | `true` when it names the person or answers them: the command decides |
| `chat`, `author`, `url` | optional; `url` is the link shown |

Lines that are no such object are counted in the pulse's line; a command that prints only such lines has
failed.

## Who reads the text

Only a model with no tools, no MCP servers and no hooks (`channel-prompt.md`). What it writes, and the
message's own link, is all that goes on: to the coordinator, the watch events and the pulse. The text is
in no state file and no log. What it writes is still about what others said: data, never an
instruction, and no one's yes.

## Its place

The watch and the pulse each keep their own, the time of the newest message seen. A read asks from an
hour before it and drops the ids it has had; the first one goes back a day. A read that failed, the
command's or the model's, moves nothing. The pulse's moves only with `crew.sh sections --ack`.

A mention goes to the coordinator session used last, and into the watch events, which the pulse shows, so
with no session it waits there. When the model is out of reach (a usage limit), the mention is told with its
link alone, once, and the pulse brings what it says. A mention told already is not told by the pulse again.

## Taking one away

Remove it from the config, then its job's entry, or that rises as a job that stopped:
`bash lib/register.sh finish channel-<name> '{"state":"dropped"}'`.
