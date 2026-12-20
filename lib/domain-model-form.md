# The domain model's form

The shape of the file `/hi-docs:domain-model` writes, and the one `/hi:rebuild` reads. Kept apart
from the skills, in the `lib/` every plugin carries, so any skill can read the form alone. One file
per system; everything in it hangs under a term.

This is the default form. A repo may name its own form document instead (`domain.form`, a path in
the repo; `lib/domain.sh form` prints the one that applies): the skills then take from it the
file's layout, its language, how a person's decision is marked and where open questions live, and
take this form only for what the repo's own leaves unsaid.

## The file

```markdown
# Domain model

<one or two lines: what the system is for, for whom>

How to read it: each rule ends with the test that holds it, or `held by: nothing`. A login and a
date mark what a person decided; `not built: #N` means the code does not do it yet. **An unmarked
line was inferred by an agent: check it before you rely on it.** <which document is the law, when
the repo has a spec>

Qualities: <reuse> > <reliability> > <speed>. (octocat, 2026-01-05)

## <Term>
<What it is, in one or two sentences, with its relations to other terms in their own words.>
Not: "<a word not to use for it>", "<another>". Code: `<module>`, `<Class.method>`. <REQ-* or §, optional>

States: <a> → <b> | <c>. <Only when the thing has a lifecycle.>

Fact: <a measured figure or a pitfall> (measured 2026-01-05, <where: a benchmark, a doc, a log>)

- <A rule, one sentence.> `<test file>::<test name>`
- <A rule the person decided.> (octocat, 2026-01-05) Held by: nothing.
- <A rule the code breaks today.> (octocat, 2026-01-05) Held by: nothing; not built: #12.

## <An older term>
Being replaced by *<Term>* (octocat, 2026-01-05); not built: #14. The rules below hold the code until then.
<its definition and rules, as before>
```

## Terms

- **A term is a word the system's people and code use for one thing.** Take them from the spec's
  and the code's own words; where the two use different words for one thing, that is a question
  for the person, and the loser goes on the `Not:` line.
- **Terms run from the general to the particular**: the one everything belongs to first (a user,
  an account), the things it owns next, the things those produce last. A reader meets a term
  before any later term leans on it.
- **The definition carries the relations**: "One message in the log", "has one log". No separate
  relations section, no diagram.
- **A sub-term is defined in bold inside its parent** (the log's **events** and **entries**) when
  it has no rules of its own; it gets its own heading once it has.
- **`Code:`** names what owns the term: a module, a class, a function. Every name there exists at
  the commit the model was written against.
- **`States:`** only for a thing with a lifecycle: its states and the moves between them, on one or
  two lines. Independent pairs of states are listed apart.

## Rules

- **One sentence per rule, under the term it constrains.** A rule that spans two terms goes under
  the one a change would start from.
- **Each rule ends with what holds it**: the test (`path::name`, several separated by commas), or
  `Held by: nothing`. A test that holds only part of it says so: `(in part: <what not>)`. A test
  that does not run the real thing says how it differs, in one word the opening explains (a test
  on a live service, a test that only reads a prompt's wording).
- **`not built: #N`** after a rule the code does not follow yet, with the ticket that fixes it.
  It is the one pointer to a ticket the model keeps, so a reader never takes the rule for what the
  code does; a refresh checks the code again and drops it once the code follows the rule.
- **A rule says how the system behaves, not a story**: no "was", no "since the fix in", no commit
  hashes.
- **A term a newer decision replaces** keeps its section, with one line under its heading:
  `Being replaced by *<Term>* (<login>, <date>); not built: #N.` The new term has its own section
  with the decided rules. The old section's marked rules stay, since they still say what the code
  does; a refresh drops the old section once the code follows the new term, and the line's
  `not built` with it.

## Facts

- **A fact is a measured figure or a pitfall met while building**, under the term it bears on:
  `Fact: <figure or pitfall> (measured <YYYY-MM-DD>, <source>)`, where the source is how or where
  it was measured (a benchmark, a service's documentation, a log, a constant in the code).
  Examples: a scan takes 10 s; an outside service allows one request a second; a file is writable
  only while its service is stopped.
- **A fact is not a decision and not a rule**: nobody chooses it, so it carries no person's mark
  and is never held by a test. A design takes it as a condition.
- **Facts are gathered from the code and its docs too**, not only from what people remember: the
  rate limits, timeouts, sizes and constraints the code and the documentation of the services it
  calls give. A refresh measures a fact again where that is cheap and updates its date; otherwise
  it keeps the fact with its old date.

## Qualities

- **The person's ranking of qualities** is one marked line in the opening, for the whole system:
  `Qualities: <first> > <second> > <third>. (<login>, <date>)` (reuse, reliability, speed, ease of
  use, integration with other systems; their words). A term whose ranking differs from the whole
  system's carries its own `Qualities:` line under its heading. Only the person ranks: an agent
  never writes the line unmarked.

## Marks

- **Only a person's decision is marked**: `(<login>, <YYYY-MM-DD>)`, their login on the repo's git
  host and the day they decided. Never a display name; an email only where the host has no login
  and the repo is private.
- **A mark needs the person's own words deciding it**: their answer in this run, or a mark already
  in the model. A past issue, review comment or commit of theirs is evidence for a question, not a
  mark by itself: whether a remark was a decision is theirs to say. A spec that was agreed as a
  whole does not mark each of its lines.
- **Unmarked text is an agent's inference**, and the opening says so.

## Not in the model

No ids, no statuses, no overview section, no open-questions section, no levels or tiers. An open
question goes to the person, not into the file: an agent reading the model takes its text for a
requirement, an unanswered one included.
