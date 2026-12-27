#!/usr/bin/env bash
# turns.sh: quiet sessions give the person's corrections to the log and loose ends to the register.
# The model is a fake `claude` on PATH that records what it was given and prints a canned reply in
# the shape `claude -p --output-format json` has; everything else is the real script.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
L="$HERE/../lib"; TU="$L/turns.sh"; R="$L/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/config.json" XDG_CONFIG_HOME="$T/xdg" HI_MEET_DIRS="$T/claude"
unset CLAUDE_CONFIG_DIR HI_THREADS_INNER HI_NOW HIGHNESS_NOW
P="$T/claude/projects/-work-app"; mkdir -p "$P" "$T/bin" "$T/calls"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# $FAKE_REPLY: the model's text; $FAKE_REPLY.down: an outage, as a usage limit looks.
cat >"$T/bin/claude" <<'EOF'
#!/usr/bin/env bash
n=$(ls "$FAKE_CALLS" | grep -c 'in$')
cat >"$FAKE_CALLS/$n.in"; printf '%s\n' "$*" >"$FAKE_CALLS/$n.args"
if [ -f "$FAKE_REPLY.down" ]; then echo '{"type":"result","is_error":true,"result":"usage limit reached"}'; exit 1; fi
jq -Rsc '{type: "result", is_error: false, result: ., total_cost_usd: 0.01}' "$FAKE_REPLY"
EOF
chmod +x "$T/bin/claude"
export PATH="$T/bin:$PATH" FAKE_CALLS="$T/calls" FAKE_REPLY="$T/reply"
calls() { ls "$T/calls" | grep -c 'in$'; }
last() { cat "$T/calls/$(($(calls) - 1)).in"; }
reply() { printf '%s\n' "$1" >"$T/reply"; }
NONE='{"feedback":[],"loose_ends":[],"refs":[]}'
on() { printf '{"turns":{"enabled":true%s}}\n' "${1:-}" >"$HIGHNESS_CONFIG"; }
fb() { bash "$R" log read --kind feedback | jq -c "$1"; }
items() { bash "$R" list --kind pointer | jq -rs "$1"; }
reports() { bash "$R" log read --entry turns --kind report | jq -rs "$1"; }

# Transcript lines. Times are relative to now: the reader starts from the time it was turned on.
ago() { jq -nr --argjson m "$1" 'now - $m * 60 | floor | todate | sub("Z$"; ".250Z")'; }
u() { jq -nc --arg t "$2" --arg at "$(ago "$1")" --arg e "${3:-cli}" --arg o "${4:-human}" \
  '{type: "user", entrypoint: $e, cwd: "/work/app", timestamp: $at, origin: {kind: $o}, message: {role: "user", content: $t}}'; }
a() { jq -nc --arg t "$2" --arg at "$(ago "$1")" '{type: "assistant", cwd: "/work/app", timestamp: $at, message: {content: [{type: "text", text: $t}]}}'; }
rej() { jq -nc --arg t "$2" --arg at "$(ago "$1")" '{type: "user", cwd: "/work/app", timestamp: $at, message: {content: [{type: "tool_result", tool_use_id: "x",
  content: ("The user doesn'"'"'t want to proceed with this tool use. The tool use was rejected. To tell you how to proceed, the user said:\n" + $t)}]}}'; }
quiet() { touch -t "$(jq -nr --argjson m "${2:-60}" 'now - $m * 60 | strflocaltime("%Y%m%d%H%M.%S")')" "$P/$1.jsonl"; }
since() { mkdir -p "$T/state/turns"; jq -nr --argjson m "$1" 'now - $m * 60 | floor | todate' >"$T/state/turns/since"; }

echo '--- off'
{ u 90 'no, never push to main'; a 89 'Sorry.'; } >"$P/s1.jsonl"; quiet s1
reply "$NONE"
bash "$TU" run; check 'off: no model call' "$(calls)" 0
check 'off: nothing in the register' "$([ -e "$T/state/turns/since" ] && echo yes || echo no)" no
bash "$TU" rescan --days 3 >/dev/null 2>&1; check 'off: rescan refuses' "$?|$(calls)" '2|0'

echo '--- turned on: from now'
on; bash "$TU" run
check 'what was said before is not read' "$(calls)" 0
check 'the run is a recurring job' "$(bash "$R" get turns | jq -r '.kind + " " + .due')" 'recurring-job 1d'
check 'and reported' "$(reports '.[0].result + " " + .[0].confirmed_by')" 'exit 0 exit'

echo '--- a correction and a loose end'
since 100
bash "$L/goal.sh" open docs '{"title":"Better docs","done_criterion":"read once"}'
{ u 90 'no,  never push to main'; a 89 'Sorry. I still need to add the test.'
  u 88 ' You have 1 orchestration message. Run it'; u 87 'CI is red' cli task-notification
  rej 86 'use the Edit tool'; u 85 'see <pasted_content id="1">PASTED always use tabs</pasted_content> ok'; } >"$P/s1.jsonl"; quiet s1
reply 'Here: {"feedback":[{"n":1,"quote":"never push to main","tag":"working-with-him"},{"n":2,"quote":"use the Edit tool","tag":"highness"},
 {"n":3,"quote":"always use tabs","tag":"highness"},{"n":9,"quote":"orchestration message","tag":"highness"},{"n":1,"quote":"never push","tag":"other"}],
 "loose_ends":[{"title":"Add the login test","ends":7,"promised":"2027-02-30","goal":null,"refs":["acme/app#12","not a ref"]},{"title":"Rewrite the intro","goal":"docs","refs":[],"ends":"The intro is  one page","promised":"2027-02-28"},{"title":"Lost","goal":"nope"}],"refs":["acme/app#12"]}'
