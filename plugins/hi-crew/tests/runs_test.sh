#!/usr/bin/env bash
# Who coordinates a Run (lib/runs.sh): crew.sh runs, run --take, the refusal instead of a silent
# re-bind, and the Run autostart gives a ticket to — against a fake Orca that keeps Orca 1.4.311's
# rules, as measured: run-show --full names the bound terminal; run-use unbinds the caller from
# every other Run; run-create leaves the caller's earlier Run bound to it too; closing a terminal
# sets its Runs' handle to null, while terminal show still answers ok with connected false; from
# inside a terminal, run-current --from another one is fenced.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" ORCA_TERMINAL_HANDLE=term_me
unset ORCA_AGENT_SESSION_ID HI_NO_BIND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }
S="$T/state/crew"; B="$T/bound"; L="$T/live"
mkdir -p "$T/bin" "$T/root/.claude" "$T/acct" "$T/ws" "$T/clone" "$T/tree"
echo '{}' >"$HIGHNESS_CONFIG"

# The fake's world: $T/bound/<run> holds the bound handle (empty: null; no file: no such Run),
# $T/live/<handle> its tab title (no file: a closed terminal), $T/mute makes Orca fail.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
b=$FAKE_T/bound; l=$FAKE_T/live; sub="$1 $2"; all="$*"
fail() { printf '{"ok":false,"error":{"code":"%s","message":"%s"}}\n' "$1" "${2:-$1}"; exit 1; }
printf '%s\n' "$all" >>"$FAKE_T/calls"
[ ! -e "$FAKE_T/mute" ] || { echo 'cannot reach Orca' >&2; exit 1; }
id='' from='' term='' run=''
shift 2
while [ $# -gt 0 ]; do
  case "$1" in --id) id=$2 ;; --from) from=$2 ;; --terminal) term=$2 ;; --run) run=$2 ;; esac; shift
done
me=${ORCA_TERMINAL_HANDLE:-${ORCA_AGENT_SESSION_ID:-}}
bound() { [ -n "$1" ] && [ "$(cat "$b/$2" 2>/dev/null)" = "$1" ]; }
case "$sub" in
  "orchestration run-show") [ -f "$b/$id" ] || fail run_not_found
    h=$(cat "$b/$id"); [ -z "$h" ] && h=null || h="\"$h\""
    printf '{"ok":true,"result":{"run":{"id":"%s","coordinator_handle":%s}}}\n' "$id" "$h" ;;
  "orchestration run-current")
    [ -z "$from" ] || [ -z "$me" ] || [ "$from" = "$me" ] || fail consumer_fenced "attested as $me, cannot act as $from"
    w=${from:-$me}; r=''; for f in "$b"/*; do [ -f "$f" ] && bound "$w" "${f##*/}" && r=${f##*/}; done
    [ -n "$r" ] && echo "{\"ok\":true,\"result\":{\"runId\":\"$r\"}}" || echo '{"ok":true,"result":{"runId":null}}' ;;
  "orchestration run-use") [ -f "$b/$id" ] || fail run_not_found "Run $id was not found."
    [ ! -e "$FAKE_T/nobind" ] || fail run_locked 'cannot bind'
    for f in "$b"/*; do bound "$me" "${f##*/}" && : >"$f"; done
    printf '%s' "$me" >"$b/$id"; echo '{"ok":true,"result":{}}' ;;
  "orchestration reply"|"orchestration send"|"orchestration worker-start")
    r=${run:-run_a}; w=${from:-$me}
    case "$all" in *"--to run:"*) echo '{"ok":true,"result":{}}'; exit 0 ;; esac
    bound "$w" "$r" || fail consumer_fenced "This caller is not bound to Run $r"
    printf '%s\n' "$all" >>"$FAKE_T/acted"
    n=$(wc -l <"$FAKE_T/acted" | tr -d ' '); mkdir -p "$FAKE_T/ws/w$n"
    printf '{"ok":true,"result":{"dispatchId":"ctx_n%s","taskId":"task_n%s","runId":"%s","state":"ready","workspace":"r::%s/ws/w%s"}}\n' "$n" "$n" "$r" "$FAKE_T" "$n" ;;
  "orchestration worker-show") echo '{"ok":true,"result":{"state":"running","stage":"running"}}' ;;
  "orchestration inbox") cat "$FAKE_T/inbox.json" ;;
  "terminal show") [ -f "$l/$term" ] && { printf '{"ok":true,"result":{"terminal":{"handle":"%s","title":"%s","connected":true}}}\n' "$term" "$(cat "$l/$term")"; exit 0; }
    case "$term" in *_stale) fail terminal_handle_stale ;; esac
    printf '{"ok":true,"result":{"terminal":{"handle":"%s","title":"old","connected":false}}}\n' "$term" ;;
  "repo list") printf '{"ok":true,"result":{"repos":[{"id":"11111111-aaaa","path":"%s/clone","displayName":"widgets","gitRemoteIdentity":{"canonicalKey":"github.com/Acme/widgets"}},{"id":"22222222-bbbb","path":"%s/gone","displayName":"other","gitRemoteIdentity":{"canonicalKey":"github.com/acme/other"}}]}}\n' "$FAKE_T" "$FAKE_T" ;;
  "repo show") printf '{"ok":true,"result":{"repo":{"path":"%s/clone"}}}\n' "$FAKE_T" ;;
  "account list") echo '{"ok":true,"result":{"activeAccountId":null,"accounts":[]}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$T/bin/fakeorca"
export ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_T="$T"
echo '{"ok":true,"result":{"messages":[{"id":"q1","run_id":"run_a","type":"question","thread_id":"q1","created_at":"2026-01-01T01:00:00Z","body":"Blue or green?","payload":"{\"dispatchId\":\"ctx_1\"}"}]}}' >"$T/inbox.json"

world() { # <run=handle or run=>…: the Runs and who each is bound to; term_me and term_b are live
  rm -rf "$B" "$L" "$S" "$T/state/register" "$T/state/log.jsonl" "$T/calls" "$T/acted" "$T/mute" "$T/nobind"
  mkdir -p "$B" "$L" "$S/handles"; echo 'My tab' >"$L/term_me"; echo 'Widgets tab' >"$L/term_b"
  for w in "$@"; do printf '%s' "${w#*=}" >"$B/${w%%=*}"; printf '%s\n' "${w%%=*}" >>"$S/run"; done
}
tkt() { # <key> <run> <repo> <created day> [<more json>]
  bash "$C" record "$1" "$(jq -nc --arg r "$2" --arg p "$3" --arg c "2026-01-${4}T00:00:00Z" --argjson x "${5:-"{}"}" '{title: "T", run: $r, repo: $p, created_at: $c} + $x')"
}
row() { bash "$C" runs | awk -F'\t' -v r="$1" '$1 == r'; }
who() { row "$1" | cut -f2-4; }
bound() { cat "$B/$1"; }

