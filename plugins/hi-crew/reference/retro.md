# The close-step retro

A ticket the watch closed out (`closed out after its merge`, with `crew.close_out` on) owes no retro.

The coordinator runs this in its own session when a ticket is settled (its PR merged or closed,
or the worker reported `already done:`), before `crew.sh close <KEY>`. It takes a few minutes of
the coordinator's own turn: no headless job, no timer, no other account. Its purpose is to find
what made this ticket cost more than it should have, and to file it where it gets fixed once a
second ticket shows it too.

```bash
RT="${CLAUDE_PLUGIN_ROOT}/lib/retro.sh"
```

## 1. Read

`bash "$RT" gather <KEY>` prints one bundle: the facts, where the spec, PR and ticket are, every
transcript of the worker, numbered oldest first (a worker restarted or resumed after a usage
limit has several, and the PR usually comes from the last), the signals in them (failed tool
calls, asks, interrupts, usage-limit stops, stalls; each line starts with its transcript's
number), the denial log's lines for those sessions, the ticket's choice records, the questions to
answer on this ticket, the findings other tickets showed once, and the questions to read out. A
part it cannot find says so; go on without it.

Then read what it points at: the PR (body, review threads, CI) and the ticket with its comments,
with the forge and tracker tools the team uses. Open a transcript only around the signals: it
is long, and the signals say where to look.

Look only at what cost time or went wrong:

- **stalls**: a long gap, a dialog nobody answered, a session that sat idle, a worker stopped at a
  usage limit (`limit`) and the wait until its restart;
- **permission denies**: a guard rule or the harness refused a command (the denial log, `error`
  signals naming a hook). One listed under `authority conflicts` hit inside a rung the context's
  authority list gives the agent: the list and the enforcer disagree, a `decision` finding unless
  the worker already asked it as a conflict;
- **retries**: the same command run again and again, a tool that failed the same way twice;
- **asks**: a question to the person that the spec, the ticket or the code already answered;
- **dropped scope**: something the ticket asked for that the PR does not do and does not say so;
- **mistakes**: a review finding that was right, a revert, a fix-up commit for the worker's own bug.

A ticket that went smoothly has no findings. That is the usual outcome; do not invent one.

### The questions

Under `## questions` the bundle lists what someone wants counted for a while, from
`crew.retro_questions` in the settings (README, "The retro at close"). None listed: skip this.
Answer every one, a smooth ticket's too: 0 is an answer. Count only what you can point at, by the
question's own words; evidence is in the spec, the ticket, the choices, the PR's diff and the
worker's messages. `null` means it could not be judged (no transcript, no diff), never "probably none".

```json
[{"id": "<the question's id>", "count": 2, "note": "<where each one is, in a few words>"}]
```

`bash "$RT" answer <KEY> <file>` records them on this machine; answering again replaces the
ticket's earlier answer. Answers are no findings: they never go into the comment or an issue.

For a "before" figure, when the person asks for one, do the same on tickets already closed:
`gather <KEY>`, read, `answer <KEY>`. A ticket closed before the question's first answer counts
as before, every other one as after.

Under `## questions past their date` is what nobody read out yet. `bash "$RT" readout <id>` prints
the counts before and after and records that it was read: show them to the person with what you
make of them, and say the entry can leave the settings. It is shown once.

## 2. Pick at most 3 findings

Each finding is one of three kinds, by where its fix lives:

| kind | what | goes to |
|---|---|---|
| `tool` | a tool's fault: a script that failed, a guard rule that denied a safe command, a dialog a tool should have kept away | an issue in that tool's repo (set `repo`: `owner/repo`; without it, the ticket's own repo) |
| `brief` | a gap in the worker spec: the worker lacked a rule or a fact it needed, or followed one that misled it | an issue against the worker spec (hi-crew's own repo) |
| `decision` | a process question only a person can settle: who decides, what the rule should be | a `needs-decision` item in the team's tracker (with no `crew.retro_sink`: an issue in the ticket's repo) |

Keep the three that cost the most. Before writing one, search the open issues (or the team's
tracker) for it; when one already says it, set `"dup": "<its key or URL>"` and it is not filed
again. The filing also skips an open issue with the same title.

A finding becomes an issue when a second ticket shows it; the first time it only goes to a tally.
So look under `## seen once` first: when a line there is the same problem, give your finding that
exact title, which is how the two are matched, and name both tickets in the body.

A finding is **measured facts only**: the step, the command, the exact error, what worked instead,
the commit or message it is in. Never a person's words, never a judgment of a person. Before
filing anywhere public, drop host names, home paths (the script turns `$HOME` into `~`), company
and people's names, and anything from a private repo.

Write them as a JSON array to a file in the scratchpad:

```json
[{"kind": "tool", "repo": "owner/tool", "title": "<what fails, in the tool's words>",
  "body": "Step: …\nCommand: …\nError: …\nWhat worked: …\nSeen in: <ticket key>, <commit or PR>"}]
```

`bash "$RT" file <KEY> <file>` takes each one and prints `kind<TAB>title<TAB>result` per finding;
`tallied` means no other ticket showed it yet, and nothing was filed. Where the filed ones go is `crew.retro_sink` in the team's settings (a command that files one finding,
see `lib/retro.sh`); unset, GitHub issues. A `failed:` result is shown to the person; the
retro goes on.

