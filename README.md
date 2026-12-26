# highness

A harness for Claude Code agents, as a plugin marketplace. Each plugin is enabled on its own.

| plugin | what it gives |
|---|---|
| `hi-space` | `/hi-space:worktrees` — one workspace per piece of work, over Orca worktrees or plain git worktrees, with lineage, a removal check and a per-tree setup (local config links, the repo's own setup script). `/hi-space:repo-setup` — check and wire a repo for that. It writes the launcher Orca's worktree hooks call (`~/.local/bin/highness`) at session start and names the session's Orca tab. Needs only git; uses Orca when present. |
| `hi` | `/hi:design` — settle how something will be built in rounds of numbered proposals instead of an interview: the agent researches first, brings only the choices it cannot settle itself, each with lettered alternatives and a recommendation, and the person answers a round in one line; it starts on its own before a costly design choice and runs `/hi:reflect` first when the design is costly to undo; `/hi:design ideas` goes through the open ideas (tickets labelled idea) of the repos you work in, by theme, as brainstorming that ends in a decision on each, written back to the tracker. `/hi:reflect <an idea, in any words>` — the need behind an idea, what already meets it, and a blind second design before building; no ticket is needed. First the agent goes through five questions (`lib/need.md`, one file your own tools can read too) and shows you two or three guesses at what you are really solving; you pick or correct one. For a ticket with nobody to ask it settles the need itself. Then a fresh subagent that knows the need and never the idea (`hi:finder`: it reads and searches, edits and posts nothing) looks for what already meets it: the repo and its docs, the tracker and pull requests, the skills at hand, an umbrella's clones, and wherever your team's guide points (`reflect.where`, see Configuration). It says what exists, half exists or is being built, or what it searched and could not search. The ticket and pull request that carry the idea are left out by the search script itself. Then the blind design: whoever has seen a proposal is anchored to it, so asking them to think again rarely changes it. Instead a fresh subagent (`hi:designer`: it reads the repo, it has no shell and no web and edits nothing) gets only the problem and what was found, and designs the simplest whole solution of its own; then a second fresh one gets the problem, that design and the proposal, compares them (which is simpler, a mechanism or a pile of rules and special cases, whole in itself or smeared across the system, what each makes hard six months out, what existing mechanism either could reuse) and returns three lines: `keep`, `simplify` or `replace`, one sentence why, and the other design in one sentence when it is not `keep`. Building nothing is a valid design and a valid answer (`replace`, "build nothing: …"). The proposal never enters the first call: the skill's design prompt has no place for it, the designer refuses one, and it has no shell or web to read the ticket or PR that carries it. Advisory, never blocking: a `simplify` or `replace` goes to the person as a question while the work goes on, with a short digest of the blind design, and on a switch the whole design is handed on to whoever builds, not just the one sentence. If you reject the blind design too, ask for another attempt, as many as you like: the designer runs again, still blind, with every design you rejected and your reason for each, and must find a different design, not a tweak, thinking along one direction (Root — question the need, the default; Subtract; One mechanism; Pre-mortem; Outside view; Move a constraint; Reversibility; Other eyes). When you name Outside view, a fresh subagent first runs `/hi:research` on a question written from the problem alone, and the designer gets its findings as `RESEARCH`; when the research fails, that direction runs on the designer's own knowledge. It picks the direction from your reason and names it, or you name one or write your own. The directions are data in one file, `reference/directions.md`: add a heading and a paragraph to add one. The model may run it before building a design that is on the table; you can run it yourself. The designer runs on `opus`, or on the session's model when your account cannot use Opus or your config file does not parse. The answer says which. `reflect.model` (personal file only) overrides that: a model name (`fable`, `opus`, `sonnet`, `haiku`), or `inherit` for the session's. A name you set is used on every account you switch to; `fable` costs usage credits on some plans and can stop there on Claude Code's dialog. No other settings but `reflect.where` above (it reads `session.language` for the chat), no state, no dependency on the other plugins; `/hi:brief` uses it too. `/hi:rebuild` (it runs only when you ask, since one level costs about 120k to 200k tokens) — propose how to rebuild a system, or one part of it, from simple parts. It gathers the facts (the model's `Fact:` lines, then the code and its docs) and shows them to you, takes your ranking of qualities from the model or asks for it, strips the domain model of its code and test names, and has `hi:designer` design the architecture blind from that model, the facts and the ranking, with no access to the repo. A fresh agent that reads the code then compares: a table of keep / replace / remove / missing per part, each claim marked verified (the file read) or inferred, the differences as questions for you, and ordered steps after each of which the system still works. Your decisions become tickets, or the team's own decision records where `docs.conventions` says it keeps them. It goes a level deeper only into a part where a difference was found or the facts show pain. One reviewer per quality is left for a later version. **The standing text**, printed at every session's start (`hooks/standing.md`, four lines): a change in behaviour leaves a test seen failing without it, or the report says why there is none; a document for other people goes through `/hi:reader-test`; the research store is read before searching outside. It stands in place of skills on debugging and test-first work, which agents rarely chose: tried on small tasks, one sentence left as many tests as the skills did, at a lower cost. |
| `hi-guard` | A PreToolUse hook on Bash: denies `sudo` as a command from an agent session (quote-aware, through `bash -c`, `ssh`, `eval`…; a mention in a string, a grep pattern or a heredoc of text is data) and any configured deny pattern. Other tools can add checks. Every deny and ask it makes, and every refusal of Claude Code's auto-mode classifier (a `PermissionDenied` hook), goes to one local log, `<state>/denials.jsonl` (JSON lines: time, session, cwd, tool, the command or path, who denied it and why), where a false denial can be found. |
| `hi` (writing) | `/hi:write-doc` — a document written by your own and your team's writing rules, for a named reader with something to do after reading; `/hi:reader-test` — any text tested on a reader with no context. `/hi:research <question>` — outside research with every finding sourced, kept in the team's research store in the repo so the next asker (any agent or teammate) reuses it: `questions/<slug>.md`, one file per question with a dated section per finding, and a `README.md` index with one line per question and its last-finding date, plus a `## Sources` section of the sources the team trusts per topic, read before the open web. It reads the index first: a finding younger than 30 days is answered from its file with no web call (say `refresh` to search anyway), an older one gets a search only for what is newer, appended as a new dated section; a new question gets a new file and index line. It writes into the working tree and commits nothing: the store is shared through the repo's normal pull requests. No similarity index (the model reads the one-line index), no cache outside git, no scheduler. `/hi:domain-model` — write or refresh a repo's short domain model, and check the code against the spec through its terms while doing it: one file per system (`domain.file`, default `docs/domain.md`), every term with its definition and relations, the words not to use, the code that owns it and its states when it has a lifecycle, the facts measured about it (`Fact:`, with when and where it was measured: not a decision, never marked, gathered from the code and its docs too), and under it the rules, each with the test that holds it or `held by: nothing`. The form is `lib/domain-model-form.md` (in the `lib/` every plugin carries, so `/hi:rebuild` reads it too), or the repo's own form document when `domain.form` names one: the skills then take its layout, language, decision marks and place for open questions. Only the person's decisions are marked, with their login on the git host and the date — their ranking of qualities (`Qualities: reuse > reliability > speed`, for the whole system and for a part whose ranking differs) and a section a newer decision replaces (`Being replaced by *<Term>*; not built: #N`) included; the rest is an agent's inference. Every place where code, spec, docs, tests and model disagree goes to the person in one round of questions with options, reproduced with a throwaway test where cheap; their answers become marked rules, the fixes become issues (`not built: #N`), and an unanswered question stays out of the file. A marked line is never rewritten by an agent. It adds one line to the repo's `CLAUDE.md` pointing at the model, and commits nothing; `check` only says whether the model and the pointer exist. `clarify` is a recurring dialogue with the model's owner on a model that exists, a course check: the agent opens with its reading of the system's definition and of where recent tickets go, then asks topic by topic about what rests least on the owner's word (unmarked rules, rules held by nothing, drift between code and docs), looks ahead ("built this way, over time this follows: is that what you want?"), records the decisions in the model after each topic, and files one build issue per topic with the decisions verbatim (`needs-decision` where the repo has that label). `/hi-crew:pulse` offers it (section `domain model`) when, since the newest person's mark in the model, five merged changes touched the model or five new ideas came (idea tickets, or items of its ideas list). |
| `hi-crew` | `/hi-crew:start <KEY>` — a worker agent on a ticket, in its own Orca workspace, carrying it to a reviewed pull request and stopping only for a person's decision. `/hi-crew:inbox` — with `crew.inbox` on, what waits for you as files, answered from any session, and what was changed on your answers. Before it asks, a worker does its own research and takes the obvious calls; what it brings is a trade-off, each option with what it loses and the rule it leans on (or `no rule: <what this option favours> vs <what it gives up>`, the trade-off it decides; relay refuses a bare `no rule`), and it states its direction before building so a wrong one is caught early. A step that cannot be undone also gets an independent check before you are asked (`crew.sh action-check`): a command that runs, else a review by a Claude model that did not work on it (Fable or Opus, only within your plan's room); its result comes with the question, or `NOT INDEPENDENTLY CHECKED` and why. Each answered ask is recorded (`crew.sh choices`), so a person's choices can be read back across tickets. `/hi-crew:pulse` — what the workers wait on you for: their questions, people's comments on their PRs, PRs ready to merge; grouped by goal, each thing once: any ticket, epic or PR can be linked to a goal, with a worker or without (`crew.sh link <ref> <goal>`). A watch (an Orca automation that never starts an agent) wakes the worker itself, with a round, when its PR's CI fails or a review bot leaves findings, and wakes the coordinator when the PR is merged or closed, a person comments or approves, the worker sits on a dialog, or one of its tool calls stays open too long. Bots on normal accounts are named in `crew.bots`, so their comments wake no one. Its hooks keep one small state line per Claude Code session (working, blocked or idle), which `/hi-space:worktrees` dispatch reads before the screen. A worker first checks its ticket is not already done (landed on the trunk, a merged PR, the result present) and then reports that instead of opening a PR. Its PR carries a "Verified" heading: what it ran beyond the test command (the script, the service, a dry run) and what that showed, and what it did not verify and why, so a reviewer or QA knows how far the check went. Any session that does work belonging to an open ticket comments on that ticket. Needs Orca with orchestration turned on, and `jq`. Team settings under `crew` in `.claude/highness.json`: `process`, `agent`, `model`, `marker`, `pr_state`, `bots`, `finding_patterns`; and `pulse.sections`, the team's own digest sections (its tickets, its PRs, reviews waiting), each a command that prints JSON lines, so the digest covers the person's whole plate without hi knowing the team's tracker or forge. These, `crew.pr_state`, the forge's own `pr_view` and `tracker.commands`, when a repo's shared file names them, run once you have accepted them (Configuration); until then the pulse, or a line on stderr, says they wait. A tracker adapter for Jira, YouTrack and GitHub Issues (`tracker` in the config) gives those sections, the autostart candidates and the workers' ticket reads, moves and comments without glue of the team's own (see Tracker below). Opt-in autostart: the watch starts labelled tickets into free slots, after a check of the plan's usage (see below). `/hi-crew:setup` — check and fix a machine and a person for hi-crew, then the repo. `/hi-crew:meet` — seed your working preferences from your own past sessions, each line with its evidence, written only where you say yes. `/hi-crew:account` — after an Orca account switch, move the live agent sessions onto the selected account, each resuming its own chat in its own pane. It writes the same launcher as hi-space, so its workers need no hi-space. |
| `hi-threads` | A journal of work threads across every Claude Code session on the machine. After each turn a Stop hook starts a background job that gives what happened since the last update, with the project's open threads, to a model (`threads.model`, default `sonnet`), which notes the thread it belonged to, what was done, what is left and who it waits on. A new session starts with the project's most urgent open threads in its context; `/hi-crew:pulse`, when installed, shows them first among its sections, beside tickets, PRs and workers; `/hi-threads:where` shows only the threads, ranked, and offers a backfill from the sessions already on the machine. `/hi-threads:fork <topic>` splits a side topic off a conversation into a new Orca tab: a new session carrying the whole conversation (`claude --resume --fork-session`), its own thread in the journal with the forking session's thread as its parent; the agent offers it in one line when a second topic surfaces, and opens one only on a yes. A thread that closes, or stays paused for two hours, gets a comment in its ticket through the person's own command (`threads.comment.commands` in the user config: a regex on the ticket key and a command that reads the comment on stdin). The journal is checked against the forge and the tracker: with the team's commands `threads.check.pr` (`{{PR}}` → `{"state": "open|merged|closed"}`) and `threads.check.ticket` (`{{KEY}}` → `{"state", "resolved"}`), from a repo's shared file once you accepted them (the pulse says which wait, since the check runs in the background), the job after each turn (at most every 10 minutes) and the pulse close a thread whose PRs all merged or closed and whose tickets are all resolved; a PR may be named `repo#12` or by its URL, a ticket by its key or `repo#4`, and a failed or rate-limited answer leaves the thread open. With a command not set, a PR's URL is checked through `lib/forge.sh` and a GitHub issue (`owner/repo#4`, in a project whose origin is on github.com) through `gh`. The same check finishes the register's linked work (`crew.sh link`: a pointer to work with refs and no worker) once every ref is settled, journal or not. Once a day (`threads.sweep.hours`, default 24; both sweep settings are read from the user config only) the job sweeps the whole journal, every project: the same check, and threads imported by a backfill that no live turn touched for `threads.sweep.imported_days` (default 14) are dropped, never deleted; `threads.sh sweep` runs it now. The journal's log keeps one line per distinct message, with a count once it repeats. A project is the repo, or the umbrella of nested clones (a `repos.txt` above them). Costs one model call per turn; headless `claude -p` sessions are skipped. Needs `jq`. |
| `hi` (reviews) | `/hi:brief <PR>` — the one entry for a pull request that waits for your review, with a review bot on the repo or without: a brief of 2–4 items for you to decide, picked by your review lens (what you look at in a review), each with the agent's own view before the question, plus where people's reviews agree or clash and an optional bold idea that closes several past problems; when `/hi:reflect` is among the skills and the PR makes a design choice, it runs `/hi:reflect` on it (the linked ticket's need as the problem, the PR's approach as the proposal), and a `simplify` or `replace` verdict becomes one item, a question for you, never a block. The diff is read in full, in slices, by read-only reviewer subagents (`hi:reviewer`: no edits, no checkout, no posting) at the PR head; below the items, apart, come the serious defects no one on the PR raised, each confirmed by a second, fresh reviewer pass that tries to break it. At the end it offers to post your review: you read the exact text, one question picks the verdict (approve, request changes, comment, or nothing posted), and nothing is posted without your yes; it replaces your own pending draft if you had one. Every item's outcome goes to a local journal, `/hi:brief stats` sums it up. Reads a GitHub PR through `gh`, any other forge through the team's adapter (`review.brief.source`); posts on github.com only. Settings under `review` (see Configuration). Needs `gh` and `jq`. |

