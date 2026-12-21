# repo-setup rows — one fix per row that is not OK

Read by `/hi-space:repo-setup` and by `/hi-crew:setup`, which shows the same repo rows; it lives in
`lib/` because both plugins carry it there. `$L` is the plugin's `lib/`, and the `mode` row (commit or
local) decides every write, as the calling skill says.

## launcher

Orca's hooks reach the plugin through `~/.local/bin/highness` (or `$HIGHNESS_BIN_DIR`), a small
script the plugin's SessionStart hook rewrites to point at the installed version.

- `missing` / `stale`: it is written at the next Claude Code session start with hi-space or hi-crew
  enabled; nothing to do now. To repair a worktree made meanwhile, run
  `bash "$L/worktree-setup.sh"` from inside it.
- `foreign`: a file of the user's own sits there and is never replaced. The user moves it, or
  sets `HIGHNESS_BIN_DIR` (then the orca.yaml commands below need that path).

## orca-yaml / orca-setup / orca-archive

Orca runs a worktree's setup and archive scripts from two sources: the repo's committed
`orca.yaml` (read from the main checkout; each person approves its commands once in a trust
dialog, and again whenever the command text changes) and each person's own hook fields in Orca →
the repo's settings. Per repo, Orca's **command source** setting (`commandSourcePolicy`) decides:
`shared-only` (orca.yaml), `local-only` (the person's fields) or `run-both`. Unset, it is
`local-only` for a slot where the person has a local script — so a leftover local script
silently hides orca.yaml — and `shared-only` otherwise. `orca-setup` / `orca-archive` say what
Orca will actually run.

The team recipe, committed at the repo root:

```yaml
scripts:
  setup: '"$HOME/.local/bin/highness" worktree-setup || true'
  archive: '"$HOME/.local/bin/highness" worktree-teardown || true'
```

`|| true` keeps a teammate without hi-space or hi-crew (no launcher) able to create and, above all,
remove worktrees: a failing archive script blocks Orca's removal. Keep this text byte-stable —
any change re-asks every teammate's trust.

- `orca-yaml none` / `unwired` / `partial` / `other`: in `commit` mode, add or complete the
  `scripts:` block above (keep any other keys the file has: `defaultTabs`,
  `setupAgentStartupPolicy`, …; an existing `scripts.setup` that runs something else is the
  user's call: chain it, `<theirs> && <ours>`, only on a yes). In `local` mode `orca.yaml` is
  tracked or would show in `git status`: print the block as a proposal for the team.
- `WIRED` / `LEGACY`: nothing. `LEGACY <value>` is an older local form that still works; say so,
  the preferred one is optional. Values a person's setup has always used can be accepted in the
  config: `repo_setup.accept.setup` / `.archive` (arrays).
- `SHADOWED`: orca.yaml is wired, but the person's own hook field runs instead. Fix in Orca →
  the repo's settings: clear that field, or set the command source to "run both".
- `TWICE`: both run highness — harmless for the setup (it skips what is done) but slow; clear the
  local field.
- `UNWIRED`, no orca.yaml in reach (a repo the team will not commit to): the person pastes the
  same two commands into Orca → the repo's settings → **Setup script** / **Archive script**.
- `CONFLICT <value>`: another script runs; the user decides. A person's own script that does what
  highness's worktree setup does is accepted by adding its exact text to
  `repo_setup.accept.setup` / `.archive` in their config; it then reads `LEGACY`.
- `UNKNOWN`: Orca's `profile-state.db` exists but cannot be read here (no python3, or one without
  its `sqlite3` module); the detail says which. Nothing is known about the hooks: install python3
  with sqlite3 and re-check, never fix on a guess.
- `ABSENT`: the repo is not listed in Orca yet: open it there once. On Windows, register a repo at
  its WSL path (`\\wsl.localhost\<distro>\home\<user>\…`), never `C:/…`: Orca runs the hook through
  cmd.exe there, where neither `bash` nor `$HOME` resolve.
- Any fix affects only worktrees Orca creates afterwards. To repair an existing one, run
  `bash "$L/worktree-setup.sh"` from inside it.

`wt.sh create` does not depend on any of this: it runs the setup itself on both backends.

## delegate

- `none`: `bash "$L/repo-setup.sh" scaffold-delegate`. It copies the template to
  `.orca/worktree-setup.sh` in `commit` mode, or to `<git-common-dir>/hi/worktree-setup.sh`
  in `local` mode: never committed, shared by every worktree, and run after the repo's own
  committed delegate. Repo-specific steps go between the `repo-setup:managed:repo-steps`
  markers; every step stays non-fatal.
- An existing delegate is never overwritten: `scaffold-delegate` prints the diff against the
  template and exits 1. Show the diff; the user decides.

## board

The Orca board columns hi itself moves workspaces to, by label: **In progress** (`wt.sh create`
puts every new workspace there) and **Review queue** (a review workspace). The set is per box,
not per repo. `wt.sh board` knows more columns (Mains, In review, QA, Done, Waiting author, Needs
me) for a plugin built on it, which checks those itself (`board.sh missing <column> ...`).

- `missing <labels>`: a move to one of these is skipped (`board: Orca has no "<label>" column`).
  Orca's CLI cannot add a column, so the person adds each by hand, spelled exactly: open the
  **Workspace board**, its **Board settings** menu → **Statuses** → **Add status**, then **Rename**
  it to the label. Never write Orca's profile database.
- `unknown`: the set could not be read; the detail says why.
