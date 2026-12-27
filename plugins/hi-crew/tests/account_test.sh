#!/usr/bin/env bash
# account.sh: finding the sessions to move, and moving them through a stub Orca and a /proc-shaped
# fixture. The stub plays the pane: /exit ends the session's process, and the relaunch line starts
# a new one whose status file lands in the account dir the line's wrapper would pick.
set -u
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
ACC="$HERE/../lib/account.sh"

P="$SANDBOX/profiles"; A="$P/a/home"; B="$P/b/home"; SYS="$HOME/.claude"
export HI_PROC="$SANDBOX/proc"
mkdir -p "$A/sessions" "$B/sessions" "$SYS/sessions" "$HI_PROC"
A=$(cd -P "$A" && pwd -P); B=$(cd -P "$B" && pwd -P); SYS=$(cd -P "$SYS" && pwd -P)
LOG="$SANDBOX/orca.log"; : >"$LOG"
export HI_MOVE_EXIT_WAIT=2 HI_MOVE_START_WAIT=2 HI_ACCOUNT_SELF=1

printf '%s\n' '{"claudeAiMcpEverConnected":["claude.ai Gmail","claude.ai Meetings","claude.ai Google Docs"]}' >"$A/.claude.json"
printf '%s\n' '{"claudeAiMcpEverConnected":["claude.ai Gmail"]}' >"$B/.claude.json"

# accounts <active id>: the stub's `orca account list --json`. One organization throughout: a move to
# another one is account_org_test.sh (highness#544).
accounts() {
  jq -n --arg a "$A" --arg b "$B" --arg s "$SYS" --arg act "$1" '{ok: true, result: {claude: {
    activeAccountId: $act, activeAccountIdsByRuntime: {host: $act},
    accounts: [{id: "ida", email: "a@x", home: $a, organizationUuid: "org-a"},
               {id: "idb", email: "b@x", home: $b, organizationUuid: "org-a"}],
    systemDefaultHome: $s, systemDefaultEmail: "sys@x", systemDefaultOrganizationUuid: "org-a"}}}' \
    >"$SANDBOX/accounts.json"
}

# session <dir> <pid> <sid> <status> <handle> [pointer] [argv…]: a live session in a pane.
session() {
  local d=$1 pid=$2 sid=$3 st=$4 h=$5 ptr=${6-ptr}; shift 6 2>/dev/null || shift $#
  jq -n --argjson p "$pid" --arg s "$sid" --arg st "$st" '{pid: $p, sessionId: $s, status: $st, cwd: "/w", kind: "interactive"}' \
    >"$d/sessions/$pid.json"
  mkdir -p "$HI_PROC/$pid"
  { printf 'ORCA_TERMINAL_HANDLE=%s\0' "$h"; [ -n "$ptr" ] && printf 'ORCA_CLAUDE_PROFILE_POINTER=%s\0' "$ptr"; } >"$HI_PROC/$pid/environ"
  { printf 'claude\0'; for a in "$@"; do printf '%s\0' "$a"; done; } >"$HI_PROC/$pid/cmdline"
  printf '%s (claude) S 1\n' "$pid" >"$HI_PROC/$pid/stat"
}

cat >"$SHIM/orca" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOG"
case "$1 $2" in
  "account list") cat "$SANDBOX/accounts.json" ;;
  "terminal wait") printf '{"ok":%s}\n' "$(cat "$SANDBOX/tui-idle" 2>/dev/null || echo true)" ;;
  "terminal read")
    [ -f "$SANDBOX/scr.$4" ] || { echo '{"ok":false}'; exit 1; }
    jq -Rs '{ok: true, result: {terminal: {source: "screen", tail: split("\n")}}}' <"$SANDBOX/scr.$4" ;;
  "terminal list") # every pane with a screen; one whose agent never started has no identity
    for f in "$SANDBOX"/scr.*; do [ -f "$f" ] && printf '%s\n' "${f##*/scr.}"; done \
      | jq -R '{handle: ., connected: true, agentIdentity: (if . == "term_new" then null else "claude" end)}' \
      | jq -s '{ok: true, result: {terminals: .}}' ;;
  "terminal send")
    h=''; t=''
    while [ $# -gt 0 ]; do case "$1" in --terminal) h=$2; shift 2 ;; --text) t=$2; shift 2 ;; *) shift ;; esac; done
    pid=$(grep -l "ORCA_TERMINAL_HANDLE=$h" "$HI_PROC"/*/environ 2>/dev/null | head -1)
    pid=${pid%/environ}; pid=${pid##*/}
    case "$t" in
      /exit) [ -f "$SANDBOX/stuck" ] || { [ -n "$pid" ] && rm -rf "$HI_PROC/$pid"; } ;;
      "claude --resume "*)
        [ ! -f "$SANDBOX/scr-after.$h" ] || mv "$SANDBOX/scr-after.$h" "$SANDBOX/scr.$h"
        [ -f "$SANDBOX/nostart" ] && { echo '{"ok":true}'; exit 0; }
        sid=$(printf '%s' "$t" | cut -d' ' -f3); np=$((RANDOM + 50000))
        to=$(jq -r '.result.claude as $c | [$c.accounts[] | select(.id == $c.activeAccountId)][0].home' "$SANDBOX/accounts.json")
        mkdir -p "$HI_PROC/$np"; printf 'ORCA_TERMINAL_HANDLE=%s\0' "$h" >"$HI_PROC/$np/environ"
        printf '{"pid":%s,"sessionId":"%s","status":"idle","kind":"interactive"}\n' "$np" "$sid" >"$to/sessions/$np.json" ;;
    esac
    echo '{"ok":true}' ;;
