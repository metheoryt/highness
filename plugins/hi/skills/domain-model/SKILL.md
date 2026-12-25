---
name: domain-model
description: Write or refresh a repo's short domain model — one file of its terms, each with its definition and relations, the words not to use, the code that owns it, its states when it has a lifecycle, the facts measured about it, and the rules under it with the test that holds each — and, while writing it, check the code against the spec and the docs through those terms; every disagreement goes to the person as a question with options, their answers become marked decisions and the fixes become issues. `clarify` runs a recurring dialogue with the model's owner on an existing model (why, why so, why not otherwise, and where it leads), recording their decisions topic by topic. Use when the user asks to write, add, update or refresh a domain model, «доменная модель», «модель предметной области», «напиши модель», «обнови модель», to check code against the spec, «сверь код со спекой», to move a repo onto a model, or to clarify or talk through a model with its owner, «проясним модель», «сессия прояснения», or when the pulse offers a clarification session; `check` only says whether the repo has one. Args: optional `check` or `clarify`.
---

# /hi:domain-model

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), artifacts in
English unless the user set otherwise, 2–4 options per question.

A model written by reading the code, the spec and the docs through their terms finds the places
where they disagree: that check is the point, and the file is what it leaves behind. Agents do not
work measurably better for having the file; they do pick up the existing code for a term instead
of writing a second one. So a run's main output is the list of disagreements, and the person's
answers to it. A check finds where code and spec disagree, not where both miss what the person
means: that is what `clarify` (below) is for.

## 1. Find the model and its form

```bash
bash "${CLAUDE_PLUGIN_ROOT}/lib/domain.sh" file   # <path> TAB setting | pointer | default
bash "${CLAUDE_PLUGIN_ROOT}/lib/domain.sh" form   # the form the model follows
```

