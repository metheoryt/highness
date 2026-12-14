---
name: debug
description: Find the root cause of a failure before changing anything to fix it — reproduce it, trace the bad value or state back to where it starts, test one hypothesis at a time, and pin the bug with a failing test before the fix. Use on your own, unasked, whenever something fails or behaves unexpectedly — a failing or flaky test, an error, a crash, a wrong result, a bug a user reports, a build or CI failure — before you propose or make any fix, however small and obvious it looks, and again when a fix did not work. Also when the user says: «не работает», «падает», «сломалось», «почему так», «откуда эта ошибка», "it's broken", "why does this fail", "debug this", "fix this bug". Args: optional, what fails.
---

# /hi:debug

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config); a method for
whoever is building, it does not by itself move the build to a worker.

A fix made before the cause is known treats a symptom: the failure moves, comes back later, or
hides a second one. Guessing feels faster and ends slower. So the cause comes first, and the fix
follows from it.

## Know the failure before explaining it

Read the whole error and the output around it: it often names the cause. Reproduce it on demand.
When you cannot, gather evidence instead of guessing: what changed recently, what differs between
where it works and where it fails. A failure you cannot trigger is one you cannot prove fixed.

## Trace it back to where it starts

The place that fails is rarely the place that is wrong. Follow the bad value, state or call
backward through each layer it crossed until you reach where it first goes wrong; where a
boundary hides it, look at what crosses that boundary. Code nearby that does similar work and
works is the best map of what differs. Fix at the origin: a guard where the symptom showed leaves
the source handing bad data to the next caller.

## One hypothesis at a time

Say what you think the cause is and why, then make the smallest change or observation that could
prove it wrong. Change one thing at a time: several at once cannot tell you which one mattered.
When a hypothesis fails, undo its change before the next one, and never stack fixes. When you do
not understand something, say so and find out rather than act as if you did.

## Pin it with a failing test, then fix

Before the fix, a test that fails because of the bug, for the reason you found (`/hi:tdd`); a
short script where the project has no test framework. Then one change at the cause, with no
improvements bundled in. The test turns green, the rest of the suite stays green, and the symptom
is gone where it was first seen.

## When fixes keep failing

A failed fix is evidence that the picture of the problem is wrong. When each fix uncovers a new
problem somewhere else, stop fixing: the design, or an assumption under it, is the likelier cause.
Question it, and bring that to the person before the next attempt.

A cause that really is outside the code (the environment, timing, a service) exists, but claim it
only where the trace leads, and handle it in the open — a clear error, a retry with its reason, a
log for next time — never with a delay that hides it.

Ported in spirit from superpowers' systematic-debugging (MIT, Jesse Vincent).
