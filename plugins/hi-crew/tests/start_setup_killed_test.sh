#!/usr/bin/env bash
# crew.sh start (highness#574): killed while its branch's workspace is made or set up, and run again: one
# worker in that same workspace, whoever looks first.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start_failed.sh"

# cut_at <when> [<start args>…]: a start on a team branch that died there, with all it ran.
# Over when all it ran is gone: on a loaded box Orca's stand-in outlives the start by a moment, and while its
# call is among the processes the next start rightly says that the workspace may still be made.
cut_at() {
  local k=$1 i=0; shift; clean; (FAKE_KILL=$k kstart --branch fix/eight "$@") 2>/dev/null
  while ps -A -o args= | grep -F "workspace --repo path:$T/root
worktree create --repo path:$T/root" | grep -Fv 'grep -F' >/dev/null && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
}
again() { start --branch fix/eight "$@" >/dev/null; }

# --- killed in the wait for the setup, or before Orca's answer arrived: one worker, one workspace
for at in setup made; do
  for first in no watch; do
    FAKE_SETUP=0 cut_at $at
    check "killed at $at: no worker, one workspace" "$(starts) $(trees)" '0 c1 '
    [ $first = no ] || watch
    again; rc=$?
    check "killed at $at, watch first: $first: one worker in that workspace" "$rc $(state) $(trees)$(place) $(fact .branch)" "0 1 ctx_new1 1 done running c1 $T/ws/c1 fix/eight"
  done
done
FAKE_SETUP=0 cut_at setup; watch
has 'the watch looks first: said, with the workspace' "$(told)" "nothing runs, start it again (it uses the workspace left, $T/ws/c1)"

# --- its setup still runs, or was cut off: the worker is told
FAKE_SETUP=5 cut_at setup; again
has 'the setup may still run: the worker is told to wait for it' "$(cat "$T/sent")" "ps -A -o args= | grep -F"
has 'the setup may still run: and to run it when it was cut off' "$(cat "$T/sent")" 'Check the workspace'

# --- used again only when it is clean
for at in setup made; do
  FAKE_SETUP=0 cut_at $at; : >"$T/ws/c1/half"; again; rc=$?
  check "killed at $at, not clean: nothing started" "$rc $(starts) $(trees)" '2 0 c1 '
  has "killed at $at, not clean: named" "$(cat "$T/err")" "left the workspace $T/ws/c1, and it has uncommitted changes"
done

# --- Orca made none: a new one
cut_at unmade; again; rc=$?
check 'killed before Orca made it: one workspace' "$rc $(state) $(trees)" '0 1 ctx_new1 1 done running c2 '

# --- it cannot be told: nothing starts
cut_at made; HI_START_SETTLE=100 again; rc=$?
check 'asked moments ago: not started yet' "$rc $(starts) $(trees)" '3 0 c1 '
has 'asked moments ago: said' "$(cat "$T/err")" 'Run it again in 100 seconds'
FAKE_TREES_DOWN=1 again; rc=$?
check 'Orca silent: nothing started' "$rc $(starts) $(trees)" '3 0 c1 '
FAKE_TREES_PART=true again; rc=$?
check 'only part of the list: nothing started' "$rc $(starts) $(trees)" '3 0 c1 '
again; rc=$?
check 'Orca answers again: one worker, one workspace' "$rc $(state) $(trees)" '0 1 ctx_new1 1 done running c1 '

# --- the start lived, but Orca's answer was no answer
clean; FAKE_CREATE='{"ok":false,"error":{"code":"runtime_timeout","message":"timed out"}}' again; rc=$?
check 'the answer to the create was lost: nothing started' "$rc $(starts) $(trees)" '3 0 c1 '
has 'the answer to the create was lost: said' "$(cat "$T/err")" 'whether Orca made its workspace is not known; nothing started. Run it again in'
HI_START_SETTLE=100 again; rc=$?
check 'the answer was lost, run again at once: not yet' "$rc $(starts) $(trees)" '3 0 c1 '
again; rc=$?
check 'the answer was lost, run again: the same workspace' "$rc $(state) $(trees)" '0 1 ctx_new1 1 done running c1 '
clean; FAKE_CREATE='{"ok":false,"error":{"code":"repo_not_found","message":"no such repo"}}' again; rc=$?
check 'a clear no: the key is free, nothing looked for' "$rc $(starts) $(fact .key)$(ls "$S/starting")" '2 0 '

# --- an older copy's watch drops the entry and knows nothing of the workspace; a closed ticket forgets it
FAKE_SETUP=0 cut_at made; rm "$T/state/register/widgets-8.json"; again; rc=$?
check 'the entry dropped meanwhile: still the same workspace' "$rc $(state) $(trees)" '0 1 ctx_new1 1 done running c1 '
FAKE_SETUP=0 cut_at made; bash "$C" close widgets-8 >/dev/null 2>&1
check 'closed: nothing is looked for' "$(ls "$S/starting")" ''
clean; FAKE_CREATE='{"ok":false,"error":{"code":"runtime_timeout","message":"timed out"}}' again
bash "$C" close widgets-8 >/dev/null 2>&1; rc=$?
check 'closed with no entry, as an unclear answer leaves it: the same' "$rc $(ls "$S/starting")" '0 '
bash "$C" close widgets-8 >/dev/null 2>&1; check 'and once more: refused as before' "$?" 2
clean; again --setup-timeout soon; rc=$?
check 'refused before Orca was asked: nothing is looked for' "$rc $(starts) $(ls "$S/starting")" '2 0 '

# --- a person's workspace on the same branch is not the start's
cut_at unmade; git -C "$T/root" worktree add -q -b fix/eight "$T/ws/mine" origin/main
jq -nc --arg p "$T/ws/mine" '{path: $p, branch: "refs/heads/fix/eight", comment: ""}' >"$T/trees"; again; rc=$?
check 'a workspace a person made on the branch: left alone' "$rc $(place) $(fact .branch)" "0 $T/ws/c2 fix/eight-2"

exit "$fail"
