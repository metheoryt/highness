---
name: research
description: Research a question outside the codebase — how others solve a problem, what studies, tools and their docs say — with every finding sourced, and keep it in the team's research store in the repo (one file per question with dated sections, and an index) so the next asker, any agent or teammate, reuses it instead of searching again; a fresh answer is served from the store with no web call, a stale one gets only what is newer. Use when the user or an agent asks "research X", "how do others do X", "what does the literature say", «поищи, как это делают другие», «исследуй вопрос», before a design or plan that rests on outside practice, or when another skill (hi-reflect's outside view) asks for research. Args: the question.
---

# /hi-docs:research

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), artifacts in
English unless the user set otherwise, 2–4 options per question.

Research done in a session is lost when it ends, so the same question gets searched again by the
next agent and the next teammate. This skill keeps it in one store in the repo and reads the store
before the web. The store is plain files that travel with the repo's normal pull requests: that is
how teammates share it.

## 1. Find the store

```bash
bash "${CLAUDE_PLUGIN_ROOT}/lib/config.sh" get .research.dir      # unset: docs/research
bash "${CLAUDE_PLUGIN_ROOT}/lib/config.sh" get .research.max_age  # days; unset: 30
```

`~/` is the home directory; a relative path resolves against the git toplevel of the current
directory (`git rev-parse --show-toplevel`), the working tree you are in, never another checkout.
Outside a git repo with a relative path: research without a store (steps 3 and 4 without writing)
and say so in one line.

The store:

```
<dir>/README.md            the index
<dir>/questions/<slug>.md  one file per question
```

`README.md` holds a `## Sources` section, the sources the team trusts per topic (one line each:
`- <topic>: <links, feeds, sites>`), and one index line per question, wherever it sits in the file:

```
- [<slug>](questions/<slug>.md) — <the question, short>, last finding YYYY-MM-DD
```

A question file:

```
# <the question> — <why it was asked, one clause>

Asked in: <a link to where it came up; leave the line out when there is none>

## YYYY-MM-DD

<what the sources say on the question, in a sentence or two>
- [<source title>](<url>) — <what it found, with its numbers>
- ...

**What this changes for us:** <the consequence for the asker's work, or "nothing yet">
```

No store yet: create `README.md` with a `# research` heading, an empty `## Sources` and a
`## Questions` heading, the first time you write a finding.

## 2. Reuse before searching

Read the index. A question matches when its answer would answer the one asked: the same need, even
in other words. Read the matching file.

- **Fresh** (its last finding is younger than `max_age` days, and the asker did not ask to refresh):
  answer from the file. No web call.
- **Stale:** search only for what appeared after its last finding (step 3), and append the result as
  a new `## <today>` section. A search that finds nothing new still appends a section saying so
  in one line, so the date says when it was last checked.
- **No match:** a new `questions/<slug>.md` (a short kebab-case slug from the question) and a new
  index line.

## 3. Search: the team's sources first

Read the `## Sources` lines whose topic bears on the question, and look there first; then the open
web (WebSearch, WebFetch). Research is outside: never cite the asking project's own tickets, pull
requests, branches or commits as a source; they are the work, not evidence about it.

Every claim carries its source, with the number or quote it rests on. Prefer the primary source (the
paper, the release notes, the tool's docs) to a write-up of it, and say when the evidence is
indirect ("none of these studies tests X"). Say what you searched when nothing was found.

## 4. Write and answer

Write the section into the question file and set the index line's date to the newest section's.
Touch nothing else in the store. The files are left in the working tree for the asker's normal
commit and pull request; this skill commits nothing.

Answer with: the finding (the latest section and, when they still bear, the earlier ones), the
file's path, and one of `fresh` (served from the store), `refreshed` (a section appended) or `new`.
