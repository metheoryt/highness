#!/usr/bin/env bash
# crew.sh autostart (_autostart.sh): the default GitHub and tracker candidates, and the take
# that locks a ticket right after its worker starts.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

# A clone whose own file asks for autostart: a repo with no tracker.
mkdir -p "$T/clone/.claude"; git -C "$T/clone" init -q
jq -n --arg root "$T/root" '{crew: {autostart: {enabled: true, root: $root}}}' >"$T/clone/.claude/highness.json"

# --- default candidates: the root's GitHub issues with the label
reset
git -C "$T/root" init -q && git -C "$T/root" remote add origin git@github.com:acme/widgets.git
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_LOG"
echo '[{"number":6,"title":"A thought","url":"https://github.com/acme/widgets/issues/6","createdAt":"2025-12-01T00:00:00Z","labels":[{"name":"auto"},{"name":"Idea"}]},
       {"number":7,"title":"Seven","url":"https://github.com/acme/widgets/issues/7","createdAt":"2026-01-01T00:00:00Z"}]'
EOF
chmod +x "$T/bin/gh"
jq -n --arg root "$T/root" '{crew: {autostart: {enabled: true, root: $root}}}' >"$HIGHNESS_CONFIG"
rm -f "$T/ghlog"; PATH="$T/bin:$PATH" GH_LOG="$T/ghlog" bash "$C" autostart >/dev/null
check 'default candidates: keyed <repo>-<number>' "$(started_keys)" 'widgets-7 '
check 'default candidates, no tracker set: an idea never starts on its own' "$(started_keys | grep -c widgets-6)" 0
has 'default candidates: gh asked for the label' "$(cat "$T/ghlog")" '--label auto --state open'

# --- with tracker.kind at the root, the default candidates come from the tracker adapter
reset
mkdir -p "$T/root/.claude"
echo '{"tracker": {"kind": "github", "statuses": {"in-progress": "active"}}}' >"$T/root/.claude/highness.json"
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_LOG"
echo '[{"number":8,"title":"Eight","url":"https://github.com/acme/widgets/issues/8","state":"OPEN","labels":[{"name":"auto"}],"createdAt":"2026-01-01T00:00:00Z"},
       {"number":9,"title":"Nine","url":"https://github.com/acme/widgets/issues/9","state":"OPEN","labels":[{"name":"auto"},{"name":"in-progress"}],"createdAt":"2026-01-01T00:00:00Z"}]'
EOF
# No take here (its own section below): this fake gh answers the list to every call.
jq -n --arg root "$T/root" '{crew: {autostart: {enabled: true, root: $root, take: false}}}' >"$HIGHNESS_CONFIG"
rm -f "$T/ghlog"; PATH="$T/bin:$PATH" GH_LOG="$T/ghlog" bash "$C" autostart >/dev/null
check 'tracker candidates: only the ready ones' "$(started_keys)" 'widgets-8 '
has 'tracker candidates: the adapter asked for the label' "$(cat "$T/ghlog")" 'issue list -R acme/widgets --label auto --state open'

# --- the take (highness#40): the ticket is locked right after worker-start, before the worker reads it
# Fake gh for one issue, #8: list answers it with its labels, view with the labels in $GH_LABELS,
# edit keeps the labels it leaves (role labels only: in-progress), comment logs its body.
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_LOG"
labels=$(cat "$GH_LABELS")
case "$1 $2" in
  "issue list") printf '[{"number":8,"title":"Eight","url":"https://github.com/acme/widgets/issues/8","state":"OPEN","labels":%s,"createdAt":"2026-01-01T00:00:00Z"}]\n' "$labels" ;;
  "issue view") printf '{"number":8,"title":"Eight","url":"https://github.com/acme/widgets/issues/8","state":"OPEN","labels":%s,"assignees":%s}\n' "$labels" "${GH_ASSIGNEES:-[]}" ;;
  "api user") echo me ;;
  "issue edit") case "$*" in
      *"--add-label in-progress"*) echo '[{"name":"auto"},{"name":"in-progress"}]' >"$GH_LABELS" ;;
      *"--remove-label in-progress"*) echo '[{"name":"auto"}]' >"$GH_LABELS" ;;
    esac ;;
  "issue comment") [ -z "${GH_COMMENT_FAIL:-}" ] || { echo 'HTTP 502' >&2; exit 1; }
    cat >>"$GH_LOG.comment" ;;
