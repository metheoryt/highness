#!/usr/bin/env bash
# crew.sh watch (_crew_watch.sh): PR events, a PR found by branch, waits_on, close, permission
# dialogs and worker states, gh_state, setup-status and the watch through symlinks.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_crew_watch.sh"

check 'run keeps the coordinator terminal' "$(cat "$W/state/crew/handles/run_w1")" term_coord
bash "$C" record W-1 "{\"pr\":\"https://forge/pr/7\",\"run\":\"run_w1\",\"root\":\"$WR\"}"
bash "$C" record W-2 "{\"run\":\"run_w1\",\"root\":\"$WR\"}"
echo '{"state":"open","ci":"pending","people":1,"head":"aaaaaaaaaa"}' >"$WR/state-7.json"
bash "$C" watch
check 'first look only records' "$(bash "$C" events)$(cat "$SENT")" ''
bash "$C" watch
check 'no change, no event' "$(bash "$C" events)" ''
echo '{"state":"open","ci":"failure","people":3,"head":"bbbbbbbbbb"}' >"$WR/state-7.json"
bash "$C" watch
check 'events: CI failure and new comments' "$(bash "$C" events | cut -f2,3,4,5)" "$(printf 'W-1\trun_w1\thttps://forge/pr/7\tCI failed on bbbbbbbb\nW-1\trun_w1\thttps://forge/pr/7\t2 new comment(s) from people')"
case "$(cat "$SENT")" in *'send --to run:run_w1 --from term_coord --type status --subject W-1: CI failed on bbbbbbbb'*) ok 'wakes the coordinator from its terminal' ;; *) no "wakes the coordinator: $(cat "$SENT")" ;; esac
check 'one message per event' "$(wc -l <"$SENT" | tr -d ' ')" 2
bash "$C" events --ack
check 'ack hides seen events' "$(bash "$C" events)" ''
echo '{"state":"merged","ci":"failure","people":3}' >"$WR/state-7.json"
bash "$C" watch
check 'merge is an event' "$(bash "$C" events | cut -f5)" 'PR merged'
mv "$WR/state-7.json" "$WR/gone"; bash "$C" watch
check 'a failing state command changes nothing' "$(bash "$C" events | wc -l | tr -d ' ')" 1
echo '{"state":"open","ci":"failure","people":3,"people_at":"2026-01-01T10:00:00Z"}' >"$WR/gone"; mv "$WR/gone" "$WR/state-7.json"
bash "$C" watch
check 'people_at appearing is not an event' "$(bash "$C" events | wc -l | tr -d ' ')" 1
echo '{"state":"open","ci":"failure","people":3,"people_at":"2026-01-01T11:00:00Z"}' >"$WR/state-7.json"; bash "$C" watch
check 'a replaced or edited comment is an event' "$(bash "$C" events | tail -1 | cut -f5)" 'a comment from people was written or edited'
mkdir "$W/state/crew/watch/lock"
echo '{"state":"closed"}' >"$WR/state-7.json"; bash "$C" watch
check 'a running watch is not doubled' "$(bash "$C" events | wc -l | tr -d ' ')" 2
rmdir "$W/state/crew/watch/lock"
check 'a worker event with no Dispatch wakes the coordinator' "$(grep 'CI failed on bbbbbbbb' "$W/state/crew/watch/events" | cut -f5,6)" "$(printf 'CI failed on bbbbbbbb\tcoordinator')"
# --- no `pr` in the facts: the watch finds the PR by the workspace's branch, and records it
mkdir -p "$W/bin3" "$W/ws3"; git -C "$W/ws3" init -q; git -C "$W/ws3" checkout -q -b feat-3
git -C "$W/ws3" remote add origin https://github.com/o/r.git
WS3=$(cd "$W/ws3" && pwd -P)
cat >"$W/bin3/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$PWD $*" >>"$GH_LOG"
[ ! -e "$GH_LOG.meanwhile" ] || { mv "$GH_LOG.meanwhile" "$GH_LOG.ran"; sh "$GH_LOG.ran" >/dev/null 2>&1; }
[ "$1 $2" = "pr list" ] || exit 1
case " $* " in
  *' -R '*' --head fork-1 '*) echo '[]' ;;
  *' --head fork-1 '*) echo '[{"number":12,"url":"https://forge/pr/12"}]' ;;
  *' --head feat-3 '*) echo '[{"number":8,"state":"OPEN","url":"https://forge/pr/8"},{"number":9,"state":"OPEN","url":"https://forge/pr/9"}]' ;;
  *) echo '[]' ;;
esac
EOF
chmod +x "$W/bin3/gh"; export GH_LOG="$W/gh.log"; : >"$GH_LOG"
bash "$C" events --ack
echo '{"state":"open","ci":"pending","people":0}' >"$WR/state-9.json"
bash "$C" record W-3 "{\"run\":\"run_w1\",\"root\":\"$WR\",\"workspace\":\"$WS3\",\"branch\":\"old-name\"}"
PATH="$W/bin3:$PATH" bash "$C" watch
check 'watch: a PR found by branch is recorded' "$(bash "$C" get W-3 | jq -r .pr)" https://forge/pr/9
check 'watch: asked from the workspace, of its origin, by the branch checked out there' \
  "$(grep -c "^$WS3 pr list -R github.com/o/r --head feat-3 " "$GH_LOG")" 1
