#!/usr/bin/env bash
# crew.sh: facts, the Run id, open questions from a fake Orca inbox, spec rendering.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# XDG_CONFIG_HOME too: prefs.sh's default file lives there, and the person's own must not count.
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg"
# No hi wt.sh: no test here removes a workspace.
export HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# --- facts
bash "$C" record ABC-1 '{"title":"First","dispatch":"ctx_1"}' || no 'record creates'
bash "$C" record ABC-1 '{"pr":"https://forge/pr/1"}' || no 'record merges'
check 'merged facts keep old keys' "$(bash "$C" get ABC-1 | jq -r '.title + " " + .pr + " " + .key')" 'First https://forge/pr/1 ABC-1'
bash "$C" record ABC-2 '{"title":"Second"}'
check 'list shows both' "$(bash "$C" list | jq -r .key | sort | tr '\n' ' ')" 'ABC-1 ABC-2 '
bash "$C" close ABC-1
check 'close removes from list' "$(bash "$C" list | jq -r .key | tr '\n' ' ')" 'ABC-2 '
if bash "$C" get ABC-1 >/dev/null; then no 'closed facts not readable as open'; else ok 'closed facts not readable as open'; fi
if bash "$C" record '../evil' '{}' 2>/dev/null; then no 'bad key refused'; else ok 'bad key refused'; fi
if bash "$C" record ABC-3 '[1]' 2>/dev/null; then no 'non-object refused'; else ok 'non-object refused'; fi

# --- a failed send read as success (highness#200): a dispatch or task that is not Orca's id is refused
bash "$C" record ABC-200 '{"dispatch":"ctx_real","task":"task_real"}'
for bad in '{"dispatch":"null"}' '{"dispatch":null}' '{"dispatch":""}' '{"dispatch":"ctx_"}' '{"task":"null"}' \
    '{"task":""}' '{"pr":"https://forge/pr/200","dispatch":"null"}'; do
  if err=$(bash "$C" record ABC-200 "$bad" 2>&1); then no "record refuses $bad"; else ok "record refuses $bad"; fi
done
check 'refused: the old dispatch and task are kept, nothing else merged' \
  "$(bash "$C" get ABC-200 | jq -r '[.dispatch, .task, (.pr // "-")] | join(" ")')" 'ctx_real task_real -'
case "$err" in *'is not a ctx_ id'*'.ok'*'run --take'*) ok 'refused: says why and how to check' ;; *) no "refused: says why: $err" ;; esac
bash "$C" record ABC-200 '{"dispatch":"ctx_next","task":"task_next"}' || no 'record takes a real dispatch'
check 'a real dispatch replaces it' "$(bash "$C" get ABC-200 | jq -r '.dispatch + " " + .task')" 'ctx_next task_next'
bash "$C" close ABC-200

# --- choices: append-only, kept across close
bash "$C" choice ABC-1 '{"question":"q1","took":"option","picked":"A"}' || no 'choice appends'
bash "$C" choice ABC-2 '{"question":"q2","took":"own","reply":"neither: C"}' || no 'choice appends a second'
check 'choices lists every ticket' "$(bash "$C" choices | jq -r '.key + ":" + .took' | tr '\n' ' ')" 'ABC-1:option ABC-2:own '
check 'choices of one ticket, closed or not' "$(bash "$C" choices ABC-1 | jq -r '.question + " " + .picked')" 'q1 A'
check 'a choice carries a time' "$(bash "$C" choices ABC-2 | jq -r '.at | test("^[0-9]{4}-")')" 'true'
if bash "$C" choice ABC-1 '"x"' 2>/dev/null; then no 'non-object choice refused'; else ok 'non-object choice refused'; fi
if bash "$C" choice '../evil' '{}' 2>/dev/null; then no 'bad choice key refused'; else ok 'bad choice key refused'; fi

# --- a fake orca: run-current answers $FAKE_CURRENT, inbox prints a fixed inbox
mkdir -p "$T/bin"
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
if [ "$2" = worker-show ]; then
  case " ${FAKE_SETTLED:-} " in
    *" $4 "*) echo '{"ok":true,"result":{"state":"succeeded","stage":"settled"}}' ;;
    *) case " ${FAKE_GONE:-} " in
         *" $4 "*) echo '{"ok":false,"error":{"code":"dispatch_not_found"}}'; exit 1 ;;
         *) echo '{"ok":true,"result":{"state":"running","stage":"running"}}' ;;
       esac ;;
  esac
  exit 0
fi
if [ "$2" = reply ]; then
  if [ "$5" = --body-file ]; then body=$(cat "$6"); else body=$6; fi
  printf '%s|%s\n' "$4" "$body" >>"$FAKE_SENT"; echo '{"ok":true,"result":{}}'; exit 0
fi
if [ "$1" = terminal ]; then
  case " ${FAKE_TERMS:-} " in
    *" $4 "*) echo '{"ok":true,"result":{"terminal":{}}}' ;;
    *) echo '{"ok":false,"error":{"code":"terminal_handle_stale"}}'; exit 1 ;;
  esac
  exit 0
fi
if [ -n "${FAKE_INBOX:-}" ] && [ "$2" = inbox ]; then cat "$FAKE_INBOX"; exit 0; fi
if [ "$2" = run-current ]; then
  [ -n "${FAKE_CURRENT:-}" ] || { echo '{"ok":true,"result":{"runId":null}}'; exit 0; }
  printf '{"ok":true,"result":{"runId":"%s"}}\n' "$FAKE_CURRENT"; exit 0
fi
cat <<'JSON'
{"ok":true,"result":{"messages":[
 {"id":"msg_q1","run_id":"run_abc123","type":"question","thread_id":"msg_q1","created_at":"2026-01-01T10:00:00Z","body":"Answered one?\nmore","payload":"{\"dispatchId\":\"ctx_a\"}"},
 {"id":"msg_r1","run_id":"run_abc123","type":"status","thread_id":"msg_q1","created_at":"2026-01-01T10:05:00Z","body":"yes","payload":null},
 {"id":"msg_q2","run_id":"run_abc123","type":"question","thread_id":"msg_q2","created_at":"2026-01-01T11:00:00Z","body":"Open one?\nsecond line","payload":"{\"dispatchId\":\"ctx_b\"}"},
 {"id":"msg_q3","run_id":"run_other","type":"question","thread_id":"msg_q3","created_at":"2026-01-01T12:00:00Z","body":"Other run","payload":"{}"},
 {"id":"msg_e1","run_id":"run_abc123","type":"escalation","thread_id":null,"created_at":"2026-01-01T13:00:00Z","body":"Stopped: no token","payload":"{\"dispatchId\":\"ctx_c\"}"},
 {"id":"msg_e2","run_id":"run_abc123","type":"escalation","thread_id":null,"created_at":"2026-01-01T09:00:00Z","body":"Stopped early","payload":"{\"dispatchId\":\"ctx_a\"}"},
 {"id":"msg_d1","run_id":"run_abc123","type":"worker_done","thread_id":null,"created_at":"2026-01-01T09:30:00Z","subject":"Done A","body":"x","payload":"{\"dispatchId\":\"ctx_a\",\"outcome\":\"succeeded\"}"},
 {"id":"msg_d0","run_id":"run_abc123","type":"worker_done","thread_id":null,"created_at":"2026-01-01T08:00:00Z","subject":"Older A","body":"x","payload":"{\"dispatchId\":\"ctx_a\",\"outcome\":\"failed\"}"},
 {"id":"msg_g1","run_id":"run_def456","type":"decision_gate","thread_id":"msg_g1","created_at":"2026-01-01T14:00:00Z","body":"Deploy to prod?","payload":"{\"dispatchId\":\"ctx_d\"}"}
]}}
JSON
EOF
chmod +x "$T/bin/fakeorca"
export ORCA_CLI_COMMAND="$T/bin/fakeorca"

# --- this session's Run
if bash "$C" run >/dev/null; then no 'no run when Orca binds none'; else ok 'no run when Orca binds none'; fi
if FAKE_CURRENT=run_abc123 bash "$C" run >/dev/null; then no 'a Run hi-crew did not make is not ours'; else ok 'a Run hi-crew did not make is not ours'; fi
bash "$C" run run_abc123; bash "$C" run run_def456; bash "$C" run run_abc123
check 'registry keeps each Run once' "$(wc -l <"$HIGHNESS_STATE/crew/run" | tr -d ' ')" 2
check 'run: the Run bound to this session' "$(FAKE_CURRENT=run_def456 bash "$C" run)" 'run_def456'
if bash "$C" run notarun 2>/dev/null; then no 'bad run id refused'; else ok 'bad run id refused'; fi

# --- asks and reports across the open tickets' Runs
check 'asks: nothing without open tickets in a Run' "$(bash "$C" asks)" ''
bash "$C" record ABC-2 '{"run":"run_abc123"}'
bash "$C" record ABC-4 '{"run":"run_def456"}'
check 'runs: the open tickets'"'"' Runs' "$(bash "$C" runs | cut -f1 | tr '\n' ' ')" 'run_abc123 run_def456 '
check 'asks: open question, live escalation and gate of the open tickets'"'"' Runs only' "$(bash "$C" asks)" "$(printf 'msg_q2\tquestion\trun_abc123\tctx_b\t2026-01-01T11:00:00Z\tOpen one?\nmsg_e1\tescalation\trun_abc123\tctx_c\t2026-01-01T13:00:00Z\tStopped: no token\nmsg_g1\tdecision_gate\trun_def456\tctx_d\t2026-01-01T14:00:00Z\tDeploy to prod?')"
check 'reports: latest worker_done per dispatch' "$(bash "$C" reports)" "$(printf 'run_abc123\tctx_a\t2026-01-01T09:30:00Z\tsucceeded\tDone A')"
check 'asks: a settled worker'"'"'s question and gate drop out, its escalation stays' "$(FAKE_SETTLED='ctx_b ctx_c' FAKE_GONE=ctx_d bash "$C" asks | cut -f1 | tr '\n' ' ')" 'msg_e1 '
bash "$C" close ABC-4
check 'asks: a closed ticket'"'"'s Run drops out' "$(bash "$C" asks | cut -f1 | tr '\n' ' ')" 'msg_q2 msg_e1 '

