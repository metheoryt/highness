#!/usr/bin/env bash
# lib/action.sh, a run on the person's yes: with no open question, with the relay killed, with the
# runner killed, and not shown while the workspace is ahead of the PR — against a fake Orca and a
# fake PR state.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" ORCA_TERMINAL_HANDLE=term_coord
export HI_WATCH_FOREGROUND=1  # the look waits for its sweep of the actions
export HI_WT_SH="$T/no-wt.sh" HI_GUARD="$T/none" HI_CLAUDE_DIRS="$T/none" FAKE_T="$T"
unset ORCA_AGENT_SESSION_ID HI_NO_BIND HI_ACTION_WAIT HI_ACTION_SETSID
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] is there" ;; *) ok "$1" ;; esac; }
until_ok() { # <name> <command…>: wait until it holds, 20 s at most
  local n=0 name=$1; shift
  until "$@" >/dev/null 2>&1; do n=$((n + 1)); [ "$n" -le 200 ] || { no "$name: never came"; return 1; }; sleep 0.1; done
}
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }
S="$T/state/crew" W="$T/ws"
mkdir -p "$T/bin" "$W" "$T/o" "$S/handles"
echo run_a >"$S/run"; echo term_kept >"$S/handles/run_a"
git init -q "$W"
commit() { git -C "$W" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$1"; }
commit one
echo "{\"crew\":{\"pr_state\":\"cat '$T/pr'\"}}" >"$HIGHNESS_CONFIG"
head() { git -C "$W" rev-parse HEAD; }
pushed() { printf '{"state":"open","head":"%s"}' "$(head)" >"$T/pr"; }

# Under $T/o: `sent` (reply|send, target, --for or -, --from or -, body), `told` (mail to the Run),
# and inbox.json. ctx_done has reported: mail to it starts ctx_fu.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
o=$FAKE_T/o; sub="$2"; shift 2; ask=-; from=-; d=''
while [ $# -gt 0 ]; do
  case "$1" in --id) id=$2 ;; --to) to=$2 ;; --for) ask=$2 ;; --from) from=$2 ;; --dispatch) d=$2 ;; --subject) subj=$2 ;; --body-file) bf=$2 ;; esac
  shift
done
case "$sub" in
  worker-show) case "$d" in ctx_done) echo '{"ok":true,"result":{"state":"succeeded","stage":"settled"}}' ;;
      *) echo '{"ok":true,"result":{"state":"running","stage":"running"}}' ;; esac ;;
  reply) { printf 'reply %s ' "$id"; cat "$bf"; echo; } >>"$o/sent"; echo '{"ok":true,"result":{}}' ;;
  send) case "$to" in
      run:*) printf '%s\n' "$subj" >>"$o/told"; echo '{"ok":true,"result":{}}' ;;
      *) { printf 'send %s %s %s ' "${to#dispatch:}" "$ask" "$from"; cat "$bf"; echo; } >>"$o/sent"
        if [ "$to" = dispatch:ctx_done ]; then echo '{"ok":true,"result":{"dispatchId":"ctx_fu","taskId":"task_fu"}}'
        else echo '{"ok":true,"result":{}}'; fi ;;
    esac ;;
  inbox) cat "$o/inbox.json" ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
printf '#!/bin/sh\nexit 1\n' >"$T/bin/gh"
chmod +x "$T/bin/fakeorca" "$T/bin/gh"
export PATH="$T/bin:$PATH" ORCA_CLI_COMMAND="$T/bin/fakeorca"
echo '{"body":"Go ahead","points":[{"question":"Run it?","options":[{"name":"yes"}],"took":"option","picked":"yes","reply":"да"}]}' >"$T/r"

