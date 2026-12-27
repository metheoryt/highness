# _message.sh: the shared start of the message*_test.sh files. The record of messages (_inbox.sh; lib/message.sh, highness#690): what the person says to a ticket and what it says to
# them, addressed to a role, on disk before anyone is signalled, delivered once to whoever works on the ticket, read whole.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
# Orca: a Dispatch's state is in $T/d/<id> (running; done; dead), what is sent to one in $T/messages, as Orca keeps it.
# $T/cut: it takes the message and its answer is lost (with "down" in it, its inbox too from then on; with "silent", a round began without it); $T/refuse: it does not take it; $T/down: its inbox is not read;
# $T/replycut: it takes a reply to a question and does not say so (with "down", its inbox too from then on). $T/round: the workspace's newest Dispatch is ctx_f. $T/unseen: the follow-up's turn is not seen to start; $T/silent.<id>: it does not answer about that Dispatch; $T/calls: all it was asked; $T/dialog: a question on the pane only the person may answer.
cat >"$T/bin/orca" <<'SH'
#!/bin/sh
echo "$*" >>"$FAKE/calls"
case "$1 $2" in
  "orchestration inbox") [ ! -e "$FAKE/down" ] || exit 1; jq -c '{ok: true, result: {messages: .}}' "$FAKE/messages" ;;
  "orchestration worker-show") [ ! -e "$FAKE/silent.$4" ] || exit 1
    case "$(cat "$FAKE/d/$4" 2>/dev/null)" in
      running) echo '{"ok":true,"result":{"state":"running","stage":"input_accepted","terminal":"term_w"}}' ;;
      done) echo '{"ok":true,"result":{"state":"succeeded","stage":"settled","terminal":"term_w"}}' ;;
      dead) echo '{"ok":true,"result":{"state":"failed","stage":"process_exited"}}' ;;
      unseen) echo '{"ok":true,"result":{"state":"running","stage":"starting"}}' ;;
      *) echo '{"ok":false,"error":{"code":"dispatch_not_found"}}' ;;
    esac ;;
  "terminal read") if [ -e "$FAKE/dialog" ]; then echo '{"ok":true,"result":{"terminal":{"source":"screen","tail":["This session belongs to another account","Enter to confirm · Esc to exit"]}}}'; else echo '{"ok":true,"result":{"terminal":{"source":"screen","tail":["> "]}}}'; fi ;;
  "orchestration worker-list") if [ -e "$FAKE/round" ]; then jq -nc --arg w "$FAKE/ws" '{ok: true, result: {workers: [{dispatchId: "ctx_f", worktreeId: $w, workspace: $w, liveness: "live", state: "running"}]}}'; else echo '{"ok":true,"result":{"workers":[]}}'; fi ;;
  "orchestration reply")
    if [ -e "$FAKE/replied" ] && [ -e "$FAKE/replycut" ]; then echo '{"ok":false,"error":{"code":"answer_conflict","message":"answered"}}'; exit 1; fi
    while [ $# -gt 0 ]; do case "$1" in --body-file) cat "$2" >"$FAKE/replied" ;; esac; shift; done
    [ "$(cat "$FAKE/replycut" 2>/dev/null)" != down ] || : >"$FAKE/down"
    [ -e "$FAKE/replycut" ] || { echo '{"ok":true,"result":{}}'; exit 0; }
    jq -c --rawfile b "$FAKE/replied" '. + [{id: "r1", run_id: "run_a", type: "status", thread_id: "msg_q", to_handle: "dispatch:ctx_a", created_at: (now | todate), body: $b}]' "$FAKE/messages" >"$FAKE/m" && mv "$FAKE/m" "$FAKE/messages"; exit 1 ;;
  "orchestration run-current") echo '{"ok":true,"result":{"runId":"run_a"}}' ;;
  "orchestration send")
    [ ! -e "$FAKE/refuse" ] || { echo '{"ok":false,"error":{"code":"x","message":"no"}}'; exit 1; }
    while [ $# -gt 0 ]; do case "$1" in --to) to=$2 ;; --body-file) body=$2 ;; esac; shift; done
    case "$to" in dispatch:*) ;; *) echo '{"ok":true,"result":{}}'; exit 0 ;; esac
    # What stands in the record at this moment.
    cat "$HIGHNESS_STATE"/crew/answers/*.jsonl 2>/dev/null | jq -c 'select(.tried != null and .status == "kept") | .id' >>"$FAKE/before"
    new=''; [ "$(cat "$FAKE/d/${to#dispatch:}")" != done ] || new=ctx_f
    cp "$FAKE/messages" "$FAKE/m0"
    jq -c --arg t "$to" --rawfile b "$body" '. + [{id: "m\(length)", run_id: "run_a", type: "status", to_handle: $t, created_at: (now | todate), body: $b}]' "$FAKE/messages" >"$FAKE/m" && mv "$FAKE/m" "$FAKE/messages"
    if [ "$(cat "$FAKE/cut" 2>/dev/null)" = silent ]; then mv "$FAKE/m0" "$FAKE/messages"; : >"$FAKE/round"; echo running >"$FAKE/d/ctx_f"; exit 1; fi
    if [ -e "$FAKE/cut" ]; then [ "$(cat "$FAKE/cut")" != down ] || : >"$FAKE/down"; [ -z "$new" ] || { : >"$FAKE/round"; echo "$(cat "$FAKE/cut")" | grep . >"$FAKE/d/ctx_f" || echo running >"$FAKE/d/ctx_f"; }; exit 1; fi
    if [ -z "$new" ]; then echo '{"ok":true,"result":{}}'
    elif [ -e "$FAKE/unseen" ]; then echo unseen >"$FAKE/d/ctx_f"; echo '{"ok":true,"result":{"dispatchId":"ctx_f","taskId":"task_f","state":"outcome_unknown"}}'
    else echo running >"$FAKE/d/ctx_f"; echo '{"ok":true,"result":{"dispatchId":"ctx_f","taskId":"task_f","state":"ready"}}'; fi ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
SH
S="$T/state/crew"; A="$S/answers/K-1.jsonl"
new() { fresh; rm -rf "$T/d" "$T/cut" "$T/refuse" "$T/down" "$T/unseen" "$T/dialog" "$T/round" "$T/replied" "$T/replycut" "$T"/silent.*; mkdir -p "$T/d" "$S/handles"; echo running >"$T/d/ctx_a"; : >"$T/before"
  echo term_coord >"$S/handles/run_a"; bash "$C" record K-1 '{"asks":"file"}'; }
ask() { bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; id=$(id_of question); }
report() { id=$(box report K-1 "$T/r.json" | awk '{ print $2 }'); }
say() { (unset ORCA_TERMINAL_HANDLE; bash "$C" inbox answer "$@" 2>&1); }
look() { bash "$C" watch >/dev/null 2>&1; }
next() { echo dead >"$T/d/ctx_a"; echo running >"$T/d/ctx_b"; bash "$C" record K-1 '{"dispatch":"ctx_b"}' >/dev/null 2>&1; }
to() { jq -r --arg w "$1" '[.[] | select(.body | contains($w)) | .to_handle] | join(" ")' "$T/messages"; }   # who got a message with these words
row() { jq -rs --arg n "$1" "[.[] | select(.body | contains(\$n))] | last | $2" "$A"; }
stuck() { cat "$S"/inbox/K-1/s-*.json 2>/dev/null | jq -r 'select(.closed == null) | .title'; }
jq -c '. + {left: "Run the live check."}' "$T/it.json" >"$T/r.json"
echo '{"body":"Checked, all good","reply":"Checked, all good"}' >"$T/word"; echo '{"body":"And mind the index"}' >"$T/more"

