#!/usr/bin/env bash
# Two talks on one goal (_caps.sh) hold the new tickets of that goal alone; a start by hand is told and goes on.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_caps.sh"

busy; for g in ship other; do bash "$G" open $g '{"done_criterion":"it ships","appetite":"2w"}' --drive >/dev/null; done
for k in D-1 D-2 D-3 D-4; do worker $k; done; for k in D-1 D-2; do bash "$C" link $k ship 2>/dev/null; done
bash "$C" link N-1 ship 2>/dev/null; bash "$C" link N-2 other 2>/dev/null
ask D-1 talk; ask D-2 minute; ask D-3 talk; ask D-4 talk
ready N-1; check 'a talk and one to sign on a goal, two talks on none: its ticket would start' "$(dry | cut -f1,2 | grep N-1)" "would-start${TAB}N-1"
bash "$C" inbox move "$(jq -r .id "$S"/inbox/D-2/q-*.json)" talk; ready N-1 N-2 N-3; auto
check 'two talks: the ticket of that goal waits, another goal'"'"'s and one of no goal start' "$(new)" 'N-2 N-3 '
has 'the listing names the goal' "$(box | sed -n 1p)" 'no new ticket of ship starts'
has 'by hand it is said and goes on' "$(printf 'Do it.\n' >"$T/spec"; mkdir -p "$T/ws/H-1"; : >"$T/live/term_a"; cd "$T/root" && ORCA_TERMINAL_HANDLE=term_a bash "$C" start H-1 --title Hand --spec-file "$T/spec" --repo "path:$T/root" --base main --workspace "$T/ws/H-1" --root "$T/root" --parent ship --decided 2>&1 >/dev/null)" 'H-1: 2 or more talks'
check 'its worker runs' "$(worked H-1)" 1
hand() { mkdir -p "$T/ws/$1"; (cd "$T/root" && ORCA_TERMINAL_HANDLE=term_a bash "$C" start "$1" --title Hand --spec-file "$T/spec" --repo "path:$T/root" --base main --workspace "$T/ws/$1" --root "$T/root" --decided "${@:2}" 2>&1 >/dev/null); }
bash "$C" link https://github.com/o/r/pull/7 ship 2>/dev/null
has 'its goal known by a ref alone: the same' "$(hand H-2 --facts '{"refs":["https://github.com/o/r/pull/7"]}')" 'H-2: 2 or more talks'
bash "$C" record H-3 '{"title":"Hand","parent":"ship","start_failed":"2026-01-01T00:00:00Z"}'; has 'or kept from an earlier start' "$(hand H-3)" 'H-3: 2 or more talks'
bash "$C" record H-4 '{"title":"Hand","refs":["https://github.com/o/r/pull/8"],"start_failed":"2026-01-01T00:00:00Z"}'
jq -nc '{kind: "pointer", parent: "ship", title: "pr 8", refs: ["https://github.com/o/r/pull/8"]}' | bash "$REG" add ref-pr-8 -
out=$(hand H-4); check 'the goal said is the one it ends up with, by a ref it kept' "$(case "$out" in *'H-4: 2 or more talks'*) echo ship ;; *) echo inbox ;; esac)" "$(bash "$C" get --last H-4 | jq -r .parent)"

[ "$fail" = 0 ] && echo 'caps_goal: all passed'
exit $fail
