#!/usr/bin/env bash
# What cannot be read is never taken for an answer (highness#729). While Orca is silent the root is not the
# cwd's, whose rules may allow a merge the person forbade; a relay with no --id never takes a new answer for
# a repeat; with the log or an entry damaged, `asks` and its kin never say that nobody asks.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" ORCA_TERMINAL_HANDLE=term_a \
  HI_WT_SH="$T/no-wt.sh" HI_CLAUDE_DIRS="$T/none" HI_WORKER_TTL=0 FAKE="$T"
unset ORCA_AGENT_SESSION_ID HI_NO_BIND CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }

# Orca as measured on 1.4.324: a session with no Run gets a null runId, a caller outside Orca
# no_active_sender_terminal. $T/down holds what a failing Orca answers (empty: nothing), $T/downrc its exit;
# $T/gone: the worker is lost; $T/norun: this session has no Run.
mkdir -p "$T/bin"
cat >"$T/bin/orca" <<'SH'
#!/bin/sh
[ ! -e "$FAKE/down" ] || { cat "$FAKE/down"; exit "$(cat "$FAKE/downrc")"; }
case "$1 $2" in
  "orchestration run-current")
    if [ -z "${ORCA_TERMINAL_HANDLE:-}" ]; then echo '{"ok":false,"error":{"code":"no_active_sender_terminal"}}'; exit 1; fi
    if [ -e "$FAKE/norun" ]; then echo '{"ok":true,"result":{"runId":null}}'; else echo '{"ok":true,"result":{"runId":"run_a"}}'; fi ;;
  "orchestration inbox") jq -c '{ok: true, result: {messages: .}}' "$FAKE/messages" ;;
  "orchestration worker-show") if [ -e "$FAKE/gone" ]; then echo '{"ok":true,"result":{"state":"failed","stage":"process_exited"}}'
    else echo '{"ok":true,"result":{"state":"running","stage":"running"}}'; fi ;;
  "orchestration reply") [ ! -e "$FAKE/refuse" ] || { echo '{"ok":false,"error":{"code":"x","message":"no"}}'; exit 1; }
    if [ "$5" = --body-file ]; then b=$(cat "$6"); else b=$6; fi
    printf '%s|%s\n' "$4" "$b" >>"$FAKE/sent"; echo '{"ok":true,"result":{}}' ;;
  "orchestration run-use") echo used >>"$FAKE/used"; echo '{"ok":true,"result":{}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
SH
chmod +x "$T/bin/orca"; export ORCA_CLI_COMMAND="$T/bin/orca"
down() { printf '%s' "$1" >"$T/down"; echo "${2:-1}" >"$T/downrc"; }
up() { rm -f "$T/down" "$T/gone" "$T/norun" "$T/refuse"; }
DEAF='{"ok":false,"error":{"code":"runtime_unavailable"}}'
q() { jq -nc --arg i "$1" --arg b "$2" '{id: $i, run_id: "run_a", type: "question", thread_id: $i, created_at: "2026-01-01T00:00:00Z", body: $b, payload: "{\"dispatchId\":\"ctx_a\"}"}'; }
a() { jq -nc --arg i "$1" --arg b "$2" '{id: "r_\($i)", run_id: "run_a", type: "status", thread_id: $i, created_at: "2026-01-01T00:01:00Z", body: $b}'; }
mail() { jq -sc . >"$T/messages"; }

echo '--- whose rules: the root while Orca is silent'
# The coordinator's place of work forbids the merge; the clone its shell stands in has a file of its own.
mkdir -p "$T/umb/.claude" "$T/clone/.claude" "$T/bare"
for d in umb clone bare; do git -C "$T/$d" init -q; done
echo '{"crew":{"merge":"never","process":"Umbrella process."}}' >"$T/umb/.claude/highness.json"
echo '{"crew":{"process":"Clone process."}}' >"$T/clone/.claude/highness.json"
echo '{"crew":{"merge":"on_green"}}' >"$HIGHNESS_CONFIG"
echo '[]' >"$T/messages"
root() { (cd "$T/clone" && bash "$C" root 2>"$T/err"); }
# The start skill's own command.
spec() { (cd "$T/clone" && bash "$C" spec --key K-9 --title T --root "$(bash "$C" root 2>/dev/null)" 2>/dev/null); }
down "$DEAF"; check 'silent, no root pinned on this machine: the cwd, as ever, and nothing said' "$(root) $(cat "$T/err")" "$T/clone "; up
(cd "$T/umb" && bash "$C" run run_a)
check 'the pinned root, from inside a clone' "$(root)" "$T/umb"
has 'the spec forbids the merge' "$(spec)" 'Never merge'
for how in "$DEAF" ''; do
  down "$how"; out=$(root); rc=$?
  check "silent (${how:-no words}): no root is printed, exit 2" "$out $rc" ' 2'
  has 'and it says why' "$(cat "$T/err")" 'whose rules apply is not known'
  out=$(spec); check 'the spec of the start skill is refused, not built by the clone' "$? $out" '2 '; up
