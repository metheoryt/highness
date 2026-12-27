#!/usr/bin/env bash
# On which Claude account an unattended worker runs (lib/place.sh, highness#604): the pass picks one with room,
# takes the chat along only within one organization, and never touches a worker a person started.
# old and new are two accounts, new the selected one (_replace.sh); usage/<account>.json says what each has used.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_replace.sh"
export HI_ORCA_SETTINGS="$TOP/orca.json" HI_CLAUDE="$TOP/bin/claude" HI_WATCH_FOREGROUND=1
unset HI_BUDGET_RESPONSE
P="$HERE/../lib/place.sh"
echo '{"agentPermissionDefault": "full-access", "agentPermissionOverrides": {}, "agentDefaultArgs": {"claude": ""}}' >"$HI_ORCA_SETTINGS"
printf '#!/bin/sh\n[ "$1 $2" = "plugin list" ] && echo '"'"'[{"id":"hi-crew@highness","scope":"user","enabled":true}]'"'"'\n' >"$HI_CLAUDE"; chmod +x "$HI_CLAUDE"

# The same, with hi-crew on the selected account alone.
printf '#!/bin/sh\ncase "$CLAUDE_CONFIG_DIR" in (*/new) exec "%s" "$@" ;; esac; echo "[]"\n' "$HI_CLAUDE" >"$TOP/bin/claude-new"; chmod +x "$TOP/bin/claude-new"

used() { # <old|new> <5h %> [<days until its week resets>]
  jq -n --argjson n "$(date +%s)" --argjson p "$2" --argjson d "${3:-6}" '{updated_at: $n, five_hour: {used_percentage: $p, resets_at: ($n + 14400)},
    seven_day: {used_percentage: 10, resets_at: ($n + $d * 86400)}}' >"$T/$1/highness-usage.json"; }
allow() { jq -n --arg c "cat '$T/prstate'" --argjson a "$1" '{crew: {pr_state: $c}, repos: {"acme/app": {crew: {accounts: $a}}}}' >"$HIGHNESS_CONFIG"; }
world() { # <old organization> <new one>: AB-1's worker, one autostart started, stands on the old account, which is spent
  allow '[]'; fresh "${3:-"{\"autostart\": true}"}"; accounts "$1" "$2"; git -C "$WS" remote set-url origin https://forge/acme/app.git
  used old 95; used new 10; bash "$C" record AB-1 "{\"orgs\": {\"ctx_old\": \"$1\"}, \"account\": \"$T/old\", \"repo\": \"path:$WS\"}"
  answered; mkdir -p "$T/state/held"; jq -n --arg w "$WS" --arg d "$T/old" '{workspace: $w, session: "sid1", config_dir: $d, key: "AB-1", via: "crew"}' >"$T/state/held/1.json"; }
