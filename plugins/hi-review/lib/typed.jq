# typed.jq: whose words a transcript's user turn holds, the one rule every reader of a person's
# own words uses (meet.sh, jobs.sh, turns.jq). Read with `jq -L <lib dir>` and `include "typed";`.
#
# machine: a turn's text that a program typed into the session as a human would, told by how it
# starts: a command's output or a tag (`<`), the harness's own notices (a compaction, a usage limit,
# an interrupt), Orca's worker brief, its orchestration notices and its pushed mail, and the hold's
# resume text (hold.sh RESUME_TEXT). A new program that types into sessions adds its opening here.
def machine: test("^(<|Caveat: The messages below|This session is being continued|You hit the usage limit|\\[Request interrupted by user|Please carry out this task from|You have [0-9]+ (new )?orchestration|Your task ID is|You are working inside Orca|=== TASK ===|The plan budget is back|The pause is over: the plan budget|──── From: )");

# refusal: a tool result Claude Code wrote when the person rejected the tool call. It opens the
# result; the same words further in are a file or an output quoting one.
def refusal: test("^The user doesn.t want to proceed with this tool use");