check 'watch: the found PR gets its first look' "$(jq -r .state "$W/state/crew/watch/W-3.json")" open
check 'watch: a first look at a found PR is no event' "$(bash "$C" events | cut -f2 | grep -c '^W-3$')" 0
PATH="$W/bin3:$PATH" bash "$C" watch
check 'watch: a recorded PR is not looked up again' "$(grep -c 'pr list' "$GH_LOG")" 1
# --- the ticket is closed while the forge is asked (highness#730): it stays closed, its facts whole
R5="{\"run\":\"run_w1\",\"root\":\"$WR\",\"workspace\":\"$WS3\",\"dispatch\":\"ctx_5\",\"title\":\"Five\"}"
open5() { bash "$C" get --last W-5 >/dev/null 2>&1 && echo open || echo closed; }
bash "$C" record W-5 "$R5"; echo "bash '$C' close W-5" >"$GH_LOG.meanwhile"
PATH="$W/bin3:$PATH" bash "$C" watch 2>/dev/null
check 'closed while the watch looks: stays closed' "$([ -e "$GH_LOG.ran" ] && echo ran) $(open5) $(bash "$C" get --any W-5 | jq -r .title)" 'ran closed Five'
out=$(bash "$C" record W-5 '{"pr":"https://forge/pr/9"}' 2>&1); rc=$?
check "a worker's late record of its PR: refused, stays closed" "$rc $(open5)" '2 closed'
case "$out" in *'W-5 is closed'*) ok 'and says why' ;; *) no "and says why: $out" ;; esac
# Closed and started again meanwhile: the PR found for the earlier start is not the new one's.
rm -f "$GH_LOG.ran"; bash "$C" record W-5 "$R5"
printf '%s\n' "bash '$C' close W-5" "bash '$C' record W-5 '{\"dispatch\":\"ctx_6\",\"created_at\":\"2099-01-01T00:00:00Z\"}'" >"$GH_LOG.meanwhile"
PATH="$W/bin3:$PATH" bash "$C" watch 2>/dev/null
check 'started again while the watch looks: its facts are its own' "$([ -e "$GH_LOG.ran" ] && echo ran) $(bash "$C" get --last W-5 | jq -r '"\(.dispatch) \(.pr // "-")"')" 'ran ctx_6 -'
bash "$C" close W-5 2>/dev/null
bash "$C" record W-9 '{"pr":"https://forge/pr/9"}'
check 'a key never closed: a PR alone still opens it' "$(bash "$C" get --last W-9 | jq -r .pr)" https://forge/pr/9
bash "$C" close W-9 2>/dev/null; bash "$C" events --ack
git -C "$W/ws3" checkout -q -b no-pr-yet
bash "$C" record W-4 "{\"run\":\"run_w1\",\"root\":\"$WR\",\"workspace\":\"$WS3\"}"
PATH="$W/bin3:$PATH" bash "$C" watch
check 'watch: no PR on the branch, none recorded' "$(bash "$C" get W-4 | jq -r '.pr // "none"')" none
# A fork's clone: the PR is in the upstream repo, which gh picks among the remotes.
git -C "$W/ws3" checkout -q -b fork-1
PATH="$W/bin3:$PATH" bash "$C" watch
check 'watch: one remote, so only its origin is asked' "$(bash "$C" get W-4 | jq -r '.pr // "none"')" none
git -C "$W/ws3" remote add upstream https://github.com/up/r.git
PATH="$W/bin3:$PATH" bash "$C" watch
check 'watch: a PR in the upstream of a fork is found' "$(bash "$C" get W-4 | jq -r '.pr // "none"')" https://forge/pr/12
bash "$C" close W-4
# --- waits_on: a PR the ticket waits on, merged or closed, is told once, before the ticket has a PR
bash "$C" events --ack; : >"$SENT"
echo '{"state":"open"}' >"$WR/state-81.json"; echo '{"state":"merged"}' >"$WR/state-82.json"
bash "$C" record W-8 "{\"run\":\"run_w1\",\"root\":\"$WR\",\"dispatch\":\"ctx_w8\",\"waits_on\":[\"https://forge/pr/81\"]}"
bash "$C" watch
check 'waits_on: an open PR is no event' "$(bash "$C" events)$(cat "$SENT")" ''
echo '{"state":"merged"}' >"$WR/state-81.json"; bash "$C" watch
check 'waits_on: a merge wakes the worker' "$(bash "$C" events | cut -f2,4,5,6)" \
  "$(printf 'W-8\thttps://forge/pr/81\ta PR it waits on was merged\tworker')"
case "$(cat "$SENT")" in *'send --to dispatch:ctx_w8 --from term_coord --type status --subject W-8: a PR it waits on was merged'*) ok 'waits_on: a round to the worker'"'"'s Dispatch' ;; *) no "waits_on send: $(cat "$SENT")" ;; esac
bash "$C" watch
check 'waits_on: told once' "$(bash "$C" events | wc -l | tr -d ' ')" 1
bash "$C" record W-8 '{"waits_on":["https://forge/pr/81","https://forge/pr/82"]}'
bash "$C" events --ack; : >"$SENT"; bash "$C" watch
check 'waits_on: one added already merged is told on its first look' "$(bash "$C" events | cut -f4,5)" \
  "$(printf 'https://forge/pr/82\ta PR it waits on was merged')"
echo '{"state":"closed"}' >"$WR/state-83.json"
bash "$C" record W-9 "{\"run\":\"run_w1\",\"root\":\"$WR\",\"waits_on\":[\"https://forge/pr/83\",\"https://forge/pr/none\"]}"
bash "$C" events --ack; : >"$SENT"; bash "$C" watch
check 'waits_on: no Dispatch wakes the coordinator, a PR with no state is skipped' "$(bash "$C" events | cut -f2,4,5,6)" \
  "$(printf 'W-9\thttps://forge/pr/83\ta PR it waits on was closed\tcoordinator')"
case "$(cat "$SENT")" in *'send --to run:run_w1 --from term_coord --type status --subject W-9: a PR it waits on was closed'*) ok 'waits_on: the coordinator got it' ;; *) no "waits_on coordinator: $(cat "$SENT")" ;; esac
# Merged while its worker is still being started: that worker hears of it, once it is there.
bash "$C" events --ack; : >"$SENT"; bash -c 'exec -a "crew.sh start W-10 --title x" sleep 300' & P=$!
bash "$C" record W-10 "{\"run\":\"run_w1\",\"root\":\"$WR\",\"waits_on\":[\"https://forge/pr/82\"],\"starting\":{\"id\":\"x\",\"pid\":$P,\"at\":\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}}"
bash "$C" watch
check 'waits_on: merged during the start, no one is told yet' "$(bash "$C" events | grep W-10)" ''
kill $P 2>/dev/null
bash "$C" record W-10 '{"dispatch":"ctx_w10","starting":null}'; bash "$C" watch
check 'waits_on: and the worker is told once it is there' "$(bash "$C" events | grep W-10 | cut -f4,6)" "$(printf 'https://forge/pr/82\tworker')"
bash "$C" close W-10 2>/dev/null
bash "$C" close W-8 2>/dev/null; bash "$C" close W-9 2>/dev/null
check 'close: the waits note is gone' "$(ls "$W/state/crew/watch" | grep -c '^W-[89]\.waits$')" 0
bash "$C" events --ack; : >"$SENT"
# --- close drops the watch's notes on the ticket, and only on it
: >"$W/state/crew/watch/W-3.prompt"; : >"$W/state/crew/watch/W-3.tool"; : >"$W/state/crew/watch/W-3.1.json"
bash "$C" close W-3
check 'close: the watch notes are gone' "$(ls "$W/state/crew/watch" | grep -c '^W-3\.[a-z]')" 0
check 'close: a longer key keeps its notes' "$(ls "$W/state/crew/watch" | grep -c '^W-3\.1\.json$')" 1
# --- a worker on a permission dialog: prompts lists it, the watch tells the coordinator once
mkdir -p "$W/ws2/sub"; WS2=$(cd "$W/ws2" && pwd -P)
bash "$C" record W-2 "{\"workspace\":\"$WS2\"}"
bash "$C" watch; bash "$C" events --ack; : >"$SENT"  # settle the closed PR above
PTR="$W/p.jsonl"
printf '%s\n' '{"type":"assistant","timestamp":"2020-01-01T00:00:01.000Z","message":{"content":[{"type":"tool_use","id":"tu_9","name":"Bash"}]}}' >"$PTR"
pnotify() { jq -n -c --arg c "$WS2/sub" --arg tr "$PTR" '{hook_event_name:"Notification",notification_type:"permission_prompt",session_id:"sw2",cwd:$c,transcript_path:$tr}' \
  | bash "$HERE/../lib/prompt-mark.sh" hook; }
