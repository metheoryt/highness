#!/usr/bin/env bash
# crew.sh writes a ticket's reports on its own (highness#289): relay, close, and the watch (the PR
# first seen, pushed, CI failed, merged or closed; the worker's worker_done), so the ticket's dues
# in hi's register are paid by the facts hi-crew sees, with no step of the worker's.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
R="$HERE/../../hi/lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# The reports about <KEY>, one compact line each: crew, did, result, confirmed_by.
reports() { bash "$R" log read --entry "$1" --kind report | jq -r '[.crew, .did, (.result // "-"), (.confirmed_by // "-")] | join("|")'; }

# A fake orca: the inbox from $FAKE_INBOX, a reply taken, sends recorded.
mkdir -p "$T/bin" "$T/root"; git -C "$T/root" init -q
ROOT=$(cd "$T/root" && git rev-parse --show-toplevel)
cat >"$T/bin/orca" <<'EOF'
#!/bin/sh
case "$2" in
  inbox) cat "$FAKE_INBOX"; exit 0 ;;
  worker-show) echo '{"ok":true,"result":{"state":"running","stage":"running"}}'; exit 0 ;;
  worker-list) echo '{"ok":true,"result":{"workers":[]}}'; exit 0 ;;
  reply) echo '{"ok":true,"result":{}}'; exit 0 ;;
esac
[ "$1 $2" = "worktree ps" ] && { echo '{"ok":true,"result":{"worktrees":[]}}'; exit 0; }
printf '%s\n' "$*" >>"$SENT"; echo '{"ok":true}'
EOF
chmod +x "$T/bin/orca"
export ORCA_CLI_COMMAND="$T/bin/orca" SENT="$T/sent" FAKE_INBOX="$T/inbox.json"
inbox() { { echo '{"ok":true,"result":{"messages":['; printf '%s\n' "$@" | paste -sd, -; echo ']}}'; } >"$FAKE_INBOX"; }
inbox
mkdir -p "$ROOT/.claude"
printf '{"crew":{"pr_state":"cat {{ROOT}}/state-$(basename {{PR}}).json"}}' >"$ROOT/.claude/highness.local.json"
ORCA_TERMINAL_HANDLE=term_coord bash "$C" run run_1

# --- relay: the answered ask is a report, with no confirmed result (the coordinator wrote it)
bash "$C" record K-1 '{"run":"run_1","dispatch":"ctx_k1"}'
inbox '{"id":"msg_q","run_id":"run_1","type":"question","thread_id":"msg_q","created_at":"2026-01-01T10:00:00Z","body":"Which way?\nmore","payload":"{\"dispatchId\":\"ctx_k1\"}"}'
echo '{"body":"left"}' >"$T/reply"
bash "$C" relay K-1 "$T/reply" >/dev/null || no 'relay sends'
check 'relay: one report naming the ask, no confirmed result' "$(reports K-1)" \
  "relay|the person's answer was relayed to the worker: Which way?|-|-"
check 'relay: the report carries the ask and the Dispatch' \
  "$(bash "$R" log read --entry K-1 --kind report | jq -r '.ask + " " + .dispatch')" 'msg_q ctx_k1'
check 'relay: the ticket reported now' \
  "$(bash "$R" state K-1 | jq -r --arg r "$(bash "$R" log read --entry K-1 --kind report | jq -r .at)" '.reported_at == $r')" true
bash "$C" relay K-1 --id msg_q "$T/reply" >/dev/null
check 'relay: a repeat writes no second report' "$(reports K-1 | wc -l | tr -d ' ')" 1

# --- the watch: the PR first seen, a push, CI failed, merged; nothing when nothing changed
inbox
bash "$C" record K-2 "{\"pr\":\"https://forge/pr/2\",\"run\":\"run_1\",\"root\":\"$ROOT\"}"
echo '{"state":"open","ci":"pending","head":"aaaaaaaaaa"}' >"$ROOT/state-2.json"
bash "$C" watch
check 'watch: the first look is a report, confirmed by the forge' "$(reports K-2)" \
  'watch|the PR was first seen|PR open: https://forge/pr/2|forge'