## Install

```
/plugin marketplace add metheoryt/highness
/plugin install hi@highness
```

For a team, add the marketplace and the plugins to the repo's `.claude/settings.json`
(`extraKnownMarketplaces` and `enabledPlugins`).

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

### Autostart (opt-in)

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
  the comment is posted: it tells people, but does not hold another machine back. `take` sets your own command instead (`{{KEY}}`,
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
config, 50 by default: a fresh 5-hour window lets agents reach 50%, one with an hour left 90%.
The figures come live from the plan's usage endpoint (no tokens spent, every machine on the account
counted); a figure that cannot be read holds the start (`crew.budget.on_unknown: "go"` to change
that).

A manual `/hi-crew:start` (one ticket or several) never holds, but first shows the same figures:
`budget.sh starts <n>` prints each window's remainder above your reserve, how many starts it
fits, and warns when the n starts would pass the reserve. A worker is counted as
`crew.budget.five_hour_per_start` points of the 5-hour window (20 by default: five workers
started at once spent a whole window) and `crew.budget.seven_day_per_start` of the 7-day one (2);
both are estimates, so tune them to what your workers take.

**Account health.** `lib/account-health.sh` (in hi and hi-crew) tells whether an account can run
at all: `ok`, `limited` (a window spent), `dead` (payment past due, disabled, logged out) or
`unknown`. It reads the usage endpoint first. With no figures — a 401, and also a 429, which the
endpoint answers both for an account whose token needs a refresh and for one whose payment is
past due — it runs one tiny `claude -p`, which refreshes the token, and reads again once. A probe
that fails says why, and that line decides. `claude auth status` cannot tell: it says logged in
for a past-due account. The budget holds a dead account whatever its cache says, `budget.sh
room` never offers one, and `account.sh select` refuses a dead or limited account (`--force`
overrides). `bash lib/budget.sh check` prints the verdict. Other launchers of background agents can call
it the same way: exit 0 is go, 1 is hold.