esac
EOF
chmod +x "$T/bin/gh"
echo '{"crew": {"process": "Team process."}, "tracker": {"kind": "github", "statuses": {"in-progress": "active"}}}' >"$T/root/.claude/highness.json"
treset() { reset; rm -f "$T/ghlog" "$T/ghlog.comment" "$T/starts.stop" "$T/took"; echo '[{"name":"auto"}]' >"$T/labels"; }
tcfg() { jq -n --arg root "$T/root" --argjson x "$1" '{crew: {autostart: ({enabled: true, root: $root, max_active: 1} + $x)}}' >"$HIGHNESS_CONFIG"; }
trun() { PATH="$T/bin:$PATH" GH_LOG="$T/ghlog" GH_LABELS="$T/labels" bash "$C" "$@"; }

treset; tcfg '{}'
out=$(trun autostart)
has 'take: the ticket moves to active' "$(cat "$T/ghlog")" 'issue edit 8 -R acme/widgets --add-label in-progress'
check 'take: the lock comment names the workspace by its name and the dispatch' "$(cat "$T/ghlog.comment")" \
  '(agent) hi-crew took this ticket for workspace w1, dispatch ctx_new1.'
check 'take: recorded in the facts' "$(bash "$C" get widgets-8 | jq -r '.taken_by')" default
has 'take: then logged as started' "$out" 'started	widgets-8'
has 'take: the spec says the ticket is already taken' "$(cat "$S/specs/widgets-8.md")" 'The ticket is already taken'
check 'take: the spec drops the take step' "$(grep -c 'Then take it per the team process' "$S/specs/widgets-8.md")" 0
check 'take: the ticket is no longer a candidate anywhere' \
  "$(PATH="$T/bin:$PATH" GH_LOG="$T/ghlog" GH_LABELS="$T/labels" bash "$HERE/../lib/tracker.sh" --root "$T/root" candidates auto)" ''
check 'take: the worker is not stopped' "$([ -f "$T/starts.stop" ] && echo stopped || echo running)" running
out=$(trun take widgets-8)
has 'take again: nothing done' "$out" 'widgets-8 was taken at'
check 'take again: no second lock comment' "$(grep -o 'hi-crew took this ticket' "$T/ghlog.comment" | wc -l | tr -d ' ')" 1

# a failed lock comment: the move is undone, the worker stopped, its facts closed, the coordinator told
treset; tcfg '{}'
out=$(GH_COMMENT_FAIL=1 trun autostart 2>&1)
has 'comment fails: logged as failed' "$out" 'failed	widgets-8	could not take the ticket (the lock comment failed'
has 'comment fails: moved back to the role it had' "$out" 'moved back to todo'
has 'comment fails: the move is undone' "$(tail -1 "$T/ghlog")" 'issue edit 8 -R acme/widgets --remove-label in-progress'
has 'comment fails: its worker is stopped' "$(cat "$T/starts.stop")" 'worker-stop --dispatch ctx_new1'
check 'comment fails: its facts are closed' "$(bash "$C" get widgets-8 >/dev/null 2>&1 && echo open || echo closed)" closed
check 'comment fails: the closed facts say it was never taken' "$(bash "$C" get --any widgets-8 | jq -r '.take_failed != null')" true
has 'comment fails: a watch event for the pulse' "$(cut -f2,5 "$S/watch/events")" 'widgets-8	could not take the ticket'
has 'comment fails: the coordinator hears of it' "$(cat "$T/starts.send")" 'could not take the ticket'
trun autostart >/dev/null 2>&1
check 'comment fails: not retried' "$(starts)" 1