esac
S
chmod +x "$SHIM/orca"
export HI_ORCA="$SHIM/orca" LOG SANDBOX

echo '== target and sessions'
accounts idb
assert_eq 'target is the selected account' "$B	b@x	org-a" "$(bash "$ACC" target)"
accounts system
assert_eq 'system selected: the system default dir' "$SYS	sys@x	org-a" "$(bash "$ACC" target)"
accounts idb
session "$A" 101 s-one idle term_1 ptr --plugin-dir /x/agent-view --dangerously-skip-permissions --resume old-id --model haiku --effort low
session "$A" 102 s-two busy term_2 ptr
session "$B" 103 s-three idle term_3 ptr
mkdir -p "$HI_PROC/104"; printf 'X=1\0' >"$HI_PROC/104/environ"
printf '{"pid":104,"sessionId":"s-nopane","status":"idle"}\n' >"$A/sessions/104.json"
printf '{"pid":105,"sessionId":"s-dead","status":"idle"}\n' >"$A/sessions/105.json"
printf '{"pid":106,"sessionId":"s-print","status":"idle","kind":"print"}\n' >"$A/sessions/106.json"
out=$(bash "$ACC" sessions)
assert_eq 'three live sessions in panes' 3 "$(printf '%s\n' "$out" | awk 'NF' | wc -l | tr -d ' ')"
assert_contains 'a row: handle, session, status, dir, pid' "$out" "term_1	s-one	idle	$A	101	/w"
assert_not_contains 'a session outside a pane is not listed' "$out" s-nopane
assert_not_contains 'a dead pid is not listed' "$out" s-dead
assert_not_contains 'a headless session is not listed' "$out" s-print

echo '== lost'
assert_eq 'connectors the new account lacks' "Meetings
Google Docs" "$(bash "$ACC" lost "$A" "$B")"
assert_eq 'nothing lost the other way' '' "$(bash "$ACC" lost "$B" "$A")"
# The system account runs with no CLAUDE_CONFIG_DIR, so its state is in ~/.claude.json; a file
# inside ~/.claude is another config, which it never reads (highness#342).
printf '%s\n' '{"claudeAiMcpEverConnected":["claude.ai Gmail","claude.ai Slack"]}' >"$HOME/.claude.json"
printf '%s\n' '{"claudeAiMcpEverConnected":["claude.ai Decoy","claude.ai Meetings","claude.ai Google Docs"]}' >"$SYS/.claude.json"
assert_eq 'from the system account: its connectors are in ~/.claude.json' Slack "$(bash "$ACC" lost "$SYS" "$B")"
assert_eq 'to the system account: the same file' "Meetings
Google Docs" "$(bash "$ACC" lost "$A" "$SYS/")"
rm -f "$SYS/.claude.json" "$HOME/.claude.json"