The account is the one Orca launches agents on (`crew.sh account` prints it): Orca's active Claude
account; with none, the profile home `claude-profiles/selected-host` in Orca's data dir names; else
`crew.budget.config_dir` in your own config; else the profile home whose statusline cache is the
freshest. A hold that lasts over an hour shows in `/hi-crew:pulse` as
"autostart held <N> h: <reason>" (`crew.sh held`). When the budget is the reason and another of
Orca's Claude accounts is under its line (`budget.sh room`), the pulse offers to switch to it.
It never switches on its own, because which plan pays is your call. On your yes it selects that
account and `/hi-crew:account` moves the live sessions onto it. Then `hold.sh repoint <its config dir>`
points the workers the budget paused at the new account, and they continue if it has room.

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
CLI restarts everything with no dialog, so `/hi-crew:account` (`account.sh select`) and the pulse
refuse to switch unless the setting is Never restart. `/hi-crew:setup` shows the setting as the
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
- The usage endpoint is not documented; a change in its shape reads as unknown, which holds.
- A worker is paused at its next tool call, not mid-call, and only as often as the watch runs: a
  worker can spend past the line for up to one watch interval.
- Taking over an autostarted hi-crew worker's session by hand does not exempt it from the pause
  (the hook knows it by its directory).
- Orca has no per-launch account choice, so the watch cannot move a start to a less-used account.
  It skips the start instead. Switching Orca's selected account would also move your own new
  sessions.

### After the computer sleeps

Sleep can end a worker's turn with Claude Code's "Your computer went to sleep mid-response" error.
The session is intact, but it stays idle. The next watch pass tells such a worker to continue, once
per error, and tells its coordinator. It leaves alone a worker that went on by itself, has an open
question or dialog, or is paused by the budget, and any worker idle for another reason. It reads the
error from the session's transcript, so it works for workers that do not load hi-crew.

### After a restart

A worker may end its turn while a command, a monitor or a subagent it started still runs in the background.
A restart of the computer or of Orca kills that task; Orca brings the session back, and Claude Code only
notes in it that the task did not finish. The next watch pass tells such a worker, once, that no result will
come and to go on, and leaves alone the same workers as after a sleep. It speaks from the terminal that holds
the worker's Run, so it waits until a session, or with `crew.unattended` the watch's own tab, holds it again.

### When a worker is lost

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

### After the merge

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

### What waits for you

By default a worker's question lives in Orca's mail until a coordinator chat shows it to you. With this in
your own config, what waits for you is also kept as files, listed in one place:

```json
{"crew": {"inbox": true}}
```

Four things become items: a worker's question, a step prepared for your yes, what a final report leaves
you, and a finding about the work. Each is written before anyone is told of it, reads without the chat it came from, says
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

An answer that picks an option lets the worker do that option, and only that, without asking again. Before each change
outside a pull request, and before it merges its own, it writes down what, where, on which answer or which kind of
decision your authority list gives it, what in it left the ticket or the plan, and the exact way back (`crew.sh inbox
did`). It is refused when the list, read at that moment, leaves that kind to you.

`inbox done [--since 7d] [--all]` shows it for one place of work: what left its ticket or plan first, then what was
changed outside a pull request, then the merges counted by goal, with the link of each one your list has the agent merge
and nobody wrote a line about. It shows ten changes at most; when there are more, its first lines say so and how to have agents ask first
(Authority, below). `--all` lists every one. It sees only the pull requests of hi-crew's tickets, and only what
the worker wrote. A worker started before this keeps asking the way it began.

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

### Work with every chat closed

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

### When everything stops at once

Orca reopens the coordinator's tab with its chat, and a hook gives that session its Run back in the new
terminal; its workers then come back as above. If its last turn was cut off, or you had typed a message it
never read, it is woken with that and goes on; a step that needs your yes it asks you again. Otherwise it stays idle and spends nothing.

If the session does not come back within half an hour, the watch tells another open coordinator which Run it
was and what is left. That Run is taken only on your word (`crew.sh run --take <run>`).

### Is the watch alive?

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

### Setup faults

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

### Recurring background jobs

Jobs that recur (a nightly memory pass, a weekly digest) share one queue, `lib/jobs.sh`, instead
of a timer each. A job runs once its interval has passed since its last done run, as in anacron,
and only while the budget line allows it. You declare jobs in your own config file. A repo's file
cannot add one, because a job runs a command:

```sh
bash lib/jobs.sh add weekly-digest '{"run": "bash ~/jobs/digest.sh", "every": "weekly", "priority": 1}'
bash lib/jobs.sh add memory-pass '{"run": "bash ~/jobs/memory.sh", "every": "daily", "size": "long", "priority": 5}'
```