bash "$C" watch
check 'watch: no change, no report' "$(reports K-2 | wc -l | tr -d ' ')" 1
echo '{"state":"open","ci":"pending","head":"bbbbbbbbbb"}' >"$ROOT/state-2.json"; bash "$C" watch
check 'watch: a push is a report' "$(reports K-2 | tail -1)" 'watch|pushed bbbbbbbb|head bbbbbbbb|forge'
echo '{"state":"open","ci":"failure","head":"bbbbbbbbbb"}' >"$ROOT/state-2.json"; bash "$C" watch
check 'watch: CI failed is a report' "$(reports K-2 | tail -1)" 'watch|CI ran on bbbbbbbb|CI failed|forge'
echo '{"state":"open","ci":"failure","head":"cccccccccc"}' >"$ROOT/state-2.json"; bash "$C" watch
check 'watch: CI failed on a new head is one report, not a push too' "$(reports K-2 | tail -1) $(reports K-2 | wc -l | tr -d ' ')" \
  'watch|CI ran on cccccccc|CI failed|forge 4'
echo '{"state":"merged","ci":"success","head":"cccccccccc"}' >"$ROOT/state-2.json"; bash "$C" watch
check 'watch: merged is a report' "$(reports K-2 | tail -1)" 'watch|the PR was merged|PR merged: https://forge/pr/2|forge'
who() { bash "$R" log read --entry "$1" --kind report | jq -r 'select((.result // "") | startswith("PR merged")) | .merges // "-"' | tail -1; }
check 'watch: who merges is not said of a worker that writes nothing down' "$(who K-2)" -
# Who merges is read when the merge is seen, not when the worker started (highness#583).
cp "$HIGHNESS_CONFIG" "$T/user.was" 2>/dev/null || echo '{}' >"$T/user.was"
for n in 21 22 23; do
  bash "$C" record "K-$n" "{\"pr\":\"https://forge/pr/$n\",\"run\":\"run_1\",\"root\":\"$ROOT\",\"workspace\":\"$ROOT\",\"asks\":\"file\"}"
  echo '{"state":"open","ci":"success","head":"aaaaaaaaaa"}' >"$ROOT/state-$n.json"
done
jq '.crew.merge = "on_green"' "$T/user.was" >"$HIGHNESS_CONFIG"; bash "$C" watch
echo '{"state":"merged","ci":"success","head":"aaaaaaaaaa"}' >"$ROOT/state-21.json"; bash "$C" watch
check 'watch: the agent merges, the report says so' "$(who K-21)" agent
cp "$T/user.was" "$HIGHNESS_CONFIG"
echo '{"state":"merged","ci":"success","head":"aaaaaaaaaa"}' >"$ROOT/state-22.json"; bash "$C" watch
check 'watch: moved to the person meanwhile: a person' "$(who K-22)" person
jq '.authority = [{"id": "x", "can": "x", "degree": "maybe"}]' "$T/user.was" >"$HIGHNESS_CONFIG"
echo '{"state":"merged","ci":"success","head":"aaaaaaaaaa"}' >"$ROOT/state-23.json"; bash "$C" watch
check 'watch: a list that does not read: nobody is named' "$(who K-23)" -
cp "$T/user.was" "$HIGHNESS_CONFIG"
for n in 21 22 23; do bash "$C" close "K-$n" >/dev/null 2>&1; rm -f "$ROOT/state-$n.json"; done
mv "$ROOT/state-2.json" "$ROOT/gone-2.json"; bash "$C" watch
check 'watch: a PR state it cannot read writes nothing' "$(reports K-2 | wc -l | tr -d ' ')" 5

# --- close: its own report, with the PR merged as a result when the watch last read it so
bash "$C" close K-2 2>/dev/null
check 'close: a last report, the merge confirmed by the forge' "$(reports K-2 | tail -1)" \
  'close|closed|PR merged: https://forge/pr/2|forge'
bash "$C" record K-3 '{"run":"run_1"}'
bash "$C" close K-3 2>/dev/null
check 'close: with no PR read, a report with no result' "$(reports K-3)" 'close|closed|-|-'
check 'close: the ticket left the register all the same' "$(bash "$R" get K-3 >/dev/null 2>&1; echo $?)" 1