check 'prompts: none before the dialog' "$(bash "$C" prompts)" ''
pnotify
check 'prompts: key, run, tool' "$(bash "$C" prompts | cut -f1,2,4)" "$(printf 'W-2\trun_w1\tBash')"
bash "$C" watch
check 'watch: a dialog is an event' "$(bash "$C" events | cut -f2,4,5)" "$(printf 'W-2\t%s\twaits on a permission dialog for Bash' "$WS2")"
case "$(cat "$SENT")" in *'--subject W-2: waits on a permission dialog for Bash'*) ok 'watch: wakes the coordinator about the dialog' ;; *) no "dialog send: $(cat "$SENT")" ;; esac
bash "$C" watch
check 'watch: the same dialog is told once' "$(bash "$C" events | wc -l | tr -d ' ')" 1
# Still open after HI_PROMPT_STUCK minutes: told again, as still waiting (highness#212: Orca's
# "Worker approval closed" came while the dialog was on the screen).
HI_PROMPT_STUCK=0 bash "$C" watch
check 'watch: a dialog still open is told again' "$(bash "$C" events | sed -n 2p | cut -f2,5 | sed 's/after [0-9]* min/after N min/')" \
  "$(printf 'W-2\tstill waits on a permission dialog for Bash after N min: no one has answered it; a person answers it in its terminal')"
case "$(cat "$SENT")" in *'--subject W-2: still waits on a permission dialog for Bash'*) ok 'watch: wakes the coordinator again' ;; *) no "dialog re-send: $(cat "$SENT")" ;; esac
bash "$C" watch
check 'watch: not again before HI_PROMPT_STUCK minutes' "$(bash "$C" events | wc -l | tr -d ' ')" 2
bash "$C" events --ack
printf '%s\n' '{"type":"user","timestamp":"2999-01-01T00:00:00.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"tu_9"}]}}' >>"$PTR"
check 'prompts: answered, gone' "$(bash "$C" prompts)" ''
printf '%s\n' '{"type":"assistant","timestamp":"2999-01-01T00:00:01.000Z","message":{"content":[{"type":"tool_use","id":"tu_10","name":"Edit"}]}}' >"$PTR"
sleep 1; pnotify; bash "$C" watch
check 'watch: a new dialog is told again' "$(bash "$C" events | wc -l | tr -d ' ')" 1
bash "$C" events --ack
# an MCP server's input dialog is told as one
printf '%s\n' '{"type":"assistant","timestamp":"2999-01-01T00:00:02.000Z","message":{"content":[{"type":"tool_use","id":"tu_11","name":"mcp__docs__ask"}]}}' >"$PTR"
sleep 1
jq -n -c --arg c "$WS2/sub" --arg tr "$PTR" '{hook_event_name:"Notification",notification_type:"elicitation_dialog",session_id:"sw2",cwd:$c,transcript_path:$tr}' \
  | bash "$HERE/../lib/prompt-mark.sh" hook
check 'prompts: an input dialog has kind input' "$(bash "$C" prompts | cut -f4,5)" "$(printf 'mcp__docs__ask\tinput')"
bash "$C" watch
check 'watch: an input dialog is said as one' "$(bash "$C" events | cut -f5)" 'waits on an MCP input dialog for mcp__docs__ask'
bash "$C" events --ack
# The hook line (session-state.sh) adds question forms, and says what each worker is doing.
rm -f "$HIGHNESS_STATE/prompts/"*.json; : >"$PTR"
sleep 300 & LIVE=$!
sev() { # <event> [extra json] — a hook payload for the W-2 worker's session
  printf '{"session_id":"sw2","transcript_path":"%s","cwd":"%s/sub","hook_event_name":"%s"%s}' "$PTR" "$WS2" "$1" "${2:+,$2}" \
    | HI_AGENT_PID=$LIVE bash "$HERE/../lib/session-state.sh" hook; }
check 'states: no hook line, unknown' "$(bash "$C" states | grep '^W-2' | cut -f3)" unknown
sev UserPromptSubmit; sev PreToolUse '"tool_name":"Bash"'
check 'states: working, the open tool, 0 min' "$(bash "$C" states | grep '^W-2' | cut -f2-3,6,7,8)" "$(printf 'run_w1\tworking\tBash\t0\t0')"
check 'prompts: a working worker is not listed' "$(bash "$C" prompts)" ''
sev PreToolUse '"tool_name":"AskUserQuestion"'
check 'prompts: a question form, kind question' "$(bash "$C" prompts | cut -f1,4,5)" "$(printf 'W-2\tAskUserQuestion\tquestion')"
check 'prompts: since is UTC' "$(bash "$C" prompts | cut -f3 | grep -cE '^[0-9-]{10}T[0-9:]{8}Z$')" 1
# Claude Code 2.1.332 fires permission_prompt for a question form too: it stays a question.
sev Notification '"notification_type":"permission_prompt"'
check 'prompts: a question form after its permission_prompt is still a question' "$(bash "$C" prompts | cut -f1,4,5)" "$(printf 'W-2\tAskUserQuestion\tquestion')"
check 'prompts: a ticket row names its workspace' "$(bash "$C" prompts | cut -f6)" "$WS2"
# Every other agent Orca knows: `worktree ps --agent-wait`, counted only while programStatus is blocked.
mkdir -p "$W/other"; OTHER=$(cd "$W/other" && pwd -P)
jq -n -c --arg ws2 "$WS2" --arg o "$OTHER" '{ok: true, result: {hostScope: {hostIds: ["local"], omittedHostIds: []}, worktrees: [
  {path: $ws2, agents: [{address: "term_w2", programStatus: {state: "blocked"}, toolName: "AskUserQuestion", agentWait: {source: "hook", since: 1795766873133}}]},
  {path: $o, agents: [
    {address: "term_a", programStatus: {state: "blocked"}, toolName: "Bash", agentWait: {source: "hook", since: 1795766823808}, preview: "x\ty"},
    {address: "term_b", programStatus: {state: "idle"}, state: "waiting", toolName: "Bash", agentWait: {source: "hook", since: 1795766823808}},
    {address: "term_c", programStatus: {state: "blocked"}, toolName: "Write", agentWait: {source: "prompt-text", reason: "agent-trust-workspace"}},
    {address: "term_d", programStatus: {state: "blocked"}, toolName: "mcp__probe__ask_name", stateStartedAt: 1795767042149},
    {address: "term_e", programStatus: {state: "blocked"}, toolName: "ExitPlanMode", agentWait: {source: "hook", since: 1795766976131}},
    {address: "term_self", programStatus: {state: "blocked"}, toolName: "Bash"}]}]}}' >"$W/ps.json"
