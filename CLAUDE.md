# highness

Public Claude Code plugin marketplace: `hi` (workspaces, design rounds and `/hi:reflect`, a blind second design before building; `/hi:debug` and `/hi:tdd`, root cause before a fix and the test first), `hi-guard` (Bash guard), `hi-docs` (writing), `hi-crew` (ticket workers on Orca), `hi-threads` (a journal of work threads across sessions), `hi-review` (pull request reviews).

- Everything here is generic and public: no owner, company, host or private-path names.
  `tests/conventions_test.sh` enforces it.
- Layering: highness stays generic. A team keeps its process text, tracker config (`tracker`:
  instance URL, projects, statuses, transitions, fields) and team-only hooks in its own private
  repo or plugin, installed beside highness. Its settings reach highness only through the config
  `lib/config.sh` reads: the repo's committed `.claude/highness.json`, or a `repos.<owner>` block in
  each person's file for a repo that cannot carry one. Credentials stay in the person's own file
  (`trackers.<host>`), never in a repo. Test for new code: would another team or a personal repo
  use it unchanged? Then it belongs here; if it names a team, its tracker or its rules, it does not.
- Each plugin is self-contained (installed on its own); `lib/config.sh` in each is a copy of
  `shared/config.sh` — edit the shared one and copy it (`tests/config_copies_test.sh`).
- bash 3.2 is the floor; BSD awk/sed (macOS) must work. On Linux, check the floor with
  `bash tests/build-bash32.sh <dir>` (a static bash 3.2.57; needs docker) and
  `bash tests/run.sh --bash <dir>/bash </dev/null`.
- jq 1.7 is the floor too: macOS's `/usr/bin/jq` is 1.7.1, whose parser rejects what 1.8 takes
  (an object value with a bare `+`, `{a: .x + "s"}`, needs parentheses). Check it with
  `bash tests/get-jq17.sh <dir>` and `bash tests/run.sh --jq <dir>/jq </dev/null`.
- Run `bash tests/run.sh </dev/null` before landing on `main`. A pull request lands by squash merge
  (`gh pr merge --squash`) once that suite is green: a hi-crew worker merges its own (`crew.merge:
  on_green`). A direct push to `main`, rare, lands by fast-forward.
- One version for the whole marketplace: every `plugins/*/.claude-plugin/plugin.json` carries the same `version` (`tests/versions_test.sh`). Bump it in all of them with every change to any plugin: `main` reaches installs as soon as it moves (teams follow it unpinned), and `claude plugin update` skips a plugin whose version did not change. The cache keeps each plugin under that version (`cache/highness/<plugin>/<version>`), which is how a script finds its sibling at the same version (`shared/hi-lib.sh`).
- The state dir (`~/.local/state/highness`) is shared by every copy of highness on the box: a session keeps the version it started with, and a project-scope pin stays behind a marketplace update. A change of its shape bumps `HI_STATE_FORMAT` in `shared/hi-lib.sh`; an older copy then refuses instead of misreading it.
- No `Co-Authored-By` trailer on commits. English everywhere.
