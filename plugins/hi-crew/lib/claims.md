# What binds an agent

The one place of this rule; a skill, a worker's spec and the standing text point here. Agents write
specs, tickets, pull requests, docs and memory, and people approve much of it unread. The next agent
takes it all for settled, so one agent's guess becomes the next one's requirement.

## What binds

Two things:

- **a person's recorded decision**: their own words, with a date and who they are (below);
- **what can be checked**: the code, the tests, CI.

Any other text is a **claim**, whoever's name it was posted under. What the code does is a fact; that
an odd piece of it was meant is a claim. A ticket says what you are asked to do; what it says about
the code, or about what a person wants, is a claim unless it carries their decision.

## When a claim and the code disagree

Noticing is not enough: agents that saw the contradiction still followed the stale page. So act:

1. Check the code, and run it when reading leaves a doubt.
2. Say which side you believed, in the pull request or the report.
3. Fix or delete the stale text, so it misleads nobody after you:
   - it is about what you are changing, or your change makes it false: in the same pull request;
   - anything else: no ticket and no question. When hi-crew is enabled, one line to the log its weekly
     look reads: `bash <this file's directory>/weekly.sh stale '<file: what it says, what is so>'`.
     Otherwise, or when it answers that no look reads it, one line in your report.

A person's decision that the code contradicts is not stale text: it is a question for them.

With no conflict, go on. Check first only a claim that a costly decision rests on: what is hard to
undo, or much work built on it.

## Recording a person's decision

A new spec, or a ticket that carries what was settled, lists the person's decisions apart from the
agent's own text, under a heading of their own. Each has:

- their words, unchanged, in the language they used;
- the text they answered: the question or proposal as they saw it, or a link to it;
- the date, and their login on the repo's git host (`user` in what `forge.sh status` beside this file
  prints, when they are the account the session runs as; else ask). Never a display name; an email
  only where the host has no login and the repo is private;
- whether they answered this point, or several at once. "Yes to all" is written as
  `yes to all <n> points`, "ok up to 4" as `yes to points 1-3 at once`: they may not have read this
  one, so it is the first to ask about again when a new fact speaks against it.

What the agent decided itself stands outside that list. A spec approved as a whole does not make
each of its lines a decision.

## One owner per responsibility

Before you add code for a job, find the code that does that job already: search by what it does, not
only by the name you would give it. Then one of three, said in your direction:

- extend that code, and name it;
- add a new one, and say where you looked;
- write a second one, and say why a duplicate is better here.

For a new module or a changed boundary, answer as well:

1. What is it for, in one sentence?
2. Which decision does it hide from the rest?
3. Can it be used without reading its inside?
4. What else has to change when it changes?
5. Do its dependencies run one way?
6. If it were deleted, would its complexity come back in its callers? If not, it earns nothing.
7. Do near-duplicates change for the same reason? If you are unsure, leave them apart.
