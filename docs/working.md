# Working with highness

How ticket workers run, what the watch does, what waits for you, and what goes by itself. Settings are in [configuration.md](configuration.md).

## First run

1. Install the plugins above (`hi` and `hi-crew` at least; `hi-guard` is recommended), in the Claude
   Code profile Orca starts its agents under.
2. In a new session, from the repo you will start tickets in: `/hi-crew:setup`. It checks the machine
   (jq, Orca and its orchestration, the launcher, that every Claude profile Orca uses loads each
   highness plugin once, stale project pins of them and live ones at another version than the user
   install, the hi-crew watch), your config (`crew.agent`, `crew.model`,
   `crew.effort`, `crew.small`, `session.language`, a repo overlay) and the repo
   (an Orca project, plus the repo-setup rows), and proposes one fix per gap. Some steps are yours in
   the Orca window; it gives them.
3. `/hi-crew:start <KEY>`. A key is letters, digits, `.`, `_` and `-` only (`[A-Za-z0-9._-]`), not
   starting with a dot: `repo-24` works, `repo#24` does not.

## For a team

Add the marketplace and the plugins to the repo's `.claude/settings.json` (`extraKnownMarketplaces` and
`enabledPlugins`). What the team shares (its tracker, its process, who decides what) goes to
`.claude/highness.json` in the repo; each person's own settings stay in their own file. See
[Configuration](configuration.md).

## Autostart (opt-in)

The watch can start tickets on its own: every 10 minutes it starts ready tickets that carry a label,
oldest first, into free slots. It is off by default, and every key is read from your own config
only, since it runs a command and starts agents:

```json
{"crew": {"autostart": {
  "enabled": true,
  "root": "~/work/team-workspace",
  "candidates": "my-tracker-query --label {{LABEL}} --json",
  "label": "auto",
  "max_active": 3
}}}
```

- `root`: the coordinator's git root. The team's `crew` settings are read there, the candidates
  command runs there, and workers start in it unless a ticket names a repo.
- `candidates`: prints one JSON object per ready ticket, `{"key", "title", "url", "repo"?, "created"?}`.
  Unset, it asks the root's tracker (below) for its ready tickets with the label, or, with no
  tracker configured, lists the root's GitHub issues with the label. Other keys: `repo`, `base`, `run`.
  `bash crew.sh` lists them all.
  A labelled ticket your command knows cannot start here, such as one in a repo it does not cover, is
  better printed with a reason than left out: add `"skip": "<why>"` to its object. It is never
  started, and the pulse says "autostart skips <KEY>: <why>" until the label or the cause is gone.
- Workers join the Run of the coordinator session that last asked for its Run on this machine, so
  their questions go there. With no such session, nothing starts. `run` names one Run for all of
  them instead: give autostart a tab of its own, and the workers it starts do not land in a session
  on another matter. The pulse marks that Run and never takes it unasked.
- **Moving to a fresh session.** Open one and run `/hi-crew:pulse`: it shows which sessions
  coordinate which tickets, takes over the Run of a closed one by itself when it is the only one,
  and asks otherwise. `crew.sh run --take <run>` is the same by hand, `crew.sh runs` the table. The
  old session does not take the Run back: its next command is refused and says where the Run went.
- A slot is busy while a worker is working: it has not reported on its current round. A worker
  that reported and waits on people (review, merge) holds no slot, so it does not block tickets
  that wait only for one; woken for a new round, it holds one again, and several woken at once can
  pass the limit for a while (nothing new starts meanwhile). A merged PR frees the slot even when
  the ticket stays open.
- Each ticket is tried once (`autostart/tried/<KEY>` in the state dir). One line per start or skip
  goes to `autostart/log`. `crew.sh autostart --dry-run` shows what it would do.
- One pass runs at a time, apart from the look that began it, so a start that hangs holds nothing else
  of the watch and is never cut off. After 30 minutes another pass goes on without it.