## 3. Preferences

The `choices` part of the bundle is what the person decided on this ticket. Some of it is worth
keeping as a line in their own preferences, so the next worker reads it before asking again.
`P="${CLAUDE_PLUGIN_ROOT}/lib/prefs.sh"`.

1. `bash "$P" propose <KEY>` prints raw candidate lines, grouped under the file each fits best
   (the one the picked option leans on, else the person's first preference file, else the
   default `highness/preferences.md`). Keep only those that say something general about how the
   person works; a choice that only fits this ticket is not a preference. Reword each as a rule
   in the person's terms, one line, ending with the ticket key. None worth keeping: skip to 3.
2. Write the lines to a scratchpad file and show `bash "$P" diff <file> <lines> [--under
   '<heading>']` to the person. On their yes, and only then, `bash "$P" write` with the same
   arguments; it writes only to a file `prefs.sh targets` lists. The person's own sync carries
   it from there: never copy it anywhere else.
3. `bash "$P" pending` lists a choice made the same way on two or more tickets that no ticket
   went against and the person has not answered yet: work through each as the pulse's "A
   preference to confirm" says (yes or no, the layer, `verdict`). Where it goes follows `bash "$P"
   layers`, and the team step the context's authority (the person's `preferences` entry for it):
   `write`, none; `draft`, `draft-rule`'s text only, for the person to raise, with the line in
   their context file meanwhile; `pr` (the default), as follows. For one that would serve the
   whole team (not one person's taste), `bash "$P" draft-rule <basis> <value>` drafts a team rule
   as a pull request body: reword its rule line in the team's terms first. Its `target:` is the
   team's rules file (`crew.team_rules` in the team's settings, a path in the coordinator root's
   repo). Show the draft; on the person's yes, open it as a draft PR to that repo from a fresh
   worktree off its trunk (never the main checkout), adding the rule line to that file.
   `target: none` under `pr`: offer the draft as an issue in that repo instead. The team accepts
   or rejects it in review; nothing becomes a team rule without that.

These lines and drafts never go into the retro comment or the filed findings: the person's
replies are theirs, and the draft carries none of them verbatim. The draft's question and picked
columns are the worker's own ask text: before showing it, scrub them as step 2 says (host names,
home paths, company and people's names, anything from a private repo), since the team's repo may
be public.

## 4. Comment, then close

`bash "$RT" comment <KEY> [<note file>]` posts the retro comment on the ticket: its first line is
`<!-- hi:retro -->` (so a later readout can count retros), then the marker and what was found, or
"no findings". It says on stderr which questions still have no answer: answer them before closing. The note, one to three lines, says what went well or badly in a sentence when that
is worth keeping; leave it out otherwise. It goes through `crew.retro_comment` when the team sets
it (a command that posts the comment file on the ticket, see `lib/retro.sh`), else the tracker set at
the root or for the ticket's clone (`tracker.kind`, or `tracker.commands.comment` for a team's own
script), else the ticket's GitHub issue. A clone on another forge with no tracker set is refused, and
the message names the key to set.

When the ticket stays open after its PR (a live proof, a later stage), the note is not optional: it
has the line `Stays open: waits for <what>`, naming what and who or when.

Then `bash "$C" close <KEY>`; it warns when a ticket is closed without a retro. On a GitHub issue that
stays open it takes off the label for work in progress (`tracker.statuses`' active ones, else
`in-progress`), unless another worker has the issue, and says so. Then give the issue the label the
team's process has for what it waits for, when it has one, so that it stays on some list.

Tell the person in one or two lines: the ticket, the findings and where they went, or that there
were none.
