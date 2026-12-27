#!/usr/bin/env bash
# crew.sh resume <KEY> --replace, and which chat a resume may reopen (lib/replace.sh, highness#544):
# the account moved to another organization, so the old worker is stopped for certain and a new one
# starts in its workspace, or nothing starts. Against a fake Orca whose panes run fake sessions.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_replace.sh"

echo '== replaced'
fresh; mkdir -p "$T/state/held"; echo "{\"workspace\":\"$WS\",\"session\":\"sid1\",\"config_dir\":\"$T/old\",\"via\":\"wt\"}" >"$T/state/held/1.json"
replace
check 'the old one stopped, one new one' "$rc $(stops) $(starts)" '0 1 1'
has 'started in the workspace' "$(cat "$T/starts" 2>/dev/null)" "--worktree path:$WS --keep-open"
check 'recorded: the new Dispatch, the old one kept, the same PR' "$(fact '[.dispatch, (.resumed | join(",")), .pr] | join("|")')" 'ctx_new1|ctx_old|https://forge/pr/1'
check 'the new chat is of the new organization, the old one of none' "$(fact '.orgs | tojson')" '{"ctx_old":"","ctx_new1":"org-b"}'
check 'the old chat was not reopened' "$(reopened)" 0
b=$(cat "$T/spec" 2>/dev/null)
has 'brief: what is pushed' "$b" '- Pushed: `origin/feat`, up to '
has 'brief: the pushed commit' "$b" 'first part'
has 'brief: what is not pushed' "$b" "- Committed, not pushed (1):
  - $(git -C "$WS" log -1 --format='%h %s')"
has 'brief: what is not committed' "$b" '?? half-done.txt'
has 'brief: what is left' "$b" '- Left: '
has 'brief: what only the chat held is gone' "$b" 'What only that chat held is gone'
has 'brief: the PR' "$b" 'https://forge/pr/1'
has 'brief: the question it had open' "$b" '- It asked: A or B?'
has 'brief: the spec, whole' "$b" 'THE SPEC'
check 'the budget pause of the old session is forgotten' "$(ls "$T/state/held")" ''

echo '== the new worker lost before it read its brief: still not the old chat'
echo 'failed process_exited term_x' >"$T/d/ctx_new1"; again
check 'another new worker' "$rc $(starts) $(reopened)" '0 2 0'

echo '== refused before anything is stopped'
fresh; session 41 sid1 term_w "$T/old" busy; replace; refused 'mid-turn' 'not idle'
fresh; session 42 mine term_me "$T/new"; replace; refused 'another session in the workspace' 'still runs in'
fresh; echo '{"state":"closed"}' >"$T/prstate"; replace; refused 'its PR is closed' 'closed'
fresh; rm "$S/specs/AB-1.md"; replace; refused 'no spec' 'no spec copy'
fresh; FAKE_HOLDER=term_far FAKE_BOUND=nobody replace; refused 'its Run moved on, and that session is not known here' 'another session'
fresh; printf ' Is this a project you created or one you trust?\n enter to confirm · esc to cancel\n' >"$T/scr.term_w"; replace
refused 'a question of the person in its pane' 'folder-trust'

echo '== its PR merged before it reported: its checks are still owed (highness#566)'
fresh; echo '{"state":"merged"}' >"$T/prstate"; replace; check 'replaced' "$rc $(starts)" '0 1'; has 'brief: only what comes after a merge' "$(cat "$T/spec" 2>/dev/null)" 'is merged: open no second one'

echo '== an unclear stop starts nothing'
fresh; FAKE_STOP=unknown replace
check 'Orca did not confirm it' "$rc $(starts) $(fact '.starting // "free"')" '2 0 free'; has 'says so' "$out" 'not certain'
fresh; FAKE_STOP=attached FAKE_STUCK=1 replace
check 'the session outlives its pane' "$rc $(starts)" '2 0'; has 'says what runs' "$out" 'still runs in'
again; check 'nor does a resume beside it' "$rc $(starts) $(reopened)" '2 0 0'
watch; check 'nor the watch' "$(starts)" 0
gone; again; check 'once it is gone, resume starts the new one' "$rc $(starts) $(reopened)" '0 1 0'

echo '== a worker resumed in its pane before: its terminal outlives the stop, and is closed'
fresh; FAKE_STOP=attached replace
check 'closed, then one new worker' "$rc $(grep -c 'terminal close --terminal term_w' "$T/log") $(starts)" '0 1 1'

echo '== on the account question: stopped, never answered'
fresh; printf 'This session belongs to another account\nenter to confirm · esc to exit\n' >"$T/scr.term_w"; session 41 sid1 term_w "$T/old" waiting; replace
check 'replaced, nothing typed' "$rc $(starts) $(grep -c 'terminal send' "$T/log")" '0 1 0'

