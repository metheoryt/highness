#!/usr/bin/env bash
# crew.sh deliver (lib/answers.sh): an answer given while the asking Dispatch is dead reaches the
# ticket's next worker, once, with one choice record — after a resume, an adopt, a fresh dispatch
# and a follow-up; a fenced session binds the Run; a second answer replaces the first — against a
# fake Orca that keeps Orca 1.4.311's rules for reply and send.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" ORCA_TERMINAL_HANDLE=term_coord
unset ORCA_AGENT_SESSION_ID HI_NO_BIND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] is there" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }
S="$T/state/crew"
mkdir -p "$T/bin" "$T/root" "$T/ws" "$T/o" "$S/specs" "$S/handles" "$S/roots"
echo '{"crew":{"process":"TEAM PROCESS","agent":"claude","pr_state":"echo {}"}}' >"$T/user.json"
echo run_a >"$S/run"; echo "$T/root" >"$S/roots/run_a"; echo term_coord >"$S/handles/run_a"
git -C "$T/ws" init -q 2>/dev/null; git -C "$T/ws" checkout -q -b feat/x 2>/dev/null
git -C "$T/ws" -c user.name=t -c user.email=t@t commit -q --allow-empty -m head
echo 'THE SPEC' >"$S/specs/K-1.md"; echo task >"$T/task.md"

# The fake keeps, under $T/o: a file per Dispatch holding its state and stage (none: not found),
# the first answer of each question, `bound` (whose terminal the Run is bound to), `sent` (what
# went to a worker: reply|send, target, body), and inbox.json.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
o=$FAKE_T/o; sub="$1 $2"; all="$*"
fail() { printf '{"ok":false,"error":{"code":"%s","message":"%s"}}\n' "$1" "${2:-$1}"; exit 1; }
shift 2
while [ $# -gt 0 ]; do
  case "$1" in --id) id=$2 ;; --to) to=${2#dispatch:} ;; --for) ask=$2 ;; --dispatch) d=$2 ;; --body-file) bf=$2 ;; esac
  shift
done
printf '%s\n' "$all" >>"$o/calls"
case "$sub" in
  "orchestration reply"|"orchestration send"|"orchestration worker-start")
    [ "$(cat "$o/bound")" = "${ORCA_TERMINAL_HANDLE:-term_coord}" ] || fail consumer_fenced 'This caller is not bound to Run run_a' ;;
esac
case "$sub" in
  "orchestration run-use") [ ! -e "$o/nobind" ] || fail run_locked 'cannot bind'
    printf '%s' "$ORCA_TERMINAL_HANDLE" >"$o/bound"; echo '{"ok":true,"result":{}}' ;;
  "orchestration run-current") [ "$(cat "$o/bound")" = "$ORCA_TERMINAL_HANDLE" ] && echo '{"ok":true,"result":{"runId":"run_a"}}' || echo '{"ok":true,"result":{"runId":null}}' ;;
  "orchestration run-show") printf '{"ok":true,"result":{"run":{"coordinator_handle":"%s"}}}\n' "$(cat "$o/bound")" ;;
  "terminal show") case "$all" in *term_live*) c=true ;; *) c=false ;; esac
    printf '{"ok":true,"result":{"terminal":{"title":"Other tab","connected":%s}}}\n' "$c" ;;
  "orchestration worker-show") [ -f "$o/$d" ] || fail dispatch_not_found
    read -r st sg <"$o/$d"; printf '{"ok":true,"result":{"state":"%s","stage":"%s"}}\n' "$st" "$sg" ;;
  "orchestration reply")
    [ "$(cut -d' ' -f1 "$o/ctx_old")" = running ] || fail dispatch_inactive
    if [ -f "$o/$id.answer" ]; then cmp -s "$bf" "$o/$id.answer" || fail answer_conflict; else cp "$bf" "$o/$id.answer"; fi
    { printf 'reply %s ' "$id"; cat "$bf"; echo; } >>"$o/sent"; echo '{"ok":true,"result":{}}' ;;
  "orchestration send") [ ! -e "$o/unverifiable" ] || fail worker_unverifiable 'cannot tell whether the worker still runs'
    { printf 'send %s %s ' "$to" "$ask"; cat "$bf"; echo; } >>"$o/sent"
    case "$(cut -d' ' -f1 "$o/$to")" in
      running) echo '{"ok":true,"result":{"message":{"id":"msg_m"}}}' ;;
      *) echo 'running running' >"$o/ctx_fu"; echo '{"ok":true,"result":{"dispatchId":"ctx_fu","taskId":"task_fu","delivery":"follow_up"}}' ;;
    esac ;;
  "orchestration worker-start") echo 'running running' >"$o/ctx_new"
    echo '{"ok":true,"result":{"dispatchId":"ctx_new","taskId":"task_new","runId":"run_a","state":"ready"}}' ;;
  "orchestration inbox") [ ! -e "$o/down" ] || exit 1; cat "$o/inbox.json" ;;
  "account list") echo '{"ok":true,"result":{"claude":{"systemDefaultOrganizationUuid":"org-1"}}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "pr view") cat "$FAKE_T/prview" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$T/bin/fakeorca" "$T/bin/gh"
