# turns.jq: one transcript line (read with -R) to one row of what a reader of the person's
# words needs (turns.sh, which puts digest.jq between the brackets below).
#   {n: the line's number in the chunk, at, cwd, person: the person's own words in it or null,
#    d: the digest's lines, prose only}
# The person's words are typed.jq's `person`.
include "typed";

input_line_number as $n | fromjson? | select(type == "object")
| person as $p
| [DIGEST] as $d
| {n: $n, at: (.timestamp // "" | tostring), cwd: (.cwd // "" | tostring), person: $p,
   d: (if $p != null then [$p | if length > 3000 then .[:3000] + " …" else . end]
       else [$d[] | select(test("^\\[(TOOL|RESULT)\\]") | not) | sub("^\\[USER\\]"; "[PROGRAM]")] end)}
