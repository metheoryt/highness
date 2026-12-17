---
name: reflect
description: A blind second design before building. A fresh subagent designs a solution from the problem alone, without seeing the proposal; a second fresh one compares the two and returns keep, simplify or replace, and the blind design is handed on whole. Advisory, never blocking. Use on your own, unasked, before committing to a design that is costly to undo: a plan, spec, ADR or PR design; a new service, module, abstraction, rule or skill; a fix growing bigger than the bug; a workaround, flag or config option; a pick between approaches. Not for a small, obvious change. Also when the user asks: «а можно проще», «не переусложняем?», «не слишком ли сложно», «точно так надо?», «нужно ли это вообще», «как бы ты сделал с нуля», «свежим взглядом», «второе мнение», «подумай ещё раз», "is there a simpler way", "am I overcomplicating this", "is this overkill", "second opinion", "fresh eyes". Args: optional, the proposal to check.
---

# /hi:reflect

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config); the prompts
to the designer and its verdict stay in English.

Whoever has seen a proposal is anchored to it: asked to think again, they defend it. So the
second design is made by a subagent that has not seen it, and only then is the proposal shown,
to a second fresh subagent that owns neither.

## 1. Split the problem from the proposal

Write two texts from what you know (the conversation, the ticket, the plan):

- `PROBLEM`: what is needed and for whom, the constraints, and what done looks like. Name no
  mechanism from the proposal: no file it adds, no flag, no command, no data shape it picks. When
  the need can only be said as the proposal ("the user asked for exactly this flag"), say that
  plainly instead of hiding it; the designer reports it.
- `PROPOSAL`: the solution about to be built, as its author would put it.

`CWD`: a checkout where the proposal is not built yet (usually the trunk). When the only checkout
at hand already holds the proposal's code or a document describing it, leave `CWD` out.

## The designer's model

`MODEL` is the output of `bash "${CLAUDE_PLUGIN_ROOT}/lib/model.sh"`: the person's `reflect.model`, or,
when they set none, `fable` when the account's plan includes it and it has room left. Empty means the
session's model. Reflection is rare, short and decides a lot, so it is worth the strongest model
that costs no usage credits. Run it before the first call. Every `hi:designer` call below, another
attempt's too, passes `model: <MODEL>`; when `MODEL` is empty they pass no `model` and the designer
runs on the session's model. Never pass a model of your own choosing: where it costs credits, Claude
Code stops on a dialog instead of failing, and no retry can catch that.

The model must never make reflect fail. Claude Code does not fall back on its own: a subagent on a
model the account cannot use ends with an error. When an `Agent` call is refused or fails over its
model (the call itself or its completion notice names the model),
make the same call again with no `model`, and keep it off for the rest of this run.

With the verdict (step 4), say in one line which model the designer ran on: `MODEL`, or the
session's model, and why when a call fell back to it.

## 2. Design, blind

One `Agent` call, `subagent_type: "hi:designer"`, with exactly this prompt and no other
text:

```
PHASE=design
CWD=<the checkout, or leave the line out>
PROBLEM:
<the problem>
```

Nothing from the proposal goes into this call. The designer has no shell and no web, so it cannot
read the ticket or the PR on its own. A `NEED_CONTEXT` reply means the prompt broke this: rewrite
it.

## 3. Compare, fresh

A second, separate `Agent` call, `subagent_type: "hi:designer"` (a new subagent, never the
first one continued):

```
PHASE=compare
CWD=<the same checkout, or leave the line out>
PROBLEM:
<the problem, unchanged>
DESIGN:
<the design phase's reply, verbatim>
PROPOSAL:
<the proposal>
```

## 4. Hand on the verdict

The reply is three lines (`verdict`, `why`, `instead`). Show it as it came, and add the design
phase's `problem names a solution` line when it is not `no`.

It advises; it never blocks:

- `keep`: say so in one line and carry on.
- `simplify` or `replace`: put it to the person who owns the decision as a question: the verdict,
  a digest of the blind design (its mechanism and what it leaves out, in a few lines of their
  language), and whether to switch, keep the current design, or ask for another attempt (step 5).
  Ask the way you normally reach them, and keep working on the current design while they read it;
  switch only on their word.

On a switch, the design phase's reply is the design to build: hand it on verbatim to whoever
builds (yourself, or the agent you pass the work to), never only the `instead` sentence.

## 5. Another attempt

When the person rejects the blind design too and asks for another one, run steps 2 to 4 again,
as often as they ask. Only the design prompt grows: it carries every blind design of this run they
rejected, each with their reason, and the directions from
`${CLAUDE_PLUGIN_ROOT}/reference/directions.md`, pasted whole:

```
PHASE=design
CWD=<the same checkout, or leave the line out>
PROBLEM:
<the problem, unchanged>
REJECTED:
<each rejected design phase reply, verbatim, oldest first, each followed by: reason: <the reason>>
DIRECTION: <the direction the person named, or their own words; leave the line out when none>
DIRECTIONS:
<the directions file, verbatim>
RESEARCH:
<the research subagent's reply, verbatim; leave the field out when there was no research>
```

**Outside view runs research first.** When the person names the `Outside view` direction, research
the problem before the design call, and only when `/hi-docs:research` is among this session's skills
(the `hi-docs` plugin is installed). Write one question from `PROBLEM` alone: how others solve this
need, with no project name and nothing from the proposal. Then one `Agent` call,
`subagent_type: "general-purpose"`, a fresh subagent that has seen nothing of this run, with this
prompt: `Run /hi-docs:research with the Skill tool on this question, and reply with its answer
only: <the question>`. Its reply is `RESEARCH`. The store files it writes stay in this working tree,
for its normal pull request. Without `hi-docs`, say in one line that the outside view runs on the
designer's own knowledge, and go on.

Write each reason under the rule `PROBLEM` follows: what the person found wrong, never a mechanism
of the proposal (they may say "I keep my own design"; write "the person keeps the current
design"). No reason given: `reason: none given`. The proposal still never enters a design call:
everything in `REJECTED` is the designer's own earlier output. The compare call (step 3) gets the
new design and the proposal as before.
