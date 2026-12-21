---
name: repo-setup
description: Set up or re-check one repo for hi workspaces — the highness launcher, the Orca worktree hooks (a committed orca.yaml and each person's own hook fields), the repo's own worktree delegate, and the Orca board columns hi needs. One status table, then one proposed fix per gap. In "local" mode (the default; config repo_setup.mode) it never writes a file the repo tracks. Use when the user asks to set up, align, onboard or check a repo for Orca worktrees.
---

# /hi-space:repo-setup

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), Read one file
per call, 2–4 options per question.

`L="${CLAUDE_PLUGIN_ROOT}/lib"` (if that path does not exist: `L="$("$HOME/.local/bin/highness" root)/lib"`).
The script measures; you render, propose and ask.

## 1. Status

First, in an umbrella repo (`bash "$L/umbrella.sh" root` succeeds) the umbrella itself is not set
up for workspaces: ask which nested clone (`bash "$L/umbrella.sh" repos`) and run every step below,
this one included, as `cd <clone> && …`.

    bash "$L/repo-setup.sh" status

Exit 3 → not in a git repo: say so and stop. Render the rows as one short table (item, state,
detail). The `mode` row decides every write below. It comes from `repo_setup.mode` in the
highness config — the repo's `.claude/highness.json` (a team's), else the user's
`~/.config/highness/config.json`:

- `commit`: the user may commit to this repo. Writes happen in a workspace (never the main
  checkout), are committed and land the way the repo lands work. A revert is the undo; nothing is
  left staged for the user to ship.
- `local` (also when unset or unknown): nothing the repo tracks is written. Before every file
  write, run `bash "$L/repo-setup.sh" guard <path>`; a non-zero exit turns that write into a
  printed proposal (the exact block and where it goes) for the user to take to the team.

## 2. One fix per row that is not OK

In this order, one payload per row, each shown before it runs and run only on a yes. Rows that
are already fine get no line.

Read `${CLAUDE_PLUGIN_ROOT}/lib/repo-setup-rows.md` with the Read tool: what each row's states mean
and the fix for each (launcher, orca-yaml / orca-setup / orca-archive, delegate, board).

## 3. Close

Re-run `status` and show only the rows that changed. Say what was written, what was committed,
and what was printed as a proposal. A durable fact learned here (a repo quirk) belongs in the
repo's own agent instructions or memory.