answered() { cp "$T/inbox.json" "$T/asked.json"; jq -c '.result.messages = []' "$T/asked.json" >"$T/inbox.json"; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
pass() { bash "$C" budget-pass >/dev/null 2>&1; }
held() { ls "$T/state/held" | grep -c json; }
rooms() { bash "$HERE/../lib/budget.sh" rooms | cut -f2 | paste -sd' ' -; }
lines() { cat "$T"/created.* 2>/dev/null; }

echo '== which account'
world org-a org-a; used old 10 2; check 'the one whose week resets first is at the top' "$(rooms)" 'a@x b@x'
used old 10 6; check 'at the same time: the selected one' "$(rooms)" 'b@x a@x'
used old 95; check 'one over its line is not there' "$(rooms)" 'b@x'
jq '.result.claude.accounts |= .[1:]' "$T/accounts.json" >"$T/j" && mv "$T/j" "$T/accounts.json"
check 'one account alone: nothing to choose' "$(rooms)" ''

echo '== a paused worker goes on elsewhere'
world org-a org-a; pass
check 'the same organization: within one pass, stopped and started again' "$(stops) $(starts) $(held)" '1 1 0'
has '...with its chat' "$(cat "$T/log")" 'claude --resume sid1'
has '...told to the coordinator' "$(cat "$S/watch/events" 2>/dev/null)" 'its account had no room left, so the watch moved it to b@x'
check '...the selected account needs no record' "$(fact '.account // ""')" ''

world org-a org-b; pass
check 'another organization, no list: it stays paused' "$(stops) $(starts) $(held)" '0 0 1'
mkdir -p "$WS/.claude"; echo '{"crew": {"accounts": ["b@x"]}}' >"$WS/.claude/highness.json"; pass
check 'a list the repository itself brings does not count' "$(stops) $(starts) $(held)" '0 0 1'
allow '["B@x"]'; pass
check 'the person allows that account there: a new worker, in the same workspace' "$(stops) $(starts) $(held)" '1 1 0'
check '...and the chat stays where it was' "$(reopened)" 0
world org-a org-b; allow '["org-b"]'; pass; check 'an organization can be named too' "$(starts)" 1

world org-a org-a '{"autostart": false}'; pass
check 'a worker a person started is left alone' "$(stops) $(starts)" '0 0'
bash "$C" elsewhere AB-1 "$T/old"; check '...asked for by name as well' "$? $(stops)" '1 0'
world org-a org-a; used new 95; pass; check 'no account has room: it waits' "$(stops) $(starts) $(held)" '0 0 1'
world org-a org-a; HI_ORCA_SETTINGS=/none pass; check "Orca's settings cannot be read: nothing is stopped" "$(stops) $(starts) $(held)" '0 0 1'

world org-a org-a; cp "$T/asked.json" "$T/inbox.json"; pass; check 'its question is still open: nothing is stopped' "$(stops) $(starts) $(held)" '0 0 1'
world org-a org-a; echo 'succeeded settled term_w' >"$T/d/ctx_old"; pass; check 'it has reported: nothing is stopped' "$(stops) $(starts)" '0 0'
world org-a org-a; FAKE_BOUND=none pass; check 'no live terminal holds its Run: nothing is stopped' "$(stops) $(starts) $(held)" '0 0 1'
ago() { bash "$C" record AB-1 "{\"$1\": \"$(jq -nr 'now - 600 | todate')\"}"; }
world org-a org-a; ago resumed_at; pass; check 'brought back after a crash ten minutes ago: it goes all the same' "$(stops) $(starts)" '1 1'
check '...and when it moved is written down' "$(fact '.moved_at != null')" true
world org-a org-a; ORCA_TERMINAL_HANDLE=term_other pass; check 'the pass runs in a tab that does not hold the Run: it goes all the same' "$(stops) $(starts)" '1 1'
world org-a org-a; mkdir -p "$T/bare"; jq --arg d "$T/bare" '.result.claude.accounts += [{id: "c", email: "c@x", home: $d, organizationUuid: "org-a"}]' "$T/accounts.json" >"$T/j" && mv "$T/j" "$T/accounts.json"
used bare 10 1; rooms=$(rooms); HI_CLAUDE="$TOP/bin/claude-new" pass; check 'the first account has no hi-crew: the next one is taken' "$rooms|$(starts) $(fact '.account // ""')" 'c@x b@x|1 '
world org-a org-a; ago moved_at; pass; check 'moved ten minutes ago: not to and fro' "$(stops) $(starts) $(held)" '0 0 1'

echo '== onto an account that is not the selected one'
back() { # <old organization> <new one>: the worker stands on the selected account, new, which is spent
  world "$1" "$2"; rm -rf "${T:?}/proc/41" "$T/old/sessions/41.json"; session 41 sid1 term_w "$T/new"
  bash "$C" record AB-1 "{\"orgs\": {\"ctx_old\": \"$2\"}, \"account\": \"\"}"
  used old 10; used new 95; jq --arg d "$T/new" '.config_dir = $d' "$T/state/held/1.json" >"$T/j" && mv "$T/j" "$T/state/held/1.json"; }
back org-a org-b; allow '["a@x"]'; pass
has 'a pane of its own, Claude on that account with the permissions set in Orca' "$(lines)" "CLAUDE_CONFIG_DIR='$T/old' claude --dangerously-skip-permissions"
has '...and the Dispatch goes to that pane' "$(cat "$T/starts" 2>/dev/null)" '--terminal term_c1'
check '...recorded, with whose chat it is' "$(fact '[.account, .orgs.ctx_new1] | join("|")')" "$T/old|org-a"
back org-a org-b; allow '["a@x"]'; FAKE_WRONG=1 pass
check 'Claude came up on another account: no Dispatch, the pane closed' "$(starts) $(grep -c 'terminal close --terminal term_c1' "$T/log")" '0 1'
has '...and the coordinator hears of it' "$(cat "$S/watch/events")" 'it did not start there: crew.sh resume AB-1'

echo '== at the limit of the plan'
limited() { jq -cn '{type: "assistant", isSidechain: false, uuid: "l1", timestamp: "2026-12-14T13:14:12.289Z", apiError: "usage_limit_reached", isApiErrorMessage: true,
  quotaLimits: {resetsAt: 4000000000}, message: {model: "<synthetic>", role: "assistant", content: [{type: "text", text: "limit"}]}}' >>"$T"/old/projects/*/sid1.jsonl; rm -rf "$T/state/held"; }
look() { jq -c '.result.messages = []' "$T/inbox.json" >"$T/j" && mv "$T/j" "$T/inbox.json"; bash "$C" watch >/dev/null 2>&1; }
world org-a org-a; limited; look; check 'before the reset: it goes on where there is room' "$(stops) $(starts)" '1 1'
back org-a org-a; accounts org-a org-a; jq '.result.claude.activeAccountId = "a"' "$T/accounts.json" >"$T/j" && mv "$T/j" "$T/accounts.json"
limited; look; check 'the person selected the free account meanwhile: it goes there' "$(stops) $(starts)" '1 1'
world org-a org-a '{"autostart": false}'; limited; look; check 'one a person started waits for the reset' "$(stops) $(starts)" '0 0'

echo '== lost by accident, the selected account spent'
lost() { back org-a org-a; bash "$C" record AB-1 "$1"; rm -rf "${T:?}/state/held" "$T/proc/41"; echo 'failed process_exited term_w' >"$T/d/ctx_old"
  jq -c '.result.messages = []' "$T/inbox.json" >"$T/j" && mv "$T/j" "$T/inbox.json"; HI_LOST_SETTLE=0 bash "$C" resume-lost >/dev/null 2>&1; }
lost '{"autostart": true}'; check 'one of autostart comes back on the account with room' "$(starts) $(fact .account)" "1 $T/old"
lost '{"autostart": false}'; check 'one a person started waits for the selected account' "$(starts) $(fact '.account // ""')" '0 '

echo '== a ticket not started yet'
start_one() { # <new organization> <list> <flag> [gone: the ticket's repository is not there]: the pass with one ready ticket, AB-2, of the repository in $WS
  world org-a "$1"; bash "$C" close AB-1 >/dev/null 2>&1; rm -rf "$T/state/held"; mkdir -p "$T/root/.claude"; git -C "$T/root" init -q
  echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"; used old 10; used new 95
  jq --arg r "$T/root" --arg c "echo '{\"key\":\"AB-2\",\"title\":\"Second\",\"repo\":\"path:$WS\"}'" --argjson a "$2" --arg t "${TAKE:-}" \
    '.crew.autostart = ({enabled: true, root: $r, candidates: $c} + (if $t != "" then {take: $t} else {} end)) | .repos."acme/app".crew.accounts = $a' "$HIGHNESS_CONFIG" >"$TOP/j" && mv "$TOP/j" "$HIGHNESS_CONFIG"
  bash "$C" trust "path:$WS" --grant >/dev/null 2>&1; mkdir -p "$S/handles"; echo term_coord >"$S/handles/run_a"
  if [ -n "${4:-}" ]; then git -C "$T/root" remote add origin https://forge/acme/app.git 2>/dev/null; sed -i.was "s|path:$WS|path:$T/nowhere|" "$HIGHNESS_CONFIG"; fi
  out=$(bash "$C" autostart $3 2>&1); }
start_one org-a '[]' --dry-run; has 'the selected account is spent, another of its organization is not: it starts there' "$out" 'goes to the account a@x'
printf '#!/bin/sh\necho x >>"%s"\nexec "%s" "$@"\n' "$TOP/listed" "$HI_CLAUDE" >"$TOP/bin/claude-counted"; chmod +x "$TOP/bin/claude-counted"
jq '.crew.autostart |= (.max_active = 9 | .candidates |= . + "; " + (. | gsub("AB-2"; "AB-3")))' "$HIGHNESS_CONFIG" >"$TOP/j" && mv "$TOP/j" "$HIGHNESS_CONFIG"
one=$(HI_CLAUDE="$TOP/bin/claude-counted" bash "$C" autostart --dry-run 2>&1 | grep -c 'goes to the account a@x')
check 'two tickets of one repository: both there, each account asked for its plugins as for one' "$one $(grep -c x "$TOP/listed")" '2 2'
start_one org-a '[]' ''
has '...for real: its pane opened on that account, in a workspace of its own' "$(grep 'terminal create' "$T/log" | tail -1)" "--worktree path:$T/ws2 --keep-open --title ws2 --command CLAUDE_CONFIG_DIR='$T/old' claude --dangerously-skip-permissions"
check '...its Dispatch there, the account in its facts' "$(grep -c -- '--terminal term_c' "$T/starts") $(bash "$C" get --last AB-2 | jq -r '.account')" "1 $T/old"
TAKE='exit 4' start_one org-a '[]' ''; check 'another machine took it first: its pane is closed too' "$(starts) $(grep -c 'terminal close --terminal term_c1' "$T/log")" '1 1'
HI_CLAUDE="$TOP/bin/claude-new" HI_ACCOUNT="$TOP/world/new" start_one org-a '[]' ''; check 'an account without hi-crew: nothing starts there, though the selected one has it' "$(starts)" 0
start_one org-a '[]' --dry-run; jq '.crew.agent = "codex"' "$HIGHNESS_CONFIG" >"$TOP/j" && mv "$TOP/j" "$HIGHNESS_CONFIG"
hasnt 'a worker of another agent is placed on no Claude account' "$(bash "$C" autostart --dry-run 2>&1)" 'goes to the account'
start_one org-b '[]' --dry-run; has 'another organization, no list: not started, and why' "$out" 'crew.accounts allows no other that has'
start_one org-a '[]' --dry-run gone; has 'its repository cannot be found: another account of its organization still does' "$out" 'goes to the account a@x'
start_one org-b '["a@x"]' --dry-run gone; has 'its repository cannot be found: no list is read in its stead' "$out" 'crew.accounts allows no other that has'
start_one org-b '["a@x"]' --dry-run; has '...and with it on the list, there' "$out" 'goes to the account a@x'

echo '== afterwards'
back org-a org-b; allow '["a@x"]'; pass; used old 95; used new 95; pass
check 'over its line there, it is paused there' "$(sed -n 2p "$T/old/highness-hold")" "$(printf 'config_dir\t%s' "$T/old")"
out=$(HI_CREW_SH="$C" bash "$HERE/../lib/account.sh" move --dry-run 2>&1)
hasnt 'a move of the sessions to the selected account leaves it there' "$out" term_c1
back org-a org-a; pass; used old 95; used new 10; jq -n --arg w "$WS" --arg d "$T/old" '{workspace: $w, session: "sid1", config_dir: $d, key: "AB-1", via: "crew"}' >"$T/state/held/1.json"
bash "$HERE/../lib/hold.sh" mark "$T/old" >/dev/null 2>&1; bash "$HERE/../lib/hold.sh" repoint "$T/new" >/dev/null 2>&1; check '...and so does its pause' "$(jq -r .config_dir "$T/state/held/1.json")" "$T/old"
back org-a org-a; pass; used old 95; used new 10; replace; check 'replaced by hand, its account spent: the new one goes where there is room' "$rc $(fact '.account // ""')" '0 '
back org-a org-a; FAKE_KILL=ask pass; check 'cut off while Orca starts it: its account is known all the same' "$(fact .account)" "$T/old"
back org-a org-a; pass; used old 10; rm "$T"/old/sessions/5*; session 51 sid1 term_c1 "$T/new"; echo 'failed process_exited term_c1' >"$T/d/ctx_new1"; again
check 'moved by hand since: resumed where it is' "$rc $(fact '.account // ""')" '0 '
back org-a org-a; pass; used old 10; rm -rf "$T"/proc/*; echo 'failed process_exited term_c1' >"$T/d/ctx_new1"; again
has 'resumed later, in its own pane too, it goes back to the account it was placed on' "$(grep 'terminal send' "$T/log")" "CLAUDE_CONFIG_DIR='$T/old' claude --resume sid1"

[ "$fail" = 0 ] && echo 'place: all passed'
exit $fail