P=$(FAKE_PS="$W/ps.json" ORCA_TERMINAL_HANDLE=term_self bash "$C" prompts)
check 'prompts: a ticket workspace is listed once, from its hooks' "$(printf '%s\n' "$P" | grep -c "$WS2")" 1
# highness#199: a worker blocked on a dialog waits on the person, who answers it in its terminal
# (Orca's approve/deny could not: approval_not_open). The row names that terminal.
check 'prompts: a ticket worker on a dialog names the terminal to answer it in' "$(printf '%s\n' "$P" | grep '^W-2' | cut -f1,5,7)" \
  "$(printf 'W-2\tquestion\tterm_w2')"
check 'prompts: no Orca answer, a ticket row with no terminal' "$(FAKE_PS=/nonexistent bash "$C" prompts | grep '^W-2' | cut -f7)" ''
check 'prompts: this session is never the terminal to answer in' "$(FAKE_PS="$W/ps.json" ORCA_TERMINAL_HANDLE=term_w2 bash "$C" prompts | grep '^W-2' | cut -f7)" ''
check 'prompts: other agents, blocked only, this session left out' "$(printf '%s\n' "$P" | grep -v '^W-2' | cut -f1,2,4-7)" "$(printf '\t\tBash\tpermission\t%s\tterm_a\n\t\t\tagent-trust-workspace\t%s\tterm_c\n\t\tmcp__probe__ask_name\tdialog\t%s\tterm_d\n\t\tExitPlanMode\tquestion\t%s\tterm_e' "$OTHER" "$OTHER" "$OTHER" "$OTHER")"
check 'prompts: an Orca row since is UTC' "$(printf '%s\n' "$P" | grep term_a | cut -f3)" '2026-11-27T08:07:03Z'
check 'prompts: no Orca answer, only the tickets' "$(FAKE_PS=/nonexistent bash "$C" prompts | grep -vc '^W-2')" 0
check 'states: blocked, kind question' "$(bash "$C" states | grep '^W-2' | cut -f3,5)" "$(printf 'blocked\tquestion')"
bash "$C" watch
check 'watch: a question form is said as one' "$(bash "$C" events | cut -f5)" 'waits on a question form for AskUserQuestion'
bash "$C" events --ack
# A tool call open longer than HI_TOOL_STUCK minutes is told once.
sev PostToolUse; sev PreToolUse '"tool_name":"Bash"'
HI_TOOL_STUCK=0 bash "$C" watch
check 'watch: a long tool call is told' "$(bash "$C" events | cut -f2,5)" "$(printf 'W-2\thas had one Bash call open for 0 min — a hung command?')"
HI_TOOL_STUCK=0 bash "$C" watch
check 'watch: the same call is told once' "$(bash "$C" events | wc -l | tr -d ' ')" 1
bash "$C" watch; bash "$C" events --ack
sev Stop
check 'states: idle after Stop' "$(bash "$C" states | grep '^W-2' | cut -f3,6)" "$(printf 'idle\t')"
kill "$LIVE" 2>/dev/null
check 'states: the agent gone, unknown' "$(sleep 0.2; bash "$C" states | grep '^W-2' | cut -f3)" unknown

# --- gh_state: the default for github.com, with the same marker rule
cat >"$W/bin/gh" <<'EOF'
#!/bin/sh
cat <<'JSON'
{"state":"OPEN","isDraft":false,"headRefOid":"abc","statusCheckRollup":[{"conclusion":"SUCCESS"},{"conclusion":"FAILURE"}],
 "comments":[{"author":{"login":"me"},"body":"(agent, per the user) done","updatedAt":"2026-01-03T00:00:00Z"},
             {"author":{"login":"me"},"body":"(agents disagree here","updatedAt":"2026-01-02T00:00:00Z"},
             {"author":{"login":"ci[bot]"},"body":"coverage","updatedAt":"2026-01-04T00:00:00Z"}],
 "reviews":[{"author":{"login":"rev"},"body":"> (agent) x\n\nwhy?","submittedAt":"2026-01-01T00:00:00Z"},{"author":{"login":"rev"},"body":""},{"author":{"login":"me"},"body":"draft note","state":"PENDING","submittedAt":"2026-01-05T00:00:00Z"}]}
