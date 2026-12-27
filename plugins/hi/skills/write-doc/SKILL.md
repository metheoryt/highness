---
name: write-doc
description: Write or restructure a document that other people must read and act on — a domain model, design doc, spec, investigation report, findings list, or a long wiki page — by the person's and the team's own writing rules, for a named reader with something to do after reading, tested on a fresh reader at the end. Use when drafting such a document, when the user says a document is too long, too dense or "written for the author", when splitting a page into sub-pages, or before handing a document to a reviewer.
---

# /hi:write-doc

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), artifacts in
English unless the user set otherwise, 2–4 options per question.

## 1. Load the rules

1. **The person's own**: when they keep notes on how they write documents (a memory file, a guide they
   point you to), read them in full before composing.
2. **The team's**: `bash "${CLAUDE_PLUGIN_ROOT}/lib/config.sh" get .docs.conventions` prints a file path
   (`~/` is the home directory; a relative path resolves against `git rev-parse --show-toplevel`).
   Read it in full; when it cannot be read, say so in one line. Exit 1 or nothing printed: there is none.

For a kind of document the team has a convention for (a decision-record skeleton, say), the team's wins;
everywhere else the person's do.

## 2. Name the reader

Settle this with the user in chat before writing; it stays out of the document:

`Reader: <a named person or role> | Knows already: <what they bring> | Must do after reading: <a verb: decide, answer, fix, approve>`

Everything in the document serves that act. What does not goes to a sub-page or out; tell the user which
facts a rewrite drops.

A spec, or another document that rests on what a person decided, lists their decisions apart, as
`${CLAUDE_PLUGIN_ROOT}/lib/claims.md` says under "Recording a person's decision".

## 3. Before handing it over

1. When the team's conventions name a check for this kind of document, run it the way they say, and fix or
   list what it finds. One that is not available here, or needs something missing yet (a pull request):
   skip it and say so in one line.
2. Run `/hi:reader-test` on each page, last.
3. Tell the user where the document is, what the checks found, and what is still open.
