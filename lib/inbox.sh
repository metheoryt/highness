# inbox.sh — sourced by crew.sh: what waits for the person, one file an item, listed for one place of
# work (highness#641; docs/domain.md, Inbox). Off unless `crew.inbox` is true in the person's own file: a
# repo's file never turns it on, and without it no command here writes, no worker is told of it and the
# watch does nothing for it.
#
# An item is written before anything is signalled, by the one who has it. The file of a question or a report may name in
# `re` the message of the person's it replies to:
#
#   crew.sh ask <KEY> <file.json>        a worker's question: the file, and mail to the coordinator, if there
#                                        is one (answer.sh). A worker started before highness#648 (its
#                                        ticket's facts have no `asks`): the file, then Orca's `ask` with
#                                        the same text, which names the item. Safe to run again: asked
#                                        once. Refused, naming what is missing, when it does not read cold
#                                        (INBOX_LACKS)
#   crew.sh ask --help                   the fields of that file
#   crew.sh action <KEY> <script> <file.json>   a prepared step with what the person reads of it
#   crew.sh ask <KEY> --action <id>      asks for the yes to that step, with its text and its check
#   crew.sh inbox report <KEY> <file.json>      what a worker's final report leaves for the person, before its
#                                        worker_done; {"left": ""} when it leaves nothing
#   crew.sh inbox [--for-person] [--root <dir>]   the items with no answer, by folder, oldest first, for the place
#                                        of work <dir> (default: the cwd) is in
#   crew.sh inbox --count [--for-person] [--root <dir>]   one short line for a status line; nothing when
#                                        nothing waits, or when the setting is off. Reads no log, no register, no Orca
#   crew.sh inbox show [--for-person] <id>   the whole item, and what answers it
#   crew.sh inbox answer | did | done | undone   answer.sh
#   crew.sh inbox thread <id>|<KEY>      the whole exchange (message.sh, which has what every item is: a message)
#   crew.sh inbox overdue                raises what is due now, as the watch does once an hour
#   crew.sh inbox move <id> talk|sign    the other folder, on the person's word
#   crew.sh inbox seen <id>              the person has read a report's item, or has what stands still in hand
#   crew.sh inbox settled <id> '<how>'   a question or a step that needs no answer any more: the person
#                                        answered it in the worker's own session, or said no to a step no
#                                        question asked for
#
# With --for-person the listing, the count and `show` have the scripts' own words in the person's language (words.sh).
# Without it they are English whatever the language: the one form a script reads. So are the files, what is mailed to an
# agent and every refusal.
#
# Files, each naming its place (`root`), its `folder` and its `kind`:
#   $DIR/inbox/<KEY>/<id>.json     a question (q-…; o-…: one asked through Orca alone) or a report (r-…)
#                                  or what stands still (s-…: pass.sh; _watch for one of no ticket)
#   $DIR/actions/<KEY>/<id>.json   a step is its action (action.sh), what the person reads in `.item`
#   $DIR/inbox/.findings/<id>.json only where a finding (findings.sh) belongs and its folder
#   $DIR/inbox/.entries/<id>.json  entries of the register past their due (overdue.sh), as they were when raised
#   $STATE/jobs/asks/<id>.json     regular work not done, or asked about: whether it is still needed (jobs-look.sh)
#   $DIR/inbox/.week/<id>.json     the same of the weekly sheet (weekly.sh), one a place of work: its lines are in the log
# Nothing says "open": that is computed at every read (inbox_open). A question or a step is closed by an
# answer in answers.sh to a text that names its id, a step also by its run; the ticket's close settles
# both. A report waits, whatever became of its ticket, until `seen`. A finding is what findings.sh says. The sheet
# leaves with its last line answered, or when the next one comes.
#
# Two kinds are to come, each with its own ticket (a chat, setup): a kind says what
# it must have in INBOX_LACKS and what closes it in inbox_open.

inbox_on() { [ "$(bash "$CONFIG" get --user '.crew.inbox' 2>/dev/null)" = true ]; }
inbox_need() { inbox_on || die "$1: crew.inbox is not true in your own highness config${2:+: $2}"; }

# inbox_place <dir>: the place of work it is in: the umbrella above its clone, else the main checkout.
inbox_place() { (. "$HERE/threads-read.sh"; th_project "$1"); }

# What an item of a kind lacks, one line each: jq, the item on stdin. A person reads it with nothing else
# at hand, and a script reads what it rests on.
INBOX_LACKS="$BARE_NO_RULE"'
  def said: type == "string" and test("\\S");
  # Letters, not words: some languages put no spaces between them. A script sees that the sentence is there, not that it is clear.
  def opening: .title as $t | .opens | "opens: one plain sentence, the first they read: what this is, for someone who never heard of it, and \({question: "what their answer changes", step: "what their yes does"}[$kind] // "what it changes for them, or what they must do")" as $want
    | if $kept then empty elif said | not then $want
      elif test("[\\r\\n]") or length > 400 then "\($want). Yours is more than one sentence: the rest goes in the text"
      elif . == $t or ([gsub("https?://\\S+|[A-Za-z][A-Za-z0-9_.-]*[-#][0-9]+"; "") | scan("\\p{L}")] | length) < 15 then "\($want). Yours says no more than a name, a number or the title"
      else empty end;
  def base: opening, (if .title | said then empty else "title: one line, what this is about" end),
    (if .text | said then empty else "text: what it is about, for someone who has not followed the work" end),
    (if .undoable | type == "boolean" then empty else "undoable: true or false, can it be undone afterwards" end),
    (if (.depends_on | type) == "array" and all(.depends_on[]; said) then empty
     else "depends_on: the tickets, pull requests, files or other items it rests on, an array ([]: only its own ticket)" end);
  def point: . as $p | (if .question | said then empty else "question" end),
    (if (.options | type) == "array" and (.options | length) >= 2 and all(.options[]; type == "object") then .options[]
       | "option \"\(.name // "?")\"" as $o
       | (if .name | said then empty else "\($o): name" end), (if .loses | said then empty else "\($o): loses, what it gives up" end),
         (if .leans_on | said | not then "\($o): leans_on, the rule it follows, or `no rule: <what> vs <what>`"
          elif .leans_on | bare_no_rule then "\($o): leans_on is a bare `no rule`: write `no rule: <what it favours> vs <what it gives up>`" else empty end)
     else "options: two at least, each {name, loses, leans_on}" end),
    (if .recommended | said | not then "recommended: the name of the option you would take"
     elif any(.options[]?; .name? == $p.recommended) then empty else "recommended: \"\(.recommended)\" is no option of it" end),
    (if .doubt | said then empty else "doubt: what you are unsure of, one sentence" end),
    (if .shows | said then empty else "shows: how a wrong choice would be noticed" end);
  if type != "object" then "a JSON object"
  elif $kind == "report" then (if .left | type != "string" then "left: what is left for the person, \"\" when nothing is" elif .left | said then base else empty end)
  elif $kind == "question" then base,
    (if $file and (.undoable == false or any(.points[]?.options[]?; type == "object" and .undoable == false))
     then "a step for it: what cannot be undone is no option of a question. Prepare it (crew.sh action <KEY> <script> <file.json>), ask for that yes with ask <KEY> --action <id>, and ask here only what can be undone" else empty end),
    (if .takes == "minute" or .takes == "talk" then empty else "takes: \"minute\" or \"talk\", what an answer takes of the person" end),
    (if (.points | type) == "array" and (.points | length) > 0 and all(.points[]; type == "object")
     then .points | to_entries[] | "point \(.key + 1): \(.value | point)" else "points: at least one {question, options, recommended, doubt, shows}" end)
  else base end'