JSON
EOF
chmod +x "$W/bin/gh"
GS=$(PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state x "(agent)"' _ "$C")
check 'gh_state' "$GS" '{"state":"open","draft":false,"head":"abc","ci":"failure","people_at":"2026-01-02T00:00:00Z","people":2,"findings":0,"bot_comments":0,"finding_ids":[],"bot_comment_ids":[],"approvals":[],"rerequested":[]}'
# A worker answering a review bot mentions it before the marker: still its own (highness#123).
cat >"$W/bin/gh" <<'EOF'
#!/bin/sh
cat <<'JSON'
{"state":"OPEN","isDraft":false,"headRefOid":"abc","statusCheckRollup":[],
 "comments":[{"author":{"login":"me"},"body":"@coderabbitai (agent) no follow-up issue","updatedAt":"2026-01-05T00:00:00Z"},
             {"author":{"login":"me"},"body":"@a @b\n(agent, per the user) both done","updatedAt":"2026-01-06T00:00:00Z"},
             {"author":{"login":"rev"},"body":"@coderabbitai please look","updatedAt":"2026-01-02T00:00:00Z"},
             {"author":{"login":"rev"},"body":"> (agent) x\n\nwhy?","updatedAt":"2026-01-03T00:00:00Z"},
             {"author":{"login":"rev"},"body":"@me > (agent) x\n\nwhy?","updatedAt":"2026-01-04T00:00:00Z"}]}
JSON
EOF
GS=$(PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state x "(agent)"' _ "$C")
check 'gh_state: a leading @mention before the marker is own' "$GS" '{"state":"open","draft":false,"head":"abc","ci":"","people_at":"2026-01-04T00:00:00Z","people":3,"findings":0,"bot_comments":0,"finding_ids":[],"bot_comment_ids":[],"approvals":[],"rerequested":[]}'
# A bot summons cannot carry the marker (CodeRabbit ignores a command with other text on its
# line): the gh login's comment that is only one is no one's; one with anything more, or another
# login's, is a person's (highness#150).
cat >"$W/bin/gh" <<'EOF'
#!/bin/sh
if [ "$1 $2" = 'api user' ]; then [ -n "${NO_ME:-}" ] && exit 1; echo me; exit 0; fi
cat <<'JSON'
{"state":"OPEN","isDraft":false,"headRefOid":"abc","statusCheckRollup":[],
 "comments":[{"author":{"login":"me"},"body":"@coderabbitai review","updatedAt":"2026-01-05T00:00:00Z"},
             {"author":{"login":"me"},"body":"  @CodeRabbitAI Full Review\n","updatedAt":"2026-01-06T00:00:00Z"},
             {"author":{"login":"me"},"body":"@codex review","updatedAt":"2026-01-07T00:00:00Z"},
             {"author":{"login":"me"},"body":"@coderabbit review --with-config","updatedAt":"2026-01-08T00:00:00Z"},
             {"author":{"login":"me"},"body":"@teambot recheck","updatedAt":"2026-01-09T00:00:00Z"},
             {"author":{"login":"rev"},"body":"@coderabbitai review please","updatedAt":"2026-01-02T00:00:00Z"},
             {"author":{"login":"rev"},"body":"@codex review\nand @me: why the rename?","updatedAt":"2026-01-03T00:00:00Z"},
             {"author":{"login":"rev"},"body":"@coderabbitai is this right?","updatedAt":"2026-01-04T00:00:00Z"},
             {"author":{"login":"rev"},"body":"@coderabbitai review","updatedAt":"2026-01-01T00:00:00Z"}]}
JSON
EOF
gss() { PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state x "(agent)" "[]" "[]" "[]" "$2"' _ "$C" "$1" | jq -c '{people, people_at}'; }
SUM=$(bash -c 'eval "$(sed -n "/^SUMMONS_DEFAULT=/,/^}/p" "$1")"; CONFIG=/nonexistent summons_json /' _ "$C")
check 'gh_state: the gh login'"'"'s bot summons is no one'"'"'s; a person'"'"'s, or one mentioning a bot, counts' "$(gss "$SUM")" '{"people":5,"people_at":"2026-01-09T00:00:00Z"}'
check 'gh_state: crew.bot_summons adds a team'"'"'s bot; an invalid pattern matches nothing' \
  "$(gss "$(printf '%s' "$SUM" | jq -c '. + ["(", "@teambot recheck"]')")" '{"people":4,"people_at":"2026-01-04T00:00:00Z"}'
check 'gh_state: no summons patterns, every summons counts' "$(gss '[]')" '{"people":9,"people_at":"2026-01-09T00:00:00Z"}'
check 'gh_state: gh login unknown, every summons counts' "$(NO_ME=1 gss "$SUM")" '{"people":9,"people_at":"2026-01-09T00:00:00Z"}'
# Bots on normal accounts (crew.bots), the forge Actions user, review bots' findings, approvals.
cat >"$W/bin/gh" <<'EOF'
#!/bin/sh
if [ "$1" = api ]; then
  case "$*" in *'repos/o/r/pulls/3/comments'*) ;; *'repos/o/r/issues/3/comments'*|*'repos/o/r/pulls/3/reviews'*) echo '[]'; exit 0 ;; *) exit 1 ;; esac
  # --paginate prints one array per page
  echo '[{"id":31,"user":{"login":"reviewer-x[bot]","type":"Bot"},"body":"nit: rename","updated_at":"2026-01-10T00:00:00Z"}]'
  echo '[{"user":{"login":"rev","type":"User"},"body":"rename?","updated_at":"2026-01-03T12:00:00Z"},
         {"user":{"login":"me","type":"User"},"body":"(agent) renamed","updated_at":"2026-01-11T00:00:00Z"}]'
  exit 0
fi
sed "s|RR|${RR:-[]}|" <<'JSON'
{"state":"OPEN","isDraft":true,"headRefOid":"abc","statusCheckRollup":[],
 "comments":[{"author":{"login":"me"},"body":"(agents disagree here","updatedAt":"2026-01-02T00:00:00Z"},
             {"author":{"login":"forgejo-actions"},"body":"summary, rewritten on push","updatedAt":"2026-01-06T00:00:00Z"},
             {"id":"C7","author":{"login":"gatekeeper"},"body":"ok to merge","updatedAt":"2026-01-07T00:00:00Z"}],
 "reviews":[{"author":{"login":"rev"},"body":"why?","state":"COMMENTED","submittedAt":"2026-01-01T00:00:00Z"},
            {"author":{"login":"rev"},"body":"LGTM","state":"APPROVED","submittedAt":"2026-01-08T00:00:00Z"},
            {"id":"R9","author":{"login":"gatekeeper"},"body":"fix the tests","state":"CHANGES_REQUESTED","submittedAt":"2026-01-09T00:00:00Z"},
            {"author":{"login":"reviewer-x"},"body":"Reviewed 3 files, no comments","state":"COMMENTED","submittedAt":"2026-01-09T00:00:00Z"},
            {"author":{"login":"lead"},"body":"","state":"APPROVED","submittedAt":"2026-01-08T00:00:00Z"},
            {"author":{"login":"ops"},"body":"","state":"APPROVED","submittedAt":"2026-01-08T00:00:00Z"}],
 "latestReviews":[{"author":{"login":"rev"},"state":"APPROVED"},{"author":{"login":"lead"},"state":"APPROVED"},
                  {"author":{"login":"gatekeeper"},"state":"CHANGES_REQUESTED"},{"author":{"login":"merge-bot[bot]"},"state":"APPROVED"}],
 "reviewRequests":RR}
