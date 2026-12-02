---
name: reflect
description: A blind second design before building. A fresh subagent designs a solution from the problem alone, without seeing the proposal; a second fresh one then compares that design with the proposal and returns keep, simplify or replace with one sentence why. Advisory, never blocking. Use before building a design that is on the table (the user's or your own), when a direction, plan or PR design is about to be committed to, or when the user asks "is there a simpler way", "can this be simpler", «а можно проще», «подумай ещё раз над решением». Args: optional, the proposal to check.
---

# /hi-reflect:reflect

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

Reflection is rare, short and decides a lot, so the designer runs on the strongest model the
account has without extra cost: `MODEL` is the output of `bash "${CLAUDE_PLUGIN_ROOT}/lib/model.sh"`
(the person's `reflect.model`, else `fable` on a plan that includes it). Both `Agent` calls below
pass `model: <MODEL>`; when `MODEL` is empty they pass no `model` and the designer runs on the
session's model. Never pass a model of your own choosing: on a plan where it costs credits, Claude
Code stops on a dialog instead of failing.

The model must never make reflect fail. Claude Code does not fall back on its own: a subagent on a
model the account cannot use ends with an error, and on a plan where the model costs credits it
stops on a dialog that no retry can catch (which is why `lib/model.sh` picks `fable` only on a plan
that includes it). When an `Agent` call is refused or fails over its
model (the call itself or its completion notice names the model), make the same call again with no `model`, keep it off for the rest of this run, and say in
one line that the designer ran on the session's model.

## 2. Design, blind

One `Agent` call, `subagent_type: "hi-reflect:designer"`, with exactly this prompt and no other
text:

```
PHASE=design
CWD=<the checkout, or leave the line out>
PROBLEM:
<the problem>
```

Nothing from the proposal goes into this call. The designer has no shell, so it cannot read the
ticket or the PR on its own. A `NEED_CONTEXT` reply means the prompt broke this: rewrite it.

## 3. Compare, fresh

A second, separate `Agent` call, `subagent_type: "hi-reflect:designer"` (a new subagent, never the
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
  and whether to switch. Ask the way you normally reach them, and keep working on the current
  design while they read it; switch only on their word.
