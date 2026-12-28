# _assistant.sh — the shared start of the assistant*_test.sh files: lib/assistant.sh (highness#609): a question is worked through by a fresh agent before it reaches the person. The
# agent is a fake `claude`: it prints a run whose one call read values.md, and the answer in $T/says. gh keeps the
# state of an issue in $T/issue-<n>. Orca is that of _inbox.sh, and what it was given to send is in $T/sent.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
export HI_LOOK_ROOM=1 HI_ASK_TELL_LIMIT=30 PATH="$T/bin:$PATH" HOME="$T/home"; mkdir -p "$HOME"
unset ANTHROPIC_API_KEY HI_DESK_LIMIT HI_DESK_TIMEOUT
git -C "$T/root" remote add origin https://github.com/o/r.git
mv "$T/bin/orca" "$T/bin/orca-was"
cat >"$T/bin/orca" <<'SH'
#!/bin/sh
case "$1 $2" in "orchestration send"|"orchestration worker-start") printf '%s\n' "$*" >>"$FAKE/sent" ;; esac
exec "$FAKE/bin/orca-was" "$@"
SH
cat >"$T/bin/claude" <<'SH'
#!/bin/sh
cat >"$FAKE/given"; printf '%s\n' "$*" >"$FAKE/called"; echo x >>"$FAKE/calls"
[ ! -x "$FAKE/meanwhile" ] || "$FAKE/meanwhile"
[ ! -e "$FAKE/broken" ] || { echo '{"type":"result","is_error":true,"result":"no"}'; exit 1; }
jq -nc '{type: "assistant", message: {content: [{type: "tool_use", id: "t1", name: "Read", input: {file_path: "/r/values.md"}}]}}'
jq -nc '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "t1", content: "  3\tThe owner said: one store for everything we keep"}]}}'
jq -c '{type: "result", is_error: false, result: ("Here: " + tojson), modelUsage: {"claude-opus-5-6": {}}, total_cost_usd: 0.1}' "$FAKE/says"
SH
cat >"$T/bin/gh" <<'SH'
#!/bin/sh
case "$*" in
  *'issues?state=open'*) echo '[{"number":8,"title":"Rebuild the parser"}]' ;;
  *--jq*) n=$(echo "$*" | sed 's#.*/issues/\([0-9]*\).*#\1#'); cat "$FAKE/issue-$n" 2>/dev/null || exit 1 ;;
  *) exit 1 ;;
esac
SH
chmod +x "$T"/bin/*
LIST='[]'
desk() { jq -nc --argjson l "$LIST" '{crew: {inbox: true, assistant: true, pr_state: "echo {}"}, authority: $l}' >"$HIGHNESS_CONFIG"; }
new() { fresh; desk; bash "$C" record K-1 '{"asks":"file","url":"https://github.com/o/r/issues/1"}'; mkdir -p "$T/state/crew/handles"; echo term_c >"$T/state/crew/handles/run_a"; rm -f "$T/sent" "$T/calls" "$T/broken" "$T/meanwhile" "$T"/issue-*; }
says() { jq -c "$1" <<<"$BASE" >"$T/says"; }
ask() { bash "$C" ask K-1 "${1:-$T/q.json}" 2>&1; }
file() { ls "$T/state/crew/inbox/K-1"/q-*.json; }
of() { jq -r "$1" "$(file)"; }
sent() { cat "$T/sent" 2>/dev/null; }
logged() { bash "$HERE/../lib/register.sh" log read --kind report | jq -r 'select(.crew == "desk") | '"$1"; }
BASE='{"outcome":"settled","why":"It was decided before.","kind":null,"answers":[{"point":1,"pick":"B"}],"found":"One store is there already.","fell":[{"point":1,"option":"A","why":"It adds a second store."}],"against":"A is a second store.","left":"","doubt":"","ground":["one store for everything we keep"]}'

R='.outcome = "routed" | .to = "K-2" | .case = "Take in the store of the parser." | .meanwhile = "Go on with the tests."'
