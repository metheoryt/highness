#!/usr/bin/env bash
# crew.sh start (highness#541): one worker per ticket whatever dies — killed before, inside and after
# worker-start, before and inside the lock, Orca silent — and the same start run again.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start.sh"

# --- one command: started, recorded, locked
fresh
out=$(start --slug eight --facts '{"waits_on":["https://f/pr/1"]}'); rc=$?
check 'start: exit 0, one worker, recorded, one lock, finished' "$rc $(state)" '0 1 ctx_new1 1 done running'
check 'start: prints what it recorded' "$(printf '%s' "$out" | jq -r '[.key, .workspace, .run] | join(" ")')" "widgets-8 $T/ws/w1 run_aaa111"
has 'start: Orca names the workspace by the key and slug' "$(cat "$T/starts")" '--name widgets-8-eight --base-branch origin/main'
check 'start: more facts are recorded' "$(fact '.waits_on[0]')" https://f/pr/1
check 'start: nothing on how it asks, with crew.inbox off' "$(fact 'has("asks")')" false
fresh; echo '{"crew":{"inbox":true}}' >"$HIGHNESS_CONFIG"; start >/dev/null; check 'start: with it on, its questions are files alone' "$(fact .asks)" file
echo '{}' >"$HIGHNESS_CONFIG"
start >/dev/null; rc=$?
check 'start again: refused, no second worker' "$rc $(starts)" '3 1'
has 'start again: says what continues a lost one' "$(cat "$T/err")" 'crew.sh resume widgets-8'

# --- killed at every step, then started again: never a second worker, one lock comment
for at in after view labelled commented; do
  fresh
  case $at in after) (FAKE_KILL=after kstart) 2>/dev/null ;; *) (GH_KILL=$at kstart) 2>/dev/null ;; esac
  check "killed $at: the key stays held" "$(fact 'if .starting then "held" else "free" end')" held
  start >/dev/null; rc=$?
  check "killed $at, started again: the same worker, finished" "$rc $(state)" '0 1 ctx_new1 1 done running'
done
fresh; (FAKE_KILL=after kstart --exclusive) 2>/dev/null; echo '["ready","in-progress"]' >"$T/labels"
start >/dev/null; check 'an exclusive start is not refused for the label it set itself' "$(state)" '1 ctx_new1 1 done running'
fresh; (FAKE_KILL=after kstart) 2>/dev/null
jq -nc '{author: {login: "x"}, createdAt: "2099-01-01T00:00:00Z", body: "(agent) hi-crew took this ticket for workspace w-far, dispatch ctx_far."}' >"$T/comments"
start >/dev/null; rc=$?
check 'another worker locked it meanwhile: ours is stopped' "$rc $(stopped)" '4 stopped'

# --- before Orca was asked, or Orca made nothing: it starts
fresh; (FAKE_KILL=before kstart) 2>/dev/null
start >/dev/null; rc=$?
check 'Orca made none: started' "$rc $(state)" '0 1 ctx_new1 1 done running'
fresh; (FAKE_KILL=before kstart) 2>/dev/null
HI_START_SETTLE=100 start >/dev/null; rc=$?
check 'asked moments ago: not started yet' "$rc $(starts)" '3 0'

# --- it cannot be told: nothing starts, and that is said
fresh; (FAKE_KILL=before kstart) 2>/dev/null
FAKE_DOWN=1 start >/dev/null; rc=$?
check 'Orca silent: nothing started' "$rc $(starts)" '3 0'
has 'Orca silent: said' "$(cat "$T/err")" 'whether a worker runs is not known: Orca did not say what runs under run_aaa111'
bash "$C" record widgets-8 '{"run":"run_gone"}'
start >/dev/null; rc=$?
check 'a Run Orca does not know: an empty list is no answer' "$rc $(starts)" '3 0'
fresh; (FAKE_KILL=after kstart) 2>/dev/null; echo run_bbb222 >>"$S/run"
FAKE_RUN=run_bbb222 start >/dev/null
check 'started again from another Run: looked for in the first one' "$(state)" '1 ctx_new1 1 done running'

exit "$fail"