echo '== move --dry-run'
out=$(bash "$ACC" move --dry-run --only term_1)
assert_contains 'the relaunch keeps its flags' "$out" "would-move	term_1	s-one	claude --resume s-one --plugin-dir /x/agent-view --dangerously-skip-permissions --model haiku --effort low	lost connectors: Meetings, Google Docs"
assert_not_contains 'an earlier --resume is dropped' "$out" old-id
# A resumed session keeps its recorded system prompt, so a note there would never be read (highness#356).
assert_not_contains 'no note to the session on the relaunch line' "$out" --append-system-prompt
session "$A" 110 s-again idle term_again ptr --model haiku --append-system-prompt 'This session moved from the Claude account x to a@x.' --append-system-prompt 'keep me'
out=$(bash "$ACC" move --dry-run --only term_again)
assert_not_contains 'the note an earlier version left is dropped' "$out" 'This session moved'
assert_contains 'the other appended prompt stays' "$out" "--append-system-prompt 'keep me'"
rm -rf "$HI_PROC/110" "$A/sessions/110.json"
# The start prompt is not sent again (highness#355), and a flag's value is never taken for one.
# argv <argv…>: the dry-run row of a session started with those arguments.
argv() {
  session "$A" 113 s-argv idle term_argv ptr "$@"
  bash "$ACC" move --dry-run --only term_argv
  rm -rf "$HI_PROC/113" "$A/sessions/113.json"
}
# carries <what> <the flags the relaunch line must carry> <argv…>: the line ends there.
carries() { local w=$1 f=$2; shift 2; assert_contains "$w" "$(argv "$@")" "would-move	term_argv	s-argv	claude --resume s-argv$f	lost connectors: Meetings, Google Docs"; }
# untold <what> <why> <argv…>: left where it is, and the row says why.
untold() { local w=$1 y=$2; shift 2; assert_contains "$w: skipped, says why" "$(argv "$@")" "skipped	term_argv	s-argv	its start arguments cannot be carried over: $y"; }
carries 'a prompt after the flags is left out' ' --model haiku' --model haiku 'Read the spec and follow it.'
carries 'a prompt before the flags' ' --model haiku' 'Read the spec' --model haiku
carries 'a prompt after a flag with no value' ' --dangerously-skip-permissions --effort low' --dangerously-skip-permissions 'Read it' --effort low
carries 'only a prompt' '' 'Read it'
carries 'a prompt of several lines, some like flags' ' --model haiku' --model haiku 'Do:
- this
--verbose
that'
carries 'a prompt after --' ' --allowedTools Bash' --allowedTools Bash -- '--not a flag' more
carries 'a value with spaces stays' " --name 'two words'" --name 'two words' 'Read it'
carries 'a required value may look like a flag' ' --name --verbose' --name --verbose 'Read it'
carries 'a list keeps every value' " --allowedTools 'Bash(git *)' Edit --verbose" --allowedTools 'Bash(git *)' Edit --verbose 'Read it'
carries 'after --list=value a word is the prompt' ' --tools=Bash' --tools=Bash 'Read it'
carries 'an optional value stays' ' --debug hooks' --debug hooks 'Read it'
carries 'an optional value left out' ' --debug --model haiku' --debug --model haiku 'Read it'
carries 'a value joined to a short flag' ' -nfoo' -nfoo 'Read it'
carries 'an empty value stays' " --tools '' --model haiku" --tools '' --model haiku 'Read it'
carries 'an empty value at the end' " --tools ''" --tools ''
carries 'the system prompt from a file stays' ' --append-system-prompt-file /x/rules.md' --append-system-prompt-file /x/rules.md 'Read it'
carries 'an earlier resume with no id takes no flag along' ' --model haiku' --resume --model haiku
carries 'an earlier resume and its prompt' ' --model haiku' -r old-id 'Read it' --session-id x --model haiku
carries 'an unknown flag before a flag is kept' ' --brand-new --model haiku' --brand-new --model haiku
carries 'an unknown flag with its value joined' ' --brand-new=x' --brand-new=x 'Read it'
untold 'an unknown flag and a word' 'after --brand-new it cannot be told whether the next argument is its value or the start prompt' --model haiku --brand-new 'Read it'
untold 'an unknown flag before --' 'after --brand-new it cannot be told' --brand-new -- 'Read it'
untold 'a value with a newline' 'the value of --settings holds a newline' --settings '{
}'
untold 'a joined value with a newline' 'the value of --name holds a newline' '--name=a
b'
session "$A" 113 s-argv idle term_argv ptr --brand-new word
: >"$LOG"; bash "$ACC" move --only term_argv --wait 0 >/dev/null; rc=$?
assert_status 'cannot be told: exit 1' 1 "$rc"
assert_eq 'cannot be told: nothing typed, the session runs on' '' "$(grep 'terminal send' "$LOG")"
rm -rf "$HI_PROC/113" "$A/sessions/113.json"; : >"$LOG"
# macOS: no cmdline, only `ps -o args=`, the arguments joined by spaces (highness#325, #341).
# mac <line>: the dry-run row of a session whose `ps` line that is.
mac() {
  session "$A" 111 s-mac idle term_mac ptr
  rm -f "$HI_PROC/111/cmdline"
  printf '%s\n' "$1" >"$SANDBOX/ps-line"
  printf '#!/bin/sh\ncat "%s"\n' "$SANDBOX/ps-line" >"$SHIM/ps"; chmod +x "$SHIM/ps"
  HI_PS="$SHIM/ps" bash "$ACC" move --dry-run --only term_mac
  rm -rf "$HI_PROC/111" "$A/sessions/111.json" "$SHIM/ps"
}
# moves <what> <ps line> <the flags the relaunch line must carry>: the line ends there, the lost connectors follow.
moves() { assert_contains "macOS: $1" "$(mac "$2")" "would-move	term_mac	s-mac	claude --resume s-mac$3	lost connectors: Meetings, Google Docs"; }
refused() { assert_contains "macOS: $1: refused, says why" "$(mac "$2")" "skipped	term_mac	s-mac	macOS shows its arguments as one text, and $3"; }
PD="$SANDBOX/Library/Application Support/orca/agent view"; mkdir -p "$PD"
# The note an earlier version put on the line: a session it moved still carries it.
NOTE='--append-system-prompt This session moved from the Claude account b@x to a@x. The claude.ai connectors Gmail, Google Docs are not available on this account; say so if a task needs one.'
moves 'a plugin dir with spaces stays one argument' "claude --plugin-dir $PD --dangerously-skip-permissions --model haiku" \
  " --plugin-dir '$PD' --dangerously-skip-permissions --model haiku"
moves 'an earlier resume and note are dropped' "claude --resume old-id --plugin-dir $PD --model haiku $NOTE" " --plugin-dir '$PD' --model haiku"
moves 'flags after the note are kept' "claude $NOTE --model haiku" ' --model haiku'
moves 'no flags at all' 'claude' ''
moves 'a one-word prompt is left out' 'claude --dangerously-skip-permissions /hi:where' ' --dangerously-skip-permissions'
assert_contains 'macOS: an unknown flag and a word: skipped, says why' "$(mac 'claude --brand-new word')" \
  'its start arguments cannot be carried over: after --brand-new it cannot be told'