# inbox_kept <KEY> <kind> <item json>: the same item waits there from before `opens` was asked for (highness#699): the command run
# again is no new item, and is not held to it.
inbox_kept() {
  local f
  for f in "$DIR/inbox/$1"/*.json; do
    [ ! -f "$f" ] || ! jq -e --arg k "$2" --slurpfile n <(printf '%s' "$3") 'def same: [.title, .text, .left, .takes, .undoable, (.depends_on // []), (.points // [] | map([.question, (.rung | strings | select(. != "")) // null, .options, .recommended, .doubt, .shows]))];
      .kind == $k and .closed == null and .opens == null and same == ($n[0] | same)' "$f" >/dev/null 2>&1 || return 0
  done
  return 1
}

# inbox_form <what> <kind> <file> [<the ticket's questions are files alone> [<KEY>]]: the item in it, in one line; dies
# naming what it lacks, and how to go on: its worker may have started before a field was asked for.
inbox_form() {
  local out kept=false l
  [ -f "$3" ] || die "$1: no item file: $3"
  out=$(jq -c . "$3" 2>/dev/null) && [ -n "$out" ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || die "$1: $3 is not one JSON object"
  [ -z "${5:-}" ] || ! inbox_kept "$5" "$2" "$out" || kept=true
  local lacks; lacks=$(printf '%s' "$out" | jq -r --arg kind "$2" --argjson file "${4:-false}" --argjson kept "$kept" "$INBOX_LACKS") || die "$1: $3 could not be read"
  [ -z "$lacks" ] || {
    l=$(person_language); case "$(printf '%s' "$l" | tr 'A-Z' 'a-z')" in ''|english) l='' ;; *) l=" The person reads $l." ;; esac
    case "$lacks" in *'opens: '*) l="$NL${NL}For example, \"opens\": \"The nightly import writes dates in two forms; your answer picks the one that stays, and last year's reports are rebuilt in it.\"$l" ;; *) l='' ;; esac
    die "$1: refused, nothing kept and no one asked. $3 lacks:$NL$(printf '%s\n' "$lacks" | sed 's/^/  - /')$l$NL${NL}Put it in that file and run the same command again."
  }
  printf '%s\n' "$out"
}

# inbox_write <file>: stdin becomes that item, whole or not at all.
inbox_write() {
  mkdir -p "${1%/*}" && cat >"$1.tmp.$$" && [ -s "$1.tmp.$$" ] && mv "$1.tmp.$$" "$1" || { rm -f "$1.tmp.$$"; return 1; }
}
inbox_set() { jq -c "$2" "$1" | inbox_write "$1"; } # <file> <jq update>

# JQ_ITEM: the item a question's text is about: the one its last line names, which `ask` writes. Any other id in it
# is only mentioned: what a text without that line is about is never guessed, since a wrong guess loses a step.
JQ_ITEM='def item_of: [(. // "") | capture("\\[item (?<i>[A-Za-z0-9_-]+)\\]\\s*$") | .i] | first;
  def settled($gone): .id as $id | (.body | item_of) as $i | any($gone[]; . == $id or . == $i);'   # a message, by inbox_gone

# inbox_answered <KEY> <id>: the person answered the question about that item (or that message), through relay.
inbox_answered() {
  local f; f=$(ans_file "$1")
  [ -f "$f" ] && jq -se --arg i "$2" "$JQ_ITEM"'any(.[]; .ask == $i or (.ask_body | item_of) == $i)' "$f" >/dev/null 2>&1
}

# inbox_gone [<KEY>]: the ids of its questions and steps (every ticket's without it) that need no answer any
# more though none was sent (settled), and of their messages, a JSON array: whoever looks for open questions in Orca leaves them out.
inbox_gone() {
  local f all=()
  for f in "$DIR/inbox"/${1:-*}/*.json "$DIR/actions"/${1:-*}/*.json; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -gt 0 ] || { echo '[]'; return 0; }
  jq -c 'select(.status == "settled" or (.kind == "question" and .closed != null)) | .id, (.ask // empty)' "${all[@]}" | jq -sc .
}

# inbox_unread <file>: what stands in the listing for a file that cannot be read, under the id its name says, so it is neither
# lost nor taken for answered. Of no known place, so shown in every one.
inbox_unread() {
  local k=${1%/*}; k=${k##*/}
  case "$1" in *.jsonl) k=${1##*/}; k=${k%.jsonl} ;; esac
  case "$k" in .*) k='' ;; esac
  jq -nc --arg f "$1" --arg k "$k" '{id: ($f | sub(".*/"; "") | sub("[.]jsonl?$"; "")), kind: "unread", folder: "stand", at: "", title: "cannot be read: \($f)",
    text: "Look at the file, then repair it or take it away. Until then nobody is told what it holds."} + (if $k == "" then {} else {ticket: $k} end)'
}

# inbox_read <jq filter> <file>…: the filter over each item's file; in place of one that cannot be read, inbox_unread.
inbox_read() {
  local do="if type == \"object\" then ($1) else error(\"no item\") end" out f; shift
  if [ -z "$(grep -L '{' "$@")" ] && out=$(jq -c "$do" "$@" 2>/dev/null); then [ -z "$out" ] || printf '%s\n' "$out"; return 0; fi
  for f in "$@"; do
    if grep '{' "$f" >/dev/null 2>&1 && out=$(jq -c "$do" "$f" 2>/dev/null); then [ -z "$out" ] || printf '%s\n' "$out"; else inbox_unread "$f"; fi
  done
}