JSON
EOF
gs3() { RR=$1 PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state https://github.com/o/r/pull/3 "(agent)" "[\"forgejo-actions\",\"gatekeeper\",\"reviewer-x\"]"' _ "$C"; }
GS=$(gs3 '[]')
check 'gh_state: bots, findings, approvals' "$GS" '{"state":"open","draft":true,"head":"abc","ci":"","people_at":"2026-01-03T12:00:00Z","people":3,"findings":2,"bot_comments":1,"finding_ids":["R9","31"],"bot_comment_ids":["C7"],"approvals":["lead","rev"],"rerequested":[]}'
# Asked again: lead, who approved (no longer counted), and ops, whose approval GitHub already
# dropped from latestReviews; a first request (new), a team and a bot are not re-requests.
GS=$(gs3 '[{"__typename":"User","login":"lead"},{"__typename":"User","login":"ops"},{"__typename":"User","login":"new"},{"__typename":"Team","name":"Devs","slug":"devs"},{"__typename":"User","login":"gatekeeper"}]')
check 'gh_state: re-requested reviews' "$(printf '%s' "$GS" | jq -c '{approvals, rerequested}')" '{"approvals":["rev"],"rerequested":["lead","ops"]}'
# A crew.bots login's plain comment counts for the worker (the forge Actions user's does not)
# unless crew.bot_ignore_patterns matches it; an invalid pattern ignores nothing.
gsi() { PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state https://github.com/o/r/pull/3 "(agent)" "[\"forgejo-actions\",\"gatekeeper\",\"reviewer-x\"]" "[]" "$2"' _ "$C" "$1" | jq -c '{people, findings, bot_comments}'; }
check 'gh_state: a bot comment, ignored by pattern' "$(gsi '["(","^ok to"]')" '{"people":3,"findings":2,"bot_comments":0}'
check 'gh_state: a bot comment no pattern matches' "$(gsi '["(","all clear"]')" '{"people":3,"findings":2,"bot_comments":1}'
GS=$(PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state https://github.com/o/r/pull/4 "(agent)" "[]"' _ "$C")
check 'gh_state: no inline comments, no state' "$GS" ''
# gh pr view reads comments and reviews through GraphQL: a bot's login has no [bot] and no type.
# REST names the same accounts with the suffix and type Bot, so they are not people, with no
# crew.bots entry; a person's comment beside them still counts. A finding without an id: no list of ids.
cat >"$W/bin/gh" <<'EOF'
#!/bin/sh
if [ "$1" = api ]; then
  case "$*" in
    *'repos/o/r/pulls/5/comments'*) echo '[]' ;;
    *'repos/o/r/issues/5/comments'*)
      [ -n "$FAIL_TYPED" ] && exit 1
      echo '[{"user":{"login":"coderabbitai[bot]","type":"Bot"}},{"user":{"login":"lead","type":"User"}}]'
      echo '[{"user":{"login":"github-actions[bot]","type":"Bot"}}]' ;;
    *'repos/o/r/pulls/5/reviews'*) echo '[{"user":{"login":"cursor[bot]","type":"Bot"}},{"user":{"login":"lead","type":"User"}}]' ;;
    *) exit 1 ;;
  esac
  exit 0
fi
cat <<'JSON'
{"state":"OPEN","isDraft":false,"headRefOid":"abc","statusCheckRollup":[],
 "comments":[{"author":{"login":"coderabbitai"},"body":"Walkthrough ...","updatedAt":"2026-02-03T00:00:00Z"},
             {"author":{"login":"github-actions"},"body":"preview deployed","updatedAt":"2026-02-04T00:00:00Z"},
             {"author":{"login":"lead"},"body":"why this way?","updatedAt":"2026-02-01T00:00:00Z"}],
 "reviews":[{"author":{"login":"cursor"},"body":"Bugbot reviewed your changes","state":"COMMENTED","submittedAt":"2026-02-05T00:00:00Z"},
            {"author":{"login":"coderabbitai"},"body":"Actionable comments posted: 2","state":"CHANGES_REQUESTED","submittedAt":"2026-02-06T00:00:00Z"},
            {"author":{"login":"lead"},"body":"see above","state":"COMMENTED","submittedAt":"2026-02-02T00:00:00Z"}],
 "latestReviews":[{"author":{"login":"cursor"},"state":"APPROVED"}]}
JSON
EOF
GS=$(PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state https://github.com/o/r/pull/5 "(agent)" "[]"' _ "$C")
check 'gh_state: GraphQL bot logins are not people' "$GS" '{"state":"open","draft":false,"head":"abc","ci":"","people_at":"2026-02-02T00:00:00Z","people":2,"findings":1,"bot_comments":0,"finding_ids":null,"bot_comment_ids":[],"approvals":[],"rerequested":[]}'
GS=$(FAIL_TYPED=1 PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state https://github.com/o/r/pull/5 "(agent)" "[]"' _ "$C")
check 'gh_state: authors untyped, no state' "$GS" ''
# A review bot that puts findings only in its review body: a body matching crew.finding_patterns is
# one finding, from a Bot account or a crew.bots login; its summary-only review, a person's review
# with the same words and a bot's plain comment are not. An invalid pattern matches nothing.
cat >"$W/bin/gh" <<'EOF'
#!/bin/sh
if [ "$1" = api ]; then
  case "$*" in
    *'repos/o/r/pulls/6/comments'*|*'repos/o/r/issues/6/comments'*) echo '[]' ;;
    *'repos/o/r/pulls/6/reviews'*) echo '[{"user":{"login":"review-bot[bot]","type":"Bot"}}]' ;;
    *) exit 1 ;;
  esac
  exit 0
fi
cat <<'JSON'
{"state":"OPEN","isDraft":false,"headRefOid":"abc","statusCheckRollup":[],
 "comments":[{"author":{"login":"review-bot"},"body":"Outside the diff (1): plain comment","updatedAt":"2026-03-01T00:00:00Z"}],
 "reviews":[{"author":{"login":"review-bot"},"body":"Summary\n\n**Outside the diff (2)**\n- a.sh:3 check the exit code","state":"COMMENTED","submittedAt":"2026-03-02T00:00:00Z"},
            {"author":{"login":"review-bot"},"body":"Review info\n\nRun configuration: default","state":"COMMENTED","submittedAt":"2026-03-03T00:00:00Z"},
            {"author":{"login":"gatekeeper"},"body":"Outside the diff (1)\n- b.sh:9 quote this","state":"COMMENTED","submittedAt":"2026-03-04T00:00:00Z"},
            {"author":{"login":"lead"},"body":"Outside the diff (1): b.sh too","state":"COMMENTED","submittedAt":"2026-03-05T00:00:00Z"}],
 "latestReviews":[]}