# --- asks: Orca's "Worker stopped without reporting" (stopReason finished) folds into the
# Dispatch's open ask; with no open ask it shows only once the terminal is gone (highness#125)
stop() { # <id> <dispatch> <stopReason> <handle>
  printf ' {"id":"%s","run_id":"run_abc123","type":"escalation","thread_id":null,"created_at":"2026-01-02T10:00:00Z","subject":"Worker stopped without reporting","body":"Worker %s ended its turn","payload":"{\\"dispatchId\\":\\"%s\\",\\"handle\\":\\"%s\\",\\"stopReason\\":\\"%s\\"}"},\n' "$1" "$4" "$2" "$4" "$3"
}
{ echo '{"ok":true,"result":{"messages":['
  echo ' {"id":"msg_qf","run_id":"run_abc123","type":"question","thread_id":"msg_qf","created_at":"2026-01-02T09:00:00Z","body":"Which way?","payload":"{\"dispatchId\":\"ctx_f\"}"},'
  echo ' {"id":"msg_qj","run_id":"run_abc123","type":"question","thread_id":"msg_qj","created_at":"2026-01-02T09:00:00Z","body":"Answered?","payload":"{\"dispatchId\":\"ctx_j\"}"},'
  echo ' {"id":"msg_rj","run_id":"run_abc123","type":"status","thread_id":"msg_qj","created_at":"2026-01-02T09:10:00Z","body":"yes","payload":null},'
  echo ' {"id":"msg_qk","run_id":"run_abc123","type":"question","thread_id":"msg_qk","created_at":"2026-01-02T09:00:00Z","body":"Settled?","payload":"{\"dispatchId\":\"ctx_k\"}"},'
  stop msg_sf ctx_f finished term_f   # idle on its open ask, terminal gone: folded into the ask
  stop msg_sg ctx_g finished term_g   # no ask, terminal open: idle at its prompt, not lost
  stop msg_sh ctx_h finished term_h   # no ask, terminal gone: listed
  stop msg_si ctx_i errored term_i    # another stop reason: listed as before
  stop msg_sj ctx_j finished term_j   # its ask was answered: not open, terminal gone: listed
  stop msg_sk ctx_k finished term_k   # its ask's Dispatch settled: not open, terminal gone: listed
  # Orca's notice that the coordinator's turn ended without an answer is not one (highness#155)
  echo ' {"id":"msg_qr","run_id":"run_abc123","type":"question","thread_id":"msg_qr","created_at":"2026-01-02T09:00:00Z","body":"A person'"'"'s call?","payload":"{\"dispatchId\":\"ctx_r\"}"},'
  echo ' {"id":"msg_nr","run_id":"run_abc123","type":"status","thread_id":"msg_qr","created_at":"2026-01-02T09:00:01Z","subject":"Re: Question","body":"Your coordinator stopped without answering your question and has no worker running for it. Decide it yourself and say what you chose when you report. If an answer comes later, it still reaches you.","payload":null},'
  stop msg_sr ctx_r finished term_r   # idle on its ask Orca released: folded into the ask
  echo ' {"id":"msg_qw","run_id":"run_abc123","type":"question","thread_id":"msg_qw","created_at":"2026-01-02T09:00:00Z","body":"No reader?","payload":"{\"dispatchId\":\"ctx_w\"}"},'
  echo ' {"id":"msg_nw","run_id":"run_abc123","type":"status","thread_id":"msg_qw","created_at":"2026-01-02T09:00:01Z","body":"No one coordinates Run run_abc123 now, so no one will read your question. Decide it yourself and say what you chose when you report.","payload":null},'
  echo ' {"id":"msg_sn","run_id":"run_abc123","type":"escalation","thread_id":null,"created_at":"2026-01-02T10:00:00Z","body":"Stopped","payload":"{\"dispatchId\":\"ctx_n\",\"stopReason\":\"finished\"}"}'
  echo ']}}'
} >"$T/inbox-stops.json"
check 'asks: a stop notice folds into an open ask; alone only once the terminal is gone' \
  "$(FAKE_INBOX="$T/inbox-stops.json" FAKE_TERMS='term_g term_i' FAKE_SETTLED=ctx_k bash "$C" asks | cut -f1 | tr '\n' ' ')" \
  'msg_qf msg_sh msg_si msg_sj msg_sk msg_qr msg_qw msg_sn '
check 'asks: a stop notice keeps its columns' \
  "$(FAKE_INBOX="$T/inbox-stops.json" FAKE_TERMS='term_g term_i' FAKE_SETTLED=ctx_k bash "$C" asks | grep '^msg_sh')" \
  "$(printf 'msg_sh\tescalation\trun_abc123\tctx_h\t2026-01-02T10:00:00Z\tWorker term_h ended its turn')"
# The open asks outgrow a pipe, ctx_f first: a reader that quits at its match kills the writer
# with SIGPIPE, pipefail makes the match a miss, and the notice is listed (highness#478). A dispatch
# with a dot is not Orca's shape: it counts as live with no call and no file named after it.
long=$(printf '%100000s' '' | tr ' ' .)
{ sed '$d' "$T/inbox-stops.json"
  for i in 1 2 3 4 5; do
    printf ',{"id":"msg_long%s","run_id":"run_abc123","type":"question","thread_id":"msg_long%s","created_at":"2026-01-02T09:00:00Z","body":"Long?","payload":"{\\"dispatchId\\":\\"ctx_%s%s\\"}"}\n' "$i" "$i" "$i" "$long"
  done
  echo ']}}'
} >"$T/inbox-long.json"
check 'asks: a stop notice folds into an open ask however long the list of asks' \
  "$(FAKE_INBOX="$T/inbox-long.json" FAKE_TERMS='term_g term_i' FAKE_SETTLED=ctx_k bash "$C" asks | cut -f1 | tr '\n' ' ')" \
  'msg_qf msg_sh msg_si msg_sj msg_sk msg_qr msg_qw msg_sn msg_long1 msg_long2 msg_long3 msg_long4 msg_long5 '
# An ask Orca released (its "Decide it yourself" notice) stays the ticket's open ask for relay,
# is no answer sent without relay, and is unanswered once its worker is gone (highness#155).
bash "$C" record ABC-155 '{"run":"run_abc123","dispatch":"ctx_r"}'
check 'gaps: Orca'"'"'s release notice is no answer sent without relay' \
  "$(FAKE_INBOX="$T/inbox-stops.json" bash "$C" choices --gaps | grep -c 'msg_q[rw]')" 0
check 'stranded: a released ask whose worker is gone is unanswered, not unheard' \
  "$(FAKE_INBOX="$T/inbox-stops.json" FAKE_GONE=ctx_r bash "$C" stranded | jq -r 'select(.key == "ABC-155") | .what + " " + .ask')" 'unanswered msg_qr'
: >"$T/sent-r"; printf '{"body":"The person: A.","points":[]}' >"$T/r-r"
check 'relay: with no --id, finds the ask Orca released' \
  "$(FAKE_INBOX="$T/inbox-stops.json" FAKE_SENT="$T/sent-r" bash "$C" relay ABC-155 "$T/r-r" >/dev/null 2>&1; cut -d'|' -f1 "$T/sent-r")" 'msg_qr'
bash "$C" close ABC-155

# --- relay: the reply and its choice lines in one step; --gaps: answers sent any other way
export FAKE_SENT="$T/sent"; : >"$FAKE_SENT"
bash "$C" record ABC-2 '{"dispatch":"ctx_b"}'
bash "$C" record ABC-6 '{"run":"run_abc123","dispatch":"ctx_a"}'; bash "$C" close ABC-6
check 'gaps: a reply sent without relay, keyed through closed facts' "$(bash "$C" choices --gaps)" "$(printf 'ABC-6\tmsg_q1\t2026-01-01T10:05:00Z\tAnswered one?')"
# The choice lines as stored: decision records in the log, marked crew "choice", the register's
# fields taken off. A line a fixture appends to the old crew/choices.jsonl is folded in first.
stored() { bash "$C" choices >/dev/null; jq -c 'select(.crew == "choice") | del(.kind, .crew, .entry)' "$HIGHNESS_STATE/log.jsonl"; }
lines() { stored | wc -l | tr -d ' '; }
n0=$(lines)
printf '{"points":[]}' >"$T/r-bad"
if bash "$C" relay ABC-2 "$T/r-bad" 2>/dev/null; then no 'relay refuses a reply file with no body'; else ok 'relay refuses a reply file with no body'; fi
printf '{"body":"yes","points":[]}' >"$T/r-min"
if bash "$C" relay ABC-2 --id msg_e1 "$T/r-min" 2>/dev/null; then no 'relay refuses an escalation'; else ok 'relay refuses an escalation'; fi
check 'relay: nothing sent or recorded on a refusal' "$(wc -c <"$FAKE_SENT" | tr -d ' ') $(lines)" "0 $n0"
# The worker gone: the answer is kept, its choice recorded once (deliver_test.sh has the rest).
bash "$C" record ABC-156 '{"run":"run_abc123","dispatch":"ctx_b"}'
case "$(FAKE_GONE=ctx_b bash "$C" relay ABC-156 --id msg_q2 "$T/r-min" 2>&1; echo "exit $?")" in
  *'was not sent (kept'*'exit 2') ok 'relay fails when the worker is gone' ;; *) no 'relay fails when the worker is gone' ;; esac
check 'relay: nothing sent, the reply kept, the choice recorded' \
  "$(wc -c <"$FAKE_SENT" | tr -d ' ') $(jq -r '[.ask, .asked_by, .body, .question, .status] | join("|")' "$HIGHNESS_STATE/crew/answers/ABC-156.jsonl") $(( $(lines) - n0 ))" \
  "0 msg_q2|ctx_b|yes|Open one?|kept 1"
bash "$C" close ABC-156
n0=$(lines)
jq -n '{body: "The person'"'"'s decisions:\n(1) A.\n(2) their own: C.",
  points: [{question: "first", options: [{name: "A", loses: "x", leans_on: "no rule: x vs y"}], took: "option", picked: "A", reply: "A"},
           {question: "second", took: "own", picked: "C", reply: "neither: C"}]}' >"$T/r-two"
check 'relay: finds the one open ask, and success is one line' \
  "$(bash "$C" relay ABC-2 "$T/r-two" || no 'relay finds the ticket'"'"'s one open ask')" 'relayed ABC-2 A, C → ctx_b'
check 'relay: the reply went to that ask, body verbatim' "$(head -1 "$FAKE_SENT")" "msg_q2|$(jq -r .body "$T/r-two" | head -1)"
check 'relay: one choice line per point' "$(( $(lines) - n0 ))" 2
check 'relay: a line carries the point, the ask and what was sent' \
  "$(bash "$C" choices ABC-2 | tail -2 | jq -r '[.key, .question, .took, .picked, .reply, .ask, .run, .dispatch, .asked_at, .ask_body, (.sent | split("\n")[0]), (.options // [] | length | tostring)] | join("|")' | tr '\n' ' ')" \
  "ABC-2|first|option|A|A|msg_q2|run_abc123|ctx_b|2026-01-01T11:00:00Z|Open one? second line|The person's decisions:|1 ABC-2|second|own|C|neither: C|msg_q2|run_abc123|ctx_b|2026-01-01T11:00:00Z|Open one? second line|The person's decisions:|0 "
check 'relay: a point with no recommended records null, and as_recommended is null' \
  "$(bash "$C" choices ABC-2 | tail -2 | jq -r '[(.recommended | tostring), (.as_recommended | tostring)] | join("|")' | tr '\n' ' ')" 'null|null null|null '
