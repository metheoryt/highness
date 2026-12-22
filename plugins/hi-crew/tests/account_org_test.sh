#!/usr/bin/env bash
# account.sh move to an account of another organization (highness#544): a worker is replaced, any other
# session is the person's to decide. A stub Orca plays the panes, a stub crew.sh the workers (the real
# one: replace_test.sh), a stub claude writes the summaries.
set -u
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
ACC="$HERE/../lib/account.sh"
A="$SANDBOX/a home"; B="$SANDBOX/b"; W="$SANDBOX/w"; LOG="$SANDBOX/log"
export HI_PROC="$SANDBOX/proc" LOG SANDBOX A B HI_MOVE_EXIT_WAIT=1 HI_MOVE_START_WAIT=1 HI_SCREEN_GAP=0 HI_ACCOUNT_SELF=1
export HI_UUID=11111111-2222-3333-4444-555555555555 HI_CLAUDE="$SHIM/claude-stub" HI_CREW_SH="$SHIM/crew-stub" HIGHNESS_STATE="$SANDBOX/state"
mkdir -p "$A/sessions" "$A/projects/w" "$B/sessions" "$HI_PROC" "$W"
echo '{}' >"$A/.claude.json"; echo '{}' >"$B/.claude.json"
FILE="$SANDBOX/state/account-fresh/$HI_UUID.md"

accounts() { # <organization of a> <of b, the selected one>
  jq -n --arg a "$A" --arg b "$B" --arg x "$1" --arg y "$2" '{ok: true, result: {claude: {activeAccountId: "b",
    accounts: [{id: "a", email: "a@x", home: $a, organizationUuid: $x}, {id: "b", email: "b@x", home: $b, organizationUuid: $y}]}}}' >"$SANDBOX/accounts.json"
}
session() { # <pid> <session> <pane> [argv…]: one on the old account, idle
  local pid=$1 sid=$2 h=$3 x; shift 3
  jq -n --argjson p "$pid" --arg s "$sid" --arg c "$W" '{pid: $p, sessionId: $s, status: "idle", cwd: $c}' >"$A/sessions/$pid.json"
  mkdir -p "$HI_PROC/$pid"
  printf 'ORCA_TERMINAL_HANDLE=%s\0ORCA_CLAUDE_PROFILE_POINTER=x\0' "$h" >"$HI_PROC/$pid/environ"
  { printf 'claude\0'; for x in "$@"; do printf '%s\0' "$x"; done; } >"$HI_PROC/$pid/cmdline"
  echo "chat of $sid" >"$A/projects/w/$sid.jsonl"
}
cat >"$SHIM/orca" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOG"
case "$1 $2" in
  "account list") cat "$SANDBOX/accounts.json" ;;
  "terminal wait") echo '{"ok":true}' ;;
  "terminal read") [ -f "$SANDBOX/scr.$4" ] || { echo '{"ok":false}'; exit 1; }
    jq -Rs '{ok: true, result: {terminal: {source: "screen", tail: split("\n")}}}' <"$SANDBOX/scr.$4" ;;
  "terminal list") for f in "$SANDBOX"/scr.*; do [ ! -f "$f" ] || printf '%s\n' "${f##*/scr.}"; done \
    | jq -R '{handle: ., connected: true, agentIdentity: "claude"}' | jq -s '{ok: true, result: {terminals: .}}' ;;
  "terminal send") h=$4 t=$6
    case "$t" in
      /exit) for e in "$HI_PROC"/*/environ; do
          [ -f "$e" ] && grep -q "ORCA_TERMINAL_HANDLE=$h" "$e" || continue
          e=${e%/environ}; rm -rf "${HI_PROC:?}/${e##*/}"
        done ;;
      claude\ *) case "$t" in *--session-id*) s=${t##*--session-id }; s=${s%% *} ;; *) s=${t#claude --resume }; s=${s%% *} ;; esac
        mkdir -p "$HI_PROC/900"; printf 'ORCA_TERMINAL_HANDLE=%s\0' "$h" >"$HI_PROC/900/environ"
        printf '{"pid":900,"sessionId":"%s","status":"idle"}\n' "$s" >"$B/sessions/900.json" ;;
    esac
    echo '{"ok":true}' ;;
esac
EOF
# worker-at answers from $SANDBOX/worker.<handle> (its answer; "2": it cannot tell); resume exits FAKE_RC.
cat >"$SHIM/crew-stub" <<'EOF'
#!/bin/sh
case "$1" in
  worker-at) f="$SANDBOX/worker.$2"; [ -f "$f" ] || exit 1; [ "$(cat "$f")" != 2 ] || exit 2; cat "$f" ;;
  resume) printf 'crew %s\n' "$*" >>"$LOG"; [ "${FAKE_RC:-0}" = 0 ] || echo "crew: resume: nothing started: ${FAKE_WHY:-}" >&2; exit "${FAKE_RC:-0}" ;;
