# Orca, requirements and tests

What highness needs, how it sits in Orca, and how to run its tests.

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

Linux or macOS, bash 3.2+, git, jq 1.7+. Optional: [Orca](https://github.com/stablyai/orca) 1.4.310 or newer. hi follows the current Orca and keeps no path for an older one: with an older Orca, `wt.sh` says to update it and makes plain git worktrees meanwhile.

## Tests

`bash tests/run.sh </dev/null`

Runs started at once on one machine share its cores (perl, which macOS and most Linux have, holds the slots; without it each run takes them all). `-j N` limits one run.
