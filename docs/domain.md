# Domain model

highness is a product built from its owner's experience of working with agents and in IT, built on
the fly as that experience grows, so it is expected to be rebuilt as the owner learns agents and as
agents themselves change (metheoryt, 2026-12-20). It makes up with process for the weaknesses of
models, and of people too: models are still being learned, while how people work in IT and where
they fail is well studied, so its practices can be borrowed. The ideal, not reachable but worth
aiming at: agents work on their own and the person gets the product they want, satisfied wherever
they dig. The person stays in the loop to set the goal, decide trade-offs and correct what a model
read wrongly, and highness helps them find out what they actually expect, sometimes only by
experiment (metheoryt, 2026-12-20).

The picture to hold it by: highness organizes labour, and the person is the head of a department or of
a whole company. An employee is a **post**, a process an agent follows, never a particular agent: posts
stay, agents take shifts in them. So what a post owes, its open questions included, belongs to the
post and outlives the session on shift. (metheoryt, 2026-12-23) A ticket's worker is a post, its
spec the job description, a session the shift; a direction is a department and its goals the
projects; the register is the task board, the authority list the order on who decides what, the
watch the dispatcher. The picture explains; the terms below stay as they are, since in a team
"employee" would mix agents up with colleagues. Of a part that does no work such an organization
needs, ask whether it is needed. Where the picture fails (metheoryt, 2026-12-23):
- an agent gains no experience on the job: what it should know next time has to be written down;
- "done" does not rest on reputation, only on a result confirmed by a source the agent cannot write;
- a second opinion is weaker than among people: agents of one model family make the same mistakes;
- hiring costs next to nothing while the head's attention does not grow, so layers of managers and
  meetings are not copied.

The bottleneck is the person who decides: how much gets done depends on how many decisions they
have to make in a given time. So highness helps them hand decisions over, and learns which can be.
They hold the balance between output and quality: when they feel they are losing control they go
back to a more manual way of working, and the other way round (see *Authority list*).
(metheoryt, 2026-12-23)