# --- runs: the table
world run_a=term_b run_b=term_me run_c= run_d=structured-agent-session-1 run_e=term_shut run_f=term_stale run_g=
echo term_old >"$S/handles/run_c"
tkt A-1 run_a acme/widgets 01 '{"dispatch":"ctx_1"}'; tkt A-2 run_a path:/x/other 02; tkt A-3 run_a acme/widgets 03
for r in b c d e f g gone; do tkt "K-$r" "run_$r" acme/widgets 01; done
check 'runs: another live terminal, with its tab title' "$(who run_a)" "$(printf 'terminal\tterm_b\tWidgets tab')"
check 'runs: its repos, tickets and open asks' "$(row run_a | cut -f5-)" "$(printf 'acme/widgets,path:/x/other\t3\t1')"
check 'runs: this session' "$(who run_b)" "$(printf 'self\tterm_me\tMy tab')"
check 'runs: a closed coordinator (null, a terminal once held it): none' "$(who run_c)" "$(printf 'none\t-\t-')"
check 'runs: held by a chat: unknown' "$(who run_d)" "$(printf 'unknown\tstructured-agent-session-1\t-')"
check 'runs: a terminal no longer connected: none' "$(who run_e | cut -f1)" none
check 'runs: a stale handle: none' "$(who run_f | cut -f1)" none
check 'runs: null, and no terminal ever held it here: unknown, not none' "$(who run_g | cut -f1)" unknown
check 'runs: Orca no longer has it' "$(who run_gone | cut -f1)" gone
hasnt 'runs: never asks as another terminal' "$(cat "$T/calls")" 'run-current --from'
touch "$T/mute"; check 'runs: Orca does not answer: unknown' "$(who run_a | cut -f1)" unknown; rm "$T/mute"
# One terminal may be bound to two Runs (run-create leaves the first): it coordinates both.
world run_a=term_me run_b=term_me; tkt A-1 run_a acme/widgets 01; tkt B-1 run_b acme/widgets 01
check 'runs: two Runs of one session: both its own' "$(bash "$C" runs | cut -f1,2 | tr '\t\n' '= ')" 'run_a=self run_b=self '
# A chat has no terminal: its own Run is known through run-current.
world run_a=structured-agent-session-1; tkt A-1 run_a acme/widgets 01
check 'runs: a chat reads its own Run' "$(unset ORCA_TERMINAL_HANDLE; ORCA_AGENT_SESSION_ID=structured-agent-session-1 bash "$C" runs | cut -f2)" self
check 'asks: still read across the Runs' "$(bash "$C" asks | cut -f1)" q1

# --- run --take
world run_a=term_b run_b=term_me; mkdir -p "$T/root"
tkt A-1 run_a acme/widgets 01 "{\"dispatch\":\"ctx_1\",\"root\":\"$T/root\"}"; tkt B-1 run_b acme/other 01
out=$(cd "$T/ws" && bash "$C" run --take run_a 2>&1)
check 'take: the Run is this session'"'"'s' "$(bound run_a)" term_me
check 'take: the watch speaks from here now' "$(cat "$S/handles/run_a")" term_me
check 'take: the root its tickets name is kept, not the cwd' "$(cat "$S/roots/run_a")" "$T/root"
has 'take: its open tickets' "$out" '- A-1: T'
has 'take: its open questions' "$out" 'A-1 question q1: Blue or green?'
hasnt 'take: not another Run'"'"'s tickets' "$out" 'B-1: T'
hasnt 'take: no talk of a compaction' "$out" compaction
has 'take: the Run this session leaves is said' "$out" 'run_b has no session now'
out=$(bash "$C" run --take run_zz 2>&1); rc=$?
has 'take: a Run hi-crew does not know: refused' "$rc $out" '2 crew: run --take: run_zz is not a Run hi-crew knows'
touch "$T/nobind"; out=$(bash "$C" run --take run_b 2>&1); rc=$?
has 'take: Orca refuses: says why' "$rc $out" 'cannot bind'
check 'take: refused, nothing kept' "$(cat "$S/handles/run_b" 2>/dev/null)" ''

