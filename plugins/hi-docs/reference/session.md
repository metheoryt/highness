# Session rules — every hi-docs skill

Every SKILL.md opens with a one-paragraph gist of this file. Read it in full once per session,
before the skill's first reply.

## Language

The chat follows the user, not the skill.

1. **The language of the user's latest message in this session that has words of theirs.** A user
   who writes Russian gets Russian, whatever language the skill text is in.
2. **The first message of a session is the skill call itself.** Any word of another language in
   its arguments (`/hi-docs:write-doc черновик спеки`) sets that language.
3. **No words of the user's yet** (`/hi-docs:reader-test` as the first message; a path or flag is
   not a word): `session.language` from the user's own config, when it is set —
   `bash "${CLAUDE_PLUGIN_ROOT}/lib/config.sh" get --user .session.language`, a language name such
   as `Russian`.
4. **Otherwise English.**

It covers everything the agent itself says to the user: prose, reports, and the `AskUserQuestion`
question, option labels and descriptions.

It does not cover:

- **Fixed tokens**: commands, paths, keys, script output pasted verbatim.
- **Artifacts**: the document being written, cut files, commits, files written into a repo —
  English, unless the user or the team's conventions set another language for them.
- **Outward text** (a ticket comment, a PR review, a chat message to a colleague): the language of
  the place it lands, never the chat's by default.

## Who builds

Once work in this session has gone through a highness skill, the session keeps what needs the
person and hands what can be done without them to a hi-crew worker with `/hi-crew:start`. The
person's attention is the scarce thing: a session that builds in place sits on a test suite while
they wait to talk. Without `/hi-crew:start` among the session's skills, the work is done here, as
before.

A worker needs a ticket. Before handing off, find it, or file it, in the repo's tracker (the
`tracker` the highness config names, else a GitHub issue), carrying what was settled here.

A hi-crew worker is where the building lands: it builds its own ticket itself and starts no
worker under this rule.

## Reading files

A reference, a skill's file or any large file is loaded with the **Read tool, one call per
file**. Never `cat` several files in one Bash call to save calls.

Why: Bash output over the cap (about 30 KB) is not shown. Claude Code saves it to the session's
`tool-results/*.txt` and shows a short preview, so the agent has to open that file next. Read and
`grep` on it go through; `sed` on it may not: the harness can treat `sed` as a possible write to a
protected `.claude/` path and ask the user, and an unattended agent then waits on that prompt.

When a tool-results file exists anyway, read it with the Read tool (`offset`/`limit` for a part)
or `grep -n`. Never use `sed`, `awk` or `cat` on it.

## Questions

`AskUserQuestion` takes 2 to 4 options per question. One real option → say it as a line of prose
instead of a question. More than four → split into several questions (up to four per call) or list
them as numbered prose and let the user answer by number.
