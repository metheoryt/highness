# traces.jq: what went wrong in Claude Code transcripts, with no one's judgment of it (weekly.sh). jq -nRc over
# whole transcripts; $since and $till are UTC times. One JSON row a line:
#   {k: "seen", s: session, cwd}             the session was at work in that time; one a file
#   {k: "error"|"denied"|"refused", id, at, s, cwd, tool, sig, cmd}   a tool call that failed, one a rule or a
#     hook stopped (with `full`, what it was about), one the person turned down. `id` is the call's own: a resumed or forked session carries the
#     calls of the one it grew from, and whoever counts takes each once. `sig` is the shape of the message: its
#     telling line, less paths, ids and numbers, so the same fault reads the same in every session.
# Headless sessions (`claude -p`) and subagents' rows are left out. `cwd` is the one the session began in.
include "typed";

def shape:
  gsub("</?tool_use_error>"; "")
  | (capture("^(Pre|Post)ToolUse:[A-Za-z]+ hook error:\\s*(?<r>[\\s\\S]*)") | .r) // .
  | [split("\n")[] | select(test("\\S"))]
  | (if (.[0] // "" | test("^Exit code [0-9]+")) then
       (.[1:] | (first(.[] | select(test("error|fatal|denied|cannot|can't|not found|no such|refused|invalid|usage"; "i"))) // last // "exit with no words"))
     else .[0] // "" end)
  | gsub("(~|\\.|\\$[A-Za-z_]+)?/[\\w.@$~{}+-]+(/[\\w.@$~{}+*-]*)*"; "<path>")
  | gsub("\\b[0-9a-f]{7,}\\b"; "<id>") | gsub("[0-9]+([.:,][0-9]+)*"; "N") | gsub("\\s+"; " ") | trim | .[:120];
def kind:
  if refusal then "refused"
  elif test("^(<tool_use_error>)?\\s*((Pre|Post)ToolUse:[A-Za-z]+ hook error|Permission (for|to use) .*denied|Claude requested permissions)") then "denied"
  else "error" end;

foreach (inputs | . as $l | input_filename as $f | (fromjson? // null) | select(type == "object") | {r: ., f: $f}) as {$r, $f} ({f: ""};
  (if .f != $f then {f: $f, u: {}, seen: false, skip: false, cwd: null} else . end)
  | .out = []
  | .cwd //= $r.cwd
  | if ($r.entrypoint // "" | startswith("sdk")) then .skip = true else . end
  | if .skip or $r.isSidechain == true then .
    elif $r.type == "assistant" then
      reduce ($r.message.content[]? | select(type == "object" and .type == "tool_use")) as $t (.;
        .u[$t.id] = {tool: ($t.name // "?"), cmd: ($t.input | if type == "object" then (.command // .file_path // .pattern // "") else "" end | tostring | .[:200]),
          full: ($t.input | if type == "object" then (.command // .file_path // .path // tojson) else "" end | tostring | .[:2000])})
    elif $r.type == "user" and ($r.timestamp // "" | . >= $since and . < $till) then
      .u as $u | .cwd as $cwd | ($f | split("/") | last | rtrimstr(".jsonl")) as $s
      | (if .seen or $cwd == null then . else .seen = true | .out = [{k: "seen", s: $s, cwd: $cwd}] end)
      | .out += [$r.message.content | arrays | .[] | select(type == "object" and .type == "tool_result" and .is_error == true)
          | (.content | body) as $x | ($u[.tool_use_id // ""] // {tool: "?", cmd: ""}) as $t
          | {k: ($x | kind), id: .tool_use_id, at: $r.timestamp, s: $s, cwd: $cwd, tool: $t.tool, sig: ($x | shape), cmd: $t.cmd} | if .k == "denied" then .full = ($t.full // "") else . end]
    else . end;
  .out[])