check 'relay: the stored line carries recommended, not the derived as_recommended' \
  "$(stored | tail -1 | jq -r '[has("recommended"), has("as_recommended")] | map(tostring) | join(" ")')" 'true false'
jq -n '{body: "decisions", points: [
  {question: "r1", options: [{name: "A"}, {name: "B"}], recommended: "A", took: "option", picked: "a ", reply: "yes"},
  {question: "r2", options: [{name: "A"}, {name: "B"}], recommended: "A", took: "option", picked: "B", reply: "B"},
  {question: "r3", recommended: "A", took: "own", picked: "C", reply: "C"},
  {question: "r4", recommended: "A", took: "reframed", reply: "wrong question"}]}' >"$T/r-rec"
bash "$C" relay ABC-2 --id msg_q2 --again "$T/r-rec" >/dev/null || no 'relay with recommended options'
check 'relay: recommended recorded; as recommended, against, own and reframed read apart' \
  "$(bash "$C" choices ABC-2 | tail -4 | jq -r '[.question, .recommended, (.as_recommended | tostring)] | join("|")' | tr '\n' ' ')" \
  'r1|A|true r2|A|false r3|A|false r4|A|false '
# One reply over several points: a choice line per point, each covered by the shared reply unless
# the point says otherwise.
n0=$(lines); prev=$(bash "$C" choices ABC-2 | tail -1 | jq -r .at)
jq -n '{body: "yes, send it; but for s3 C", reply: "yes, send it; but for s3 C", points: [
  {question: "s1", options: [{name: "A"}, {name: "B"}], recommended: "A"},
  {question: "s2", recommended: "B"},
  {question: "s3", recommended: "A", took: "own", picked: "C", reply: "but for s3 C"},
  {question: "s4", recommended: "A", picked: "B"}]}' >"$T/r-shared"
check 'relay: a shared reply prints what each point took' "$(bash "$C" relay ABC-2 --id msg_q2 --again "$T/r-shared")" \
  "relayed ABC-2 A, B, C, B (again, supersedes $prev) → ctx_b"
check 'relay: a shared reply writes one line per point' "$(( $(lines) - n0 ))" 4
check 'relay: covered points take the recommended option and the reply verbatim; a point of its own is kept' \
  "$(bash "$C" choices ABC-2 | tail -4 | jq -r '[.question, .took, .picked, .reply, (.covered | tostring), (.as_recommended | tostring)] | join("|")' | tr '\n' ' ')" \
  's1|option|A|yes, send it; but for s3 C|true|true s2|option|B|yes, send it; but for s3 C|true|true s3|own|C|but for s3 C|null|false s4|option|B|yes, send it; but for s3 C|true|false '
n0=$(lines); : >"$FAKE_SENT"
jq -n '{body: "yes", reply: "yes", points: [{question: "t1", recommended: "A"}, {question: "t2"}]}' >"$T/r-norec"
case "$(bash "$C" relay ABC-2 --id msg_q2 --again "$T/r-norec" 2>&1; echo "exit $?")" in
  *'covers point 2 (t2)'*'Nothing sent'*'exit 2') ok 'relay: a shared reply over a point with nothing to take is refused' ;;
  *) no 'relay: a shared reply over a point with nothing to take is refused' ;; esac
jq -n '{body: "yes", reply: 5, points: [{question: "t1", recommended: "A"}]}' >"$T/r-badreply"
if bash "$C" relay ABC-2 --id msg_q2 --again "$T/r-badreply" 2>/dev/null; then no 'relay refuses a reply that is not a string'; else ok 'relay refuses a reply that is not a string'; fi
check 'relay: a refused shared reply sends and records nothing' "$(wc -c <"$FAKE_SENT" | tr -d ' ') $(lines)" "0 $n0"
# An option that leans on no rule names the trade-off it decides (highness#240): a bare one, an
# empty tail, another case, or a tail with no "vs" is refused, naming the form; nothing goes out.
for lo in 'no rule' 'no rule:' 'No Rule' '  no rule.' 'no rule: size'; do
  jq -n --arg lo "$lo" '{body: "B.", points: [{question: "t1", options: [{name: "A", leans_on: "values.md › Small diffs"}],
    took: "option", picked: "A", reply: "A"}, {question: "t2", options: [{name: "A", leans_on: "values.md › Small diffs"},
    {name: "B", loses: "a wide diff", leans_on: $lo}], took: "option", picked: "B", reply: "B"}]}' >"$T/r-norule"
  case "$(bash "$C" relay ABC-2 --id msg_q2 --again "$T/r-norule" 2>&1; echo "exit $?")" in
    *'point 2 option "B" leans on a bare `no rule`'*'`no rule: <what this option favours> vs <what it gives up>`'*'Nothing sent'*'exit 2')
      ok "relay: leans on '$lo' is refused, naming the form" ;;
    *) no "relay: leans on '$lo' is refused, naming the form" ;; esac
done
check 'relay: a bare no rule sends and records nothing' "$(wc -c <"$FAKE_SENT" | tr -d ' ') $(lines)" "0 $n0"
jq '.points[1].options[1].leans_on = "No rule: one more file vs. a wide diff"' "$T/r-norule" >"$T/r-rule"
check 'relay: no rule with its trade-off goes out' "$(bash "$C" relay ABC-2 --id msg_q2 --again "$T/r-rule" 2>&1 | cut -d' ' -f1-4)" 'relayed ABC-2 A, B'
n0=$(lines); : >"$FAKE_SENT"
# A line recorded before the form was required keeps its bare no rule and reads back as written.
printf '%s\n' '{"key":"ABC-2","at":"2026-01-01T00:00:01Z","question":"old","options":[{"name":"B","leans_on":"no rule"}],"took":"option","picked":"B","reply":"B"}' \
  >>"$HIGHNESS_STATE/crew/choices.jsonl"
check 'choices: an old line with a bare no rule reads back unchanged' \
  "$(bash "$C" choices ABC-2 | jq -r 'select(.question == "old") | .options[0].leans_on')" 'no rule'
n0=$(lines)
# A line written before replies were split bundles several points; it still reads.
printf '%s\n' '{"key":"ABC-1","at":"2026-01-01T00:00:00Z","question":"five points: ship, notes, docs, tag, post","took":"option","picked":"yes, send it","reply":"yes, send it","ask":"msg_old","dispatch":"ctx_old"}' \
  '{"key":"ABC-1","at":"2026-01-01T00:00:01Z","question":"two points: a, b","took":"option","picked":"A","recommended":"A","reply":"yes"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
check 'choices: old bundled lines still read, as_recommended derived as before' \
  "$(bash "$C" choices ABC-1 | tail -2 | jq -r '[.picked, (.as_recommended | tostring), (has("covered") | tostring)] | join("|")' | tr '\n' ' ')" \
  'yes, send it|null|false A|true|false '
bash "$C" choice ABC-1 '{"question":"q3","took":"option","picked":"A","recommended":"A"}'
check 'choice: a line written by hand derives as_recommended too' "$(bash "$C" choices ABC-1 | tail -1 | jq -r .as_recommended)" true
printf '%s\n' '{"key":"ABC-1","at":"2026-01-01T00:00:00Z","question":"old","took":"option","picked":"A"}' >>"$HIGHNESS_STATE/crew/choices.jsonl"
check 'choices: an old line without recommended still reads, as_recommended null' \
  "$(bash "$C" choices ABC-1 | tail -1 | jq -r '[.question, .picked, (has("recommended") | tostring), (.as_recommended | tostring)] | join("|")')" 'old|A|false|null'
bash "$C" relay ABC-6 --id msg_q1 "$T/r-min" >/dev/null || no 'relay with --id'
check 'relay: no points still leaves one line' "$(bash "$C" choices ABC-6 | jq -r '[.ask, (.took // "null"), .sent] | join("|")')" 'msg_q1|null|yes'
check 'gaps: a relayed answer is no gap' "$(bash "$C" choices --gaps)" ''

# --- relay is idempotent per ask: one answer handed over twice is sent once; --again supersedes
: >"$FAKE_SENT"; n0=$(lines); first=$(stored | tail -1 | jq -r .at)
case "$(bash "$C" relay ABC-6 --id msg_q1 "$T/r-min" 2>&1; echo "exit $?")" in
  "already relayed $first (ABC-6 msg_q1)"*'exit 0') ok 'relay: a repeat says when it was relayed, exit 0' ;;
  *) no 'relay: a repeat says when it was relayed, exit 0' ;; esac
check 'relay: a repeat sends nothing and records nothing' "$(wc -c <"$FAKE_SENT" | tr -d ' ') $(lines)" "0 $n0"
printf '{"body":"changed my mind: B","points":[{"question":"q","took":"option","picked":"B","reply":"B"}]}' >"$T/r-again"
check 'relay --again: sends, and says it supersedes' "$(bash "$C" relay ABC-6 --id msg_q1 --again "$T/r-again")" \
  "relayed ABC-6 B (again, supersedes $first) → ctx_a"
check 'relay --again: one message sent, one new line naming the answer it supersedes' \
  "$(wc -l <"$FAKE_SENT" | tr -d ' ') $(( $(lines) - n0 )) $(stored | tail -1 | jq -r '[.ask, .picked, .supersedes] | join("|")')" \
  "1 1 msg_q1|B|$first"
# With no --id: an answered ask is no open one, so a repeat finds none; it is told as a repeat.
bash "$C" record ABC-16 '{"run":"run_abc123","dispatch":"ctx_a"}'
bash "$C" relay ABC-16 --id msg_q1 "$T/r-min" >/dev/null || no 'relay ABC-16'
: >"$FAKE_SENT"; n0=$(lines)
case "$(bash "$C" relay ABC-16 "$T/r-min" 2>&1; echo "exit $?")" in
  'already relayed '*' (msg_q1); ABC-16 has no open question'*'exit 0') ok 'relay with no --id: a repeat is told, exit 0' ;;
  *) no 'relay with no --id: a repeat is told, exit 0' ;; esac
check 'relay with no --id: a repeat sends and records nothing' "$(wc -c <"$FAKE_SENT" | tr -d ' ') $(lines)" "0 $n0"
bash "$C" record ABC-17 '{"run":"run_abc123","dispatch":"ctx_a"}'
case "$(bash "$C" relay ABC-17 "$T/r-min" 2>&1; echo "exit $?")" in
  *'has no open question; pass --id'*'exit 2') ok 'relay with no --id and nothing relayed: still refused' ;;
  *) no 'relay with no --id and nothing relayed: still refused' ;; esac
bash "$C" close ABC-16; bash "$C" close ABC-17

