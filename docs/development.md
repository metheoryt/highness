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

In an Orca tab, `hi-space` asks the agent to name the session after the work in it — the ticket or
the thing being fixed, not the skill that opened it — and again when the subject changes
(`lib/tab-title.sh`). The name goes to the session's own title, which `/resume` lists and Orca shows
on the tab; it applies with the person's next message. A name given with `/rename` is never
replaced. A name given to the tab in Orca stays on the tab only. Turn off Orca's own **Auto Generate Tab
Titles**, which names a tab after what was typed first.

## Requirements

Linux or macOS, bash 3.2+, git, jq 1.7+. Optional: [Orca](https://github.com/stablyai/orca) 1.4.310 or newer. hi follows the current Orca and keeps no path for an older one: with an older Orca, `wt.sh` says to update it and makes plain git worktrees meanwhile.

## Tests

`bash tests/run.sh </dev/null`

Runs started at once on one machine share its cores (perl, which macOS and most Linux have, holds the slots; without it each run takes them all). `-j N` limits one run.
