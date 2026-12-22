# typed.jq: whose words a transcript's user turn holds, the one rule every reader of a person's
# own words uses (meet.sh, jobs.sh, turns.jq, turns.sh). Read with `jq -L <lib dir>` and
# `include "typed";`.

# brief: how Orca's brief to a dispatched worker opens, typed bare ("You are working inside Orca,
# ...", "Your task ID is: ...") or pasted under the line "Please carry out this task from ...".
def brief: "Please carry out this task from|Your task ID is|You are working inside Orca";

# pointer: a turn that is, whole, one line highness types to hand a session a file: wt.sh
# dispatch's brief (`us` is the older store) and account.sh's mention of the summary a fresh
# session starts from. Words before or after it are the person's, so the turn is theirs.
def pointer: "(Read /[^\\n]*/(hi|us)/briefs/[^/\\n]+\\.md and follow it\\.|@/[^\\n]*/account-fresh/[^/\\n]+\\.md)\\s*\\z";

# machine: a turn's text that a program typed into the session as a human would, told by how it
# starts: a command's output or a tag (`<`), the harness's own notices (a compaction, a usage limit,
# an interrupt), Orca's worker brief, its orchestration notices and its pushed mail, the hold's
# resume text (hold.sh RESUME_TEXT) and a fork's opening (threads.sh); or that is one of highness's
# pointers, whole. A new program that types into sessions adds its text here, and to typed_test.sh.
def machine: test("^(<|Caveat: The messages below|This session is being continued|You hit the usage limit|\\[Request interrupted by user|" + brief + "|You have [0-9]+ (new )?orchestration|=== TASK ===|The plan budget is back|The pause is over: the plan budget|──── From: |This session is a fork of the conversation above, opened in its own tab for one side topic: |" + pointer + ")");

# worker: a session's first user turn, when it opens with Orca's brief: the whole session's turns
# are then the coordinator's, not the person's (turns.sh is_worker, meet.sh). Read it on the first
# turn only, and at its start: a person's own session may quote a brief later on.
def worker: test("^\\s*(" + brief + ")");

# refusal: a tool result Claude Code wrote when the person rejected the tool call. It opens the
# result; the same words further in are a file or an output quoting one.
def refusal: test("^The user doesn.t want to proceed with this tool use");