fresh() { # <dispatch> [<inbox message>]: ticket K-1 with a PR at the workspace's HEAD, nothing said or run
  rm -rf "$T/state/register" "$T/state/log.jsonl" "$S/answers" "$S/actions" "$S/watch" "$T/o" "$T/ran" "$T/go"; mkdir -p "$T/o"
  : >"$T/o/sent"; : >"$T/o/told"; printf '{"ok":true,"result":{"messages":[%s]}}' "${2:-}" >"$T/o/inbox.json"; pushed
  bash "$C" record K-1 "{\"workspace\":\"$W\",\"root\":\"$W\",\"run\":\"run_a\",\"dispatch\":\"$1\",\"pr\":\"https://forge/pr/1\"}"
}
echo "echo ran >>'$T/ran'; echo step done" >"$T/quick.sh"
# Runs until $T/go is there, so a test decides when it ends, or until this test is gone ($$, written
# into the script): the action runs detached, and no trap runs on SIGKILL (highness#558).
echo "echo ran >>'$T/ran'; echo half way; until [ -e '$T/go' ] || ! kill -0 $$ 2>/dev/null; do sleep 0.1; done; echo step done" >"$T/slow.sh"
meta() { jq -r "$1" "$S/actions/K-1/$a.json"; }
is() { [ "$(meta .status)" = "$1" ]; }
relay() { bash "$C" relay K-1 --action "$a" --head "$(head)" "$@" "$T/r" 2>&1; }
sent() { grep -cE '^(reply|send) ' "$T/o/sent"; }
ran() { grep -c ran "$T/ran" 2>/dev/null; }
picks() { bash "$C" choices K-1 | jq -rs 'map("\(.picked) \(.ask == .action)") | join(",")'; }
question() { printf '{"id":"q1","run_id":"run_a","type":"question","thread_id":"q1","created_at":"2026-01-01T01:00:00Z","body":"%s","payload":"{\\"dispatchId\\":\\"ctx_live\\"}"}' "$1"; }

# --- no open question
fresh ctx_done; a=$(bash "$C" action K-1 "$T/quick.sh")
out=$(relay); rc=$?
has 'no question: ran, and went to the ticket'"'"'s Dispatch as a follow-up' "$rc $out" "0 action $a ran: it succeeded"
has 'no question: relay says where it went' "$out" 'relayed K-1 yes → ctx_fu'
has 'no question: the worker hears the outcome, then the words; Orca is named no question' "$(cat "$T/o/sent")" "send ctx_done - - hi-crew ran action $a once"
has 'no question: the words follow' "$(cat "$T/o/sent")" 'Go ahead'
check 'no question: one run, one choice keyed by the action' "$(ran) $(picks)" '1 yes true'
check 'the yes is on the action: at which head, when' "$(meta '"\(.approved.head) \(.approved.at | test("^20")) \(.status) \(.delivered)"')" "$(head) true applied true"
has 'no question: a repeat runs and sends nothing' "$(relay)" 'already relayed'
check 'no question: still one run, one send' "$(ran) $(sent)" '1 1'

# A question about something else stays open; the one that names the action is answered.
fresh ctx_live "$(question 'A or B?')"; a=$(bash "$C" action K-1 "$T/quick.sh"); relay >/dev/null
check 'another question: not answered by the yes' "$(cut -d' ' -f1-2 "$T/o/sent" | sed -n 1p) $(bash "$C" asks | cut -f1)" 'send ctx_live q1'
fresh ctx_live; a=$(bash "$C" action K-1 "$T/quick.sh")
printf '{"ok":true,"result":{"messages":[%s]}}' "$(question "May I run $a?")" >"$T/o/inbox.json"; relay >/dev/null
check 'a question that names the action: the yes answers it' "$(cut -d' ' -f1-2 "$T/o/sent" | sed -n 1p) $(picks)" 'reply q1 yes false'