# --- actions: a step that needs a person's yes, prepared by the worker, run once by relay --action
W="$T/ws"; git init -q "$W"; git -C "$W" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
bash "$C" record ABC-2 "{\"workspace\":\"$W\",\"root\":\"$W\"}"
printf '#!/bin/sh\ncase "$(cat)" in *DENYME*) echo '"'"'{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"no DENYME"}}'"'"' ;; esac\n' >"$T/guard"
export HI_GUARD="$T/guard"
printf 'echo ran >>"%s"\necho step done\n' "$T/ran" >"$T/step.sh"
aid=$(bash "$C" action ABC-2 "$T/step.sh") || no 'action stores a script'
check 'action: pinned to the workspace HEAD, prepared' "$(bash "$C" action-show ABC-2 | cut -f2,4)" "$(printf 'prepared\t%s' "$(git -C "$W" rev-parse HEAD)")"
check 'action-show: the script verbatim after ---' "$(bash "$C" action-show ABC-2 "$aid" | sed -n '/^---$/,$p' | sed 1d)" "$(cat "$T/step.sh")"
if [ -w "$HIGHNESS_STATE/crew/actions/ABC-2/$aid.sh" ]; then no 'action: the stored copy is read-only'; else ok 'action: the stored copy is read-only'; fi
if bash "$C" action-show ABC-2 '../x' 2>/dev/null; then no 'action-show refuses a bad id'; else ok 'action-show refuses a bad id'; fi
: >"$FAKE_SENT"
bash "$C" relay ABC-2 --id msg_q2 --again --action "$aid" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" >/dev/null || no 'relay --action'
check 'relay --action: ran once, in the workspace' "$(cat "$T/ran")" ran
case "$(head -1 "$FAKE_SENT")" in "msg_q2|hi-crew ran action $aid once"*) ok 'relay --action: the worker hears the outcome first' ;; *) no 'relay --action: the worker hears the outcome first' ;; esac
case "$(cat "$FAKE_SENT")" in *'step done'*'do not run it yourself'*yes) ok 'relay --action: output, then the person'"'"'s words' ;; *) no 'relay --action: output, then the person'"'"'s words' ;; esac
check 'relay --action: applied and delivered' "$(bash "$C" action-show ABC-2 "$aid" | head -1) $(jq -r .delivered "$HIGHNESS_STATE/crew/actions/ABC-2/$aid.json")" "action $aid of ABC-2: applied true"
check 'relay --action: the choice names the action' "$(stored | tail -1 | jq -r .action)" "$aid"
: >"$FAKE_SENT"
case "$(bash "$C" relay ABC-2 --id msg_q2 --action "$aid" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" 2>&1; echo "exit $?")" in
  'already relayed '*'exit 0') ok 'relay --action: a repeated relay is told as relayed already' ;;
  *) no 'relay --action: a repeated relay is told as relayed already' ;; esac
case "$(bash "$C" relay ABC-2 --id msg_q2 --again --action "$aid" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" 2>&1; echo "exit $?")" in
  *'run already'*'exit 2') ok 'relay --action: a second run is refused' ;; *) no 'relay --action: a second run is refused' ;; esac
check 'relay --action: nothing ran or was sent the second time' "$(wc -l <"$T/ran" | tr -d ' ') $(wc -c <"$FAKE_SENT" | tr -d ' ')" '1 0'
refused() { # <name> <action id> <want in the outcome>
  : >"$FAKE_SENT"; rm -f "$T/ran"
  bash "$C" relay ABC-2 --id msg_q2 --again --action "$2" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" >/dev/null 2>&1 || { no "$1: relay failed"; return; }
  case "$(cat "$FAKE_SENT")" in *'did NOT run'*"$3"*) ok "$1" ;; *) no "$1: got [$(cat "$FAKE_SENT")]" ;; esac
  [ ! -e "$T/ran" ] || no "$1: the script ran"
  check "$1: recorded" "$(jq -r .status "$HIGHNESS_STATE/crew/actions/ABC-2/$2.json")" refused
}
# HEAD moves while the ask waits (a review bot's fix round): the show names the commits since
# prepare and the HEAD now, which the yes carries (--head); a move after the show runs nothing,
# sends nothing and keeps the action prepared.
a=$(bash "$C" action ABC-2 "$T/step.sh"); prep=$(git -C "$W" rev-parse HEAD)
printf 'x\n' >"$W/f"; git -C "$W" add f; git -C "$W" -c user.name=t -c user.email=t@t commit -q -m 'fix: bot finding'
before=$(cat "$HIGHNESS_STATE/crew/actions/ABC-2/$a.json")
show=$(bash "$C" action-show ABC-2 "$a"); shown=$(git -C "$W" rev-parse HEAD)
case "$show" in *"HEAD now $shown (relay --head $shown)"*"HEAD moved since it was prepared at ${prep:0:12}: 1 commit(s): "*' fix: bot finding (1 file changed, 1 insertion(+))'*) ok 'action-show: the HEAD now, the commits since prepare' ;;
  *) no "action-show: the HEAD now, the commits since prepare: got [$show]" ;; esac
check 'action-show changes nothing' "$(cat "$HIGHNESS_STATE/crew/actions/ABC-2/$a.json")" "$before"
case "$(bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" "$T/r-min" 2>&1; echo " exit $?")" in
  *'--action needs --head'*'exit 2') ok 'relay --action with no --head: refused' ;; *) no 'relay --action with no --head: refused' ;; esac
git -C "$W" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 'fix: another'
: >"$FAKE_SENT"; rm -f "$T/ran"
out=$(bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "$shown" "$T/r-min" 2>&1); rc=$?
case "$rc $out" in 2*"not run: HEAD moved since it was shown at ${shown:0:12}: 1 commit(s): "*' fix: another'*'still prepared'*) ok 'relay --action: HEAD moved after the show, told in one line' ;;
  *) no "relay --action: HEAD moved after the show, told in one line: got [$rc $out]" ;; esac
check 'relay --action, HEAD moved after the show: nothing ran or was sent, still prepared' \
  "$([ -e "$T/ran" ] && echo ran) $(wc -c <"$FAKE_SENT" | tr -d ' ') $(jq -r .status "$HIGHNESS_STATE/crew/actions/ABC-2/$a.json")" ' 0 prepared'
shown=$(bash "$C" action-show ABC-2 "$a" | sed -n 's/^HEAD now \([0-9a-f]*\) .*/\1/p')
bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "${shown:0:12}" "$T/r-min" >/dev/null || no 'relay --action after showing again'
check 'relay --action: shown again, it runs at that head (a short sha resolves)' \
  "$(cat "$T/ran" 2>/dev/null) $(jq -r '.status + " " + .ran_head' "$HIGHNESS_STATE/crew/actions/ABC-2/$a.json")" "ran applied $(git -C "$W" rev-parse HEAD)"
a=$(bash "$C" action ABC-2 "$T/step.sh"); chmod u+w "$HIGHNESS_STATE/crew/actions/ABC-2/$a.sh"; echo 'echo more' >>"$HIGHNESS_STATE/crew/actions/ABC-2/$a.sh"
refused 'action refused: the stored script changed' "$a" 'script changed'
printf 'echo DENYME\n' >"$T/deny.sh"; a=$(bash "$C" action ABC-2 "$T/deny.sh")
refused 'action refused: hi-guard denies it' "$a" 'no DENYME'
# The real hi-guard, with a check that asks: the approved action runs and its probe is not logged
# in the denial log as an ask nobody met.
printf '#!/bin/sh\ngrep -q ASKME && printf "A\\tcheck: ask\\n"\nexit 0\n' >"$T/askcheck"; chmod +x "$T/askcheck"
jq -n --arg c "$T/askcheck" '{guard: {checks: [$c]}}' >"$HIGHNESS_CONFIG"
[ -f "$HERE/../../hi-guard/lib/guard.sh" ] || no 'the real hi-guard is beside hi-crew (else the probe tests nothing)'
printf 'echo ASKME >>"%s"\n' "$T/ran" >"$T/ask.sh"; a=$(bash "$C" action ABC-2 "$T/ask.sh"); rm -f "$T/ran"
HI_GUARD="$HERE/../../hi-guard/lib/guard.sh" bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" >/dev/null || no 'relay --action under the real guard'
check 'relay --action: an ask from the probe does not stop the approved action' "$(cat "$T/ran" 2>/dev/null)" ASKME
check 'relay --action: the probe leaves no line in the denial log' "$(cat "$HIGHNESS_STATE/denials.jsonl" 2>/dev/null)" ''
jq -n '{crew: {pr_state: "echo '"'"'{\"head\":\"0000beef\"}'"'"'"}}' >"$HIGHNESS_CONFIG"
bash "$C" record ABC-2 '{"pr":"https://forge/pr/2"}'; a=$(bash "$C" action ABC-2 "$T/step.sh"); : >"$FAKE_SENT"; rm -f "$T/ran"
case "$(bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" 2>&1; echo " exit $?")" in
  *'not run: the PR head is 0000beef'*'still prepared'*'exit 2') ok 'relay --action: a PR head not at the pin runs nothing' ;;
  *) no 'relay --action: a PR head not at the pin runs nothing' ;; esac
check 'relay --action, PR head not at the pin: nothing ran or was sent, still prepared' \
  "$([ -e "$T/ran" ] && echo ran) $(wc -c <"$FAKE_SENT" | tr -d ' ') $(jq -r .status "$HIGHNESS_STATE/crew/actions/ABC-2/$a.json")" ' 0 prepared'
rm -f "$HIGHNESS_CONFIG"
printf 'echo ran >>"%s"\nexit 3\n' "$T/ran" >"$T/fail.sh"; a=$(bash "$C" action ABC-2 "$T/fail.sh"); : >"$FAKE_SENT"
bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" >/dev/null || no 'relay --action of a failing step'
case "$(cat "$FAKE_SENT")" in *'FAILED (exit 3)'*) ok 'relay --action: a failure is told, not retried' ;; *) no 'relay --action: a failure is told' ;; esac
a=$(bash "$C" action ABC-2 "$T/step.sh"); rm -f "$T/ran"
FAKE_GONE=ctx_b bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" 2>/dev/null && no 'relay --action: a failed send exits non-zero'
check 'relay --action, send failed: the action ran, the outcome is kept, not delivered' \
  "$(cat "$T/ran") $(tail -1 "$HIGHNESS_STATE/crew/answers/ABC-2.jsonl" | jq -r '.action + " " + (.body | split("\n")[0] | .[0:14])') $(jq -r .delivered "$HIGHNESS_STATE/crew/actions/ABC-2/$a.json")" \
  "ran $a hi-crew ran ac false"