refused 'a name with a space' 'claude --model haiku --name two words' 'after --name it cannot be told whether "two words" is one argument or several'
refused 'a value and a prompt' 'claude --name x Read it --model haiku' 'after --name'
refused 'a dash inside a name' 'claude --name a - b' 'after --name'
refused 'a joined value with a space' 'claude --name=two words' 'after --name=two'
refused 'a path with a word after it' "claude --plugin-dir $PD hello" 'after --plugin-dir'
mkdir -p "$SANDBOX/p one" "$SANDBOX/p"
refused 'a path whose first word is a path too' "claude --plugin-dir $SANDBOX/p one" 'after --plugin-dir'
refused 'an appended prompt: prose can hold a flag' 'claude --append-system-prompt Use --verbose' 'the text after --append-system-prompt'
refused 'a system prompt' 'claude --system-prompt brief --model haiku' 'the text after --system-prompt'
refused 'words after the note' "claude $NOTE hello" 'the text after --append-system-prompt'
refused 'an empty argument' 'claude --tools  --model haiku' 'an argument is empty or holds a double space'
refused 'an empty argument at the end' 'claude --model haiku --tools ' 'an argument is empty or holds a double space'
refused 'a newline in an argument' 'claude --name a\012b' 'an argument holds a newline or another control character'
# Outside a UTF-8 locale macOS `ps` shows Russian text as M-x escapes: it is asked under one.
session "$A" 111 s-mac idle term_mac ptr; rm -f "$HI_PROC/111/cmdline"
printf '#!/bin/sh\ncase "$LC_ALL" in *.UTF-8) echo "claude --name тест" ;; *) echo "claude --name M-QM^B" ;; esac\n' >"$SHIM/ps"; chmod +x "$SHIM/ps"
assert_contains 'macOS: a Russian name comes through' "$(LC_ALL=C HI_PS="$SHIM/ps" bash "$ACC" move --dry-run --only term_mac)" "--name 'тест'"
refused 'no line at all' '' 'it shows none'
: >"$LOG"; session "$A" 111 s-mac idle term_mac ptr; rm -f "$HI_PROC/111/cmdline"
printf '#!/bin/sh\necho "claude --name two words"\n' >"$SHIM/ps"; chmod +x "$SHIM/ps"
HI_PS="$SHIM/ps" bash "$ACC" move --only term_mac --wait 0 >/dev/null; rc=$?
assert_status 'macOS: refused: exit 1' 1 "$rc"
assert_eq 'macOS: refused: nothing typed, the session runs on' '' "$(grep 'terminal send' "$LOG")"
rm -rf "$HI_PROC/111" "$A/sessions/111.json" "$SHIM/ps"
# From the system account to another one (highness#325).
printf '%s\n' '{"claudeAiMcpEverConnected":["claude.ai Gmail","claude.ai Slack"]}' >"$HOME/.claude.json"
session "$SYS" 112 s-sys idle term_sys ptr --model haiku
out=$(bash "$ACC" move --dry-run --only term_sys)
assert_contains 'from the system account: its lost connector is named' "$out" \
  "claude --resume s-sys --model haiku	lost connectors: Slack"
# macOS again: the note of an earlier move is dropped whole.
rm -f "$HI_PROC/112/cmdline"
printf '#!/bin/sh\necho "claude --model haiku --append-system-prompt This session moved from the Claude account b@x to sys@x. The claude.ai connectors Gmail are not available on this account; say so if a task needs one. --name x"\n' >"$SHIM/ps"; chmod +x "$SHIM/ps"
out=$(HI_PS="$SHIM/ps" bash "$ACC" move --dry-run --only term_sys)
assert_contains 'macOS: from the system account, the earlier note is not carried over' "$out" \
  "claude --resume s-sys --model haiku --name x	lost connectors: Slack"
rm -rf "$HI_PROC/112" "$SYS/sessions/112.json" "$SHIM/ps" "$HOME/.claude.json"
assert_not_contains 'a session already on the target is left' "$(bash "$ACC" move --dry-run)" term_3
assert_eq 'dry-run types nothing' '' "$(grep 'terminal send' "$LOG")"

echo '== move'
: >"$LOG"
# A crew.sh whose ticket K-1 has its worker in /w, placed on the account it leaves (highness#604).
cat >"$SHIM/crew-placed" <<EOF
case "\$1" in
  list) echo '{"key":"K-1","account":"$A","workspace":"r::/w"}'; echo '{"key":"K-2","account":"$A","workspace":"r::/other"}' ;;
  record) printf '%s\\n' "\$*" >>"$SANDBOX/recorded" ;;
  *) exit 1 ;;
esac
EOF
out=$(HI_CREW_SH="$SHIM/crew-placed" bash "$ACC" move --only s-one --wait 0 2>"$SANDBOX/err"); rc=$?
assert_eq 'the account the watch placed it on is forgotten' 'record K-1 {"account": ""}' "$(cat "$SANDBOX/recorded" 2>/dev/null)"
assert_status 'moved: exit 0' 0 "$rc"
assert_contains 'a moved row with the lost connectors' "$out" "moved	term_1	s-one	b@x; lost connectors: Meetings, Google Docs"
assert_contains '/exit typed first' "$(grep 'terminal send' "$LOG" | head -1)" '--text /exit'
assert_contains 'then the relaunch line' "$(grep 'terminal send' "$LOG" | sed -n 2p)" '--text claude --resume s-one'
assert_not_contains 'no note typed for the session' "$(cat "$LOG")" --append-system-prompt
assert_not_contains 'one organization: no note on another one' "$(cat "$SANDBOX/err")" 'thinking written under another one'

