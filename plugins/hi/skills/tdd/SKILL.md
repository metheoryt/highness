---
name: tdd
description: Test-first development — before the code, a test watched to fail; then the least code that makes it pass; then clean up — and tests that catch real breaks: they test behaviour, cannot pass for the wrong reason, and never test a mock in place of the code. Use on your own, unasked, before you write or change code in a project that has tests or should have them — adding a feature or a command, fixing a bug, changing behaviour, refactoring — and whenever you write or change a test; invoke it first, before the first edit, however small the change looks: a one-line feature is where a test written after proves least. Also when the user says: «напиши тест», «покрой тестами», «сначала тест», «TDD», "write a test", "add tests", "test-first", "TDD". Not for a throwaway spike, generated code, or config with nothing to run. Args: optional, what is being built.
---

# /hi:tdd

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config); a method for
whoever is building, it does not by itself move the build to a worker.

A test written after the code passes the first time it runs, and that proves nothing: it may test
the wrong thing, or nothing at all. A test watched failing for the right reason has shown that it
can catch the break it is for. So the test comes first.

## The cycle

Write one test for the next piece of behaviour, run it, and watch it fail. Read the failure: it
should fail because the behaviour is missing, not from a typo, an import or broken setup. A test
that passes at once is testing what already exists; fix the test. Then write the least code that
makes it pass, with no option, branch or generality the test does not ask for. Run it and the
tests around it: green, and the output clean. Only then refactor, keeping the tests green and
adding no behaviour. Then the next test.

Code written before its test is not fitted to a test afterwards: set it aside and let the test
drive it again. Exploring first is fine when the exploration is thrown away. A bug fix starts the
same way, with a test that reproduces the bug (`/hi:debug` finds its cause).

Done means the whole suite was run, not only the new tests, and any failure in it, yours or not,
is reported by name.

## What makes a test good

A test exists to catch a specific break. Before you write one, name the change to the code that
should make it fail. When only a deliberate decision would (a constant, a message's wording, a
private structure), the test is a change detector: it fires on every redesign and sleeps through
bugs. Test the behaviour that depends on the decision instead.

**Behaviour, not implementation.** Assert what a caller can observe: outputs, side effects, exit
codes, the contract at the code's boundary. A script is tested by running it on controlled input,
not by reading its source. What the framework or a library does is its maintainers' to test.

**It cannot pass for the wrong reason.** The expected value is worked out by hand, never computed
by the code under test or its helpers. Beware comparisons that hold when both sides are empty,
assertions a loop never reaches, and a double that accepts anything. Before finishing, break the
code in your head: a wrong branch, a missing side effect, an empty return, an unchecked empty or
malformed input. Some test should fail for each; a break nothing catches is unprotected.

**The real thing, not a mock of it.** Never mock what is under test, and never assert on a mock:
that only checks the mock is there. Replace only what is slow or external, below the behaviour the
test depends on, and only after learning what the real one does; a fake carries the real data's
whole shape, not just the fields the test reads. When the mocking outgrows the test, use the real
components. Cleanup that only tests need lives with the tests, not in production code.

**Hard to test is a design signal.** A test that needs a pile of setup or mocks says the code is
too tangled; simplify the code, not the test.

Ported in spirit from superpowers' test-driven-development and writing-good-tests
(MIT, Jesse Vincent).
