---
name: worktrees
description: Show, find, create, land and clean up this repo's workspaces (Orca workspaces, or plain git worktrees when there is no Orca) — one table with lineage, what each is for, its PR and its state; a clean-up removes those whose work has landed and says why each other stays. Use when the user asks about worktrees or workspaces ("clean up worktrees", "where is <KEY>'s workspace", "what workspaces do I have", "make me a scratch workspace for X") or wants to resume a session started in one, or to land a workspace's branch on the trunk ("land it") — and whenever the agent itself needs a new tree to edit in.
---

# /hi-space:worktrees

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), Read one file
per call, 2–4 options per question.

Every shell call starts with `L="${CLAUDE_PLUGIN_ROOT}/lib"` (if that path does not exist:
`L="$("$HOME/.local/bin/highness" root)/lib"`) and runs from inside the repo: the main checkout or
any of its workspaces. Outside a repo `wt.sh` exits 2; say so and stop.

A workspace is the home of one piece of work, of one of three kinds: `ticket` (a ticket key such
as `AB-123`, or `<repo>#<n>` for an issue), `review` (a PR number, the tree detached at its head)
or `work` (a slug, for anything without a ticket). Its record (name, parent, session, base) lives
in `<git-common-dir>/hi/`, shared by every worktree of the repo and never committed.

In an umbrella repo (`bash "$L/umbrella.sh" root` succeeds: a `repos.txt` at the top lists nested
clones; when they are cloned into a subdirectory, the umbrella's `.claude/highness.json` names it
as `umbrella.dir`) work on a nested clone runs per clone as `bash "$L/wt.sh" --repo <clone> …`, the clones
from `bash "$L/umbrella.sh" repos --paths`. The table is one table across clones (and the
umbrella's own) with a repo column; a create goes to the clone the work belongs to (ask when that
is unclear). A new session opens where its first write lands: a worker, which edits, in a
workspace of the repo it changes; a session for the person, which starts by talking (a rebuild, a
design talk, a question to work through), in the same directory as the session that spawns it —
`wt.sh dispatch <the main checkout it runs in> --brief <file>`, the umbrella's root included — and it makes its own workspace when it later edits. Only a change to the umbrella's own files (`repos.txt`, its docs and config) gets a
workspace of the umbrella: `wt.sh create --umbrella …` from the umbrella — a plain `create` there
refuses, so a nested change never lands in it. A nested workspace made from a workspace of the
umbrella records `umbrella: <that workspace>` (`rec get … umbrella`) and goes under it with `↳`.

## 1. The table (the default answer)

```bash
bash "$L/wt.sh" list --state
```

One TSV row per workspace. Read fields with `cut -f` (never `IFS=$'\t' read`: empty fields shift
the columns). Columns: 1 path · 2 sel · 3 branch · 4 head · 5 kind · 6 key · 7 name · 8 parent ·
9 session · 10 backend · 11 dirty · 12 pushed · 13 ignored · 14 pr · 15 terminal · 16 age (days) ·
17 safe · 18 reasons.