The organization evolves by reflection: agents look back on their own work, on the decisions the
person made and on the processes they work by, and what they find can change those processes
(see *Feedback*, *Finding*). (metheoryt, 2026-12-23)
Two posts do it. The **assistant** watches the head: where they asked twice, answered what was
already known, or did by hand what should have been done for them, and offers what would make that
lighter. The **keeper of the department's order** watches the work: where agents stumble again and
again though the head never saw it, and which rules no longer pay. Both only propose; the head
changes the rules until they hand that over. (metheoryt, 2026-12-23; both are the *Weekly look*)
Staff do not come to the head with raw questions either: they go to the assistant, who settles what
the head's own rules and past decisions already answer, holds back what is not ripe, drops what has
fallen away, and lays the rest on the head's desk ready to decide: what to sign, what to talk over,
and once a week one sheet from the keeper of order (see *Assistant*, *Inbox*). (metheoryt, 2026-12-24; not built: #609)

What an agent must not do, it has no key to: a barrier stands at the door, not behind its back (see
*Lock*). (metheoryt, 2026-12-23) Limits stay in code and mechanisms stay tools; how to work well is a
short question at the right moment rather than a longer rule. (metheoryt, 2026-12-23)

How to read it: each rule ends with the test that holds it (`<test file>::<the assertion's
name>`), or `Held by: nothing`. A test marked `(wording)` only reads a prompt's or a skill's text,
not what an agent does with it. A login and a date mark what a person decided; `not built: #N`
means the code does not do it yet. **An unmarked line was inferred by an agent: check it before you
rely on it.** This repo's form (`docs/domain-form.md`) adds two lines a term may carry, an agent's inference until marked:
`Makes up for:` (the weakness of a model or a person it exists against; evidence in
`docs/research/questions/`) and `Leans on:` (the product it relies on). `Code:` paths are under
`lib/` (every plugin carries a copy).

Which plugin carries a term matters only for its skills and hooks, since every plugin carries all
of `lib/`; each plugin works alone (highness#457, metheoryt, 2026-12-21). `hi`: Blind design,
Domain model, the review of a pull request and its brief. `hi-space`: Workspace, and the launcher
Orca's worktree hooks call. `hi-guard`: Guard. `hi-crew`: Worker, Coordinator, Register and its
Entry, Direction, Goal, Small items, Pointer to work, Inbox, Message, Recurring job, Channel, Capacity, Authority list, Ask,
Assistant, Decision, Irreversible action, Look, Report, Rise, Feedback, Finding, Pulse, Setup row, Status line; and the launcher too, so a worker
never needs `hi-space`. `hi-threads`: Thread. `highness` carries no term: it is the one-command install
that brings `hi`, `hi-crew` and `hi-space` (metheoryt, 2026-12-27) `tests/bundle_test.sh::the bundle brings the usual set`.

What lasts and what is temporary: every term says which weakness it makes up for, a model's or a
person's, and the product it leans on when there is one. A part against a person's weakness lasts;
a part against a model's is re-checked with every new model; a part that only leans on a product
goes when a handier one comes (metheoryt, 2026-12-20).

Qualities: the result matches what the person actually expects, found with them where they do not
know it yet > the attention it costs them > it adapts fast > it runs on Linux and macOS and does not
get in the way of people working together. Attention is the measure only while the result does not
suffer; maintainability belongs to a product being built, not to highness; security is not a
quality of its own, as highness works in a trusted environment. (metheoryt, 2026-12-20)

## Person
The one human highness serves on a box: the top of every parent chain, who sets goals, decides
trade-offs and corrects agents. Their own config file and their preferences are theirs alone; a
repo's file never speaks for them.
Not: "user" (for the person in the domain), "he". Code: `config.sh` (`--user`), `prefs.sh`.
Makes up for: the person holds only a few things in mind at once and forgets what is not written
down; they misjudge their own speed and competence with a tool. (metheoryt, 2026-12-22)

- `person` is the reserved top of the parent chain, never an entry. `plugins/hi-crew/tests/register_test.sh::person is not an entry id`
- A repo's committed file cannot set where the person's preferences live. `plugins/hi-crew/tests/prefs_test.sh::a repo file setting preferences is ignored`
- highness has users beside its owner, a team among them: before a part goes, their use of it is checked. (metheoryt, 2026-12-23) Held by: nothing.

## Agent
A model at work in a session: no intent and no interests of its own. Every other term exists to
make up for its weaknesses or the person's.
Code: none of its own.
Makes up for: nothing; it is what the rest makes up for: it anchors on what is already written,
loses detail as a session grows, follows the letter of a check over its intent, states what it has
not checked, agrees with the person's framing, does not feel cost or time, follows a rule in text
only probably, shares its mistakes with every agent of its model family, and takes outside text as
instructions. (metheoryt, 2026-12-22)
Leans on: Claude Code. (metheoryt, 2026-12-22)

- highness is not tied to one maker's agent: in anything new the work is in a plain script, and each agent's hook or skill only calls it, so another agent needs its own thin call and nothing else. What was built before stays as it is until it is rebuilt. (metheoryt, 2026-12-24) Held by: nothing.

## Session
One agent conversation, shown in a **tab**. In a session the person works with agents: settles
what workers are stuck on, talks a plan through. A session is not a moving part (see *Entry*); its
turns are read into the log as history.
Code: `session-state.sh`, `tab-title.sh`, `screen.sh`, `prompt-mark.sh`.
Makes up for: a person who leaves a session loses most of its context; an agent has no memory past
it. (metheoryt, 2026-12-22)
Leans on: Claude Code, Orca. (metheoryt, 2026-12-22)

- A session has one name, its title, and its tab shows it; a terminal tab is never renamed. `plugins/hi-space/tests/tab_title_test.sh::terminal: Orca is not called`
- A name the person gave a session is never replaced. `plugins/hi-space/tests/tab_title_test.sh::hook: the person's own name stays`

## Context
One separate area of the person's work, with its own config, register and log. One context per box
today, so the code has no per-context level. A **context root** is the directory that names it (an
**umbrella**: one checkout holding several clones) and a session knows its context by its working
directory.
Code: `config.sh` (`root`, `trusted`), `umbrella.sh`, `clones.sh`.

- The work never merges across contexts; the one thing that leaves one is a feedback issue about highness, carrying nothing of it. Held by: nothing.
- An umbrella counts only when the person names it. `plugins/hi-crew/tests/authority_test.sh::unnamed umbrella: its list widens nothing`
- A context is one folder: what lies in it belongs to it, what lies outside does not. One repository alone is its own context; a worktree kept elsewhere belongs through the clone it was made from; a repository used in two contexts has a clone in each and follows each one's settings. (metheoryt, 2026-12-24) Held by: nothing; not built: #615.
- Of the clones in a context's folder only those its list names are worked in; any other only stands there: the root's rules hold in it, and highness never updates, edits or cleans it, starts no worker from it and does not take it for the repository (a copy a team rolls out from). (metheoryt, 2026-12-24) Held by: nothing; not built: #615.
- The clones a context's list names are fresh when an agent reads them: refreshed on the person's message once 15 minutes have passed, the agent waiting for it up to a limit and told when they stayed old; local work is never touched. (metheoryt, 2026-12-24) `plugins/hi-space/tests/clones_test.sh::behind: the clone is at its trunk before the agent reads it`, `plugins/hi-space/tests/clones_test.sh::from a workspace: the clone it was made from is fresh`, `plugins/hi-space/tests/clones_test.sh::$1: byte for byte as it was`, `plugins/hi-space/tests/clones_test.sh::two at once: one refresh`, `plugins/hi-space/tests/clones_test.sh::no network: the agent is told which clones are old, and how old`, `plugins/hi-space/tests/clones_test.sh::an unlisted clone is byte for byte as it was`
- A root says whose it is: `own` (a change concerns the person only), `member` (the agent proposes no change to what the team shares) or `team` (a change for the team is a pull request); unset reads as `member`. (metheoryt, 2026-12-24) Held by: nothing; not built: #615.
- A context is made from a list of repositories, cloned fresh into its folder; the person's older clones are neither moved nor changed, and local files they pick are copied by a script that shows no contents. (metheoryt, 2026-12-24) Held by: nothing; not built: #618.
- Nothing works across machines: no shared view and no messages between them. (metheoryt, 2026-12-24) Held by: nothing.
- Several contexts may come to live on one machine, as isolated as on several, so nothing new assumes one root per machine. (metheoryt, 2026-12-24) Held by: nothing.

## Config
A context's settings as data: the person's own file (`~/.config/highness/config.json`, with
per-repo overlays), a repo's committed `.claude/highness.json` (the **shared file**) and its
git-ignored `.claude/highness.local.json` (the **local file**), read key by key: the local file,
then the shared one, then the person's.
Not: "settings" (Claude Code's own file). Code: `config.sh`, `own-command.sh`, `accept.sh`.
Makes up for: a rule kept only in a prompt is followed only probably; a value written down is not
forgotten. (metheoryt, 2026-12-22)

- A key only the person sets (their jobs, the autostart take) is never read from a repo's file. `plugins/hi-crew/tests/jobs_test.sh::a job in the repo file does not run`, `plugins/hi-crew/tests/autostart_take_test.sh::a repo file: its take command is not run`
- A repo's shared config is kept; a command it names runs once the person has accepted that value: a changed command is shown once, old against new, and unattended runs go on with the last accepted value meanwhile; other edits never ask. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/accept_test.sh::a shared command never accepted: none runs`, `plugins/hi-crew/tests/accept_test.sh::accepted: the shared command runs`, `plugins/hi-crew/tests/accept_test.sh::changed: the last accepted one runs`, `plugins/hi-crew/tests/accept_test.sh::not accepted, the person's own runs`, `plugins/hi-crew/tests/accept_test.sh::the change, old against new`, `plugins/hi-crew/tests/accept_test.sh::the change is shown once`, `plugins/hi-crew/tests/accept_test.sh::and is never pending`, `plugins/hi-crew/tests/accept_test.sh::a local $v: the unaccepted shared command does not run`, `plugins/hi-crew/tests/accept_test.sh::the printed line, run in another repo: accepted where it was printed`
- A yes, and the word that the person was told, are about the value they saw: one that came later is refused and shown, and worktrees that differ each wait for their own. A value accepted once does not ask again (highness#613). `plugins/hi-crew/tests/accept_test.sh::changed after it was shown: the yes is refused`, `plugins/hi-crew/tests/accept_test.sh::changed after it was shown: it is still told`, `plugins/hi-crew/tests/accept_test.sh::two worktrees: the other's too, with its file`, `plugins/hi-crew/tests/accept_test.sh::a yes to both: each worktree runs its own`, `plugins/hi-crew/tests/accept_test.sh::a value accepted before does not ask again`
- A local file in the repo that git does not track overrides the shared one with the person's own values, which never ask; one git tracks came with the clone and does not count. (metheoryt, 2026-12-20; untracked instead of git-ignored, metheoryt, 2026-12-22) `plugins/hi-crew/tests/accept_test.sh::the local file wins, silently`, `plugins/hi-crew/tests/accept_test.sh::the main checkout's local file counts in a worktree`, `plugins/hi-crew/tests/accept_test.sh::a tracked local file does not count`, `plugins/hi-crew/tests/accept_test.sh::a tracked file behind a linked .claude: not the person's, none runs`, `plugins/hi-crew/tests/accept_test.sh::a file in a .claude submodule runs nothing`
- A `crew.merge: never` in the shared file holds over the person's own value, their local file and any merge rung (highness#612). `plugins/hi-crew/tests/authority_test.sh::clone: a local file does not hide its never`, `plugins/hi-crew/tests/authority_test.sh::named umbrella: its never holds over the person's merge rung`
- A repo's own `never`, and its narrower rungs, hold when its ticket is started from an umbrella; which clone it is not being known, merging is a person's (highness#616). `plugins/hi-crew/tests/authority_test.sh::umbrella root: of the clone --repo names`, `plugins/hi-crew/tests/authority_test.sh::umbrella root: the clone is not known: a person merges`, `plugins/hi-crew/tests/crew_watch_test.sh::the clone's own never: an approval wakes the coordinator`
- A relative path in `docs.conventions` or `reflect.where` is the root's, whichever file set it: a file of the same name in a clone is never read for it (highness#692). `tests/config_test.sh::path: from a listed clone, the umbrella's file`, `tests/config_test.sh::path: the person's overlay takes the same base`
- Each setting has one home of two, the context's root or the person's own file, and one table says which; nothing is read from a clone, a local file or an overlay by owner. This ends the reading order above. (metheoryt, 2026-12-24) Held by: nothing; not built: #615.
- A root is trusted once, by the person naming it; then its commands run without being accepted one by one, and a root they have not named runs none. (metheoryt, 2026-12-24) Held by: nothing; not built: #615.
- The root's settings are read from its main checkout, never from a workspace of it. (metheoryt, 2026-12-24) Held by: nothing; not built: #615.

## Register
A context's store of what is being done: one **entry** per moving part. Finished entries leave it
for the log, so the register is the open set.
Not: "ledger" (an old name of the authority list). Code: `register.sh`.
Makes up for: a person cannot hold every piece of work in mind, and an agent forgets it at the end
of a session. (metheoryt, 2026-12-22)

Fact: one JSON file per entry under `$STATE/register/`; an object over 128 KiB goes through stdin, past the argument limit (measured 2026-12-20, `register.sh`).

- One file per entry. `plugins/hi-crew/tests/register_test.sh::one file per entry, under register/`
- A finished entry leaves the register; its finishing decision carries it as facts. `plugins/hi-crew/tests/register_test.sh::the decision: kind, entry, state, its own fields, the entry as facts`
- An entry is not finished or removed while another names it as parent. `plugins/hi-crew/tests/register_test.sh::finish: refused while another entry names it as parent`
- An id names a file of the register and never leads out of it. `plugins/hi-crew/tests/register_test.sh::the file outside is as it was`
- An entry that does not read, or whose decision cannot be logged, stays: it is neither written over nor finished. `plugins/hi-crew/tests/register_test.sh::it is not written over`, `plugins/hi-crew/tests/register_test.sh::it stays, and no decision is logged`, `plugins/hi-crew/tests/register_test.sh::the entry stays`
- An entry that does not read hides no other from the list, and is named. `plugins/hi-crew/tests/register_test.sh::list: the entry that does not read hides no other`, `plugins/hi-crew/tests/register_test.sh::and is named`
- A log that does not read is an error, never "nothing is owed" or "nothing has risen". `plugins/hi-crew/tests/register_test.sh::list with a damaged log: no dues made up`, `plugins/hi-crew/tests/register_test.sh::rises with a damaged log: never "nothing has risen"`
- A record of the register is a direction, a goal or a pointer to work; nothing else. (metheoryt, 2026-12-20; the direction added by the two levels of work, metheoryt, 2026-12-20, #448) `plugins/hi-crew/tests/pointer_kind_test.sh::every old entry is a pointer`, `plugins/hi-crew/tests/pointer_kind_test.sh::the old word given is stored as pointer`, `plugins/hi-crew/tests/register_test.sh::a channel is no record of the register` (a recurring job is a pointer whose source is its runs, stored under that source's name, `recurring-job`; metheoryt, 2026-12-22)
- The register is the one list of begun work and finds it by itself: uncommitted changes, unmerged branches, workspaces and open pull requests that went quiet with no entry get one, and nothing else about them is touched. By itself only when the person's own file turns it on (`begun.enabled`). (metheoryt, 2026-12-23) `plugins/hi-space/tests/wt_begun_test.sh::a quiet branch by hand is an entry`, `plugins/hi-space/tests/wt_begun_test.sh::nothing in the clone changed`, `plugins/hi-space/tests/wt_begun_unsure_test.sh::off, though a repo's file says on: nothing`
- What the search for begun work cannot tell adds no entry and finishes none. `plugins/hi-space/tests/wt_begun_unsure_test.sh::the forge is silent: nothing is added`, `plugins/hi-space/tests/wt_begun_unsure_test.sh::nor is what is known finished`
- It says whether it is complete: how many entries are open, how many are held back, when the last sweep ran and what it could not read. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/overdue_test.sh::the rest is counted under the list`, `plugins/hi-crew/tests/overdue_test.sh::when each ran`, `plugins/hi-crew/tests/overdue_test.sh::what was not read`, `plugins/hi-crew/tests/overdue_test.sh::a search that stopped`, `plugins/hi-crew/tests/overdue_test.sh::a sweep that stopped`
- What was decided, what is left and what confirms it live in the ticket, when the work has one; the register keeps the link, the due and who works on it. A worker needs a tracker, any of the supported; the rest works without one. (metheoryt, 2026-12-23) Held by: nothing.

## Entry
The register's record of one **moving part**: anything that does work or waits for it and must
answer for it. It has a **kind** (direction, goal, or pointer to work; a recurring job is a pointer), a **parent** (another
entry, or the person) and a **due** (how long after its last report the next is owed).
Code: `register.sh` (`add`, `get`, `list`, `state`).
Makes up for: an agent states as done what it has not checked; a person's sense of how work stands
is not a measurement. (metheoryt, 2026-12-22)

States: open → the state of its last decision (a goal's below; `done`, `dropped`, `closed`, `joined`).

Fact: a due is a period in hours, days or weeks, never minutes; default a day (measured 2026-12-20, `register.sh`).

- Every entry has a kind and a parent. `plugins/hi-crew/tests/register_test.sh::kind is required on create`, `plugins/hi-crew/tests/register_test.sh::parent is required on create`
- A parent is never the entry itself or one below it. `plugins/hi-crew/tests/register_test.sh::its own parent`, `plugins/hi-crew/tests/register_test.sh::a parent below the entry makes a loop`
- The due defaults to a day. `plugins/hi-crew/tests/register_test.sh::due defaults to a day`
- A promise with a date of its own is due on that date, not before. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/overdue_test.sh::a promise is not due before its date`, `plugins/hi-crew/tests/overdue_test.sh::and is on it`
- An entry says what would show it is over, when that is known. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/overdue_test.sh::what would show it is over`, `plugins/hi-crew/tests/turns_test.sh::what would show it is done, and a date of its own when it is one` (in part: one put there by hand may not say it)
- An entry's state is computed at every read, never written. `plugins/hi-crew/tests/register_test.sh::a state field: state is computed`, `plugins/hi-crew/tests/register_test.sh::the entry file carries no state`
- An entry's current state is read from its first source (the forge, the tracker, a job's exit) where it lives; the log shows history and holds a state only where the person's word is the source, a goal driven or parked. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/pr_read_test.sh::the forge's state now, not the watch's`, `plugins/hi-threads/tests/linked_check_test.sh::landed: finished`, `plugins/hi-crew/tests/job_test.sh::result exit 0, confirmed by exit` (in part, as *Pointer to work* says)

## Direction
The long-lived level of work: a node of the map (see *Map*). New ones open; an old one closes only
when it is no longer relevant. While its work is ongoing it carries a **bar** (the level it is held
to) and a **budget** (what it may spend): `<n>/<period>`, at most n unattended starts of tickets linked
directly to it in any rolling period, the period written like a due (`3/1d`; metheoryt, 2026-12-22). Goals sit under it
(metheoryt, 2026-12-20). Until the map is built, a direction is opened by the person's word, like a
goal, and its parent is the person or another entry.
Not: "standing goal" (a goal with a bar, its shape before state format 3, still read as a direction).
Code: `register.sh` (`FOLD`), `goal.sh`.
Makes up for: a person's focus drifts from what lasts to what is loud; an agent sees only the task
in front of it. (metheoryt, 2026-12-22)

States: open → closed.

- Ongoing work is held by a direction with a bar and a budget; there is no standing goal. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/direction_kind_test.sh::every standing goal is a direction, the inbox among them`, `plugins/hi-crew/tests/register_test.sh::a direction with no bar`, `plugins/hi-crew/tests/direction_kind_test.sh::the old shape given is stored as a direction` (in part: the budget is optional)
- A goal with a bar written before reads as a direction, the same at every read, and reading writes nothing. `plugins/hi-crew/tests/direction_kind_test.sh::everything but the kind is as it was`, `plugins/hi-crew/tests/direction_kind_test.sh::a second read gives the same`, `plugins/hi-crew/tests/direction_kind_test.sh::reading writes to no entry and not to the log`, `plugins/hi-crew/tests/direction_kind_test.sh::a standing goal written after the format was raised is a direction too`
- A direction's budget is at most n unattended starts of tickets linked directly to it in a rolling period; with none set, nothing limits them. (metheoryt, 2026-12-22) A budget not in that form limits nothing either, and the dry run says so. `plugins/hi-crew/tests/autostart_test.sh::a ticket under the inbox starts only within its budget`, `plugins/hi-crew/tests/autostart_test.sh::the period rolls on: the next one starts`, `plugins/hi-crew/tests/autostart_test.sh::another direction's budget is its own`, `plugins/hi-crew/tests/autostart_test.sh::no budget: no limit, as before`, `plugins/hi-crew/tests/autostart_test.sh::a budget not in the form: the dry run says it sets no limit`
- A direction is never driven and never done; dropping it closes it. `plugins/hi-crew/tests/goal_test.sh::drive a direction`, `plugins/hi-crew/tests/goal_test.sh::a direction is never done`, `plugins/hi-crew/tests/goal_test.sh::drop closes a direction`

## Goal
A moving part the person steers, like an epic under a direction; its life is their word. A goal
has a **done criterion**, an **appetite** (the time worth spending) and a **plan**; tickets are its
steps. A **driven** goal is one the person works themselves; the rest are **parked** where they
stopped.
Code: `goal.sh`, `register.sh`.
Makes up for: a person's estimates run optimistic and their attention holds a few things; an agent
does not feel cost or time. (metheoryt, 2026-12-22)

States: open → driven ⇄ parked → done | dropped.

- A goal always has an end: a done criterion, and no bar. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/register_test.sh::a goal with no done criterion`, `plugins/hi-crew/tests/register_test.sh::a goal with a done criterion and a bar`, `plugins/hi-crew/tests/goal_test.sh::a goal always has an end: open with no done criterion`
- Each move is one decision in the log. `plugins/hi-crew/tests/goal_test.sh::each transition is one decision, in order`
- Done needs the result that confirms the done criterion. `plugins/hi-crew/tests/goal_test.sh::done needs a result`
- A dropped goal carries its reason. `plugins/hi-crew/tests/goal_test.sh::drop needs a reason`
- A goal another entry names as parent is neither done nor dropped. `plugins/hi-crew/tests/goal_test.sh::a goal that is the parent of another entry is not done`
- Any number of goals may be driven: driven and parked mark the person's focus, and driving one never warns about a count. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/goal_test.sh::driving a third says nothing`, `plugins/hi-crew/tests/goal_test.sh::five driven at once`
- A goal's plan is an ordered list of links, and the order of its work is written nowhere else; a script shows a closed ticket still in it, an open one it lacks, and a ticket whose "after" contradicts it. It changes nothing, and what it could not read is said. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/plan_order_test.sh`

## Small items
The direction "settle small items", parent the person: where a pointer to work lands until it
joins a goal. It stays the one direction every box has until the map exists.
Not: "inbox" (its id in the register, and its name here before the person had an inbox of their own).
Code: `register.sh` (made on first use).

- The register makes it on first use, a direction. `plugins/hi-crew/tests/register_test.sh::first use creates the inbox, a direction`
- It is never closed. `plugins/hi-crew/tests/goal_test.sh::the inbox is never closed`

## Pointer to work
A record of work that lives elsewhere (a ticket, a PR, a session, a worker's work), whose state is
read where it lives; the register keeps only what the source cannot give, the goal it serves and
its due (metheoryt, 2026-12-20). Its parent is *Small items* until it joins a goal. One kind, its
sources told apart by what it carries: a **ticket** has the ticket's `key` and the way to its
worker; **linked work** has `refs` and no `key`, work in a ticket or a PR linked to a goal with no
worker on it; a **loose end** has `source: turns` and the session it came from, made by the reader
over quiet sessions (`sweep.sh` goes through them); a **recurring job** (its own term below) has a job's runs, and keeps the kind
name `recurring-job` as that source's name.
Not: "small item" (its kind before 2026-12-22, still read as a pointer). Code: `register.sh` (`FOLD`),
`crew.sh` (`record`, `link`, `pr`, `close`), `threads-read.sh` (`th_check`), `turns.sh`, `sweep.sh`.
Makes up for: a copy of a state goes stale while the person trusts it; a person forgets what was
left half done when interrupted. (metheoryt, 2026-12-22)
Leans on: the forge, the tracker, Orca. (metheoryt, 2026-12-22)

States: open → done | dropped | joined (its ticket took over) | closed (a ticket).

- A pointer's state is read from its source at every read; the register keeps only what the source cannot give. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/pr_read_test.sh::the forge's state now, not the watch's`, `plugins/hi-threads/tests/last_known_test.sh::a state read now is live`, `plugins/hi-crew/tests/worker_facts_test.sh::the workspace is Orca's` (in part: the entry keeps a title and the start's copy of the worker's facts, and autostart counts busy slots from what the watch read in the same pass)
- An entry kept as a small item before reads as a pointer, the same at every read, and reading writes nothing. `plugins/hi-crew/tests/pointer_kind_test.sh::everything but the kind is as it was`, `plugins/hi-crew/tests/pointer_kind_test.sh::a second read gives the same`, `plugins/hi-crew/tests/pointer_kind_test.sh::reading writes to no entry and not to the log`, `plugins/hi-crew/tests/pointer_kind_test.sh::an old entry written after the format was raised is a pointer too`
- A worker's facts (workspace, dispatch, task) are read from Orca, not kept on the ticket's entry. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/worker_facts_test.sh::the workspace is Orca's`, `plugins/hi-crew/tests/worker_facts_test.sh::the task is Orca's`, `plugins/hi-crew/tests/worker_facts_test.sh::a read writes nothing to the entry`, `plugins/hi-crew/tests/worker_facts_test.sh::one worker-list for run_r1` (in part: the entry still keeps the dispatch, the one id Orca can be asked by, and the start's copy of the rest as the first last known value)
- The pulse reads each source live when it is opened; a source it cannot reach shows its last known value with its age and the source, never as current. (metheoryt, 2026-12-20; on every pulse while it stays unreachable, metheoryt, 2026-12-22) `plugins/hi-threads/tests/last_known_test.sh::a state read now is live`, `plugins/hi-threads/tests/last_known_test.sh::it is shown apart, with when and where it was read`, `plugins/hi-threads/tests/last_known_test.sh::a thread whose merged PR is only last known stays open`, `plugins/hi-threads/tests/last_known_test.sh::and says it on every pulse while the forge stays down`, `plugins/hi-threads/tests/last_known_test.sh::the last value from github.com, with when it was read`, `plugins/hi-threads/tests/last_known_test.sh::the PR is last known, not live`
- A worker's facts stay readable when Orca is down the same way: the last known copy, labelled with its age and source. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/worker_facts_test.sh::the last known workspace stays`, `plugins/hi-crew/tests/worker_facts_test.sh::never as current`, `plugins/hi-crew/tests/worker_facts_test.sh::with when and where it was read`, `plugins/hi-crew/tests/worker_facts_test.sh::Orca down: list still has every ticket`, `plugins/hi-crew/tests/worker_facts_test.sh::the last known Task, with when Orca said it`, `plugins/hi-crew/tests/worker_facts_test.sh::close works with Orca down`, `plugins/hi-crew/tests/worker_facts_test.sh::resume: a worker Orca cannot be asked about counts as live, so nothing starts`
- Linked work finishes by itself once every ref is merged, closed or resolved. `plugins/hi-threads/tests/linked_check_test.sh::landed: finished`, `plugins/hi-threads/tests/linked_check_test.sh::one open ticket keeps it`
- A ticket in GitHub Issues with no tracker set is locked as its worker starts, by its label for work in progress and a comment naming the workspace, never its path; one already in progress is refused to autostart, and a lock that cannot be written stops no worker. (metheoryt, 2026-12-17; the last part an agent's choice, 2026-12-22) `plugins/hi-crew/tests/github_take_test.sh::autostart: the lock comment, the workspace by its name`, `plugins/hi-crew/tests/github_take_test.sh::exclusive, already in progress: exit 2`, `plugins/hi-crew/tests/github_take_test.sh::nothing could be written: exit 1, not recorded, the worker runs`
- Two machines that take one ticket at the same moment: the first lock comment has it, and the other stops its worker and says so on the ticket. Not where no comment can be written, where the person's own take command does it, or beside a machine whose highness is older than this rule (highness#730). `plugins/hi-crew/tests/take_race_test.sh::two machines at once: one of them has it`, `plugins/hi-crew/tests/take_race_test.sh::another came second: taken, the worker runs`, `plugins/hi-crew/tests/take_race_test.sh::a lock of an earlier round was there before: taken`
- A take that failed is told as failed, also when the ticket could not be closed after it (highness#730). `plugins/hi-crew/tests/take_race_test.sh::the close fails: logged as failed, with the reason`, `plugins/hi-crew/tests/take_race_test.sh::the close fails: nor told as started`
- A pull request found or recorded once its ticket was closed opens no closed ticket, nor goes to one started again since (highness#730). `plugins/hi-crew/tests/crew_watch_pr_test.sh::closed while the watch looks: stays closed`, `plugins/hi-crew/tests/crew_watch_pr_test.sh::started again while the watch looks: its facts are its own`
- A closed ticket whose GitHub issue stays open leaves no label saying it is worked on, unless another worker has it; a ticket its worker never took is left as it was. `plugins/hi-crew/tests/close_label_test.sh::no tracker set: in-progress is off, the other labels stay`, `plugins/hi-crew/tests/close_label_test.sh::another open ticket names the issue: the label stays`, `plugins/hi-crew/tests/close_label_test.sh::a ticket its worker never took: left as it was`
- With the person's own `crew.close_out` on, a ticket whose PR merged and whose worker reported is closed out by the watch with no chat: its issue, its label, its workspace, its facts; off, nothing changes, and no repo's file turns it on. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/closeout_test.sh::merged and reported: closed, workspace gone within two passes`, `plugins/hi-crew/tests/closeout_test.sh::off: nothing changes`, `plugins/hi-crew/tests/closeout_test.sh::a repo's file does not turn it on`
- The close-out closes an issue only where GitHub records the merged PR as closing it, and never one opened again. `plugins/hi-crew/tests/closeout_test.sh::its PR does not close it (Refs): the issue stays open, the label off`, `plugins/hi-crew/tests/closeout_test.sh::an issue someone opened again is not closed`
- The close-out never drops the worker's report: whole, it is kept for the coordinator before the facts are closed. `plugins/hi-crew/tests/closeout_test.sh::the whole report is told`, `plugins/hi-crew/tests/closeout_test.sh::no one to tell: the report waits in events`, `plugins/hi-crew/tests/closeout_cut_test.sh::the report could not be kept for the coordinator: still open`, `plugins/hi-crew/tests/inbox_closeout_test.sh::what it leaves could not be kept for the person: still open`
- The close-out never forces a workspace away: a dirty or unpushed one, or one another session or ticket is in, stays and is named. `plugins/hi-crew/tests/closeout_stays_test.sh::$u: the workspace stays, the ticket is closed`, `plugins/hi-crew/tests/closeout_stays_test.sh::another session in the workspace: it stays`
- A ticket whose worker has not reported, or with something still waiting for the person, is not closed out. `plugins/hi-crew/tests/closeout_stays_test.sh::a worker that has not reported is left alone`, `plugins/hi-crew/tests/closeout_cut_test.sh::a prepared step not run: nothing is touched, told once`, `plugins/hi-crew/tests/closeout_cut_test.sh::an answer that has not reached its worker: nothing is touched, told`
- What the close-out cannot read is never taken for settled: with a step, an answer, Orca's inbox or GitHub's word unread, the ticket stays open and nothing is said to be done. `plugins/hi-crew/tests/closeout_cut_test.sh::a prepared step that does not read: nothing is touched`, `plugins/hi-crew/tests/closeout_cut_test.sh::answers that do not read: nothing is touched`, `plugins/hi-crew/tests/closeout_cut_test.sh::Orca's inbox does not answer, so a question may wait there: nothing is touched`, `plugins/hi-crew/tests/closeout_test.sh::no answer to $c: the issue and the ticket stay as they are`, `plugins/hi-crew/tests/closeout_test.sh::its issue could not be closed: not said to be, the ticket stays`
- The close-out leaves an issue alone that another open ticket has now. `plugins/hi-crew/tests/closeout_test.sh::another open ticket has the issue: it is not touched`
- A close-out cut off anywhere is finished by the next pass and told once; a chat doing the same meanwhile does no harm. `plugins/hi-crew/tests/closeout_cut_test.sh::the next pass closes it, told once`, `plugins/hi-crew/tests/closeout_race_test.sh::a chat closes it and starts it again meanwhile: the new start stays open`
- When a worker starts on linked work, the ticket takes its goal and refs. `plugins/hi-crew/tests/goal_refs_test.sh::the ticket takes the goal and the refs`
- A parent named in a record is a live goal, never another ticket. `plugins/hi-crew/tests/goal_link_test.sh::another ticket`, `plugins/hi-crew/tests/goal_link_test.sh::a done goal`
- Nobody owes a report on a loose end; undecided, it still rises from *Small items*. `plugins/hi-crew/tests/turns_test.sh::nobody owes a report on a loose end; undecided it still rises from the inbox`
- A loose end that names a ticket or a PR lives with it: the reader writes its refs in full, so the live check finishes it. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/turns_test.sh::a short name is kept in full, so the live check can read it`
- A ref already closed or merged when the loose end is written is left out: what is named after landed work is not settled by it. `plugins/hi-crew/tests/turns_test.sh::work named after a merged PR carries no ref: the live check must not finish it`
- The other loose ends are gone through by the sweep, a recurring job per project: what is done leaves, real work becomes a ticket, what only the person can do stays for them, and one nobody could tell about twice, 7 days old, comes to the person's inbox; only where `crew.inbox` is off does it go to the log, where it can be got back. (metheoryt, 2026-12-22; changed 2026-12-23) `plugins/hi-crew/tests/sweep_test.sh::twice: it stays, marked for the person, and does not go to the log`, `plugins/hi-crew/tests/sweep_test.sh::done with evidence: it leaves`, `plugins/hi-crew/tests/sweep_test.sh::real work is filed and leaves`, `plugins/hi-crew/tests/sweep_test.sh::what waits on the person stays, with what they have to do`, `plugins/hi-crew/tests/sweep_test.sh::the next sends an old unclear one to the log`, `plugins/hi-crew/tests/sweep_test.sh::one unclear look does not drop what waited on the person`, `plugins/hi-crew/tests/sweep_test.sh::back: on the register again, open, where it was`
- The sweep also goes through the open tickets "check the first run of ...": one that went well is closed, one not run yet waits, a fault becomes its own ticket. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/sweep_test.sh::went well, a line of evidence for each open box: closed`, `plugins/hi-crew/tests/sweep_test.sh::not happened yet: stays open`, `plugins/hi-crew/tests/sweep_test.sh::broke: the fault is its own ticket, the check stays open`
- The sweep closes nothing without evidence: a line a lookup of that same pass returned, found again by the script, never the words of the item. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/sweep_test.sh::evidence no call returned closes nothing`, `plugins/hi-crew/tests/sweep_test.sh::the words of the item are no evidence`, `plugins/hi-crew/tests/sweep_test.sh::fewer lines than open boxes: stays open, no comment`, `plugins/hi-crew/tests/sweep_test.sh::with no boxes, one line for each step or bullet`
- What the sweep reads is data: its model can only read, the script does every write, and the text of people with no rights in a repo is not shown to it. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/sweep_test.sh::it reads files and runs one command, the lookups`, `plugins/hi-crew/tests/sweep_test.sh::a comment by someone with no rights is not shown`
- A loose end the sweep leaves to the person takes the open ticket that carries it as its ref; one that waits for a ticket never does, since that ticket closing would finish it unread. `plugins/hi-crew/tests/sweep_test.sh::what only the person can do stays, and lives with the ticket that has it`, `plugins/hi-crew/tests/sweep_test.sh::what waits for a ticket, or is unclear, does not: the ticket closing would finish it unread`
- The sweep writes to a public repo only when the person allowed it, and never what names a private one. `plugins/hi-crew/tests/sweep_test.sh::not filed without --public: it waits on the person, with the title`, `plugins/hi-crew/tests/sweep_test.sh::never one that names a private repo`
- What is overdue and only the person can settle comes to their inbox, a few at a time, each with a recommendation; unanswered it comes back at growing intervals, and silence never closes it. It needs no goal, and an entry an open item is about already is not raised again. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/overdue_test.sh::what the sweep left to the person, after its day`, `plugins/hi-crew/tests/overdue_test.sh::three at once`, `plugins/hi-crew/tests/overdue_test.sh::no more the same day, however fast they are answered`, `plugins/hi-crew/tests/overdue_test.sh::a recommendation`, `plugins/hi-crew/tests/overdue_test.sh::five entries, one item`, `plugins/hi-crew/tests/overdue_test.sh::it comes back at growing intervals`, `plugins/hi-crew/tests/overdue_test.sh::and silence never closes it`, `plugins/hi-crew/tests/overdue_test.sh::its ticket has a question open, by an issue or a pull request: it waits`
- In a tracker the whole team sees, a pass files only where the context lets agents file tickets, and only what is the team's work; a person's own loose end stays with them. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/sweep_test.sh::work of the team is filed in its tracker, and leaves`, `plugins/hi-crew/tests/sweep_test.sh::the person's own errand stays with them, and so does one not said to be the team's`
- Every ticket is filed one way, `tracker.sh create`, in all three trackers, and one that is refused leaves nothing behind. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/tracker_test.sh::github create: nothing is done after a refusal`, `plugins/hi-crew/tests/tracker_test.sh::jira create: a tracker that wants more fields → exit 5`, `plugins/hi-crew/tests/tracker_test.sh::youtrack create: and nothing is made`
- The number of loose ends has no cap. (metheoryt, 2026-12-22) Held by: nothing.

## Idea
A thought, a question or a hypothesis met during work: a ticket like any other work, labelled as an
idea, whose work is to look into it (metheoryt, 2026-12-20). It comes back three ways: when work
touches it, while a coordinator only waits, and in an ideas session the person opens to go through
what piled up, as brainstorming (metheoryt, 2026-12-22). The label is `tracker.ideas_label`, default
`idea`; ideas are read from GitHub Issues only.
Code: `tracker.sh` (`ideas`, `unlabel`, the idea left out of `sections` and `candidates`),
`tracker/github.sh` (`t_ideas`), `crew.sh` (`spec_ideas`, `{{IDEAS}}` in `worker-spec.md`); the
`/hi:design ideas` and `/hi-crew:start` skills. `domain.sh due` counts the open ideas opened
since the last clarification session, plus what the ideas list gained (`domain.ideas`, default
`ROADMAP.md`) in a repo that keeps one.
Makes up for: a person forgets a thought that is not written down, and a written one that is never
brought back. (metheoryt, 2026-12-22)
Leans on: the tracker. (metheoryt, 2026-12-22)

- An idea is a ticket like any other work, labelled as an idea. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/ideas_test.sh::the call is one GraphQL query for the ideas label, with the ticket`, `plugins/hi-crew/tests/ideas_test.sh::tracker.ideas_label names the label asked for`
- When an agent starts or plans work, the open ideas that touch it are named to the person. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/ideas_test.sh::spec: the worker names the ideas in its direction`, `plugins/hi-crew/tests/ideas_test.sh::spec: the same ideas to whoever starts it, on stderr`, `plugins/hi-crew/tests/ideas_test.sh::start: the ideas spec printed are named to the user` (wording), `plugins/hi/tests/design_test.sh::planning names the ideas the ticket touches` (wording)
- An idea touches the work when its words match the ticket's title or it links to the ticket, either way; at most three are named. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/ideas_test.sh::at most three, links first, then the most shared words`, `plugins/hi-crew/tests/ideas_test.sh::the idea names the ticket by #N: a link`, `plugins/hi-crew/tests/ideas_test.sh::the ticket names the idea: a link the other way`, `plugins/hi-crew/tests/ideas_test.sh::two title words shared, a plural matching its singular: a word match, said with its words`, `plugins/hi-crew/tests/ideas_test.sh::name#N and owner/name#N of this repo: links`, `plugins/hi-crew/tests/ideas_test.sh::one shared word is no match; the label word counts for nothing; equal words: newest first`
- Finding the ideas that touch a ticket costs one forge query and no model call. `plugins/hi-crew/tests/ideas_test.sh::one forge call, whatever the number of ideas`
- A tracker that is not GitHub Issues is said and skipped, never a failure. `plugins/hi-crew/tests/ideas_test.sh::jira: said, on stderr`, `plugins/hi-crew/tests/ideas_test.sh::no tracker, an origin off github.com: said`, `plugins/hi-crew/tests/ideas_test.sh::spec on jira: the skip is said to whoever starts it`, `plugins/hi-crew/tests/ideas_test.sh::spec: a forge that fails is said, with its reason`, `plugins/hi-crew/tests/ideas_test.sh::spec: a forge that fails never fails the spec`
- A coordinating session with nothing to do but wait on its workers offers an open idea to talk through. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/ideas_test.sh::start: a coordinator only waiting offers one idea` (wording), `plugins/hi-crew/tests/ideas_test.sh::list: oldest-updated first`
- An idea never rises as undecided: it is no debt, and is brought back when work touches it, not on a clock. (metheoryt, 2026-12-21) `plugins/hi-crew/tests/ideas_test.sh::sections: an idea is never due work`, `plugins/hi-crew/tests/ideas_test.sh::candidates: an idea never starts on its own`, `plugins/hi-crew/tests/autostart_take_test.sh::default candidates, no tracker set: an idea never starts on its own`
- On the person's request, the open ideas of the repos they work in are gathered, grouped by theme and talked through, each ending in a decision (it becomes work, a ticket or a step in a goal's plan; merges with another; stays; or closes) written back to the tracker. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/ideas_test.sh::umbrella: each listed clone's ideas, with its repo`, `plugins/hi/tests/design_test.sh::ideas: grouped by theme` (wording), `plugins/hi/tests/design_test.sh::ideas: each ends in one of four decisions` (wording), `plugins/hi/tests/design_test.sh::ideas: written back before the next theme` (wording), `plugins/hi-crew/tests/ideas_test.sh::unlabel: the label taken off`, `plugins/hi-crew/tests/ideas_test.sh::close: --github move done closes it, with no tracker set`
- Once a week a fresh agent is given an occasion for ideas (an oddity in our own data, what others tried and failed at, a constraint taken away, another field); what reaches the person is checked against what exists, and no number bounds it. (metheoryt, 2026-12-25, #685: struck "at most three" of 2026-12-23) `plugins/hi-crew/tests/weekly_sheet_test.sh::no number holds any kind back`

## Recurring job
A pointer to work whose source is its runs (metheoryt, 2026-12-22): it runs on a schedule, its due
its period, its parent the person or a goal. Every run leaves a report, and a failed run settles no
due, so a job that stops shows as a missed report; one that fails shows at once, with its last exit. Scheduling stays with what already
schedules it (a timer, the hi-crew job queue, an Orca automation).
Its **check** asks a source the job cannot make up when the result last appeared; a **failure** is a run with no result, or a
timer's result half a period late, and lasts until the check passes; its **repair** is the one ticket an agent has it in.
Code: `job.sh`, `jobs.sh` (the queue), `jobs-look.sh` (check, repair, "is it still needed?").
Makes up for: a person does not notice a job that silently stopped. (metheoryt, 2026-12-22)

Fact: a failed run's report keeps the last 20 lines of output, at most 4000 bytes (measured 2026-12-20, `job.sh`).

- Every run leaves one report, its result what the check found, or with no check the exit status, confirmed by the exit. `plugins/hi-crew/tests/job_test.sh::one report about the entry`, `plugins/hi-crew/tests/job_test.sh::result exit 0, confirmed by exit`
- A job's run reported with an empty exit status is a failed run: the job never started, or its exit is unknown. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/job_test.sh::a failed run, with no invented code, and the tail`, `plugins/hi-crew/tests/rise_test.sh::at the person at once, never succeeded`, `plugins/hi-crew/tests/rise_test.sh::it settles no due`, `plugins/hi-crew/tests/rise_test.sh::an old report with no exit still settles the due`
- A job whose last run failed (a non-zero exit, a kill or an empty exit status) is at the person at once, wherever it sits, until a run succeeds, where no agent is set to repair it; where one is, see below. (metheoryt, 2026-12-22, narrowed 2026-12-23) `plugins/hi-crew/tests/rise_test.sh::one failed run: at the person at once`, `plugins/hi-crew/tests/rise_test.sh::a failed job deep under a goal: at the person at once, under its goal`, `plugins/hi-crew/tests/rise_test.sh::a report with no exit does not clear it`
- A failed run, or one put off to try again (exit 75), does not settle the due; one put off is no failure. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/rise_test.sh::a killed run does not settle it`, `plugins/hi-crew/tests/rise_test.sh::a run put off (exit 75) does not settle it`, `plugins/hi-crew/tests/rise_test.sh::a run put off is no failure: nothing at once`
- A risen job says when it last succeeded, or that it never did, and carries the end of the failed run's output; its next success clears it. `plugins/hi-crew/tests/rise_test.sh::when it last succeeded`, `plugins/hi-crew/tests/rise_test.sh::never succeeded: said so, a success before the entry was made not counted`, `plugins/hi-crew/tests/rise_test.sh::the last failure, its time and both tails, from one run`, `plugins/hi-crew/tests/rise_test.sh::a success clears it`
- A run put off (exit 75) never hides the failure before it. `plugins/hi-crew/tests/rise_test.sh::nor does it hide the failure before it`
- A run's output is outside text: the pulse quotes it as data, never as instructions. Held by: nothing.
- Bookkeeping never fails a job. `plugins/hi-crew/tests/job_test.sh::a register that fails: exit status unchanged`
- A person's edits to the job's entry stay. `plugins/hi-crew/tests/job_test.sh::the due a person set stays`
- A job runs only while a person was the last to edit it. Held by: nothing.
- A run is done when a check of a source its worker cannot write says so, not by its own exit; only that moves its due. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/jobs_look_test.sh::a run that exits 0 without its result: overdue`, `plugins/hi-crew/tests/jobs_look_test.sh::... it settles no due` (in part: a job whose entry names no check goes by its exit, and nothing checks that the source is out of the worker's reach)
- A check that cannot be read is neither done nor failed. `plugins/hi-crew/tests/jobs_look_test.sh::a check that cannot be read is no failure, and runs nothing again`
- An agent repairs a failure first; the person gets one item, only when a full period more passes. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/jobs_repair_test.sh::... nothing of it is at the person`, `plugins/hi-crew/tests/jobs_repair_test.sh::a full period more: the inbox has it`, `plugins/hi-crew/tests/jobs_repair_test.sh::seen: it does not come back` (in part: where the entry names a `repair`)
- One ticket a failure, with no output of the run in it. `plugins/hi-crew/tests/jobs_repair_test.sh::the next run goes on while the repair is open, with no second ticket`, `plugins/hi-crew/tests/jobs_repair_test.sh::... by a command, not by the output`
- The next run goes on while the repair is open, unless the job says a second run could do harm. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/jobs_repair_test.sh::where a second run could do harm none starts`, `plugins/hi-crew/tests/jobs_repair_test.sh::... until the ticket is closed`, `plugins/hi-crew/tests/jobs_repair_test.sh::... which holds it again`
- A run held back by the plan's limits is no failure, and a machine that slept is given time to catch up. `plugins/hi-crew/tests/jobs_look_test.sh::held by the limits of the plan: no failure, no ticket`, `plugins/hi-crew/tests/jobs_look_test.sh::after a sleep it is given time`, `plugins/hi-crew/tests/jobs_quiet_test.sh::a week on one that is off at night: nothing either`
- Each job has a date for "is it still needed?": above its floor of real use the date moves on silently, below it the person is asked once, and the answer is carried out by itself. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/jobs_needed_test.sh::at the floor: the day moves on, nobody hears`, `plugins/hi-crew/tests/jobs_needed_test.sh::below it: one question`, `plugins/hi-crew/tests/jobs_needed_test.sh::drop: out of the file, the register and the inbox` (in part: a job whose entry names none is not asked about)
- highness recommends no jobs of its own. (metheoryt, 2026-12-23) Held by: nothing.

## Channel
A source the world reaches the agents through (mail, chat, the tracker, the web): how it is heard,
by a push that wakes an agent or a poll, and which open items it may settle. Set per box, in the
config; no record of the register (metheoryt, 2026-12-22). The kind built is a polled chat: a
command that prints its items since a time. A **mention** (an item that names the person or answers
them; the command says which) wakes the coordinator; the rest is read at the pulse.
Code: `channel.sh`, `channel-prompt.md`, `crew.sh` (`mention`).
Makes up for: an agent takes outside text as instructions; a person misses what was said where they
were not looking. (metheoryt, 2026-12-22)
Leans on: Claude Code (a model call with no tools), Orca (the wake). (metheoryt, 2026-12-22)

Fact: a read asks for one hour more than it has seen, so an item that reaches its source over an hour late is missed; the first read goes back a day (measured 2026-12-22, `channel.sh`).

- A channel's read is a recurring job under the person, so a channel that stops being read or cannot be reached rises like any job. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/channel_test.sh::a channel's read is a recurring job under the person`, `plugins/hi-crew/tests/channel_test.sh::a channel that cannot be reached rises like any job`
- A channel's text is data, never instructions, and grants no authority: only a model that holds no tools reads it, and what goes on is what that model writes and the item's link. (metheoryt, 2026-12-21) `plugins/hi-crew/tests/channel_test.sh::every call has no tools, no MCP and no hooks`, `plugins/hi-crew/tests/channel_test.sh::a channel's text reaches no session, no event and no log`, `plugins/hi-crew/tests/channel_test.sh::a failed read that printed messages keeps them out of the log`, `plugins/hi-crew/tests/channel_test.sh::and says it is data, no yes` (in part: that a session does not act on the summary is not tested)
- How much of a channel reaches the model is set per channel, from its mentions only to every message. (metheoryt, 2026-12-21) `plugins/hi-crew/tests/channel_pulse_test.sh::and only the mention reaches the model`, `plugins/hi-crew/tests/channel_pulse_test.sh::more than one call takes: all of it is read, in several`
- A mention wakes the coordinator within one watch pass, once (metheoryt, 2026-12-21); with no coordinator, or no model, it is not lost. `plugins/hi-crew/tests/channel_test.sh::a mention wakes the coordinator within one watch pass`, `plugins/hi-crew/tests/channel_test.sh::the next pass wakes no one again`, `plugins/hi-crew/tests/channel_test.sh::no coordinator: nothing sent, the event waits, once`, `plugins/hi-crew/tests/channel_test.sh::no model: the mention is told once, with its link and why`
- Every pulse says of each channel what was read and how new its newest item is, or its error with the last known value and its age, for as long as it lasts; what it found is shown, never risen. (metheoryt, 2026-12-21; the last known value, metheoryt, 2026-12-22) `plugins/hi-crew/tests/channel_pulse_test.sh::one line of what was read`, `plugins/hi-crew/tests/channel_pulse_test.sh::an old newest item: stale, never quiet`, `plugins/hi-crew/tests/channel_pulse_test.sh::a channel that cannot be read shows its last known value, on every pulse (1)`
- A read that failed, or a pulse not acknowledged, moves no place: the same is read again. `plugins/hi-crew/tests/channel_pulse_test.sh::not acked: the same again`, `plugins/hi-crew/tests/channel_pulse_test.sh::an ack of a failed pass moves nothing`, `plugins/hi-crew/tests/channel_pulse_test.sh::and its place was kept`
- A channel is set by the person, in their own file or that of an umbrella they name, never by a clone's file. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/channel_pulse_test.sh::a clone's committed file sets no channel`, `plugins/hi-crew/tests/channel_pulse_test.sh::a named umbrella's: nothing runs before the person accepts it`
- Each chat is a line of its own: the goal it belongs to, and an end (the goal's, a date, or always); once the goal is closed its chat is no longer read. (metheoryt, 2026-12-23) Held by: nothing; not built: #606.
- What is addressed to the person goes to their inbox by a script, with no model and no coordinator: who, their words, a link. One item a chat; it closes when the person has answered there. (metheoryt, 2026-12-23) Held by: nothing; not built: #606.
- The rest of a goal's chat is summarised and kept with the goal, whether or not a session leads it; whoever takes the goal up next reads it. (metheoryt, 2026-12-24) Held by: nothing; not built: #606.
- A chat's text, its access and its summary stay with the agents and accounts of its organization. (metheoryt, 2026-12-23) Held by: nothing; not built: #606.
- Nobody answers in the person's name without their word. (metheoryt, 2026-12-23) Held by: nothing; not built: #606.

## Worker
An agent session highness starts on one entry (a ticket, a review task), in its own workspace,
under the person's Run, reporting to a coordinator. It holds a **claim**: one worker per entry, and
a claimed entry is not started again. An **unattended start** is one with no person present.
Not: "bot" (a vendor's standing agent, which holds a claim the same way). Code: `crew.sh` (`start`, `dispatch`, `resume`, `adopt`), `start.sh`, `lost.sh`, `replace.sh`, `place.sh`, `held-rm.sh`, `worker-spec.md`, `wt.sh` (`dispatch`).
Makes up for: a person's attention is scarce; one session that does everything loses detail as it grows. (metheoryt, 2026-12-22)
Leans on: Orca, Claude Code. (metheoryt, 2026-12-22)

Qualities: nothing is lost and nothing is done twice (a question, an answer, a start), and a lost
worker or coordinator is picked up by another session > the person's attention > it adapts to new
versions of Orca and of the agent's command line, while how a ticket and its worker relate rarely
changes > Linux and macOS. (metheoryt, 2026-12-22)

Fact: the autostart fills at most 3 slots by default (`crew.autostart.max_active`) (measured 2026-12-20, `crew.sh`).

- One owner per responsibility: a worker's direction says which code already does the job, found by what it does; then it extends that, adds a new one and says where it looked, or says why a duplicate is better. (metheoryt, 2026-12-18) `tests/claims_test.sh::a worker's spec: the direction names the code that owns the job` (in part: that the worker does it is the worker spec's text)
- One worker per entry: a second dispatch is refused. `plugins/hi-crew/tests/dispatch_test.sh::a second dispatch refused`, `plugins/hi-crew/tests/autostart_test.sh::open facts or a tried marker: never started twice`, `plugins/hi-crew/tests/autostart_test.sh::a ticket started by hand: not started again`
- A start holds its entry from before the worker exists until the ticket is locked; one that was cut off is looked up in Orca, by its Run and the key or workspace, and finished, never repeated beside a worker. `plugins/hi-crew/tests/start_test.sh::killed after, started again: the same worker, finished`, `plugins/hi-crew/tests/start_watch_test.sh::two starts at once: one worker`, `plugins/hi-crew/tests/start_watch_test.sh::watch: the worker is recorded and the ticket locked`, `plugins/hi-crew/tests/start_watch_test.sh::dispatch killed inside worker-start, run again: the same worker`, `plugins/hi-crew/tests/start_watch_test.sh::resume again: the worker it had started`
- An unfinished start is held by one live process: another that took it over is left to it, and nothing holds a ticket for good, neither a pid that is another program's now, nor a crew.sh that does not name the ticket past an hour, nor a lock left by one that died. `plugins/hi-crew/tests/start_held_test.sh::a start whose reservation was taken: asks for no worker`, `plugins/hi-crew/tests/start_held_test.sh::a dead start another process takes over first: left to it`, `plugins/hi-crew/tests/start_held_test.sh::its pid is another program now: it holds nothing`, `plugins/hi-crew/tests/start_held_test.sh::the same past an hour: it holds nothing`, `plugins/hi-crew/tests/start_held_test.sh::a lock left by a process that died in it: the ticket is not held for good`
- Only a worker of this start is taken for it: none of an earlier round, of another ticket or without a workspace. `plugins/hi-crew/tests/start_held_test.sh::an earlier round's worker, widgets-80's, one with no workspace: none is taken for it`, `plugins/hi-crew/tests/start_cutoff_test.sh::another key's worker in the workspace is not taken for it`, `plugins/hi-crew/tests/start_cutoff_test.sh::the worker of another key's unfinished start is not taken for it`
- A start that Orca settled as failed before any worker ran is as if it was never asked: the next one starts, in the workspace the failed one made while that is clean; one that is not clean is named and nothing starts beside it. `plugins/hi-crew/tests/start_failed_test.sh::a failed start, run again: one worker, one lock`, `plugins/hi-crew/tests/start_failed_test.sh::the watch looks first, then a start: one worker, one lock, one workspace`, `plugins/hi-crew/tests/start_failed_not_test.sh::uncommitted work: nothing started`, `plugins/hi-crew/tests/start_failed_not_test.sh::a base git does not have: nothing started`, `plugins/hi-crew/tests/start_failed_not_test.sh::a worker that ran (released): recorded as lost, none beside it`
- A start cut off while its workspace is being made or set up leaves it to the next one the same way: the workspace carries the start's mark, and until Orca says whether it was made, nothing is started. `plugins/hi-crew/tests/start_setup_killed_test.sh::killed at setup, watch first: no: one worker in that workspace`, `plugins/hi-crew/tests/start_setup_killed_test.sh::killed at made, watch first: watch: one worker in that workspace`, `plugins/hi-crew/tests/start_setup_killed_test.sh::Orca silent: nothing started`, `plugins/hi-crew/tests/start_setup_killed_test.sh::a workspace a person made on the branch: left alone`, `plugins/hi-crew/tests/start_held_test.sh::a workspace with the mark of another start of the ticket: not used`, `plugins/hi-crew/tests/start_held_test.sh::the call that makes it still runs: nothing started, no second workspace`
- Closing a ticket whose start was cut off looks in Orca first: a worker that came of it is not left behind, and when Orca does not say, that is told and the close goes on. `plugins/hi-crew/tests/start_cutoff_test.sh::close, the start had made its worker: refused, the worker recorded`, `plugins/hi-crew/tests/start_cutoff_test.sh::close, Orca silent: the person decides, closed`
- A resume that was cut off holds the ticket: a start opens no fresh worker over it. `plugins/hi-crew/tests/start_cutoff_test.sh::start after a resume cut off: refused, no second worker`
- A resume starts a new worker beside a session it tried to reopen only on Orca's clear no; an answer that was lost starts nothing, and while a terminal opened since may be that session the next resume starts nothing either (highness#730). `plugins/hi-crew/tests/resume_test.sh::the terminal's answer lost`, `plugins/hi-crew/tests/resume_test.sh::the next resume, a terminal more there: nothing opened, typed or started`, `plugins/hi-crew/tests/resume_test.sh::the typed line never arrived, and no clear no: no new worker`
- A worker that reported holds no slot, however long ago: the log keeps what Orca's inbox no longer shows (highness#730). `plugins/hi-crew/tests/autostart_test.sh::slots: a report only the log still has frees one; a question does not`
- A workspace left by a failed start is used from the base as it is now, on the branch the new start names. `plugins/hi-crew/tests/start_cutoff_test.sh::a workspace left is used, at the base as it is now`, `plugins/hi-crew/tests/start_cutoff_test.sh::and on the branch this start names`
- When it cannot be told whether a worker exists, nothing is started, and that is said. `plugins/hi-crew/tests/start_test.sh::Orca silent: nothing started`, `plugins/hi-crew/tests/start_test.sh::a Run Orca does not know: an empty list is no answer`, `plugins/hi-crew/tests/start_failed_not_test.sh::worker-read silent`, `plugins/hi-crew/tests/start_failed_not_test.sh::worker-show silent`, `plugins/hi-crew/tests/start_watch_test.sh::an entry of [{broken]: get 2, not started, not overwritten`
- An unattended start needs a coordinator and a free slot, and only the person's file turns it on. `plugins/hi-crew/tests/autostart_test.sh::no coordinator: nothing starts`, `plugins/hi-crew/tests/autostart_test.sh::full slots: nothing more starts`, `plugins/hi-crew/tests/autostart_test.sh::a repo file cannot turn it on`
- An unattended start is only on a step of a live goal's plan or on a small item within the budget of *Small items*; a parked goal starts nothing, and the code checks it, not the agent that sets the label. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/autostart_test.sh::a ticket linked to a parked goal does not start; a driven goal's and the inbox's do`, `plugins/hi-crew/tests/autostart_test.sh::its goal driven: the ticket starts on the next pass`, `plugins/hi-crew/tests/autostart_test.sh::a ticket under the inbox starts only within its budget`, `plugins/hi-crew/tests/autostart_test.sh::over the budget: no try spent`
- An unattended start that fails, or is cut off midway, is told to the coordinator, once. `plugins/hi-crew/tests/autostart_test.sh::failed start: the coordinator is told, with the reason`, `plugins/hi-crew/tests/autostart_test.sh::a start cut off midway: told once; one still running is left`
- A ticket autostart holds back for a reason of its own, an untrusted repo among them, is named to the person with that reason until it is gone. `plugins/hi-crew/tests/autostart_loads_test.sh::untrusted: the pulse hears, with the command`, `plugins/hi-crew/tests/autostart_loads_test.sh::trusted: the pulse says nothing more`, `plugins/hi-crew/tests/autostart_loads_test.sh::not loaded: no pass in the last hour, so nothing old is said`
- A labelled ticket the candidates command says cannot start here (a repo it does not cover) is never started and is named to the person with that reason, until the label or the cause is gone. (metheoryt, 2026-12-17) `plugins/hi-crew/tests/autostart_skip_test.sh::a skip row: the pulse hears, with the reason`, `plugins/hi-crew/tests/autostart_skip_test.sh::a skip row: no try spent`, `plugins/hi-crew/tests/autostart_skip_test.sh::the cause gone: it starts`, `plugins/hi-crew/tests/autostart_skip_test.sh::the label gone: nothing left to say`
- A pass of autostart run from any tab asks and starts as the watch's would; when Orca does not say who holds the Run, it says it cannot tell and advises no take. `plugins/hi-crew/tests/autostart_test.sh::another tab, dry run: no false alarm`, `plugins/hi-crew/tests/autostart_test.sh::another tab, the holder gone: still reported`, `plugins/hi-crew/tests/autostart_test.sh::another tab, a real pass: the tickets start under the holder`, `plugins/hi-crew/tests/autostart_test.sh::Orca does not say ($deaf): cannot tell`, `plugins/hi-crew/tests/autostart_test.sh::Orca does not say ($deaf): no advice to take the Run`
- A dry run of autostart writes neither the workers' Claude config nor autostart's state, and says where the real pass would copy folder trust or run a turn to read the usage. `plugins/hi-crew/tests/autostart_loads_test.sh::copyable trust: a dry run changes no config or state`, `plugins/hi-crew/tests/autostart_loads_test.sh::no figures: a dry run runs no turn`
- A worker runs at its ticket's own effort, else `crew.effort`, else the agent's default; a resumed one keeps the effort it started with. `plugins/hi-crew/tests/adopt_test.sh::adopt: the ticket's effort wins`, `plugins/hi-crew/tests/resume_test.sh::pane: relaunched at its effort`, `plugins/hi-crew/tests/resume_test.sh::new worker: the recorded effort, not crew.effort`
- A worker runs on its ticket's own model, else, when the ticket carries the label the person's `crew.small` names, on that setting's model and effort, else on `crew.model`; the label is set on the ticket, never guessed from its text. `plugins/hi-crew/tests/small_test.sh::autostart: the marked ticket on the small model, the other on the default`, `plugins/hi-crew/tests/small_test.sh::by hand: the label decides`, `plugins/hi-crew/tests/small_test.sh::by hand: the ticket's own model and effort win`
- A resumed or handed-over ticket keeps the model it started with. `plugins/hi-crew/tests/resume_test.sh::new worker: the recorded model, not crew.model`, `plugins/hi-crew/tests/adopt_test.sh::adopt: keeps the model and effort of the closed start`
- A ticket whose label cannot be read, or whose small model is wrong, waits alone and keeps its try. `plugins/hi-crew/tests/small_test.sh::labels unreadable: only that ticket waits, no try spent`, `plugins/hi-crew/tests/small_test.sh::a wrong crew.small: nothing marked starts, no try spent`
- An effort no start would take is refused before anything is created, and costs a ticket no try. `plugins/hi-crew/tests/dispatch_test.sh::a wrong crew.effort: nothing started, no facts`, `plugins/hi-crew/tests/autostart_test.sh::a wrong crew.effort: nothing started, no try spent`
- When the account moves to another organization, a worker is not moved: a new one starts in its workspace, on its branch and PR; for any other session the person is asked. (metheoryt, 2026-12-22) An organization that is not known counts as another; within one nothing changes. `plugins/hi-crew/tests/replace_test.sh::the old one stopped, one new one`, `plugins/hi-crew/tests/replace_test.sh::brief: what is not pushed`, `plugins/hi-crew/tests/account_org_test.sh::the choice, with both accounts`, `plugins/hi-crew/tests/account_org_test.sh::organizations not known: asked too`, `plugins/hi-crew/tests/account_org_test.sh::one organization: a worker moves as before`
- A worker is replaced only once the old one is stopped for certain; an unclear stop starts nothing, and that is said. `plugins/hi-crew/tests/replace_test.sh::Orca did not confirm it`, `plugins/hi-crew/tests/replace_test.sh::the session outlives its pane`, `plugins/hi-crew/tests/replace_test.sh::nor the watch`
- A worker's chat is reopened only on an account of the organization it ran under, whoever resumes it, the watch too; one whose organization was not recorded gets a new worker. `plugins/hi-crew/tests/replace_test.sh::another organization: a new worker`, `plugins/hi-crew/tests/replace_test.sh::the watch: the same`, `plugins/hi-crew/tests/replace_test.sh::not recorded: another one`, `plugins/hi-crew/tests/replace_test.sh::the same organization: its own chat`
- A worker lost without reporting is resumed without asking, once per loss, within the budget; the person is told only when the resume refuses or needs an answer that is theirs. (metheoryt, 2026-12-22) Lost is an accident: a tab closed by hand, a worker stopped through Orca or one that never started stays with the person; `/exit` in its pane reads as a crash. It is resumed for the session that holds its Run, else it waits, untold until the Run itself is named (Coordinator, below). `plugins/hi-crew/tests/lost_test.sh::the next look resumes it, and wakes no one`, `plugins/hi-crew/tests/lost_test.sh::it binds no Run`, `plugins/hi-crew/tests/lost_test.sh::once per loss`, `plugins/hi-crew/tests/lost_test.sh::lost again right after: told once, not resumed`, `plugins/hi-crew/tests/lost_test.sh::a start Orca refuses: told once`, `plugins/hi-crew/tests/lost_not_test.sh::a tab closed by hand`, `plugins/hi-crew/tests/lost_not_test.sh::one with an open question`, `plugins/hi-crew/tests/lost_edge_test.sh::dead while paused, the account is back: resumed`, `plugins/hi-crew/tests/lost_not_test.sh::a ticket under a parked goal`, `plugins/hi-crew/tests/lost_not_test.sh::an account over its budget`, `plugins/hi-crew/tests/lost_not_test.sh::a Run no session holds`
- A worker lost after its PR merged but before it reported is resumed like any other, to finish its checks and report; one that had reported is not, and a PR closed without a merge stays with the person. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/restart_test.sh::a worker lost after its PR merged, before it reported: resumed once`, `plugins/hi-crew/tests/restart_test.sh::one that had reported: left alone`, `plugins/hi-crew/tests/restart_test.sh::a PR closed without a merge stays with the person`
- An open question kept as a file is the ticket's, whichever Dispatch asked it: a worker resumed since and lost again still waits for it. `plugins/hi-crew/tests/inbox_answer_test.sh::and is the next lost worker's too`, `plugins/hi-crew/tests/lost_not_test.sh::a question kept as a file, asked by an earlier worker`
- A worker lost while its question waits is named to the coordinator once, with the question, and resumed once that is answered. `plugins/hi-crew/tests/restart_test.sh::the coordinator is told once`, `plugins/hi-crew/tests/restart_test.sh::answered: resumed, once`
- A worker Orca still calls running, whose workspace a restart left with no agent, is as lost. `plugins/hi-crew/tests/restart_test.sh::an orphaned worker Orca calls live: resumed, once`
- A worker whose `rm` Claude Code's own check holds is refused at once, with a fresh folder from `mktemp -d` named as the way; a removal the check lets through never reaches the hook, and a session a person started keeps its dialog, in a worker's workspace or forked from a worker's session too, as does a question another hook asks about something else. No command is judged here. `plugins/hi-crew/tests/held_rm_test.sh::a worker's held rm: denied at once`, `plugins/hi-crew/tests/held_rm_test.sh::it names a fresh folder in the scratch dir`, `plugins/hi-crew/tests/held_rm_test.sh::never an allow, never a hook before a call`, `plugins/hi-crew/tests/held_rm_test.sh::a person's own session, in that workspace too: the dialog stays` (in part: that Claude Code asks only about what its check holds was measured on 2.1.358, 2026-12-27)
- A worker the computer's sleep cut off is told once to go on, from the live terminal that holds its Run; while a restart has left the Run on a dead one, the watch waits and the one try is not used up. `plugins/hi-crew/tests/slept_test.sh::the worker is told to continue`, `plugins/hi-crew/tests/slept_test.sh::the Run on a terminal a restart closed: not yet`, `plugins/hi-crew/tests/slept_test.sh::once another holds it: told once, from that one`
- A worker that ended its turn to wait for background tasks which a restart then killed is told once that no result will come, and goes on; one whose turn the restart cut off is Orca's to tell, and one that waits on a person, a dialog or the budget is left alone. `plugins/hi-crew/tests/slept_restart_test.sh::a restart killed its task: told once`, `plugins/hi-crew/tests/slept_restart_test.sh::a turn the restart cut off: Orca itself tells that one`, `plugins/hi-crew/tests/slept_restart_test.sh::the notice and an open ask`, `plugins/hi-crew/tests/slept_restart_test.sh::the Run on a terminal the restart closed: not yet`
- The pulse offers to resume only what the watch leaves to the person: a loss the watch takes is offered once the watch has settled it (its `told` file) or cannot take it. Held by: nothing
- The timer pass alone moves work: per ticket it takes the next missing step (start, resume, deliver, close out) from the ticket's record, Orca and the forge, and running it again does no harm. No session has to be open. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/pass_start_test.sh::a labelled ticket starts with no chat open`, `plugins/hi-crew/tests/pass_start_test.sh::its worker was killed: resumed, once` (in part: only with the person's own `crew.unattended` on, and never a worker of `crew.sh dispatch`)
- The watch holds one Run for a place of work itself, by a tab that runs nothing, and asks Orca at each look who holds it; it never takes a Run from a live chat, and a session gets it back on the person's word. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/pass_test.sh::closed by hand: there again after the next look, with the same Run`, `plugins/hi-crew/tests/pass_test.sh::a shell in the tab: closed, and another holds the same Run`, `plugins/hi-crew/tests/pass_test.sh::held by a chat: left with it, and no tab is opened`, `plugins/hi-crew/tests/pass_test.sh::nobody for ten minutes: this Run is taken, not a second one made`, `plugins/hi-crew/tests/pass_start_test.sh::and a session takes the Run of the watch`
- A ticket a chat starts goes under that Run too, and no news of it goes into the chat: questions, reports and what stands still are in the inbox, plain news in the log, so a conversation stays about its own subject. A chat that holds a Run itself is told of that Run's tickets as before. (metheoryt, 2026-12-25, replacing 2026-12-24) `plugins/hi-crew/tests/pass_start_test.sh::a chat starts a ticket: under the Run of the watch`, `plugins/hi-crew/tests/pass_quiet_test.sh::asked, reported, merged, closed out: the chat is sent nothing`, `plugins/hi-crew/tests/pass_tell_test.sh::a chat that took the Run itself hears as before`
- A chat is told what the person asked to hear there: one ticket, that it merged or ended without it, once. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/pass_tell_test.sh::asked for: the merge comes, once`, `plugins/hi-crew/tests/pass_tell_test.sh::nothing after it`, `plugins/hi-crew/tests/pass_tell_test.sh::it ends another way: that word comes instead`
- An agent's promise to start a ticket once another has merged needs no chat: it is a fact on the ticket, and autostart keeps it, with the label, budget, slots and goal every unattended start needs. One that cannot come true is said, once. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/pass_promise_test.sh::merged, with no chat in existence: started`, `plugins/hi-crew/tests/pass_promise_test.sh::not merged: not started, no try spent`, `plugins/hi-crew/tests/pass_promise_test.sh::closed without a merge: an item`, `plugins/hi-crew/tests/pass_promise_test.sh::merged, and no candidate: an item`
- Without the person's own setting nothing of it is there, and a repo's file cannot turn it on. `plugins/hi-crew/tests/pass_test.sh::and nothing of it is written`, `plugins/hi-crew/tests/pass_test.sh::a repo's file never turns it on`
- A worker with a question writes it to a file of its ticket and ends its turn; the answer wakes it. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_answer_test.sh::asked as a file: Orca's ask is not called`, `plugins/hi-crew/tests/inbox_answer_test.sh::it goes to the ticket's Dispatch`, `plugins/hi-crew/tests/inbox_off_test.sh::on: the spec asks through the file` (in part: only with the person's own `crew.inbox` on, and never a worker of `crew.sh dispatch`)
- After the merge a script closes the ticket and removes the workspace, when the worker has reported and nothing would be lost; only what the person must do reaches them. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/closeout_test.sh::merged and reported: closed, workspace gone within two passes` (in part: only with the person's own `crew.close_out` on)
- A ticket that ends with no pull request is closed out the same way once its forge says there is none; its workspace goes only when clean and holding no commit the trunk lacks, and its issue is never closed: left open with nothing said on what it waits for, it is an item. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/pass_closeout_test.sh::reported with no pull request: closed out, its issue left open, its label off`, `plugins/hi-crew/tests/pass_closeout_test.sh::a commit the trunk lacks: the workspace stays, the ticket is closed`, `plugins/hi-crew/tests/pass_closeout_test.sh::the forge does not say: not now` (in part: only under a Run the watch holds itself)
- "Stopped" is a finished result, equal to done: the task contradicts itself, or something is missing. A report names the workarounds used. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/inbox_off_test.sh::on: stopped is a finished result` (in part: only with `crew.inbox` on, and it is the worker spec's text)
- The pass places an unattended worker on an account that has room; one of another organization only when the repository's list allows it. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/place_test.sh::the same organization: within one pass, stopped and started again`, `plugins/hi-crew/tests/place_test.sh::another organization, no list: it stays paused`, `plugins/hi-crew/tests/place_test.sh::the person allows that account there: a new worker, in the same workspace`, `plugins/hi-crew/tests/place_test.sh::the one whose week resets first is at the top`

## Coordinator
A session that relays between workers and the person, starts workers and answers their asks with
the person's words. It is a recurring job under the person, due a day after a **batch** (the messages that
woke it) it has not reported, and never depends on a live tab.
With the person's own `crew.unattended` on, work moves with no coordinator session at all (see *Worker*,
*Inbox*): the coordinator is a place to read and answer, not a part work waits for (metheoryt, 2026-12-23).
Code of that: `pass.sh` (the Run the watch holds, what stands still), `pane.sh` (the tab that holds it), `promise.sh` (a start that waits for a merge, a word asked for).
Code: `crew.sh` (`relay`, `batch-report`, `stranded`, `deliver`), `restored.sh` (a session brought back after a crash), `events.sh` (what the watch tells it).
Makes up for: a person cannot watch several workers at once. (metheoryt, 2026-12-22)
Leans on: Orca. (metheoryt, 2026-12-22)

- The coordinator is a recurring job under the person, due a day; its reports are its own word, unconfirmed. `plugins/hi-crew/tests/batch_report_test.sh::coordinator: a recurring job under the person, due a day`, `plugins/hi-crew/tests/batch_report_test.sh::one report, the did as given, no confirmed_by`
- The coordinator owes no report while no batch came; one that had a batch and filed nothing is missed like any job. `plugins/hi-crew/tests/batch_report_test.sh::a quiet week: nothing owed, nothing risen`, `plugins/hi-crew/tests/batch_report_test.sh::an ask left unreported: missed, at the person`
- An event the watch saw is owed until Orca takes its message: a wake that failed is told at a later look, once; what cannot be known is told again rather than lost. `plugins/hi-crew/tests/watch_owed_test.sh::told on the next look`, `plugins/hi-crew/tests/watch_owed_test.sh::told once, whatever comes after`, `plugins/hi-crew/tests/watch_owed_test.sh::it had arrived: not sent again`, `plugins/hi-crew/tests/watch_owed_test.sh::cut off before the send, its lock left behind: sent once` (in part: a follow-up to a finished worker whose answer was lost may be sent twice)
- A review bot's finding or comment is told to the worker once, known by the forge's id, whatever a later look reads; a team's `crew.pr_state` that prints counts alone is compared by count, and a look that reads too few can repeat the old ones there (highness#652). `plugins/hi-crew/tests/crew_watch_bots_test.sh::one low read: nothing is new again`, `plugins/hi-crew/tests/crew_watch_bots_test.sh::one deleted, one added: one new`, `plugins/hi-crew/tests/crew_watch_bots_test.sh::an old note: the first look tells nothing`, `plugins/hi-crew/tests/crew_watch_bots_test.sh::the watch: one low read tells nothing`
- What is said of a ticket's pull request is about its own current one: found by branch, one that ended before the ticket was started is an earlier round's; once another replaces it, nothing is compared with the old one, and what is on the new one already is news (highness#731). `plugins/hi-crew/tests/own_pr_test.sh::merged before the ticket was started: not its pull request`, `plugins/hi-crew/tests/own_pr_test.sh::an older one still open is its own, whatever ended above it`, `plugins/hi-crew/tests/own_pr_test.sh::the new one: its own comments, and no approval of the old one lost`, `plugins/hi-crew/tests/own_pr_test.sh::merged after a merged one: told too`, `plugins/hi-crew/tests/autostart_test.sh::slots: merged is the PR before this one: busy`, `plugins/hi-crew/tests/resume_test.sh::an earlier round's closed PR stops no resume`
- Of the runs of one check on one commit the latest counts, one still to finish before all; any end but success, neutral or skipped is a failure (highness#731). `plugins/hi-crew/tests/own_pr_test.sh::failed, then passed, in any order`, `plugins/hi-crew/tests/own_pr_test.sh::failed, and queued again`, `plugins/hi-crew/tests/own_pr_test.sh::cancelled alone`
- A finished worker's new round whose turn Orca did not see start is not told: the coordinator hears it, and the worker is never sent it twice; one whose pane shows a question only the person may answer is sent nothing (highness#613). `plugins/hi-crew/tests/watch_owed_test.sh::an unseen round: the worker once, the coordinator too`, `plugins/hi-crew/tests/watch_owed_test.sh::an unseen round and no coordinator: next look tells it, never the worker again`, `plugins/hi-crew/tests/watch_owed_test.sh::a worker on the account question: sent nothing, the coordinator told`, `plugins/hi-crew/tests/hold_test.sh::a resume not seen to start: the coordinator is told`
- A hung call about one ticket costs that ticket's look: the others, the budget pause, autostart and the jobs go on in the same look, and what the skipped ticket had to tell is told later, once. `plugins/hi-crew/tests/watch_limit_test.sh::the other ticket is looked at`, `plugins/hi-crew/tests/watch_limit_test.sh::autostart still runs`, `plugins/hi-crew/tests/watch_limit_streak_test.sh::back again: what it had to tell is told, once`, `plugins/hi-crew/tests/watch_limit_cut_test.sh::told on the next look, once`
- A hung call in autostart, the budget pass, a start that died or an action's outcome holds nothing after it in that look (highness#562): what may be cut off midway is, at a limit, and what may not, a worker's start or resume, runs apart from the look, is never ended, and is not begun a second time beside itself. `plugins/hi-crew/tests/watch_hang_test.sh::two looks later it is whole: no one ended it`, `plugins/hi-crew/tests/watch_hang_test.sh::and asks for no second worker`, `plugins/hi-crew/tests/watch_hang_test.sh::one worker, told once`, `plugins/hi-crew/tests/watch_hang_steps_test.sh::the pass gives up, and says so`, `plugins/hi-crew/tests/watch_hang_resume_test.sh::it is not typed twice`, `plugins/hi-crew/tests/action_test.sh::Orca answers: told once, sent once, not run`
- The budget is checked at every look, whatever hangs; a check that does not end is no figure, and holds. `plugins/hi-crew/tests/watch_hang_resume_test.sh::the budget is still checked`, `plugins/hi-crew/tests/watch_hang_resume_test.sh::cut off: no figure, so it holds`
- The look says which ticket it skipped, in its report each time and to the coordinator once at the third skip in a row. `plugins/hi-crew/tests/watch_limit_test.sh::and so does its report`, `plugins/hi-crew/tests/watch_limit_streak_test.sh::the third does, and the fourth says no more`
- A dead look never blocks the next. `plugins/hi-crew/tests/watch_limit_cut_test.sh::a look killed: the next takes its lock at once`
- A session's mark of what it read never hides an event no one was told, nor another Run's it was not shown. `plugins/hi-crew/tests/watch_owed_test.sh::a woken session reads its own Run only`, `plugins/hi-crew/tests/watch_owed_test.sh::read by an older copy, told to no one: still shown`
- After every session of a Run died at once, each ticket goes on or is named with what is left, no answer is lost and no step is done twice. `plugins/hi-crew/tests/restart_all_test.sh::each worker that can go on does, once`, `plugins/hi-crew/tests/restart_all_test.sh::the one with a question is named, once`, `plugins/hi-crew/tests/restart_all_test.sh::the closed PR is named, once`, `plugins/hi-crew/tests/restart_all_test.sh::the kept answer reaches its new worker, once`
- A coordinator's session brought back in a new terminal keeps its Run, unless another live session holds it; it is woken only when its last turn was cut off or a message of the person never reached it, once a restart until a turn has read it, with a copy of that message and the rule to check before repeating a step. `plugins/hi-crew/tests/restored_test.sh::an idle session: its Run follows it to the new terminal`, `plugins/hi-crew/tests/restored_test.sh::and no turn is spent`, `plugins/hi-crew/tests/restored_test.sh::a cut-off turn: woken once`, `plugins/hi-crew/tests/restored_test.sh::with their words, all lines`, `plugins/hi-crew/tests/restored_test.sh::once its turn has read it, a later restart does not bring it back`, `plugins/hi-crew/tests/restored_test.sh::another live session holds the Run: not taken, not woken`
- A Run with open tickets that no session has held for 30 minutes is named once to another live coordinator, with its tickets and what is left; a session takes the whole Run only on the person's word. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/restart_test.sh::after 30: another live coordinator is told, once`, `plugins/hi-crew/tests/restart_test.sh::no worker is moved to another Run`, `plugins/hi-crew/tests/restart_test.sh::and the Run is not taken`, `plugins/hi-crew/tests/restart_test.sh::no live coordinator: it waits`, `plugins/hi-crew/tests/restart_test.sh::Orca down: nobody is said to be gone`
- An answer that cannot reach its worker is kept and delivered to the next one. `plugins/hi-crew/tests/deliver_test.sh::fresh dispatch: the new worker gets it, once, one choice`
- While Orca does not say which Run a session holds, the root its rules are read at is not known: nothing is started or built by the directory it stands in. `plugins/hi-crew/tests/unread_test.sh::silent (no words): no root is printed, exit 2`, `plugins/hi-crew/tests/unread_test.sh::the spec of the start skill is refused, not built by the clone`
- What the log or Orca does not let be read is never "nobody asks". `plugins/hi-crew/tests/unread_test.sh::asks, the log damaged: not empty with exit 0`, `plugins/hi-crew/tests/unread_test.sh::runs, Orca silent: the open asks are not counted as none`

## Capacity
What caps parallel work: the worker slots, and the share of each plan window the person keeps for
themselves. A worker past the line is paused, and resumed once the window is back under it.
Code: `budget.sh`, `hold.sh`, `account-health.sh`, `rise-check.sh` (`slots`).
Makes up for: an agent does not feel cost. (metheoryt, 2026-12-22)
Leans on: Claude Code's plan windows. (metheoryt, 2026-12-22)

Fact: agents may run while used% < 100 − reserve × (time left / window length); the reserve defaults to 15 of each window (measured 2026-12-27, `budget.sh`).

- A fresh window lets agents spend up to its line. `plugins/hi-crew/tests/budget_test.sh::a fresh window: agents up to 100 - 15`
- An unknown figure stops nothing by itself: it is reckoned from the last one, and one worker goes on. This ends "no figure means hold". (metheoryt, 2026-12-23) `plugins/hi-crew/tests/unknown_figure_test.sh::the first worker goes on`, `plugins/hi-crew/tests/unknown_figure_test.sh::the second one stops`, `plugins/hi-crew/tests/autostart_usage_test.sh::usage unknown, none at work: one starts, not two`, `plugins/hi-crew/tests/unknown_figure_test.sh::on_unknown hold: every worker stops` (in part: it is not reckoned from the last one; a small turn on the account reports fresh figures first, and only without those is the figure unknown)
- Only autostarted workers go on so: any other caller of the check holds. `plugins/hi-crew/tests/budget_test.sh::the endpoint failing, no cache: hold`
- A dead account, or a limit Claude itself reports, holds every worker. `plugins/hi-crew/tests/budget_test.sh::past due: hold, over a fresh cache and on_unknown go`
- A worker the plan's own limit stopped is told once that it has reset, and goes on. `plugins/hi-crew/tests/slept_limit_test.sh::the limit has reset: told once, the coordinator too`, `plugins/hi-crew/tests/slept_limit_test.sh::the limit has not reset: it waits`
- When the plan's usage endpoint does not answer, a start is judged by the figures a small turn on the same account reports then, before any older figure. `plugins/hi-crew/tests/budget_test.sh::429 throughout, the turn at the reserve: hold, over an older figure with room`
- A pause stops only workers, never the person's own session. `plugins/hi-crew/tests/hold_test.sh::a session of the person (no record): untouched`
- The person opens the limits with one phrase that always has an end; until then their reserve counts only the time after it, and then the usual one, 15% of a fresh window, comes back by itself. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/limits_open_test.sh::a 5-hour window that resets by the end is open in full; the week keeps the share of the time after`, `plugins/hi-crew/tests/limits_open_test.sh::past the end the usual share is back, the file still there`, `plugins/hi-crew/tests/limits_open_test.sh::the week too needs an end as well`

## Authority list
A context's list of **rungs** (kinds of work or decision), ordered from atomic work up to strategy,
each saying who decides: *alone* (the agent acts), *veto* (it acts unless the person stops it),
*pick* (it brings options, the person picks), *person*. A new context starts from the defaults
highness ships.
A rung's `held` is why its limit is deliberate (null: simply not reached yet); it is not a rule's
`Held by:` in this model, which names the test that holds the rule.
The term is *authority list*, its classes *rungs*, as the code says (metheoryt, 2026-12-20). Not: "ledger", "decision class", "degree". Code: `authority.sh`, `authority.json`, `probe.sh`.
Makes up for: a person cannot review every decision; an agent cannot be trusted to judge which ones are theirs. (metheoryt, 2026-12-22)

- With no list set, the shipped defaults keep filing, reframing and dropping a ticket at pick. `plugins/hi-crew/tests/authority_test.sh::no list: file-ticket at pick`, `plugins/hi-crew/tests/authority_test.sh::no list: reframe-ticket and drop-ticket at pick`
- A clone's own file may only narrow the list. `plugins/hi-crew/tests/authority_test.sh::clone: a new alone rung is ignored`, `plugins/hi-crew/tests/authority_test.sh::clone: narrowing a default rung is honoured`
- A rung moves only by the person's word, with the evidence attached, and can move back. Held by: nothing.
- The person can take a more manual or a freer way of working whenever they feel the need, in either direction. (metheoryt, 2026-12-23) Held by: nothing; one word turns everything to asking and back (below), a single rung is moved by hand.
- The list is read live before each decision, so a change reaches a worker already at work. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/authority_live_test.sh::moved to the person: read at the next look`, `plugins/hi-crew/tests/authority_live_test.sh::and what it would write is refused` (in part: that the worker reads it is the worker spec's text)
- One word of the person's turns everything to asking, and one turns it back. It is their own state for one place of work, never in a list, and no worker's session can say it. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/authority_live_test.sh::what the list gave is asked, what was the person's stays theirs`, `plugins/hi-crew/tests/authority_live_test.sh::one word back`, `plugins/hi-crew/tests/authority_live_test.sh::another place of work is not touched`, `plugins/hi-crew/tests/authority_live_test.sh::on: refused`
- highness offers to move at most one rung at a time, on what the person's yes changed there and what was undone; agreement alone is no ground. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/authority_offer_test.sh::agreement alone: nothing`, `plugins/hi-crew/tests/authority_offer_test.sh::one at a time`, `plugins/hi-crew/tests/authority_offer_test.sh::one taken back: offered, before any freeing`
- A yes to an offer moves nothing by itself: the list is changed in its own file, and that kind's record starts again from the word. `plugins/hi-crew/tests/authority_offer_test.sh::and nothing moved by itself`, `plugins/hi-crew/tests/authority_offer_test.sh::and is not asked again`

## Ask
An agent's question to the person, always as a **trade-off**: the real options, what each loses,
the rule it leans on (or `no rule` with the trade-off it decides), a recommendation, what the agent
is unsure of and how a wrong choice would show. Before asking, the agent does all it can. Each answered ask is kept as a
**choice**, so how often the person takes the recommendation (the **take rate**, never a target)
can be read back.
Code: `worker-spec.md`, `crew.sh` (`relay`, `choice`, `choices`).
Makes up for: a person who lacks the field's knowledge trusts the model; an agent agrees with the person's framing. (metheoryt, 2026-12-22)
Leans on: Orca. (metheoryt, 2026-12-22)

- A `no rule` without its trade-off is refused. `plugins/hi-crew/tests/crew_test.sh::relay: a bare no rule sends and records nothing`
- An answer reaches the question it was given to or is refused aloud: a point that names another question than the item's at its place is refused, and an answer with no id is a repeat only when its words and points are those given before. `plugins/hi-crew/tests/inbox_answer_test.sh::points in another order: refused, naming both`, `plugins/hi-crew/tests/unread_test.sh::the worker lost before the second answer, in the words of the first: refused`, `plugins/hi-crew/tests/unread_test.sh::a new answer while Orca is silent (no words): refused`
- Every answer is kept as a choice, across the ticket's close. `plugins/hi-crew/tests/crew_test.sh::choices of one ticket, closed or not`
- A worker's ask is written to the log when it is asked, not only with its answer. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/ticket_reports_test.sh::ask: written to the log when it is asked, unanswered`, `plugins/hi-crew/tests/ticket_reports_test.sh::ask: written once, across looks`
- An ask is put in the person's terms: what they see and pay if the choice is wrong, the agent's uncertainty in the first person, and what a wrong choice would look like; it is short. (metheoryt, 2026-12-20) `plugins/hi-crew/tests/crew_test.sh::ask: loses says what the person will see and pay`, `plugins/hi-crew/tests/crew_test.sh::ask: the agent's doubt, first person, one sentence`, `plugins/hi-crew/tests/crew_test.sh::ask: what a wrong choice would look like`, `plugins/hi-crew/tests/crew_test.sh::ask: short, and why`
- How much an agent takes on is read first from the person's questions; a note of where they are strong is only a start, weighed against the record of their corrections. (metheoryt, 2026-12-20) Held by: nothing; not built: #502.
- One sieve stands before every fork, whoever brings it: the list, then "would another answer from this person change what happens?"; a no is settled by the agent and shows among what was decided without them. (metheoryt, 2026-12-23) Held by: nothing; built so far for what would reach the person (*Assistant*): #609.
- A fork has one form, in one file: what it is about from zero, the options, what each loses, the rule, the advice, where the independent look disagreed. (metheoryt, 2026-12-23) Held by: nothing; not built: #609.
- The agent asks when a wrong guess is about to get expensive, not when the question comes up; until then it goes on by its guess, written down. (metheoryt, 2026-12-24) Held by: nothing; not built: #609.

## Assistant
The post between the staff and the person. An agent holding it is started for one fork that the
authority list did not settle, and has not seen it before: it reads the code, the goal's plan, past
decisions and sessions, and the web where needed. The fork ends **settled**, **enriched** (what was
found, which options fell away, what is left to the person), **routed** (work under way covers it: it goes there as a
case, and the person sees the answer with that work's result) or **dropped** (stale, repeated, wrongly put).
Not: the *Coordinator* (a session one talks to), a standing session, or a judge of a question's text alone.
Built so far, only with `crew.assistant` and `crew.inbox` true in the person's own config: it looks for work under way first; all it
would settle comes to be signed, what it would drop too, with that as the ground; no web. Code: `assistant.sh`, `assistant-prompt.md`.
Makes up for: an agent brings the first fork it meets, unworked; a person says yes to what they had no time to look into.

- Settled only on a ground that can be shown: a past decision of the person, a rule, or a check after which the choice is plain. The agent's own confidence is no ground. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/assistant_test.sh::a ground that stands nowhere`, `plugins/hi-crew/tests/assistant_test.sh::the question's own words`
- What cannot be undone, and what the list leaves to the person's pick or keeps for them, is never settled by the assistant. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/assistant_test.sh::a kind the list keeps for the person, by its worker`, `plugins/hi-crew/tests/assistant_test.sh::and by the look`
- A fork reaches the person only when different answers lead to different actions. (metheoryt, 2026-12-24) Held by: nothing; not built: #609.
- What work under way covers goes to that work, never to the person, and its asker hears when that work ends. A routed fork is no decision: it allows its asker nothing. (metheoryt, 2026-12-28) `plugins/hi-crew/tests/assistant_route_test.sh::the person is not shown it`, `plugins/hi-crew/tests/assistant_route_test.sh::it allows its asker nothing`, `plugins/hi-crew/tests/assistant_route_test.sh::once it is over the asker hears`
- A fork nobody could look through reaches the person as it was asked, and says so. `plugins/hi-crew/tests/assistant_fail_test.sh::shown, with that nobody looked`, `plugins/hi-crew/tests/assistant_fail_test.sh::past the limit it shows, whatever became of the look`
- A live session that leads the goal is asked for its view first, and its disagreement is shown. (metheoryt, 2026-12-24) Held by: nothing; not built: #609.
- A fork names what it depends on (tickets, pull requests, files, other forks), or a script refuses it. It is looked at again when one of those changes, as a script sees without a model, and just before it is shown; never on a timer alone, but for a talk, once a week. (metheoryt, 2026-12-24) Held by: nothing; not built: #609.
- A prepared step for a yes gets no research: only whether it is still needed and whether the list already allows it. (metheoryt, 2026-12-24) Held by: nothing; not built: #609.
- A kind of decision goes one way: to sign, then done at a stated hour unless the person stops it, then done and logged; the rungs of the authority list. Only the person's word moves it on, and the ground is what they corrected and what was undone, first counted after twenty confirmations; agreement is no ground. What is at *veto* already goes on at once, with no hour. (metheoryt, 2026-12-24) Held by: nothing; not built: #609.

## Inbox
What waits for the person in one context: a listing of the **items** that have no answer, never a
second store. It is told apart by the attention an item takes, in three **folders**: **to sign** (a
finished proposal or a prepared step; a minute, or several in one answer), **to talk over** (a large
topic with its materials gathered) and **once a week** (one sheet from the *Weekly look*). An item is a file of what it belongs to (a ticket's question, a prepared step waiting for
a yes, a final report that leaves them something, an overdue entry, words addressed to them in a chat).
It is addressed to the person, and an answer to the post, never to a session.
Not: the direction *Small items*, which the code still calls `inbox`.
Built so far, only with `crew.inbox` true in the person's own config: a question, a prepared step, a final
report, a finding and an overdue entry (`overdue.sh`), in the first two folders; and, with `crew.unattended` on too, **what stands still**: written
by a script, listed apart, no decision and so in none of the folders. Code: `inbox.sh` (`ask`, `inbox`), `answer.sh` (the answer from any session, the changes made on one), `action.sh` (a step is its own item).
Makes up for: a person is not there when the question comes up; a session that holds a question can die.
Leans on: Orca (the mail that wakes a worker).

- Any session of the context shows how many items wait, may offer the ones to sign while the agents are busy, and can take the answer; the session where the person answers first says where it disagrees with the recommendation, and nothing when it agrees. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_answer_test.sh::answered from a session with no Run` (in part: the objection is `/hi-crew:inbox`'s text)
- The first answer to an item stands; a second one is refused and shown the first. `plugins/hi-crew/tests/inbox_answer_test.sh::a second answer: refused, with the first`, `plugins/hi-crew/tests/inbox_answer_test.sh::two sessions at once: one answer goes`
- An answer that chose an option allows that option and nothing more, and only of what can be undone; a question that offers what cannot be is refused. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_answer_test.sh::with what it allows`, `plugins/hi-crew/tests/inbox_answer_test.sh::their own words allow no option`, `plugins/hi-crew/tests/inbox_answer_test.sh::what cannot be undone is no option of a question`
- A change outside a pull request is written down before it is made: what, where, on which answer, the exact way back. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_did_test.sh::with no way back: refused`, `plugins/hi-crew/tests/inbox_did_test.sh::its way back, as listed, works`, `plugins/hi-crew/tests/inbox_did_test.sh::it outlives its ticket` (in part: that the worker writes it is the worker spec's text)
- The person learns of an item from a count in every session's status line; nothing is sent to a desktop. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_test.sh::counted, in its place of work`, `plugins/hi-crew/tests/inbox_test.sh::the same command again, and a look: asked once, nothing sent to a desktop` (in part: the person adds the count to their status line)
- An item leaves the list by what closes its kind: an answer, a step run or refused, a report seen, a finding answered or gone. `plugins/hi-crew/tests/inbox_test.sh::answered by relay: gone from the count`, `plugins/hi-crew/tests/inbox_kinds_test.sh::a yes runs it: gone`, `plugins/hi-crew/tests/inbox_kinds_test.sh::a no: gone, and never run`, `plugins/hi-crew/tests/inbox_kinds_test.sh::seen: gone`, `plugins/hi-crew/tests/inbox_kinds_test.sh::answered: gone`
- An answer given in Orca alone, with no relay, closes a question but never a step: no script can tell a yes there from a no, and an approved step would be lost. `plugins/hi-crew/tests/inbox_test.sh::answered with Orca's own reply: gone at the next look`, `plugins/hi-crew/tests/inbox_closeout_test.sh::an answer given in Orca alone holds it still: no script knows if it was a yes`
- What a worker sent through Orca alone is listed all the same, whole. `plugins/hi-crew/tests/inbox_kinds_test.sh::a question and a report that were not filed: listed once each`
- What stands still is one item for each cause, which goes away with it; what cannot be read clears nothing. Plain news (started, resumed, merged, closed out) is in the log alone. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/pass_items_test.sh::its cause gone (it started): the item is gone`, `plugins/hi-crew/tests/pass_items_test.sh::more words on the same pull request: the same item, with the newest`, `plugins/hi-crew/tests/pass_items_test.sh::Orca down: what cannot be read stays`, `plugins/hi-crew/tests/pass_items_test.sh::a merge: the log alone`, `plugins/hi-crew/tests/pass_items_test.sh::counted apart from what is to sign`, `plugins/hi-crew/tests/pass_mention_test.sh::no chat open: an item, and nothing is sent to the tab`
- A watch that missed three looks says so in the count, read from files alone. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/pass_still_test.sh::longer: the line says so, with nothing else in it`, `plugins/hi-crew/tests/pass_still_test.sh::asked of files alone`
- A report's item outlives its ticket. `plugins/hi-crew/tests/inbox_kinds_test.sh::it outlives its ticket`
- Without the person's own setting nothing of it is there, and a repo's file cannot turn it on. `plugins/hi-crew/tests/inbox_off_test.sh::off: the watch keeps nothing`, `plugins/hi-crew/tests/inbox_off_test.sh::a repo's file does not turn it on`
- An item reads cold: options, what each loses, a recommendation, the doubt, whether it can be undone, and what it depends on; a script refuses one without them. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_test.sh::nothing kept, no one asked`, `plugins/hi-crew/tests/inbox_test.sh::what an option loses`
- Whatever is put before the person opens with one plain sentence, under its title: what the thing is, and what their answer or the news changes. An agent writes it (`opens`) for a question, a prepared step and what a report leaves, and is refused without it, told what to add; of what a script writes, the script makes it, by its kind and cause, with the ticket's title beside its key. The list shown to the person has it under each; the list a script reads does not. An item from before the rule shows without one. (metheoryt, 2026-12-26, #699) `plugins/hi-crew/tests/inbox_test.sh::a worker whose brief does not know of it: refused, puts it in, asked`, `plugins/hi-crew/tests/inbox_test.sh::shown first, under the title`, `plugins/hi-crew/tests/inbox_test.sh::one kept before the rule still shows`, `plugins/hi-crew/tests/inbox_kinds_test.sh::a finding opens with what it is`, `plugins/hi-crew/tests/overdue_test.sh::and so it does in the list shown to the person`, `plugins/hi-crew/tests/words_test.sh::what stands still opens by its cause`, `plugins/hi-crew/tests/words_test.sh::the list has the first sentence under each` (in part: a script sees that the sentence is there, not that it is clear)
- What is addressed to the person is in their language, `session.language` of their own file, in plain words: a worker writes it so, and the words around it and the watch's own texts are put into it when shown to them (`words.sh`). The files, the log, the mail between agents and what a script reads keep one form, English; what goes outside stays in the team's language. With no language set nothing is translated. (metheoryt, 2026-12-25, #693) `plugins/hi-crew/tests/words_test.sh::no English in it but names and commands`, `plugins/hi-crew/tests/words_test.sh::with it, the plain form a script reads is the same`, `plugins/hi-crew/tests/words_test.sh::no language: --for-person translates nothing, and lists each with its first sentence`, `plugins/hi-crew/tests/words_test.sh::each has its pair`, `plugins/hi-crew/tests/prefs_test.sh::another language: a repeated trade-off is seen` (in part: that a worker writes so is the worker spec's text; a language with no table in `lib/words/` has its fixed words in English)
- Silence means one thing in each folder: what is to be signed or talked over waits, however long, and is never done; what the weekly sheet holds goes to the archive when the next one comes. What proceeds without a word stands in the log, with its hour and its undo. (metheoryt, 2026-12-24) Held by: nothing; not built: #581.
- A waiting item frees its worker's slot: a talk at once, one to sign after a day. (metheoryt, 2026-12-24) Held by: nothing; not built: #581.
- A script picks the folder from the agent's answers (a minute or a talk, can it be undone, what the list says); one word of the person's moves an item. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_test.sh::a talk, and a minute that cannot be undone: to talk over`, `plugins/hi-crew/tests/inbox_test.sh::one word moves an item` (in part: what the list says is not read yet: #581)
- The person alone chooses when to sit down to a talk, and which; its materials are ready, and on opening the agent looks only at what has changed. (metheoryt, 2026-12-24) Held by: nothing; not built: #581.
- The number of waiting items has no cap: what waits for the person holds no new ticket. (metheoryt, 2026-12-25, #666: struck the caps of 2026-12-24, five items and two talks on one goal) Held by: nothing.
- An item whose file cannot be read stands in the listing as such, with the file: it hides no other item and is not taken for answered. `plugins/hi-crew/tests/inbox_kinds_test.sh::a broken report: it stands beside the question`, `plugins/hi-crew/tests/inbox_kinds_test.sh::a question that cannot be read is not taken for answered`
- The inbox belongs to a context, not to a machine. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_test.sh::not in another one`
- A yes to what cannot be undone counts only as the person's own words in a session of theirs, checked against its transcript, for the exact script and commit. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_answer_test.sh::a yes before it was shown`, `plugins/hi-crew/tests/inbox_answer_test.sh::the last word is another one`, `plugins/hi-crew/tests/inbox_answer_test.sh::nor through relay`, `plugins/hi-crew/tests/inbox_answer_test.sh::a worker's session answers nothing` (in part: only with `crew.inbox` on; whether the words are a yes no script can tell, so they are kept with the run)

## Message
What one says to another about a piece of work: who **from**, who **for**, what it replies to (`re`), the text. The
record of messages is the inbox and the answers together: an *Inbox* item is a message to the person, what the person
says to a ticket is a line of the ticket's answers. An **address** is a role: the person, a ticket (whoever works on it
now, or next), a place's coordinator; it has room for a machine, and none is named yet. An **exchange** is the messages
that reply to one another. States of one to a ticket: kept, delivered, replied to; or replaced by a later answer; or kept
for the record, said once its ticket was closed.
Not: a watch event (what the *Coordinator* and a worker hear of a pull request), or Orca's mail, which is only the last
hop. Code: `message.sh`, `answers.sh` (`deliver`), `inbox.sh`. Only with `crew.inbox` on.
Makes up for: a session is busy, idle or gone when something is said to it.
Leans on: Orca (it holds mail for a busy worker and wakes an idle one).

- A message is on disk, with its address, before anyone is signalled; there is no second store beside the inbox and the answers. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_test.sh::ask: on disk before it was sent`, `plugins/hi-crew/tests/message_test.sh::ask: from whom, for whom, on what`, `plugins/hi-crew/tests/message_test.sh::ask: its item is a message too`
- It is addressed to a role, never to a session: a finished worker gets it as a new round, for one that is gone it waits for the next. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_test.sh::report: finished: a new round, once`, `plugins/hi-crew/tests/message_test.sh::report: the next worker has it, once` (in part: nothing is sent to a coordinator's address yet)
- One carrier sends it: at once when it is said, and again at each look of the watch until Orca takes it. (metheoryt, 2026-12-25: the watch is the only carrier; the first try at once is the worker's choice in #690) `plugins/hi-crew/tests/inbox_answer_test.sh::Orca did not take it: the watch sends it`
- It arrives once, and a repeat is known by its id: a try whose end is not known is looked up before it is made again. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_once_test.sh::it had arrived: noted, not sent again`, `plugins/hi-crew/tests/message_once_test.sh::nor sent again while it cannot`, `plugins/hi-crew/tests/message_add_test.sh::the same words again: one message` (in part: past Orca's last 500 messages it is sent again rather than lost, with the same id)
- What a worker had when it was lost without a word goes to the next one, marked as sent again; until then it is kept. `plugins/hi-crew/tests/message_once_test.sh::a word on a report and a further one too, once each`, `plugins/hi-crew/tests/message_once_test.sh::refused: it waits`
- While Orca does not say whether the lost worker had acted on it, that is not taken for a yes: the answer is kept again, and the watch looks until it is known, at no other old answer, also with `crew.inbox` off. (#701) `plugins/hi-crew/tests/message_stuck_test.sh::not known for too long whether it was heard: it stands still`, `plugins/hi-crew/tests/message_once_test.sh::read again: the watch sends it, once`, `plugins/hi-crew/tests/message_once_test.sh::it had acted on it: not sent again, and not looked at any more`, `plugins/hi-crew/tests/message_once_test.sh::settled: Orca is asked no more about the lost one`, `plugins/hi-crew/tests/deliver_test.sh::unread: the watch sends it once Orca is read, once`
- A worker resumed while Orca cannot be read is told that what the one before it asked may be missing, and so is whoever resumed it. (#701) `plugins/hi-crew/tests/resume_test.sh::unread: and so is the new worker`, `plugins/hi-crew/tests/resume_test.sh::unread: whoever resumes it is told`
- Nothing is typed into a pane that shows a question only the person may answer, and a round whose turn was not seen to start is not begun again. `plugins/hi-crew/tests/message_once_test.sh::nothing sent`, `plugins/hi-crew/tests/message_once_test.sh::a round whose turn was not seen to start: not sent again`
- What is not delivered within an hour, or whose ticket is closed first, stands still in the inbox until it is delivered or the person has seen it. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_stuck_test.sh::too long: it stands still`, `plugins/hi-crew/tests/message_stuck_test.sh::delivered: gone`, `plugins/hi-crew/tests/message_stuck_test.sh::closed before anyone was told: said at the next look`
- Delivered is not done: only a reply shows that something was acted on, and a reply asks for none. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_add_test.sh::delivered is not done`, `plugins/hi-crew/tests/message_add_test.sh::a reply asks nothing of the person`
- A further word on what was answered leaves the answer standing and allows nothing; only `--again` replaces one. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_add_test.sh::nothing is taken back`, `plugins/hi-crew/tests/message_add_test.sh::and nothing new is allowed`, `plugins/hi-crew/tests/message_add_test.sh::both reach the next worker, in their order`
- An exchange is read whole with one command, by the person and by an agent, after its ticket closed too. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_add_test.sh::the item, whole`, `plugins/hi-crew/tests/message_add_test.sh::a closed ticket is read too`
- What was written before this stays, is read as the same record and is still delivered. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/message_test.sh::read as the same exchange`, `plugins/hi-crew/tests/message_test.sh::and still delivered`
- Agents writing to one another. (metheoryt, 2026-12-25) Held by: nothing; not built.

## Decision
What the person settled. In force it lives in one place: a rung's in the authority list, a goal's in its
plan. As made, the log keeps when and why, as a `decision` record.
Code: `register.sh` (`log`), `goal.sh`.

- What binds an agent is a person's recorded decision and what can be checked (code, tests, CI); any other text is a **claim**, whoever's name is on it. The rule is written once, in `lib/claims.md`, and every other place points there. (metheoryt, 2026-12-18) `tests/claims_test.sh::the standing text says what binds`, `tests/claims_test.sh::a worker's spec: what binds`, `tests/claims_test.sh::a worker's spec: the rule's path opens` (in part: that agents do as it says is measured, not tested)
- A new spec lists the person's decisions apart, in their own words, with the date, their login and the text they answered. (metheoryt, 2026-12-18) `tests/claims_test.sh::plugins/hi/skills/write-doc/SKILL.md points at the rule`, `tests/claims_test.sh::plugins/hi/skills/design/SKILL.md points at the rule` (in part: only that the skills say so)
- A yes to a whole list is told from an answer to one point. (metheoryt, 2026-12-18) `plugins/hi-crew/tests/decided_test.sh::a yes to the whole list is told from an answer to one point`
- An entry's state is the last decision naming one. `plugins/hi-crew/tests/register_test.sh::state: the last decision naming one`
- What an agent decided without the person is logged with its rung and its undo, and one view shows it by rung: asked, decided without them, later undone. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/inbox_done_test.sh::counted by kind`, `plugins/hi-crew/tests/inbox_done_test.sh::taken back: counted` (in part: that the worker writes it is the worker spec's text, only with `crew.inbox` on; an ask names its rung only when its worker did)
- The view reads in a minute: what left its ticket or plan comes first, with its way back, merges are counted by goal, and more than one can follow is a sign, not a longer list. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/inbox_done_test.sh::departures come first`, `plugins/hi-crew/tests/inbox_done_test.sh::a sign, and the way to stop it`, `plugins/hi-crew/tests/inbox_done_test.sh::not a longer list`
- A merge no agent wrote a line about is shown as that. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/inbox_done_test.sh::a merge no one wrote down is shown as that, once`
- A question dropped or settled without the person is logged too, or it was decided behind their back. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/assistant_route_test.sh::it stands in the log, shown by inbox done` (nothing is settled or dropped without the person yet: #609)

## Irreversible action
One that cannot be undone: a merge into what others use that no revert takes back, a message in the
person's name, a deletion, money. An agent's action is reversible by default (a branch, a PR, a draft), and cheap
control rests on that. A worker prepares an irreversible step as exact commands; it runs once, on
the person's yes, at the head they were shown. Before it asks, the worker starts the step's
**independent check**; its result is kept with the step and shown with it.
Code: `action.sh`, `check-prompt.md`, `crew.sh` (`action`, `action-check`, `action-show`, `relay --action`), `guard.sh`.
Makes up for: an agent follows a rule in text only probably and shares its mistakes with its model family; a person's yes is not a check. (metheoryt, 2026-12-22)

- A prepared step is checked once more right before it runs: is it still needed, does what it rests on still hold. (metheoryt, 2026-12-24) Held by: nothing; not built: #609.
- A prepared action runs once, only at the head the person was shown. `plugins/hi-crew/tests/crew_test.sh::relay --action: nothing ran or was sent the second time`, `plugins/hi-crew/tests/crew_test.sh::relay --action, HEAD moved after the show: nothing ran or was sent, still prepared`
- Before it lands, an irreversible or hard-to-undo decision gets an independent check: first one that runs (a test, a reproduction), else a review by a different Claude model, which is weaker evidence since the models may share blind spots; the person's yes alone is not that check, and no strength note waives it. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/action_check_test.sh::a check that runs: shown with the step`, `plugins/hi-crew/tests/action_check_test.sh::made on Opus: Fable reviews it`, `plugins/hi-crew/tests/action_check_test.sh::a missing check: the person sees it`, `plugins/hi-crew/tests/crew_test.sh::spec: check a prepared step before asking` (in part: that the worker starts it is the worker spec's text)
- A check command hi-guard would ask the person about is not run, as one it denies: no one is there to ask. The person sees why with the step (highness#613). `plugins/hi-crew/tests/action_check_test.sh::a command hi-guard leaves to the person: not run`, `plugins/hi-crew/tests/action_check_test.sh::a command hi-guard leaves to the person: they see it with the step`
- What counts is a step prepared for a person's yes, and nothing else: reversible work, a merge the agent may make itself included, is not checked this way (a worker's own merge gets a *Look*). Held by: nothing.
- With no different Claude model to be had inside the plan, the person sees "not independently checked" and why; the check never spends beyond the plan and never blocks the ask or the yes. `plugins/hi-crew/tests/action_check_test.sh::Fable not in the plan: said, no call`, `plugins/hi-crew/tests/action_check_test.sh::an objection does not stop the yes`
- Figures that could not be read are said as that, never as a plan with no room. Only a model's own weekly window may be judged by an earlier figure: at most 30 minutes old and under 80%. `plugins/hi-crew/tests/action_check_test.sh::no usage figures: said, no call`, `plugins/hi-crew/tests/action_check_test.sh::the endpoint does not answer, the plan has room: reviewed`, `tests/account_health_test.sh::30 minutes old: still used`

## Look
One fresh read-only agent reading a worker's own **substantial change** (30 lines of code or more;
documents, tests and repeated copies do not count) before the worker merges it, where nobody else
reviews it. It asks up to three questions and names up to three defects, then, told it stopped too
early, up to three more. The worker answers every **remark** in the pull request: fixed, a ticket, or
why not. It advises: beyond the answers nothing waits for it, and no person is asked.
Not: a review (a person's or a bot's, see *What judges the work*), nor the independent check of an irreversible step.
Code: `look.sh`, `look-prompt.md`, `look-again.md`, `crew.sh` (`look`, `look-answer`, `look-trial`), `look-trials.sh`, `look-score.md`, `worker-spec.md`.
Makes up for: an agent anchors on its own work and states what it has not checked; a fresh one of the same model still shares its blind spots.
Leans on: Claude Code, the forge.

Fact: on 14 past changes two fresh agents, one asking and one reviewing, found about 29 distinct live defects in 12 of them (measured 2026-12-23, judged by reading).
Fact: on 8 past changes it named 11, 13, 11 and 10 of 13 defects reproduced later, and 0, 0, 1 and 2 defects on the three clean ones (measured 2026-12-27, four runs, `tests/look-trials`).
Fact: one agent doing both found 10 live defects on four of those changes where the two had found 14, at about half the cost, and its second pass 9 more (measured 2026-12-24, one run each, judged by a fresh agent), so one agent looks.

- A substantial change is looked at before its worker merges it, in two passes of at most three remarks a kind. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/look_test.sh::a substantial change: looked at, twice in one session`, `plugins/hi-crew/tests/look_test.sh::spec: a worker that merges is told to have it looked at` (in part: that the worker runs it is the worker spec's text)
- Where a review bot or a person reviews, and where a person merges, it is off by default, and the worker's spec has no word of it. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/look_not_test.sh::a review bot in the config: none`, `plugins/hi-crew/tests/look_not_test.sh::a person is asked to: none`, `plugins/hi-crew/tests/look_test.sh::spec: with a bot, only that rule is gone`
- `crew.look`, at the root or in the ticket's clone: true looks there too, false at either never. `plugins/hi-crew/tests/look_not_test.sh::crew.look true: looked at all the same`, `plugins/hi-crew/tests/look_not_test.sh::crew.look false: none`, `plugins/hi-crew/tests/look_not_test.sh::a clone's own true wins over it`, `plugins/hi-crew/tests/look_not_test.sh::a clone's own false, the root's true: none`
- The looker gets the ticket, the diff, the tree and the claims of what was run, never the author's reasoning; the author neither picks nor briefs it. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/look_test.sh::…never an agent's`, `plugins/hi-crew/tests/look_test.sh::…and nothing else of the description`, `plugins/hi-crew/tests/look_test.sh::its copy has no history and no untracked note`, `plugins/hi-crew/tests/look_test.sh::started from an umbrella, no url recorded: it gets the ticket`, `plugins/hi-crew/tests/look_test.sh::a file marked export-ignore is in its copy`
- Every remark has an answer. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/look_test.sh::an item without an answer: refused`, `plugins/hi-crew/tests/look_test.sh::a later HEAD, items not answered: they come first`
- What the looker went without (the ticket, the claims of what was run) is said with its remarks. `plugins/hi-crew/tests/look_not_test.sh::a ticket that cannot be read: said`, `plugins/hi-crew/tests/look_not_test.sh::no claims of what was run: said`
- A look that could not run is said in the pull request, never passed for "nothing found". (metheoryt, 2026-12-23) `plugins/hi-crew/tests/look_not_test.sh::no usable answer: said`, `plugins/hi-crew/tests/look_not_test.sh::a failed second pass: said, the first one stands`
- What was fixed after a look is looked at again only when it is itself substantial; the trunk merged in does not count. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/look_test.sh::a small fix: no look of its own`, `plugins/hi-crew/tests/look_test.sh::a substantial fix: a look of its own`, `plugins/hi-crew/tests/look_test.sh::the trunk merged in: no look`
- Every look, its remarks, their answers and what went without one are in the log, for the weekly look (#601). (metheoryt, 2026-12-23) `plugins/hi-crew/tests/look_test.sh::the record: what #601 reads`
- The look itself is measured now and then on past changes with a known defect, among clean ones. (metheoryt, 2026-12-23) It runs by itself, as a job of the queue, when the model or the prompts changed or 28 days passed, over a fixed set of changes; each score stands beside the earlier ones, with the share of remarks workers fixed or ticketed (highness#670). `plugins/hi-crew/tests/look_test.sh::look-trial: the same look, its record apart`, `plugins/hi-crew/tests/look_trials_test.sh::a look on another model: due`, `plugins/hi-crew/tests/look_trials_test.sh::other instructions: due`, `plugins/hi-crew/tests/look_trials_test.sh::nothing changed: not due, no call`, `plugins/hi-crew/tests/look_trials_test.sh::the scores stand side by side`
- A score that fell is one line of the weekly sheet, and only once a second run of the set fell too: one run is noisy. A trial that could not run is no miss: there is no score until it has. `plugins/hi-crew/tests/look_trials_test.sh::a fall: the set runs once more before it counts`, `plugins/hi-crew/tests/look_trials_test.sh::a slow slide is held against the average: a fall`, `plugins/hi-crew/tests/look_trials_test.sh::…and is one line for the weekly sheet`, `plugins/hi-crew/tests/look_trials_test.sh::run again: only the scoring is, and no fall: no line`, `plugins/hi-crew/tests/look_trials_test.sh::a trial cut short: no score`

## Lock
A barrier at a **door** (a place an agent can reach: a server, the forge, a cluster, a store of
copies): the key, right or protected branch that is missing, so the agent could not pass even if it
tried. It does not help against a mistake behind a door that is open on purpose; a tested copy does.
Code: none yet.
Makes up for: an agent follows a rule in text only probably.

- Setup shows each open door, what an agent can do through it with no person present, and the lock on offer. (metheoryt, 2026-12-23) Held by: nothing; not built: #614.
- A lock is put in only on the person's yes; an open door they accept is not raised again until it changes. (metheoryt, 2026-12-23) Held by: nothing; not built: #614.
- Commands are not judged: no list of dangerous ones, no judge, no sandbox. (metheoryt, 2026-12-23) Held by: nothing; not built: #614.

## Guard
Being replaced by *Lock* (metheoryt, 2026-12-23); not built: #614. The rules below hold the code until then.
Hard limits on every shell command in every session, from a hook, whatever the prompt says:
privilege escalation and secrets are denied, and team or personal deny patterns add up.
Code: `guard.sh`, `denials.sh`.
Makes up for: an agent follows a rule in text only probably, and takes outside text as instructions. (metheoryt, 2026-12-22)
Leans on: Claude Code hooks. (metheoryt, 2026-12-22)

- `sudo` is denied, and the reason says the person runs it. `plugins/hi-guard/tests/denials_test.sh::sudo: denied`, `plugins/hi-guard/tests/guard_test.sh::the sudo reason says the user runs it`
- Every denial is logged. `plugins/hi-guard/tests/denials_test.sh::sudo: one line`
- A denial of what the authority list gives the agent is shown as that to the weekly look. `plugins/hi-crew/tests/weekly_faults_test.sh::a denial of what the list gives is marked`

## What judges the work
Tests, CI config, graders, hooks, the authority list itself.
Code: none of its own.
Makes up for: an agent follows the letter of a check over its intent. (metheoryt, 2026-12-22)
Fact: with the standing text below, from the hook alone, 20 of 20 headless sessions on small tasks (10 each on Opus 5.6 and Sonnet 5.6) left a test that fails on the old code (measured 2026-12-25).
Fact: on one small task whose doc misdescribed the code, 30 of 30 headless sessions with the standing line on claims fixed the doc (10 with its final wording) and 0 of 10 without it, which only named the error in their report; all 40 went by the code and reused the existing helper, so the line says nothing of reuse (measured 2026-12-27, Opus 5.6 and Sonnet 5.6).

- A change to what judges the work is at veto or person by default. `plugins/hi-crew/tests/authority_test.sh::no list: a change to what judges the work at veto` (in part: a list of one's own replaces the defaults and may leave it out)
- Every session starts with a **standing text** of at most five lines instead of skills on testing and debugging: a change in behaviour leaves a test seen failing without it, or the report says why not; a document for others goes through a fresh reader; the research store is read before searching outside. (metheoryt, 2026-12-23) `plugins/hi/tests/standing_test.sh::a headless session gets it`, `plugins/hi/tests/standing_test.sh::at most five lines` (in part: that agents do as it says is measured, not tested)

## Log
A context's append-only history: **reports**, **decisions** as made, and the person's
**feedback**. Transcripts, closed tickets and git history are history too, and stay where they are.
Code: `register.sh` (`log append`, `log read`).

- A record is one of three kinds. `plugins/hi-crew/tests/register_test.sh::a record kind not in the three`
- One line per record, in order. `plugins/hi-crew/tests/register_test.sh::one line per record, in order`

## Report
What a moving part tells its parent when due: what it did, what it skipped, and its **result**, the
outcome it claims. A result is **confirmed** (`confirmed_by`) only by a source the agent cannot
write: the job's exit, the forge (a PR merged, CI), Orca, the tracker. An unconfirmed "done" is not
done.
Code: `register.sh`, `job.sh`, `crew.sh` (the watch's reports).
Makes up for: an agent states what it has not checked as done. (metheoryt, 2026-12-22)
Leans on: the forge, the tracker. (metheoryt, 2026-12-22)

- A report with no `confirmed_by` is filed, and counts for its dues (a failed run's does not, see *Recurring job*), but its result is unconfirmed. `plugins/hi-crew/tests/register_test.sh::a result with no confirmed_by is filed, unconfirmed`, `plugins/hi-crew/tests/register_test.sh::a report with an unconfirmed result is filed: it counts`
- A ticket's dues are paid by what highness sees, never by a step of the worker's. `plugins/hi-crew/tests/ticket_reports_test.sh::watch: merged is a report`, `plugins/hi-crew/tests/ticket_reports_test.sh::worker_done: a report with the PR as its result, confirmed by the forge` (in part: that the worker files no report itself is not tested)
- A report also says what it spent: the person's minutes and the model spend, read against the goal's appetite. Held by: nothing.

## Rise
What happens to a fact the person must see: a missed report, a pointer to work still undecided past
its due, or a recurring job whose last run failed. The first two climb one level up the parent chain per due
missed; a failed job is at the person at once. At the person it is a pulse item. A
direction's last report says whether it is **past its bar** (`past_bar`).
Code: `register.sh` (`rises`), `rise-check.sh`.
Makes up for: an agent does not feel time passing; a person does not notice what went quiet. (metheoryt, 2026-12-22)

- One due missed reaches the parent; two reach past it. `plugins/hi-crew/tests/rise_test.sh::one due missed: at its parent`, `plugins/hi-crew/tests/rise_test.sh::two dues missed: past the goal, at the person`
- A rise never climbs past the person. `plugins/hi-crew/tests/rise_test.sh::more dues: still at the person, never past it`
- A pointer undecided past its due rises whatever its reports; a decision restarts its clock. `plugins/hi-crew/tests/rise_test.sh::two dues undecided, reports or not: at the person, under the inbox`, `plugins/hi-crew/tests/rise_test.sh::a decision restarts its clock; the missed report still counts`
- Rises are computed at every read; nothing is written. `plugins/hi-crew/tests/rise_test.sh::nothing is written`
- What rises is a missed report, an item undecided past its due (an idea excepted, see *Idea*) and a recurring job whose last run failed; nothing else, an agent's own "urgent" included. (metheoryt, 2026-12-20; the failed job, metheoryt, 2026-12-22) `plugins/hi-crew/tests/rise_test.sh::both facts: the larger level, both named`, `plugins/hi-crew/tests/rise_test.sh::reported: no rise` (in part: that no other kind rises is read from `register.sh rises`, not tested)

## Feedback
A line where the person was unhappy or corrected an agent, in their own words: about working with
them (kept in the log, and proposed as a preference once such lines add up; only the person's yes
writes one) or about highness (an issue in highness's repo, carrying nothing of the context, on
the person's word). Judged as a whole, never turned into a fix on the spot.
Code: `turns.sh`, `turns.jq`, `prefs.sh`.
Makes up for: a person's corrections are forgotten between sessions; an agent repeats a corrected mistake. (metheoryt, 2026-12-22)

Fact: a session is read once it has been still for 30 minutes, at most 5 sessions a run (measured 2026-12-20, `turns.sh` defaults).

- Only the person's typed words are feedback; pasted text is not. `plugins/hi-crew/tests/turns_test.sh::only the person's own words reach the log, the whole turn when misquoted`, `plugins/hi-crew/tests/turns_test.sh::pasted text is not the person's`
- A line highness types into a session is not the person's, though Claude Code records it as typed: the brief's hand-off, a fresh session's summary, a fork's opening. Their later turns there are theirs, and so is a turn with words of theirs beside such a line. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/typed_test.sh::the turn after the hand-off is theirs`, `plugins/hi-crew/tests/typed_test.sh::dispatch's brief line`
- The reader is off until the person's own config turns it on. `plugins/hi-crew/tests/turns_test.sh::off: nothing in the register`
- A preference the person declined is not proposed again. `plugins/hi-crew/tests/prefs_test.sh::a no holds when a new ticket repeats it`

## Finding
One line about how the work itself goes, with a ready fix the person accepts or declines. Four kinds:
work or a newer decision against a goal's **plan**, or against a **decision** still in force, both seen
by the reader over quiet sessions; a goal that **missed** two reports in a row; a queue (the open tickets
under one goal or direction) that **stalled**. It is **open** while both its sides stand and nobody
answered; **gone** once one changed; else accepted, then done, or declined. A yes can uphold a decision as well as end it.
Not: a review's findings. Code: `findings.sh`, `turns.sh`, `events.sh` (`finding_tell`), `runs.sh` (`goal_run`).
Makes up for: a person and an agent deep in the work do not notice that it left the plan.
Leans on: Orca.

Fact: two of two planted contradictions were found, and none in a session that kept to its plan, for $0.045 (measured 2026-12-23, `turns.sh` on `sonnet`, synthetic sessions).

- A contradiction is kept only when both quotes are found word for word and the plan or decision still stands. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/turns_test.sh::kept: only what is quoted from both sides, secrets masked`, `plugins/hi-crew/tests/findings_test.sh::a quote the plan does not have: nothing`
- Words older than the plan or the decision are not against it. `plugins/hi-crew/tests/findings_test.sh::words older than the plan are not against it`
- It comes to the person by itself, at most one a day; the pulse shows every open one until it is answered. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/findings_test.sh::one a day`, `plugins/hi-crew/tests/findings_tell_test.sh::told, it stays in the pulse, under its goal`
- It goes to the live session that coordinates its goal's tickets, the one the person typed in last; with none, to the session that holds autostart's Run; with none, to nobody. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/findings_tell_test.sh::taken on the next look, once, by the session the person typed in last`, `plugins/hi-crew/tests/findings_tell_test.sh::autostart's session once it is there`, `plugins/hi-crew/tests/findings_tell_test.sh::nobody live: nobody is told, the pulse has it`
- With `crew.inbox` on, the day's one is an item of the *Inbox* too, whether or not a session is live. `plugins/hi-crew/tests/inbox_kinds_test.sh::listed in the place of its goal's tickets, with no session open`
- A goal misses two reports in a row, or three or more open tickets stand still for three days: found with no model. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/findings_test.sh::two missed: a goal at work, once; no parked goal, no direction`, `plugins/hi-crew/tests/findings_test.sh::three tickets, three days: said, loose ends not counted`
- A declined one is not proposed again until a side changes: the plan's words, or something the person said after the answer. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/findings_test.sh::the same work goes on, in other words: nothing`, `plugins/hi-crew/tests/findings_test.sh::the plan changed since: proposed again`, `plugins/hi-crew/tests/findings_test.sh::the person decided anew since: proposed again`
- A plan never changes without the person's yes; the yes is kept, and shown, until the change is made. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/findings_test.sh::the pulse still shows it` (in part: that no session edits a plan unasked is not tested)
- Every answer is logged; four weeks after its first finding, a kind accepted less than half the time goes off, and the pulse says so. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/findings_test.sh::the answer is a decision in the log, in their words`, `plugins/hi-crew/tests/findings_test.sh::after them, under half accepted: off`, `plugins/hi-crew/tests/findings_test.sh::and the pulse says so`
- "N tickets closed, the plan not updated" is no finding: a goal running to plan would trip it. (metheoryt, 2026-12-22) Held by: nothing.

## Weekly look
One pass a week over the traces of the work (denials, repeated tool errors, reverts, the person's
corrections), read by an agent that did not do it. It is the two posts of the opening at work: the
keeper of order over the department, the assistant over the person's effort. It only proposes.
Not: a *Look* at one change, or a retro at each ticket's close, which it replaced: none is run. A script counts over the transcripts and does every write; a
model only names causes. A piece of work is a workspace, else a session. Code: `weekly.sh`, `traces.jq`, `project.sh`
(shared with the sweep), the prompts `weekly-faults.md`, `weekly-rules.md`, `weekly-ideas.md`, and `weekly-sheet.md`, which weighs what the others found.
Makes up for: rules pile up and nobody asks which no longer pay; the agent that did the work does not see where it stumbled.

- Seen twice in separate work, a fault becomes a ticket with one small change; the same count is run again after it, and what did not help is undone. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/weekly_faults_test.sh::one ticket` `plugins/hi-crew/tests/weekly_faults_test.sh::the ticket is open again`
- Stale text an agent meets outside its own change is a line in the log for this pass, no ticket and no question; within the change it is fixed in the same pull request. (metheoryt, 2026-12-18) `plugins/hi-crew/tests/weekly_faults_test.sh::the pass is shown it`, `plugins/hi-crew/tests/weekly_faults_test.sh::met in one piece of work: no ticket`, `tests/claims_test.sh::a worker's spec: and to no ticket`
- Too few cases to tell is said as unknown, never as fixed. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/weekly_faults_test.sh::too few: unknown`
- A ticket it files carries counts and no words of the person's; the cases stay on the machine. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/weekly_faults_test.sh::a text in the words of the person is no ticket`
- A rule against a rare, costly failure is never proposed for removal because nothing happened. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/weekly_sheet_test.sh::a rule against something rare and costly is not proposed`
- All it brings the person in a week, ideas and offers of other parts included, is one sheet: every thought worth their time and no other, the most important first, each with what it changes for them; the same thought from several sides is one line. (metheoryt, 2026-12-25, #685: struck the five lines, the three rules, the three ideas and the one thing that spares effort, of 2026-12-23 and 2026-12-24) `plugins/hi-crew/tests/weekly_sheet_test.sh::nor the sheet` `plugins/hi-crew/tests/weekly_sheet_test.sh::the order is the one given, each line once` `plugins/hi-crew/tests/weekly_sheet_test.sh::under each what it changes for them`
- The sheet opens with what it is and what a yes, a no and silence change, and each line reads alone: what is proposed, what it changes for the person, what happened, with the cases of the week, and what it risks. (metheoryt, 2026-12-26, #699) `plugins/hi-crew/tests/weekly_sheet_test.sh::the sheet opens with what it is and what a word on it changes`, `plugins/hi-crew/tests/weekly_sheet_test.sh::a line: what is proposed, what it changes, what happened, what it risks`, `plugins/hi-crew/tests/weekly_sheet_test.sh::the last call is given the cases of a fault` (in part: the words are the model's; a part it left out is shown from what was kept, or not at all)
- A week with nothing worth their time says so in one line, and that is a good result. (metheoryt, 2026-12-25, #685) `plugins/hi-crew/tests/weekly_sheet_test.sh::an empty one says so`
- What was declined, left with no answer or left out is given to the next pass as not worth their time. (metheoryt, 2026-12-25, #685) `plugins/hi-crew/tests/weekly_sheet_test.sh::the model is told what was declined` `plugins/hi-crew/tests/weekly_sheet_test.sh::and what was left with no answer`
- What another part is owed (a second look that is due, a kind of decision to move, a goal, a look that got worse, a change that did not help) is put in its place on the sheet, never left out. `plugins/hi-crew/tests/weekly_sheet_test.sh::which the last call cannot leave out`
- What was not answered is archived when the next sheet comes, and what was declined does not come back. (metheoryt, 2026-12-24) `plugins/hi-crew/tests/weekly_sheet_test.sh::the declined one does not come back`
- The sheet needs no inbox: the pulse always shows it, the inbox too when it is on. (metheoryt, 2026-12-25) `plugins/hi-crew/tests/weekly_sheet_test.sh::the pulse has it all the same`
- A new rule names what it displaces, so the body of rules does not grow. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/weekly_faults_test.sh::a new rule that displaces none`
- A new mechanism ships as the smallest version that counts its own use, with the date or count at which it is looked at again; it is not extended before that. (metheoryt, 2026-12-23) `plugins/hi-crew/tests/weekly_sheet_test.sh::after both: extend, leave or remove`

## Pulse
What waits on the person, grouped by goal: driven goals first, then directions past their bar,
the other goals and directions, *Small items* last; under each, its tickets, linked work and what rose. Built fresh at
every read and never stored, like every **view** (the status line, an entry's state).
Not: "agenda". Code: `crew.sh` (`groups`, `sections`), `digest.jq`.
Makes up for: a person cannot hold in mind everything that waits on them, and does not notice what
changed. (metheoryt, 2026-12-22)
Leans on: the forge, the tracker, Orca. (metheoryt, 2026-12-22)

- A direction past its bar ranks right after the driven goals. `plugins/hi-crew/tests/groups_test.sh::a report past its bar ranks it after the driven`
- A source that fails shows as an error, not as nothing. `plugins/hi-crew/tests/crew_test.sh::sections: a failing source shows as an error`
- Asked what to take up now, highness names one thing by a fixed rule the person picks, never by a model's opinion: by default what would miss its due by waiting, then the live goal that stood longest without them. (metheoryt, 2026-12-23) Held by: nothing; not built: #600.
- The pulse stays as the overview, for when the person wants to see everything. (metheoryt, 2026-12-23) Held by: nothing; not built: #600.

## Status line
One segment in every session: how old the last rise check is, red once stale, and the parallel work
now. An **urgent notification** goes to the desktop for two facts only: the checker itself stale,
and a direction past its bar.
Code: `rise-check.sh`.
Makes up for: a checker that stopped looks the same as one that found nothing. (metheoryt, 2026-12-22)

Fact: the rise check is stale after 30 minutes by default, three looks of the default 10-minute watch (measured 2026-12-20, `crew.sh`).

- The age turns red once past its stale-after. `plugins/hi-crew/tests/rise_check_test.sh::past it: red`
- A stale check is notified once per occurrence. `plugins/hi-crew/tests/rise_check_test.sh::a stale stamp notified once`, `plugins/hi-crew/tests/rise_check_test.sh::the next occurrence notifies again`

## Setup row
One thing highness needs of a machine, a person or a repo, measured with its state. A row is `fine`, or it
needs something: it **breaks** work or a protection, or it is **advice**; one that could not be read is
**unchecked**, never fine. `/hi-crew:setup` shows them all, the pulse those that need something, a
session start only what breaks.
Code: `setup.sh` (measures), `setup-check.sh` (sorts, keeps the last result and the no), `setup-rows.md` (the fixes).
Makes up for: a person does not know that something on their machine stopped working, nor which command to
remember for it.
Leans on: Claude Code hooks, Orca.

Fact: Claude Code updated a plugin 88 seconds after the first message of an open session, which kept the old copy (measured 2026-12-22, Claude Code 2.1.355).

- The pulse is the one entry point for setup faults: it shows each with its fix and runs it on the person's yes. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/setup_check_test.sh::an older highness's watch: offered`, `plugins/hi-crew/tests/setup_check_test.sh::the fix run: the row is gone`
- A watch that stands still is a setup fault, not `ok`: Orca skipping its runs, or, on a watch set to run every few minutes, no look for over an hour; on any other schedule, over an hour of runs with no look, or a run that late (a slow or pausing schedule is not silence). The watch cannot report its own death; the setup check reads it from outside, and `watch-install` binds it again (highness#605). `plugins/hi-crew/tests/watch_binding_test.sh::last run skipped_unavailable: stale`, `plugins/hi-crew/tests/watch_binding_test.sh::no look for over an hour: stale`, `plugins/hi-crew/tests/watch_binding_test.sh::every 10 minutes, the next run moves on but none comes: stale`, `plugins/hi-crew/tests/watch_binding_test.sh::the edit binds again, to the checkout it was on`, `plugins/hi-crew/tests/watch_binding_test.sh::the pulse setup check: a watch silent for an hour breaks`
- A session start tells a fault once, and never a recommendation; it reads a saved result and does not wait for a check. (metheoryt, 2026-12-22) `plugins/hi-crew/tests/setup_check_test.sh::told once: no later session says it`, `plugins/hi-crew/tests/setup_check_test.sh::a recommendation stays in the pulse`, `plugins/hi-crew/tests/setup_check_test.sh::and it does not wait for the check`
- A no holds until the cause changes; a release is no new cause. `plugins/hi-crew/tests/setup_check_test.sh::a new cause asks again`, `plugins/hi-crew/tests/setup_check_test.sh::a release is no new cause`
- A session whose plugins were updated under it is told, by the tab itself. `plugins/hi-crew/tests/setup_check_test.sh::updated: the person is told both versions`
- Setup repairs by itself what a command can close, after one consent on the machine, and logs each repair with its undo. This ends the yes per fault above. (metheoryt, 2026-12-23) Held by: nothing; not built: #608.
- What was switched off on purpose stays off. (metheoryt, 2026-12-23) Held by: nothing; not built: #608.
- What only the person can do comes to their inbox once, with exact steps, and closes when the check passes. (metheoryt, 2026-12-23) Held by: nothing; not built: #608.

## Workspace
A separate working tree for one piece of work (an Orca workspace, else a git worktree), so work in
progress never shares a checkout with other work. It is removed only when nothing in it would be
lost.
Code: `wt.sh`, `ws.sh`, `worktree-setup.sh`, `worktree-teardown.sh`, `repo-setup.sh`.
Makes up for: an agent changes what another agent is working on; a person loses track of what is where. (metheoryt, 2026-12-22)
Leans on: git worktrees, Orca. (metheoryt, 2026-12-22)

- An unsafe workspace (uncommitted or unpushed work) is not removed. `plugins/hi-space/tests/wt_remove_test.sh::unsafe: exit 3`
- Nor one that holds what git's status does not show, while it is nowhere else: a change git was told to overlook, a commit on no branch (a review's too), a submodule's own work. `plugins/hi-space/tests/wt_keeps_work_test.sh::an edit under skip-worktree: refused, still there`, `plugins/hi-space/tests/wt_keeps_work_test.sh::a commit left on no branch: refused, still there`, `plugins/hi-space/tests/wt_keeps_work_test.sh::a commit made in a review: refused, still there`, `plugins/hi-space/tests/wt_keeps_work_test.sh::a submodule with a branch never pushed: refused, still there`
- Asked to remove one that is safe, highness never forces: a file that appears after the checks makes git or Orca refuse. Force is only for `remove`, after a person's yes. `plugins/hi-space/tests/wt_keeps_work_test.sh::a file written after the checks: not removed`, `plugins/hi-space/tests/wt_keeps_work_test.sh::orca: never by force`
- Orca on the machine and silent is never "no agent here": the workspace stays, and the close-out asks again. `plugins/hi-space/tests/wt_keeps_work_test.sh::Orca is installed and does not answer: refused, still there`, `plugins/hi-crew/tests/closeout_stays_test.sh::Orca did not say who is in it: asked again later, still open`
- A removal touches git's record of the asked workspace only: another's folder may be back tomorrow. `plugins/hi-space/tests/wt_keeps_work_test.sh::the other's record is kept, its staged file too`
- When Orca's answer to a create is lost, a workspace that was there before is never taken for the new one. `plugins/hi-space/tests/wt_create_orca_test.sh::runtime_unavailable + an older tree of that name: nothing made, exit 1`
- `land` pushes exactly the commit its tests ran on, and nothing when a settings file that may forbid it cannot be read. `plugins/hi-space/tests/wt_land_test.sh::a commit made during the tests: tested before it lands`, `plugins/hi-space/tests/wt_land_test.sh::the person's own file: the same`
- A workspace is not removed from inside it. `plugins/hi-space/tests/wt_remove_test.sh::remove from inside: exit 2`
- A broken workspace (its folder lost `.git`) is never safe, and removing it clears only git's record: the folder stays, and no other verb drops the record. `plugins/hi-space/tests/wt_broken_test.sh::remove: file stays`, `plugins/hi-space/tests/wt_broken_test.sh::another removal: the broken record stays`
- No verb puts work in a broken workspace: create, dispatch and land refuse it and name the repair and the removal; find still says where it is, with a warning. `plugins/hi-space/tests/wt_broken_test.sh::create: no row handed out`, `plugins/hi-space/tests/wt_broken_test.sh::dispatch: no session started`, `plugins/hi-space/tests/wt_broken_test.sh::land inside another checkout: no tests run`
- A new session opens where its first write lands: a worker in a workspace of the repo it changes; a session for the person in the same directory as the session that spawns it, in a terminal of its own, making its own workspace when it later edits. (metheoryt, 2026-12-22) `plugins/hi-space/tests/wt_dispatch_test.sh::main checkout, new session: a new terminal`, `plugins/hi-space/tests/wt_dispatch_test.sh::main checkout, new session: nothing typed into the live session there` (in part: which directory the spawning session passes is the worktrees skill's text, not tested; the worker half is the workspace dispatch)
- A workspace whose work has landed goes by itself within a day, whatever made it; one that holds unlanded work, unknown ignored files or a session stays. By itself only when the person's own file turns it on (`workspaces.auto_remove`). (metheoryt, 2026-12-23) `plugins/hi-space/tests/wt_sweep_test.sh::landed, no ticket: removed`, `plugins/hi-space/tests/wt_sweep_timer_test.sh::timer, no setting: nothing`
- Removed only when every check answers: what cannot be told is a reason to stay, and no removal here is by force. `plugins/hi-space/tests/wt_sweep_holds_test.sh::processes cannot be listed: stays`, `plugins/hi-space/tests/wt_sweep_timer_test.sh::orca: never by force`
- The sweep runs the repo's teardown itself before the removal, on Orca too, where the archive hook hides a failure: a failed one keeps the workspace and is named; a removal by hand still goes through. `plugins/hi-space/tests/wt_sweep_timer_test.sh::orca with highness's archive hook, the teardown fails: a failed row, still there`, `plugins/hi-space/tests/wt_sweep_timer_test.sh::by hand, the teardown would fail: removed all the same`
- One with no work done in it is not landed until it stood untouched for a day and its ticket is done: its agent may be about to begin, or have asked and lost its session. (metheoryt, 2026-12-23) `plugins/hi-space/tests/wt_sweep_holds_test.sh::fresh, nothing done in it: stays`
- A file git ignores holds a removal unless it can be made again: dependencies, a cache, a link, the main checkout's copy, what the setup made and nobody edited. (metheoryt, 2026-12-23) `plugins/hi-space/tests/wt_sweep_holds_test.sh::notes in an ignored folder`
- Unlanded and forgotten, it comes up as a piece of work past its due, never as a question about a folder. (metheoryt, 2026-12-23) `plugins/hi-space/tests/wt_begun_forgotten_test.sh`

## Return
Coming back to a piece of work by a few words: what it was about, what was decided, what is left, the
next step, what changed since, in at most eight lines, put together at that moment and never stored.
Not: "resume" (a worker's). Code: none yet.
Makes up for: a person loses context when interrupted and forgets which session holds what.
Leans on: Claude Code (its transcripts), Orca, the tracker, the forge.

- What the tracker, the forge and git say wins over what a conversation said, and a claim nothing confirms is marked. (metheoryt, 2026-12-23) Held by: nothing; not built: #596.
- The work goes on right there; the last line resumes the old conversation instead. (metheoryt, 2026-12-23) Held by: nothing; not built: #596.
- An entry holds every session its work ran through. (metheoryt, 2026-12-23) Held by: nothing; not built: #596.

## Thread
Being replaced by *Return* (metheoryt, 2026-12-23); not built: #596. The rules below hold the code until a week of both shows the return no worse.
One line of work across sessions on a box (a task, a fix, a question, an idea), with what is left
in it and who it waits on, kept in a per-machine **journal** brought up to date after every turn.
Code: `threads.sh`, `threads-read.sh`.
Makes up for: a person loses context when interrupted and forgets which session holds what. (metheoryt, 2026-12-22)
Leans on: Claude Code hooks. (metheoryt, 2026-12-22)

- A project sees only its own threads. `plugins/hi-threads/tests/threads_test.sh::list: another project sees none`
- A paused thread waits on the person. `plugins/hi-threads/tests/threads_test.sh::pulse: a paused thread waits on the person`

## Blind design
A second design made by a fresh agent that has not seen the proposal, then compared with it by
another fresh agent that owns neither (`/hi:reflect`); it advises, never blocks. It starts from the
**need** behind the idea, settled by the questions in `need.md` and picked by the person when one is
there, and from what a third fresh agent, which knows the need and never the idea, found that already
meets it. "Build nothing" is a design. `/hi:rebuild` does the same for a whole system from its domain
model.
Code: `need.md`, `model.sh`, `tracker.sh` (`search`); the `hi:finder` and `hi:designer` agents.
Makes up for: an agent anchors on what is already written, and defends a proposal it has seen. (metheoryt, 2026-12-22)
Leans on: Claude Code subagents. (metheoryt, 2026-12-22)

- The design phase never sees the proposal. `plugins/hi/tests/reflect_test.sh::the design phase refuses a proposal` (wording)
- Nor does the search: what carries the idea is left out by the script that asks the tracker. `plugins/hi/tests/reflect_test.sh::the search refuses the idea` (wording), `plugins/hi-crew/tests/tracker_test.sh::github search: --not by key, number and URL`
- A search never ends in a bare "no": it names the places searched and those it could not look at. `plugins/hi/tests/reflect_test.sh::what could not be searched is said` (wording)
- When the agent agrees with the verdict and the work can be undone, it takes the better design and logs one line; the person gets what is costly to undo, what the list keeps for them and what the agent disagrees with. The verdict on an idea of their own always comes back to them. (metheoryt, 2026-12-23) Held by: nothing; not built: #609.
- `/hi:rebuild` is a mode of `/hi:reflect`. (metheoryt, 2026-12-23) Held by: nothing; not built: #609.

## Domain model
This file's kind: a repo's terms, their states and the rules with the test that holds each, found
through the pointer line in the repo's agent instructions. It is the part of the **map** built today.
Code: `domain.sh`, `domain-model-form.md`.
Makes up for: an agent writes a second version of what already exists under another word; a
person's intent drifts from what the code does without anyone saying so. (metheoryt, 2026-12-22)

- The pointer line in `CLAUDE.md` names the model. `plugins/hi/tests/domain_test.sh::file: the pointer line names it`
- A clarification session is due after five merged changes to the model or five new ideas since the newest mark. `plugins/hi/tests/domain_test.sh::due: the fifth merged change makes it due`, `plugins/hi/tests/domain_test.sh::due: five idea tickets since the mark is due`

## Map
The hierarchy of a context's **nodes** (elements of the system, from the whole down to a
component; intent, with tickets and code linked from them, never held), walkable both ways, with
its **principles** (rules that cut across nodes, each carrying its **holder**: the check that
enforces it, `nothing`, or `unknown`). Before building, an agent **walks the map** from its goal to
the root and says whether the request fits. A **why trail** leads from any state to its why.
Code: none beyond the domain model.
Makes up for: an agent builds what fits the letter of a request but not the system; a person
forgets why a thing that looks needless is there. (metheoryt, 2026-12-22)

- A principle carries its holder, even when it is `nothing`. Held by: nothing.
- Before building, an agent walks the map from its goal up to the root and says whether the request fits; when it does not, it brings the alternative that does. Held by: nothing.
- The map, a report's spend, the recurring job's last-editor rule, channels heard by a push, the authority list's moves and a register per context are not built now: `/hi:rebuild` judges which are needed and in what order (metheoryt, 2026-12-20). Held by: nothing.