export PATH="$T/bin:$PATH" ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_T="$T" HI_CLAUDE_DIRS="$T/none"
jq -n --arg h "$(git -C "$T/ws" rev-parse HEAD)" '{url: "https://github.com/o/r/pull/7", state: "OPEN", title: "T", headRefName: "feat/x",
  headRefOid: $h, baseRefName: "main", isCrossRepository: false}' >"$T/prview"
echo '{"body":"Take B","points":[{"question":"A or B?","options":[{"name":"B"}],"took":"option","picked":"B","reply":"B"}]}' >"$T/r"
echo '{"body":"No, A","points":[{"question":"A or B?","took":"option","picked":"A","reply":"A"}]}' >"$T/r2"

say() { # <json message>…: what the inbox holds beside the question
  local IFS=,; printf '{"ok":true,"result":{"messages":[{"id":"q1","run_id":"run_a","type":"question","thread_id":"q1","created_at":"2026-01-01T01:00:00Z","body":"A or B?\\nThe long part.","payload":"{\\"dispatchId\\":\\"ctx_old\\"}"}%s]}}' "${*:+,$*}" >"$T/o/inbox.json"
}
fresh() { # <ctx_old's state and stage>: ticket K-1 with one question asked under ctx_old
  rm -rf "$T/state/register" "$T/state/log.jsonl" "$S/answers" "$S/unsent" "$S/actions" "$T/o"; mkdir -p "$T/o"
  echo "$1" >"$T/o/ctx_old"; printf term_coord >"$T/o/bound"; : >"$T/o/sent"; say
  bash "$C" record K-1 "$(jq -nc --arg w "$T/ws" --arg r "$T/root" --arg s "$S/specs/K-1.md" \
    '{title: "One", workspace: $w, run: "run_a", dispatch: "ctx_old", task: "task_old", agent: "claude", root: $r, spec: $s, orgs: {ctx_old: "org-1"}}')"
}
relay() { bash "$C" relay K-1 --id q1 "$@" 2>&1; }
sent() { grep -cE '^(reply|send) ' "$T/o/sent"; }
choices() { bash "$C" choices K-1 | jq -rs 'map(.picked) | join(",")'; }
DEAD='failed process_exited' LIVE='running running' DONE='succeeded settled'

# --- live: a plain reply, one choice, nothing the second time
fresh "$LIVE"
check 'live: relayed as a reply' "$(relay "$T/r")" 'relayed K-1 B → ctx_old'
check 'live: body verbatim' "$(cat "$T/o/sent")" 'reply q1 Take B'
has 'live: a repeat is told' "$(relay "$T/r")" 'already relayed'
out=$(bash "$C" deliver K-1 2>&1); check 'live: a second deliver sends nothing' "$? $out $(sent) $(choices)" '0  1 B'