echo '== its Run is held by another live session: spoken for from there'
fresh; echo term_far >"$S/handles/run_a"; FAKE_HOLDER=term_far replace
has 'from that terminal' "$(cat "$T/starts" 2>/dev/null)" '--from term_far'

echo '== cut off'
fresh; export FAKE_KILL=stop; replace; check 'before the stop: nothing started' "$(starts)" 0
unset FAKE_KILL; watch; again; check 'the old one still runs: nothing beside it' "$(starts) $(reopened)" '0 0'
replace; check 'the same command finishes' "$rc $(starts)" '0 1'
fresh; export FAKE_KILL=stopped; replace; check 'after the stop: nothing started yet' "$(starts)" 0; never_two 'after the stop'
fresh; export FAKE_KILL=ask; replace; check 'before the start: nothing started yet' "$(starts)" 0; never_two 'before the start'
fresh; FAKE_FAIL=1 replace; check 'the start refused: said' "$rc" 2; never_two 'the start refused'

echo '== which chat a resume reopens'
lost() { echo 'failed process_exited term_w' >"$T/d/ctx_old"; gone; }
fresh; lost; again; check 'another organization: a new worker' "$rc $(starts) $(reopened)" '0 1 0'
fresh; lost; echo '{"ok":true,"result":{"messages":[]}}' >"$T/inbox.json"; watch; check 'the watch: the same' "$(starts) $(reopened)" '1 0'
fresh '{"orgs":null}'; lost; again; check 'not recorded: another one' "$(starts) $(reopened)" '1 0'
fresh; accounts org-a org-a; lost; again; check 'the same organization: its own chat' "$(reopened)" 1
fresh; accounts '' ''; lost; again; check 'not known now: another one' "$(starts) $(reopened)" '1 0'
fresh "$(jq -nc --arg d "dir:$T/new" '{orgs: {ctx_old: $d}}')"; accounts '' ''; lost; again
check 'Orca names no organization, the same account: its own chat' "$(reopened)" 1

echo '== a follow-up round is the same chat, so the same organization'
round() { echo '{"type":"user","message":{"content":"x --dispatch-id ctx_fu"}}' >>"$(ls "$T"/old/projects/*/sid1.jsonl)"; echo "failed process_exited term_w" >"$T/d/ctx_fu"; echo "succeeded settled term_w" >"$T/d/ctx_old"; gone; }
fresh; accounts org-a org-a; bash "$C" record AB-1 '{"dispatch":"ctx_fu"}'
check 'recorded with it' "$(fact '.orgs | tojson')" '{"ctx_old":"org-a","ctx_fu":"org-a"}'
round; again; check 'lost, the same organization: its own chat' "$(reopened)" 1
fresh; bash "$C" record AB-1 '{"dispatch":"ctx_fu"}'; round; again; check 'lost, another organization: a new worker' "$(starts) $(reopened)" '1 0'
fresh; accounts org-a org-a; round; again; check 'a round no one recorded: its own chat' "$(reopened)" 1
fresh; round; again; check 'a round no one recorded, another organization: a new worker' "$(starts) $(reopened)" '1 0'
fresh '{"orgs":null}'; bash "$C" record AB-1 '{"dispatch":"ctx_fu"}'; check 'not known before: not known now' "$(fact '.orgs | tojson')" null

echo '== worker-at'
at() { bash "$C" worker-at "$@" 2>/dev/null | tr '\t\n' '  '; echo "${PIPESTATUS[0]}"; }
fresh
check 'by its pane' "$(at term_w sidX)" 'AB-1 live other 0'
check 'by its chat, in another pane' "$(at term_z sid1 "$WS")" 'AB-1 live other 0'
accounts org-a org-a; check 'its chat is of the selected organization' "$(at term_w sid1)" 'AB-1 live same 0'; accounts org-a org-b
check 'a session of the person in its workspace is no worker' "$(at term_me mine "$WS")" 1
check 'nor one elsewhere' "$(at term_me mine /elsewhere)" 1
echo 'succeeded settled term_w' >"$T/d/ctx_old"; check 'one that reported' "$(at term_w sid1)" 'AB-1 done other 0'

echo '== the whole way: account.sh move'
A="$HERE/../lib/account.sh"
move() { m=$(bash "$A" move "$@" 2>/dev/null | cut -f1,2 | tr '\t\n' ' ,'); }
fresh; session 50 coord term_coord "$T/old" idle /far; move --dry-run
check 'dry-run: the worker first, the other asked about' "$m" 'would-replace term_w,ask term_coord,'
check 'dry-run: nothing done' "$(stops) $(starts)" '0 0'
move --wait 0
check 'move: replaced, asked' "$m" 'replaced term_w,ask term_coord,'
check 'one worker, nothing typed anywhere' "$(stops) $(starts) $(grep -c 'terminal send' "$T/log")" '1 1 0'
fresh; accounts org-a org-a; move --dry-run
check 'one organization: the worker moves with its chat' "$m" 'would-move term_w,'
exit $fail
