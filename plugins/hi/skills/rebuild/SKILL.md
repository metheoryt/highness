---
name: rebuild
description: Propose how to rebuild a system, or one part of it, from simple parts. A fresh designer designs the architecture blind, from the repo's domain model with its references to code and tests stripped, the measured facts and the owner's ranking of qualities. A fresh agent that reads the code then compares the two, marking what it verified apart from what it inferred. The result is a table of keep, replace, remove and missing, and ordered steps after each of which the system still works. The owner's decisions become tickets or the repo's own decision records. It goes a level deeper only where a difference was found or the facts show pain. Long and token-hungry (about 120k to 200k tokens a level): run it only when the person asks. Use when the user asks to rebuild or re-architect a system from simple parts, «пересобери систему из простых частей», «как бы ты построил это с нуля», «перепроектируй», "rebuild this from simple parts", "how would you build this from scratch". Args: optional, the level or the part (a term of the model).
---

# /hi:rebuild

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config); the prompts
to the subagents, the model's lines and the tickets stay in English.

The path to a system that stays simple has three steps: the **model** says what is there
(`/hi:domain-model`), **clarification** checks it with its owner (`/hi:domain-model
clarify`), and **rebuild** asks how it would be built from the model alone. Rebuild does not
check the model against the code. A designer who has not seen the code designs the architecture
blind, as `/hi:reflect` does for a proposal, and only then is the design compared with the code
there is. The blind design is worth most as a question ("why is it so?"), not as a target: the
comparison often rejects one of its ideas and corrects another, and the gap it finds on the way is
the point. Where the owner has just decided the part's rules (a clarification session), the blind
design mostly re-derives them; its worth is then in what the comparison finds naive.

## 1. The level and the part

The whole system is the top level: how it splits into moving parts. A part is one term of the
model (or a few that move together) designed on its own, with the boundaries the level above gave
taken as given. Take the level from the argument; with none, start at the top. Say which in one
line.

## 2. The model and its form

```bash
bash "${CLAUDE_PLUGIN_ROOT}/lib/domain.sh" file   # <path> TAB setting | pointer | default
bash "${CLAUDE_PLUGIN_ROOT}/lib/domain.sh" form   # the form the model follows
```

Read the form, then the model. No model: say so, offer `/hi:domain-model` when it is among
this session's skills, and stop. A model due a clarification session
(`bash "${CLAUDE_PLUGIN_ROOT}/lib/domain.sh" due` prints `yes` for this repo) may no longer say
what the owner means: say so in one line and offer `clarify` first; go on if they say go on.

## 3. The facts

Facts are the conditions besides the model: measured figures and the pitfalls met while building
(a scan takes 10 s, an outside service allows one request a second, a file is writable only while
its service is stopped). Nobody chooses them, so they are neither decisions nor rules.

- Take the model's `Fact:` lines for the level or the part.
- Then gather from the code and its docs, not only from the model and memory: the clients of
  outside services and their rate limits and timeouts, the constants and the limits the docs give,
  the documentation of the services the code calls. The trial's list missed a second rate-limited
  client because it was taken from memory.
- Check each fact against its source before it goes in: the version that runs, the service's
  current docs. A remembered fact can be stale: the second trial's list said the player's track
  id follows the file's path, and the running version derives it from the tags.
- Show the list to the owner and let them add or correct. A new fact goes into the model as a
  `Fact:` line under its term (the form says how), in the working tree.

Each fact goes to the designer as a condition, never as a mechanism: write the figure or the
pitfall, and leave out its source wherever the source names the code (a module, a constant, a
script).

## 4. The ranking

The owner's ranking of qualities (reuse, reliability, speed, ease of use, integration with other
systems; their words) is the model's `Qualities:` line, for the whole system, and a part's own
line where its ranking differs. None for this level: ask the owner for one, and write their answer
into the model as their marked `Qualities:` line.

## 5. Strip the model

Write the model of this level to a file in the scratchpad without what names the code's
structure: the `Code:` lines and fields, the test names (`<file>::<name>`), and, in a repo's own
form, whatever else names a module, a class or a test (its links to code, its test ids). Keep the
terms, their definitions and relations, the `Not:` words, the states, the rules and their marks,
`Held by: nothing`, `not built: #N` and the facts. Then read the file once more for a name from the
code left in a definition or a rule, and reword it in the model's own terms.