# --- dead, then resumed
fresh "$DEAD"
out=$(relay "$T/r"); rc=$?
has 'dead: kept, and says what to do' "$rc $out" '2 crew: relay: the reply was not sent (kept, its choice recorded'
has 'dead: names resume' "$out" 'crew.sh resume K-1'
check 'dead: nothing went to the lost Dispatch' "$(sent)" 0
check 'dead: stranded shows it once' "$(bash "$C" stranded | jq -r '[.what, .ask, .question, .body] | join("|")')" 'undelivered|q1|A or B?|Take B'
relay "$T/r" >/dev/null; bash "$C" relay K-1 "$T/r" >/dev/null 2>&1
check 'dead: repeats record no second choice' "$(choices)" B
out=$(bash "$C" resume K-1 2>/dev/null)
check 'resume: stdout is the receipt alone' "$(printf '%s' "$out" | jq -r .result.dispatchId)" ctx_new
has 'resume: the new worker gets the answer' "$(cat "$T/o/sent")" "$(printf "send ctx_new q1 The person's answer to a question asked earlier on this ticket:\n\n> A or B?\n> The long part.\n\nTake B")"
check 'resume: sent once, one choice, nothing stranded' "$(sent) $(choices) $(bash "$C" stranded)" '1 B '
bash "$C" deliver K-1 >/dev/null; bash "$C" record K-1 '{"dispatch":"ctx_new"}'
check 'resume: delivering again sends nothing' "$(sent)" 1

