# highness

Public Claude Code plugin marketplace of five plugins, each self-sufficient and serving one direction: `hi` (the craft: design rounds and `/hi:reflect`, a blind second design before building; `/hi:rebuild`; a standing text of a few lines in every session; writing, research and the domain model; pull request briefs), `hi-space` (workspaces), `hi-guard` (Bash guard), `hi-crew` (ticket workers on Orca, with setup, account and meet), `hi-threads` (a journal of work threads across sessions). A sixth, `highness`, is the one-command install: only a manifest whose `dependencies` bring `hi`, `hi-crew` and `hi-space` (`tests/bundle_test.sh`).

`docs/domain.md` is the domain model: the terms, their states and the rules with the test that holds each. Read it before a change. `docs/model.md` is the owner's one-page model of where highness is going; only the owner's word changes it.

- Everything here is generic and public: no owner, company, host or private-path names.
  `tests/conventions_test.sh` enforces it.
- Layering: highness stays generic. A team keeps its process text, tracker config (`tracker`:
  instance URL, projects, statuses, transitions, fields) and team-only hooks in its own private
  repo or plugin, installed beside highness. Its settings reach highness only through the config
  `lib/config.sh` reads: the repo's committed `.claude/highness.json`, or a `repos.<owner>` block in
  each person's file for a repo that cannot carry one. Credentials stay in the person's own file
  (`trackers.<host>`, `forges.<host>`), never in a repo. Test for new code: would another team or a personal repo
  use it unchanged? Then it belongs here; if it names a team, its tracker or its rules, it does not.
- A plugin works alone (highness#457). It may use another only when that one is enabled
  (`hi_plugin_enabled` in a script; in skill text, the paragraph names the check: enabled, or the
  command among the session's skills), never require it. A plugin with an every-turn or
  every-tool-call hook (hi-guard, hi-crew, hi-threads, hi-space) carries nothing beyond its own direction.
  Each `plugin.json` description ends with `Install it … . Hooks: … .`, its install reason and what
  its hooks cost. `tests/conventions_test.sh` holds all three.
- Each plugin is self-contained (installed on its own), and a script reaches only files inside its
  own plugin root: Claude Code installs each plugin alone (`cache/<marketplace>/<plugin>/<version>/`)
  and gives no way to find another. So every script, and every file a script reads, lives in one
  tree, the top-level `lib/`, and `bash tests/sync-lib.sh` copies it whole into every
  `plugins/<p>/lib/`. Edit `lib/`, never a copy, then sync (`tests/config_copies_test.sh` checks
  the copies; `tests/conventions_test.sh` fails a path that climbs out of a plugin root). Whether
  another plugin is enabled (its hooks, its consent) is `hi_plugin_enabled` in `lib/hi-lib.sh`: a
  yes or no, never a path to its files.
- bash 3.2 is the floor; BSD awk/sed (macOS) must work. On Linux, check the floor with
  `bash tests/build-bash32.sh <dir>` (a static bash 3.2.57; needs docker) and
  `bash tests/run.sh --bash <dir>/bash </dev/null`.
- jq 1.7 is the floor too: macOS's `/usr/bin/jq` is 1.7.1, whose parser rejects what 1.8 takes
  (an object value with a bare `+`, `{a: .x + "s"}`, needs parentheses). Check it with
  `bash tests/get-jq17.sh <dir>` and `bash tests/run.sh --jq <dir>/jq </dev/null`.
- Both floors in one run: `bash tests/run.sh --jq <dir>/jq --bash <dir>/bash </dev/null`. `--jq` is
  read only as the first argument: `--bash <dir>/bash --jq <dir>/jq` runs the whole suite under that
  bash with the box's jq, then exits 2 on the usage line, so the jq floor is never checked (2026-12-19).
  The order is fixed: `-j N`, `--plain`, `--jq`, `--only`, `--bash`. A `-j` after `--bash` ends the same way,
  a full run and then exit 2 (2026-12-22).
- In a script, never pipe into a reader that leaves early (`grep -q`, `grep -m`, `head`, `sed q`, an
  awk that exits before its `END`): under `pipefail` the writer dies of SIGPIPE and a match reads as a
  failure. Use `grep … >/dev/null`, `sed -n 1p`, `awk 'NR <= n'`. `tests/conventions_test.sh` fails
  such a pipe, except in tests and a `while read` loop left by `break`.
- **Before landing on `main` run the tests of what the change touches, not all of them** (the owner, 2026-12-27:
  with several workers at once full runs took hours and every merge made the others run again):
  `bash tests/run.sh --jq <dir>/jq --only "<words>" --bash <dir>/bash </dev/null`, on the floors, on the
  commit that lands. The words name the test files of every script and skill the diff touches, and of what
  calls the changed functions (`grep -l` over `plugins/*/tests`), and `words` whenever a script's
  message is new or reworded: `words_test.sh` reads them all (highness#771); the pull request says which ran and why
  these. After merging `main` in without a conflict, only the tests where both changes meet run again.
  The full suite runs before landing only when nearly every test rests on the change: `lib/hi-lib.sh`
  or `lib/config.sh`. Once a night the owner's machine runs it all on `main`, on both
  bashes; a failure there is repaired, or its change reverted, ahead of other work.
- A pull request lands by squash merge
  (`gh pr merge --squash`) once those tests are green: a hi-crew worker merges its own (`crew.merge:
  on_green`). A direct push to `main`, rare, lands by fast-forward. Outside PR #270 landed as a
  merge commit to keep its author's commits (f96c269, the owner's yes 2026-12-16).
- A change that removes or rewrites something removes the tests of what is gone, and its pull request
  says how many test files and lines there were and are (the owner, 2026-12-24; highness#635). A check
  that guards a rare, costly fault (lost work, a secret, a step without permission) stays.
- Every run of `tests/run.sh` on a machine shares one pool of slots, one per core less one in twenty for the
  person, at low priority (highness#634), so two at once each take longer and neither fails for it. A branch
  from before it does not share: merge `main` in. Stop a run by the process id it prints first (`run <pid>`),
  never by a name pattern: its tests end with it, and other runs go on (#633).
- A test never compares elapsed seconds: on a busy box it fails with nothing wrong. Check the order of events (the
  hung call still hangs when the command returns; two calls find each other running), and wait for what must
  come for up to a minute.
- Leave the tree alone while a full `tests/run.sh` runs (a background run included): it compares the
  working tree before and after, so a commit, an edit or `tests/sync-lib.sh` in between fails the
  run as if a test had written into the tree (four workers on 2026-12-18). Wait for it, then commit.
- One version for the whole marketplace: every `plugins/*/.claude-plugin/plugin.json` carries the same `version` (`tests/versions_test.sh`). Bump it in all of them with every change to any plugin: `main` reaches installs as soon as it moves (teams follow it unpinned), and `claude plugin update` skips a plugin whose version did not change. The cache keeps each plugin under that version (`cache/highness/<plugin>/<version>`); since every plugin carries all of `lib/`, a script always runs with its peers at its own version.
- The state dir (`~/.local/state/highness`) is shared by every copy of highness on the box: a session keeps the version it started with, and a project-scope pin stays behind a marketplace update. A change of its shape bumps `HI_STATE_FORMAT` in `lib/hi-lib.sh`; an older copy then refuses instead of misreading it.
- No `Co-Authored-By` trailer on commits. English everywhere.