# --- a refused command: no silent re-bind when another session holds the Run
send() { bash "$C" resume A-1 2>&1; }
ready() { # <run=handle>: A-1 can be resumed
  world "$@"; git -C "$T/tree" init -q 2>/dev/null; mkdir -p "$S/specs"; echo SPEC >"$S/specs/A-1.md"
  echo '{"crew":{"process":"P","agent":"claude","pr_state":"echo {}"}}' >"$HIGHNESS_CONFIG"
  tkt A-1 run_a acme/widgets 01 "{\"root\":\"$T/root\",\"workspace\":\"$T/tree\"}"
}
export HI_CLAUDE_DIRS="$T/none"
ready run_a=term_b; out=$(send)
check 'moved: the Run stays with the other session' "$(bound run_a)" term_b
has 'moved: says so, with its tab' "$out" 'run_a moved to another session (tab: Widgets tab)'
has 'moved: names the one way back' "$out" 'run --take run_a'
hasnt 'moved: nothing started' "$(cat "$T/acted" 2>/dev/null)" worker-start
ready run_a=structured-agent-session-1; out=$(send)
check 'unknown holder: not taken' "$(bound run_a)" structured-agent-session-1
has 'unknown holder: names the one way' "$out" 'run --take run_a'
for h in '' term_shut term_stale; do
  ready "run_a=$h"; echo term_old >"$S/handles/run_a"; send >/dev/null
  check "a session in a new pane is not locked out of its Run (${h:-null})" "$(bound run_a) $(bash "$C" get A-1 | jq -r .dispatch)" 'term_me ctx_n1'
done
# A chat that takes a Run leaves no terminal's handle behind for the watch to speak from.
ready run_a=; echo term_old >"$S/handles/run_a"
(unset ORCA_TERMINAL_HANDLE; ORCA_AGENT_SESSION_ID=structured-agent-session-2 bash "$C" run --take run_a >/dev/null)
check 'a chat takes a Run: the old terminal is forgotten' "$(bound run_a) $(ls "$S/handles")" 'structured-agent-session-2 '

# --- autostart: the ticket's repo picks the Run. The watch has no terminal of its own.
unset ORCA_TERMINAL_HANDLE
export HI_ACCOUNT="$T/acct" HI_WT_SH="$T/no-wt.sh" HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/live.json" HI_CLAUDE="$T/bin/fakeclaude" HI_ORCA_PROFILES="$T/profiles"
jq -n --argjson now "$(date +%s)" 'def iso: todate | sub("Z$"; ".2+00:00"); {five_hour: {utilization: 5, resets_at: ($now + 14400 | iso)}, seven_day: {utilization: 5, resets_at: ($now + 518400 | iso)}}' >"$T/live.json"
printf '#!/bin/sh\ncat >/dev/null\necho %s\n' "'[{\"id\":\"hi-crew@highness\",\"scope\":\"user\",\"enabled\":true}]'" >"$T/bin/fakeclaude"; chmod +x "$T/bin/fakeclaude"
git -C "$T/root" init -q; echo '{"crew": {"process": "P"}}' >"$T/root/.claude/highness.json"
git -C "$T/clone" init -q; git -C "$T/clone" remote add origin git@github.com:acme/widgets.git
auto() { # <repo of the candidate> [<extra autostart json>]
  jq -nc --arg r "$1" '{key: "N-1", title: "New", url: "https://t/N-1", repo: $r}' >"$T/cands"
  jq -n --arg root "$T/root" --arg c "cat '$T/cands'" --argjson x "${2:-"{}"}" '{crew: {autostart: ({enabled: true, root: $root, candidates: $c, max_active: 9, take: false} + $x)}}' >"$HIGHNESS_CONFIG"
  rm -f "$T/acted"; out=$(bash "$C" autostart 2>&1)
}
went() { sed -n 's/.*--run \([^ ]*\) --from \([^ ]*\) .*/\1 \2/p' "$T/acted" 2>/dev/null; }
two() { world run_a=term_me run_b=term_b; } # two live coordinators
for form in acme/widgets "path:$T/clone" id:11111111-aaaa 11111111-aaaa Acme/Widgets; do
  two; tkt A-1 run_a "$form" 02; tkt B-1 run_b acme/other 03
  auto "path:$T/clone"; check "repo: $form is the ticket's repo" "$(went)" 'run_a term_me'