echo '== busy is never typed into'
: >"$LOG"
out=$(bash "$ACC" move --only term_2 --wait 0); rc=$?
assert_status 'still busy: exit 3' 3 "$rc"
assert_contains 'a busy row' "$out" "busy	term_2	s-two"
assert_eq 'nothing typed into a busy session' '' "$(grep 'terminal send' "$LOG")"
# Idle by its status file, but the screen is not: still busy.
session "$A" 107 s-four idle term_4 ptr
echo false >"$SANDBOX/tui-idle"
out=$(bash "$ACC" move --only term_4 --wait 0); rc=$?
assert_status 'a screen not idle: exit 3' 3 "$rc"
rm -f "$SANDBOX/tui-idle"

echo '== failures'
session "$A" 108 s-five idle term_5 ''
out=$(bash "$ACC" move --only term_5 --wait 0); rc=$?
assert_status 'no Orca wrapper: exit 1' 1 "$rc"
assert_contains 'skipped with the reason' "$out" "skipped	term_5	s-five	its pane has no Orca claude wrapper"
touch "$SANDBOX/stuck"
out=$(bash "$ACC" move --only term_4 --wait 0); rc=$?
rm -f "$SANDBOX/stuck"
assert_status 'did not exit: exit 1' 1 "$rc"
assert_contains 'failed, no relaunch typed' "$out" "failed	term_4	s-four	the session did not exit"
session "$A" 109 s-six idle term_6 ptr
touch "$SANDBOX/nostart"
out=$(bash "$ACC" move --only term_6 --wait 0); rc=$?
rm -f "$SANDBOX/nostart"
assert_status 'not seen starting: exit 1' 1 "$rc"
assert_contains 'unconfirmed: look at the pane' "$out" "unconfirmed	term_6	s-six"
assert_contains 'unconfirmed: names the lost connectors too' "$out" 'look at the pane (a dialog?); lost connectors: Meetings, Google Docs'