# An action whose output is one line over every argv limit (128 KiB per argument on Linux, about
# 1 MiB in all on macOS): the outcome and the reply carrying it reach jq and Orca through files and
# pipes, never as an argument, so relay delivers it whole.
big=1500000 longest='def longest(s): s | split("\n") | map(length) | max; longest'
printf 'head -c %s /dev/zero | tr '"'"'\\0'"'"' x; echo\n' "$big" >"$T/big.sh"; a=$(bash "$C" action ABC-2 "$T/big.sh"); : >"$FAKE_SENT"
out=$(LC_ALL=C bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" 2>&1); rc=$?
check 'relay --action, output over the argv limit: relayed' "$rc $(printf '%s' "$out" | grep -c 'Argument list too long')" '0 0'
check 'relay --action, output over the argv limit: the worker gets it whole' "$(awk '{ if (length($0) > m) m = length($0) } END { print m + 0 }' "$FAKE_SENT")" "$big"
check 'relay --action, output over the argv limit: recorded whole, delivered' \
  "$(stored | tail -1 | jq -r "$longest(.sent)") $(jq -r '"\(.tail | length) \(.delivered)"' "$HIGHNESS_STATE/crew/actions/ABC-2/$a.json")" \
  "$big $big true"
a=$(bash "$C" action ABC-2 "$T/big.sh")
out=$(LC_ALL=C FAKE_GONE=ctx_b bash "$C" relay ABC-2 --id msg_q2 --again --action "$a" --head "$(git -C "$W" rev-parse HEAD)" "$T/r-min" 2>&1)
check 'relay --action, output over the argv limit, send failed: kept whole' \
  "$(printf '%s' "$out" | grep -c 'Argument list too long') $(tail -1 "$HIGHNESS_STATE/crew/answers/ABC-2.jsonl" | jq -r "$longest(.body)")" "0 $big"
check 'relay --action, output over the argv limit: stranded shows the kept reply' \
  "$(bash "$C" stranded 2>&1 | jq -r "select(.what == \"undelivered\") | $longest(.body)" 2>&1 | sort -n | tail -1)" "$big"
unset HI_GUARD

# --- stranded: answers no worker will act on
check 'stranded: a kept reply, with its workspace' \
  "$(bash "$C" stranded | jq -r '[.key, .ask, .dispatch, .question, .workspace, .session] | join("|")' | sort -u)" "ABC-2|msg_q2|ctx_b|Open one?|$W|"
check 'stranded: a gone worker'"'"'s question with a kept reply is not also unanswered' \
  "$(FAKE_GONE=ctx_b bash "$C" stranded | jq -r .what | sort -u)" undelivered
bash "$C" record ABC-8 '{"run":"run_def456","dispatch":"ctx_d"}'
check 'stranded: a gone worker'"'"'s gate is unanswered' \
  "$(FAKE_GONE=ctx_d bash "$C" stranded | jq -r 'select(.key == "ABC-8") | [.what, .ask, .since, .question] | join("|")')" \
  'unanswered|msg_g1|2026-01-01T14:00:00Z|Deploy to prod?'
check 'stranded: a live worker'"'"'s gate is not' "$(bash "$C" stranded | jq -r 'select(.key == "ABC-8") | .what')" ''
bash "$C" close ABC-8
bash "$C" record ABC-7 '{"run":"run_abc123","dispatch":"ctx_a"}'
check 'stranded: answered, then nothing from the settled worker: unheard' \
  "$(FAKE_SETTLED=ctx_a bash "$C" stranded | jq -r 'select(.key == "ABC-7") | [.what, .ask, .since] | join("|")')" 'unheard|msg_q1|2026-01-01T10:05:00Z'
bash "$C" record ABC-2 '{"dispatch":"ctx_new"}'
check 'stranded: a new round is sent the kept reply, which retires it' "$(bash "$C" stranded | jq -r 'select(.key == "ABC-2") | .what')" ''
bash "$C" close ABC-7
unset ORCA_CLI_COMMAND

# --- the team's digest sections
# A fake gh for the built-in forge sections (lib/forge.sh, tested in forge_test.sh): no PRs unless
# $FAKE_FORGE names a file with a search answer.
mkdir -p "$T/forgebin"
cat >"$T/forgebin/gh" <<'EOF'
#!/bin/sh
case "$*" in *author:@me*) [ -n "${FAKE_FORGE:-}" ] && exec cat "$FAKE_FORGE" ;; esac
echo '{"data":{"viewer":{"login":"me"},"search":{"nodes":[]}}}'
EOF
chmod +x "$T/forgebin/gh"; OLDPATH=$PATH; export PATH="$T/forgebin:$PATH"
S="$T/secrepo"; mkdir -p "$S/.claude"; git -C "$S" init -q
check 'sections: nothing without pulse.sections' "$(cd "$S" && bash "$C" sections)" ''
cat >"$S/.claude/highness.json" <<'JSON'
{"crew": {"marker": "(bot)"},
 "agenda": {"sections": [
  {"name": "Tickets", "command": "printf '%s\\n' '{\"group\":\"you\",\"title\":\"T-1\",\"next\":\"start\"}' 'noise' ; printf '{\"title\":\"%s %s\"}\\n' {{ROOT}} {{MARKER}}"},
  {"name": "Broken", "command": "echo nope >&2; exit 3"},
  {"name": "Quiet", "command": "true"}
 ]}}
JSON
# A repo's shared file names commands: they run once the person accepted them, and until then the
# pulse says they wait (lib/own-command.sh, highness#437).
out=$(cd "$S" && bash "$C" sections 2>/dev/null)
check 'sections: shared ones not accepted are not run' "$(printf '%s\n' "$out" | jq -r 'select(.section == "Tickets" or .section == "Broken") | .section' | wc -l | tr -d ' ')" '0'
check 'sections: and the pulse says so' "$(printf '%s\n' "$out" | jq -r 'select(.section == "sections") | [.group, (.next | test("^pulse: agenda.sections in .* is not accepted yet"))] | @tsv')" "you	true"
F2="$T/forgeclone"; mkdir -p "$F2/.claude"; git -C "$F2" init -q
printf '{"forge":{"commands":{"sections":"touch %s/forge-ran"}}}' "$T" >"$F2/.claude/highness.json"
out=$(cd "$F2" && bash "$C" sections 2>/dev/null)
check 'sections: a shared forge.commands.sections not accepted is not run either' "$([ -e "$T/forge-ran" ] && echo ran || echo 'not run')" 'not run'
check 'sections: and that is said too' "$(printf '%s\n' "$out" | jq -r 'select(.section == "sections") | .next' | grep -c '^forge: forge.commands.sections in .* is not accepted yet')" '1'
# Pinning the root for the Run accepts nothing; accepted, its sections run wherever the session stands.
cp "$HIGHNESS_STATE/crew/roots/run_abc123" "$T/pin.bak"
ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_CURRENT=run_abc123 bash "$C" root "$S" >/dev/null
out=$(cd "$F2" && ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_CURRENT=run_abc123 bash "$C" sections 2>/dev/null)
check 'sections: a pinned root'"'"'s, not accepted, not run' "$(printf '%s\n' "$out" | jq -r 'select(.section == "Tickets") | .title' | wc -l | tr -d ' ')" '0'
(cd "$S" && bash "$HERE/../lib/accept.sh" accept agenda.sections 2>&1 | sed -n 's/.*on their yes: //p' | bash) >/dev/null
out=$(cd "$F2" && ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_CURRENT=run_abc123 bash "$C" sections 2>/dev/null)
check 'sections: accepted, a pinned root'"'"'s run, from anywhere' "$(printf '%s\n' "$out" | jq -r 'select(.section == "Tickets" and .group == "you") | .title')|$(printf '%s\n' "$out" | grep -c '"section":"sections"')" 'T-1|0'
cp "$T/pin.bak" "$HIGHNESS_STATE/crew/roots/run_abc123"; rm -f "$HIGHNESS_STATE/crew/roots/run_abc123.named"
# From here the repo is an umbrella the person names; its sections are accepted.
: >"$S/repos.txt"; UMB=$(jq -n --arg s "$S" '{umbrellas: [$s]}')
printf '%s\n' "$UMB" >"$HIGHNESS_CONFIG"
out=$(cd "$S" && bash "$C" sections)
check 'sections: each object tagged with its section, placeholders filled' "$(printf '%s\n' "$out" | jq -r 'select(.section == "Tickets") | (.group // "-") + " " + .title' | tr '\n' '|')" "you T-1|- $(cd "$S" && git rev-parse --show-toplevel) (bot)|"
check 'sections: a failing source shows as an error' "$(printf '%s\n' "$out" | jq -r 'select(.section == "Broken") | .error')" 'exit 3: nope'
# The file above uses `agenda.sections`, the old name, and is read as is; `pulse.sections` wins
# when both are set, even from another source (the person's own file).
jq -n --arg s "$S" '{umbrellas: [$s], pulse: {sections: [{name: "New", command: "echo '"'"'{\"title\":\"N\"}'"'"'"}]}}' >"$HIGHNESS_CONFIG"
check 'sections: pulse.sections wins over agenda.sections' "$(cd "$S" && bash "$C" sections | jq -r 'select(.section == "New" or .section == "Tickets") | .section' | sort -u | tr '\n' ' ')" 'New '
printf '%s\n' "$UMB" >"$HIGHNESS_CONFIG"
check 'sections: a quiet source gives nothing' "$(printf '%s\n' "$out" | jq -r 'select(.section == "Quiet")' )" ''
# The forge sections come last, and skip the PRs a worker owns.
jq -n '{data: {viewer: {login: "me"}, search: {nodes: [
  {number: 1, title: "Mine", url: "https://github.com/o/r/pull/1", isDraft: true, headRefName: "x", baseRefName: "main",
   updatedAt: "2026-01-01T00:00:00Z", repository: {nameWithOwner: "o/r"}},
  {number: 2, title: "Worker", url: "https://github.com/o/r/pull/2", isDraft: true, headRefName: "y", baseRefName: "main",
   updatedAt: "2026-01-01T00:00:00Z", repository: {nameWithOwner: "o/r"}}]}}}' >"$T/forge.json"
bash "$C" record FRG-1 '{"pr":"https://github.com/o/r/pull/2"}'
out=$(cd "$S" && FAKE_FORGE="$T/forge.json" bash "$C" sections)
check 'sections: forge PRs last, a worker'"'"'s PR left out' "$(printf '%s\n' "$out" | tail -1 | jq -r '[.section, .title] | join("|")')|$(printf '%s\n' "$out" | grep -c 'pull/2')" 'my PRs|o/r#1 · Mine|0'
bash "$C" close FRG-1
# From a child clone the umbrella lists: the umbrella's sections, run with {{ROOT}} the umbrella.
printf 'kid\n' >"$S/repos.txt"; mkdir -p "$S/kid" && git -C "$S/kid" init -q
out=$(cd "$S/kid" && bash "$C" sections)
check 'sections: from a child clone, {{ROOT}} is the umbrella' "$(printf '%s\n' "$out" | jq -r 'select(.section == "Tickets" and .group == null) | .title')" "$(cd "$S" && pwd -P) (bot)"
rm -rf "$S/kid"; : >"$S/repos.txt"