Each job is also a recurring job in hi's register, under its own name: every finished run files a
report there with its exit status, so a job that stops running shows up as a missed report. The
watch and the coordinator report the same way, as `hi-crew-watch` and `coordinator`. A systemd timer
can report through an `ExecStopPost=` line (hi's `reference/job.md`).

Each watch pass runs `jobs.sh tick`. On a box without the watch, one timer can run it instead. A
tick:

1. Lists the due jobs.
2. Keeps those in their hours. `when` sets the hours (`"1-6"`, `"22-2"`). `"off"` means the hours
   you usually do not work, and a long job defaults to it. A job overdue by a full interval runs
   at any hour.
3. Orders them by `priority`, then by how overdue they are.
4. Starts the first one that fits, detached. Nothing else starts while it runs.

A job fits when:
- Both plan windows are under the line, the same check as above. Near a reset the 5-hour line
  rises, so a short job can use a window's leftover, but only while the 7-day window allows it.
- For a long job, also: no 5-hour window is running, or at least `crew.queue.long_window_left_min`
  (240) minutes of it are left. A long run then cannot spill into the fresh window you are about
  to use.

The off-hours are learned from your own prompts in the Claude Code transcripts of the last 28
days. An hour with under a tenth of your busiest hour's prompts counts as off.
`crew.queue.off_hours` overrides what is learned. `bash lib/jobs.sh hours` shows your work hours.

What the queue gives a job:
- `CLAUDE_CONFIG_DIR`: the account it measured (`config_dir`, else the one autostart checks).
- `HI_HOLD_HOOK`: the PreToolUse hook line for the job's `claude --settings`, so the budget line
  also stops it mid-run.

What the job's exit code means:
- 0: done.
- 75: not done, try again at the next tick (a lock, a stop at the line, a gate of its own).
- Any other code: failed, retried after `retry` (default 1h).

**Recommended jobs.** highness offers jobs worth having (`lib/jobs-recommended.json`); you add one, on a
yes in `/hi-crew:setup`, to your own config file, with your own interval, per project. By hand:
`bash lib/jobs.sh recommended <project dir>` prints each with its state and its JSON for `jobs.sh add`;
`jobs.sh decline <name>` stops the offer. The first is the sweep (below, "The sweep").

`jobs.sh list` shows each job's state. `jobs.sh runs` shows each run with the used % of both
windows before and after it.

A held job's marker (`via: job`) is never typed into by the resume. The job reads the marker to
learn it was stopped, and the queue clears it after the run. A job that ran longer than
`crew.queue.max_run_hours` (6) no longer blocks the queue, because its pid may belong to another
process by then.

**No daily cap on the agents' weekly share.** The stage-1 spend that led to this call is in
highness#37. `jobs.sh runs` records each job's own spend. Revisit the cap if the queue's jobs pass
about a seventh of the agents' weekly share in a day, which is about 7 points at the default
reserve of 50.

### Corrections and loose ends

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

### Findings about the work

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

### Finished workspaces go by themselves

`highness wt sweep` removes every workspace of the repo whose work has landed, whatever it was made for, on Orca
or plain git; `--all` goes over every repo known on the machine, `--dry-run` only lists what would go and why.
It never uses force, and a workspace stays whenever something in it could be lost or cannot be told: uncommitted or
unlanded work, a file git ignores that nothing can make again, a session or a process in it, a worker that may come
back to it. One with nothing done in it stays until it has stood a day untouched and its ticket, if any, is done.

By itself it runs only when your own file (`~/.config/highness/config.json`) says so; a repo's file never turns it on.
Look at the list first: `highness wt sweep --all --dry-run`.

```json
{"workspaces": {"auto_remove": true}}
```

The hi-crew watch then runs it about once an hour. Without Orca, one timer does (cron, systemd):
`highness wt sweep --timer`. On a machine with Orca, a timer whose `PATH` lacks Orca's CLI removes nothing.
Under Git Bash on Windows nothing is removed: it cannot see which Windows programs work in a folder. What went is in `~/.local/state/highness/workspaces/removed.tsv`, with each branch and commit.

### The sweep

`highness sweep run` (`lib/sweep.sh`) goes through a project's loose ends that name no ticket, and its open GitHub
tickets titled "check the first run of ...". It is a recommended job (above), off until you add it. From
an umbrella it covers every clone, less those with a sweep of their own.

| It finds | What happens |
|---|---|
| done, or made pointless | the loose end leaves for the log; the ticket is commented and closed. Only with evidence |
| real work, or a fault | filed as a ticket, where the repo's team keeps them (below). A first-run ticket stays open until a run after the fix goes well |
| an open ticket covers it | the loose end leaves for that ticket |
| only you can settle it | it stays on the register, with what you have to do; when an open ticket carries it, it leaves once that ticket closes |
| not happened yet | it stays for the next pass |
| it cannot tell | it stays; when the next pass cannot tell either and it is 7 days old (`--days`), it goes to the log |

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

### Channels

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

### The weekly look

`highness weekly run` (`lib/weekly.sh`) goes once a week over the traces of the work in a project: failed and denied tool
calls in the transcripts, reverts, your corrections. It only proposes, and is off until you add it as a job:

```
bash lib/jobs.sh add weekly '{"run": "\"${HIGHNESS_BIN_DIR:-$HOME/.local/bin}/highness\" weekly run --repo <owner/repo>", "every": "weekly", "size": "long", "dir": "<project dir>"}'
```

- **A fault** seen in two separate pieces of work becomes a GitHub ticket with its count and one small change, five a pass at
  most. Four weeks after it closes the count is run again and commented: helped, did not help (the ticket opens
  again), or unknown. A public repo gets tickets only with `--public`, and never your words.
- **The sheet**: what is worth your time that week, the most important first, each line with what it changes for you and a yes or a
  no: instructions to remove, what would spare you effort, ideas, a mechanism due a second look, a kind of decision to move. No
  number bounds it; a week with nothing says so. What you declined or left unanswered tells the next pass what is not worth it. It is in `/hi-crew:pulse`, and
  in the inbox too with `crew.inbox` on. What you leave unanswered goes with the next sheet; a no does not come back.

`weekly run --dry-run` files and writes nothing; `weekly readout` says what became of it all. At most four model calls a pass:
a dry run over 384 sessions took 5.4 minutes, 1.6 million tokens (most read from cache), $3.81 at API prices. Under the queue it stops at the plan's budget line
and goes on from there.

### A ticket's close

`crew.sh close` ends a settled ticket's facts. A GitHub issue that stays open after its pull request (a live proof, a later stage)
says in a comment what it waits for, and `close` takes off its label for work in progress (those `tracker.statuses` maps
to `active`, else `in-progress`), unless another worker has the issue. There is no retro at the close: how the work goes
is looked at once a week (above). The keys it had (`crew.retro_sink`, `crew.retro_comment`, `crew.retro_questions`) are
ignored where a config still sets them.

### Your preferences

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

## Configuration

Optional JSON, read by every plugin: `~/.config/highness/config.json` (or `$HIGHNESS_CONFIG`) for one
person, `.claude/highness.json` in a repo for a team. A repo key wins; lists from both add up.
A clone with no `.claude/highness.json` of its own, inside an umbrella (a checkout whose `repos.txt`
lists it), takes the umbrella's file; `config.sh root` names the directory whose file applies.

**Commands a shared file names** (`forge.commands`, `tracker.commands`, `review.brief`,
`pulse.sections`, `threads.check`, `crew.pr_state`), a
clone's or an umbrella's, run only once you have accepted that value (highness#437, `lib/accept.sh`).
The first run that meets one it may not run records it; the next session you attend in that repo
shows each such command once, old against new, and your agent runs `accept.sh accept` only on your
yes. That yes names the value you saw (`<key>=<its hash>`): one that changed since is refused and shown
again, and worktrees whose branches differ each have their own waiting (highness#613). Until then a run takes the last value you accepted, else your own command for the repo, else
none, and says so in one line. The line to accept with names the repo, so it accepts there wherever
it is run. Acceptance is kept per repo (its main checkout, so every worktree
shares it) in the state dir. Process text, tracker settings and every other key never ask.

**A local file** beside the shared one, `.claude/highness.local.json`, holds your own values for the
repo, as Claude Code's `settings.local.json` does beside `settings.json`. It wins over the shared
file and never asks; a value there that names no command (`null`, a wrong type) leaves the shared one
to be accepted. Keep it out of git (`.git/info/exclude`): one that came with the clone does not count,
whether git tracks it here, behind a committed link or in a submodule. A fresh worktree has no copy, so the main checkout's is read there.

An umbrella's file may also say what agents decide (`authority`, `crew.merge: on_green`), but only
when you name the umbrella in your personal file:

```json
{"umbrellas": ["~/work"]}
```

Each entry is the umbrella's main checkout, absolute or with `~/`; it covers that checkout's linked
worktrees and the clones it lists, not a clone in it that has a team file of its own. A `repos.txt`
in a clone proves nothing, since anyone can commit one. Until you name an umbrella, those two keys
are left out, and one line says so with the exact line to add (in the pulse);
`/hi-crew:setup` finds the umbrellas in use that you have not named.
Everything else in its file applies as before.

A session that starts in such an umbrella, or in a clone or worktree that takes its file, is also
told to ask you about it (a `SessionStart` hook in `hi-space` and `hi-crew`, which speaks once
a session; `lib/umbrella-notice.sh`). A yes lets that folder's file, now and after later changes, set
what agents may do, so say no for a folder you do not know. A no
goes into `umbrellas_declined` in the same file, and nothing asks about that folder again.

**For a team that works from an umbrella:** nobody changes the team's file. Each person, on each of
their machines, adds their own checkout's path to `umbrellas`, or says yes when their session asks.
Until then their agents lack the rights the team's `authority` list or `crew.merge` gives.

`guard.exempt_commands` and `guard.checks` are read from the personal file only: a repo's file comes
with every clone, so it may add deny patterns but never switch the guard off or run a program
(scoping them per repo: the overlays below). One exception:
`land.test`, the suite `wt.sh land` runs before it lands a branch, is read from the repo's file too —
it runs the repo's own tests, code any clone already carries. An umbrella's `land.test` tests the
umbrella's own workspaces only; a clone names its own, or you do in your file.

`"land": {"via": "pr"}` says the trunk is changed only through pull requests: `wt.sh land` then
refuses before it runs anything and points at the pull request. Set in an umbrella's file it covers
every clone without a file of its own. Default: `push`.

```json
{
  "guard": { "deny_patterns": ["terraform apply"], "exempt_commands": [], "checks": [] },
  "repo_setup": { "mode": "local" },
  "land": { "test": "bash tests/run.sh </dev/null" },
  "dispatch": { "read_dirs": ["~/plugins/team-skills"] },
  "docs": { "conventions": "docs/writing.md" },
  "research": { "dir": "docs/research" },
  "domain": { "file": "docs/domain.md", "form": "docs/model-form.md", "ideas": "ROADMAP.md" },
  "review": { "intent": "Specs live in docs/specs/<KEY>.md; the key is in the PR title.", "bots": ["lint-helper"], "voice": "~/notes/review-voice.md" },
  "session": { "language": "Russian" }
}
```

`session.language` (personal file only) is the language every highness skill answers in when the
session has no words of the person's yet — a bare `/hi-crew:pulse` or `/hi-crew:start KEY`. Once
the person writes, the chat follows what they write; unset, it is English. What waits for you as files
(What waits for you, above) is written in it too.

`reflect.where` names your team's own guide to where its knowledge lives (docs, wikis, chats, other
repos): `{"reflect": {"where": "docs/where-to-look.md"}}`, a path relative to the root of the repo
(or the umbrella) that carries the setting, or `~/…` or absolute. `/hi:reflect` reads it before it looks for what already
meets a need. Point it at a guide people keep up to date, not at a list made for this. Unset, it
searches the repo, its tracker and pull requests, the skills and an umbrella's clones. The questions it
starts from are in `lib/need.md` of every plugin; where hi-space or hi-crew is installed,
`"$(highness root)/lib/need.md"` is their path from any script.

`research.dir` is where `/hi:research` keeps its store: relative to the repo's toplevel
(default `docs/research`), or `~/…` or absolute for a store outside the repo.

`domain.file` is the repo's domain model, written by `/hi:domain-model`: relative to the
repo's toplevel, or `~/…` or absolute. Unset, it is the path the pointer line in the repo's
`CLAUDE.md` or `AGENTS.md` names, else `docs/domain.md`. `domain.form` names the repo's own form
document for the model, a path in the repo; unset, the skills use the default form. `domain.ideas`
is the repo's ideas list, for a repo that keeps one: a path in the repo (default `ROADMAP.md`).
The pulse counts the new ideas since the last clarification session: the open idea tickets opened
since (`tracker.ideas_label`, GitHub Issues only) plus the items that list gained. A forge that
does not answer within 20 seconds (`HI_IDEAS_TIMEOUT`) counts no tickets, and the line says so.
`lib/domain.sh due` prints, per repo, the last session's date and both counts (changes, ideas),
the figures to measure before anyone tunes the threshold of five.

`review.intent` is a text the team writes: where its specs live and how a PR leads to them;
`/hi:brief` reads it beside the PR body and the tickets it names. `review.bots` lists
the logins whose comments count as a bot's (a `[bot]` login always does); lists from both files
add up. `review.voice` (personal file only) names a file with the person's own voice for review
comments, read after the plugin's default and winning where they differ.

It reads two more keys. `review.brief.source` is a command that prints
a pull request as one JSON object — `{repo, number, url, title, body, author, state, draft, head,
base, diff, reviews, threads, comments}`, the full shape in `lib/brief.sh` — with
`{{PR}}` (the skill's argument) and `{{ROOT}}` filled in, quoted; unset, a GitHub PR is read with
`gh`. `review.brief.lens` is a command that prints a person's review lens as text,
`{{LOGIN}}` empty for the person themselves; `review.lens` (personal file) is the person's own lens,
text or a path to a file. Both are shown when both are set. A shared file's command runs
once you accepted it (Configuration), and until then the brief says so in one line. A team that
commits its adapter in the repo itself: each person accepts it once. A changed command is shown
again, old against new; a script it calls inside the repo still changes with the repo. A person can
also name the command themselves, in their own file or the repo's local file:

```json
{"repos": {"acme/api": {"review": {"brief": {"source": "bash {{ROOT}}/tools/pr.sh {{PR}}"}}}}}
```

The journal is
`$XDG_STATE_HOME/highness/review/briefs.jsonl` and never leaves the machine.

`dispatch.read_dirs` (personal file only) lists directories a worker started by `wt.sh dispatch`
may read but never edit — another plugin's skills or reference files, a team checkout outside
the workspace. Each becomes an `--add-dir` with an Edit deny rule beside it, as the hi plugin's own
directory already is, so the worker neither stops on "read outside working directory" nor
changes them. A directory that holds the workspace, or sits inside it, is left out.

`wt.sh dispatch` also keeps a new session off Claude Code's folder-trust and "Allow external
CLAUDE.md file imports" dialogs, which nobody watching a dispatched terminal answers. Both stay the
person's decisions, copied only from where they already made them — the caller's
`CLAUDE_CONFIG_DIR`, Claude Code's default config, or any of Orca's Claude profiles — into the
config of the account the session runs under (`--config-dir`, else the caller's
`CLAUDE_CONFIG_DIR`, else `~/.claude.json`). Trust: when the repo's main checkout or another of its
worktrees is trusted, so is the new workspace; a repo never trusted is left to ask, and a review
workspace counts only its main checkout's trust. Imports: Claude Code keeps the answer on the main
checkout's entry for every worktree of the repo, so the main checkout's yes or no is copied there
when the configs that have one agree; a review workspace gets only a no, since its branch can
import other files. Trusting a folder that holds the workspaces does not help: Claude Code stops
at a git repo's root (measured on 2.1.328). A new session that still opens on a dialog makes
dispatch exit 6 with the screen it shows. A session relaunched on another account (`account.sh move`,
`crew.sh resume`) takes along its folder's trust and the imports answer, the latter by the same rules.

For a team repo that cannot carry `.claude/highness.json`, the personal file can set keys per repo,
by `origin`'s owner or owner/repo (host ignored, keys lowercase): `"repos": {"acme": {"docs":
{"conventions": "~/acme/writing.md"}}}`. The repo's own file still wins, then `owner/repo`, then
`owner`, then the top level. Keys read from the personal file only ignore these overlays, with one
exception: `guard.checks`.

A person who works for a team and on their own repos scopes the team's guard to the team's repos
the same way. `guard.deny_patterns` and `guard.checks` under `repos.<owner>` (or `<owner/repo>`)
apply only in sessions whose repo matches; the top level's apply everywhere. A check is the
person's own program and can only deny or ask, so it is the one personal-only key an overlay may
carry; `guard.exempt_commands` stays top-level only, since any clone can carry a matching remote
name. A team's ready-gate check that sat in the top-level `guard.checks`, and so also ran in the
person's own repos, moves under the team's owner (and leaves the top level, or it runs twice there):

```json
{
  "guard": { "deny_patterns": ["terraform apply"] },
  "repos": {
    "acme": { "guard": { "checks": ["~/plugins/acme-tools/bin/ready-gate"],
                         "deny_patterns": ["acme-prod-[a-z]+"] } }
  }
}
```

### Tracker

hi-crew ships one adapter for Jira, YouTrack and GitHub Issues, `hi-crew/lib/tracker.sh`, so a
team configures its tracker instead of writing the glue. The tracker part is not secret and goes in
the team's file (or an overlay); the credential never does:

```json
{
  "tracker": {
    "kind": "jira",
    "base_url": "https://example.atlassian.net",
    "projects": ["AB"],
    "statuses": {"To Do": "todo", "In Progress": "active", "In Review": "in_review",
                 "Blocked": "waiting", "QA": "testing", "Done": "done", "Reopened": "bounced"},
    "transitions": {"in_review": "Send to review"},
    "types": {"Task": "task", "Bug": "bug", "Story": "story"},
    "fields": {"done": {"resolution": {"name": "Done"}}}
  },
  "pulse": {"sections": [{"name": "tickets", "command": "{{TRACKER}} sections"}]},
  "crew": {"process": "Read the ticket with `{{TRACKER}} read {{KEY}}`; move it with `{{TRACKER}} move {{KEY}} in_review`."}
}
```

- `kind`: `jira` (Cloud, or Data Center), `youtrack` or `github`. `base_url` and `projects` for the
  first two; `repo` (owner/repo) for GitHub, default the origin.
- `commands.comment`: your own script posts the comments, for a tracker no kind covers (then `kind`
  is not needed, and only comments work) or in place of one:
  `{"tracker": {"commands": {"comment": "~/acme/bin/ticket comment {{TICKET}} --file {{BODY_FILE}}"}}}`.
  `{{TICKET}}`, `{{BODY_FILE}}` and `{{ROOT}}` are filled in quoted, the comment is on stdin too, and
  exit 0 means posted. Whose file may set it is the rule of `forge.commands`, below.
- `statuses` maps each status name to a role: `todo`, `active`, `in_review`, `waiting`, `testing`,
  `done`, `bounced`. On GitHub the names are labels. A status left out falls back to Jira's status
  category, YouTrack's resolved flag, or GitHub's open/closed (open with no role label is `todo`).
  On Jira the category stands in only for a role `statuses` names no status for: once it maps
  `Done: done`, an unmapped `Rejected` (category done) is not `done`.
- `transitions` names, per role, the Jira transition to take or the YouTrack command to apply;
  without it a move takes the first transition (state, label) that lands in that role, except on
  Jira, where more than one such transition is refused (exit 5, naming them) until
  `transitions.<role>` picks one. `fields`
  gives the fields a move to a role must set, so a transition with required fields goes through.
- `types` maps the tracker's issue types to the branch prefix that `crew.branch`'s `{{TYPE}}`
  becomes, names matched ignoring case. With it, the tracker's type wins over a coordinator's guess,
  which is used only for a ticket with no type (or a failed read). A type it does not name stops the
  start, so list every type the team files.
- `state_field` (YouTrack, default `State`); `query`: a clause in the tracker's own query language
  that narrows the person's tickets and the candidates (a sprint, a component).
- `sprint` splits the person's `todo` tickets into the sprint's (group `sprint`) and the backlog
  (group `later`): on Jira the sprint custom field's id (`"customfield_10020"`; the field id differs
  per site), and only an active sprint counts; on YouTrack a query clause the sprint's issues match
  (`"Board {Team}: {current sprint}"`); on GitHub a milestone's title, or `"*"` for any milestone.
  Without it every `todo` ticket is `later`.
- `handed_off` keeps the person's tickets that were handed to someone else (moved to testing, say)
  while they still wait on the person: a second search for their tickets in a `waiting` or
  `testing` status that another person holds, in group `others`, with `next` naming who has it.
  `{"field": "customfield_10050"}` finds them by a developer field (on YouTrack, the field's
  name), `{"last_assignee": true}` by the person having been the assignee before the last change
  of assignee (Jira only: it reads the changelog). Not on GitHub Issues. `query` cannot do either:
  it is ANDed into the person's own tickets, so it only narrows.
- In the digest a role becomes a group: `todo` → later (or sprint, above), `active` and `bounced`
  → you, `in_review`, `testing` and `waiting` → others, and a handed-off ticket → others; `done` is
  left out.

The verbs: `status`, `sections` (the person's open tickets, as `pulse.sections` lines),
`candidates [LABEL]` (ready tickets with the label, for autostart), `read <KEY>` (the ticket as
JSON, with its role, issue type, description and comments), `move <KEY> <role>`, `comment <KEY>` (the body
on stdin), and `search [--not <KEY>...] <words> [--or <words>]...` (tickets in any status that hold all the
words of a part, at most 15 a part; on GitHub pull requests too; `--not` keeps tickets out of the output). `--github <owner/repo>` before
`comment`, `read`, `move`, `unlabel`, `search` or `create` runs it on that GitHub repo, whatever tracker is
configured.

**Filing a ticket** is one call for all three:
`create [--label <L>]... [--board <B>] [--project <KEY>] <title>`, the body on stdin, prints `<key> <url>`. What can
refuse it does so before anything is made: a label the tracker does not have (a tag in YouTrack), a field it
requires; the message is the tracker's own, exit 5. When the tracker did not answer, the ticket may exist: search
before filing again. `--board` puts a GitHub issue on that project, after it is made; when that fails the ticket
stands and stderr says so. With no `kind` and an origin on github.com it files there. On Jira and YouTrack
`tracker.create` says what to file with: `{"project": "AB", "type": "Bug", "fields": {"customfield_7": {"value": "x"}}}`.
`project` defaults to the only one in `projects`; `type` (Jira) to `Task`; `fields` are those your tracker requires,
on YouTrack a list of its `customFields` objects. The call asks nobody: whether an agent may file is the rung
`file-ticket` of the authority list.

**Ideas** (GitHub Issues only): an idea is a ticket carrying the label `ideas_label` (default
`idea`). It never rises: `sections` and `candidates` leave it out. `ideas <KEY>` names at most three
open ideas the ticket touches, by a link either way (`#N` or the issue's URL) or by two of its title
words in the idea, from one GraphQL query and jq, never a model; `crew.sh spec` puts them in a fresh
worker's spec, to be named in its direction, and on stderr for `/hi-crew:start`. `ideas` alone lists
every open idea of the root and of each clone an umbrella lists, oldest-updated first: the
coordinator offers the first while it only waits on its workers, and `/hi:design ideas` goes
through them all by theme, each ending in a decision written back with `comment`, `unlabel` and
`move <KEY> done`. Another tracker, or none with an origin off github.com: one `skipped` line, exit 0.
`{{TRACKER}}` in `pulse.sections`, `crew.process` and `crew.autostart.candidates`
becomes this command, reading the config at the coordinator's root (a worker runs in another tree).
Exit codes: 1 no credential, 2 credential rejected, 3 usage, 4 config, 5 the tracker failed.

The credential lives in your personal file only, at its top level, keyed by the tracker's host.
The adapter sends a token only to the host you paired it with, so a cloned repo's `base_url`
cannot redirect it (a `base_url` must be a plain scheme, host, port and path: no user info, query
or fragment that could hide another host), and it travels in curl's config on stdin, never in a command line:

```json
{"trackers": {"example.atlassian.net": {"email": "you@example.com", "token_command": "secret-tool lookup service jira"}}}
```

`token_env` (a variable name) is read first, then `token_command` (its first line). Jira uses basic
auth (email + API token) unless `"auth": "bearer"` (a personal access token); YouTrack takes a
permanent token as bearer. A plain `http://` URL needs `"allow_http": true`. GitHub uses `gh`'s own
login. `/hi-crew:setup` checks that the token answers.

### Forge

One script answers questions about a pull request, whatever forge it is on: `lib/forge.sh`.

- `pr view <url>`, or `pr view --head <branch>` or `--number <n>` for the origin's repo: one JSON object, `state` (`open`,
  `merged`, `closed`), `number`, `url`, `head` (the head commit), `base`, `branch` (the head branch),
  `draft`, `title`, `fork` (its branch is in another repo). `{"state": "none"}` means the forge has no such PR; `{"state": "unknown", "reason":
  "unknown forge <host>"}` means nobody told highness what that host is, so it says nothing about the PR.