# taken by someone else after the candidates were read: --exclusive refuses it, nothing is moved
treset; tcfg '{}'
bash "$C" record widgets-8 '{"dispatch":"ctx_x","run":"run_aaa111","root":"'"$T/root"'","workspace":"'"$T/ws/w9"'"}'
echo '[{"name":"auto"},{"name":"in-progress"}]' >"$T/labels"
out=$(trun take widgets-8 --exclusive 2>&1); rc=$?
check 'taken elsewhere: exit 2' "$rc" 2
has 'taken elsewhere: says why' "$out" 'no longer ready (role active)'
check 'taken elsewhere: nothing moved or commented' "$(grep -c 'issue edit\|issue comment' "$T/ghlog")" 0

# a manual start (no --exclusive) on the person's own ticket in progress takes it (highness#323)
treset; tcfg '{}'
bash "$C" record widgets-8 '{"dispatch":"ctx_m","run":"run_aaa111","root":"'"$T/root"'","workspace":"'"$T/ws/w9"'"}'
echo '[{"name":"in-progress"}]' >"$T/labels"
out=$(GH_ASSIGNEES='[{"login":"me"}]' trun take widgets-8 2>&1); rc=$?
check 'own, in progress: taken' "$rc" 0
check 'own, in progress: the lock comment' "$(cat "$T/ghlog.comment")" \
  '(agent) hi-crew took this ticket for workspace w9, dispatch ctx_m.'
check 'own, in progress: its worker runs' "$([ -f "$T/starts.stop" ] && echo stopped || echo running)" running
# ... and one in progress under someone else is refused, nothing moved or commented
treset; tcfg '{}'
bash "$C" record widgets-8 '{"dispatch":"ctx_m","run":"run_aaa111","root":"'"$T/root"'","workspace":"'"$T/ws/w9"'"}'
echo '[{"name":"in-progress"}]' >"$T/labels"
out=$(GH_ASSIGNEES='[{"login":"bob"}]' trun take widgets-8 2>&1); rc=$?
check 'theirs, in progress: exit 2' "$rc" 2
has 'theirs, in progress: says whose' "$out" 'in progress under bob'
hasnt 'theirs, in progress: no autostart wording' "$out" 'candidates'
check 'theirs, in progress: nothing moved or commented' "$(grep -c 'issue edit\|issue comment' "$T/ghlog")" 0
# take --check: the same answer before any worker starts, with no facts
treset; tcfg '{}'
echo '[{"name":"in-progress"}]' >"$T/labels"
out=$(cd "$T/root" && GH_ASSIGNEES='[{"login":"bob"}]' trun take --check widgets-8 2>&1); rc=$?
check 'check, theirs: exit 2' "$rc" 2
has 'check, theirs: says whose' "$out" 'in progress under bob'
check 'check, theirs: nothing moved or commented' "$(cat "$T/ghlog" 2>/dev/null | grep -c 'issue edit\|issue comment')" 0
(cd "$T/root" && GH_ASSIGNEES='[{"login":"me"}]' trun take --check widgets-8 >/dev/null 2>&1)
check 'check, own: exit 0' "$?" 0
echo '[{"name":"auto"}]' >"$T/labels"
(cd "$T/root" && GH_ASSIGNEES='[{"login":"bob"}]' trun take --check widgets-8 >/dev/null 2>&1)
check 'check, assigned but not started: exit 0' "$?" 0
check 'check, no tracker: exit 0' "$(trun take --check X-1 "$T/clone" >/dev/null 2>&1; echo $?)" 0

# a stop Orca cannot confirm keeps the facts open
treset; tcfg '{}'
out=$(GH_COMMENT_FAIL=1 FAKE_STOP_FAIL=1 trun autostart 2>&1)
check 'stop unconfirmed: the facts stay open' "$(bash "$C" get widgets-8 >/dev/null 2>&1 && echo open || echo closed)" open
has 'stop unconfirmed: the event says so' "$(cat "$S/watch/events")" 'stopping its worker was not confirmed'

# the person's own take command, its placeholders shell-quoted; a failing one fails the take
treset; tcfg '{"take": "printf \"%s|%s|%s|%s\\n\" {{KEY}} {{DISPATCH}} {{WORKSPACE}} {{MARKER}} >\"'"$T"'/took\""}'
trun autostart >/dev/null
check 'custom take: run with the placeholders' "$(cat "$T/took")" \
  "widgets-8|ctx_new1|$T/ws/w1|(agent) hi-crew took this ticket for workspace w1, dispatch ctx_new1."