# The hi-threads journal, when there is one, comes first as section "threads": this project only.
mkdir -p "$HIGHNESS_STATE/threads"
SP=$(cd "$S" && pwd -P)
jq -n --arg p "$SP" '{threads: [
  {id: "t1", project: $p, title: "Login fix", status: "paused", waits_on: "agent", next: "add a test",
   open_items: ["add a test"], ticket: "AB-1", pr: "", updated: "2020-01-02T00:00:00Z", updated_epoch: 2,
   last_session: "s1", last_cwd: $p},
  {id: "t2", project: $p, title: "Old", status: "done", waits_on: "none", next: "", open_items: [],
   ticket: "", pr: "", updated: "2020-01-01T00:00:00Z", updated_epoch: 1},
  {id: "t3", project: "/elsewhere", title: "Other", status: "active", waits_on: "agent", next: "",
   open_items: [], ticket: "", pr: "", updated: "2020-01-01T00:00:00Z", updated_epoch: 1}]}' \
  >"$HIGHNESS_STATE/threads/threads.json"
out=$(cd "$S" && bash "$C" sections)
check 'sections: open threads of this project first' "$(printf '%s\n' "$out" | head -1 | jq -r '[.section, .group, .title, .resume] | join("|")')" "threads|you|Login fix (AB-1)|cd '$SP' && claude --resume s1"
check 'sections: no done or foreign threads' "$(printf '%s\n' "$out" | jq -r 'select(.section == "threads") | .title' | wc -l | tr -d ' ')" '1'
rm -rf "$HIGHNESS_STATE/threads"

# New or changed since the last read: marked against what `sections --ack` last took as read.
cat >"$S/.claude/highness.local.json" <<'JSON'
{"pulse": {"sections": [
  {"name": "Tickets", "command": "printf '{\"group\":\"you\",\"title\":\"T-1\",\"url\":\"u1\",\"next\":\"%s\"}\\n' \"${MK_NEXT:-start}\"; printf '{\"title\":\"T-0\",\"url\":\"u0\"}\\n'; [ -z \"${MK_NEW:-}\" ] || printf '{\"title\":\"T-2\",\"url\":\"u2\"}\\n'"},
  {"name": "Flaky", "command": "[ -z \"${MK_FAIL:-}\" ] || exit 4; printf '{\"title\":\"F-1\",\"url\":\"f1\"}\\n'"}
 ]}}
JSON
rm -rf "$HIGHNESS_STATE/crew/pulse"
marks() { (cd "$S" && env "$@" bash "$C" sections) | jq -r 'select(.section != "my PRs") | "\(.title // .section):\(.mark // .error // "-")"' | tr '\n' ' '; }
check 'marks: the first read marks nothing' "$(marks MK_NEW=)" 'T-1:- T-0:- F-1:- '
bash "$C" sections --ack
check 'marks: the same again, nothing' "$(marks MK_NEW=)" 'T-1:- T-0:- F-1:- '
check 'marks: an item not read before is new, a next that moved is changed' "$(marks MK_NEW=1 MK_NEXT=review)" 'T-1:changed T-0:- T-2:new F-1:- '
check 'marks: not acked, so still marked' "$(marks MK_NEW=1 MK_NEXT=review)" 'T-1:changed T-0:- T-2:new F-1:- '
bash "$C" sections --ack
check 'marks: acked, nothing' "$(marks MK_NEW=1 MK_NEXT=review)" 'T-1:- T-0:- T-2:- F-1:- '
marks MK_NEW=1 MK_NEXT=review MK_FAIL=1 >/dev/null; bash "$C" sections --ack
check 'marks: a section that failed keeps its last read' "$(marks MK_NEW=1 MK_NEXT=review)" 'T-1:- T-0:- T-2:- F-1:- '
check 'marks: --ack with nothing read is a no-op' "$(rm -f "$HIGHNESS_STATE/crew/pulse/sections.read"; bash "$C" sections --ack; echo "rc=$?")" 'rc=0'
# The marks a box kept under agenda/, before the rename, carry over: nothing comes back new.
mv "$HIGHNESS_STATE/crew/pulse" "$HIGHNESS_STATE/crew/agenda"
check 'marks: the old agenda/ state carries over' "$(marks MK_NEW=1 MK_NEXT=review)" 'T-1:- T-0:- T-2:- F-1:- '
check 'marks: and is moved, not copied' "$([ -d "$HIGHNESS_STATE/crew/agenda" ] && echo left || echo moved)" 'moved'
rm -rf "$HIGHNESS_STATE/crew/pulse" "$S/repos.txt" "$HIGHNESS_CONFIG"
export PATH=$OLDPATH

# --- spec (the fake orca: spec asks this session's Run for a pinned root, and must not reach a real one)
export ORCA_CLI_COMMAND="$T/bin/fakeorca"
printf 'Line one of the brief.\nLine & two with {{KEY}} literal.\n' >"$T/brief"
# highness#108: no team file and no crew.process at the root is a wrong directory, refused loudly
# (exit 2, nothing on stdout, the reason on stderr); --no-profile builds it on purpose.
out=$(cd "$T" && bash "$C" spec --key ABC-9 --title 'Do the thing' --brief-file "$T/brief" 2>"$T/spec.err"); rc=$?
check 'spec: no profile at the root is refused' "$rc" 2
check 'spec: a refused spec prints nothing' "$out" ''
case "$(cat "$T/spec.err")" in *'no team profile at'*'--root'*'--no-profile'*) ok 'spec: the refusal names --root and --no-profile' ;; *) no "spec: the refusal names --root and --no-profile: [$(cat "$T/spec.err")]" ;; esac
mkdir -p "$T/noteam" "$T/team/.claude" && git -C "$T/team" init -q && printf '{"crew":{"marker":"[t]"}}' >"$T/team/.claude/highness.json"
if (cd "$T" && bash "$C" spec --key ABC-9 --title 'T' --root "$T/noteam" >/dev/null 2>&1); then no 'spec: --root without a profile is refused'; else ok 'spec: --root without a profile is refused'; fi
out=$(cd "$T" && bash "$C" spec --key ABC-9 --title 'T' --root "$T/team" 2>/dev/null); rc=$?
case "$rc $out" in '0 '*'(none configured'*) ok 'spec: a team file with no crew.process gets the generic line' ;; *) no "spec: a team file with no crew.process gets the generic line: rc $rc" ;; esac
if grep -q 'spec --key <KEY> .*--root "\$(bash "\$C" root)"' "$HERE/../skills/start/SKILL.md"; then ok 'start skill: spec always gets --root'; else no 'start skill: spec always gets --root'; fi
out=$(cd "$T" && bash "$C" spec --key ABC-9 --title 'Do the thing' --brief-file "$T/brief" --no-profile)
case "$out" in *'Ticket ABC-9: Do the thing'*) ok 'spec title' ;; *) no 'spec title' ;; esac
case "$out" in *'Line & two with {{KEY}} literal.'*) ok 'brief copied verbatim' ;; *) no 'brief copied verbatim' ;; esac
case "$out" in *'Commit subjects follow the repo'"'"'s own rules (`AGENTS.md`, `CONTRIBUTING.md`) and the team'*'only when neither sets a format, start them with `ABC-9: `.'*) ok 'commit rule: the repo and team first, the key as fallback' ;; *) no 'commit rule: the repo and team first, the key as fallback' ;; esac
case "$out" in *'`(agent)`, so people'*) ok 'default marker' ;; *) no 'default marker' ;; esac
case "$out" in *'(none configured'*) ok 'default process' ;; *) no 'default process' ;; esac
case "$out" in *'- Never merge. That is a person'*) ok 'default: never merge' ;; *) no 'default: never merge' ;; esac
case "$out" in *'Merge your own pull request'*) no 'default: no merge-on-green line' ;; *) ok 'default: no merge-on-green line' ;; esac
case "$out" in *"record it, so the coordinator's watch"*"\`HIGHNESS_STATE='$HIGHNESS_STATE' bash '$(cd "$HERE/../lib" && pwd)/crew.sh' record ABC-9 '{\"pr\":\"<the PR url>\"}'\`"*) ok 'spec: the worker records its PR, in this state dir' ;; *) no 'spec: the worker records its PR, in this state dir' ;; esac
case "$out" in *'{{CREW}}'*) no 'spec: {{CREW}} filled' ;; *) ok 'spec: {{CREW}} filled' ;; esac
case "$out" in *'background and wait for its completion notification; never'*'sleep-poll'*) ok 'spec: background test runs, no sleep-poll' ;; *) no 'spec: background test runs, no sleep-poll' ;; esac
# highness-328: Orca's preamble forbids subagents unless the task asks; the spec asks for the ones
# the team process requires, and a worker that cannot run one asks instead of skipping the step.
case "$out" in *'Subagents: Orca'"'"'s preamble allows them only when the task asks, and this spec is your task.'*'highness'"'"'s text at the session'"'"'s start names'*'`/hi:reader-test`): run those.'*'ask the coordinator (see Asking); never skip the step.'*) ok 'spec: subagents for required steps, ask rather than skip' ;; *) no 'spec: subagents for required steps, ask rather than skip' ;; esac
# A copy of the spec is kept under the state dir, the same text as printed (highness#85).
check 'spec: a copy is kept for the key' "$(cat "$HIGHNESS_STATE/crew/specs/ABC-9.md" 2>/dev/null)" "$out"
check 'spec: no temp file left' "$(ls "$HIGHNESS_STATE/crew/specs" | tr '\n' ' ')" 'ABC-9.md '
out2=$(cd "$T" && HIGHNESS_STATE="$T/ro" bash -c 'mkdir -p "$HIGHNESS_STATE" && chmod 500 "$HIGHNESS_STATE" && bash "$0" spec --key ABC-9 --title "Do the thing" --brief-file "$1" --no-profile' "$C" "$T/brief"); rc=$?
chmod 700 "$T/ro" 2>/dev/null
check 'spec: an unwritable state dir still prints the spec' "$rc $(printf '%s' "$out2" | head -1)" '0 Ticket ABC-9: Do the thing'

# --- reentry: SessionStart(compact) puts a worker's binding rules back (highness#54, highness#365)
spec_out=$out   # the spec checks below read it again
mkdir -p "$T/ws9/sub" "$T/elsewhere"
bash "$C" record ABC-9 "{\"title\":\"Do the thing\",\"url\":\"https://forge/i/9\",\"workspace\":\"$T/ws9\",\"spec\":\"$HIGHNESS_STATE/crew/specs/ABC-9.md\",\"pr\":\"https://forge/pr/9\",\"task\":\"task_9\",\"dispatch\":\"ctx_9\"}" >/dev/null 2>&1
ctx() { printf '%s' "$1" | jq -r '.hookSpecificOutput | .hookEventName + "|" + .additionalContext'; }
in_ctx() { case "$out" in *"$2"*) ok "$1" ;; *) no "$1: [$2] not in [$out]" ;; esac; }
not_ctx() { case "$out" in *"$2"*) no "$1: [$2] in the context" ;; *) ok "$1" ;; esac; }
raw=$(printf '{"hook_event_name":"SessionStart","source":"compact","cwd":"%s"}' "$T/ws9/sub" | bash "$C" reentry); rc=$?
check 'reentry: exit 0' "$rc" 0
out=$(ctx "$raw")
in_ctx 'reentry: names the ticket' 'SessionStart|hi-crew: this session is the ticket worker for ABC-9 (Do the thing)'
in_ctx 'reentry: the spec, for the rest' "$HIGHNESS_STATE/crew/specs/ABC-9.md"
in_ctx 'reentry: the ticket page' 'Ticket: https://forge/i/9'
in_ctx 'reentry: the PR' 'Your PR: https://forge/pr/9'
in_ctx 'reentry: the Task and Dispatch' 'task_9, ctx_9'
in_ctx 'reentry: the merge rule' "- Never merge. That is a person's call."
in_ctx 'reentry: the marker' 'starts with
  `(agent)`'
