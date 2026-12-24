# _restart.sh — the shared start of restart_test.sh and restored_test.sh (highness#566): a fake Orca
# whose terminals, Runs and Dispatches live and die on their own, with Orca 1.4.318's answers.
#   $T/live/<handle>    a live terminal; $T/was/<handle>  the handle its restored tab had before
#   $T/bound/<run>      the handle the Run is bound to
#   $T/disp/<ctx>       worker-show's result; $T/mail  the inbox, a message a line; $T/down  Orca is down
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"
export HI_LOST_FOREGROUND=1 HI_LOST_SETTLE=0 HI_LOST_TAKEN=0 HI_CLAUDE_DIRS="$T/acct" HI_WORKER_TTL=0
export HI_RESTORED_FOREGROUND=1 HI_RESTORED_WAIT=0 HI_RESTORED_TRIES=4 FAKE_T="$T"
unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
REG="$HERE/../lib/register.sh"

cat >"$T/bin/fakeorca" <<'FAKE'
#!/bin/sh
t=$FAKE_T; sub="$1 $2"; all="$*"
fail() { printf '{"ok":false,"error":{"code":"%s","message":"%s"}}\n' "$1" "$1"; exit 1; }
[ ! -e "$t/down" ] || { echo 'cannot reach Orca' >&2; exit 1; }
id='' from='' term='' run='' d='' to='' body='' tree=''
shift 2
while [ $# -gt 0 ]; do
  case "$1" in --id) id=$2 ;; --from) from=$2 ;; --terminal) term=$2 ;; --run) run=$2 ;; --dispatch) d=$2 ;;
    --to) to=$2 ;; --body) body=$2 ;; --body-file) body=$(cat "$2") ;; --worktree) tree=${2#path:} ;; esac; shift
done
me=${ORCA_TERMINAL_HANDLE:-}
case "$sub" in
  "orchestration run-show") [ -f "$t/bound/$id" ] || fail run_not_found
    printf '{"ok":true,"result":{"run":{"id":"%s","coordinator_handle":"%s"}}}\n' "$id" "$(cat "$t/bound/$id")" ;;
  "orchestration run-current")
    # From outside, a handle whose terminal died is nobody; a restored tab is known as what it was.
    w=${from:-$me}; [ -n "$w" ] && [ -e "$t/live/$w" ] || fail stable_pane_required
    r=''; for f in "$t/bound"/*; do
      h=$(cat "$f"); [ "$h" != "$w" ] && [ "$h" != "$(cat "$t/was/$w" 2>/dev/null || echo -)" ] || r=${f##*/}
    done
    [ -n "$r" ] && echo "{\"ok\":true,\"result\":{\"runId\":\"$r\"}}" || echo '{"ok":true,"result":{"runId":null}}' ;;
  # From inside a terminal only for itself; from outside for a live one, which leaves every other Run.
  "orchestration run-use"|"orchestration run-create") [ -z "$me" ] || [ -z "$from" ] || [ "$from" = "$me" ] || fail consumer_fenced
    w=${from:-$me}; [ -z "$from" ] || [ -e "$t/live/$w" ] || fail stable_pane_required
    [ ! -e "$t/nobind" ] || fail runtime_error
    if [ "$sub" = "orchestration run-create" ]; then id="run_p$(cat "$t/binds" 2>/dev/null | wc -l | tr -d " ")"; fi
    printf '%s' "$w" >"$t/bound/$id"; echo "$id $w" >>"$t/binds"; printf '{"ok":true,"result":{"runId":"%s"}}\n' "$id" ;;
  "orchestration worker-start")
    [ "$(cat "$t/bound/$run")" = "$from" ] && [ -e "$t/live/$from" ] || fail consumer_fenced
    [ ! -e "$t/nostart" ] || fail no_such_repo
    printf '%s\n' "$all" >>"$t/starts"; n="ctx_n$(wc -l <"$t/starts" | tr -d ' ')"
    printf '{"dispatchId":"%s","state":"ready","stage":"input_accepted","liveness":"live","workspace":"r::%s"}' "$n" "$tree" >"$t/disp/$n"
    printf '{"ok":true,"result":{"dispatchId":"%s","taskId":"task_n","runId":"%s","state":"ready"}}\n' "$n" "$run" ;;
  "orchestration worker-list") jq -cs '{ok: true, result: {workers: .}}' $(ls -t "$t/disp"/*) ;;
  "orchestration worker-show") [ -f "$t/disp/$d" ] || fail dispatch_not_found
    printf '{"ok":true,"result":%s}\n' "$(cat "$t/disp/$d")" ;;
  "orchestration inbox") jq -cs '{ok: true, result: {messages: .}}' "$t/mail" ;;
  "orchestration send")
    case "$to" in dispatch:*) jq -e '.liveness == "live"' "$t/disp/${to#dispatch:}" >/dev/null || fail dispatch_inactive ;; esac
    jq -cn --arg to "$to" --arg b "$body" '{to: $to, body: $b}' >>"$t/sent"; echo '{"ok":true,"result":{}}' ;;
  "terminal show") [ -e "$t/live/$term" ] || { echo '{"ok":true,"result":{"terminal":{"connected":false}}}'; exit 0; }
    printf '{"ok":true,"result":{"terminal":{"handle":"%s","title":"%s","connected":true}}}\n' "$term" "$(cat "$t/title.$term" 2>/dev/null || echo tab)" ;;
  "terminal create") [ ! -e "$t/nopane" ] || fail runtime_unavailable
    printf '%s\n' "$all" >>"$t/panes"; n="term_p$(wc -l <"$t/panes" | tr -d ' ')"; : >"$t/live/$n"
    printf '{"ok":true,"result":{"terminal":{"handle":"%s"}}}\n' "$n" ;;
  "terminal close") rm -f "$t/live/$term"; echo "$term" >>"$t/closed"; echo '{"ok":true,"result":{}}' ;;
  "terminal list") [ ! -e "$t/hang" ] || { sleep 300; : >"$t/gave-up"; }
    if [ -s "$t/terms" ]; then cat "$t/terms"; else echo '{"ok":true,"result":{"terminals":[]}}'; fi ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  "account list") echo '{"ok":true,"result":{"activeAccountId":null,"accounts":[]}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
FAKE

W="$S/watch"
# world: run_a is coordinated from term_a and run_b from term_b, both live, and no ticket is open yet.
world() {
  reset; rm -rf "$T/live" "$T/was" "$T/bound" "$T/disp" "$T/binds" "$T/sent" "$T/down" "$T/terms" "$T/hang" "$T/pr" "$T/state/held" "$T/panes" "$T/closed" "$T/nopane" "$T/nobind" "$T/nostart" "$T"/title.* "$T"/shell.*
  mkdir -p "$T/live" "$T/was" "$T/bound" "$T/disp" "$T/pr" "$S/specs"; rm -f "$S/handles"/*; : >"$T/mail"; : >"$T/sent"
  for w in a b; do : >"$T/live/term_$w"; printf 'term_%s' $w >"$T/bound/run_$w"; echo "term_$w" >"$S/handles/run_$w"; echo "run_$w" >>"$S/run"; done
  live 20 20
  jq -n --arg c "cat '$T/pr/'\$(basename {{PR}})" '{crew: {pr_state: $c}}' >"$HIGHNESS_CONFIG"
}
# tkt <key> <run> <PR state>: an open ticket with a live worker, Dispatch ctx_<key>, and a PR in that state.
tkt() {
  mkdir -p "$T/ws/$1"; echo 'THE SPEC' >"$S/specs/$1.md"; echo "{\"state\":\"$3\"}" >"$T/pr/$1"
  jq -cn --arg d "ctx_$1" --arg w "$T/ws/$1" '{dispatchId: $d, state: "ready", stage: "input_accepted", liveness: "live", workspace: "r::\($w)"}' >"$T/disp/ctx_$1"
  bash "$C" record "$1" "$(jq -nc --arg k "$1" --arg r "$2" --arg ws "$T/ws/$1" --arg root "$T/root" '{title: "Title \($k)", workspace: $ws, run: $r,
    dispatch: "ctx_\($k)", task: "task_\($k)", agent: "claude", model: "opus", root: $root, pr: "https://forge/pr/\($k)"}')"
}
lost() { # <key>: its process and its terminal host died
  jq -c '. + {state: "failed", stage: "process_exited", liveness: "exited", lastError: "Agent process lost; its terminal host or session is gone"}' \
    "$T/disp/ctx_$1" >"$T/d" && mv "$T/d" "$T/disp/ctx_$1"
}
msg() { # <id> <type> <run> <dispatch> <body> [<thread>]
  jq -cn --arg i "$1" --arg t "$2" --arg r "$3" --arg d "$4" --arg b "$5" --arg th "${6:-}" '{id: $i, run_id: $r, type: $t, created_at: (env.MSG_AT // "2026-01-01T10:00:00Z"),
    thread_id: (if $th == "" then null else $th end), body: $b, payload: (if $d == "" then null else ({dispatchId: $d} | tojson) end)}' >>"$T/mail"
}
worked() { cat "$T/starts" 2>/dev/null | grep -c "path:$T/ws/$1 "; }   # how many workers were started for a ticket
sent() { jq -r --arg to "$1" 'select(.to == $to) | .body' "$T/sent"; }
sent_n() { jq -c --arg to "$1" 'select(.to == $to)' "$T/sent" | grep -c .; }
told() { cut -f2,5 "$W/events" 2>/dev/null; }
lk() { bash "$C" resume-lost; }   # the part of a look that is under test; look: the whole of it
look() { bash "$C" watch; }