echo '== this session moves last'
rm -f "$A"/sessions/*.json; rm -rf "${HI_PROC:?}"/*
session "$A" 201 s-self idle term_self ptr
session "$A" 202 s-other idle term_other ptr
: >"$LOG"
out=$(HI_ACCOUNT_SELF=201 HI_ACCOUNT_DETACH=0 bash "$ACC" move --wait 0)
assert_eq 'the other session first, this one last' "term_other
term_self" "$(printf '%s\n' "$out" | cut -f2)"
rm -f "$B"/sessions/*.json
session "$A" 203 s-self2 idle term_self2 ptr
out=$(HI_ACCOUNT_SELF=203 bash "$ACC" move --dry-run)
assert_contains 'dry-run names this session as self, with what it loses' "$out" "self	term_self2	s-self2	this session; it would move once its turn ends; lost connectors: Meetings, Google Docs"
# The detached move writes its row to a log, so the row printed now is the one the person sees.
printf '#!/bin/sh\nexit 0\n' >"$SHIM/setsid"; chmod +x "$SHIM/setsid"
out=$(PATH="$SHIM:$PATH" HI_ACCOUNT_SELF=203 bash "$ACC" move --wait 0)
assert_contains 'the self row names the lost connectors' "$out" "account-move.log); lost connectors: Meetings, Google Docs"
rm -f "$SHIM/setsid"

echo '== a busy session holds back no idle one'
rm -f "$A"/sessions/*.json "$B"/sessions/*.json; rm -rf "${HI_PROC:?}"/*
session "$A" 301 s-busy busy term_busy ptr
session "$A" 302 s-idle idle term_idle ptr
session "$A" 303 s-dialog waiting term_dialog ptr
out=$(HI_MOVE_ROUND=1 bash "$ACC" move --wait 2 2>/dev/null)
assert_eq 'the idle one moved first; the busy and the one on a dialog reported at the deadline' "moved	term_idle
busy	term_busy
busy	term_dialog" "$(printf '%s\n' "$out" | cut -f1-2)"
# A session that turns idle during the wait moves in a later round.
rm -f "$B"/sessions/*.json
session "$A" 304 s-later busy term_later ptr
( sleep 1; jq '.status = "idle"' "$A/sessions/304.json" >"$A/sessions/304.t" && mv "$A/sessions/304.t" "$A/sessions/304.json" ) &
out=$(HI_MOVE_ROUND=1 bash "$ACC" move --only term_later --wait 10 2>/dev/null); wait
assert_contains 'turned idle: moved in a later round' "$out" "moved	term_later"

# --- highness#324: questions only the person may answer, and the folder trust they already gave.
# The stub shows $SANDBOX/scr.<handle>; scr-after.<handle> replaces it once the relaunch line is typed.
export HI_SCREEN_GAP=0
ACCT='  This session belongs to another account
  Logged in as  new@x (Org)
  ❯ Exit Claude Code
    Change login
    Copy to new@x (Org) and continue
  enter to confirm · esc to exit'
TRUST=' Accessing workspace:
 Quick safety check: Is this a project you created or one you trust?
 ❯ No, exit
   Yes, I trust this folder
 enter to confirm · esc to cancel'
TRUST_NEW=' Trust this folder?
 /w/plain
 Files here can run code without asking. Learn more
 ❯ No, exit
   Yes, I trust this folder
 enter to confirm · esc to cancel'   # Claude Code 2.1.358 (highness#624)
clean() { rm -f "$A"/sessions/*.json "$B"/sessions/*.json "$SYS"/sessions/*.json "$SANDBOX"/scr*; rm -rf "${HI_PROC:?}"/*; : >"$LOG"; }
sent() { grep "terminal send --terminal $1 " "$LOG"; }

echo '== a question in the pane is reported, never typed into'
clean
session "$A" 401 s-ask idle term_ask ptr
printf '%s\n' "$ACCT" >"$SANDBOX/scr.term_ask"
out=$(bash "$ACC" move --wait 0); rc=$?
assert_status 'on the old account, idle by its file: exit 1' 1 "$rc"
assert_contains 'a dialog row' "$out" 'dialog	term_ask	s-ask	waits on'
assert_contains 'names the question' "$out" 'This session belongs to another account'
assert_eq 'nothing typed: Enter would choose Exit' '' "$(sent term_ask)"
assert_contains 'dry-run says it too' "$(bash "$ACC" move --dry-run)" 'dialog	term_ask	s-ask'

echo '== a question in a pane that is not being moved'
clean
session "$B" 402 s-there idle term_there ptr
printf '%s\n' "$ACCT" >"$SANDBOX/scr.term_there"     # already relaunched on the selected account
printf '%s\n' "$TRUST" >"$SANDBOX/scr.term_new"      # folder trust: no session listed at all
printf '%s\n' "$TRUST_NEW" >"$SANDBOX/scr.term_new2"
session "$A" 403 s-go idle term_go ptr
printf '%s\n' "● This session belongs to another account" '────' '❯ ' '────' >"$SANDBOX/scr.term_quote"
out=$(bash "$ACC" move --wait 0); rc=$?
assert_status 'exit 1: something waits on the person' 1 "$rc"
assert_contains 'already on the selected account' "$out" 'dialog	term_there	s-there	waits on'
assert_contains 'no session listed: still found' "$out" 'dialog	term_new	-	waits on'
assert_contains 'folder trust as 2.1.358 words it: found, by its name' "$out" "dialog	term_new2	-	waits on Claude Code's folder-trust question"
assert_contains 'the others still move' "$out" 'moved	term_go	s-go'
assert_not_contains 'a chat that quotes it is not one' "$out" term_quote
assert_eq 'nothing typed into either' '' "$(sent term_there; sent term_new; sent term_new2)"
out=$(bash "$ACC" move --only term_there --wait 0 2>"$SANDBOX/err"); rc=$?
assert_eq '--only keeps to the named pane' 'dialog	term_there' "$(printf '%s\n' "$out" | cut -f1-2)"
assert_not_contains 'not "nothing to move"' "$(cat "$SANDBOX/err")" 'nothing to move'
out=$(ORCA_TERMINAL_HANDLE=term_there bash "$ACC" move --wait 0)
assert_not_contains 'this session own pane is not read' "$out" term_there

echo '== the relaunch lands on a question'
clean; touch "$SANDBOX/nostart"
session "$A" 404 s-tr idle term_tr ptr
printf '%s\n' "$TRUST" >"$SANDBOX/scr-after.term_tr"
# What the move waits for, not how long it took, so a loaded box changes nothing (highness#482): a
# stand-in sleep notes the seconds asked for once the relaunch line is typed, and returns at once.
NOSLEEP="$SANDBOX/nosleep"; mkdir -p "$NOSLEEP"; export WAITED="$SANDBOX/waited"; rm -f "$WAITED"
cat >"$NOSLEEP/sleep" <<'S'
#!/bin/sh
! grep -q 'claude --resume' "$LOG" || printf '%s\n' "$1" >>"$WAITED"
S
chmod +x "$NOSLEEP/sleep"
out=$(PATH="$NOSLEEP:$PATH" HI_MOVE_START_WAIT=60 bash "$ACC" move --wait 0); rc=$?
rm -f "$SANDBOX/nostart"
assert_status 'folder trust after the relaunch: exit 1' 1 "$rc"
assert_contains 'named, not unconfirmed' "$out" 'dialog	term_tr	s-tr	relaunched on b@x (lost connectors: Meetings, Google Docs), but waits on'
assert_eq 'said at once: no wait after the relaunch' '' "$(cat "$WAITED" 2>/dev/null)"
clean; touch "$SANDBOX/nostart"   # the same with no question: the waits are noted
session "$A" 406 s-mute idle term_mute ptr
PATH="$NOSLEEP:$PATH" HI_MOVE_START_WAIT=3 bash "$ACC" move --wait 0 >/dev/null
rm -f "$SANDBOX/nostart"
assert_contains 'with no question it does wait' "$(tr '\n' ' ' <"$WAITED" 2>/dev/null)" '1 1 1 '
clean
session "$A" 405 s-up idle term_up ptr
printf '%s\n' "$ACCT" >"$SANDBOX/scr-after.term_up"
out=$(bash "$ACC" move --wait 0)
assert_contains 'listed as running, but on the question: not moved' "$out" 'dialog	term_up	s-up	relaunched'

echo '== folder trust moves with the session'
clean
W="$SANDBOX/w dir"; mkdir -p "$W"; git init -q "$W/repo"
W=$(cd "$W" && pwd -P)
git -C "$W/repo" -c user.name=t -c user.email=t@x commit -q --allow-empty -m i
git -C "$W/repo" worktree add -q "$W/tree" >/dev/null 2>&1; mkdir -p "$W/plain"
trusts() { local f=$1; shift; jq -n --args '{projects: ($ARGS.positional | map({key: ., value: {hasTrustDialogAccepted: true}}) | from_entries)}' "$@" >"$f"; }
trusted() { jq -r '[.projects // {} | to_entries[] | select(.value.hasTrustDialogAccepted == true) | .key] | sort | join(",")' "$1"; }
from_dir() { # <cwd>: one session of $A in that directory, moved to the selected account
  clean; session "$A" 410 s-cwd idle term_cwd ptr
  jq --arg c "$1" '.cwd = $c' "$A/sessions/410.json" >"$A/t" && mv "$A/t" "$A/sessions/410.json"
  out=$(bash "$ACC" move --wait 0 2>"$SANDBOX/err"); rc=$?
}
trusts "$A/.claude.json" "$W/tree"; trusts "$B/.claude.json"
from_dir "$W/tree"
assert_contains 'trust: moved' "$out" 'moved	term_cwd'
assert_eq 'trust: the workspace trusted there is trusted here, that key only' "$W/tree" "$(trusted "$B/.claude.json")"
trusts "$A/.claude.json" "$W/repo"; trusts "$B/.claude.json"
from_dir "$W/tree"
assert_eq 'trust: through the main checkout, as that key' "$W/repo" "$(trusted "$B/.claude.json")"
trusts "$A/.claude.json" "$W/plain"; trusts "$B/.claude.json"
from_dir "$W/plain"
assert_eq 'trust: a directory outside git' "$W/plain" "$(trusted "$B/.claude.json")"
trusts "$A/.claude.json" /elsewhere; trusts "$B/.claude.json"; before=$(cat "$B/.claude.json")
from_dir "$W/tree"
assert_eq 'trust: nobody gave it, nothing written' "$before" "$(cat "$B/.claude.json")"
trusts "$A/.claude.json" "$W/repo"
trusts "$B/.claude.json"; git -C "$W/repo" worktree add -q "$W/sib" >/dev/null 2>&1
trusts "$A/.claude.json" "$W/sib"; before=$(cat "$B/.claude.json")
from_dir "$W/tree"
assert_eq 'trust: a sibling workspace is no answer about this one' "$before" "$(cat "$B/.claude.json")"
trusts "$A/.claude.json" "$W/tree"
clean; session "$A" 411 s-dry idle term_dry ptr
jq --arg c "$W/tree" '.cwd = $c' "$A/sessions/411.json" >"$A/t" && mv "$A/t" "$A/sessions/411.json"
bash "$ACC" move --dry-run >/dev/null 2>&1
assert_eq 'trust: dry-run writes nothing' "$before" "$(cat "$B/.claude.json")"
# So does the answer to "Allow external CLAUDE.md file imports?", kept on the main checkout (highness#353).
imports() { jq -c --arg m "$W/repo" '.projects[$m] // {} | [.hasClaudeMdExternalIncludesApproved, .hasClaudeMdExternalIncludesWarningShown]' "$1"; }
for a in 'true true [true,true]' 'false true [false,true]' 'false false [null,null]'; do
  read -r ok shown want <<<"$a"
  trusts "$A/.claude.json" "$W/tree"; trusts "$B/.claude.json"
  jq --arg m "$W/repo" --argjson o "$ok" --argjson s "$shown" '.projects[$m] = {hasClaudeMdExternalIncludesApproved: $o, hasClaudeMdExternalIncludesWarningShown: $s}' \
    "$A/.claude.json" >"$A/t" && mv "$A/t" "$A/.claude.json"
  from_dir "$W/tree"
  assert_eq "imports: approved $ok, shown $shown, after the move" "$want" "$(imports "$B/.claude.json")"
done
trusts "$A/.claude.json" "$W/tree"
# To the system account: its config is ~/.claude.json, not one inside ~/.claude.
accounts system; trusts "$HOME/.claude.json"
from_dir "$W/tree"
assert_eq 'trust: to the system account, in its own config' "$W/tree" "$(trusted "$HOME/.claude.json")"
assert_eq 'trust: no second config made inside ~/.claude' no "$([ -e "$SYS/.claude.json" ] && echo yes || echo no)"
accounts idb; clean; unset HI_SCREEN_GAP
rm -f "$HOME/.claude.json"

echo '== restart-mode and select'
# settings_db <file> <json>: an Orca profile-state.db (WAL mode, as Orca keeps it) whose settings
# document is <json>.
settings_db() {
  rm -f "$1" "$1-wal" "$1-shm"
  python3 -I - "$1" "$2" <<'PY'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1]); con.execute("pragma journal_mode=wal")
con.execute("create table profile_state_documents (domain text primary key, payload text)")
con.execute("insert into profile_state_documents values ('settings', ?)", (sys.argv[2],))
con.commit()
PY
}
DB="$SANDBOX/state.db"
if ! py_sqlite; then skip 'restart-mode and select: no python3 with its sqlite3 module'; else
settings_db "$DB" '{"claudeAccountSwitchRunningSessions":"restart"}'
assert_eq 'restart-mode: Always restart' restart "$(HI_ORCA_STATE_DB="$DB" bash "$ACC" restart-mode)"
settings_db "$DB" '{"language":"en"}'
assert_eq 'restart-mode: never set reads as Orca default ask' ask "$(HI_ORCA_STATE_DB="$DB" bash "$ACC" restart-mode)"
assert_status 'restart-mode: no database is an error, not a guess' 1 \
  "$(HI_ORCA_STATE_DB="$SANDBOX/none.db" bash "$ACC" restart-mode >/dev/null 2>&1; echo $?)"
: >"$LOG"
for m in ask restart; do
  settings_db "$DB" "{\"claudeAccountSwitchRunningSessions\":\"$m\"}"
  err=$(HI_ORCA_STATE_DB="$DB" bash "$ACC" select ida 2>&1 >/dev/null); rc=$?
  assert_eq "select under $m: refused with exit 4" 4 "$rc"
  assert_contains "select under $m: says how to switch safely" "$err" 'Never restart'
done
assert_eq 'select refused: nothing was selected' 0 "$(grep -c 'account select' "$LOG")"
assert_status 'select: unreadable setting selects nothing' 1 \
  "$(HI_ORCA_STATE_DB="$SANDBOX/none.db" bash "$ACC" select ida >/dev/null 2>&1; echo $?)"
assert_eq 'select: still nothing selected' 0 "$(grep -c 'account select' "$LOG")"
settings_db "$DB" '{"claudeAccountSwitchRunningSessions":"keep"}'
fi
# The health check (highness#115): the usage endpoint gives no figures here, so the stub claude's
# probe decides. $SANDBOX/probe: ok, or the measured past-due line.
export HI_BUDGET_RESPONSE=fail
cat >"$SHIM/claude" <<'S'
#!/bin/sh
echo "$*" >>"$SANDBOX/claude.log"
case "$(cat "$SANDBOX/probe")" in
  ok) echo ok ;;
  *) echo "Claude Code can't use your Claude subscription, usually because a payment is past due · Pay or renew at https://claude.ai/settings/billing"; exit 1 ;;
esac
S
chmod +x "$SHIM/claude"
if py_sqlite; then
echo pastdue >"$SANDBOX/probe"; : >"$LOG"
err=$(HI_ORCA_STATE_DB="$DB" bash "$ACC" select ida 2>&1 >/dev/null); rc=$?
assert_eq 'select a past-due account: refused with exit 5' 5 "$rc"
assert_contains 'select a past-due account: says why' "$err" 'ida is dead: payment past due'
assert_eq 'select a past-due account: nothing selected' 0 "$(grep -c 'account select' "$LOG")"
assert_contains 'the probe ran under that account' "$(cat "$SANDBOX/claude.log")" '-p --model haiku'
out=$(HI_ORCA_STATE_DB="$DB" bash "$ACC" select --force ida 2>"$SANDBOX/err"); rc=$?
assert_eq 'select --force: selects it anyway' 0 "$rc"
assert_contains 'select --force: says so' "$(cat "$SANDBOX/err")" 'selected anyway (--force)'
assert_contains 'select --force: Orca was asked' "$(cat "$LOG")" 'account select --agent claude --account ida'
echo ok >"$SANDBOX/probe"; : >"$LOG"
out=$(HI_ORCA_STATE_DB="$DB" bash "$ACC" select b@x 2>"$SANDBOX/err"); rc=$?
assert_eq 'select under keep, an account that runs (no figures: unknown): ok' 0 "$rc"
assert_contains 'select under keep: Orca was asked to select it' "$(cat "$LOG")" 'account select --agent claude --account b@x'
assert_contains 'select: no figures is a warning, not a refusal' "$(cat "$SANDBOX/err")" 'cannot tell whether b@x can run'
# The system account by its email (highness#325): Orca lists no email on its `system` row and
# refuses the email, so it is selected as `system`.
: >"$LOG"
out=$(HI_ORCA_STATE_DB="$DB" bash "$ACC" select sys@x 2>/dev/null); rc=$?
assert_eq 'select the system account by its email: ok' 0 "$rc"
assert_contains 'select the system account by its email: Orca is asked for system' "$(cat "$LOG")" 'account select --agent claude --account system'
# An email Orca does not know: the refusal names `select system`.
printf '#!/usr/bin/env bash\ncase "$1 $2" in "account select") exit 1 ;; esac\nexec %q "$@"\n' "$SHIM/orca" >"$SHIM/orca-refuse"; chmod +x "$SHIM/orca-refuse"
err=$(HI_ORCA="$SHIM/orca-refuse" HI_ORCA_STATE_DB="$DB" bash "$ACC" select who@x 2>&1 >/dev/null); rc=$?
assert_eq 'select an unknown email: exit 1' 1 "$rc"
assert_contains 'select an unknown email: names select system' "$err" 'account.sh select system'
fi

echo '== health'
echo pastdue >"$SANDBOX/probe"
out=$(bash "$ACC" health)
assert_contains 'health: one row per account, the selected one marked' "$out" "*	idb	b@x	dead	payment past due"
assert_contains 'health: the others' "$out" "-	ida	a@x	dead"
assert_contains 'health: the system default too' "$out" "-	system	sys@x	dead"
unset HI_BUDGET_RESPONSE

echo '== nothing to move'
rm -f "$A"/sessions/*.json
assert_status 'every session on the target: exit 0' 0 "$(bash "$ACC" move >/dev/null 2>&1; echo $?)"

assert_summary