# --- worker_done: a report at the message's own time, the PR its result once the forge reads it
echo '{"state":"open","ci":"pending","head":"dddddddddd"}' >"$ROOT/state-4.json"
bash "$C" record K-4 "{\"pr\":\"https://forge/pr/4\",\"run\":\"run_1\",\"root\":\"$ROOT\",\"dispatch\":\"ctx_k4\"}"
# Created before its worker_done, so the dues below read the report, not the entry's start.
bash "$C" record K-5 "{\"run\":\"run_1\",\"root\":\"$ROOT\",\"dispatch\":\"ctx_k5\",\"created_at\":\"2026-01-01T00:00:00Z\"}"
inbox '{"id":"msg_d4","run_id":"run_1","type":"worker_done","thread_id":null,"created_at":"2026-01-02T09:30:00Z","subject":"PR ready","body":"x","payload":"{\"dispatchId\":\"ctx_k4\",\"outcome\":\"succeeded\"}"}' \
      '{"id":"msg_dx","run_id":"run_1","type":"worker_done","thread_id":null,"created_at":"2026-01-02T09:40:00Z","subject":"Not K-4","body":"x","payload":"{\"dispatchId\":\"ctx_other\",\"outcome\":\"succeeded\"}"}' \
      '{"id":"msg_d5","run_id":"run_1","type":"worker_done","thread_id":null,"created_at":"2026-01-02T10:00:00Z","subject":"Could not finish","body":"x","payload":"{\"dispatchId\":\"ctx_k5\",\"outcome\":\"failed\"}"}'
bash "$C" watch
check 'worker_done: a report with the PR as its result, confirmed by the forge' \
  "$(bash "$R" log read --entry K-4 --kind report | jq -r 'select(.crew == "worker_done") | [.did, .result, .confirmed_by, .pr_state, .outcome, .message, .at] | join("|")')" \
  'PR ready|https://forge/pr/4|forge|open|succeeded|msg_d4|2026-01-02T09:30:00Z'
check 'worker_done: only its own Dispatch'"'"'s' "$(bash "$R" log read --kind report | jq -r 'select(.message == "msg_dx")')" ''
check 'worker_done: with no PR, a report with no result' \
  "$(bash "$R" log read --entry K-5 --kind report | jq -r '[.did, (.result // "-"), (.confirmed_by // "-"), .outcome] | join("|")')" \
  'Could not finish|-|-|failed'
bash "$C" watch
check 'worker_done: reported once, across passes' \
  "$(bash "$R" log read --kind report | jq -r 'select(.crew == "worker_done") | .message' | sort | tr '\n' ' ')" 'msg_d4 msg_d5 '

# --- the dues: the worker_done paid them, at its own time
check 'dues: reported_at is the worker_done'"'"'s time, nothing missed' \
  "$(HIGHNESS_NOW=2026-01-02T12:00:00Z bash "$R" state K-5 | jq -r '"\(.reported_at) \(.owed_at) \(.missed)"')" \
  '2026-01-02T10:00:00Z 2026-01-03T10:00:00Z 0'

# --- an ask: in the log when the watch first sees it, whole, unanswered, once; the answer is another line
bash "$C" record K-6 "{\"run\":\"run_1\",\"root\":\"$ROOT\",\"dispatch\":\"ctx_k6\",\"resumed\":[\"ctx_k6old\"]}"
q() { printf '{"id":"%s","run_id":"run_1","type":"%s","thread_id":"%s","created_at":"%s","body":"%s","payload":"{\\"dispatchId\\":\\"%s\\"}"}' "$1" "$2" "$1" "$3" "$4" "$5"; }
inbox "$(q msg_q6 question 2026-01-03T10:00:00Z 'Which store?\nA: file\nB: db' ctx_k6)" \
      "$(q msg_g6 decision_gate 2026-01-03T09:00:00Z 'Ship it?' ctx_k6old)" \
      "$(q msg_e6 escalation 2026-01-03T09:10:00Z 'stopped' ctx_k6)" "$(q msg_x6 question 2026-01-03T09:20:00Z 'not mine' ctx_none)"
bash "$C" watch
asked() { bash "$R" log read --kind report | jq -r 'select(.crew == "ask") | [.entry, .message, .at, .did, (.question | split("\n") | length)] | join("|")'; }
check 'ask: written to the log when it is asked, unanswered' "$(asked)" "K-6|msg_g6|2026-01-03T09:00:00Z|the worker asked: Ship it?|1
K-6|msg_q6|2026-01-03T10:00:00Z|the worker asked: Which store?|3"
bash "$C" watch
check 'ask: written once, across looks' "$(asked | wc -l | tr -d ' ')" 2
bash "$C" relay K-6 --id msg_q6 "$T/reply" >/dev/null; bash "$C" watch
check 'ask: its answer does not write it again' "$(asked | wc -l | tr -d ' ')" 2
inbox; bash "$C" watch
check 'ask: still there once Orca no longer has it' "$(asked | wc -l | tr -d ' ')" 2
check 'ask: no fourth kind of record' "$(jq -r .kind "$T/state/log.jsonl" | sort -u | tr '\n' ' ')" 'decision report '

[ "$fail" -eq 0 ] && echo 'ticket_reports_test: all ok'
exit "$fail"