- `status`: whether the origin's forge answers, and as whom: `{"kind", "host", "user"}`.
- `repo`: what the origin is, asking no forge: `{"kind", "host", "repo"}`.
- `sections`: the pulse's sections, below.

hi-crew reads through it the PR `crew.sh adopt` hands over, the PRs a ticket waits on, and a ticket's
PR looked up by its branch. CI, reviews and threads it reads on GitHub only: on another forge the
worker's spec sends it to the PR for them.

`/hi-space:worktrees` reads every PR state through it: first the PR url in the ticket's facts (hi-crew
records it; that PR may be in another repo than the workspace), else the branch. A state it cannot
read is `unknown`, and such a workspace is never safe to remove because of its PR.

The host decides: the PR url's, else the origin's. `github.com` goes through `gh`'s own login. Any
other host is read from your personal file only, at its top level:

```json
{"forges": {"git.example.com": {"kind": "forgejo", "token_command": "secret-tool lookup service forgejo"}}}
```

- `kind`: `forgejo`, or `github` for a GitHub Enterprise host (`gh`'s own login, no token here).
- `token_env` (a variable name) is read first, then `token_command` (its first line). The token needs
  read access to repositories, and to the user for `status`. It is sent only to this entry's host, and
  never in a command line.
- `base_url`: where the forge answers when that is not `https://<host>` (a port, a path). A plain
  `http://` one needs `"allow_http": true`.

A team whose own script already talks to its forge can have it answer instead, in the team's file:

```json
{"forge": {"commands": {"pr_view": "~/acme/bin/pr view --url={{PR}} --branch={{BRANCH}}"}}}
```

The verbs are `pr_view`, `status` and `sections`. `{{PR}}` is the PR's url (empty when asked by
branch), `{{BRANCH}}` the branch (empty when asked by url), `{{ROOT}}` the directory it runs in, each
filled in quoted. The command prints what the verb prints. A `pr_view` command without `{{BRANCH}}`
leaves questions by branch to the backend, and one without `{{PR}}` questions by url. The command is
taken from the config at the directory it runs in; from a repo's shared file it runs once you have
accepted it (Configuration).

