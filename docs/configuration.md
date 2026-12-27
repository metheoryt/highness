# Configuration

Every setting, the trackers, the forges and who may decide what.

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

`docs.conventions` names the file with your team's rules for documents; `/hi:write-doc` and
`/hi:rebuild` read it. A relative path is relative to the root of the repo, or of the umbrella when
its file applies there, so every clone the umbrella lists reads the umbrella's one file. The same
holds for a value from your own file (a `repos.<owner>` block too) or a local file: to name a file
anywhere else, write `~/…` or an absolute path. `config.sh path .docs.conventions` prints the
file meant.

`reflect.where` names your team's own guide to where its knowledge lives (docs, wikis, chats, other
repos): `{"reflect": {"where": "docs/where-to-look.md"}}`, a path
resolved the same way as `docs.conventions`. `/hi:reflect` reads it before it looks for what already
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

## Fresh clones

An agent answers from the clones it reads, and a session stays open for days. So with `hi-space`, when
your message comes 15 minutes or more after the last refresh, the clones are fetched and
fast-forwarded to their trunks before the agent starts (`lib/clones.sh` of the plugin, a
`UserPromptSubmit` hook).

**Which clones:**

- one repository, with no umbrella above it: that repository's main checkout;
- in an umbrella (a git checkout with a `repos.txt` that lists clones inside it): the clones it lists. Never
  the umbrella's own checkout, and never a clone in the folder that the list lacks (one you deploy from, say),
  even when your session is in it;
- in a workspace: the clones above, never the workspace's own branch;
- in a folder that has such a list but is no git checkout, and in the clones there: nothing.

**What happens:**

- **Local work is never touched.** Only a clone on its trunk, with no changes git tracks and no commits
  of its own, moves. Any other is not even fetched, and the agent hears its name once a session. An
  untracked file does not hold the clone back; when the trunk brings one of the same name, the clone
  stays as it is. The clone's own git hooks (`post-merge`) do not run. No branch is deleted.
  `git reflog` in a clone shows each move and the commit before it.
- **The wait** is at most 30 seconds, and only when a refresh is due; then your message goes on and the
  refresh finishes in the background. Sessions opened together share one refresh.
- **With no network** your message goes on too. The next try comes with a message 3 minutes or more
  later, and holds it for 10 seconds at most.
- **What stayed old is told to the agent,** not to you, in one line: which clones could not be refreshed, and
  since when. A session hears it again once that age has doubled.
- **Refreshed by something else already?** A clone whose trunk was fetched in the last 10 minutes, by a
  team's start-up step or a timer, is not fetched again. If your team has a hook of its own that
  refreshes on each message, drop it or turn this one off: two at once can meet on a git lock.

To turn it off, write `{"clones": {"refresh": false}}` in `~/.config/highness/config.json` for yourself,
or in the committed `.claude/highness.json` of the umbrella (or of the one repository) for everyone. Unlike other
keys, a `false` in either holds over a `true` in the other. Headless runs (`claude -p`) refresh nothing.
Another agent, or you, can run `clones.sh refresh`, which prints the line the agent would get.

## Tracker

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

## Forge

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
leaves questions by branch to the backend, and one without `{{PR}}` questions by url. It may add
`ended`, when a merged or closed PR ended (`2026-05-01T10:00:00Z`): a ticket worked a second time on a
branch of the same name then does not take the earlier PR for its own. The command is
taken from the config at the directory it runs in; from a repo's shared file it runs once you have
accepted it (Configuration).

Exit codes: 1 no credential, 2 credential rejected, 3 usage or a missing tool, 4 config, 5 the forge
failed, which includes a repo the credential cannot see.

## Forge sections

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

## Authority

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
  runs the same look on a past change, to measure it (`lib/look.sh`), and `look-trials` a set of them by itself
  ([working.md](working.md#the-look-measured)).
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

