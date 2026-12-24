#!/usr/bin/env bash
# Work under the Run the watch holds itself (lib/pass.sh, highness#660): a labelled ticket starts, a lost worker is
# resumed, a chat's ticket goes under it, with no chat needed; and the way back.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_pass.sh"

# --- started by the label, resumed, with no chat open
alone; echo '{"key":"L-1","title":"Labelled","url":"https://t/L-1","created":"2026-01-01"}' >"$CANDS"; look
check 'a labelled ticket starts with no chat open' "$(grep -c 'L-1' "$T/starts")" 1
has 'under the Run of the watch, from its tab' "$(cat "$T/starts")" "--run $(prun) --from $(pane)"
has 'in the log' "$(log)" 'started by autostart'
check 'and no item' "$(stands)" ''
D=$(bash "$C" get --last L-1 | jq -r .dispatch); : >"$CANDS"
mkdir -p "$T/ws/L-1"; bash "$C" record L-1 "$(jq -nc --arg w "$T/ws/L-1" '{workspace: $w, pr: "https://forge/pr/L-1"}')"; echo '{"state":"open"}' >"$T/pr/L-1"
jq -c --arg w "r::$T/ws/L-1" '. + {workspace: $w, state: "failed", stage: "process_exited", liveness: "exited", lastError: "Agent process lost; its terminal host or session is gone"}' "$T/disp/$D" >"$T/d" && mv "$T/d" "$T/disp/$D"
look; look
check 'its worker was killed: resumed, once' "$(worked L-1)" 1
has 'from the tab' "$(tail -1 "$T/starts")" "--from $(pane)"
has 'which the log says' "$(log)" 'the watch resumed it'
check 'and no item says' "$(stands)" ''

# --- started from a chat: under the Run of the watch, the chat hears of it while it is open
alone; look; : >"$T/live/term_a"; printf 'Do it.\n' >"$T/spec"
start() { (cd "$T/root" && ORCA_TERMINAL_HANDLE=term_a bash "$C" start "$1" --title "By hand" --spec-file "$T/spec" --repo "path:$T/root" --base main --workspace "$T/ws/$1" --root "$T/root" --decided); }
mkdir -p "$T/ws/C-1" "$T/ws/C-2"; start C-1 >/dev/null 2>"$T/err" || cat "$T/err"
check 'a chat starts a ticket: under the Run of the watch' "$(bash "$C" get --last C-1 | jq -r .run)" "$(prun)"
check 'the chat keeps its own Run' "$(held_by run_a)" term_a
msg c1 worker_done "$(prun)" "$(bash "$C" get --last C-1 | jq -r .dispatch)" 'All is done'; look
has 'it is told what happens' "$(sent run:run_a)" 'its worker reported'
rm "$T/live/term_a"; : >"$T/sent"; : >"$T/mail"; msg c2 escalation "$(prun)" "$(bash "$C" get --last C-1 | jq -r .dispatch)" 'I am stuck'; look
check 'closed: nothing is sent into its Run' "$(cat "$T/sent")" ''
has 'and what stands is an item all the same' "$(stands)" 'its worker needs someone'

# --- the way back
R=$(prun); H=$(pane); on 'del(.crew.unattended)'; look
has 'off: the tab is closed' "$(cat "$T/closed")" "$H"
: >"$T/live/term_a"; start C-2 >/dev/null 2>"$T/err" || cat "$T/err"
check 'a new ticket goes under the chat as before' "$(bash "$C" get --last C-2 | jq -r .run)" run_a
ORCA_TERMINAL_HANDLE=term_a bash "$C" run --take "$R" >/dev/null 2>&1
check 'and a session takes the Run of the watch' "$(held_by "$R")" term_a

[ "$fail" = 0 ] && echo 'pass_start: all passed'
exit $fail