# --- the session dies while the action runs: HI_ACTION_SETSID=0 is a box with no setsid (macOS)
for mode in 1 0; do
  export HI_ACTION_SETSID=$mode
  fresh ctx_live; a=$(bash "$C" action K-1 "$T/slow.sh")
  printf '{"ok":true,"result":{"messages":[%s]}}' "$(question "May I run $a?")" >"$T/o/inbox.json"
  set -m; relay >/dev/null & r=$!; set +m
  until_ok "relay killed ($mode): the script started" test -s "$T/ran"
  kill -9 -- "-$r"; wait "$r" 2>/dev/null
  check "relay killed ($mode): the action runs on, its pid recorded" "$(meta .status) $(kill -0 "$(meta .pid)" && echo alive)" 'running alive'
  check "relay killed ($mode): its question is not asked again" "$(bash "$C" asks)" ''
  has "relay killed ($mode): the yes is shown as given" "$(bash "$C" action-show K-1 "$a")" 'the yes is given, do not ask for it again'
  has "relay killed ($mode): the same relay only says it runs" "$(HI_ACTION_WAIT=0 relay)" "action $a still runs"
  bash "$C" watch
  check "relay killed ($mode): the watch leaves a live run alone" "$(meta .status) $(sent)" 'running 0'
  touch "$T/go"; until_ok "relay killed ($mode): the coordinator is told" test -s "$T/o/told"
  until_ok "relay killed ($mode): the worker is told" test -s "$T/o/sent"
  has "relay killed ($mode): the worker hears the outcome" "$(cat "$T/o/sent")" "reply q1 hi-crew ran action $a once"
  check "relay killed ($mode): the coordinator is told" "$(cat "$T/o/told")" "K-1: action $a ran: it succeeded"
  check "relay killed ($mode): one run, one send, one choice" "$(ran) $(sent) $(picks)" '1 1 yes false'
done
unset HI_ACTION_SETSID

# --- a run longer than the relay waits
fresh ctx_live; a=$(bash "$C" action K-1 "$T/slow.sh")
out=$(HI_ACTION_WAIT=0 relay); rc=$?
has 'long run: relay leaves it running, exit 0' "$rc $out" "0 action $a still runs"
touch "$T/go"; until_ok 'long run: settled without relay' test -s "$T/o/told"
until_ok 'long run: the worker is told' test -s "$T/o/sent"
check 'long run: one run, one send' "$(ran) $(sent)" '1 1'

# --- the runner dies
fresh ctx_live; a=$(bash "$C" action K-1 "$T/slow.sh"); HI_ACTION_WAIT=0 relay >/dev/null
until_ok 'runner killed: the script started' test -s "$T/ran"
kill -9 "$(meta .pid)"; bash "$C" watch
check 'runner killed, its script alive: not called over' "$(meta .status)" running
touch "$T/go"; gone() { ! ps -A -ww -o args= | grep -F "/$a.sh" | grep -Fv grep >/dev/null; }; until_ok 'the script ended' gone
has 'runner killed: action-show says the outcome is unknown' "$(bash "$C" action-show K-1 "$a")" 'its process is gone: outcome unknown'
bash "$C" watch
check 'runner killed: interrupted' "$(meta '"\(.status) \(.delivered)"')" 'interrupted true'
has 'runner killed: the worker is told to check' "$(cat "$T/o/sent")" "OUTCOME UNKNOWN: hi-crew started action $a"
has 'runner killed: with the output so far' "$(cat "$T/o/sent")" 'half way'
has 'runner killed: the coordinator is told' "$(cat "$T/o/told")" "K-1: action $a was cut off: outcome unknown"
has 'runner killed: the yes is kept, not to be given again' "$(bash "$C" action-show K-1 "$a")" 'the yes is given, do not ask for it again'
out=$(relay --again); rc=$?
has 'runner killed: never run again' "$rc $out" '2 crew: relay: action'
bash "$C" watch; check 'runner killed: one run, one send, told once, one choice' "$(ran) $(sent) $(wc -l <"$T/o/told" | tr -d ' ') $(picks)" '1 1 1 yes true'