Render one table. A child (its col 8 is another row's col 1) goes right under its parent, with `↳`:

| | workspace | kind | age | PR | state |
|---|---|---|---|---|---|
| ✅ | AB-101 · Retry lock ordering | ticket | 3d | merged #11 | |
| ❓ | AB-103 · Epic sync | ticket | 9d | merged #13 | HEAD not on any remote |
| | ↳ review #4480 · AB-101 retry | review | 1d | open #4480 | Claude idle |

- ✅: col 17 is `yes` and col 14 is `merged#…` or `landed` (no PR, its own commits in `origin/HEAD`).
  ❓: merged or landed, but col 17 is `no`. No mark: work still going on.
- The state column is col 18 in plain words: `cwd` you are in it · `pr-open` PR open · `pr-unknown`
  PR state unknown (its forge did not answer, or its host is not in the config's `forges`) · `no-pr` no PR, nothing of its own in trunk yet · `pr-stale` an old PR on this
  branch, new work since · `dirty` uncommitted changes · `unpushed` HEAD not on any remote ·
  `nested` a clone made inside it holds work that is nowhere else ·
  `ignored` a file git ignores that nothing says can be made again ·
  `busy` an agent (an Orca terminal or chat) is busy there · `agent-unknown` Orca is on this machine and did not say who is in it ·
  `open-window` its tmux window is open ·
  `broken` the folder lost its `.git` file, so nothing in it can be checked (cols 11–13 and 16 are
  `-`): mark it ❓ whatever col 14 says. `remove <path>` only clears git's record and keeps the
  folder and branch; `git worktree repair <path>` from the main checkout brings it back instead.
  `create`, `dispatch` and `land` refuse such a workspace and `find` warns on stderr: show the person
  both ways out, and never work in the folder.
  Empty: col 15 (`idle` → "Claude idle").
- Nothing else: no paths, no shas. A path is shown only when the user asks where something is.

The table asks nothing: finished workspaces go by the sweep (§2, "Clean up").

## 2. Plain requests

- **"Where is X?"** → `bash "$L/wt.sh" find --ticket <KEY>` (or `--review <n>`, `--branch <b>`,
  `--work <slug>`). Answer with the name, the path (col 1), and, when col 9 is set,
  `cd <path> && claude --resume <session>`. With Orca (col 10 `orca`), it is also in the sidebar
  under that name.
- **"Make me a scratch workspace for X"** → name: 3–5 words from the user's own description;
  slug: that name lowercased with `-` for spaces. Base: the branch `origin/HEAD` points at, unless
  the user or the repo's docs name another trunk. Creating it is automatic; announce it, do not
  ask:

  ```bash
  bash "$L/wt.sh" create --kind work --key <slug> --name '<name>' --base origin/<trunk> --branch work/<slug>
  ```

- **A workspace for a ticket** → `create --kind ticket --key <KEY> --name '<KEY> · <title>'
  --base origin/<trunk> --branch <a branch carrying KEY>` (or `--adopt <existing branch>`). For a
  review → `bash "$L/wt.sh" review-head --pr <n> --base-ref <base>` prints `base<TAB>head`, then
  `create --kind review --key <n> --name 'review #<n> · <title>' --detach <head>`.

  Every new workspace is a child: without `--parent` its parent is the workspace the call runs in —
  the main checkout, a tree `wt.sh` made, or one made in Orca's UI. Run it from where the work was
  asked for; pass `--parent <path>` only to hang it elsewhere. Never make an orphan (Orca's
  `--no-parent`, a bare `git worktree add`): it loses its lineage in the sidebar and in this table.

  When the user also said what to do there, write that as a brief (Write tool, a temp file) and run
  `bash "$L/wt.sh" dispatch <path> --brief <file>` (a new session: returns within ~10 s, once its
  hooks or its screen show the turn running, or its screen a dialog; within ~25 s when a live
  session there gets the brief: `via=send` once Orca, the session's hooks or the terminal's screen
  show the turn started; exit 5, `via=unconfirmed`: typed in but not seen taken — show the user the
  screen tail stderr prints and never resend blindly, it could submit twice; exit 3: it is mid-turn
  or on a dialog waiting for an answer, by its hooks (hi-crew) or else its screen (stderr says
  which and shows it),
  `via=busy`, or an Orca chat is open there, `via=chat`: Orca cannot type into a chat, so tell the
  user to paste the line stderr names into it; exit 6: the new session opened on a dialog — most
  often Claude Code's folder trust or external CLAUDE.md imports, when the person never answered
  it for the repo's main checkout — show the user the
  screen tail and the terminal; it waits there until someone answers). Stdout:
  `session<TAB>via<TAB>handle`; `via=print` → line 2 is the command for the user to run. At the main
  checkout a dispatch always opens a new terminal and never types into a session already there:
  a new session with the brief (a session for the person, above), or `--resume <session>`, one
  that ran there, where exit 3 means that session already runs.
- **"Land it"** (a `ticket` or `work` workspace whose branch goes straight onto the trunk, no PR) →
  first `bash "$L/config.sh" get .land.via` in the workspace: `pr` means this trunk is changed only
  through pull requests, so never offer or run `land`; offer to push the branch and open one. Else
  `bash "$L/wt.sh" land <path>`. It merges `origin/<trunk>` into the branch, runs the test command,
  fetches, and when the trunk moved during the tests merges and tests again; then it fast-forwards
  the trunk in the main checkout and pushes it. The test command is `land.test` from the highness
  config (the repo's own `.claude/highness.json` first, never an umbrella's for its clones), or
  `--test '<cmd>'`. Exit 3 is a refusal — `land.via: pr`, a dirty main checkout or one off the trunk,
  a dirty workspace, a review workspace, a settings file that cannot be read, no test command — say why in words; exit 1 (a conflict,
  failing tests, the trunk kept moving, a push the server refused): show stderr's last line. Never land from a review workspace or with the tests skipped.
- **"Clean up"** → `bash "$L/wt.sh" sweep`, with no question first: it removes every workspace whose work
  has landed, whatever its kind, never by force, and keeps each one where something could be lost or
  cannot be told (`--dry-run` only lists them; `--all` goes over every repo on the machine). TSV:
  `removed`, `would`, `stays`, `failed` or `leaked` · path · name · why. Say what went in one line and each
  one that stayed with its reason. A `leaked` row's `sudo rm -rf` is the user's: print it, never run it.
  When `bash "$L/config.sh" get --user .workspaces.auto_remove` is not `true`, say in one line that the
  machine can do this by itself: `{"workspaces": {"auto_remove": true}}` in their own highness config.
- **"Remove X"** → `bash "$L/wt.sh" remove-if-safe <path>`; exit 3 → show its `unsafe` lines in words,
  and only on a yes to them `bash "$L/wt.sh" remove <path>` (it also takes the folder or name, and refuses
  one that names several). It asks a little more than the table shows: `hidden` a change git was told to
  overlook · `left` a commit on no branch · `midway` an unfinished merge or rebase · `submodule` · `nested` ·
  `mount` · `moved` · `unknown`. Exit 1: Orca or git refused, nothing is forced; say its words. Report `wt.sh`'s own `removed "…"` line: what happened to the branch, and how
  to resume the chat.

## 3. Rules

- A workspace is removed only by `sweep`, by `remove-if-safe`, or by `remove <path>` after the user said
  yes to it this turn.
- `wt.sh` refuses to remove the workspace this session stands in; say so, offer the main checkout.
- `wt.sh create` runs the worktree setup (`highness worktree-setup`: local config links, the repo's
  own setup script) on both backends; a fresh tree is ready when `create` returns.
- Nothing here edits files in a workspace.