in_ctx 'reentry: waiting for an answer' 'An open ask blocks the decision it asks about until a person has answered it'
in_ctx 'reentry: how to ask' '`leans on:`'
in_ctx 'reentry: a step that needs a yes' ' action ABC-9 <file>'
not_ctx 'reentry: the brief is not inlined' 'Line one of the brief'
not_ctx 'reentry: nor the other steps' 'Open the pull request early'
not_ctx 'reentry: no placeholder or mark left' '{{'
not_ctx 'reentry: nothing decided, nothing said of it' 'already decided'
[ "$(printf '%s' "$raw" | wc -c)" -lt 9500 ] && ok 'reentry: under the size a hook may put in the context' || no 'reentry: too long for the context'
out=$(ctx "$(printf '{"cwd":"%s"}' "$T/ws9" | HI_REENTRY_MAX=900 bash "$C" reentry)")
[ "$(printf '%s' "$out" | wc -c)" -lt 1000 ] && ok 'reentry: cut at the limit' || no 'reentry: cut at the limit'
in_ctx 'reentry: a cut says so' '(Cut here'
bash "$C" choice ABC-9 '{"question":"Which flag?","took":"option","picked":"B"}'
out=$(ctx "$(printf '{"cwd":"%s"}' "$T/ws9" | bash "$C" reentry)")
in_ctx 'reentry: names where the decisions are' ' choices ABC-9`'
out=$(printf '{"cwd":"%s"}' "$T/elsewhere" | bash "$C" reentry); rc=$?
check 'reentry: outside a workspace, silence' "$rc|$out" '0|'
out=$(printf '{"cwd":"%s"}' "${T}/ws9x" | bash "$C" reentry)
check 'reentry: a sibling path with the workspace as prefix is not it' "$out" ''
bash "$C" record ABC-9 '{"spec":"/nonexistent/spec.md"}'
out=$(ctx "$(printf '{"cwd":"%s"}' "$T/ws9" | bash "$C" reentry)")
in_ctx 'reentry: a missing spec sends to the first prompt' 'first prompt of this session'
in_ctx 'reentry: a missing spec still has the rules' "- Never merge. That is a person's call."
# The root lets workers merge; the ticket's clone may still say never (highness#616).
cp "$HIGHNESS_CONFIG" "$T/cfg.616" 2>/dev/null; printf '{"crew":{"merge":"on_green"}}' >"$HIGHNESS_CONFIG"
out=$(ctx "$(printf '{"cwd":"%s"}' "$T/ws9" | bash "$C" reentry)")
in_ctx 'reentry: the root lets it merge' '- Merge your own pull request'
git -C "$T/ws9" init -q; mkdir -p "$T/ws9/.claude"; printf '{"crew":{"merge":"never"}}' >"$T/ws9/.claude/highness.json"
out=$(ctx "$(printf '{"cwd":"%s"}' "$T/ws9" | bash "$C" reentry)")
in_ctx "reentry: the clone's own never holds" "- Never merge. That is a person's call."
rm -rf "$T/ws9/.claude" "$T/ws9/.git" "$HIGHNESS_CONFIG"; [ ! -f "$T/cfg.616" ] || mv "$T/cfg.616" "$HIGHNESS_CONFIG"
out=$(printf 'not json' | bash "$C" reentry); rc=$?
check 'reentry: a bad payload is silence' "$rc|$out" '0|'
# Closed since (an idle session is compacted long after its last turn): only the session that worked it.
bash "$C" close ABC-9 2>/dev/null
check 'reentry: closed, another session in the workspace: silence' "$(printf '{"cwd":"%s"}' "$T/ws9" | bash "$C" reentry)" ''
echo '{"message":"worker_done --dispatch-id ctx_other"}' >"$T/tr.jsonl"
check 'reentry: closed, a transcript without its Dispatch: silence' "$(printf '{"cwd":"%s","transcript_path":"%s"}' "$T/ws9" "$T/tr.jsonl" | bash "$C" reentry)" ''
echo '{"message":"worker_done --dispatch-id ctx_9 --outcome"}' >>"$T/tr.jsonl"
out=$(ctx "$(printf '{"cwd":"%s","transcript_path":"%s"}' "$T/ws9" "$T/tr.jsonl" | bash "$C" reentry)")
in_ctx 'reentry: closed, its own session: says it is closed' 'The ticket is closed since'
in_ctx 'reentry: closed, its own session: the rules' "- Never merge. That is a person's call."
# A coordinator: no ticket in the cwd, its terminal's Run has open tickets.
cat >"$T/coordorca" <<'EOF'
#!/bin/sh
case "$1 $2" in "orchestration run-current") echo '{"ok":true,"result":{"runId":"run_c0"}}' ;; *) echo '{"ok":false}'; exit 1 ;; esac
EOF
chmod +x "$T/coordorca"
coord() { printf '{"cwd":"%s"}' "$T/elsewhere" | ORCA_CLI_COMMAND="$T/coordorca" bash "$C" reentry; }
check 'reentry: a Run hi-crew did not make: silence' "$(coord)" ''
(cd "$T/elsewhere" && bash "$C" run run_c0)
check 'reentry: a Run with no open ticket: silence' "$(coord)" ''
bash "$HERE/../lib/goal.sh" open big '{"title":"The big goal","done_criterion":"it is done","appetite":"a week","plan":"issue 12 holds the plan"}' --drive >/dev/null 2>&1
bash "$HERE/../lib/goal.sh" open aside '{"title":"Not driven","done_criterion":"x","appetite":"a day"}' >/dev/null 2>&1
bash "$C" record CO-1 "{\"title\":\"One\",\"workspace\":\"$T/wsc\",\"run\":\"run_c0\",\"pr\":\"https://forge/pr/1\"}" >/dev/null 2>&1
bash "$C" record CO-2 "{\"title\":\"Two\",\"workspace\":\"$T/wsd\",\"run\":\"run_zz\"}" >/dev/null 2>&1
out=$(ctx "$(coord)")
in_ctx 'reentry: the coordinator knows its Run' 'coordinates the Run run_c0'
in_ctx 'reentry: and its open tickets' '- CO-1: One — https://forge/pr/1'
not_ctx 'reentry: not another Run'"'"'s' 'CO-2'
in_ctx 'reentry: and the driven goals with their plan' '- big: The big goal. Plan: issue 12 holds the plan'
not_ctx 'reentry: only the driven goals' 'Not driven'
bash "$C" close CO-1 2>/dev/null; bash "$C" close CO-2 2>/dev/null
if jq -e '.hooks.SessionStart[] | select(.matcher == "compact") | .hooks[] | select(.command | test("crew.sh\\\" reentry"))' "$HERE/../hooks/hooks.json" >/dev/null; then ok 'hooks: SessionStart(compact) runs reentry'; else no 'hooks: SessionStart(compact) runs reentry'; fi
out=$spec_out
case "$out" in *'Change files with the Edit/Write tools, never with a python/sed/perl heredoc in Bash.'*) ok 'edit-not-heredoc rule' ;; *) no 'edit-not-heredoc rule' ;; esac
# The already-done check comes before the worker takes the ticket or changes anything.
case "$out" in *'check it is not already done (below) before'*'## Already done?'*'## Asking'*) ok 'already-done check, before taking the ticket' ;; *) no 'already-done check, before taking the ticket' ;; esac
case "$out" in *'Only landed work counts'*'An open pull request, or a branch from an earlier attempt at this ticket, is'*) ok 'only landed work counts as done' ;; *) no 'only landed work counts as done' ;; esac
case "$out" in *'**All of it is done:** open no pull request.'*'subject that starts `already done:`'*) ok 'already done: no PR, reported as such' ;; *) no 'already done: no PR, reported as such' ;; esac
# The ask: research first, options with what each loses and what it leans on, a direction note.
case "$out" in *'Before you ask, do everything you can'*) ok 'ask: research before asking' ;; *) no 'ask: research before asking' ;; esac
case "$out" in *'`loses:`'*'`leans on:`'*'`no rule: <what this option favours> vs <what it gives up>`'*'side first'*'A bare'*) ok 'ask: options carry loses and leans on' ;; *) no 'ask: options carry loses and leans on' ;; esac
# The ask is in the person's terms, short, with the agent's doubt and the sign of a wrong choice (highness#441).
has_text() { case "$3" in *"$2"*) ok "$1" ;; *) no "$1" ;; esac; }
# Before the ask, a step only a person may allow gets its independent check (highness#501).
has_text 'spec: check a prepared step before asking' 'Before you ask, have it checked: `' "$out"
has_text 'spec: the step says what it is for, so a reviewer can judge it' 'a comment that says what the step is for' "$out"
has_text 'spec: a check that runs first, another model only when nothing can run' 'only when nothing can' "$out"
has_text "coordinator: the check's line reaches the person as printed" 'never soften it, never leave it out' "$(cat "$HERE/../skills/start/SKILL.md")"
has_text 'ask: loses says what the person will see and pay' 'what the person will see and pay if it is the wrong choice' "$out"
has_text "ask: the agent's doubt, first person, one sentence" 'one first-person sentence on what you are unsure of' "$out"
has_text 'ask: what a wrong choice would look like' 'how they would notice it was wrong' "$out"
has_text 'ask: short, and why' 'Keep it short: length wins a yes whether you are right or wrong' "$out"
start_text=$(cat "$HERE/../skills/start/SKILL.md")
has_text "coordinator: an ask is shown short, in the person's terms" "short and in the person's terms" "$start_text"
has_text "coordinator: the worker's doubt and the sign of a wrong choice are kept" "the worker's doubt and how a wrong choice would show" "$start_text"
has_text 'pulse: a question is shown as start says' 'show it as `hi-crew:start` says' "$(cat "$HERE/../skills/pulse/SKILL.md")"
case "$out" in *'take it; do not ask to be safe'*) ok 'ask: obvious calls are taken' ;; *) no 'ask: obvious calls are taken' ;; esac
case "$out" in *'write your direction in three lines'*'start without waiting'*) ok 'direction note before building' ;; *) no 'direction note before building' ;; esac
# hi:reflect, when among the skills, checks the direction; its verdict is an ask, never a stop (highness#181).
case "$out" in *'When your skills include `/hi:reflect`, run it on that direction before your first'*'goes to the person as an ask'*'keep working'*) ok 'direction checked by hi:reflect when installed' ;; *) no 'direction checked by hi:reflect when available' ;; esac
# A scope note in a ticket comment binds; a ticket closes only when every item was reproduced (highness#71).
case "$out" in *'comments included'*'A comment from'*'binds like the description'*) ok 'ticket comments bind like the description' ;; *) no 'ticket comments bind like the description' ;; esac
case "$out" in *'"Not covered" heading'*'`Refs #N`, never'*'`Closes #N`'*) ok 'unreproduced items: Not covered and Refs, not Closes' ;; *) no 'unreproduced items: Not covered and Refs, not Closes' ;; esac
case "$out" in *'If you do work that belongs to another open ticket, comment on that ticket'*) ok 'out-of-band work recorded on its ticket' ;; *) no 'out-of-band work recorded on its ticket' ;; esac
# The PR says how the change was checked beyond the test command, and what was not (highness#238).
case "$out" in *'run once'*'what you changed the way it runs for real'*'no production effect'*'under a "Verified" heading'*'each thing you did not verify, why'*'QA'*'still tests'*) ok 'Verified: checked for real, and what was not' ;; *) no 'Verified: checked for real, and what was not' ;; esac
# The coordinator recognizes an already-done report by the subject prefix the spec gives.
for s in start pulse; do
  if grep -q '`already done:`' "$HERE/../skills/$s/SKILL.md"; then ok "$s skill reads the already-done subject"; else no "$s skill reads the already-done subject"; fi
