---
name: domain-model
description: Write or refresh a repo's short domain model — one file of its terms, each with its definition and relations, the words not to use, the code that owns it, its states when it has a lifecycle, and the rules under it with the test that holds each — and, while writing it, check the code against the spec and the docs through those terms; every disagreement goes to the person as a question with options, their answers become marked decisions and the fixes become issues. Use when the user asks to write, add, update or refresh a domain model, «доменная модель», «модель предметной области», «напиши модель», «обнови модель», to check code against the spec, «сверь код со спекой», or to move a repo onto a model; `check` only says whether the repo has one. Args: optional `check`.
---

# /hi-docs:domain-model

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), artifacts in
English unless the user set otherwise, 2–4 options per question.

A model written by reading the code, the spec and the docs through their terms finds the places
where they disagree: that check is the point, and the file is what it leaves behind. Agents do not
work measurably better for having the file; they do pick up the existing code for a term instead
of writing a second one. So a run's main output is the list of disagreements, and the person's
answers to it.

The file's form is `${CLAUDE_PLUGIN_ROOT}/reference/domain-model-form.md`: Read it in full before
writing a line. This skill says how to fill it.

## 1. Find the model

```bash
bash "${CLAUDE_PLUGIN_ROOT}/lib/config.sh" get .domain.file   # unset: docs/domain.md
```

A relative path resolves against the git toplevel of the current directory
(`git rev-parse --show-toplevel`), the working tree you are in, never another checkout; `~/` is the
home directory. Then look for the pointer: the line in the repo's `CLAUDE.md` (or `AGENTS.md`,
when that is the file the repo's agents read) that names the model's path.

With `check`, answer in three lines and stop: the path and where it came from (the setting, or the
default), whether the file exists, whether the pointer names it. Change nothing.

Otherwise the run is the same whether the file exists or not: an existing model is one more source
(step 2), and its marked lines are fixed points (step 4).

## 2. Read the sources

- **The spec and the docs**: the files the repo treats as its law and its descriptions (a
  `SPEC.md`, `docs/`, the README, the agents' instructions). Note which one the repo calls the law.
- **The code**: the modules that own the system's things, their names, their states and the
  constants and lists the docs also give (kinds of events, settings, limits).
- **The tests**: their names say which rules are held.
- **The existing model**, when there is one, and the person's marks in it.

One system per file. When the repo holds several systems that share no terms, say so and ask
which one this run writes; never put two in one file and never add levels.

## 3. Terms first

List the terms from the words the spec and the code use for the system's things, before any rule.
For each: the definition with its relations, the `Not:` words, `Code:`, `States:` when it has a
lifecycle. Terminology is the part that must be complete; relations and behaviour follow from the
terms and need only what the sources say.

Two words for one thing (the spec says one, the code another), one word for two things, or a term
whose `Code:` you cannot find: each is a disagreement (step 5), not a choice you make.

## 4. Rules under their terms

Write each rule the sources state under its term, in one sentence, with what holds it:

- **The test**: find it and read enough of it to see it checks this rule. Every test the model
  names must exist: list the names and check each one against the test files before you finish.
- **`Held by: nothing`** when no test does. Say it; never point at a test that only comes near.
- **A marked line is a fixed point.** Never reword it, move it to another meaning or drop it; code
  or a spec that contradicts it is a disagreement like any other. A `not built: #N` whose code now
  follows the rule loses the marker; a rule that is still not followed keeps it.
- **An unmarked line is yours**: rewrite it from the sources each run.

## 5. Disagreements

Collect every place where two of code, spec, docs, tests and model say different things. Look
where the trial runs found them:

- a rule of the spec the code does not follow, at an edge between two terms (an action on a thing
  that replies to another thing) or in a state the spec forgot (deleted before the job finished);
- a value the spec defines that the code computes from a proxy (a count, a maximum) which misses a
  case;
- fixed text the code sends that breaks the spec's wording rules;
- a list in the docs (kinds of events, settings, formats) that is not the list in the code;
- a doc that says a thing is kept, sent or accepted where the code does not.

**Reproduce each code-against-spec one with a throwaway test where it is cheap** (written in the
scratchpad or a scratch branch, never committed); the rest by reading, and say which. A failure is
not settled by you: never fix the code, the spec or the doc in this run, and never write the rule
the way the code happens to work.

## 6. One round of questions

Put every disagreement to the person in one round, the way the session reaches them (the chat; a
worker's ask). Each question stands alone: the situation in a plain sentence, what each source
says, with its evidence, and two to four options, each with what it changes. Recommend one. An
issue or review comment of theirs that bears on it goes in as evidence: it marks nothing until
they answer.

Then, for each answer:

- **The model**: write the rule as decided, marked with the person's login on the repo's git host
  and today's date. The login: `bash "${CLAUDE_PLUGIN_ROOT}/lib/forge.sh" status` prints it as
  `user`, when the person answering is the account the session runs as; otherwise ask them.
- **A fix the code or a doc needs**: an issue in the repo's tracker (the one the team's config
  names; else the forge's issues), one per fix, saying what the rule is, what the code does and how
  it was reproduced. The rule gets `not built: #N`. File only what the person's answer asks to fix.
- **No answer yet**: the question stays out of the file (the form says why). The next run finds it
  again.

## 7. The pointer and the hand-over

- The pointer: one line in the repo's `CLAUDE.md` (or `AGENTS.md`), added when missing:

  ```
  `<path>` is the domain model: the terms, their states and the rules with the test that holds each. Read it before a change.
  ```
- The model and the pointer are left in the working tree for the repo's normal commit and pull
  request; this skill commits nothing.
- Report: the path, the number of terms and rules, how many are held by a test, the disagreements
  with the person's answers and the issues filed, and the questions still open.