done
down "$DEAF"
root >/dev/null; has 'the root names what Orca answered' "$(cat "$T/err")" '(runtime_unavailable): run the same command again'
down '{"ok":false,"error":{"code":"stable_pane_required"}}'; root >/dev/null
has 'a terminal Orca no longer has: asking again is not the advice' "$(cat "$T/err")" 'asking again changes nothing'
hasnt 'nor is a root to be named by guess' "$(cat "$T/err")" '--root'
has 'the pulse says why too' "$(cd "$T/clone" && bash "$C" sections 2>/dev/null)" 'asking again changes nothing'; down "$DEAF"
out=$(cd "$T/clone" && bash "$C" root "$T/umb" 2>&1); has 'what needs a Run never says there is none yet' "$out" 'Register no new Run'
out=$(cd "$T/clone" && bash "$C" run 2>/dev/null); check 'run: silence is not "no Run"' "$? $out" '3 '
out=$(cd "$T/clone" && bash "$C" sections 2>/dev/null)
has 'the pulse says so' "$out" 'Orca did not say which Run this session holds'
P="$T/state/crew/pulse"; jq -nc '{"team\u0001T-1": "[null,null,null,null,null]"}' >"$P/sections.seen"
(cd "$T/clone" && bash "$C" sections >/dev/null 2>&1)
check 'and what it left out does not come back as new' "$(jq -r 'keys[0]' "$P/sections.read" | cut -c1-4)" team
out=$(cd "$T/clone" && bash "$HERE/../lib/prefs.sh" layers 2>/dev/null); check 'nor are the preferences the clone'"'"'s' "$? $out" '2 '
(unset ORCA_TERMINAL_HANDLE; check 'a terminal outside Orca has no Run: the cwd, as ever' "$(root)" "$T/clone"; exit "$fail") || fail=1
up; : >"$T/norun"
check 'a session with no Run: the cwd, as ever' "$(root)" "$T/clone"
bash "$C" run >/dev/null 2>&1; check 'run: none is exit 1' "$?" 1; up

echo '--- relay with no --id'
new() { up; rm -rf "$T/state"; : >"$T/sent"; mkdir -p "$T/state/crew"; echo run_a >"$T/state/crew/run"
  bash "$C" record K-1 "$(jq -nc --arg r "$T/umb" '{run: "run_a", dispatch: "ctx_a", root: $r}')"; q msg_1 First | mail; }
say() { jq -nc --arg b "$1" --arg p "${2:-}" '{body: $b} + (if $p != "" then {points: [{question: "Which", took: "option", picked: $p, reply: $b}]} else {} end)' >"$T/r"; }
relay() { bash "$C" relay K-1 "$@" "$T/r" 2>&1; }
sent() { wc -l <"$T/sent" | tr -d ' '; }
both() { { q msg_1 First; a msg_1 yes; q msg_2 Second; } | mail; }
new; say yes A; relay >/dev/null; check 'the first answer goes' "$(cat "$T/sent")" 'msg_1|yes'
{ q msg_1 First; a msg_1 yes; } | mail
out=$(relay); rc=$?; has 'the same answer again is a repeat' "$out" 'already relayed'; check 'exit 0, nothing sent' "$rc $(sent)" '0 1'
say yes B; out=$(relay); check 'another choice in the same words is no repeat' "$? $(sent)" '2 1'
say no A; out=$(relay); check 'nor are other words' "$? $(sent)" '2 1'; has 'it asks for the question' "$out" 'pass --id'
both; say two
for how in "$DEAF" ''; do
  down "$how"; out=$(relay); check "a new answer while Orca is silent (${how:-no words}): refused" "$? $(sent)" '2 1'
  hasnt 'and not said to be sent' "$out" 'already relayed'; up
