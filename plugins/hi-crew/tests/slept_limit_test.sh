#!/usr/bin/env bash
# crew.sh watch: a worker whose turn ended on the plan's own limit is told to continue once that limit has
# reset, once per error (highness#604). The errors are shaped like those Claude Code 2.1.353 wrote.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_slept.sh"
export FAKE_HOLDER=term_coord

NOW=$(date +%s) PAST=1000000000 LATER=4000000000
limit() { # <uuid> <resetsAt, or null> [<sidechain>] [<timestamp>] [<model>]
  jq -cn --arg u "$1" --argjson r "$2" --argjson s "${3:-false}" --arg ts "${4:-2026-12-14T13:14:12.289Z}" --arg m "${5:-<synthetic>}" '{type: "assistant",
    isSidechain: $s, uuid: $u, timestamp: $ts, error: "rate_limit", apiError: "usage_limit_reached", isApiErrorMessage: true, apiErrorStatus: 429,
    quotaLimits: {status: "rejected", resetsAt: $r, rateLimitType: "five_hour"},
    message: {model: $m, role: "assistant", content: [{type: "text", text: "You'"'"'ve hit your 5-hour limit · resets 10:30pm"}]}}' >>"$TR"
}

start; limit l1 $LATER; after; watch; quiet 'the limit has not reset: it waits'
start; limit l1 $PAST; after; watch; watch
check 'the limit has reset: told once, the coordinator too' "$(told)|$(events)" \
  "$(printf "1|S-1\tstopped by the plan's limit, which has reset: the watch told it to continue\tcoordinator")"
case "$(grep -- '--to dispatch' "$SENT")" in *'--delivery immediate'*'has reset'*) ok 'and why it stopped' ;; *) no "the send: $(cat "$SENT")" ;; esac
limit l2 $LATER; watch; check 'stopped again by the next one: it waits for that reset' "$(told)" 1
limit l3 $PAST; watch; check '...and is told once more' "$(told)" 2

# An error that names no reset: a 5-hour window is over 5 hours after it at the latest.
start; limit l1 null; watch; check 'no reset named, an old error: told' "$(told)" 1
start; limit l1 null false "$(jq -nr --argjson n "$NOW" '$n | todate')"; watch; quiet 'no reset named, a fresh error: it waits'

start; limit l1 $PAST; FAKE_HOLDER='' watch; quiet 'Orca does not say who holds the Run: the next look asks again'
H="$HIGHNESS_STATE/crew/handles/run_s1"; mv "$H" "$T/handle"; FAKE_HOLDER='' watch
check 'a coordinator with no terminal (a chat): it hears that nobody was told' "$(told)|$(events | grep -c '(no coordinator terminal)')" '0|1'
mv "$T/handle" "$H"
start; limit l1 $PAST; FAKE_HOLDER=term_old FAKE_GONE=term_old watch; quiet 'the Run on a terminal a restart closed: not yet'
FAKE_HOLDER=term_new watch; check '...and once another holds it, told from that one' "$(told)|$(grep -c -- '--from term_new' "$SENT")" '1|1'

# --- never anyone else
start; limit l1 $PAST; echo '{"type":"user","isSidechain":false,"uuid":"u1","message":{"role":"user","content":"go on"}}' >>"$TR"; watch; quiet 'one that went on by itself'
start; limit l1 $PAST true; watch; quiet "a subagent's limit"
start; limit l1 $PAST false '' claude-opus-5-5; watch; quiet 'an entry that is not Claude Code'"'"'s own'
start; limit l1 $PAST; FAKE_INBOX=$Q watch; quiet 'an open ask'
start; limit l1 $PAST; mkdir -p "$HIGHNESS_STATE/held"
jq -cn --arg w "$WS" '{workspace: $w, session: "sid1", config_dir: "/x", since: "now", via: "job"}' >"$HIGHNESS_STATE/held/1.json"
watch; quiet 'one the budget pause holds: it goes on with that'; rm -f "$HIGHNESS_STATE/held/1.json"

# --- a restart while it stood at the limit
start; limit l1 $LATER
jq -cn '{type: "user", isSidechain: false, uuid: "n1", origin: {kind: "task-notification"}, message: {role: "user",
  content: "<task-notification>\n<task-id>b1</task-id>\n<status>stopped</status>\n<summary>Background shell command didn'"'"'t finish before the previous session ended</summary>\n</task-notification>"}}' >>"$TR"
watch; quiet 'its tasks died in a restart meanwhile: it still waits for the reset'
sed "s/$LATER/$PAST/" "$TR" >"$TR.n" && mv "$TR.n" "$TR"
FAKE_HOLDER=term_old FAKE_GONE=term_old watch; quiet '...then for a session to hold the Run the restart left on a dead terminal'
FAKE_HOLDER=term_new watch; check '...and is told from that one' "$(told)|$(grep -c -- '--from term_new' "$SENT")" '1|1'

[ "$fail" = 0 ] && echo 'slept at the limit: all passed'
exit $fail
