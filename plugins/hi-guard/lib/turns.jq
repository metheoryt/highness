# turns.jq: one transcript line (read with -R) to one row of what a reader of the person's
# words needs (turns.sh, which puts digest.jq between the brackets below).
#   {n: the line's number in the chunk, at, cwd, person: the person's own words in it or null,
#    d: the digest's lines, prose only}
# The person's words: a turn typed by a human (origin.kind human, or none in older transcripts),
# less what they pasted and what the harness added, that is not a program's typing. Orca types
# briefs and mail notices into a session as a human would, so those are told by their text
# (meet.sh has the same rules). The words given with a rejected tool call are theirs too.
def body: if type == "string" then . elif type == "array" then map(select(type == "object" and .type == "text") | .text // "") | join("\n") else "" end;
def trim: gsub("^\\s+|\\s+$"; "");
def clean: gsub("<pasted_content[^>]*>[\\s\\S]*?(</pasted_content[^>]*>|\\z)"; " ")
  | gsub("<system-reminder>[\\s\\S]*?(</system-reminder>|\\z)"; " ") | gsub("[ \\t]+"; " ") | trim;
def machine: test("^(<|Caveat: The messages below|This session is being continued|You hit the usage limit|\\[Request interrupted by user|Please carry out this task from|You have [0-9]+ (new )?orchestration|Your task ID is|You are working inside Orca|=== TASK ===|The plan budget is back|The pause is over: the plan budget|──── From: )");
def person:
  if .type != "user" or .isMeta == true or .isSidechain == true or .isCompactSummary == true or .isVisibleInTranscriptOnly == true then null
  elif ((.origin // {}) | if type == "object" then (.kind // "human") else "human" end) != "human" then null
  elif (.message.content | type) == "array" and any(.message.content[]; type == "object" and .type == "tool_result") then
    [.message.content[] | select(type == "object" and .type == "tool_result") | .content | body
      | select(test("^The user doesn.t want to proceed with this tool use"))
      | (capture("the user said:\\s*(?<x>[\\s\\S]*)$") | .x) | split("\n\nNote: ")[0]
      | select(test("^The user wants to clarify") | not) | clean | select(. != "")]
    | if length > 0 then join("\n") else null end
  else (.message.content | body | clean) | if . == "" or machine then null else . end end;

input_line_number as $n | fromjson? | select(type == "object")
| person as $p
| [DIGEST] as $d
| {n: $n, at: (.timestamp // "" | tostring), cwd: (.cwd // "" | tostring), person: $p,
   d: (if $p != null then [$p | if length > 3000 then .[:3000] + " …" else . end]
       else [$d[] | select(test("^\\[(TOOL|RESULT)\\]") | not) | sub("^\\[USER\\]"; "[PROGRAM]")] end)}