JSON
EOF
GS=$(PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state https://github.com/o/r/pull/6 "(agent)" "[\"gatekeeper\"]" "[\"(\",\"Outside the diff\"]"' _ "$C")
check 'gh_state: findings in a review body' "$(printf '%s' "$GS" | jq -c '{people, findings}')" '{"people":1,"findings":2}'
GS=$(PATH="$W/bin:$PATH" bash -c 'eval "$(sed -n "/^gh_state()/,/^}/p" "$1")"; gh_state https://github.com/o/r/pull/6 "(agent)" "[\"gatekeeper\"]"' _ "$C")
check 'gh_state: no patterns, a review body is no finding' "$(printf '%s' "$GS" | jq -c '{people, findings}')" '{"people":1,"findings":0}'
# A person's review that requests changes is a people's event whatever its body: one whose content
# is only inline threads has an empty body (highness#192). Its inline comments count beside it; an
# empty COMMENTED review (the wrapper GitHub makes around inline replies) does not. Through the
# watch, on the default gh_state.
GH8="$W/gh8"; mkdir -p "$GH8" "$W/root8"; git -C "$W/root8" init -q; export GH8
cat >"$W/bin/gh" <<'EOF'
#!/bin/sh
if [ "$1 $2" = 'api user' ]; then echo me; exit 0; fi
if [ "$1" = api ]; then
  case "$*" in
    *'repos/o/r/pulls/8/comments'*) cat "$GH8/inline.json" ;;
    *'repos/o/r/issues/8/comments'*|*'repos/o/r/pulls/8/reviews'*) echo '[]' ;;
    *) exit 1 ;;
  esac
  exit 0
fi
[ "$1 $2" = 'pr view' ] || exit 1
jq -nc --slurpfile r "$GH8/reviews.json" '{state: "OPEN", isDraft: false, headRefOid: "abc", statusCheckRollup: [],
  comments: [], reviews: $r[0], latestReviews: [], reviewRequests: []}'
EOF
w8() { printf '%s\n' "$1" >"$GH8/reviews.json"; printf '%s\n' "$2" >"$GH8/inline.json"
       HIGHNESS_CONFIG="$W/none8.json" PATH="$W/bin:$PATH" bash "$C" watch; }
bash "$C" events --ack; : >"$SENT"
bash "$C" record W-8 "{\"pr\":\"https://github.com/o/r/pull/8\",\"run\":\"run_w1\",\"root\":\"$(cd "$W/root8" && pwd -P)\"}"
I1='{"user":{"login":"rev","type":"User"},"body":"rename this","updated_at":"2026-04-01T00:00:00Z"}'
I2='{"user":{"login":"rev","type":"User"},"body":"and this","updated_at":"2026-04-03T00:00:00Z"}'
C1='{"author":{"login":"rev"},"body":"","state":"COMMENTED","submittedAt":"2026-04-01T00:00:00Z"}'
R2='{"author":{"login":"rev"},"body":"","state":"CHANGES_REQUESTED","submittedAt":"2026-04-02T00:00:00Z"}'
R3='{"author":{"login":"rev"},"body":"","state":"CHANGES_REQUESTED","submittedAt":"2026-04-03T00:00:00Z"}'
w8 "[$C1]" "[$I1]"
check 'changes requested: the first look only records' "$(bash "$C" events | grep -c 'W-8')" 0
w8 "[$C1,$R2,$C1]" "[$I1]"
check 'changes requested with an empty body: a people'"'"'s event for the coordinator' \
  "$(bash "$C" events | grep 'W-8' | cut -f5,6)" "$(printf '1 new comment(s) from people\tcoordinator')"
bash "$C" events --ack
w8 "[$C1,$R2,$C1,$R3]" "[$I1,$I2]"
check 'changes requested again, with an inline comment: both count' \
  "$(bash "$C" events | grep 'W-8' | cut -f5)" '2 new comment(s) from people'
check 'changes requested: its time is people_at' "$(jq -r .people_at "$W/state/crew/watch/W-8.json")" '2026-04-03T00:00:00Z'
bash "$C" events --ack

check 'crew.bots adds to the Actions users' "$(cd "$WR" && HIGHNESS_CONFIG="$W/bots.json" bash -c 'printf "{\"crew\":{\"bots\":[\"gatekeeper\"]}}" >"$HIGHNESS_CONFIG"; eval "$(sed -n "/^BOTS_DEFAULT=/p;/^bots_json()/,/^}/p" "$1")"; CONFIG="$2"; bots_json .' _ "$C" "$(cd "$HERE/../lib" && pwd)/config.sh")" '["forgejo-actions","gatekeeper","gitea-actions","github-actions"]'

QR=$(bash -c 'source /dev/stdin <<<"$(sed -n "/^q()/p" "$1")"; q "it'"'"'s a b"' _ "$C")
check 'q quotes one shell word' "$(eval "printf %s $QR")" "it's a b"
unset ORCA_CLI_COMMAND

# --- setup-status: what /hi-crew:setup shows for hi-crew (#25)
cat >"$T/bin/setuporca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "orchestration run-list") [ -n "${FAKE_ORCH_OFF:-}" ] && { echo '{"ok":false,"error":{"message":"orchestration is not enabled"}}'; exit 1; }
                            echo '{"ok":true,"result":{"runs":[]}}' ;;
  "skills installed") if [ -n "${FAKE_NO_SKILL:-}" ]; then echo '{"ok":true,"result":{"skills":[{"name":"other"}]}}'
                      else echo '{"ok":true,"result":{"skills":[{"name":"orchestration"}]}}'; fi ;;
  "automations list") if [ -n "${FAKE_AUTOS:-}" ]; then printf '%s\n' "$FAKE_AUTOS"
                      else echo '{"ok":true,"result":{"automations":[]}}'; fi ;;
  "automations create"|"automations edit")
    while [ $# -gt 0 ]; do [ "$1" = --precheck ] && printf '%s\n' "$2" >"$FAKE_PRE_LOG"; shift; done
    echo '{"ok":true}' ;;
esac
EOF
chmod +x "$T/bin/setuporca"
ss() { ORCA_CLI_COMMAND="$T/bin/setuporca" bash "$C" setup-status; }
r() { printf '%s\n' "$1" | awk -F'\t' -v n="$2" '$1 == n { print $2 }'; }
rm -f "$HIGHNESS_CONFIG"
out=$(ss)
check 'setup-status: orchestration on' "$(r "$out" orchestration)" on
check 'setup-status: orca skill ok' "$(r "$out" orca-skill)" ok
check 'setup-status: no automation → watch missing' "$(r "$out" watch)" missing
check 'setup-status: crew.agent unset' "$(r "$out" crew.agent)" unset
check 'setup-status: crew.model unset' "$(r "$out" crew.model)" unset
check 'setup-status: crew.effort unset' "$(r "$out" crew.effort)" unset
check 'setup-status: no preference file → preferences missing' "$(r "$out" preferences)" missing
mkdir -p "$T/store"; echo '# Mine' >"$T/store/values.md"
echo '{"preferences": "'"$T"'/store"}' >"$HIGHNESS_CONFIG"
check 'setup-status: an existing store → preferences ok' "$(r "$(ss)" preferences)" ok
rm -f "$HIGHNESS_CONFIG"
out=$(FAKE_ORCH_OFF=1 FAKE_NO_SKILL=1 ss)
check 'setup-status: orchestration off' "$(r "$out" orchestration)" off
case "$out" in *'orchestration is not enabled'*) ok "setup-status: off carries Orca's message" ;; *) no "setup-status: off carries Orca's message" ;; esac
check 'setup-status: orca skill missing' "$(r "$out" orca-skill)" missing
SELF="$(cd "$HERE/../lib" && pwd)/crew.sh"
out=$(FAKE_AUTOS="$(jq -nc --arg p "sh -lic 'bash \"$SELF\" watch'" '{ok:true,result:{automations:[{name:"hi-crew watch",enabled:true,rrule:"*/10 * * * *",precheck:$p}]}}')" ss)
check 'setup-status: watch runs this crew.sh → ok' "$(r "$out" watch)" ok
# Orca 1.4.256 lists the precheck as {command, timeoutSeconds}, not a string.
out=$(FAKE_AUTOS="$(jq -nc --arg p "sh -lic 'bash \"$SELF\" watch'" '{ok:true,result:{automations:[{name:"hi-crew watch",enabled:true,rrule:"*/10 * * * *",precheck:{command:$p,timeoutSeconds:600}}]}}')" ss)
check 'setup-status: watch precheck as an object → ok' "$(r "$out" watch)" ok
out=$(FAKE_AUTOS='{"ok":true,"result":{"automations":[{"name":"hi-crew watch","enabled":true,"precheck":{"command":"bash /gone/crew.sh watch","timeoutSeconds":600}}]}}' ss)
check 'setup-status: watch precheck object, another crew.sh → stale' "$(r "$out" watch)" stale
out=$(FAKE_AUTOS='{"ok":true,"result":{"automations":[{"name":"hi-crew watch","enabled":true,"precheck":"bash /gone/crew.sh watch"}]}}' ss)
check 'setup-status: watch runs another crew.sh → stale' "$(r "$out" watch)" stale
out=$(FAKE_AUTOS='{"ok":true,"result":{"automations":[{"name":"hi-crew watch","enabled":false,"precheck":""}]}}' ss)
check 'setup-status: watch turned off → disabled' "$(r "$out" watch)" disabled