# --- dead, then adopted (the ticket closed in between), then a fresh dispatch
fresh "$DEAD"; relay "$T/r" >/dev/null; bash "$C" close K-1
out=$(bash "$C" adopt K-1 --pr https://github.com/o/r/pull/7 --workspace "$T/ws" 2>&1) || no "adopt: $out"
check 'adopt: the new worker gets it, once, one choice' "$(cut -d' ' -f1-3 "$T/o/sent" | head -1) $(sent) $(choices)" 'send ctx_new q1 1 B'
fresh "$DEAD"; relay "$T/r" >/dev/null; bash "$C" close K-1
out=$(bash "$C" dispatch K-1 --kind review --title T --workspace "$T/ws" --task-file "$T/task.md" 2>&1) || no "dispatch: $out"
check 'fresh dispatch: the new worker gets it, once, one choice' "$(cut -d' ' -f1-3 "$T/o/sent" | head -1) $(sent) $(choices)" 'send ctx_new q1 1 B'

# --- finished: a follow-up, its new Dispatch recorded
fresh "$DONE"
check 'finished: relayed as a follow-up' "$(relay "$T/r")" 'relayed K-1 B → ctx_fu'
check 'finished: the follow-up is recorded' "$(bash "$C" get K-1 | jq -r '.dispatch + " " + .task')" 'ctx_fu task_fu'
check 'finished: one send, one choice' "$(sent) $(choices)" '1 B'
fresh "$DONE"; : >"$T/o/unverifiable"; relay "$T/r" >/dev/null
out=$(bash "$C" deliver K-1 2>&1); rc=$?
has 'finished, Orca refuses the send: says why, exit 1' "$rc $out" '1 crew: deliver: K-1: the answer to q1 is not delivered: {"ok":false,"error":{"code":"worker_unverifiable"'
check 'finished, Orca refuses the send: kept, the dispatch unchanged' \
  "$(jq -r .status "$S/answers/K-1.jsonl") $(bash "$C" get K-1 | jq -r .dispatch) $(choices)" 'kept ctx_old B'
rm "$T/o/unverifiable"; check 'and sent once Orca takes it' "$(bash "$C" deliver K-1)" 'delivered K-1 q1 → ctx_fu'
fresh 'failed settled'; say '{"id":"w1","run_id":"run_a","type":"worker_done","created_at":"2026-01-01T02:00:00Z","payload":"{\"dispatchId\":\"ctx_old\",\"outcome\":\"failed\"}"}'
check 'reported as failed: still a follow-up' "$(relay "$T/r")" 'relayed K-1 B → ctx_fu'
fresh 'failed settled'; relay "$T/r" >/dev/null
check 'failed with no report: lost, nothing sent' "$(sent)" 0

# --- a second answer
fresh "$DEAD"; relay "$T/r" >/dev/null; relay --again "$T/r2" >/dev/null; bash "$C" resume K-1 >/dev/null 2>&1
check '--again while the first waits: only the second goes out' "$(sent) $(grep -c 'No, A' "$T/o/sent") $(choices)" '1 1 B,A'
fresh "$LIVE"; relay "$T/r" >/dev/null
has '--again to a live asker: Orca takes one reply, so it goes as mail' "$(relay --again "$T/r2" >/dev/null; tail -n +2 "$T/o/sent")" 'send ctx_old q1'

# --- delivered to a worker that died without a word: the next one gets it
fresh "$LIVE"; relay "$T/r" >/dev/null; echo "$DEAD" >"$T/o/ctx_old"
check 'unheard: not sent again to the same Dispatch' "$(bash "$C" deliver K-1 2>&1; sent)" 1
bash "$C" resume K-1 >/dev/null 2>&1
has 'unheard: the resumed worker gets it, told it is a repeat' "$(tail -n +2 "$T/o/sent")" 'send ctx_new q1 Sent again:'
fresh "$LIVE"; relay "$T/r" >/dev/null; echo "$DEAD" >"$T/o/ctx_old"
say '{"id":"s1","run_id":"run_a","type":"status","created_at":"2999-01-01T00:00:00Z","payload":"{\"dispatchId\":\"ctx_old\"}"}'
bash "$C" resume K-1 >/dev/null 2>&1; check 'heard: not sent again' "$(sent)" 1

# --- the same while Orca's inbox cannot be read, crew.inbox off: the watch sends it later (highness#701)
fresh "$LIVE"; relay "$T/r" >/dev/null; echo "$DEAD" >"$T/o/ctx_old"; : >"$T/o/down"
err=$(bash "$C" resume K-1 2>&1 >/dev/null); check 'unread: not sent at the resume' "$(sent)" 1
has 'unread: said, not passed over' "$err" 'cannot be read from Orca now; the watch looks again'
bash "$C" deliver K-1 >/dev/null 2>&1; check 'unread: deliver says it is not done' "$?" 1
rm "$T/o/down"; bash "$C" watch >/dev/null 2>&1; bash "$C" watch >/dev/null 2>&1
check 'unread: the watch sends it once Orca is read, once' "$(sent)" 2
has 'unread: as a repeat' "$(tail -n +2 "$T/o/sent")" 'send ctx_new q1 Sent again:'

# --- an action's outcome travels the same way
fresh "$DEAD"; echo 'echo step done' >"$T/step.sh"; a=$(bash "$C" action K-1 "$T/step.sh")
relay --action "$a" --head "$(git -C "$T/ws" rev-parse HEAD)" "$T/r" >/dev/null
check 'action: ran, not told yet' "$(jq -r '"\(.status) \(.delivered)"' "$S/actions/K-1/$a.json")" 'applied false'
bash "$C" resume K-1 >/dev/null 2>&1
has 'action: the next worker hears the outcome' "$(cat "$T/o/sent")" "hi-crew ran action $a once"
check 'action: marked told' "$(jq -r .delivered "$S/actions/K-1/$a.json")" true

# --- fenced: another session, still open, holds the Run: it keeps it, and the answer is kept
fresh "$LIVE"; printf term_live >"$T/o/bound"; out=$(relay "$T/r" 2>&1)
has 'moved: the refusal says where' "$out" 'run_a moved to another session (tab: Other tab)'
has 'moved: and how to take it back' "$out" 'run --take run_a'
check 'moved: never taken, nothing sent' "$(grep -c run-use "$T/o/calls") $(cat "$T/o/bound") $(sent)" '0 term_live 0'
check 'moved: the answer waits for the session that has it' "$(bash "$C" stranded | jq -r .what)" undelivered
# --- fenced: the Run is bound to a terminal that closed (a session that came back in a new pane)
fresh "$LIVE"; echo term_other >"$T/o/bound"
has 'fenced: binds and goes through' "$(relay "$T/r")" 'relayed K-1 B → ctx_old'
check 'fenced: bound once, this Run' "$(grep -c 'run-use --id run_a' "$T/o/calls")" 1
fresh "$DEAD"; echo term_other >"$T/o/bound"; bash "$C" resume K-1 >/dev/null 2>&1
check 'fenced: resume binds too' "$(bash "$C" get K-1 | jq -r .dispatch)" ctx_new
fresh "$LIVE"; echo term_other >"$T/o/bound"; : >"$T/o/nobind"
has 'fenced, cannot bind: names the command' "$(relay "$T/r")" 'run --take run_a'
printf term_coord >"$T/o/bound"; check 'fenced, then bound by hand: the same relay sends it' "$(relay "$T/r") $(choices)" 'relayed K-1 B → ctx_old B'
fresh "$LIVE"; echo term_other >"$T/o/bound"; HI_NO_BIND=1 relay "$T/r" >/dev/null
check 'fenced in the watch: takes no Run' "$(grep -c run-use "$T/o/calls") $(cat "$T/o/bound")" '0 term_other'

# --- a crash between the answer and its choices; a dead lock; an older hi-crew's kept reply
fresh "$DEAD"; relay "$T/r" >/dev/null; rm "$T/state/log.jsonl"; relay "$T/r" >/dev/null
check 'crash before the choices: a repeat writes them' "$(choices)" B
fresh "$LIVE"; mkdir -p "$S/answers/K-1.lock"; (exit 0) & p=$!; wait "$p"; echo "$p" >"$S/answers/K-1.lock/pid"
check 'a dead holder'"'"'s lock is taken over, and released' "$(relay "$T/r") $(ls "$S/answers")" 'relayed K-1 B → ctx_old K-1.jsonl'
# The holder was killed and its id is another program's now (highness#730).
(exec -a unrelated sleep 300) & p=$!
fresh "$LIVE"; mkdir -p "$S/answers/K-1.lock"; echo "$p" >"$S/answers/K-1.lock/pid"
check 'a holder whose id another program has now: taken over' "$(HI_ANSWER_WAIT_TENTHS=5 relay "$T/r") $(ls "$S/answers")" 'relayed K-1 B → ctx_old K-1.jsonl'
kill "$p"; (exec -a "bash /x/crew.sh relay" sleep 300) & p=$!
fresh "$LIVE"; mkdir -p "$S/answers/K-1.lock"; echo "$p" >"$S/answers/K-1.lock/pid"
has 'one at work is waited for' "$(HI_ANSWER_WAIT_TENTHS=5 relay "$T/r" 2>&1; sent)" 'another session is sending its answers'
kill "$p"
fresh "$DEAD"; mkdir -p "$S/unsent"
echo '{"key":"K-1","at":"2026-01-01T01:30:00Z","ask":"q1","dispatch":"ctx_old","question":"A or B?","body":"OLD"}' >"$S/unsent/K-1.jsonl"
check 'an older kept reply is shown' "$(bash "$C" stranded | jq -r .what)" unsent
bash "$C" record K-1 '{"dispatch":"ctx_new"}'; bash "$C" deliver K-1
check 'an older kept reply is never sent' "$(sent)" 0

exit $fail
