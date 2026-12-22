---
name: reflect
description: Find the need behind an idea, look for what already meets it, then a blind second design. The agent settles what is really being solved (with a person, two or three guesses to pick from), a fresh subagent that never hears the idea searches the repo, docs, tracker, pull requests and skills, another designs from the need alone, and a last one returns keep, simplify or replace; building nothing is a valid answer. Advisory, never blocking. Use on your own, unasked, before committing to a design that is costly to undo: a plan, spec, ADR or PR design; a new service, module, abstraction, rule or skill; a fix growing bigger than the bug; a workaround, flag or config option; a pick between approaches. Also when a person brings a raw idea, with no ticket: «есть идея», «а что если сделать», «у нас такое уже есть?», "I have an idea", "do we already have this". Not for a small, obvious change. Also when the user asks: «а можно проще», «не переусложняем?», «не слишком ли сложно», «точно так надо?», «нужно ли это вообще», «как бы ты сделал с нуля», «свежим взглядом», «второе мнение», «подумай ещё раз», "is there a simpler way", "am I overcomplicating this", "is this overkill", "second opinion", "fresh eyes". Args: optional, the idea or proposal, in any words.
---

# /hi:reflect

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config); the prompts
to the subagents and the verdict stay in English.

Whoever has seen a proposal is anchored to it: asked to think again, they defend it. So the
second design is made by a subagent that has not seen it, and only then is the proposal shown,
to a second fresh subagent that owns neither.

A problem written by someone who has a solution in mind is often that solution in disguise. So the
need is settled first, on its own.

## 1. Find the need

Read `${CLAUDE_PLUGIN_ROOT}/lib/need.md` and go through its questions yourself, from the
conversation, the ticket and the request behind it, and the code. They are your work, not an
interview.

- **The person whose idea or request it is is in this chat:** show two or three guesses at what they
  are really solving, one sentence each, none naming the idea, your pick first. They pick one or
  correct it; wait for that. Leave the guesses out when they already settled the need in this chat,
  in their own words or by an earlier pick: say it back in one line and go on.
- **Nobody to ask, or the idea is someone else's** (a ticket worker, a headless run, a brief of
  another person's pull request): settle it from the ticket and the request behind it, and say in
  one line what you settled. Ask, the way you normally reach a person, only when the need stays
  unclear and the answer would change what is built.

Then write these texts:

- `NEED`: the answers to questions 1 to 3: who needs what result, why, and what happens without it.
  Test each phrase: would it still be there if the idea had never come up? A phrase that is true
  only if the idea is right ("gets reminded before each deadline", for an idea about reminders; the
  need is that no deadline is missed) is the idea in other words. Take it out, and write it in `PROPOSAL` as `assumes: …`,
  a decision someone already made included.
- `PROBLEM`: `NEED`, the constraints, and what done looks like. Neither text names a mechanism from
  the proposal: no file it adds, no flag, no command, no data shape it picks. When the need can
  only be said as the proposal ("the user asked for exactly this flag"), say that plainly instead of
  hiding it; the designer reports it.
- `PROPOSAL`: the idea, or the solution about to be built, as its author would put it, with your
  answer to question 5. Add nothing the author did not say (where a part lives, a format, a
  default): write what they left open as `open: …`, or the verdict judges your addition. Questions 4 and 5 speak of solutions, so their answers go nowhere else. No
  idea yet, only a need: there is no `PROPOSAL`, and step 4 is skipped.
- `SKIP`: what carries the idea, as bare names with no word on what is in them: the ticket's key, its
  pull requests, its branch, a plan or spec file. Leave it out when there is nothing.

`CWD`: a checkout where the proposal is not built yet (usually the trunk). When the only checkout
at hand already holds the proposal's code or a document describing it, leave `CWD` out of the
designer's calls; the finder gets it with `REF`, the trunk's ref.

## The subagents' model

`MODEL` is the output of `bash "${CLAUDE_PLUGIN_ROOT}/lib/model.sh"`: the person's `reflect.model`, or,
when they set none, `opus`, whose designs did best when the models were compared. Empty means the
session's model. Run it before the first call. Every `hi:finder` and `hi:designer`
call below, another attempt's too, passes `model: <MODEL>`; when `MODEL` is empty they pass no `model`
and run on the session's model. Never pass a model of your own choosing: where it costs credits (Fable
on some plans), Claude Code stops on a dialog instead of failing, and no retry can catch that.

The model must never make reflect fail. Claude Code does not fall back on its own: a subagent on a
model the account cannot use ends with an error. When an `Agent` call is refused or fails over its
model (the call itself or its completion notice names the model),
make the same call again with no `model`, and keep it off for the rest of this run.

