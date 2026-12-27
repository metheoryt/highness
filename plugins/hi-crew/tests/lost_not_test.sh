#!/usr/bin/env bash
# crew.sh resume-lost (lib/lost.sh, highness#543): who is not lost and never resumed, and what makes a
# lost one wait for a later look with its one try kept.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_lost.sh"

# --- not lost
lose; FAKE_ERR='Terminal closed by operator request' run; idle 'a tab closed by hand'
lose; FAKE_STATE=stopped FAKE_STAGE=process_stopped run; idle 'a worker stopped on purpose'
lose; FAKE_STAGE=worktree_create run; idle 'a worker that never started'
lose; FAKE_STATE=ready FAKE_STAGE=input_accepted run; idle 'a live worker'
lose '{"worker_kind": "review"}'; run; idle 'a task worker'
msg() { jq -cn --arg i "$1" --arg t "$2" --arg th "$3" --arg d "$4" '{id: $i, run_id: "run_aaa111", type: $t, thread_id: (if $th == "" then null else $th end),
  created_at: "2026-01-01T10:00:00Z", body: "Which?", payload: (if $d == "" then null else ({dispatchId: $d} | tojson) end)}'; }
lose; FAKE_MSGS=$(msg w1 worker_done '' ctx_old) run; idle 'one that reported'
lose; bash "$HERE/../lib/register.sh" log append '{"kind":"report","entry":"AB-1","crew":"worker_done","dispatch":"ctx_old","message":"w1","did":"done"}' >/dev/null
run; idle 'one whose report only the log still has'
lose; Q=$(msg q1 question q1 ctx_old); FAKE_MSGS=$Q run; check 'one with an open question' "$(state)" '0|1'
FAKE_MSGS="$Q,$(msg r1 status q1 '')" run; check 'and once it is answered, it is resumed' "$(starts)" 1
lose; mkdir -p "$S/answers"; echo '{"id":"a1","ask":"q1","status":"kept","asked_by":"ctx_old","at":"2026-01-01T11:00:00Z","question":"Which?","body":"B"}' >"$S/answers/AB-1.jsonl"
FAKE_MSGS=$Q run; check 'an answer relay kept counts as one' "$(starts)" 1
lose '{"asks": "file"}'; mkdir -p "$S/inbox/AB-1"; echo '{"id":"q-1","kind":"question","ticket":"AB-1","title":"Which?","by_file":true,"asked_at":"2026-01-01T10:00:00Z","asked_text":"Which?"}' >"$S/inbox/AB-1/q-1.json"
FAKE_MSGS=$(msg q0 question q0 ctx_before) run; check 'a question kept as a file, asked by an earlier worker' "$(state)" '0|1'
mkdir -p "$S/answers"; echo '{"id":"a1","key":"AB-1","ask":"q-1","mail":true,"status":"kept","at":"2026-01-01T11:00:00Z","question":"Which?","body":"B"}' >"$S/answers/AB-1.jsonl"
run; check 'and once it is answered, it is resumed too' "$(starts)" 1
lose; mkdir -p "$T/state/held"; jq -cn --arg w "$WS" '{workspace: $w, session: "s", config_dir: "/x", since: "now", via: "job"}' >"$T/state/held/1.json"
run; idle 'one the budget paused'
G="$HERE/../../hi/lib/goal.sh"
lose; bash "$G" open later '{"done_criterion":"some day","appetite":"1w"}' >/dev/null; bash "$G" park later >/dev/null
bash "$C" record AB-1 '{"parent":"later"}'
run; idle 'a ticket under a parked goal'
lose; echo '{"state":"closed"}' >"$T/prstate"; run; idle 'a PR closed without a merge'

# --- not now: no try spent
lose; echo 'not json' >"$T/prstate"; run; idle 'a PR that cannot be read'; echo '{"state":"open"}' >"$T/prstate"; later 'a PR that cannot be read'
lose; FAKE_MSGS=down run; idle 'an inbox that cannot be read'; later 'an inbox that cannot be read'
lose; live 90 20; run; idle 'an account over its budget'; live 20 20; later 'an account over its budget'
U="$T/state/unknown/$(printf '%s' "$T/acct" | cksum | cut -d' ' -f1)"; mkdir -p "$T/state/unknown"
lose; rm "$T/acct/highness-usage.json"; echo /other >"$U"; HI_BUDGET_RESPONSE=fail run; idle 'no figure, another worker goes on'
touch -t 200001010000 "$U"; HI_BUDGET_RESPONSE=fail run; check '...and once nobody does, it is resumed' "$(starts)" 1
lose; rm "$T/acct/highness-usage.json" "$U"; HI_BUDGET_RESPONSE=fail run; idle 'no figure and no pass that marks the account (autostart off): the half hour begins'
check '...in a file of its own' "$(ls "$U")" "$U"
touch -t 200001010000 "$U"; HI_BUDGET_RESPONSE=fail run; check '...and then it is resumed' "$(starts)" 1
lose; FAKE_BOUND='' run; idle 'a Run no session holds'; later 'a Run no session holds'
lose; (sleep 60 & echo $! >"$T/pid"); mkdir -p "$W/lost.lock"; cp "$T/pid" "$W/lost.lock/pid"; run; idle 'another runner at work'
kill "$(cat "$T/pid")" 2>/dev/null

[ "$fail" = 0 ] && echo 'lost_not: all passed'
exit $fail