# The runner claims a record once: one already called over, or claimed, is not run.
fresh ctx_live; a=$(bash "$C" action K-1 "$T/quick.sh")
for rec in '{"status":"interrupted","approved":{"head":"x"}}' '{"status":"running","approved":{"head":"x"},"pid":1}' '{"status":"prepared"}'; do
  m="$S/actions/K-1/$a.json"; jq -c --argjson r "$rec" '. + $r' "$m" >"$T/m" && cp "$T/m" "$m"
  bash "$C" action-run K-1 "$a" 1; check "the runner leaves $rec alone" "$? $(ran)" '1 '
done

# A record an older hi-crew left `running`: no pid, no yes stored.
for open in 1 0; do
  fresh ctx_live; a=$(bash "$C" action K-1 "$T/quick.sh"); m="$S/actions/K-1/$a.json"
  jq '. + {status: "running", ran_at: "2026-01-01T00:00:00Z"}' "$m" >"$T/m" && cp "$T/m" "$m"
  [ "$open" = 1 ] || bash "$C" close K-1 2>/dev/null
  bash "$C" watch; bash "$C" watch
  check "an older record (open: $open): interrupted, told once, not run" "$(meta .status) $(sent) $(wc -l <"$T/o/told" | tr -d ' ') $(ran)" "interrupted $open 1 "
done

# Orca hangs as the outcome is told: the look ends without it, and once Orca answers it is told once (highness#562).
printf '#!/bin/sh\nwhile [ -e "%s/hung" ]; do : >"%s/hanging"; sleep 0.2; done\nexec "%s" "$@"\n' "$T" "$T" "$ORCA_CLI_COMMAND" >"$T/bin/hungorca"; chmod +x "$T/bin/hungorca"
fresh ctx_live; a=$(bash "$C" action K-1 "$T/quick.sh"); m="$S/actions/K-1/$a.json"
jq '. + {status: "running", ran_at: "2026-01-01T00:00:00Z"}' "$m" >"$T/m" && cp "$T/m" "$m"; touch "$T/hung"
HI_ACTION_TELL_LIMIT=600 HI_WATCH_LIMIT=3 HI_WATCH_FOREGROUND='' ORCA_CLI_COMMAND="$T/bin/hungorca" bash "$C" watch 2>/dev/null
until_ok 'Orca hangs, and the look has ended: the sweep waits for it' test -e "$T/hanging"
check 'Orca hangs: told to no one yet' "$(sent) $(cat "$T/o/told" 2>/dev/null)" '0 '
rm "$T/hung"; until_ok 'Orca answers: the sweep ends' test ! -e "$S/watch/actions.lock"
check 'and lets go of the answers' "$(ls -d "$S/answers/K-1.lock" 2>/dev/null)" ''
bash "$C" watch; bash "$C" watch
check 'Orca answers: told once, sent once, not run' "$(sent) $(wc -l <"$T/o/told" | tr -d ' ') $(ran)" '1 1 '

# --- the workspace is ahead of the PR
fresh ctx_live; a=$(bash "$C" action K-1 "$T/quick.sh"); commit 'Merge main'
out=$(bash "$C" action-show K-1 "$a" 2>&1); rc=$?
has 'ahead of the PR: not shown, says to push' "$rc $out" "2 crew: action-show: $a cannot run yet: the PR head is"
has 'ahead of the PR: by how much' "$out" '1 commit(s) ahead of it'
hasnt 'ahead of the PR: no script, no head to say yes to' "$out" 'relay --head'
has 'ahead of the PR: a yes given anyway runs nothing' "$(relay)" 'still prepared'
check 'ahead of the PR: still prepared, no yes stored' "$(meta '"\(.status) \(.approved)"') $(ran)" 'prepared null '
pushed; has 'pushed: shown' "$(bash "$C" action-show K-1 "$a")" "relay --head $(head)"
echo '{}' >"$T/pr"; has 'a PR head that cannot be read does not hide it' "$(bash "$C" action-show K-1 "$a")" 'relay --head'

exit $fail