# --- the watch through symlinks (#34): a profile's skills/hi-crew linking a checkout, and two
# profiles linking the same one. Expected paths are physical: mktemp's dir may itself be a link.
PLUG=$(cd -P "$HERE/.." && pwd -P)
PSELF="$PLUG/lib/crew.sh"
mkdir -p "$T/profile-a/skills" "$T/profile-b/skills" "$T/copy/lib"
ln -s "$PLUG" "$T/profile-a/skills/hi-crew"
ln -s "$PLUG" "$T/profile-b/skills/hi-crew"
autos() { jq -nc --arg p "$1" '{ok:true,result:{automations:[{name:"hi-crew watch",enabled:true,rrule:"*/10 * * * *",precheck:{command:$p,timeoutSeconds:600}}]}}'; }
ssv() { ORCA_CLI_COMMAND="$T/bin/setuporca" bash "$1/lib/crew.sh" setup-status; }
out=$(FAKE_AUTOS="$(autos "sh -lic 'bash \"$PSELF\" watch'")" ssv "$T/profile-a/skills/hi-crew")
check 'watch via a linked profile, precheck names the checkout → ok' "$(r "$out" watch)" ok
out=$(FAKE_AUTOS="$(autos "sh -lic 'bash \"$T/profile-a/skills/hi-crew/lib/crew.sh\" watch'")" ssv "$PLUG")
check 'watch from the checkout, precheck names a linked profile → ok' "$(r "$out" watch)" ok
# An unquoted path parses only without a space, and the suite's TMPDIR has one (tests/run.sh):
# the second profile is reached through a link in /tmp.
NS=$(mktemp -d /tmp/hi-nospace.XXXXXX); ln -s "$T/profile-b" "$NS/profile-b"
out=$(FAKE_AUTOS="$(autos "bash $NS/profile-b/skills/hi-crew/lib/crew.sh watch")" ssv "$T/profile-a/skills/hi-crew")
rm -rf "$NS"
check 'watch: unquoted precheck path via another profile → ok' "$(r "$out" watch)" ok
cp "$PLUG/lib/crew.sh" "$T/copy/lib/crew.sh"
out=$(FAKE_AUTOS="$(autos "sh -lic 'bash \"$T/copy/lib/crew.sh\" watch'")" ssv "$T/profile-a/skills/hi-crew")
check 'watch: a copy of crew.sh elsewhere → stale' "$(r "$out" watch)" stale
export FAKE_PRE_LOG="$T/pre.log"
rm -f "$FAKE_PRE_LOG"
ORCA_CLI_COMMAND="$T/bin/setuporca" bash "$T/profile-a/skills/hi-crew/lib/crew.sh" watch-install >/dev/null
PRE=$(cat "$FAKE_PRE_LOG" 2>/dev/null) || PRE=''
case "$PRE" in *"bash \"$PSELF\" watch"*) ok 'watch-install from a linked profile writes the physical path' ;; *) no "watch-install writes the physical path: got [$PRE]" ;; esac
case "$PRE" in *profile-a*) no 'watch-install names the profile it ran under' ;; *) ok 'watch-install names no profile' ;; esac
out=$(FAKE_AUTOS="$(autos "$PRE")" ssv "$T/profile-b/skills/hi-crew")
check 'watch installed from one profile reads ok from another' "$(r "$out" watch)" ok
rm -f "$FAKE_PRE_LOG"
ORCA_CLI_COMMAND="$T/bin/setuporca" bash "$T/profile-b/skills/hi-crew/lib/crew.sh" watch-install >/dev/null
check 'watch-install writes the same precheck from either profile' "$(cat "$FAKE_PRE_LOG" 2>/dev/null)" "$PRE"
unset FAKE_PRE_LOG
printf '{"crew":{"agent":"codex","model":null,"effort":"low"}}\n' >"$HIGHNESS_CONFIG"
out=$(ss)
check 'setup-status: crew.agent set' "$(r "$out" crew.agent)" set
check 'setup-status: crew.model null → default on purpose' "$(r "$out" crew.model)" default
check 'setup-status: an effort no start would take → wrong' "$(r "$out" crew.effort)" wrong
printf '{"crew":{"effort":"low"}}\n' >"$HIGHNESS_CONFIG"
check 'setup-status: crew.effort set' "$(r "$(ss)" crew.effort)" set
rm -f "$HIGHNESS_CONFIG"


exit $fail