# inbox_open: every item with no answer, of every place, one JSON object a line, a finding's and a sheet's as it is kept.
inbox_open() {
  local f k out steps=() items=() found=() ans=()
  for f in "$DIR"/inbox/*/*.json; do [ ! -f "$f" ] || items+=("$f"); done
  for f in "$DIR"/actions/*/*.json; do [ ! -f "$f" ] || steps+=("$f"); done
  for f in "$DIR"/inbox/.findings/*.json "$DIR"/inbox/.week/*.json; do [ ! -f "$f" ] || found+=("$f"); done
  [ ${#found[@]} -eq 0 ] || inbox_read . "${found[@]}"
  od_open
  found=(); for f in "${DIR%/crew}"/jobs/asks/*.json; do [ ! -f "$f" ] || found+=("$f"); done
  [ ${#found[@]} -eq 0 ] || inbox_read 'select(.closed == null)' "${found[@]}"
  out=$([ ${#items[@]} -eq 0 ] || inbox_read 'select(.closed == null)' "${items[@]}"
    [ ${#steps[@]} -eq 0 ] || inbox_read 'select(.status == "prepared" and .item != null and .item.closed == null)
      | {id, kind: "step", ticket: .key, at: .prepared_at, asked_at} + .item' "${steps[@]}")
  [ -n "$out" ] || return 0
  while IFS= read -r k; do
    f=$(ans_file "$k"); [ ! -f "$f" ] || ans+=("$f")
  done <<EOT
$(printf '%s\n' "$out" | jq -r 'select(.kind | IN("report", "stand") | not) | .ticket' | sort -u)
EOT
  [ ${#ans[@]} -gt 0 ] || { printf '%s\n' "$out"; return 0; }
  # A line that cannot be read hides none of the other answers.
  jq . "${ans[@]}" >/dev/null 2>&1 || for f in "${ans[@]}"; do jq . "$f" >/dev/null 2>&1 || inbox_unread "$f"; done
  printf '%s\n' "$out" | jq -c --slurpfile a <(jq -cR 'fromjson? | objects' "${ans[@]}") "$JQ_ITEM"'. as $i
    | select(($i.kind | IN("report", "stand")) or (any($a[]; .key == $i.ticket and (.ask == ($i.ask // $i.id) or (.ask_body | item_of) == $i.id)) | not))'
}

# inbox_full: stdin's items, a finding with its words from findings.sh, an entry as it is now (od_full); one that no longer holds is left out.
inbox_full() {
  local in all; in=$(od_full)
  case "$in" in *'"kind":"finding"'*) ;; *) [ -z "$in" ] || printf '%s\n' "$in"; return 0 ;; esac
  all=$(bash "$HERE/findings.sh" list --open) || { warn 'inbox: the findings could not be read: shown without their words'; all=none; }
  printf '%s\n' "$in" | jq -c --slurpfile f <(printf '%s' "${all#none}") --slurpfile g <(bash "$HERE/goal.sh" list 2>/dev/null) --arg none "$all" '. as $i
    | if .kind != "finding" then . elif $none == "none" then . + {title: "a finding about the work"}
      else ([$f[] | select(.finding == $i.id)][0] // empty) as $w
        | . + {title: $w.what, text: "Proposed: \($w.fix)", undoable: true, depends_on: [$w.goal // empty], cause: $w.type, goal: ($w.goal // "")}
          + ([$g[] | select(.id == $w.goal)][0] // {} | (if .title then {about: .title} else {} end) + (if .kind == "direction" then {direction: true} else {} end)) end'
}

# JQ_SAID: `said_item`, an item whose words a script wrote with those words in the person's language (words.sh). A
# worker's own words are theirs, and stay.
JQ_SAID="$JQ_SAY"'
  # Before highness#699 a good report with no pull request was kept as `failed`.
  def said_item: (if (.cause // "" | startswith("failed ")) and (.title // "" | contains("its worker reported with no pull request")) then .cause |= "unclosed" + .[6:] else . end)
    | if $words == [] then . else "\(.ticket // ""): " as $k
    | if .kind == "job" then .title |= say | .text |= (split("\n") | map(say) | join("\n")) | (if .left then .left |= say else . end) | (if .advice then .advice |= say else . end)
      elif (.kind | IN("stand", "unread", "finding", "sheet")) or .by != null
      # The title of a stall is cut when it is kept (pass_stand), and a pair fits a text whole: it stands in .text.
      then (.kind == "stand" and (.title | length) >= 300) as $long | (if $long and (.where // "") != ""
          then .where as $w | (.title | ltrimstr($k)) as $cut | (.text | ltrimstr("hi-crew watch: ") | split(" on \($w)")[0] | gsub("[[:cntrl:]]+"; " ")) as $all
            | if ($all | startswith($cut)) then .title = $k + $all else . end else . end)
        | (if .title then .title |= (if startswith($k) then $k + (.[($k | length):] | say) else say end)
            | if $long then .title |= .[:300] else . end else . end) | (if .text then .text |= say else . end)
        | if .by == "close-out" then .left |= say else . end
      # Asked through Orca alone (inbox_strays): the last part is the note, all before it is the worker speaking.
      elif .kind == "question" and .points == null
      then (if .title == "a question" then .title |= say else . end) | .text |= (split("\n\n") | .[-1] |= say | join("\n\n"))
      else . end end;'

# JQ_OPENS: `opens_of`, the first sentence under the title: what the thing is, and what the answer or the news changes
# (highness#699). A worker's own, which INBOX_LACKS asks for; of what a script wrote, one by its kind and cause, made when it is
# shown. A worker's item from before has none. `about` in a script's item is its ticket's title: a key alone says nothing.
JQ_OPENS='
  def opens_of: (.ticket // .goal // "") as $id | (if .about then "\($id) (\(.about))" else $id end) as $on | (.cause // "" | split(" ")[0]) as $c | .kind as $k
    | if .opens then .opens | (if $k == "sheet" then say else . end) elif .closed != null then empty
      elif .kind == "unread" then "A file that holds something for you is damaged: until it is repaired, nobody knows what it says or whether it waits for your answer." | say
      elif .kind == "finding" then ({missed: "The goal \($on) has gone without its regular reports, so nobody has checked lately where it stands: on your yes what is proposed below is done, on your no it stays as it is.",
          stalled: (if $id == "inbox" then "The tickets that belong to no goal have not moved for days: on your yes what is proposed below is done, on your no it stays as it is." elif .direction then "The tickets under the direction \($on), a line of work with no end date, have not moved for days: on your yes what is proposed below is done, on your no it stays as it is." else "The tickets under the goal \($on) have not moved for days: on your yes what is proposed below is done, on your no it stays as it is." end),
          plan: (if .direction then "What was done or said last does not fit the plan of the direction \($on), a line of work with no end date: on your yes what is proposed below is done, on your no it stays as it is." else "What was done or said last does not fit the plan of the goal \($on): on your yes what is proposed below is done, on your no it stays as it is." end),
          decision: "What was done or said last goes against a decision you made before: on your yes what is proposed below is done, on your no it stays as it is."}[$c]
          // "Something in how the work goes looks wrong, and its words could not be read just now: open it again a little later.") | say
      elif .kind == "report" and .by == "close-out" then "The work on \($on) is over, but the folder it was done in is still on this machine: it stays until somebody removes it." | say
      elif .kind == "report" and .by != null then "This is what the agent on \($on) said at the end of its work: read it for anything left for you, since the agent did not name it." | say
      elif .kind == "job" and .cause == "late" then "Work you agreed to have done regularly has not been done for two of its periods, and nothing has brought it back: it stays undone until somebody looks." | say
      elif .kind == "job" then "The day has come to look whether a piece of regular work is still worth it: your answer keeps it, narrows it or ends it, and until then it goes on." | say
      elif .kind == "question" and .points == null then "The agent on \($on) asks you this, and may not go on until you answer." | say
      elif .kind != "stand" then empty
      elif $c == "hold" then "The watch, the script that starts agents and resumes them, cannot do its work in one place: nothing starts there until this is put right." | say
      elif $c == "promise" and .ticket == "_watch" then "An agent was promised to start on a ticket once another was done, and it will not: that ticket, named above, stands until this is put right or the promise is taken back." | say
      elif .ticket == "_watch" then "The watch, the script that looks after the agents, passes this on to you: it belongs to no ticket, so no agent has it in hand." | say
      elif $c == "message" then "What you said about \($on) may not have reached an agent: until one has it, nobody acts on it." | say
      elif $c == "unseen" then "What was sent to the agent on \($on) (its task, news or your words) may not have reached it: until somebody looks at its screen, nobody knows whether it works on it." | say
      elif $c == "action" then "A step on \($on) that waited for your yes did not simply succeed: it failed, was not run or was cut off, as said below, and nothing runs it again by itself." | say
      elif $c == "closeout" then "The work on \($on) is finished, but its ticket is not closed yet: it stays open until what is named below is settled." | say
      elif $c == "issue" then "The work on \($on) is over, but its issue is still open: to everyone who looks there it is unfinished." | say
      elif $c | IN("start", "again", "begun", "promise") then "An agent was to start on \($on), and it did not, or nobody knows if it did: the ticket may stand until you look, or have a session of yours look." | say
      elif $c | IN("unlocked", "take") then "An agent works on \($on), but the ticket may not be marked as taken: until it is, somebody else may start the same work." | say
      elif $c == "dialog" then "The agent on \($on) waits at a question on its own screen, which only a person can answer: it goes no further until then." | say
      elif $c == "help" then "The agent on \($on) asks for help: it may go no further until you give it, or have a session of yours give it." | say
      elif $c == "unclosed" then "The agent on \($on) has reported and has no pull request, so nothing closes its ticket: it stays open until you, or a session of yours, read the report and close it." | say
      elif $c == "lost" then "The agent on \($on) was cut off before the end, and it was not started again: nobody works on the ticket until you look, or have a session of yours look." | say
      elif $c == "failed" then "The work of the agent on \($on) went wrong: it may have stopped unfinished, or still run with nobody following it, until you look, or have a session of yours look." | say
      elif $c | IN("tool", "idle", "slept") then "The agent on \($on) has gone quiet and may be stuck: if it is, the ticket goes no further until you look, or have a session of yours look." | say
      elif $c | IN("people", "approval", "unapproved", "review", "closed", "ci", "bots") then "Something happened on the pull request of \($on) that may need somebody: the change may wait for that." | say
      else "The watch, the script that looks after the agents, found something about \($on) that it cannot settle by itself: it stays so until you look, or have a session of yours look." | say end;'

# INBOX_TEXT: an item as the person and Orca's `ask` have it (jq -r; $check: a step's check line; $words: words.sh).
INBOX_TEXT="$JQ_SAID$JQ_OPENS$JQ_DESK"'
  def trade_off: . as $l | [capture("^\\s*no\\s+rule\\s*:\\s*(?<a>.*\\S)\\s+vs\\.?\\s+(?<b>\\S.*)$"; "i")][0]
    | if . == null or $words == [] then $l else "no rule: \(.a) vs \(.b)" | say end;
  def line($l; $v): if ($v // "") == "" then empty else "\($l | say): \($v)" end;
  # What the look at a question before it came here found (assistant.sh).
  def looked: .work as $w | if $w == null or $w.outcome == "routed" then empty
    elif $w.outcome == null then "", (if desk_waits then "An agent is looking it through now: nobody has checked it yet." else "NOT LOOKED THROUGH: \($w.failed // $w.last // "it took too long")" end | say)
    else "", (if $w.outcome == "settled" then "Looked through: it is answered already, as below, and waits for your word." else "Looked through: it needs your word." end | say),
      line("Not taken for answered, since"; $w.checked | if . then say else . end), line("Why"; $w.why), line("Against the advice"; $w.against), line("Found"; $w.found), line("Left to decide"; $w.left),
      line("Not sure of"; $w.doubt), ($w.ground[]? | "\("Ground" | say): \(.quote) (\(.from | say))") end;
  .work as $w |
  said_item | .title, "", (opens_of | ., ""), (.text // empty), (line("Left for you"; .left) | "\n" + .), looked,
  (if .advice then "", line("Recommended"; .advice) else empty end),
  (.points // [] | to_entries[] | .key as $n | .value | "", "\($n + 1). \(.question)",
    (.options[] | "   - \(.name)", "     \("loses" | say): \(.loses)", "     \("leans on" | say): \(.leans_on | trade_off)",
      (.name as $o | $w.fell[]? | select(.point == $n + 1 and .option == $o) | "     \("falls away" | say): \(.why)")),
    "   \("Recommended" | say): \(.recommended)",
    (.recommended as $r | $w.answers[]? | select(.point == $n + 1 and ($w.outcome == "settled" or .pick != $r)) | "   \("After looking it through" | say): \(.pick)"), "   \("Unsure" | say): \(.doubt)", "   \("A wrong choice would show" | say): \(.shows)"),
  (if .kind == "step" then "", ("A prepared step, \(.id): it runs once, on your yes, at the HEAD you are shown (crew.sh action-show \(.ticket) \(.id))." | say), "\("Its check" | say): \($check | say)" else empty end),
  "", (if .undoable == null then empty else (if .undoable then "It can be undone afterwards." else "It CANNOT be undone afterwards." end | say) end),
  (if (.depends_on // []) == [] then empty else "\("Rests on" | say): \(.depends_on | join(", "))" end)'

# inbox_text <item json> [<the pairs of words.sh>]: without them in English, as an agent is sent it.
inbox_text() {
  local check=''
  case "$1" in *'"kind":"step"'*) check=$(act_check_line "$(act_meta "$(fact "$1" ticket)" "$(fact "$1" id)")" "$(git -C "$(jq -r .workspace "$(act_meta "$(fact "$1" ticket)" "$(fact "$1" id)")")" rev-parse HEAD 2>/dev/null)") ;; esac
  printf '%s' "$1" | jq -r --arg check "$check" --argjson words "${2:-[]}" "$INBOX_TEXT"
}

# inbox_new <item json, whole>: keep it; kept already: nothing. Exit 1: it could not be kept.
inbox_new() {
  local f; f="$DIR/inbox/$(fact "$1" ticket)/$(fact "$1" id).json"
  [ ! -e "$f" ] || return 0
  printf '%s\n' "$1" | jq -c "$JQ_MESSAGE"'. + {from: from_of, for: for_of}' | inbox_write "$f"
}

# inbox_about <facts json>: {about: the ticket's title}, or {} when it has none.
inbox_about() { printf '%s' "${1:-null}" | jq -c '(.title? // "" | strings | gsub("[[:cntrl:]]+"; " ") | .[:200]) as $t | if $t == "" then {} else {about: $t} end' 2>/dev/null || echo '{}'; }

# inbox_facts <what> <KEY>: the open ticket's facts, asked of no one.
inbox_facts() { keyfile "$2" >/dev/null || exit 2; cmd_get --last "$2" 2>/dev/null || die "$1: no open facts for $2"; }

ASK_FORM='The file, one JSON object, written for someone who has not followed the work:

{"title": "<one line>",
 "opens": "<one plain sentence, the first they read: what this is, and what their answer changes>",
 "text": "<what it is about, from zero>",
 "takes": "minute" or "talk" (a large topic: what a rule means, what to build, a direction),
 "undoable": true (what cannot be undone goes as a prepared step: crew.sh action, then ask <KEY> --action <id>),
 "depends_on": ["<ticket, pull request, file or item it rests on>"] ([]: only its own ticket),
 "points": [{"question": "<what to decide>",
   "rung": "<optional: the id of the kind of decision in the authority list>",
   "options": [{"name": "", "loses": "<what it gives up>", "leans_on": "<the rule it follows, or no rule: <what> vs <what>>"}, …two at least],
   "recommended": "<an option'"'"'s name>",
   "doubt": "<what you are unsure of>",
   "shows": "<how a wrong choice would be noticed>"}]}'
# person_rule: how a worker writes what the person reads; nothing when they named no language, or English.
person_rule() {
  local l help=''; l=$(person_language)
  case "$(printf '%s' "$l" | tr 'A-Z' 'a-z')" in ''|english) return 0 ;; esac
  # Items word for word: inbox_unfiled's, and, with no chat to tell it, pass_mail's (pass.sh).
  help=" A \`worker_done\` that did not succeed, or comes with no pull request or with no report filed before it, reaches
  them word for word: that in $l too."
  ! pass_on || help="$help So does an escalation."
  printf '%s\n' "- Write what the person reads in $l: a question with its options, what each loses, your doubt; what a report leaves
  them; a prepared step's title and text; the first sentence of each (\`opens\`). Plain words: what it is about first, and no internals they did not ask
  about. Left as they are: names, commands, paths, code, quoted words, the keys of the file, \`minute\` and \`talk\`, and
  the form \`no rule: <what> vs <what>\` around words in $l.$help All else you write (tickets, pull requests, commits,
  other messages to agents) stays in the team's language. Their answer may come in any language."
}

cmd_ask() {
  local usage='usage: ask <KEY> <file.json> | ask <KEY> --action <id> | ask --help' key=${1:-} facts it id f n sent text step='' alone=false
  [ "$key" != --help ] || { printf '%s\n\n%s\n' "$usage" "$ASK_FORM"; person_rule; return 0; }
  case $# in 2) ;; 3) [ "$2" = --action ] || die "$usage"; step=$3 ;; *) die "$usage" ;; esac
  need_jq
  inbox_need ask "ask with Orca's own ask"
  facts=$(inbox_facts ask "$key") || exit 2
  [ "$(fact "$facts" asks)" != file ] || alone=true
  if [ -n "$step" ]; then
    id=$step; f=$(act_meta "$key" "$id") || exit 2
    [ -f "$f" ] && jq -e '.item != null' "$f" >/dev/null || die "ask: $key has no action $id with what the person reads of it (crew.sh action $key <script> <file.json>)"
    jq -e '.status == "prepared" and .item.closed == null' "$f" >/dev/null && ! inbox_answered "$key" "$id" || die "ask: $id was answered or run already; prepare a new one if the step is still needed"
    it=$(jq -c '{id, kind: "step", ticket: .key, at: .prepared_at, asked_at} + .item' "$f")
  else
    it=$(inbox_form ask question "$2" "$alone" "$key") && msg_re ask "$key" "$it" || exit 2
    # The same words again after the first was closed (settled, or with its ticket) are a new question.
    n=''
    while id="q-$(event_id "$key$NL$it$n")"; f="$DIR/inbox/$key/$id.json"; [ -f "$f" ] && jq -e '.closed != null and .closed.how != "answered in Orca"' "$f" >/dev/null; do n="$n$NL"; done
    ! inbox_answered "$key" "$id" && { [ ! -f "$f" ] || jq -e '.closed == null' "$f" >/dev/null; } || die "ask: $id was answered already, no one asked: say in the text what is still open"
    # A minute's answer to what can be undone is to sign; all else is talked over.
    [ -f "$f" ] || printf '%s' "$it" | jq -c --arg id "$id" --arg k "$key" --arg r "$(inbox_place "$(facts_root "$facts")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
      {title, text, undoable, depends_on, takes, points: [.points[] | {question, options, recommended, doubt, shows} + (if (.rung | type) == "string" and .rung != "" then {rung} else {} end)]}
      + (if .opens then {opens} else {} end) + (if .re then {re} else {} end)
      + {id: $id, kind: "question", ticket: $k, from: {role: "ticket", id: $k}, for: {role: "person"}, root: $r, at: $at, folder: (if .takes == "minute" and .undoable then "sign" else "talk" end)}' \
      | inbox_write "$f" || die "ask: could not keep the question in $f; no one asked"
    it=$(cat "$f")
  fi
  if [ "$alone" = true ]; then ask_file "$key" "$facts" "$id" "$f" "$it"; return; fi
  # Kept, so it waits for the person whatever Orca does next. For a worker at work Orca's ask returns at once;
  # one that already reported it holds until the answer, which is then in what it prints.
  sent=$(inbox_arrived "$id" | cut -f2)
  [ -n "$step" ] || [ "$sent" != answered ] || die "ask: $id was answered already, no one asked: say in the text what is still open"
  # A step answered in Orca alone still waits (inbox_strays), so it is asked about again.
  if [ "$sent" = answered ] || { [ -z "$sent" ] && [ -z "$(fact "$it" asked_at)" ]; }; then
    text=$(inbox_text "$it")
    orca_call orchestration ask --question "$text$NL${NL}[item $id]"
    oc_ok || [ "$(inbox_arrived "$id" | cut -f2)" = open ] || die "ask: $id is kept, but Orca did not take the question: $(oc_why). Run the same command again: it is asked once"
    printf '%s' "$OC_OUT" | jq -c '.result // empty' 2>/dev/null
  fi
  # The record's lock, for a step: a yes may be written to it meanwhile.
  if [ -n "$step" ]; then act_note "$f" "{\"asked_at\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}"
  else inbox_set "$f" ".asked_at //= \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""; fi || warn "ask: $id was asked, but that could not be noted in $f"
  printf 'asked %s: unless Orca printed the answer above, end your turn once nothing is left that does not depend on it; the answer wakes you\n' "$id"
}

# ask_file <KEY> <facts> <id> <its file> <item json>: asked as a file alone. The mark is what makes it an open
# question to every reader (inbox_merge), so it is written before anyone is told.
ask_file() {
  local text add work=null
  text=$(inbox_text "$5")
  if [ -z "$(fact "$5" by_file)" ]; then
    # With the assistant on it is worked through first, and comes to the person after (assistant.sh).
    case "$4" in "$DIR"/actions/*) ;; *) ! desk_on || work="{\"since\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}" ;; esac
    add=$(jq -nc --argjson w "$work" --arg d "$(fact "$2" dispatch)" --arg t "$text$NL${NL}[item $3]" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{by_file: true, asker: $d, asked_at: $at, asked_text: $t} + (if $w then {work: $w} else {} end)')
    case "$4" in
      "$DIR"/actions/*) act_note "$4" "$(jq -c --argjson a "$add" '{asked_at: $a.asked_at, item: (.item + $a)}' "$4")" ;;
      *) inbox_set "$4" ". + $add" ;;
    esac || die "ask: $3 could not be marked as asked in $4; run the same command again"
  fi
  case "$4" in "$DIR"/actions/*) ;; *) if desk_held | grep -xF -- "$3" >/dev/null; then
    desk_start "$1" "$3"
    printf 'asked %s: a fresh agent looks it through first, some minutes. You then hear that a work under way has it in hand, or it goes to the person, and their answer wakes you. End your turn once nothing is left that does not depend on it\n' "$3"
    return
  fi ;; esac
  ask_tell "$1" "$2" "$3" "$(fact "$5" title)" "$text" || warn "ask: $3 waits for the person, but its coordinator could not be told of it"
  printf 'asked %s: it waits for the person as a file, and any session of theirs can answer it. End your turn once nothing is left that does not depend on it; the answer wakes you\n' "$3"
}

# inbox_arrived <id>: the newest question in Orca about the item: its id and `open`, or `answered` there; nothing
# when there is none, or none can be read.
inbox_arrived() {
  ev_mail | jq -r --arg i "$1" "$JQ_ANSWER$JQ_ITEM"'. as $m | map(select((.type == "question" or .type == "decision_gate") and (.body | item_of) == $i))
    | sort_by(.created_at) | last // empty | . as $q | "\(.id)\t\(if any($m[]; answers($q)) then "answered" else "open" end)"' 2>/dev/null
}

cmd_inbox() {
  local root='' count='' mine='' silent='' sub=${1:-}
  need_jq
  case "$sub" in
    report|show|answer|did|undone|done|move|seen|settled|sweep|thread|overdue) shift; inbox_need inbox; "inbox_cmd_$sub" "$@"; return ;;
  esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --count) count=1; shift ;;
      --for-person) mine=1; shift ;;
      --root) root=${2:-}; [ -d "$root" ] || die "inbox: not a directory: '$root'"; shift 2 ;;
      *) die "usage: inbox [--count] [--for-person] [--root <dir>] | show [--for-person] <id> | answer <id> [--head <sha> | --again | --add] <reply-file> | thread [--for-person] <id>|<KEY> | did <KEY> <file.json> | undone <id> '<how>' [--not-done] | done [--since <when>] [--all] | move <id> talk|sign | seen <id> | settled <id> '<how>' | overdue | report <KEY> <file.json>" ;;
    esac
  done
  if [ -n "$count" ]; then inbox_on || return 0; else inbox_need inbox; fi
  root=$(inbox_place "${root:-$PWD}")
  # An item whose place is not known is shown in every one, never hidden.
  # A watch that stopped looking says nothing by itself (pass.sh).
  ! pass_on || silent=$(pass_silent)
  if [ -n "$mine" ]; then words_load; else WORDS='[]'; fi
  if [ -n "$count" ]; then
    inbox_open | jq -rs --arg r "$root" --arg s "$silent" --argjson words "$WORDS" "$JQ_SAY$JQ_DESK"'map(select((.root == $r or (.root // "") == "") and (desk_waits | not)))
      | [(map(select(.folder | IN("talk", "stand", "week") | not)) | length | select(. > 0) | "\(.) \("sign" | say)"), (map(select(.folder == "talk")) | length | select(. > 0) | "\(.) \("talk" | say)"),
         (map(select(.folder == "stand")) | length | select(. > 0) | "\(.) \("stuck" | say)"),
         (map(select(.folder == "week")) | select(length > 0) | "week" | say), ($s | select(. != "") | say)]
      | select(length > 0) | "📥 \(join(" "))"'
    return
  fi
  od_load || :
  [ -z "$silent" ] || printf '%s: nothing starts, resumes or is noticed until it looks again (/hi-crew:setup checks it)\n' "$silent" | said_lines
  inbox_open | jq -c --arg r "$root" "$JQ_DESK"'select((.root == $r or (.root // "") == "") and (desk_waits | not))' | inbox_full | jq -rs --argjson words "$WORDS" --arg mine "$mine" "$JQ_SAID$JQ_OPENS"'
    def part($n; $f): [.[] | select((.folder | if IN("talk", "stand", "week") then . else "sign" end) == $f)] | sort_by(.at)
      | if length == 0 then empty else "\($n | say) (\(length))", (.[] | said_item | "  \(.id)  \(.at[:16] | sub("T"; " "))  \(.kind | say)\(if .ticket then "  " + .ticket else "" end)  \(.title | gsub("[[:cntrl:]]+"; " "))"
          + (if .work.outcome == "settled" then "  → \([.work.answers[].pick] | join("; "))" else "" end)
          + (if (.root // "") == "" then "  \("(of no known place of work)" | say)" else "" end), (select($mine != "") | opens_of | "      \(gsub("[[:cntrl:]]+"; " "))")) end;
    if length == 0 then "nothing waits" | say else part("to sign"; "sign"), part("to talk over"; "talk"), part("stands still"; "stand"), part("once a week"; "week") end'
  printf '\n%s\n' "$(overdue_line)"
}

# inbox_file <what> <id>: the file that holds that item.
inbox_file() {
  local f
  case "$2" in ''|*[!A-Za-z0-9_-]*) die "$1: bad item id: '$2'" ;; esac
  for f in "$DIR"/inbox/*/"$2.json" "$DIR"/inbox/.findings/"$2.json" "$DIR"/inbox/.week/"$2.json" "$DIR"/inbox/.entries/"$2.json" "${DIR%/crew}"/jobs/asks/"$2.json" "$DIR"/actions/*/"$2.json"; do
    [ ! -f "$f" ] || { printf '%s\n' "$f"; return 0; }
  done
  die "$1: no item $2 (crew.sh inbox)"
}
# inbox_item <what> <id>: that item while it waits; dies once it does not.
inbox_item() {
  inbox_file "$1" "$2" >/dev/null || exit 2
  local it; it=$(inbox_open | jq -c --arg i "$2" 'select(.id == $i)'); [ -n "$it" ] || die "$1: $2 waits for no answer any more"
  [ "$1" = 'inbox show' ] || [ "$(fact "$it" kind)" != unread ] || die "$1: $2 $(fact "$it" title)"
  printf '%s\n' "$it"
}

inbox_cmd_show() {
  local it k id
  if [ "${1:-}" = --for-person ]; then shift; words_load; else WORDS='[]'; fi
  [ $# -eq 1 ] || die 'usage: inbox show [--for-person] <id>'
  it=$(inbox_item 'inbox show' "$1") || exit 2
  it=$(printf '%s\n' "$it" | inbox_full); [ -n "$it" ] || die "inbox show: $1 no longer holds"
  k=$(fact "$it" ticket); id=$1
  if [ "$(fact "$it" kind)" = sheet ]; then
    k=$(bash "$HERE/weekly.sh" sheet "$(fact "$it" root)") || exit 2; printf '%s\n' "$k" | said_lines
    printf '\n---\neach line has its own yes or no: crew.sh weekly answer <line> yes|no '"'<their words>'"'. All of a line: crew.sh weekly show <line>. What is left unanswered goes with the next sheet\n' | said_lines
    return
  fi
  inbox_text "$it" "$WORDS"
  { printf '\n---\n%s, %s, since %s\n' "$(fact "$it" kind)${k:+ of $k}" "$(case "$(fact "$it" folder)" in (talk) echo 'to talk over' ;; (stand) echo 'stands still' ;; (*) echo 'to sign' ;; esac)" "$(fact "$it" at)"
  case "$(fact "$it" kind)" in
    stand) printf 'where: %s\nlook into it first, then say what you would do. It goes away by itself once its cause is gone; once the person has it in hand: crew.sh inbox seen %s\n' "$(fact "$it" where)" "$id" ;;
    question) printf 'answer: crew.sh inbox answer %s <reply-file>\n' "$id" ;;
    step) printf 'answer: crew.sh action-show %s %s, then on a yes crew.sh inbox answer %s --head <the HEAD shown> <reply-file>; on a no the same without --head\n' "$k" "$id" "$id" ;;
    report) printf 'once the person has read it: crew.sh inbox seen %s; when they have words for it: crew.sh inbox answer %s <reply-file>\n' "$id" "$id" ;;
    job) if [ "$(fact "$it" cause)" = late ]; then printf 'look into it first, then say what you would do. It goes away by itself once the result is there; once the person has it in hand: crew.sh inbox seen %s\n' "$id"
      else printf 'answer: crew.sh inbox answer %s <reply-file>, {"answer": "keep", "narrow" or "drop", "reply": "<their words>"}\n' "$id"; fi ;;
    entry) printf 'answer: crew.sh inbox answer %s <reply-file>, {"answer": "done", "drop" or "keep", "reply": "<their words>"}%s\n' "$id" \
      "$([ "$(fact "$it" several)" != true ] || printf '; "keep": ["<an id>"] beside it names those that stay')" ;;
    finding) printf 'answer: crew.sh inbox answer %s <reply-file>, {"answer": "yes" or "no", "reply": "<their words>"}\n' "$id" ;;
  esac; } | said_lines
}

inbox_cmd_move() {
  local f
  local it
  [ $# -eq 2 ] && { [ "$2" = talk ] || [ "$2" = sign ]; } || die 'usage: inbox move <id> talk|sign'
  it=$(inbox_item 'inbox move' "$1") || exit 2
  [ "$(fact "$it" folder)" != stand ] || die "inbox move: $1 is what stands still, not something to sign or talk over (crew.sh inbox show $1)"
  [ "$(fact "$it" kind)" != sheet ] || die "inbox move: $1 is the weekly sheet, which has a folder of its own"
  f=$(inbox_file 'inbox move' "$1") || exit 2
  case "$f" in
    "$DIR"/actions/*) act_note "$f" "$(jq -c --arg f "$2" '{item: (.item + {folder: $f})}' "$f")" ;;
    *) inbox_set "$f" ".folder = \"$2\"" ;;
  esac || die "inbox move: could not write $f"
}

inbox_cmd_seen() {
  local it
  [ $# -eq 1 ] || die 'usage: inbox seen <id>'
  it=$(inbox_item 'inbox seen' "$1") || exit 2
  case "$(fact "$it" kind) $(fact "$it" cause)" in 'report '*|'stand '*|'job late') ;; *) false ;; esac || die "inbox seen: $1 is a $(fact "$it" kind): it waits for an answer (crew.sh inbox show $1)"
  inbox_close "$(inbox_file 'inbox seen' "$1")" seen || die "inbox seen: could not close $1"
}

inbox_cmd_settled() {
  local it f
  [ $# -eq 2 ] && [ -n "$2" ] || die "usage: inbox settled <id> '<how>'"
  it=$(inbox_item 'inbox settled' "$1") || exit 2
  f=$(inbox_file 'inbox settled' "$1") || exit 2
  case "$(fact "$it" kind)" in
    question) inbox_close "$f" "$2" && inbox_set "$f" '.closed.settled = true' ;;
    step) act_lock "$f" || die "inbox settled: $1 is being run"
      # Never over a yes given since.
      [ "$(jq -r .status "$f")" = prepared ] && act_set "$f" "$(jq -nc --arg r "$2" '{status: "settled", reason: $r}')"
      it=$?; act_unlock "$f"; [ "$it" -eq 0 ] ;;
    *) die "inbox settled: $1 is a $(fact "$it" kind) (crew.sh inbox show $1 says what answers it)" ;;
  esac || die "inbox settled: could not close $1"
}

# inbox_close <file> <how>
inbox_close() {
  local out; out=$(jq -c --arg h "$2" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '.closed = {at: $at, how: $h}' "$1") && printf '%s\n' "$out" | inbox_write "$1"
}

# inbox_ticket_closed <KEY>: its questions, prepared steps and what stood still are settled with it. Its reports
# wait on, and so do its issue left open (pass.sh) and what no worker of it was told (message.sh).
inbox_ticket_closed() {
  local f
  for f in "$DIR/inbox/$1"/*.json; do
    [ -f "$f" ] && jq -e '(.kind == "question" or (.kind == "stand" and (.cause | startswith("issue ") or startswith("message ") | not))) and .closed == null' "$f" >/dev/null 2>&1 && inbox_close "$f" 'the ticket was closed'
  done
  for f in "$(act_dir "$1")"/*.json; do
    [ -f "$f" ] && jq -e '.status == "prepared" and .item != null and .item.closed == null' "$f" >/dev/null 2>&1 \
      && act_note "$f" "$(jq -c --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{item: (.item + {closed: {at: $at, how: "the ticket was closed"}})}' "$f")"
  done
  return 0
}

inbox_cmd_report() {
  local it facts d id
  [ $# -eq 2 ] || die 'usage: inbox report <KEY> <file.json>'
  facts=$(inbox_facts 'inbox report' "$1") || exit 2
  it=$(inbox_form 'inbox report' report "$2" false "$1") && msg_re 'inbox report' "$1" "$it" || exit 2
  d=$(worker_dispatch "$facts" </dev/null) || d=$(fact "$facts" dispatch)
  id="r-$(event_id "$1$NL$d$NL$it")"
  it=$(printf '%s' "$it" | jq -c --arg id "$id" --arg k "$1" --arg d "$d" --arg r "$(inbox_place "$(facts_root "$facts")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {title: (.title // ""), text: (.text // ""), left, undoable, depends_on: (.depends_on // []), id: $id, kind: "report", ticket: $k, dispatch: $d, root: $r, at: $at, folder: "sign"}
    + (if .opens then {opens} else {} end) + (if .re then {re} else {} end)
    + (if .left | test("\\S") then {} else {closed: {at: $at, how: "nothing left"}} end)')
  inbox_new "$it" || die "inbox report: could not keep it in $DIR/inbox/$1"
  printf 'kept %s\n' "$id"
}

# inbox_unfiled <facts json> <dispatch> <its worker_done: {subject, body}>: a report whose worker did not say
# what it leaves for the person is an item whole: no script can tell what in it is theirs, and Orca keeps only its
# last messages. A second report of the same worker is a second item. Nothing when the worker did, or when the
# text is gone from Orca (body null) and an item has it. Exit 1: it could not be kept.
inbox_unfiled() {
  local f k gone; k=$(fact "$1" key)
  gone=$(printf '%s' "$3" | jq '.body == null') || return 1
  for f in "$DIR/inbox/$k"/r-*.json; do
    [ ! -f "$f" ] || ! jq -e --arg d "$2" --argjson gone "$gone" '.dispatch == $d and (.by == null or ($gone and .by == "watch"))' "$f" >/dev/null 2>&1 || return 0
  done
  inbox_new "$(printf '%s' "$3" | jq -c --arg id "r-$(event_id "$k${NL}unfiled $2$NL$(printf '%s' "$3" | jq -r '.subject, .body // ""')")" --arg k "$k" --arg d "$2" --arg p "$(fact "$1" pr)" --argjson about "$(inbox_about "$1")" \
    --arg r "$(inbox_place "$(facts_root "$1")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {id: $id, kind: "report", by: "watch", ticket: $k} + $about + { dispatch: $d, root: $r, at: $at, folder: "sign", depends_on: ([$p] - [""]),
     title: ("reported: \(.subject)" | gsub("[[:cntrl:]]+"; " ")), text: "Its worker did not say what it leaves for you, so this is its whole report.", left: (if (.body // "") == "" then .subject else .body end)}')"
}

# inbox_closeout <report>: the close-out's part, in closeout_one's variables: the worker's report outlives the
# ticket, and a workspace that stays is the person's too. Exit 1: it could not be kept.
inbox_closeout() {
  inbox_on || return 0
  inbox_unfiled "$t" "$d" "$1" || return 1
  case "$PLACE" in *' stays: '*) ;; *) return 0 ;; esac
  inbox_new "$(jq -nc --arg id "r-$(event_id "$key${NL}closeout $d0")" --arg k "$key" --arg d "$d" --arg p "$pr" --arg s "$SAYS" --arg w "$PLACE" --argjson about "$(inbox_about "$t")" \
    --arg r "$(inbox_place "$(facts_root "$t")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {id: $id, kind: "report", by: "close-out", ticket: $k} + $about + { dispatch: $d, root: $r, at: $at, folder: "sign", undoable: true, depends_on: ([$p] - [""]),
     title: (if $p == "" then "finished, but its workspace stays" else "merged, but its workspace stays" end),
     text: "The watch closed the ticket out \(if $p == "" then "with no pull request" else "after its merge" end): \($s).", left: $w}')"
}

# inbox_finding <finding json>: a finding the watch brings to the person today gets its file: where it belongs
# (the place of its goal's tickets; none: unknown, shown everywhere).
inbox_finding() {
  local id g root f
  id=$(fact "$1" finding); g=$(fact "$1" goal); f="$DIR/inbox/.findings/$id.json"
  [ ! -e "$f" ] || return 0
  root=$(cmd_list --last | jq -r --arg g "${g:-inbox}" 'select((.parent // "inbox") == $g) | .root // empty' | sed -n 1p)
  [ -z "$root" ] || root=$(inbox_place "$root")
  jq -nc --arg id "$id" --arg r "$root" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{id: $id, kind: "finding", root: $r, at: $at, folder: "sign"}' | inbox_write "$f"
}

# sweep: the watch's part, at each look: a finding that no longer holds loses its file, a question
# or a report sent through Orca alone is listed all the same.
inbox_cmd_sweep() {
  local f id open msgs
  set -- "$DIR"/inbox/.findings/*.json
  if [ -f "$1" ] && open=$(bash "$HERE/findings.sh" list --open); then
    open="$NL$(printf '%s\n' "$open" | jq -r .finding)$NL"
    for f in "$@"; do id=${f##*/}; case "$open" in *"$NL${id%.json}$NL"*) ;; *) rm -f "$f" ;; esac; done
  fi
  if msgs=$(inbox) && [ -n "$msgs" ]; then inbox_strays "$msgs"; fi
}