## 6. Design, blind

`MODEL` is the output of `bash "${CLAUDE_PLUGIN_ROOT}/lib/model.sh"`, as `/hi:reflect` uses it:
pass `model: <MODEL>` when it is not empty, none when it is; when the call fails over its model, make
it again with no `model`.

One `Agent` call, `subagent_type: "hi:designer"`, with exactly this prompt and no other text.
There is no `CWD` line: a designer that reads the repo sees the code's structure, and the design is
no longer blind.

```
PHASE=design
PROBLEM:
Design the architecture of <the system | the part <Term> of the system> from its domain model
alone: the moving parts it splits into, what each owns, the edges between them, and where its data
lives and which of it is the source of truth. <For a part: the boundaries the level above set, as
given.> The facts below are measured and hold; the ranking says which quality wins when two pull
apart. Done: a design whose every part has one responsibility and can be understood on its own.
Design from this text alone: read no file of the repo, since its code is what the design is
compared with afterwards.

The domain model:
<the stripped model, verbatim>

The facts:
<the facts, one a line>

The ranking of qualities:
<the ranking for this level>
```

The model, the facts and the ranking are part of the problem, inside `PROBLEM`: the designer
takes no other field in its design phase.

## 7. Compare with the code

A second, separate `Agent` call, `subagent_type: "general-purpose"`: a fresh agent that has seen
nothing of this run and reads the code. Its prompt, in English:

```
You compare a blind architecture design with the code of the repo at <the toplevel>. Read only:
no edits, no commits, no other agents. <The level or the part.>
The design was made from the domain model alone, without the code. It is a fresh view, not a
target: the code wins wherever it is better, and say why.
Return:
1. A table, one row per part of the design and per part of the code that has no match in it:
   the part | keep, replace, remove or missing | why | verified (the file and line you read) or
   inferred (what you did not read, and why you believe it).
2. The top differences, each as a question for the owner: why is it so in the code?
3. Where the design is naive: what the code knows that it missed (a fact, a constraint, data
   that cannot be dropped and rebuilt).
4. Ordered steps from the code to what is kept of the design, after each of which the system
   works, and the tests that hold its behaviour meanwhile.
DESIGN:
<the design phase's reply, verbatim>
MODEL:
<the full model of this level, Code: lines included; or its path and the sections to read, since
this agent reads the repo>
FACTS:
<the facts>
RANKING:
<the ranking>
```

## 8. The owner decides

Show the owner, in their language: a digest of the blind design, the table, the differences as
questions, and the steps. Ask the way you normally reach them, two to four options a question,
with a recommendation. An answer may redesign rather than pick (the second trial: two rules became one action that only
runs at different times): take it, push it one step further, and say what it changes in the steps
before you write anything. Then, for each answer:

- **A change to the model's rules**: write it as their marked rule, as `/hi:domain-model
  clarify` does: a term the change replaces gets the form's `Being replaced by` line.
- **A step they take**: one ticket per step, in the repo's tracker (the one the team's config
  names; else the forge's issues), filed with
  `bash "${CLAUDE_PLUGIN_ROOT}/lib/tracker.sh" create <title>`, the body on stdin: what changes, why (the difference and their answer) and what
  holds behaviour meanwhile. Where the team keeps its decisions as records of its own
  (`bash "${CLAUDE_PLUGIN_ROOT}/lib/config.sh" path .docs.conventions` prints the path of a file that says so;
  read it), the decision goes into such a record too, in that file's shape. A step that already
  has a ticket gets a comment on it, not a second ticket; the ticket the part belongs to gets the
  ordered list of steps.
- File only what they said yes to. The model and any record stay in the working tree for the
  repo's normal pull request; this skill commits nothing.

## 9. A level deeper

Go down only into a part where the comparison found a difference, or where the facts show pain (a
step too slow, a limit hit). For each such part, run steps 1–8 again, with the boundaries this
level set taken as given. Where the blind design matches the code, stop there.

Not in this version: one reviewer per quality reading the design and the code through that
quality alone; the next version adds it once a trial shows the need.

## Report

The level and the parts run, the facts (and which are new in the model), the ranking, the table,
the owner's decisions and the tickets or records filed, the parts left for a deeper level, and
what in the steps did not fit.