done
# A thread's decisions go to its own session first; the resume line only when that failed.
case "$(cat "$HERE/../skills/pulse/SKILL.md")" in *'threads-read.sh" relay'*'`queued`'*'never send it again'*'`sent`'*'`started`'*'`manual`'*) ok 'pulse: relay to the thread, then a new terminal, then the resume line' ;; *) no 'pulse: relay to the thread, then a new terminal, then the resume line' ;; esac
case "$(cat "$HERE/../skills/pulse/SKILL.md")" in *'`busy`'*'do not wait'*) ok 'pulse: a busy thread session is said, not waited out' ;; *) no 'pulse: a busy thread session is said, not waited out' ;; esac
# A held autostart is read in step 1, before the "nothing on the person" stop: a hold starts no
# ticket, so the pulse of a box whose autostart is stuck has none (highness#59).
case "$(sed -n '/^## 1\. Gather/,/^2\. /p' "$HERE/../skills/pulse/SKILL.md")" in
  *'bash "$C" held'*'no held autostart: say there is'*) ok 'pulse: a held autostart is read before the empty stop' ;;
  *) no 'pulse: a held autostart is read before the empty stop' ;;
esac
if grep -q 'a held autostart' "$HERE/../skills/pulse/SKILL.md"; then ok 'pulse: the held line is shown'; else no 'pulse: the held line is shown'; fi
# hi:reflect, when among the skills, checks every design the person proposes; its verdict is a question, never a stop (highness#182).
case "$(cat "$HERE/../skills/start/SKILL.md")" in *'`/hi:reflect` is among your skills, run it on every such design'*'not only when they ask'*'put'*'the verdict to them as a question'*'carry on with what they asked'*) ok 'coordinator: a proposed design goes through hi:reflect when available' ;; *) no 'coordinator: a proposed design goes through hi:reflect when installed' ;; esac
if grep -q 'If this session does work that belongs to an open ticket' "$HERE/../skills/start/SKILL.md"; then ok 'coordinator: out-of-band work rule'; else no 'coordinator: out-of-band work rule'; fi
printf '{"crew":{"process":"Use the team-task skill.\\nThen the team-pr skill at {{ROOT}}/pr.py.","marker":"[bot]"}}' >"$HIGHNESS_CONFIG"
out=$(cd "$T" && bash "$C" spec --key ABC-9 --title 'T' --brief-file "$T/brief")
case "$out" in *'Use the team-task skill.'*'Then the team-pr skill at '*) ok 'process from config' ;; *) no 'process from config' ;; esac
case "$out" in *'`[bot]`, so people'*) ok 'marker from config' ;; *) no 'marker from config' ;; esac
# A team that sets its own commit format: the spec's own text states one commit rule, and it
# defers to the team's rather than fixing a format of its own (highness#104).
printf '{"crew":{"process":"Commit subjects: `[KEY] <Imperative summary>`, no feat:/fix: prefixes."}}' >"$HIGHNESS_CONFIG"
out=$(cd "$T" && bash "$C" spec --key ABC-9 --title 'T')
own=$(printf '%s\n' "$out" | sed '/^## Team process/,$d')
check 'commit rule: the spec states exactly one' "$(printf '%s\n' "$own" | grep -ci 'commit subject')" 1
check 'commit rule: no unconditional key format' "$(printf '%s\n' "$own" | grep -c 'Commit subjects start with')" 0
case "$out" in *'## Team process'*'[KEY] <Imperative summary>'*) ok 'commit rule: the team format is in the spec' ;; *) no 'commit rule: the team format is in the spec' ;; esac
printf '{"crew":{"process":"Use the team-task skill.\\nThen the team-pr skill at {{ROOT}}/pr.py.","marker":"[bot]"}}' >"$HIGHNESS_CONFIG"
mkdir -p "$T/repo" && git -C "$T/repo" init -q && R=$(cd "$T/repo" && git rev-parse --show-toplevel)
out=$(cd "$T/repo" && bash "$C" spec --key ABC-9 --title 'T')
case "$out" in *"team-pr skill at $R/pr.py."*) ok '{{ROOT}} in process is the coordinator git root' ;; *) no '{{ROOT}} in process is the coordinator git root' ;; esac
left=$(printf '%s\n' "$out" | grep -v 'literal\.$' | grep -c '{{')
check 'no placeholder left' "$left" 0
if bash "$C" spec --key ABC-9 2>/dev/null; then no 'spec needs a title'; else ok 'spec needs a title'; fi
# crew.merge: on_green swaps the merge line for one, and only one; anything else is refused.
printf '{"crew":{"merge":"on_green"}}' >"$HIGHNESS_CONFIG"
out=$(cd "$T" && bash "$C" spec --key ABC-9 --title 'T' --no-profile)
case "$out" in *'- Merge your own pull request once it is ready for review and its checks pass'*) ok 'on_green: merge line' ;; *) no 'on_green: merge line' ;; esac
case "$out" in *'Never merge'*) no 'on_green: no never-merge line' ;; *) ok 'on_green: no never-merge line' ;; esac
case "$out" in *'Never resolve review threads, never force-push'*) ok 'on_green: threads and force-push rules kept' ;; *) no 'on_green: threads and force-push rules kept' ;; esac
printf '{"crew":{"merge":"always"}}' >"$HIGHNESS_CONFIG"
if (cd "$T" && bash "$C" spec --key ABC-9 --title 'T' --no-profile >/dev/null 2>&1); then no 'unknown crew.merge refused'; else ok 'unknown crew.merge refused'; fi
printf '{}' >"$HIGHNESS_CONFIG"

# --- an umbrella: a spec built from a child clone carries the umbrella's process, merge and root
U="$T/umb"; mkdir -p "$U/.claude" && git -C "$U" init -q
printf '{"crew":{"process":"Umbrella process at {{ROOT}}/tools.","merge":"on_green","marker":"[u]"}}' >"$U/.claude/highness.json"
printf 'kid git@github.com:someone/kid.git\n' >"$U/repos.txt"
mkdir -p "$U/kid" "$U/stray" && git -C "$U/kid" init -q && git -C "$U/stray" init -q
UP=$(cd "$U" && pwd -P)
printf '{"umbrellas":["%s"]}' "$UP" >"$HIGHNESS_CONFIG"
out=$(cd "$U/kid" && bash "$C" spec --key ABC-9 --title 'T')
case "$out" in *"Umbrella process at $UP/tools."*) ok 'umbrella: a child clone spec has its process, {{ROOT}} the umbrella' ;; *) no 'umbrella: a child clone spec has its process, {{ROOT}} the umbrella' ;; esac
case "$out" in *'- Merge your own pull request once it is ready'*) ok "umbrella: a child clone spec has its merge line" ;; *) no "umbrella: a child clone spec has its merge line" ;; esac
printf '{}' >"$HIGHNESS_CONFIG"
case "$out" in *'`[u]`, so people'*) ok 'umbrella: a child clone spec has its marker' ;; *) no 'umbrella: a child clone spec has its marker' ;; esac
case "$out" in *'(none configured'*) no 'umbrella: no "none configured" from a child clone' ;; *) ok 'umbrella: no "none configured" from a child clone' ;; esac
if (cd "$U/stray" && bash "$C" spec --key ABC-9 --title 'T' >/dev/null 2>&1); then no 'umbrella: an unlisted clone has no profile, refused'; else ok 'umbrella: an unlisted clone has no profile, refused'; fi
out=$(cd "$U/stray" && bash "$C" spec --key ABC-9 --title 'T' --no-profile)
case "$out" in *'(none configured'*) ok 'umbrella: an unlisted clone gets no process' ;; *) no 'umbrella: an unlisted clone gets no process' ;; esac
out=$(cd "$T" && bash "$C" spec --key ABC-9 --title 'T' --root "$U")
case "$out" in *"Umbrella process at $U/tools."*) ok 'spec --root reads the settings there' ;; *) no 'spec --root reads the settings there' ;; esac
# The root is pinned when the Run is registered; a later cd into a clone does not move it.
(cd "$U" && bash "$C" run run_umb1)
check 'root: pinned at the Run registration' "$(cd "$U/stray" && FAKE_CURRENT=run_umb1 bash "$C" root)" "$UP"
out=$(cd "$U/stray" && FAKE_CURRENT=run_umb1 bash "$C" spec --key ABC-9 --title 'T')
case "$out" in *"Umbrella process at $UP/tools."*) ok 'spec: the pinned root wins over the cwd' ;; *) no 'spec: the pinned root wins over the cwd' ;; esac
(cd "$U/stray" && bash "$C" run run_umb1)
check 'root: a second registration keeps the first pin' "$(FAKE_CURRENT=run_umb1 bash "$C" root)" "$UP"
check 'root: with no Run, derived from the cwd' "$(cd "$U/kid" && bash "$C" root)" "$UP"
check 'root: <dir> re-pins it' "$(FAKE_CURRENT=run_umb1 bash "$C" root "$U/stray")" "$(cd "$U/stray" && pwd -P)"
if bash "$C" root "$U" 2>/dev/null; then no 'root <dir>: refused with no Run'; else ok 'root <dir>: refused with no Run'; fi
unset ORCA_CLI_COMMAND

exit $fail