`file` takes `domain.file` from the config, else the path named by the pointer line in the repo's
`CLAUDE.md` (or `AGENTS.md`, when that is the file the repo's agents read), else the default
(unset: docs/domain.md). A relative path resolves against the git toplevel of the current directory,
the working tree you are in, never another checkout; `~/` is the home directory.

`form` is the repo's own form document when `domain.form` names one, else the default form this
plugin carries (`lib/domain-model-form.md`): Read it in full before writing a line. This skill says
how to fill it. The repo's own form wins wherever it speaks: the file's layout, its language, how a
person's decision is marked (a login and a date, or a source field with a name and a date), and
where open questions live (the default form has no place for them; another form may require one).
Where the repo's own form and its checks already hold that the model's terms name the code (its CI
checks term-to-class names, its tests link to requirements), the model step adds only the meaning
check: whether the code does what each term and rule say.

With `check`, answer in three lines and stop: the path and where it came from (the setting, the
pointer, or the default), whether the file exists, whether the pointer names it. Change nothing.

With `clarify`, go to Clarify below.

Otherwise the run is the same whether the file exists or not: an existing model is one more source
(step 2), and its marked lines are fixed points (step 4).

## 2. Read the sources

- **The spec and the docs**: the files the repo treats as its law and its descriptions (a
  `SPEC.md`, `docs/`, the README, the agents' instructions). Note which one the repo calls the law.
- **The code**: the modules that own the system's things, their names, their states and the
  constants and lists the docs also give (kinds of events, settings, limits).
- **The tests**: their names say which rules are held.
- **The facts**: the figures and pitfalls the code and the docs give, not only what people
  remember — rate limits and timeouts in the clients, sizes and durations in constants and logs,
  what the documentation of an outside service the code calls says it allows.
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
- **A section being replaced** (`Being replaced by *<Term>*`) keeps its marked rules while the code
  still does what they say; once the code follows the new term, drop the old section and its line.
- **The `Qualities:` lines are the person's**: keep them as marked; never write or reorder one.
- **A fact is measured, not decided**: write each one the sources give under its term, with its
  date and source. Measure it again where that is cheap (a constant read, a documented limit) and
  update the date; otherwise keep it as it was. Never mark it and never drop one you cannot
  re-measure.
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

- **The model**: write the rule as decided, marked as the form marks a decision; in the default
  form, the person's login on the repo's git host and today's date. The login:
  `bash "${CLAUDE_PLUGIN_ROOT}/lib/forge.sh" status` prints it as `user`, when the person answering
  is the account the session runs as; otherwise ask them.
- **A fix the code or a doc needs**: an issue in the repo's tracker (the one the team's config
  names; else the forge's issues), filed with
  `bash "${CLAUDE_PLUGIN_ROOT}/lib/tracker.sh" create <title>`, the body on stdin, one per fix, saying what the rule is, what the code does and how
  it was reproduced. The rule gets `not built: #N`. File only what the person's answer asks to fix.
- **No answer yet**: the question stays out of the file (the form says why), unless the repo's own
  form gives open questions a place: then it goes there, in that form's shape. The next run finds
  it again.

## 7. The pointer and the hand-over

- The pointer: one line in the repo's `CLAUDE.md` (or `AGENTS.md`), added when missing:

  ```
  `<path>` is the domain model: the terms, their states and the rules with the test that holds each. Read it before a change.
  ```
- The model and the pointer are left in the working tree for the repo's normal commit and pull
  request; this skill commits nothing.
- Report: the path, the number of terms and rules, how many are held by a test, the facts and how
  many were measured again, the disagreements with the person's answers and the issues filed, and
  the questions still open.

## Clarify

A model checked only for consistency can have code and spec agree with each other while both miss
what the person means, or where they see the project going. `clarify` is a dialogue with the
model's owner on a model that exists, run again and again as a course check: the builder's ideas
move while building, and ideas filed one by one may fit one concept nobody has named yet. The
pulse offers it (`lib/domain.sh due`) when, since the newest person's mark in the model, five
merged changes touched the model or five new ideas came (open idea tickets, plus items of the ideas
list, `domain.ideas`, default `ROADMAP.md`, in a repo that keeps one); the newest mark's date is the last session, so nothing else is stored. No model yet:
write one first (steps 1–7).

1. **Read** the model and its form (step 1), the recent merged pull requests and the open tickets
   and ideas (idea tickets, and the ideas list where there is one), and what changed in the model since the newest mark.
2. **Open with your reading**: the system's definition (the model's first lines) as you
   understand it, and the direction the recent tickets take. Where the two pull apart (the
   definition says a migration tool, the tickets build the library's source of truth), say it
   first: that is usually the biggest shift.
3. **Then go topic by topic, from what rests least on the person's word**: unmarked rules, rules
   held by nothing, terms where code and docs drift, ideas that may fit one concept. One topic at a
   time, a dialogue, not a form: ask open questions as well as offering options, take a long answer
   as room to understand rather than a yes to tick, and use your own reading of a term or a rule as
   a way into the talk. When two rules they gave can conflict, ask with a concrete case.
4. **Look ahead**: apply what they said to where the project goes — "if it is built this way, then
   over time this follows; is that what you want, or did you mean something else?" When they
   answer with a redesign of their own, push it one step further and name its cost.
5. **Record after each topic, not at the end**, so the decisions stay whole and the next topic
   builds on them:
   - **The model**: each decision as a marked rule, marked as the form marks a decision. A
     redesign that replaces a term gets the new term's section and the `Being replaced by` line
     on the old one (the form says how). A ranking the person gives goes in as their `Qualities:`
     line.
   - **One build issue per topic**, in the repo's tracker as step 6 says: the decisions verbatim,
     the model's new rules, and what the code does today; labelled `needs-decision` when the repo
     has that label, since it waits for the person to split it into tickets. The model's rules
     from that topic get `not built: #N`.
   - The working tree keeps each topic's changes for the repo's normal pull request; this mode
     also commits nothing.
6. **End** when the person stops or the topics run out. Report: the topics, the decisions marked,
   the issues filed, and what stays open for the next session.