bash "$R" add begun-app-1 '{"kind":"pointer","parent":"inbox","source":"trace","title":"app, branch zebra"}'
bash "$TU" run; bash "$R" remove begun-app-1
check 'what would show it is done, and a date of its own when it is one' "$(items 'sort_by(.title) | map([.title, .ends, .promised]) | tojson')" '[["Add the login test",null,null],["Lost",null,null],["Rewrite the intro","The intro is one page","2027-02-28"]]'
check 'one model call' "$(calls)" 1
check 'begun work found in the clones is not among the open work it reads' "$(last | grep -c zebra)" 0
check 'the person'"'"'s turn is numbered' "$(last | grep -c '^\[USER #1\] no, never push to main$')" 1
check 'a typed relay is a program'"'"'s' "$(last | grep -c '^\[PROGRAM\] You have 1 orch')" 1
check 'pasted text is not the person'"'"'s' "$(last | grep '^\[USER #3\]')" '[USER #3] see ok'
check 'the live goals are shown' "$(last | grep -c '"id":"docs"')" 1
check 'no tools, hooks or saved session' "$(grep -c -- '--no-session-persistence --tools  --strict-mcp-config --settings {"disableAllHooks":true}' "$T/calls/0.args")" 1
check 'only the person'"'"'s own words reach the log, the whole turn when misquoted' "$(fb '[.text, .tag, .session, .cwd]' | tr '\n' ' ')" \
  '["never push to main","working-with-him","s1","/work/app"] ["use the Edit tool","highness","s1","/work/app"] ["see ok","highness","s1","/work/app"] '
check 'at the time they were said' "$(fb '.at' | head -1 | tr -d '"')" "$(head -1 "$P/s1.jsonl" | jq -r '.timestamp | sub("\\.250"; "")')"
check 'loose ends: under the goal, else the inbox' "$(items 'map(.parent + ":" + .title) | sort | join(",")')" 'docs:Rewrite the intro,inbox:Add the login test,inbox:Lost'
check 'with session, cwd and only real refs' "$(items '.[] | select(.title == "Add the login test") | [.session, .cwd, .refs[]] | join(" ")')" 's1 /work/app acme/app#12'
bash "$TU" run
check 'a second run adds nothing' "$(calls)|$(fb . | wc -l | tr -d ' ')|$(items length)" '1|3|3'
check 'nobody owes a report on a loose end; undecided it still rises from the inbox' \
  "$(HIGHNESS_NOW=$(jq -nr 'now + 864000 | floor | todate') bash "$R" rises | jq -rs 'map(select(.kind == "pointer") | .title + " " + (.why | join("+"))) | sort | join(",")')" 'Add the login test undecided,Lost undecided'

