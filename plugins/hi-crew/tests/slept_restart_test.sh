#!/usr/bin/env bash
# crew.sh watch: a worker that ended its turn to wait for background tasks, which a restart then killed, is
# told to go on, once per notice (highness#674): Claude Code writes the notice and starts no turn on it.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_slept.sh"
export FAKE_HOLDER=term_coord

ended() { echo '{"type":"assistant","isSidechain":false,"uuid":"a9","message":{"model":"claude-opus-5-5","stop_reason":"end_turn","content":[{"type":"text","text":"I wait."}]}}' >>"$TR"; }
lost() { # <uuid> [<summary>] [<origin kind>] [<status>] [<sidechain>]
  jq -cn --arg u "$1" --arg t "${2:-$ONE}" --arg o "${3:-task-notification}" --arg st "${4:-stopped}" --argjson s "${5:-false}" '{type: "user", isSidechain: $s, uuid: $u,
    origin: {kind: $o}, promptSource: "system", message: {role: "user", content: "<task-notification>\n<task-id>b1</task-id>\n<status>\($st)</status>\n<summary>\($t)</summary>\n<note>No completion record was found for it in the previous session.</note>\n</task-notification>"}}' >>"$TR"
}
DIED="didn't finish before the previous session ended" ONE="Background shell command didn't finish before the previous session ended"
start; ended; lost n1; after; watch; watch
check 'a restart killed its task: told once' "$(told)|$(events)" "$(printf "1|S-1\tits background tasks died in a restart: the watch told it to continue\tcoordinator")"
case "$(grep -- '--to dispatch' "$SENT")" in *'--delivery immediate'*'no result will come'*) ok 'and that no result will come' ;; *) no "the send: $(cat "$SENT")" ;; esac
start; ended; lost n1 "2 background shell command tasks $DIED. Task ids: b1, b2."; watch; check 'several tasks in one notice' "$(told)" 1
start; ended; lost n1 "Background agent \"Nap\" $DIED"; lost n2; watch; watch; check 'a subagent and a command, two notices: told once' "$(told)" 1
ended; lost n3; watch; check 'a later restart counts again' "$(told)" 2

start; ended; lost n1; echo '{"type":"assistant","isSidechain":false,"uuid":"a1","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"Again."}]}}' >>"$TR"; watch; quiet 'one that went on by itself after the restart'
start; lost n1; watch; quiet 'a turn the restart cut off: Orca itself tells that one'
start; ended; lost n1; FAKE_HOLDER=term_old FAKE_GONE=term_old watch; quiet 'the Run on a terminal the restart closed: not yet'
FAKE_HOLDER='' watch; quiet 'nor while Orca does not say who holds it'
FAKE_HOLDER=term_new watch; check 'and once another holds it, told from that one' "$(told)|$(grep -c -- '--from term_new --type status --delivery immediate' "$SENT")" '1|1'
H="$HIGHNESS_STATE/crew/handles/run_s1"; mv "$H" "$H-other"; start; ended; lost n1; FAKE_HOLDER='' watch; FAKE_HOLDER='' watch
check 'a coordinator with no terminal (a chat): told once that nobody told the worker' "$(told)|$(events)" \
  "$(printf "0|S-1\tits background tasks died in a restart, and the watch could not tell it to continue (no coordinator terminal): tell it yourself\tcoordinator")"
mv "$H-other" "$H"
start; ended; lost n1 '' human; watch; quiet 'the notice pasted by someone'
start; jq -cn --arg t "<task-notification><status>stopped</status><summary>$ONE</summary></task-notification>" '{type:"assistant",isSidechain:false,uuid:"q1",message:{model:"claude-opus-5-5",content:[{type:"text",text:$t}]}}' >>"$TR"; watch; quiet 'a worker quoting the notice'
start; ended; lost n1 "Background command \"grep $DIED\" was stopped"; watch; quiet 'a task named after the notice'
start; ended; lost n1 '' '' completed; watch; quiet 'a task that finished'
start; ended; lost n1 '' '' '' true; watch; quiet "a subagent's notice"
start; ended; lost n1; FAKE_INBOX=$Q watch; quiet 'the notice and an open ask'
mkdir -p "$HIGHNESS_STATE/crew/inbox/S-1"; F="$HIGHNESS_STATE/crew/inbox/S-1/q-1.json"
echo '{"id":"q-1","kind":"question","ticket":"S-1","title":"Which?","by_file":true,"asker":"ctx_0","asked_at":"2026-01-01T10:00:00Z","asked_text":"Which?"}' >"$F"
start; ended; lost n1; watch; quiet 'the notice and a question kept as a file, asked by an earlier worker'; rm -f "$F"
start; ended; lost n1; FAKE_INBOX=down watch; quiet 'the notice and an inbox that cannot be read'
start; ended; lost n1; FAKE_WAIT='{"kind":"permission"}' FAKE_PS=blocked watch; quiet 'the notice and a dialog'
mkdir -p "$HIGHNESS_STATE/held"; start; ended; lost n1; jq -cn --arg w "$WS" '{workspace: $w, session: "sid1", config_dir: "/x", since: "now", via: "job"}' >"$HIGHNESS_STATE/held/1.json"
watch; quiet 'the notice and the budget hold'; rm -f "$HIGHNESS_STATE/held/1.json"
start; ended; lost n1; FAKE_REFUSE=recipient_busy watch; quiet 'the notice, and it works again'
start; ended; lost n1; FAKE_REFUSE=recipient_held watch; watch
check 'the notice and a refused send: the coordinator is told, once' "$(told)|$(events)" \
  "$(printf "0|S-1\tits background tasks died in a restart, and the watch could not tell it to continue (recipient_held): tell it yourself\tcoordinator")"

start; err e1; lost n1; watch; check 'the sleep cut its turn off, then a restart killed its tasks: told once' "$(told)" 1
case "$(grep -- '--to dispatch' "$SENT")" in *'Check what your last step and those tasks already did'*) ok 'and to look at its last step too' ;; *) no "the send: $(cat "$SENT")" ;; esac
# A chat brought back in a new terminal: Orca tells it the Run is its own, and its old terminal is dead.
start; ended; lost n1; FAKE_HOLDER=term_old FAKE_GONE=term_old FAKE_MINE=run_s1 ORCA_TERMINAL_HANDLE=term_back watch; quiet 'the watch run by a chat whose Run is still on its dead terminal: not yet'

# --- its item, with the watch holding the Run itself, stands while the notice is the last word
I="$HIGHNESS_STATE/crew/inbox/S-1/s-1.json"; mkdir -p "${I%/*}"
echo '{"id":"s-1","kind":"stand","ticket":"S-1","cause":"slept n1","closed":null}' >"$I"
sweep() { bash "$C" stand-sweep; jq -r 'if .closed == null then "open" else "closed" end' "$I"; }
check 'its item stands while nothing followed the notice' "$(sweep)" open
mv "$TR" "$TR.away"; check 'and while its chat cannot be found' "$(sweep)" open; mv "$TR.away" "$TR"
ended; check 'it goes once the worker went on' "$(sweep)" closed

[ "$fail" = 0 ] && echo 'slept after a restart: all passed'
exit $fail