Exit codes: 1 no credential, 2 credential rejected, 3 usage or a missing tool, 4 config, 5 the forge
failed, which includes a repo the credential cannot see.

### Forge sections

The pulse lists your pull requests and the reviews waiting on you by itself, from GitHub through
`gh`'s own login (`lib/forge.sh`, after the team's `pulse.sections`). No `gh` on the machine:
nothing. A PR a worker owns, or one a team section already lists, shows once.

- **my PRs**: your open PRs, each with its next step: CI failing (which checks), changes requested,
  unanswered review comments (an unresolved thread counts while it is outdated too; a reply of
  yours on the PR, or a review with a body, answers what came before it), merge conflicts, a draft
  to mark ready (or, when its branch or title names a ticket a tracker section shows in role
  `waiting`, a draft that waits on that ticket), a re-request once the changes are answered,
  approved and green: merge it; or waiting on reviewers, CI, a review check, auto-merge.
- **reviews asked of me** and **reviews asked of my team**: the PRs whose review was requested of
  you by name or through a team. A draft review of yours not yet submitted is marked; one you
  already reviewed links to what changed since your review.

Settings, under `pulse.forge` (`"forge": false` turns the sections off). The pulse was once
called the agenda: `agenda.forge` and `agenda.sections` are still read, and a key set under
`pulse` wins over the same key under `agenda`.