echo '--- only what is new; an open item is not added twice'
{ a 40 'done'; u 39 'and the second thing'; } >>"$P/s1.jsonl"; quiet s1 5
bash "$TU" run; check 'a session not quiet yet waits' "$(calls)" 1
quiet s1 31
reply '{"feedback":[],"loose_ends":[{"title":"add the  login test!"}],"refs":[]}'
bash "$TU" run
check 'only the new part is read' "$(calls)|$(last | grep -c 'never push')|$(last | grep -c 'second thing')" '2|0|1'
check 'the open items are shown' "$(last | grep -c '"title":"Rewrite the intro"')" 1
check 'a duplicate of an open item is not added' "$(items length)" 3

echo '--- refs: in full, and none that has landed'
# An umbrella of two clones, and a gh that knows: api#7 closed, api#9 merged, the rest open.
cat >"$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in *issues/7) s='{"state":"closed"}' ;; *issues/9) s='{"state":"closed","pull_request":{"merged_at":"2026-01-01T00:00:00Z"}}' ;; *) s='{"state":"open"}' ;; esac
echo "$s"
EOF
chmod +x "$T/bin/gh"
mkdir -p "$T/um/api" "$T/um/web"
printf 'api https://github.com/acme/api\nweb https://github.com/acme/web\n' >"$T/um/repos.txt"
git init -q "$T/um"; git -C "$T/um" remote add origin git@github.com:acme/um.git
for i in api web; do git init -q "$T/um/$i"; git -C "$T/um/$i" remote add origin "https://github.com/acme/$i.git"; done
um() { u "$2" "$3" | jq -c --arg d "$T/um" '.cwd = $d' >"$P/$1.jsonl"; quiet "$1" 45; }
um r1 50 'later then'
reply '{"feedback":[],"loose_ends":[{"title":"api#3: decide","refs":["api#3"]},{"title":"after api#7 look at web#4","refs":["api#7","web-4"]},
 {"title":"check the deploy of api#9","refs":["api#9"]},{"title":"nowhere#5: look","refs":["nowhere#5"]},{"title":"AB-3: ask","refs":["AB-3"]}],"refs":[]}'
bash "$TU" run
refs_of() { items ".[] | select(.title == \"$1\") | .refs // [] | join(\" \")"; }
check 'a short name is kept in full, so the live check can read it' "$(refs_of 'api#3: decide')" 'acme/api#3'
check 'a closed ref is left out, a key named after a clone is its issue' "$(refs_of 'after api#7 look at web#4')" 'acme/web#4'
check 'work named after a merged PR carries no ref: the live check must not finish it' "$(refs_of 'check the deploy of api#9')" ''
check 'a short name that is no clone'"'"'s is left out' "$(refs_of 'nowhere#5: look')" ''
check 'another tracker'"'"'s key stays' "$(refs_of 'AB-3: ask')" 'AB-3'
check 'the checkout it was said in is kept' "$(items '.[] | select(.title == "AB-3: ask") | .clone')" "$T/um"
for i in $(items '.[] | select(.session == "r1") | .id'); do bash "$R" remove "$i"; done; rm -f "$P/r1.jsonl" "$T"/calls/2.*

echo '--- contradictions: a plan or a decision still in force, against what was said and done since'
bash "$L/goal.sh" open build '{"title":"Build","done_criterion":"works","plan":"First the parser,\nthen the editor."}'
bash "$L/goal.sh" open aside '{"title":"Aside","done_criterion":"x","plan":"A parked plan"}'; bash "$L/goal.sh" park aside
for i in build aside; do jq -c --arg at "$(ago 300 | sed 's/\.250Z/Z/')" '.created_at = $at | .updated_at = $at' "$T/state/register/$i.json" >"$T/x" && cp "$T/x" "$T/state/register/$i.json"; done
bash "$R" log append "$(jq -nc --arg at "$(ago 200 | sed 's/\.250Z/Z/')" '{kind: "decision", crew: "choice", entry: "A-1", key: "A-1", ask: "q", at: $at, question: "Which store?", picked: "one file per entry", took: "option", reply: "files please"}')"
{ u 50 'let us do the editor before the parser'; a 49 'I moved the store to a database.'
  u 48 'CI says the parser is dropped' cli task-notification; } >"$P/c1.jsonl"; quiet c1 45
