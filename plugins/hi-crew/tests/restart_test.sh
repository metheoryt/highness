#!/usr/bin/env bash
# What a restart leaves of a Run (highness#566): a worker lost after its PR merged, with a question open or
# orphaned (lib/lost.sh), and a Run whose session did not come back (lib/restored.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_restart.sh"

# --- merged, never reported: finished by its own worker
world; tkt M-1 run_a merged; lost M-1; lk; lk; lk
check 'a worker lost after its PR merged, before it reported: resumed once' "$(worked M-1)" 1
has 'and told that only what follows the merge is left' "$(cat "$S/specs/M-1.resumed.md" 2>/dev/null)" 'is merged'
world; tkt M-1 run_a merged; lost M-1; msg w1 worker_done run_a ctx_M-1 'done'; lk; lk
check 'one that had reported: left alone' "$(worked M-1)" 0
ORCA_TERMINAL_HANDLE=term_a bash "$C" resume M-1 >/dev/null 2>"$T/err"
has 'nor resumed by hand' "$(cat "$T/err")" 'PR is merged'
world; tkt M-1 run_a merged; lost M-1
ORCA_TERMINAL_HANDLE=term_a bash "$C" resume M-1 >/dev/null 2>&1; check 'by hand, never reported: resumed' "$(worked M-1)" 1
world; tkt M-1 run_a closed; lost M-1; lk; lk; check 'a PR closed without a merge stays with the person' "$(worked M-1)" 0

# --- lost while its question waits: named once, resumed once answered
world; tkt Q-1 run_a open; lost Q-1; msg q1 question run_a ctx_Q-1 'Blue or green?'; lk; lk; lk
check 'lost with an open question: not resumed' "$(worked Q-1)" 0
check 'the coordinator is told once' "$(told | grep -c 'Q-1.*Blue or green?')" 1
has 'by a message that names the question' "$(sent run:run_a)" '(ask q1)'
msg a1 status run_a '' 'Green' q1; lk; lk
check 'answered: resumed, once' "$(worked Q-1)" 1

# --- Orca still counts it running, with nothing left in its workspace
orphan() { printf '{"ok":true,"result":{"terminals":[{"handle":"t_o","worktreePath":"%s","connected":true,"writable":true,"agentIdentity":null,"orphaned":true}]}}' "$T/ws/$1" >"$T/terms"; }
world; tkt O-1 run_a open; orphan O-1; lk; lk; lk
check 'an orphaned worker Orca calls live: resumed, once' "$(worked O-1)" 1
world; tkt O-1 run_a open; lk; lk; check 'a live worker is left alone' "$(worked O-1)" 0
s() { HI_LOST_SETTLE=300 HI_NOW=$((1800000000 + $1)) bash "$C" resume-lost; }
world; tkt O-1 run_a open; orphan O-1; s 0; rm "$T/terms"; s 600; orphan O-1; s 3600
check 'orphaned for a moment twice, an hour apart: not yet' "$(worked O-1)" 0
s 4000; check 'and resumed once it lasts' "$(worked O-1)" 1
world; tkt O-1 run_a open; : >"$T/hang"; t0=$(date +%s); HI_WATCH_LIMIT=2 bash -c 'timeout 60 bash "$1" resume-lost' - "$C"
[ $(($(date +%s) - t0)) -lt 40 ] && ok 'an Orca that hangs is cut off' || no 'an Orca that hangs is cut off'

# --- a Run no session holds
at() { HI_NOW=$((1800000000 + $1 * 60)) bash "$C" unheld; }
world; tkt R-1 run_a open; lost R-1; tkt R-2 run_b open; rm "$T/live/term_a"
at 0; at 10; at 20; check 'under 30 minutes: no one is told' "$(sent_n run:run_b)" 0
at 30; at 40; at 50
check 'after 30: another live coordinator is told, once' "$(sent_n run:run_b)" 1
B=$(sent run:run_b)
has 'which Run' "$B" 'run_a'; has 'its tickets' "$B" 'R-1: Title R-1'; hasnt 'only its own' "$B" 'R-2'
has 'how to take it, on their word' "$B" 'run --take run_a'
check 'no worker is moved to another Run' "$(worked R-1)" 0
check 'and the Run is not taken' "$(cat "$T/bound/run_a")" term_a
: >"$T/live/term_a"; at 60; rm "$T/live/term_a"; at 70; at 80; at 90; check 'held again and lost again: counted afresh' "$(sent_n run:run_b)" 1
at 100; check 'and told once more' "$(sent_n run:run_b)" 2
world; tkt R-1 run_a open; rm "$T/live/term_a"; at 0; at 600
check 'the machine was off between two looks: that time does not count' "$(sent_n run:run_b)" 0
at 610; at 620; at 630; at 1200; at 1210; at 1220; at 1230; check 'told, then off for a night: not told again' "$(sent_n run:run_b)" 1
world; tkt R-1 run_a open; rm "$T/live/term_a" "$T/live/term_b"; at 0; at 10; at 20; at 30; check 'no live coordinator: it waits' "$(wc -c <"$T/sent" | tr -d ' ')" 0
: >"$T/live/term_b"; at 40; check 'and is told once there is one' "$(sent_n run:run_b)" 1
world; tkt R-1 run_a open; at 0; : >"$T/down"; at 10; at 20; at 30; at 40; rm "$T/down"; at 50
check 'Orca down: nobody is said to be gone' "$(sent_n run:run_b)" 0

[ "$fail" = 0 ] && echo 'restart: all passed'
exit $fail