With the verdict (step 5), say in one line which model the designer ran on: `MODEL`, or the
session's model, and why when a call fell back to it.

## 2. Look for what already meets it

Always, whatever you think exists. One `Agent` call, `subagent_type: "hi:finder"`, with exactly this
prompt and no other text:

```
NEED:
<the need>
CWD=<the checkout>
REF=<the trunk's ref, only when the checkout already holds the idea; else leave the line out>
PLUGIN=${CLAUDE_PLUGIN_ROOT}
SKIP:
<one name per line; leave the field out when there is none>
```

Nothing of the idea goes into this call. The finder can read the tracker, so `SKIP` is how it stays
clear of the ticket at hand. Its reply is `FOUND`. Before you pass it on, take out any line that is
the idea itself (a `SKIP` item, or a copy of it you had not listed), and say in one line what you
took out. Keep `searched` and `not searched`. When the search fails, say so in one line, leave
`FOUND` out below and go on.

## 3. Design, blind

One `Agent` call, `subagent_type: "hi:designer"`, with exactly this prompt and no other
text:

```
PHASE=design
CWD=<the checkout, or leave the line out>
PROBLEM:
<the problem>
FOUND:
<the finder's reply>
```

Nothing from the proposal goes into this call. The designer has no shell and no web, so it cannot
read the ticket or the PR on its own. A `NEED_CONTEXT` reply means the prompt broke this: rewrite
it.

## 4. Compare, fresh

A second, separate `Agent` call, `subagent_type: "hi:designer"` (a new subagent, never the
first one continued):

```
PHASE=compare
CWD=<the same checkout, or leave the line out>
PROBLEM:
<the problem, unchanged>
FOUND:
<the finder's reply, unchanged>
DESIGN:
<the design phase's reply, verbatim>
PROPOSAL:
<the proposal>
```

## 5. Hand on

Tell the person, or put in your report, in this order and in a few lines each:

- the **need**, as settled;
- **what exists**: the findings, each with where it is, how to use it and whom to ask; when nothing
  was found, the places searched; and what could not be searched;
- the **idea**, and the verdict: the reply's three lines (`verdict`, `why`, `instead`) as they came, with
  the design phase's `problem names a solution` line when it is not `no`. With no proposal, the design;
- your **recommendation**, one line. Building nothing and using what exists is as good as any.

A caller that asks for the verdict alone gets the last two and a line on what exists. No ticket is
filed and no code written for a raw idea unless the person asks.

It advises; it never blocks:

- `keep`: say so in one line and carry on.
- `simplify` or `replace`: put it to the person who owns the decision as a question: the verdict,
  a digest of the blind design (its mechanism and what it leaves out, in a few lines of their
  language), and whether to switch, keep the current design, or ask for another attempt (step 6).
  Ask the way you normally reach them, and keep working on the current design while they read it;
  switch only on their word.

On a switch, the design phase's reply is the design to build: hand it on verbatim to whoever
builds (yourself, or the agent you pass the work to), never only the `instead` sentence.

## 6. Another attempt

When the person rejects the blind design too and asks for another one, run steps 3 to 5 again,
as often as they ask. Only the design prompt grows: it carries every blind design of this run they
rejected, each with their reason, and the directions from
`${CLAUDE_PLUGIN_ROOT}/reference/directions.md`, pasted whole:

```
PHASE=design
CWD=<the same checkout, or leave the line out>
PROBLEM:
<the problem, unchanged>
FOUND:
<the finder's reply, unchanged>
REJECTED:
<each rejected design phase reply, verbatim, oldest first, each followed by: reason: <the reason>>
DIRECTION: <the direction the person named, or their own words; leave the line out when none>
DIRECTIONS:
<the directions file, verbatim>
RESEARCH:
<the research subagent's reply, verbatim; leave the field out when there was no research>
```

**Outside view runs research first.** When the person names the `Outside view` direction, research
the problem before the design call with `/hi:research`, of this same plugin. Write one question from `PROBLEM` alone: how others solve this
need, with no project name and nothing from the proposal. Then one `Agent` call,
`subagent_type: "general-purpose"`, a fresh subagent that has seen nothing of this run, with this
prompt: `Run /hi:research with the Skill tool on this question, and reply with its answer
only: <the question>`. Its reply is `RESEARCH`. The store files it writes stay in this working tree,
for its normal pull request. When the research fails, say in one line that the outside view runs on
the designer's own knowledge, and go on.

Write each reason under the rule `PROBLEM` follows: what the person found wrong, never a mechanism
of the proposal (they may say "I keep my own design"; write "the person keeps the current
design"). No reason given: `reason: none given`. The proposal still never enters a design call:
everything in `REJECTED` is the designer's own earlier output. The compare call (step 4) gets the
new design and the proposal as before.