- `query`: search terms added to every search, say `org:acme`; default every repo you can see.
- `approvals`: how many approvals a PR needs; default GitHub's own review decision.
- `review_labels`: labels that summon reviewers; a ready PR with none is told to add the first.
- `review_checks`: a regex of check names that are review gates, not CI (waited on, never "CI
  failing").
- `reviews`: extra review queues, `[{"name": "...", "query": "label:needs-review", "group":
  "others"}]`, each a section of its own.

### Authority

What agents are meant to decide in a context, in one list: `authority` in the config, an array of
rungs ordered from atomic work (a ticket, a PR) up to strategy. hi-crew follows it and checks it
against the enforcers (hi-guard, Claude Code permissions, the forge); it enforces nothing itself.

| field | |
|---|---|
| `id` | a short name, to find a rung across files; `merge` is the merge rung |
| `can` | the kind of work or decision, in plain words: it goes into the worker spec |
| `degree` | `alone`; `veto` (the agent acts, records and reports, a person may reverse); `pick` (a person picks from the agent's options: an ask); `person` |
| `why` | why the rung stands where it does |
| `held` | a reason when the limit is deliberate; `null` when it is simply not reached yet |
| `probe` | optional: a read-only command printing `allowed` or `blocked`. `{{PROBE}} merge` (may gh's login merge here), `{{PROBE}} review` (does the trunk take a merge without an approving review), `{{PROBE}} scope <name>` (does the token carry that OAuth scope) are built in |
| `match` | optional: a regex over a denied command, path or input, so a denial can be tied to the rung |

- **The worker spec derives from it.** `pick` rungs are the "Ask when the decision is a person's"
  line, `person` rungs a "never do these yourself" line, `alone` and `veto` rungs a "yours to
  decide" line, and with a list the spec tells the worker to ask as a conflict when something
  outside blocks it inside a rung the list gives it. The merge rung sets the merge line, and whose
  an approval is in the watch (the worker's at `alone` or `veto`).
- **A look before the merge.** A worker that may merge its own pull request runs `crew.sh look <KEY>` first:
  for a change of 30 or more lines of code (documents, tests and repeated copies not counted) one fresh
  read-only agent, on Opus and on your plan only, gets the ticket, the diff and a copy of the tree, asks up to three questions
  and names up to three defects, then looks once more, harder. The worker answers every item in the pull request; no person is asked and
  nothing else waits. It takes two or three minutes. It is off where a review bot is listed (`crew.bots`, `review.bots`), where a bot or a person reviews
  the pull request, and where a person merges; `"crew": {"look": true}`, at the root or in the clone, turns it on there, `false` at either turns it off. On a forge other than GitHub only the
  listed bots are known. A look that could not run (no room in the plan, no answer) is said in the
  pull request as `NOT LOOKED AT`. Items and answers stay in the register's log; `crew.sh look-trial`
  runs the same look on a past change, to measure it (`lib/look.sh`).
- **No list: highness's default** (`lib/authority.json`). It is the asks the spec always listed, plus
  `judges-work` at `veto` (a change to what judges the work, beyond the tests of what the ticket changes: the worker
  makes it and says so in the pull request) and `file-ticket` at `pick`: filing a ticket for a problem the worker
  found outside its ticket. The spec always has the worker list such a problem under "Found along
  the way" in its pull request and never fix it silently; the rung decides whether it may also
  file one, and whether a sweep files in a team's Jira or YouTrack (`alone` in a context whose agents keep the tracker, `person` where only people file).
  A list that names no filing makes the worker propose it in its ask. Two more rungs at `pick`
  come from the check every worker makes on a fresh ticket before its direction (is the need
  real, is this the right change): `reframe-ticket`, building a different change than the ticket
  asks when its need is real, and `drop-ticket`, not building a ticket whose need is not real. The
  check is always made; the rungs decide only what the worker may do with a no (an owner's own
  repos may set `reframe-ticket` to `veto`: build the better change and say so in the PR). A list
  that names neither makes the worker ask, and it never closes or rewrites the ticket itself. And `crew.merge` is the
  merge rung's default (`never`: `person`; `on_green`: `alone`), and it also decides the merge rung of a list that has none. `on_green` counts
  only from your own file or the file of an umbrella you name (Trust, below).
- **Trust.** The list is read from the team file of an umbrella you name (`umbrellas`, Configuration), else from your own config (its top
  level, or `repos.<owner>` for one context), else the default. A repo's own committed file may only
  narrow it: a lower degree for a rung of the same `id`, or a new rung at `pick` or `person`;
  anything wider is ignored and its probes never run. A repo must not grant itself rights. An
  umbrella you have not named counts as such a repo, and the check, the pulse and `crew.sh spec` say
  how to name it. `crew.merge` follows the same rule: a repo's own file may only set `never`, which
  lowers yours, a `merge` rung of your own list included (an umbrella's `never` too). It holds as well when the
  ticket is started from an umbrella: the ticket's own clone narrows what the umbrella gives, and a spec built
  there for a clone it cannot tell leaves merging to a person (`crew.sh spec --repo` names it). **For a team that commits `on_green` in a repo:** each person adds
  `{"repos": {"<owner>/<repo>": {"crew": {"merge": "on_green"}}}}` to their own file; until then its
  workers leave merging to a person, and `crew.sh spec` and `crew.sh authority` say so. A `never`
  there says no and ends that line.
- **The check.** `crew.sh authority [--root R]` prints the list and runs every probe in the cwd's
  repo: the list gives it but the enforcer blocks it, or the list reserves it but the enforcer
  permits it, are mismatches (exit 1); a rung with no probe shows `unchecked`. The pulse shows the
  mismatches and failed probes (section `authority`, probed in the root's repo), and the rights of an
  umbrella you have not named; nothing when all agree, or no list is set. The weekly look is told which
  denials hit inside an `alone` or `veto` rung (`match`).
- **Read live.** A worker's brief holds a copy of the merge line and the asks. Before a decision, and before it merges, the
  worker runs `crew.sh authority now <KEY>`, which prints them as they are at that moment, so a rung you move reaches a
  worker already at work. When it cannot be read, the worker asks and merges nothing.
- **Ask about everything.** `crew.sh authority ask-all on` has agents ask first about everything the list gives them
  (each `alone` and `veto` rung reads as `pick`), in the place of work you run it in; `off` gives it back. It is kept in
  your own state on this machine, never in a list, so nobody else's agents change. A worker's session cannot turn it. The
  check and the pulse say while it is on.
- **An offer to move a kind.** With `crew.inbox` on, the pulse shows at most one, and `crew.sh authority offer` prints it.
  It looks at the last eight weeks. Back to asking: a kind agents decide, after something they decided under it was taken back. To agents:
  a kind you are asked about, when you answered five times or more, the first three weeks ago, never otherwise than was recommended
  (an answer given in the worker's own chat bars it, since its words are not kept), the work typically waited an hour or more, and three things
  done on those answers, changes or merged pull requests, have stood three weeks with none taken back. Agreement alone offers nothing. A kind with `held` set, or at `person`, is never offered. `offer yes <id>` keeps your word and prints what to change in the list, `offer no <id>`
  leaves it. Either way that kind's record starts again, as it does with another model. It counts only
  the answers and decisions that name their kind, which workers do since 0.1.152.

Three shapes, in the person's own config (or an umbrella's file):

```json
{"authority": [
  {"id": "code", "can": "the code, its tests and the PR", "degree": "alone", "why": "my own repos", "held": null},
  {"id": "merge", "can": "merge my own PR once green", "degree": "alone", "why": "revert is the undo", "held": null, "probe": "{{PROBE}} merge"},
  {"id": "public", "can": "make a repo public", "degree": "pick", "why": "publication cannot be undone", "held": "irreversible"}
]}
```

An owner's own repos, above. A rank-and-file developer, where the agent does one person's work and
anything above it is not theirs to hand over, under `repos.<their employer>`:

```json
{"authority": [
  {"id": "code", "can": "one ticket's code and its PR", "degree": "alone", "why": "my own work", "held": null},
  {"id": "merge", "can": "merge a PR", "degree": "person", "why": "the team's reviewers merge", "held": "not mine to hand over", "probe": "{{PROBE}} merge"},
  {"id": "scope", "can": "what the team builds next", "degree": "person", "why": "the team lead's", "held": "not mine to hand over"}
]}
```

A team that runs its whole development through agents, with some limits held on purpose:

```json
{"authority": [
  {"id": "code", "can": "the code, its tests and the PR", "degree": "alone", "why": "the team's agreement", "held": null},
  {"id": "deps", "can": "a new dependency", "degree": "veto", "why": "cheap to revert", "held": null},
  {"id": "merge", "can": "merge after a person's approval", "degree": "alone", "why": "a person reviewed it", "held": null, "probe": "{{PROBE}} review", "match": "gh pr merge"},
  {"id": "review", "can": "be the responsible second reviewer", "degree": "person", "why": "an AI reviewer is never the responsible second reviewer", "held": "deliberate"},
  {"id": "production", "can": "production, card data and money", "degree": "person", "why": "compliance", "held": "deliberate"}
]}
```

## Orca

`hi` writes a small launcher, `~/.local/bin/highness`, at session start, so Orca (outside Claude
Code) can reach the plugin. To set up every new worktree of a repo for the whole team, commit an
`orca.yaml` at its root (each person approves its commands once in Orca):

```yaml
scripts:
  setup: '"$HOME/.local/bin/highness" worktree-setup || true'
  archive: '"$HOME/.local/bin/highness" worktree-teardown || true'
```

A personal hook set in Orca's repo settings takes precedence over `orca.yaml` unless the repo's
command source policy says otherwise; `/hi-space:repo-setup` shows which one Orca will run.

In an Orca tab, `hi` asks the agent to name the tab after the work in it — the ticket or the thing
being fixed, not the skill that opened the session — and to rename it when the subject changes
(`lib/tab-title.sh`; `highness tab-title "<title>"` from a shell). Turn off Orca's own **Auto
Generate Tab Titles** so the two do not overwrite each other. A tab opened from another Orca
window, with this host as its remote server, keeps its old name there: Orca stores the rename on
this host but that window does not redraw it.

## Requirements

bash 3.2+, git, jq 1.7+. Optional: [Orca](https://github.com/stablyai/orca) 1.4.310 or newer. hi follows the current Orca and keeps no path for an older one: with an older Orca, `wt.sh` says to update it and makes plain git worktrees meanwhile.

## Tests

`bash tests/run.sh </dev/null`

Runs started at once on one machine share its cores (perl, which macOS and most Linux have, holds the slots; without it each run takes them all). `-j N` limits one run.