- **The lock.** Right after a worker starts, before it reads the ticket, the watch takes the ticket
  (`crew.sh take`), so another machine's autostart or a session told to take it sees it taken.
  With a tracker configured, the default moves it to `active` and comments
  `<crew.marker> hi-crew took this ticket for workspace <name>, dispatch <id>.`, a fixed prefix
  a team's own take step can check. With no tracker, a ticket in GitHub Issues gets the same comment
  and the label `in-progress` (or the one `tracker.statuses` maps to `active`), which is what
  another machine's autostart goes by; `crew.sh close` takes the label off. The worker still does the
  rest of your team's take step there. In a repo without that label, or where you may not set it, only
  the comment is posted: it tells people, but does not hold another machine back. Two machines that take a
  ticket at the same moment read it back after their comments: the first comment has the ticket, and the other
  stops its worker and says so there (with your own command, below, nothing is read back). `take` sets your own command instead (`{{KEY}}`,
  `{{WORKSPACE}}`, `{{DISPATCH}}`, `{{ROOT}}`, `{{MARKER}}` (the comment's text), `{{TRACKER}}`);
  `false` turns the take off. A ticket no longer ready by then, or a take that fails, stops the
  worker and leaves the ticket as it was; the pulse says so (with no tracker, a GitHub issue that
  cannot be read or written only warns). With a tracker or your own command, the worker's spec says
  the ticket is already taken. `/hi-crew:start` takes the ticket the same way, except that
  the default take also takes your own ticket already in progress, and one in progress under
  someone else is refused before the worker starts (`crew.sh take --check`). Your own command,
  when set, still decides for your own tickets. A worker that stops later
  without reporting keeps the lock: releasing it is your call, from the pulse.

**Usage check.** Before it starts anything, the watch asks `lib/budget.sh` whether the account
Orca launches agents on may spend. You keep a reserve of each plan window for your own sessions,
and it shrinks as the window nears its reset — a leftover about to reset is lost anyway:

    agents may run while  used% < 100 - reserve × (time left / window length)

The reserve is `crew.budget.five_hour_reserve` and `crew.budget.seven_day_reserve` in your own
config, 15 by default: a fresh 5-hour window lets agents reach 85%, one with an hour left 97%.
The default was 50 before (highness#604); to keep that, set both keys to 50.
The figures come live from the plan's usage endpoint (no tokens spent, every machine on the account
counted). A manual `/hi-crew:start` never holds.

When no figure can be read, one autostarted worker per account goes on: the first to make a tool call.
The others pause at their next tool call until a figure can be read. Once that worker has made no call for
half an hour (it ended, or waits for you), a paused worker takes its place; when none is paused, a new one
starts, and when the paused ones cannot go on either, a new one starts after an hour. With no worker busy at
all, a new one starts at once. `crew.budget.on_unknown` in your own config changes that: `"hold"`
pauses every worker, `"go"` none. Jobs of the queue (`jobs.sh`) wait for a figure unless it is `"go"`.

`budget.sh accounts` says where every account of yours stands, one line each: how many points agents may
still spend of each window (a point is 1% of it), or why they stand and until when.

**Giving the agents your share for a while.** Say "I am off till eight, spend it all" to any session
with hi-crew; add "the week too" to have the 7-day window spent as well. (The skill is
`/hi-crew:limits`; it runs `budget.sh open 8:00`, the next 8:00 on your clock, with `--week` for the
week.) Until then your reserve is 0 in a window that resets by eight. In one that resets later, the time left in the formula is
counted from eight: with the default 15, a 5-hour window that resets at ten lets agents reach
100 - 15 × 2/5 = 94%. The 7-day window follows the same rule unless you said "the week too",
so it usually keeps a part for you.

It always has an end, at most 7 days away, and then the usual reserve is back by itself. Say "I am
back" (`budget.sh close`) to end it sooner. Either way, autostarted agents over that reserve pause at
a tool call, within about ten minutes. It works on this machine only, for every account. What agents
spent by then is gone, so you may come back to a window with nothing left.

While the limits are open, and in the ten minutes after, a running agent can reach 100% before the
pause does. With extra usage turned on in your Claude account, what it spends past that is paid for
on top of the plan.

**Account health.** `lib/account-health.sh` (in hi and hi-crew) tells whether an account can run
at all: `ok`, `limited` (a window spent), `dead` (payment past due, disabled, logged out) or
`unknown`. It reads the usage endpoint first. With no figures — a 401, and also a 429, which the
endpoint answers both for an account whose token needs a refresh and for one whose payment is
past due — it runs one tiny `claude -p`, which refreshes the token, and reads again once. A probe
that fails says why, and that line decides. `claude auth status` cannot tell: it says logged in
for a past-due account. The budget holds a dead account whatever its cache says, `budget.sh
rooms` never lists one, and `account.sh select` refuses a dead or limited account (`--force`
overrides). `bash lib/budget.sh check` prints the verdict. Other launchers of background agents can call
it the same way: exit 0 is go, 1 is hold.

The account is the one Orca launches agents on (`crew.sh account` prints it): Orca's active Claude
account; with none, the profile home `claude-profiles/selected-host` in Orca's data dir names; else
`crew.budget.config_dir` in your own config; else the profile home whose statusline cache is the
freshest. A hold that lasts over an hour shows in `/hi-crew:pulse` as
"autostart held <N> h: <reason>" (`crew.sh held`).

**Several accounts.** With more than one Claude account in Orca, the usage check above is made for each of them.
Every ten minutes or so the watch looks, and picks the account of each worker that autostart starts. An account is
free when both its windows are under the line of the formula above. Of the free ones a new worker gets the one whose
7-day window resets first, so that what is about to reset is spent first. The watch never changes the account
selected in Orca. Your own sessions, and workers you started by hand, stay where they are; one that reaches 100% of
the plan waits there for the reset.

An autostarted worker whose account is over the line, or that Claude stopped at 100% of the plan, pauses, and the
watch's next look moves it to a free account, once an hour at most, and not while a question it asked is open.
One that was lost comes back the same way:

- **The same organization:** in the same workspace, with its whole chat. Such an account goes before one of another
  organization, even one that resets sooner.
- **Another organization, only if you allow it for that repository:** a new worker goes on in the same workspace, on
  the same branch and pull request. Files not committed yet stay there and it is told of them. The old chat is not
  passed on, so what was only in it is lost to the new worker.

To allow it, name the account by its email or its organization's id in your own `~/.config/highness/config.json`,
beside what is there:

    {"repos": {"acme/app": {"crew": {"accounts": ["me@other.example"]}}}}

A list committed in the repository does not count. With no list, a worker already started stays in the organization
its chat belongs to, and a new one starts in the organization of the account selected in Orca; when no account of it
is free, they wait.

All of this needs Orca's permission setting for Claude to be full access, and python3 to read that setting.
Otherwise every worker runs on the selected account alone and waits there.
`budget.sh rooms` lists the free accounts, best first.

**Moving sessions to another account.** After `orca account select`, sessions that are already
running stay on the old account. `/hi-crew:account` (`lib/account.sh move` in hi) moves them: the
coordinator, the workers and your other work sessions. It waits until each session is idle, then
types `/exit` into its Orca pane and `claude --resume <its session> <its flags>`. Orca's pane shell
starts that line on the selected account, and every account reads the same transcripts. The pane
keeps its terminal handle, so the coordinator keeps its Run. A worker's Dispatch is failed by Orca
when its Claude exits; `crew.sh resume <KEY>` gives the moved worker a new one in the same pane,
with its chat. A session
mid-turn is never interrupted: it moves once idle, or is reported `busy` when the wait runs out.
A pane on a question only you may answer (the session belongs to another account, folder trust) is
reported as `dialog` and never typed into. The folder trust you already gave moves with the session.
The session that runs the move goes last, in the background, after its turn. claude.ai connectors
belong to the account. Each one the new account lacks is named in the report. The session itself is
not told, so tell it when its task needs one. A move to another organization makes each session's
first turn slower and dearer, because Claude cannot reuse thinking written under another
organization.

**To another organization, history is not copied by default.** Moving a session there would put its
whole chat where that organization can read it. So a worker is not moved: it is stopped, and a new one
starts in its workspace, on its branch and pull request, told what is pushed, not pushed and not
committed (`crew.sh resume <KEY> --replace`). If the stop is not certain, nothing starts. For any other
session you are asked: copy it (`--copy`), start a new one in its pane from a summary written under the
old account (`--fresh`), or leave it. An organization Orca does not name counts as another.
`account.sh move --dry-run` shows which sessions that concerns. A lost worker follows the same rule: its
chat is reopened only on an account of the organization it ran under, else a new worker starts.

**Switch with Orca's restart off.** Orca can restart the sessions itself on a switch, but it does
so in a new pane with a new terminal handle: the chat survives, and a worker's Dispatch is lost.
With workers running, set Orca's Settings → Accounts → "When you switch accounts while Claude is
running in terminals" to **Never restart**, then switch and run `/hi-crew:account`. Under "Ask" a
switch in the status bar shows a dialog where you can untick the workers, but a switch from the
CLI restarts everything with no dialog, so `/hi-crew:account` (`account.sh select`)
refuses to switch unless the setting is Never restart. `/hi-crew:setup` shows the setting as the
`account-switch` row.

**Pausing a running worker.** Each watch pass also writes the verdict for the account as a flag
(`<config dir>/highness-hold`, `lib/hold.sh pass`). While it is there, an autostarted worker's next
tool call ends its turn: the session stays open and idle, its work in the tree as it was. When the
account is back under its line, the watch types "continue" into exactly the sessions it stopped. Your
own sessions are never stopped: the hook acts only on a session the autostart launched (a hi-crew
record with `autostart: true` for its directory, or a session started with
`wt.sh dispatch --pretool "bash <…>/lib/hold.sh hook --worker"`). `bash lib/hold.sh held` lists the
stopped ones. The flag names the config dir it was written for; a copy of it in another one (a new
Orca profile home can get one) is removed and stops no one.

The pause is a hook of the hi-crew plugin, so it works only where the worker's Claude profile loads
hi-crew. Before each start autostart asks that (`crew.sh loads <repo>`). Where the answer is no, or
cannot be had, it starts nothing, keeps the ticket's one try, and the log and the pulse say why.
`/hi-crew:setup` enables hi-crew at user scope in every profile Orca uses.

When the endpoint cannot be reached, the figures your statusline keeps are used while they are
fresh (`crew.budget.cache_max_age_min`, 30). For that, add one line to your statusline command,
which gets the session JSON on stdin:

```sh
printf '%s' "$input" | bash <marketplace clone>/plugins/hi-crew/lib/crew.sh usage-save
```

Known gaps:
- The usage endpoint is not documented; a change in its shape reads as unknown, and one worker goes on.
- A worker is paused at its next tool call, not mid-call, and only as often as the watch runs: a
  worker can spend past the line for up to one watch interval.
- Taking over an autostarted hi-crew worker's session by hand does not exempt it from the pause
  (the hook knows it by its directory).
- Orca has no account choice of its own for a start, so for an account that is not the selected one highness opens
  the worker's pane itself and gives Orca's Dispatch to it.

**A worker the plan's own limit stopped.** A worker that reaches 100% in the middle of a turn is stopped by Claude
Code, not by the pause. Once that limit has reset, the next pass of the watch (every ten minutes) tells it to
continue, once, and tells its coordinator; an autostarted one may go on earlier on another account (above). This goes for every ticket worker, autostarted or not. It does not touch
your own sessions, nor a worker with an open question to you or a dialog on its screen, nor the others left alone
after a sleep (below).

## After the computer sleeps

Sleep can end a worker's turn with Claude Code's "Your computer went to sleep mid-response" error.
The session is intact, but it stays idle. The next watch pass tells such a worker to continue, once
per error, and tells its coordinator. It leaves alone a worker that went on by itself, has an open
question or dialog, or is paused by the budget, and any worker idle for another reason. It reads the
error from the session's transcript, so it works for workers that do not load hi-crew. When the computer or
Orca was also restarted, it waits for a live terminal to hold the worker's Run, as below.

## After a restart

A worker may end its turn while a command, a monitor or a subagent it started still runs in the background.
A restart of the computer or of Orca kills that task; Orca brings the session back, and Claude Code only
notes in it that the task did not finish. The next watch pass tells such a worker, once, that no result will
come and to go on, and leaves alone the same workers as after a sleep. It speaks from the terminal that holds
the worker's Run, so it waits until a session, or with `crew.unattended` the watch's own tab, holds it again.

## When a worker is lost

A worker whose process or terminal host dies leaves its ticket standing. The watch resumes it without
asking, once per loss, as `crew.sh resume <KEY>` does: its own session with its chat when that can be
found, else a new worker in its workspace. It acts five to fifteen minutes after the loss, while the
plan's budget lets a start through, and only while the session that coordinates the worker's Run is
open, from whose terminal it speaks.

It leaves alone a worker that reported, waits on an answer from you or is paused by the budget, one
whose tab you closed or that was stopped through Orca (`/exit` in its pane looks like a crash, so
that one comes back), and a ticket whose goal is parked or whose PR was
closed without a merge or cannot be read. One whose PR merged before it reported comes back to finish its
checks. A question it had open is given to the coordinator again, once. You hear of a loss only when the resume refused, when it needs an
answer that is yours (whose account the session is, folder trust), or when the ticket was lost again
within an hour of a resume.

## After the merge

By default a coordinator chat settles a merged ticket: it closes the facts and offers to remove the
workspace. With this in your own config the watch does it, with no chat open:

```json
{"crew": {"close_out": true}}
```

Within two passes of the merge and the worker's report, the watch closes the GitHub issue when the pull
request closes it and the merge did not, and nobody opened it again. It takes the label for work in
progress off, removes the workspace as `crew.sh release` does, never by force, tells the coordinator once
what it did with the worker's whole report, and closes the facts. With no chat open that message waits
in `crew.sh events`. A pass that is cut off is finished by the next one.

- **The workspace stays and is named** when it is dirty or unpushed, when another session or another
  open ticket is in it, or when it could not be removed at three passes.
- **The issue stays open** when its pull request only refers to it (`Refs`). A ticket in Jira or YouTrack
  is never moved.
- **Left as it is:** a ticket whose worker has not reported (it is resumed, above) or reported a failure,
  and one with an unanswered question, an answer not delivered or a prepared step not run, told once.

Only your own file turns it on: a repo's file cannot.

## What waits for you

By default a worker's question lives in Orca's mail until a coordinator chat shows it to you. With this in
your own config, what waits for you is also kept as files, listed in one place:

```json
{"crew": {"inbox": true}}
```

Five things become items: a worker's question, a step prepared for your yes, what a final report leaves
you, a finding about the work, and begun work past its due (below). Each is written before anyone is told of it, reads without the chat it came from, says
whether it can be undone and what it rests on; one that lacks this is turned back to the worker with what is
missing. No item brings a desktop notification: the count in your status line (below) is what tells you.

```sh
crew.sh inbox                       # what waits in this place of work, by folder: to sign, to talk over
crew.sh inbox show <id>             # one item whole, and the command that answers it
crew.sh inbox answer <id> <file>    # your answer, from any session
crew.sh inbox answer <id> --add <file>   # a further word on what you answered; the answer stands
crew.sh inbox thread <id>|<KEY>     # the whole exchange, or all of a ticket's, with what became of each message
crew.sh inbox done                  # the week's decisions and changes made without you, each with its way back
crew.sh inbox move <id> talk|sign   # the other folder
crew.sh inbox seen <id>             # you have read what a report left
crew.sh inbox settled <id> '<how>'  # you answered in the worker's own chat, or said no to a step
```

With `session.language` set in your own file, workers write all of this in your language, in plain words. Add
`--for-person` to `inbox`, `inbox --count`, `inbox show` or `inbox thread` and the words around it, with what the watch writes itself,
come in it too. Without the flag they are English whatever the language, so a script has one form to read. Highness
ships those words for Russian; another language is one more file, `lib/words/<language>.json`, and until it is there
they stay English. Tickets, pull requests and messages between agents are not touched.

Each item opens, under its title, with one plain sentence: what it is, and what your answer or the news changes. An agent that
leaves it out is refused and told what to add; what the watch writes gets it from the script. With
`--for-person` the list has it under each item too. An item kept before 0.1.183 has none.

`/hi-crew:inbox` ("what waits for me") goes through them in any session: it reads the ticket, says first where it
disagrees with the recommendation, and takes your word. The answer is kept, then mailed to the ticket's current worker,
whichever session started it and whether or not that one is open; a worker that was lost gets it once it is resumed, and
is not resumed as if it had asked nothing. The first answer stands: a second session is shown it. A yes to a step that
cannot be undone counts only as your own last words in that session, after it showed you the step; the script checks
the transcript. A question may not offer such a thing as an option at all.

What you say goes to the ticket, not to a session: a busy worker gets it when it can take it, an idle one is woken, a
finished one gets a new round, and for one that is gone it waits for the next. It arrives once. What no worker has after
an hour (`HI_MESSAGE_STUCK`, in minutes), or whose ticket was closed first, is listed as what stands still. `inbox thread` shows
each message as delivered or replied to: delivered means only that the worker has it.

**A question looked through first.** With this beside it in your own config, no worker's question comes to you raw:

```json
{"crew": {"inbox": true, "assistant": true}}
```

A fresh agent that only reads takes some minutes over each one: the running agents and what they were told, open tickets and pull
requests, the code, the goal's plan, your past answers and sessions. Then one of three things happens:

- **Work under way covers it:** the question goes there, the asker goes on with the rest, and you are not asked.
  `inbox done` lists it. When that work ends the asker is told, and asks again if it was not answered.
- **It is answered already**, by your past decision, a rule or a check: it comes to be signed, with the answer and the line it
  rests on, found again by a script. A plain yes takes that answer. Nothing is settled without you.
- **It is yours:** it comes with what was found, which options fell away, what speaks against the advice and what is left to decide.
  When the two advices differ, name the option: a plain yes is refused.

What cannot be undone and what your list keeps for you is never called answered. A question nobody could look through within
45 minutes (no room in the plan, a crash) comes as it was asked and says so. Prepared steps, reports, and what a worker asks through Orca
alone come as before. For a question of your own session or an open one in a document: `crew.sh consider [--from <document>] <file.json>`. Each
look is one Claude session on your plan; taking the line out turns it off, and what waits then comes as it was asked.

An answer that picks an option lets the worker do that option, and only that, without asking again. Before each change
outside a pull request, and before it merges its own, it writes down what, where, on which answer or which kind of
decision your authority list gives it, what in it left the ticket or the plan, and the exact way back (`crew.sh inbox
did`). It is refused when the list, read at that moment, leaves that kind to you.

`inbox done [--since 7d] [--all]` shows it for one place of work: what left its ticket or plan first, then what was
changed outside a pull request, then the merges counted by goal, with the link of each one your list has the agent merge
and nobody wrote a line about. It shows ten changes at most; when there are more, its first lines say so and how to have agents ask first
(Authority, below). `--all` lists every one. It sees only the pull requests of hi-crew's tickets, and only what
the worker wrote. A worker started before this keeps asking the way it began.

**Begun work past its due** comes by itself: what the search found in a clone, a loose end only you can settle or nobody could
tell about, a reminder put on the register by hand. Each has a recommendation; your answer is that it is over (`done`),
given up (`drop`) or still wanted (`keep`). Several that look given up are one question, and you name those that stay.
At most three are open for a place of work, and three are raised in a day. What you leave unanswered for a week goes and may
come back after a week, then two, four and eight; it is never closed for you. What a worker's open question is about
already does not come. Under the list one line, for the whole machine, says how much is open, how much is overdue and
held back, when the clones and the loose ends were last gone through, and what could not be read. No goal is needed for any of it.

An item leaves the list once it is answered, its step has run,
its report is seen or its finding is answered. A closed ticket takes its questions and steps with it; what its report
left stays. For the count in every session, add a line to your statusline command, run in the session's
directory:

```sh
waits=$(bash <marketplace clone>/plugins/hi-crew/lib/crew.sh inbox --count 2>/dev/null)  # e.g. 📥 2 sign 1 talk
```

It prints nothing when nothing waits; `inbox --count --for-person` says it in your language. The place of work is the umbrella above the clone, else the clone's main
checkout. The files stay in the state directory (`~/.local/state/highness/crew/inbox`): their text can be
private. Only your own file turns it on: a repo's file cannot.

## Work with every chat closed

By default a worker belongs to the chat that started it: with that chat closed nothing new starts under it, and what
happens there waits for it. With this in your own config, beside `crew.inbox`, the watch needs no chat:

```json
{"crew": {"unattended": true, "inbox": true, "close_out": true}}
```

For each place of work the watch keeps one tab open in Orca, `highness: holds a Run, safe to close`. It runs no agent and
no prompt, and drops whatever is typed into it; Orca starts and resumes workers only for a live tab, and this is it.
Closed by hand, or left with a bare shell in it by a restart of Orca, it is
opened anew at the next look, with the same Run. The Run `crew.autostart.run` names becomes this one once no chat
has held it for ten minutes; it is never taken from a chat. Tickets started from then on, by the label or from a
chat, go under it, and no news of them goes into a chat: a conversation stays about its own subject. A chat that holds a Run
itself is told of that Run's tickets as before. Two things can be asked for ahead:

- **One word in this chat**, `crew.sh tell <KEY> merged` (say "tell me here when it has merged"): one message when the
  ticket's pull request merges, or when it ends without that; then nothing more.
- **A start that waits**, `crew.sh link <B> <goal> '{"waits_on": ["<A>"]}'` (say "start B once A has merged"), then autostart's
  label on B. The watch starts B once A has merged, with every chat closed, within the same budget, slots and goals as
  any labelled ticket. `<A>` is a ticket key, which needs no pull request yet, or a pull request url. When A ends without
  a merge, or autostart cannot start B by then (no label, a parked goal), that is an item. It needs `crew.autostart.enabled`.

What the watch sees there goes to one of two places:

- **The log alone** (`crew.sh events`): started, resumed, told to continue, reported, merged, closed out.
- **The inbox**, as what stands still: a start that failed, a worker that could not be resumed, was lost twice, says it is
  stuck or stopped with nothing said, a dialog, a call open too long, a pull request that cannot be read or was closed
  unmerged, people's words or an approval, a close-out that could not finish, a step whose outcome is not known. One item
  for each cause; it goes away by itself when the cause does, and `crew.sh inbox seen <id>` puts it away before that.

With `close_out` on, a ticket that ends with no pull request ("already done", "stopped", an investigation) is closed out
too, once its forge says there is none. Its workspace goes only when clean and holding no commit the trunk lacks. Its
issue is never closed: with nothing said on it about what it waits for, that is an item.

`crew.sh inbox --count` then also says when the watch itself stopped looking (three looks missed): `the watch is silent for 45 min`.

The way back: take the setting out. The tab is closed at the next look, new tickets go under the chat as before, and
`crew.sh run --take <run>` (`crew.sh runs` lists them) gives a session the Run the watch held.

## When everything stops at once

Orca reopens the coordinator's tab with its chat, and a hook gives that session its Run back in the new
terminal; its workers then come back as above. If its last turn was cut off, or you had typed a message it
never read, it is woken with that and goes on; a step that needs your yes it asks you again. Otherwise it stays idle and spends nothing.

If the session does not come back within half an hour, the watch tells another open coordinator which Run it
was and what is left. That Run is taken only on your word (`crew.sh run --take <run>`).

## Is the watch alive?

Every watch pass first runs the rise check (what rose to you, hi's
`register.sh rises`) and stamps its time. One more line in your statusline command shows the stamp's
age in every session, dim, or red once it is older than `crew.rise_check.stale_min` minutes (30:
three passes of the default 10-minute watch; set it when your watch runs on another schedule):

```sh
rise=$(bash <marketplace clone>/plugins/hi-crew/lib/rise-check.sh status 2>/dev/null)  # e.g. 👁  4m
```

The same line shows how much parallel work runs, as of the watch's last look: busy worker slots
over `crew.autostart.max_active` (3 by default; counted whether autostart is on or not), and `+1`
while a recurring job runs, e.g. `👁  4m ⚙️ 2/3+1`. A slot is busy while a ticket's worker works:
its PR is not merged or closed and it has not reported. The ⚙️ part is dropped once older than the
same `stale_min`, so an old count never reads as a live one.

It is one `bash` and starts nothing more on the steady path (bash 4.2 or later), prints nothing on a box where no
watch ever ran, and its output carries real ANSI bytes, so print it with `%s`. Two facts also come
as a desktop notification (`notify-send`, else `osascript`), each once per occurrence: the stamp
gone stale (sent by the first status line that sees it, so only while a session is open; it gives the
command that reinstalls the watch, and names its script when that file is gone), and a
direction whose last report says `past_bar` (sent by the watch).

A watch installed from a Claude config dir (a plugin install) outlives that dir: when Orca removes the
account it belonged to, the next pass runs hi-crew's copy in `~/.claude` or another Orca profile. With
no copy left, the run's output in Orca's history names the missing script. A watch installed before
0.1.107 gets this after one `crew.sh watch-install` (`/hi-crew:setup` shows it as `stale`).

## Setup faults

`/hi-crew:pulse` also shows what is wrong with the setup, in plain words, and runs the fix on your yes: a
watch an older highness installed, a plugin loaded twice, Orca's orchestration turned off. It reads the
rows `/hi-crew:setup` reads (`lib/setup-check.sh rows`), and each fix is the row's own text in
`lib/setup-rows.md`. Your no is kept, per machine in the state dir or where the row's setting has its own
place, and holds until the cause changes; a release alone does not ask again.

If you never open the pulse, a session tells you once (a `SessionStart` hook in `hi`, `hi-space` and
`hi-crew`), and only of what stops work or a protection; recommendations stay in the pulse. The hook reads
the last saved result and starts the next check in the background, so the start waits only for a
file to be read (about 0.05 s), and a fault is told at the start after the one that found it. Headless sessions
and workers say nothing.

Claude Code may update the plugins up to ten minutes after your first message, and an open session keeps
the copy it started with. A `FileChanged` hook then shows one line in that tab, and the pulse says it too:
type `/reload-plugins`, or reopen the tab. Working from links to a checkout, there is nothing to say.

## Recurring background jobs

Jobs that recur (a nightly memory pass, a weekly digest) share one queue, `lib/jobs.sh`, instead
of a timer each. A job runs once its interval has passed since its last done run, as in anacron,
and only while the budget line allows it. You declare jobs in your own config file. A repo's file
cannot add one, because a job runs a command. The commands below are run in the `hi-crew` plugin's directory;
`highness jobs <the same words>` does the same from anywhere:

```sh
bash lib/jobs.sh add weekly-digest '{"run": "bash ~/jobs/digest.sh", "every": "weekly"}'
bash lib/jobs.sh add memory-pass '{"run": "bash ~/jobs/memory.sh", "every": "daily", "size": "long",
  "check": "git -C ~/notes fetch -q && git -C ~/notes log -1 --format=%ct origin/main",
  "repair": {"repo": "<owner/repo>", "labels": ["<your autostart label>"]},
  "needed": {"count": "bash ~/jobs/notes-read.sh", "floor": 4, "on": "2027-03-01"}}'
```

**Done means the result is there.** `check` is a command you write. It prints when the job's result last appeared, asked of
a source the job cannot make up: the merge on the remote, the newest backup.

- It prints epoch seconds, or a time with its zone: the next run is counted from that time.
- It prints nothing: there never was a result.
- It exits with anything but 0: the source could not be read. That is neither done nor failed; it is asked again within
  the hour, and the job is not run again for it before its next time.

A run that ends well and leaves no result shows as `overdue`, like one that failed, stopped or never started, and is tried
again at its next time. So a job that may have nothing to do must leave a trace at that source even then, a dated note or an
empty commit: else a quiet night reads as a failure. A job with no `check` is done when it exits 0. `highness jobs check <name>` tries a check and changes nothing.

**A failure goes to an agent first.** With `repair`, a failure becomes one ticket, however many runs fail until the result is
there again. It goes to `repo` (else where the job's `dir`, the directory it runs in, keeps its tickets), with your `labels`
and on the project board you name in `board`. Give it the label your autostart takes and a worker
starts on it by itself. The ticket holds no output of the run, which may be private: `highness jobs failure <name>` shows
it on that machine. The job goes on at its usual times meanwhile, unless `"rerun": false` says a second run could do harm.
Once the ticket is closed it runs again at its next chance.

You hear of it when two periods and up to three hours have passed since the last result: for a daily job that failed on Monday, on Tuesday. Your inbox
then gets one item with what stands in the way, and it goes when the result is there; where `crew.inbox` is off, the pulse has
it. With no `repair`, a failed run is in the pulse at once.
A run held back by the plan's limits is no failure, and a machine that slept gets three hours to catch up.

**"Is it still needed?"** `needed` has a date (`on`), a command that prints how often the job was really used since
`$HI_JOB_SINCE` (epoch), and a `floor`. On the date, at the floor or above, the date moves on by `needed.every` (30 days) and
you hear nothing. Below it, or with no `count` or `floor` (both may be left out), you are asked once, with the count and
what the runs cost. The job goes on until you answer, in the inbox (`/hi-crew:inbox`), or in the pulse where `crew.inbox` is off.
Your answer is carried out by itself:

- keep: it goes on, and the date moves on.
- narrow: it goes on, and an agent gets a ticket with your words, where `repair` says. With no `repair` it is refused.
- drop: the job is out of your file, and nothing runs or misses it any more. `highness jobs remove <name>` does that at any time.

**A system timer's work** (a backup, a sync) is watched the same way: an entry with a `check` and no `run`. The queue never
starts it. To be asked whether it is needed it must have a `stop`, the command that ends it, which drop runs:

```sh
bash lib/jobs.sh add backup '{"check": "bash ~/backup/newest.sh", "every": "daily", "stop": "systemctl --user disable --now backup.timer",
  "needed": {"on": "2027-03-01"}}'
```

Each job is a recurring job in the register too, under its own name, and so are the watch and the coordinator
(`hi-crew-watch`, `coordinator`). A timer can also report its exit through an `ExecStopPost=` line (`reference/job.md`).

Each watch pass runs `jobs.sh tick`. On a box without the watch, one timer can run it instead. A
tick:

1. Looks at every job as above, then lists the due ones.
2. Keeps those in their hours. `when` sets the hours (`"1-6"`, `"22-2"`). `"off"` means
   `crew.queue.off_hours` (`"1-6"` unless you set it), and a long job defaults to it. A job overdue by a full
   interval runs at any hour.
3. Orders them by how late they are, counted in their own periods.
4. Starts the first one that fits, detached. Nothing else starts while it runs.

A job fits when:
- Both plan windows are under the line, the same check as above. Near a reset the 5-hour line
  rises, so a short job can use a window's leftover, but only while the 7-day window allows it.
- For a long job, also: no 5-hour window is running, or at least `crew.queue.long_window_left_min`
  (240) minutes of it are left. A long run then cannot spill into the fresh window you are about
  to use.

What the queue gives a job:
- `CLAUDE_CONFIG_DIR`: the account it measured (`config_dir`, else the one autostart checks).
- `HI_HOLD_HOOK`: the PreToolUse hook line for the job's `claude --settings`, so the budget line
  also stops it mid-run.

What the job's exit code means:
- 0: done; for a job with a `check`, only when that finds the result, else tried again at its next time.
- 75: not done, try again at the next tick (a lock, a stop at the line, a gate of its own).
- Any other code: failed, retried after `retry` (default 1h); with a `repair`, at its next time.

**Removed on 2026-12-27** (highness#603), and what to do if you used it. `priority`: no longer read, and harmless in your file;
the job that is latest by its own period goes first. Hours learned from your prompts: set `crew.queue.off_hours` if 1 to 6 at night does not suit you. The list of recommended jobs, which
held only the sweep: a sweep you have goes on as it is, and "The sweep" below has the command that adds one.

`jobs.sh list` shows each job's state. `jobs.sh runs` shows each run with the used % of both
windows before and after it.

A held job's marker (`via: job`) is never typed into by the resume. The job reads the marker to
learn it was stopped, and the queue clears it after the run. A job that ran longer than
`crew.queue.max_run_hours` (6) no longer blocks the queue, because its pid may belong to another
process by then.

**No daily cap on the agents' weekly share.** The stage-1 spend that led to this call is in
highness#37. `jobs.sh runs` records each job's own spend. Revisit the cap if the queue's jobs pass
about a seventh of the agents' weekly share in a day, which is about 12 points at the default
reserve of 15.

## Corrections and loose ends

Off by default. `"turns": {"enabled": true}` in your own config turns on a reader over the Claude
Code sessions on this machine (`lib/turns.sh`). Once a session has been quiet for
`turns.quiet_minutes` (30), one model call with no tools reads what is new in it and keeps two
things that would otherwise be lost:

- your corrections of the agents, in your own words, as `feedback` records in the log;
- loose ends, as pointers to work under the live goal they serve, else in the inbox, where
  `/hi-crew:pulse` shows them.

The Stop hook and the watch start it, one run at a time, at most `turns.max_sessions` (5) calls in
a run, on `turns.model` (`sonnet`). It starts from the moment it is turned on.
`bash lib/turns.sh rescan --days N` goes back; a call over a whole long session cost about
$0.06–0.13 at API prices when measured, and the plan's budget line does not hold it back, so
start with a small N. A worker's session is read only when you typed into it yourself. Each call leaves
a line in `<state>/turns/parts.jsonl`: what came of it and what it cost. All `turns` keys are read
from your own config only.

A loose end keeps the tickets and PRs its title names as `refs`, in full (`owner/repo#12`), and leaves
once they are all closed. One already closed or merged when it is written is left out: "check it after
#12" is work that starts there.

## Findings about the work

Work can leave its plan for days with nobody noticing. Two things look for that. The reader above (so only
with `turns.enabled`) compares each quiet session with the plans of the goals at work and with your answers
of the last 30 days: work, or a newer decision, against one of them with no note. The hi-crew watch, with
no model, looks for a goal that missed two reports in a row and for three or more open tickets under one goal
of which none moved for three days.

Each finding is one line with a proposed fix. At most one a day comes by itself, to the open session that
coordinates the goal's tickets, else to the one that holds autostart's Run; with neither open it waits in
`/hi-crew:pulse`, which shows every open one. Say yes or no: nothing changes without your yes, and one you
declined comes back only when the plan's words change or you decide anew. Four weeks after its first
finding, a kind you accept less than half the time turns itself off (`crew.sh findings on <kind>` turns it
back on). `crew.sh findings list` shows them all.

## Finished workspaces go by themselves

`highness wt sweep` removes every workspace of the repo whose work has landed, whatever it was made for, on Orca
or plain git; `--all` goes over every repo known on the machine, `--dry-run` only lists what would go and why.
It never uses force, and a workspace stays whenever something in it could be lost or cannot be told: uncommitted or
unlanded work, a file git ignores that nothing can make again, a session or a process in it, a worker that may come
back to it. One with nothing done in it stays until it has stood a day untouched and its ticket, if any, is done.

Before a removal the repo's own teardown runs (`.worktree/teardown.sh` and the like); when it fails, the workspace
stays and its row says so. On Orca the archive hook runs after it, so a teardown must bear a second run.

By itself it runs only when your own file (`~/.config/highness/config.json`) says so; a repo's file never turns it on.
Look at the list first: `highness wt sweep --all --dry-run`.

```json
{"workspaces": {"auto_remove": true}}
```

The hi-crew watch then runs it about once an hour. Without Orca, one timer does (cron, systemd):
`highness wt sweep --timer`. On a machine with Orca, a timer whose `PATH` lacks Orca's CLI removes nothing.
Under Git Bash on Windows nothing is removed: it cannot see which Windows programs work in a folder. What went is in `~/.local/state/highness/workspaces/removed.tsv`, with each branch and commit.

## Begun work is found by itself

A branch you left in a clone, changes you never committed, a pull request nobody finished: `highness wt begun --all`
looks for them in every repo known on the machine, and gives each an entry of the register once nothing of it has moved
for three days. It asks no model, fetches nothing, and changes nothing in a clone: no commit, no deletion. Work that a
ticket's worker or another entry already holds is left to it.

```sh
highness wt begun --all --dry-run   # what it would add, and what it cannot read
highness wt begun --list            # the open ones
highness wt begun --drop <id>       # you give one up: its entry goes, the branch stays
```

An entry leaves when its work lands, when its branch is deleted, or when you give it up. What you gave up comes back
only with something new on it. When the forge does not answer or a clone has no `origin/HEAD`, nothing is added or closed on a guess, and the output says
which clone was not read. Stashes, and branches that exist only on the remote, are not looked at.

It runs once a day by itself when your own file (`~/.config/highness/config.json`) says so; a repo's file never turns it on:

```json
{"begun": {"enabled": true}}
```

The hi-crew watch then starts it, and `/hi-crew:pulse` shows one line: how many pieces lie there, what could not be
read, and whether the search has stopped. Without the watch, a timer can run `highness wt begun --timer`.

## The sweep

`highness sweep run` (`lib/sweep.sh`) goes through a project's loose ends that name no ticket, and its open GitHub
tickets titled "check the first run of ...". It is off until you add it as a job:

```sh
bash lib/jobs.sh add sweep '{"run": "\"${HIGHNESS_BIN_DIR:-$HOME/.local/bin}/highness\" sweep run", "every": "weekly", "size": "long", "retry": "12h", "dir": "<project dir>"}'
```

It spends your plan at each run (a first pass over 34 items cost $1.38 at API prices). At the end of `run` go `--public` when
a repo of the project is public and it may write there, `--label <L>` and `--project <title>` for the tickets it files, and `--read <dir>`
for logs outside the project. From
an umbrella it covers every clone, less those with a sweep of their own.

| It finds | What happens |
|---|---|
| done, or made pointless | the loose end leaves for the log; the ticket is commented and closed. Only with evidence |
| real work, or a fault | filed as a ticket, where the repo's team keeps them (below). A first-run ticket stays open until a run after the fix goes well |
| an open ticket covers it | the loose end leaves for that ticket |
| only you can settle it | it stays on the register, with what you have to do; when an open ticket carries it, it leaves once that ticket closes |
| not happened yet | it stays for the next pass |
| it cannot tell | it stays; when the next pass cannot tell either and it is 7 days old (`--days`), it comes to your inbox, or, with `crew.inbox` off, goes to the log |

`sweep.sh left` lists what went to the log and why, and `sweep.sh back <id>` returns one, its 7 days
starting again. `highness sweep run --dry-run` in a project says what a pass would do and changes nothing.

The model only judges: it can read files in the project and highness's state and run one lookup command,
and Claude Code refuses it the rest. Texts by people with no rights in a repo are not shown to it. The
script checks each verdict and does every write. Evidence is a line copied from what a lookup returned in
that same pass, found again in the run's record; for a ticket, one for each unticked box, or, with no boxes, for each numbered step or bullet. In a public
repo it files nothing and writes no evidence unless the job's command says `--public`, and never a text that
names a private repo of the project; token-shaped strings, home paths and the machine's name are taken out.

In a repo whose `tracker` is Jira or YouTrack the whole team sees what is filed, so a loose end becomes a ticket
there only when the model called it the team's work, not yours alone, and the context's authority list has
`file-ticket` at `alone` or `veto`. Otherwise it stays on the register with the reason and the title. An open ticket with the same
title is taken instead of a second one. The lines the pass saw as
evidence stay in the register's log. Tickets already there are not gone through. On GitHub the job and its
options are your word, and `file-ticket` is not asked.
It needs a Claude Code with `--restricted` (2.1.355 has it).

## Channels

A chat your agents hear (`lib/channel.sh`, `hi-crew/reference/channel.md`). You give a command that
prints its new messages as JSON lines; where they come from (a bot's database, your own archive, a chat
service's client) is yours. In your own config file:

```json
{"channels": {"team": {"command": "~/bin/team-chat --since {{SINCE}}", "reads": "all"}}}
```

Each watch pass polls it. A message that mentions you wakes the coordinator session within minutes, once;
the rest is read when you open `/hi-crew:pulse`, which shows what matters to your work with its link, and
one line per channel saying what was read and how new the newest message is, so a source that stopped
never looks quiet. `reads` says how much of it a model sees: `mentions` (the default) or `all`.

Messages are read only by a model with no tools, no MCP servers and no hooks. Your sessions get what it
wrote and the links, never the text, and nothing in a message counts as your yes. A poll with no mention
costs no tokens; the pulse's read costs in proportion to what was written since the last one.

## The weekly look

`highness weekly run` (`lib/weekly.sh`) goes once a week over the traces of the work in a project: failed and denied tool
calls in the transcripts, reverts, your corrections. It only proposes, and is off until you add it as a job:

```
bash lib/jobs.sh add weekly '{"run": "\"${HIGHNESS_BIN_DIR:-$HOME/.local/bin}/highness\" weekly run --repo <owner/repo>", "every": "weekly", "size": "long", "dir": "<project dir>"}'
```

- **A fault** seen in two separate pieces of work becomes a GitHub ticket with its count and one small change, five a pass at
  most. Four weeks after it closes the count is run again and commented: helped, did not help (the ticket opens
  again), or unknown. A public repo gets tickets only with `--public`, and never your words.
- **The sheet**: what is worth your time that week, the most important first, each line readable by itself (what is proposed, what it changes for you, what happened, what it risks) with a yes or a
  no: instructions to remove, what would spare you effort, ideas, a mechanism due a second look, a kind of decision to move. No
  number bounds it; a week with nothing says so. What you declined or left unanswered tells the next pass what is not worth it. It is in `/hi-crew:pulse`, and
  in the inbox too with `crew.inbox` on. What you leave unanswered goes with the next sheet; a no does not come back.

`weekly run --dry-run` files and writes nothing; `weekly readout` says what became of it all. At most four model calls a pass:
a dry run over 384 sessions took 5.4 minutes, 1.6 million tokens (most read from cache), $3.81 at API prices. Under the queue it stops at the plan's budget line
and goes on from there.

## The look, measured

Before a worker merges its own change, a fresh agent reads it and names defects (`crew.sh look`, [configuration.md](configuration.md)). That reader can get worse
unseen, when its instructions change or the model behind the name does: it then finds nothing, which looks the same as a change with nothing wrong. `look-trials` shows it past
changes whose defects are known, and counts how many it names. Without this job looks go on as before, and nobody hears of a decline.

It is a job of the queue above (`lib/jobs.sh`), off until you add it. From a clone of highness:

```
bash lib/jobs.sh add look-trials '{"run": "\"${HIGHNESS_BIN_DIR:-$HOME/.local/bin}/highness\" look-trials <clone>/tests/look-trials/cases.json", "every": "daily", "size": "short", "retry": "12h", "dir": "<project dir>"}'
```

`<clone>` is that clone's full path. `<project dir>` is the same directory as in the job of the weekly look (above): its sheet is where a fall is told.

- **When it spends:** the job asks every day, and calls a model only when the reader's instructions or model changed since the last score, or that score is 28 days old.
  A run is two calls for each change of the set and one for the score: 17 for the eight changes here, all changes at once, about three minutes. It does not start
  once your plan is past the budget line, and when the plan has no room or does not say, it asks again the next day.
- **The score** is how many of the known defects were named, and how many defects were named in changes that have none (false alarms). `crew.sh look-trials show` lists every score, and beside each
  how many of the reader's remarks on real changes workers fixed or made a ticket of.
- **A fall** is three known defects fewer than the average since the last fall, or none named at all, or three false alarms more: four runs of the same reader named 10 to 13 of 13. The set then runs once more; when that is a fall too, the weekly sheet gets one line.
- **The set** here is past changes of highness, in `tests/look-trials/`. Another repo can carry its own, a `cases.json` with the text of each ticket in a file beside it:
  `{"cases": [{"commit": "<all 40 digits>", "ticket": "12.md", "known": ["<a defect of it, in a sentence>"]}]}`, with `"known": []` for a clean change. The commit is the whole change, as a squash merge leaves it.
  After any edit the scores start anew: two sets are not compared.

## A ticket's close

`crew.sh close` ends a settled ticket's facts. A GitHub issue that stays open after its pull request (a live proof, a later stage)
says in a comment what it waits for, and `close` takes off its label for work in progress (those `tracker.statuses` maps
to `active`, else `in-progress`), unless another worker has the issue. There is no retro at the close: how the work goes
is looked at once a week (above). The keys it had (`crew.retro_sink`, `crew.retro_comment`, `crew.retro_questions`) are
ignored where a config still sets them.

## Your preferences

highness reads your own store of working preferences; it does not keep one for you. Set
`preferences` in your own config (never a repo's) to a file, a directory (its `*.md` files) or a
list of them, e.g. `"preferences": ["~/notes/how-i-work.md", "~/notes/prefs/"]`. Unset, it is one
file, `~/.config/highness/preferences.md`. A worker's spec names these files (it never copies
their text), so its asks cite them in `leans on:`. `hi-crew/lib/prefs.sh propose <KEY>` turns a ticket's
recorded choices into proposed lines for the file they fit, when you ask for it; a line is shown as a diff and written only on
your yes, and your own sync carries it from there.

A choice you made the same way on several tickets, with none going the other way, shows in
`/hi-crew:pulse` under "preferences to confirm", with its evidence (each ticket, the question,
what you picked over what). It counts the same option name, the same line of your preferences
leaned on, or the same side of a `no rule: <what this option favours> vs <what it gives up>`
trade-off (the picked option's first side is the side taken). On your yes the line is
written (after its diff) to the layer you pick; on a no it is remembered and never proposed again.
The layers are three:

```json
"preferences": [
  "~/notes/how-i-work.md",
  {"context": "~/work/acme", "path": ".me/preferences.md", "authority": "draft"}
]
```

- **Every context:** a plain entry, your store for everything you do.
- **One context:** an entry with `context`, a directory (an umbrella workspace, the coordinator's
  root); it applies there and below, the deepest one winning. Its `path` (relative to it, or
  absolute) is a file of your own: in a team's workspace keep it gitignored, never a path the
  team tracks.
- **The team,** by your `authority` in that context: `write` (you are the team: your line is the
  rule, nothing to promote), `pr` (the default: the rule is drafted and opened as a pull request
  to the team's rules file, `crew.team_rules` in the team's settings, only on your yes, for the
  team to accept or reject in review) or `draft` (you are one of many: you get the proposal text
  to raise with the team, and the line stays in your context file until they agree).

All of it is read from your own config only: a repo's file cannot set it.

To start that file from what you already did, run `/hi-crew:meet` (`/hi-crew:setup` offers it when you have
no preference file yet). It reads your own Claude Code sessions on this machine (the last 60 days,
every Claude profile Orca uses included; headless runs, dispatched workers, subagents and pasted
text left out), counts your corrections, rejected tool calls, permission denials, repeated asks and
the skills you use, reads a sample in full, and drafts lines each backed by evidence: the session,
the date and a short quote of your own words, with paths, addresses and anything token-shaped
masked. You keep, reword or drop each line; only kept ones are written, through `prefs.sh`, into
the files `preferences` names (no second store). Candidate team rules come apart and become a
pull request only on your yes, without your quotes. Nothing leaves the machine
(`hi/lib/meet.sh`).