# inbox_strays <messages>: what the tickets' workers sent through Orca alone: a question no one answered that
# names no item, and a report they filed nothing of. A question answered there, with no relay, is closed; a step
# is not, since no script can tell a yes there from a no: it waits for a relay, or for `settled`. The
# worker is the recorded one or, when a round was sent by hand, the one worker_dispatch finds.
inbox_strays() {
  local t key d now q id f
  cmd_list --last | while IFS= read -r t; do
    key=$(fact "$t" key); d=$(fact "$t" dispatch); now=$(worker_dispatch "$t" </dev/null) || now=$d
    [ -n "$d$now" ] || continue
    printf '%s' "$1" | jq -c --arg d "$d" --arg now "$now" "$JQ_ANSWER$JQ_ITEM"'. as $m | sort_by(.created_at)[]
        | select(.item_ticket == null and (.type == "question" or .type == "decision_gate") and (.dispatch // "") != "" and (.dispatch == $d or .dispatch == $now))
        | . as $q | . + {item: (.body | item_of), answered: any($m[]; answers($q))}' \
      | while IFS= read -r q; do
        id=$(fact "$q" item); [ -n "$id" ] || id="o-$(fact "$q" id)"
        if [ "$(fact "$q" answered)" = true ]; then
          f="$DIR/inbox/$key/$id.json"
          [ ! -f "$f" ] || ! jq -e '.closed == null' "$f" >/dev/null || inbox_close "$f" 'answered in Orca'
          continue
        fi
        [ -z "$(fact "$q" item)" ] && [ ! -e "$DIR/inbox/$key/$id.json" ] && ! inbox_answered "$key" "$(fact "$q" id)" \
          && dispatch_live "$(fact "$q" dispatch)" </dev/null || continue
        inbox_new "$(printf '%s' "$q" | jq -c --arg id "$id" --arg k "$key" --argjson about "$(inbox_about "$t")" --arg r "$(inbox_place "$(facts_root "$t")")" '(.body // .subject // "") as $b
          | {id: $id, kind: "question", ask: .id, ticket: $k} + $about + { root: $r, at: .created_at, folder: "talk", title: ($b | split("\n") | map(select(test("\\S"))) | first // "a question" | .[:200]),
             text: "\($b)\n\n(Asked through Orca alone: its worker did not say whether it can be undone, nor what it rests on.)"}')" </dev/null \
          || warn "inbox: $key: a question could not be kept"
      done
    # A task's worker (a review) reports to the session that started it, as its guide says.
    [ "$(printf '%s' "$t" | jq -r '.worker_kind // "ticket"')" = ticket ] || continue
    q=$(printf '%s' "$1" | jq -c --arg d "$d" --arg now "$now" '[.[] | select(.type == "worker_done" and (.dispatch // "") != "" and (.dispatch == $d or .dispatch == $now))]
      | max_by(.created_at) | select(. != null) | {subject: (.subject // ""), body: (.body // ""), dispatch}')
    [ -z "$q" ] || inbox_unfiled "$t" "$(fact "$q" dispatch)" "$q"</dev/null || warn "inbox: $key: its report could not be kept"
  done
}
