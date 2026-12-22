---
name: setup
description: Check and fix what a machine and a person need before the first /hi-crew:start — jq, Orca and its orchestration, the highness launcher, which highness plugins each Claude profile Orca uses loads (missing, loaded twice, stale project pins, project pins at another version than the user install), the hi-crew watch, the board columns hi moves workspaces between, the person's highness config (crew.agent, crew.model, session.language, a repo overlay, their preferences file, offering /hi-crew:meet when there is none) — and then the repo in the cwd (an Orca project, plus every repo-setup row). One status table, then one proposed fix per gap, each run only on a yes. Never writes a file a repo tracks. Use on a fresh box, when the user asks to set up or check hi / hi-crew / highness, "why does hi-crew not work here", or before a first /hi-crew:start.
---

# /hi-crew:setup

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), Read one file
per call, 2–4 options per question.

`L="${CLAUDE_PLUGIN_ROOT}/lib"` (if that path does not exist: `L="$("$HOME/.local/bin/highness" root)/lib"`).
The script measures; you render, propose and ask. It needs no repo; run it from the repo the person
will start tickets in, and the repo section comes along.

## 1. Status

    bash "$L/setup-check.sh" rows --all

It runs `setup.sh status` and keeps the result, which later session starts read. Rows are
`class<TAB>section<TAB>name<TAB>state<TAB>detail`; the class says what a row needs: `fine` nothing,
`breaks` first, `advice` after it, `unchecked` could not be read (say so, propose nothing), `declined`
the person already said no (name those in one closing line, propose none unless they ask), `updated`
this session runs an older copy of the plugins (say it first: `/reload-plugins`, or reopen the tab).

Render one short table per section (machine, person, repo): item, state, detail. Paste states and paths as they are.

## 2. One fix per row that is not OK

Read `${CLAUDE_PLUGIN_ROOT}/lib/setup-rows.md`: the fix for each row, under its section, and where a
no goes. In table order, one payload per row, each shown before it runs and run only on a yes. Rows
that are fine get no line. A fix that is the person's to make by hand (the Orca UI) gets the exact
steps, and is never reported as done until a re-run shows it.

Writes stay outside every repo: Orca's state through its CLI, the Claude Code profile through
`claude plugin`, the person's own `~/.config/highness/config.json`. A row whose fix would write a
file a repo tracks is a printed proposal: the exact block and where it goes.

## 3. Close

Re-run `rows --all` and show only the rows that changed. Say what was done, what is left for the
person in the Orca UI, and which fixes need a new Claude Code session. Then the first run, in two
lines: `/hi-crew:start <KEY>`, where `<KEY>` is letters, digits, `.`, `_` and `-` only and does
not start with a dot (`repo-24`, not `repo#24`).