esac
EOF
cat >"$SHIM/claude-stub" <<'EOF'
#!/bin/sh
printf 'summary under %s token=%s: %s\n' "${CLAUDE_CONFIG_DIR:-default}" "${CLAUDE_CODE_OAUTH_TOKEN:-none}" "$*" >>"$LOG"
[ -z "${FAKE_TALK:-}" ] || echo more >>"$A/projects/w/s-me.jsonl"
[ -n "${FAKE_NO_SUMMARY:-}" ] && echo '{"is_error":true,"result":"usage limit reached"}' || echo '{"is_error":false,"result":"THE SUMMARY"}'
EOF
chmod +x "$SHIM/orca" "$SHIM/crew-stub" "$SHIM/claude-stub"; export HI_ORCA="$SHIM/orca"
clean() { rm -rf "${SANDBOX:?}/proc" "${SANDBOX:?}/state"; rm -f "$A"/sessions/*.json "$B"/sessions/*.json "$SANDBOX"/scr.* "$SANDBOX"/worker.*; mkdir -p "$HI_PROC"; : >"$LOG"; accounts org-a org-b; session 10 s-me term_me --model haiku; }
move() { out=$(bash "$ACC" move "$@" 2>"$SANDBOX/err"); rc=$?; }
typed() { grep 'terminal send' "$LOG" | sed 's/^terminal send --terminal //; s/ --enter --json$//'; }

echo '== one organization, or not'
accounts org-a org-a; bash "$ACC" same-org "$A" "$B"; assert_status 'both known, one' 0 $?
accounts org-a org-b; bash "$ACC" same-org "$A" "$B"; assert_status 'two' 1 $?
accounts '' ''; bash "$ACC" same-org "$A" "$B"; assert_status 'neither known: another' 1 $?
accounts org-a ''; bash "$ACC" same-org "$A" "$B"; assert_status 'one not known: another' 1 $?
ln -s "$A" "$SANDBOX/link"; accounts org-a org-a; bash "$ACC" same-org "$SANDBOX/link" "$B"; assert_status 'a home through a link is that home' 0 $?

echo '== any other session: asked, nothing done'
clean; move --wait 0
assert_status 'it waits on the person: exit 1' 1 "$rc"
assert_contains 'the choice, with both accounts' "$out" 'ask	term_me	s-me	a@x and b@x are not known to be of one organization'
assert_eq 'nothing typed' '' "$(typed)"
clean; accounts '' ''; move --dry-run
assert_contains 'organizations not known: asked too' "$out" 'ask	term_me	s-me'

echo '== --copy: today'"'"'s move'
clean; move --copy term_me --wait 0
assert_contains 'moved' "$out" 'moved	term_me	s-me	b@x'
assert_eq 'its own chat' 'term_me --text /exit
term_me --text claude --resume s-me --model haiku' "$(typed)"
assert_contains 'the first turn costs more: said' "$(cat "$SANDBOX/err")" 'thinking written under another one'
clean; move --copy term_none --wait 0
assert_contains 'a name that is no session: said' "$(cat "$SANDBOX/err")" 'term_none: no such session to move'
assert_contains 'and the others are not copied for it' "$out" 'ask	term_me'

echo '== --fresh: a new session from a summary'
clean; echo '{"claudeAiOauth":{"accessToken":"t"}}' >"$A/.credentials.json"
CLAUDE_CODE_OAUTH_TOKEN=mine move --fresh s-me --wait 0
assert_contains 'fresh' "$out" "fresh	term_me	s-me	a new session, $HI_UUID, runs in its pane on b@x and reads $FILE"
sum=$(grep '^summary under' "$LOG")
assert_contains 'summed up under the old account, no token of this session'"'"'s' "$sum" "summary under $A token=none"
assert_contains 'by a copy that is not saved' "$sum" '--resume s-me --fork-session --no-session-persistence'
assert_eq 'the old one leaves, the new one reads the file, with its flags' "term_me --text /exit
term_me --text claude $(shq "@$FILE") --session-id $HI_UUID --model haiku" "$(typed)"
assert_contains 'the file has the summary' "$(cat "$FILE")" 'THE SUMMARY'
assert_eq 'for the person alone' '-rw-------' "$(ls -l "$FILE" | cut -c1-10)"
clean; FAKE_NO_SUMMARY=1 move --fresh s-me --wait 0
assert_contains 'no summary: nothing done, says why' "$out" 'failed	term_me	s-me	no summary, so nothing was done to it: usage limit reached'
assert_eq 'no summary: nothing typed' '' "$(typed)"
clean; FAKE_TALK=1 move --fresh s-me --wait 0
assert_contains 'it went on meanwhile: left alone' "$out" 'busy	term_me	s-me	it went on'
assert_eq 'it went on: nothing typed, no summary kept' '' "$(typed)$(ls "$SANDBOX/state/account-fresh")"
clean; move --fresh s-me --dry-run
assert_contains 'dry-run' "$out" 'would-fresh	term_me	s-me'
assert_eq 'dry-run: no summary asked for' '' "$(grep '^summary' "$LOG")"

echo '== workers'
clean; session 11 s-w term_w; printf 'AB-1\tlive\tother\n' >"$SANDBOX/worker.term_w"; move --copy term_w --wait 0
assert_eq 'replaced, first, even when told to copy' 'replaced	term_w
ask	term_me' "$(printf '%s\n' "$out" | cut -f1,2)"
assert_eq 'through crew.sh, once' 'crew resume AB-1 --replace' "$(grep '^crew' "$LOG")"
assert_eq 'nothing typed into it' '' "$(typed)"
clean; printf 'AB-1\tlive\tother\n' >"$SANDBOX/worker.term_me"; FAKE_RC=2 FAKE_WHY='whether it stopped is not certain' move --wait 0
assert_contains 'refused: the reason in the row' "$out" 'failed	term_me	s-me	the worker of AB-1: nothing started: whether it stopped is not certain'
clean; printf 'AB-1\tdone\tother\n' >"$SANDBOX/worker.term_me"; move --wait 0
assert_contains 'one that reported is left' "$out" 'left	term_me	s-me	the worker of AB-1, which has reported'
assert_eq 'left: nothing started' "0 " "$rc $(grep '^crew' "$LOG")"
clean; echo 2 >"$SANDBOX/worker.term_me"; move --copy term_me --wait 0
assert_contains 'cannot be told: nothing done, not even the copy' "$out" 'failed	term_me	s-me	another organization, and whether it is a hi-crew worker cannot be told'
assert_eq 'cannot be told: nothing typed' '' "$(typed)"
clean; accounts org-a org-a; printf 'AB-1\tlive\tother\n' >"$SANDBOX/worker.term_me"; move --wait 0
assert_contains 'one organization: a worker moves as before' "$out" 'moved	term_me'
clean; rm -f "$A"/sessions/*.json; printf 'This session belongs to another account\nenter to confirm · esc to exit\n' >"$SANDBOX/scr.term_q"
printf 'AB-1\tlive\tother\n' >"$SANDBOX/worker.term_q"; move --wait 0
assert_contains 'on the account question already: replaced, not left to be answered' "$out" 'replaced	term_q'
: >"$LOG"; printf 'AB-1\tlive\tsame\n' >"$SANDBOX/worker.term_q"; move --wait 0
assert_contains 'the same, its chat of the selected organization: the person answers, as before' "$out" 'dialog	term_q'
assert_eq 'and it is not replaced' '' "$(grep '^crew' "$LOG")"
: >"$LOG"; printf 'AB-1\tdone\tother\n' >"$SANDBOX/worker.term_q"; move --wait 0
assert_eq 'one that reported: not replaced either' '' "$(grep '^crew' "$LOG")"
rm "$SANDBOX/worker.term_q"; move --wait 0
assert_contains 'the same for a session of the person: theirs to answer' "$out" 'dialog	term_q'

echo '== this session'
clean; HI_ACCOUNT_SELF=10 move --wait 0
assert_contains 'asked like any other' "$out" 'ask	term_me'
printf '#!/bin/sh\nprintf "detached %%s\\n" "$*" >>"$LOG"\n' >"$SHIM/setsid"; chmod +x "$SHIM/setsid"
clean; HI_ACCOUNT_SELF=10 move --fresh term_me --wait 0; for _ in 1 2 3 4 5; do grep -q '^detached' "$LOG" && break; sleep 1; done
assert_contains 'the choice goes along with the detached run' "$(grep '^detached' "$LOG")" '--only term_me --wait 0 --fresh term_me'
clean; HI_ACCOUNT_SELF=10 move --copy s-me --wait 0; for _ in 1 2 3 4 5; do grep -q '^detached' "$LOG" && break; sleep 1; done
assert_contains 'and so does a copy' "$(grep '^detached' "$LOG")" '--only term_me --wait 0 --copy term_me'
clean; printf 'AB-1\tlive\tother\n' >"$SANDBOX/worker.term_me"; HI_ACCOUNT_SELF=10 move --wait 0
assert_contains 'a worker does not replace itself' "$out" 'failed	term_me	s-me	this session is the worker of AB-1'
assert_summary