reply '{"feedback":[],"loose_ends":[],"refs":[],"contradictions":[
 {"said":"the editor before  the parser","goal":"build","decision":null,"stands":"First the parser, then the editor.","what":"the work does the editor first, the plan the parser; token=abcdefgh1234","fix":"plan: first the editor"},
 {"said":"moved the store to a database","goal":null,"decision":"D1","stands":"one file per entry","what":"the store is a database now","fix":"note on A-1: replaced"},
 {"said":"the editor comes last of all","goal":"build","decision":null,"stands":"then the editor.","what":"words no one said","fix":"x"},
 {"said":"the parser is dropped","goal":"build","decision":null,"stands":"then the editor.","what":"only a program said it","fix":"x"},
 {"said":"moved the store to a database","goal":"build","decision":null,"stands":"the plan says nothing of it","what":"not in the plan","fix":"x"},
 {"said":"moved the store","goal":null,"decision":"D7","stands":"one file per entry","what":"no such decision","fix":"x"},
 {"said":"moved","goal":"aside","decision":null,"stands":"A parked plan","what":"too short","fix":"x"}, "junk", {"said":7}]}'
bash "$TU" run
FI="$L/findings.sh"
check 'the plan of a goal at work is shown, a parked one'"'"'s is not' "$(last | grep -c '"plan":"First the parser')|$(last | grep -c 'A parked plan')" '1|0'
check 'the decision is shown under a number' "$(last | grep -c '"n":"D1".*one file per entry')" 1
check 'kept: only what is quoted from both sides, secrets masked' "$(bash "$FI" list --open | jq -r '[.type, .goal, .what, .session] | join("|")' | sort)" \
  "$(printf 'decision|inbox|the store is a database now|c1\nplan|build|the work does the editor first, the plan the parser; token=***|c1')"
check 'whose words, and when' "$(bash "$R" log read --kind report | jq -r 'select(.crew == "finding" and .type == "plan") | .by + " " + .said_at')" "person $(head -1 "$P/c1.jsonl" | jq -r .timestamp)"
check 'what came of the call says how many' "$(tail -1 "$T/state/turns/parts.jsonl" | jq -c '[.findings, .loose_ends]')" '[2,0]'
bash "$FI" answer "$(bash "$FI" list --open | jq -r 'select(.type == "plan") | .finding')" no
{ u 40 'and on we go'; } >>"$P/c1.jsonl"; quiet c1 35
for bad in '"contradictions":"none"' '"contradictions":null' '"x":1'; do
  reply "{\"feedback\":[],\"loose_ends\":[],\"refs\":[],$bad}"; u 40 'more' >>"$P/c1.jsonl"; quiet c1 35; bash "$TU" run
  check "a reply with $bad is still a reply" "$(tail -1 "$T/state/turns/parts.jsonl" | jq -c '[.findings, .error]')" '[0,null]'
done
check 'the known ones are shown, with the answer' "$(last | sed -n '/^FINDINGS:/,/^SESSION:/p' | grep -c '"answer":"no"')|$(last | sed -n '/^FINDINGS:/,/^SESSION:/p' | grep -c 'database now')" '1|1'
rm -f "$P/c1.jsonl" "$T"/calls/2.* "$T"/calls/3.* "$T"/calls/4.* "$T"/calls/5.*

echo '--- which sessions'
reply "$NONE"
u 50 'headless' sdk-cli >"$P/h.jsonl"; quiet h 45
{ u 50 'Please carry out this task from my Orca coordinator by following the brief'; a 49 'Done.'
  # What Orca and the hi-crew scripts type into a worker, and a file it read that quotes a refusal.
  u 49 '──── From: run:run_1 (status) ────'
  u 49 'The pause is over: the plan budget is back under its line'
  rej 49 'x' | jq -c '.message.content[0].content |= "12: grep \(.)"'; } >"$P/w.jsonl"; quiet w 45
# A worker whose brief Orca typed bare, not pasted (typed.jq's worker, each opening).
{ u 50 'You are working inside Orca, a multi-agent IDE. You are a dispatched worker.'; a 49 'Done.'
  u 49 '──── From: run:run_1 (status) ────'; } >"$P/w2.jsonl"; quiet w2 45
bash "$TU" run; check 'headless, and a worker only programs typed into: no call' "$(calls)" 2
u 48 'stop, wrong file' >>"$P/w.jsonl"; quiet w 44
bash "$TU" run; check 'a worker the person spoke to is read' "$(calls)" 3
on ',"max_sessions":2,"quiet_minutes":10'
for i in 1 2 3; do u 20 "hello $i" >"$P/m$i.jsonl"; quiet "m$i" $((20 - i)); done
bash "$TU" run; check 'the cap holds' "$(calls)" 5
bash "$TU" run; check 'the missed one is picked up by the next run' "$(calls)|$(last | grep -c 'hello 3')" '6|1'

