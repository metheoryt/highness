# _inbox.sh — the shared start of the inbox*_test.sh files: lib/inbox.sh (highness#641), what waits for the person as files. A question, a step, a report and a
# finding are listed and counted for their place of work, and leave by what closes their
# kind; a thin item is refused; with crew.inbox off nothing of it is there. A fake Orca, one Run.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" ORCA_TERMINAL_HANDLE=term_a
export HI_GUARD="$T/none" HI_WT_SH="$T/no-wt.sh" HI_CLAUDE_DIRS="$T/none" HI_WATCH_FOREGROUND=1 HI_WORKER_TTL=0 FAKE="$T"
unset ORCA_AGENT_SESSION_ID HI_NO_BIND CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }

mkdir -p "$T/bin" "$T/root" "$T/other" "$T/ws"
for d in root other ws; do git -C "$T/$d" init -q; done
commit() { git -C "$T/ws" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$1"; }
commit one
# Orca: `messages` holds its mail. ask: refused while $T/refuse is there; its answer lost while $T/mute is.
cat >"$T/bin/orca" <<'SH'
#!/bin/sh
add() { jq -c "$@" "$FAKE/messages" >"$FAKE/m.$$" && mv "$FAKE/m.$$" "$FAKE/messages"; }
case "$1 $2" in
  "orchestration ask") [ ! -e "$FAKE/refuse" ] || { echo '{"ok":false,"error":{"code":"x","message":"no coordinator"}}'; exit 1; }
    n=$(jq length "$FAKE/messages")
    add --arg id "msg_$n" --arg b "$4" '. + [{id: $id, run_id: "run_a", type: "question", thread_id: $id, created_at: "2026-01-01T00:00:00Z", subject: "Question", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"}]'
    [ ! -e "$FAKE/mute" ] || exit 1
    echo '{"ok":true,"result":{}}' ;;
  "orchestration inbox") jq -c '{ok: true, result: {messages: .}}' "$FAKE/messages" ;;
  "orchestration worker-show") echo '{"ok":true,"result":{"state":"running","stage":"running"}}' ;;
  "orchestration run-current") echo '{"ok":true,"result":{"runId":"run_a"}}' ;;
  "orchestration reply"|"orchestration send") echo '{"ok":true,"result":{}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
SH
printf '#!/bin/sh\nprintf "%%s | %%s\\n" "$1" "$2" >>"$FAKE/notified"\n' >"$T/bin/notify"
chmod +x "$T/bin/orca" "$T/bin/notify"
export ORCA_CLI_COMMAND="$T/bin/orca" HI_NOTIFY="$T/bin/notify"

on() { echo '{"crew":{"inbox":true,"pr_state":"echo {}"}}' >"$HIGHNESS_CONFIG"; }
fresh() {
  rm -rf "$T/state" "$T/refuse" "$T/mute"; echo '[]' >"$T/messages"; : >"$T/notified"; on
  mkdir -p "$T/state/crew"; echo run_a >"$T/state/crew/run"
  ticket K-1 "$T/root" ctx_a
}
ticket() { bash "$C" record "$1" "$(jq -nc --arg w "$T/ws" --arg r "$2" --arg d "$3" '{title: "One", workspace: $w, root: $r, run: "run_a", dispatch: $d}')"; }
box() { bash "$C" inbox "$@" 2>&1; }
count() { box --count --root "${1:-$T/root}"; }
id_of() { box --root "$T/root" | awk -v k="$1" '$4 == k { print $1; exit }'; }
notes() { grep -c . "$T/notified"; }
asked() { jq '[.[] | select(.type == "question")] | length' "$T/messages"; }
sweep() { bash "$C" inbox sweep; }
Q='{"title":"Which store","opens":"The parser keeps what it reads somewhere; your answer picks the place.","text":"The parser needs a store.","takes":"minute","undoable":true,"depends_on":["o/r#7"],
  "points":[{"question":"A or B?","options":[{"name":"A","loses":"speed","leans_on":"values.md, Small"},{"name":"B","loses":"a table","leans_on":"no rule: speed vs one part"}],
  "recommended":"A","doubt":"I did not measure it.","shows":"A slow page."}]}'
echo "$Q" >"$T/q.json"
IT='{"title":"Drop the old table","opens":"A table nothing reads takes up room; your yes deletes it.","text":"Nothing reads it now.","undoable":false,"depends_on":[]}'
echo "$IT" >"$T/it.json"; echo 'echo ran' >"$T/step.sh"
echo '{"body":"Take A","points":[{"question":"A or B?","took":"option","picked":"A","reply":"A"}]}' >"$T/reply"