done
down "$DEAF" 0; out=$(relay); check 'so is one while Orca errs with exit 0' "$? $(sent)" '2 1'; up
: >"$T/gone"; say yes A; out=$(relay); check 'the worker lost before the second answer, in the words of the first: refused' "$? $(sent)" '2 1'
has 'naming the question that has none' "$out" 'msg_2'
up; say yes A; out=$(relay); check 'the first answer again while the second question is open: not taken for its answer' "$? $(sent)" '2 1'
bash "$C" record K-1 '{"dispatch":"ctx_b"}' >/dev/null 2>&1; { q msg_1 First; a msg_1 yes; q msg_2 Second | sed 's/ctx_a/ctx_b/'; } | mail
out=$(relay); check 'nor when a new worker asks it' "$? $(sent)" '2 1'
say two; relay >/dev/null; check 'Orca back: it goes to the second question' "$(tail -1 "$T/sent")" 'msg_2|two'
new; : >"$T/refuse"; say one; relay >/dev/null; rm "$T/refuse"; : >"$T/gone"; say two
out=$(relay); check 'an older answer still kept: the new one is refused, the old not sent for it' "$? $(sent)" '2 0'
hasnt 'nor is it said to be delivered' "$out" delivered

echo '--- a yes to a step while Orca is silent'
new; git -C "$T/bare" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one; bash "$C" record K-1 "{\"workspace\":\"$T/bare\"}"
echo "echo ran >>'$T/ran'" >"$T/step.sh"; id=$(HI_GUARD="$T/none" bash "$C" action K-1 "$T/step.sh")
q msg_3 "Run $id?" | mail; say yes; down "$DEAF"
out=$(relay --action "$id" --head "$(git -C "$T/bare" rev-parse HEAD)"); check 'its question is not known: nothing is run' "$? $(cat "$T/ran" 2>/dev/null)" '2 '
has 'and it says so' "$out" 'nothing run'; up

echo '--- a register that does not read'
new
has 'the question is asked' "$(bash "$C" asks)" msg_1
printf '{"kind":"rep\n' >>"$T/state/log.jsonl"
for c in asks reports stranded runs; do
  out=$(bash "$C" "$c" 2>"$T/err"); check "$c, the log damaged: not empty with exit 0" "$? $out" '2 '
  has "$c: says it is not known" "$(cat "$T/err")" 'is not known'
done
rm -f "$T/used" "$T/state/crew/roots/run_a"
out=$(cd "$T/clone" && bash "$C" run --take run_a 2>&1)
check 'run --take, the tickets unread: not taken, no root of the cwd pinned' "$? $([ -e "$T/used" ] && echo used)$(cat "$T/state/crew/roots/run_a" 2>/dev/null)" '2 '
new; mkdir -p "$T/state/crew/roots"; echo "$T/umb" >"$T/state/crew/roots/run_a"; printf '{"kind":"rep\n' >>"$T/state/log.jsonl"
out=$(bash "$C" run --take run_a 2>&1); check 'nor with a root pinned: its tickets would read as none' "$? $([ -e "$T/used" ] && echo used)" '2 '
hasnt 'and that is not said' "$out" 'no open tickets'
new; mkdir -p "$T/state/crew/roots"; echo "$T/umb" >"$T/state/crew/roots/run_a"; echo '{' >"$T/state/register/K-1.json"
out=$(bash "$C" run --take run_a 2>/dev/null); hasnt 'a Run whose one entry is damaged is not said to have no tickets' "$out" 'no open tickets'
has 'but that one may be missing' "$out" 'cannot be read may be missing'
has 'nor after a compaction' "$(cd "$T/umb" && bash "$C" reentry 2>/dev/null </dev/null)" 'could not all be read'
new; down "$DEAF"
bash "$C" asks >/dev/null 2>&1; check 'asks, Orca silent: exit 2' "$?" 2
check 'runs, Orca silent: the open asks are not counted as none' "$(bash "$C" runs 2>/dev/null | cut -f1,7)" "run_a	?"
down "$DEAF" 0; bash "$C" asks >/dev/null 2>&1; check 'asks, an error of Orca with exit 0: exit 2' "$?" 2
new; bash "$C" record K-2 '{"run":"run_b","dispatch":"ctx_b"}'; echo '{' >"$T/state/register/K-2.json"
out=$(bash "$C" asks 2>"$T/err"); check 'asks, one entry damaged: exit 1' "$?" 1
for c in reports stranded; do bash "$C" "$c" >/dev/null 2>&1; check "$c, one entry damaged: exit 1" "$?" 1; done
rm -f "$T/used"; echo run_b >>"$T/state/crew/run"; (cd "$T/clone" && bash "$C" run --take run_b >/dev/null 2>&1)
check 'run --take, its one entry damaged: not taken, no root of the cwd pinned' "$? $([ -e "$T/used" ] && echo used)$(cat "$T/state/crew/roots/run_b" 2>/dev/null)" '2 '
has 'the others are shown' "$out" msg_1; has 'and the file is named' "$(cat "$T/err")" 'register/K-2.json'
exit "$fail"