echo '--- the model fails'
u 20 'never guess' >"$P/f.jsonl"; quiet f 15; touch "$T/reply.down"
bash "$TU" run; check 'a failed run says so' "$?|$(calls)|$(reports 'last.result')" '1|7|exit 1'
bash "$TU" run; check 'and is not tried again at once' "$(calls)" 7
rm "$T/reply.down"; reply '{"feedback":[{"n":1,"quote":"never guess","tag":"working-with-him"}],"loose_ends":[],"refs":[]}'
HI_NOW=$(($(date +%s) + 3600)) bash "$TU" run
check 'later nothing is lost' "$(calls)|$(fb 'select(.session == "f") | .text')" '8|"never guess"'
u 20 'x' >"$P/g.jsonl"; quiet g 15; reply 'sorry, no'
for i in 1 2 3 4; do bash "$TU" run; done
check 'a session whose reply never parses is given up after three tries' "$(calls)" 11

echo '--- a long session goes on in the next run'
reply "$NONE"
for i in 1 2 3 4; do u 20 "part $i $(printf '%0300d' 0)"; done >"$P/big.jsonl"; quiet big 15
HI_TURNS_MAX_CHARS=700 bash "$TU" run; n=$(calls)
check 'first the part that fits' "$(last | grep -o 'part [0-9]' | tr '\n' ,)" 'part 1,part 2,'
HI_TURNS_MAX_CHARS=700 bash "$TU" run
check 'then the rest' "$(($(calls) - n))|$(last | grep -o 'part [0-9]' | tr '\n' ,)" '1|part 3,part 4,'

echo '--- rescan'
{ u 4000 'older word'; u 20 'newer word'; } >"$P/r.jsonl"; quiet r 15
bash "$TU" run; check 'before: from the start only' "$(last | grep -c 'older word')|$(last | grep -c 'newer word')" '0|1'
n=$(calls); on ',"max_sessions":50,"quiet_minutes":10'
bash "$TU" rescan --days 4 >/dev/null
check 'it reads what came before, and not again what was read' \
  "$(cat "$T/calls"/*.in | grep -c 'older word')|$(cat "$T/calls"/*.in | grep -c 'newer word')|$(($(calls) - n))" '1|1|1'
n=$(calls); bash "$TU" run; check 'and once' "$(($(calls) - n))" 0

echo '--- one at a time; the hook'
u 20 'hook word' >"$P/k.jsonl"; quiet k 15; n=$(calls)
mkdir -p "$T/state/turns/lock"; echo $$ >"$T/state/turns/lock/pid"
bash "$TU" run; check 'a run that meets another does nothing' "$(($(calls) - n))" 0
rm -rf "$T/state/turns/lock"
echo '{}' | HI_THREADS_INNER=1 bash "$TU" hook-stop; echo '{}' | CLAUDE_CODE_ENTRYPOINT=sdk-cli bash "$TU" hook-stop
sleep 1; check 'the hook of a headless session starts nothing' "$(($(calls) - n))" 0
out=$(echo '{}' | CLAUDE_CODE_ENTRYPOINT=cli bash "$TU" hook-stop)
i=0; while { [ "$(calls)" = "$n" ] || [ -d "$T/state/turns/lock" ]; } && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
check 'the hook starts a run, prints nothing' "$(($(calls) - n))|$out" '1|'

echo '--- the hi-crew watch starts it too'
cat >"$T/bin/orca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "orchestration inbox") echo '{"ok":true,"result":{"messages":[]}}' ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  *) echo '{"ok":true,"result":{}}' ;;
esac
EOF
chmod +x "$T/bin/orca"; mkdir -p "$T/acct"
u 20 'watch word' >"$P/v.jsonl"; quiet v 15; n=$(calls)
ORCA_CLI_COMMAND="$T/bin/orca" HI_ACCOUNT="$T/acct" HI_WT_SH="$T/no-wt.sh" HI_NOTIFY=true bash "$L/crew.sh" watch >/dev/null 2>&1
i=0; while { [ "$(calls)" = "$n" ] || [ -d "$T/state/turns/lock" ]; } && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
check 'one call' "$(($(calls) - n))|$(last | grep -c 'watch word')" '1|1'

[ "$fail" = 0 ] && echo 'turns: all passed'
exit "$fail"