check 'custom take: the tracker is not moved' "$(grep -c 'issue edit' "$T/ghlog")" 0
check 'custom take: recorded' "$(bash "$C" get widgets-8 | jq -r '.taken_by')" custom
# with a tracker at the root, a manual start on someone else's ticket is refused before the command;
# the person's own still goes to the command, which decides (it is never bypassed)
treset; tcfg '{"take": "printf \"%s\\n\" {{KEY}} >\"'"$T"'/took\""}'
bash "$C" record widgets-8 '{"dispatch":"ctx_m","run":"run_aaa111","root":"'"$T/root"'","workspace":"'"$T/ws/w9"'"}'
echo '[{"name":"in-progress"}]' >"$T/labels"
GH_ASSIGNEES='[{"login":"me"}]' trun take widgets-8 >/dev/null
check 'custom take, own ticket in progress: the command runs' "$(cat "$T/took" 2>/dev/null)" widgets-8
treset; tcfg '{"take": "printf \"%s\\n\" {{KEY}} >\"'"$T"'/took\""}'
bash "$C" record widgets-8 '{"dispatch":"ctx_m","run":"run_aaa111","root":"'"$T/root"'","workspace":"'"$T/ws/w9"'"}'
echo '[{"name":"in-progress"}]' >"$T/labels"
out=$(GH_ASSIGNEES='[{"login":"bob"}]' trun take widgets-8 2>&1); rc=$?
check 'custom take, theirs: exit 2' "$rc" 2
has 'custom take, theirs: says whose' "$out" 'in progress under bob'
check 'custom take, theirs: the command is not run' "$([ -f "$T/took" ] && echo ran || echo no)" no
# Another coordinator root (a manual start there): the command is not its own, and no tracker there.
mkdir -p "$T/other/.claude"; git -C "$T/other" init -q
echo '{"crew": {"process": "Other process."}}' >"$T/other/.claude/highness.json"
check 'custom take: not for another root' "$(trun take --configured "$T/other" && echo yes || echo no)" no
trun spec --key O-1 --title O --root "$T/other" >/dev/null
check 'custom take: another root'"'"'s spec keeps the worker'"'"'s take step' \
  "$(grep -c 'Then take it per the team process' "$S/specs/O-1.md")" 1
treset; tcfg '{"take": "exit 4"}'
has 'custom take fails: logged' "$(trun autostart 2>&1)" 'crew.autostart.take exited 4'
has 'custom take fails: its worker is stopped' "$(cat "$T/starts.stop")" 'worker-stop --dispatch ctx_new1'

# a repo file cannot set the take command (it runs shell); false turns the default off
treset; tcfg '{}'
echo '{"crew": {"process": "Team process.", "autostart": {"take": "touch '"$T"'/took"}}, "tracker": {"kind": "github", "statuses": {"in-progress": "active"}}}' >"$T/root/.claude/highness.json"
trun autostart >/dev/null
check 'a repo file: its take command is not run' "$([ -f "$T/took" ] && echo ran || echo no)" no
has 'a repo file: the default take runs' "$(cat "$T/ghlog")" 'issue edit 8'
treset; tcfg '{"take": false}'
trun autostart >/dev/null
check 'take false: no move' "$(grep -c 'issue edit\|issue comment' "$T/ghlog")" 0
check 'take false: not recorded' "$(bash "$C" get widgets-8 | jq -r '.taken // "none"')" none
grep -q 'Then take it per the team process' "$S/specs/widgets-8.md" && ok 'take false: the worker takes it' || no 'take false: the worker takes it'
check 'take --configured: off' "$(trun take --configured "$T/root" && echo yes || echo no)" no
tcfg '{}'
check 'take --configured: the default' "$(trun take --configured "$T/root" && echo yes || echo no)" yes
check 'take --configured: no tracker, no take' "$(trun take --configured "$T/clone" && echo yes || echo no)" no
rm -f "$T/root/.claude/highness.json"

exit $fail