done
two; tkt A-1 run_a "path:$T/removed-tree" 02 '{"pr":"https://github.com/acme/widgets/pull/4"}'; tkt B-1 run_b acme/other 03
auto id:11111111-aaaa; check 'repo: a removed worktree is read from the ticket'"'"'s PR' "$(went)" 'run_a term_me'
two; tkt A-1 run_a acme/widgets 02; tkt A-2 run_a acme/widgets 03; tkt B-1 run_b acme/widgets 04; bash "$C" close B-1 2>/dev/null
auto "path:$T/clone"; check 'repo: the newest of two Runs on it, a closed ticket counts' "$(went)" 'run_b term_b'
two; tkt A-1 run_a acme/widgets 02; tkt B-1 run_b acme/other 03; tkt B-2 run_b acme/other 04; tkt B-3 run_b acme/widgets 05
auto "path:$T/clone"; check 'repo: one ticket started by hand from another project pulls nothing' "$(went)" 'run_a term_me'
two; tkt A-1 run_a acme/widgets 02; tkt B-1 run_b acme/other 03; for n in 4 5 6; do tkt "B-$n" run_b acme/widgets "0$n" '{"autostart":true}'; done
auto "path:$T/clone"; check 'repo: tickets autostart put in the wrong Run pull nothing' "$(went)" 'run_a term_me'
two; tkt A-1 run_a acme/widgets 02 '{"autostart":true}'; tkt B-1 run_b acme/other 03; tkt B-2 run_b acme/other 04; tkt B-3 run_b acme/widgets 05
auto "path:$T/clone"; check 'repo: its Run holds only autostarted tickets: still its Run' "$(went)" 'run_a term_me'
two; tkt B-1 run_b acme/other 03; tkt B-2 run_b acme/other 04; tkt B-3 run_b acme/widgets 05
auto "path:$T/clone"; check 'repo: no Run mostly on it: the one that carried it last' "$(went)" 'run_b term_b'

two; world run_a= run_b=term_b; echo term_old >"$S/handles/run_a"; tkt A-1 run_a acme/widgets 02
auto "path:$T/clone"; check 'its Run has no session: not started elsewhere' "$(went)" ''
check 'its Run has no session: the one try is kept' "$(ls "$S/autostart/tried" 2>/dev/null)" ''
has 'its Run has no session: held says why and what to do' "$(bash "$C" held)" 'autostart skips N-1: no session coordinates run_a'
has '... by name' "$(bash "$C" held)" 'run --take run_a'
(export ORCA_TERMINAL_HANDLE=term_me; bash "$C" run --take run_a >/dev/null); auto "path:$T/clone"
check 'taken: the next pass starts it there' "$(went)|$(bash "$C" held)" 'run_a term_me|'
world run_a=structured-agent-session-1 run_b=term_b; tkt A-1 run_a acme/widgets 02
auto "path:$T/clone"; has 'its Run is a chat'"'"'s: held' "$(went)$(bash "$C" held)" 'autostart skips N-1: cannot start under run_a'
world run_b=term_b; tkt A-1 run_gone acme/widgets 05; tkt B-1 run_b acme/widgets 02
auto "path:$T/clone"; check 'a Run Orca no longer has is passed over' "$(went)" 'run_b term_b'
world run_a= run_b=term_b
auto "path:$T/clone"; check 'no Run carried the repo: the only live one' "$(went)" 'run_b term_b'
two; auto "path:$T/clone"
has 'no Run carried the repo, two live: held' "$(went)$(bash "$C" held)" 'autostart skips N-1: no Run has carried acme/widgets'
two; tkt A-1 run_a acme/widgets 02; auto "path:$T/clone" '{"run":"run_b"}'
check 'crew.autostart.run wins' "$(went)" 'run_b term_b'
two; tkt A-1 run_a acme/widgets 02; auto "path:$T/clone" '{"run":"run_zz"}'
has 'crew.autostart.run not live: the pass holds' "$(went)$out" 'no coordinator to start under'

exit $fail
