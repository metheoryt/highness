#!/usr/bin/env bash
# crew.sh branch and workspace: the worker's branch from the team's crew.branch template, and
# autostart creating the workspace on that branch before it starts the worker — against a fake Orca.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_ACCOUNT="$T/acct" HI_ORCA_PROFILES="$T/profiles"
export HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/live.json"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
lacks() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# Every profile loads hi-crew at user scope (autostart asks before a start, highness#347).
printf '#!/bin/sh\necho %s\n' "'[{\"id\":\"hi-crew@highness\",\"scope\":\"user\",\"enabled\":true}]'" >"$T/claude"
chmod +x "$T/claude"; export HI_CLAUDE="$T/claude"

# The team's file at the coordinator root; the person's own file holds crew.owner.
mkdir -p "$T/root/.claude" "$T/acct" "$T/ws"; git -C "$T/root" init -q
team() { jq -n --arg b "$1" '{crew: {branch: $b}}' >"$T/root/.claude/highness.json"; }
b() { bash "$C" branch --root "$T/root" "$@" 2>"$T/err"; }

# --- unset: today's behaviour
echo '{}' >"$T/root/.claude/highness.json"; echo '{}' >"$HIGHNESS_CONFIG"
out=$(b --key AB-1 --title 'Fix it'); rc=$?
check 'unset: exit 1, nothing printed' "$rc [$out]" '1 []'

# --- placeholders
team '{{TYPE}}/{{KEY}}-{{SLUG}}'
check 'KEY, SLUG from the title, TYPE defaults to feat' "$(b --key AB-1 --title 'Fix the Login: page!')" 'feat/AB-1-fix-the-login-page'
check 'TYPE given' "$(b --key AB-1 --title 'Fix it' --type fix)" 'fix/AB-1-fix-it'
check 'SLUG given wins over the title' "$(b --key AB-1 --title 'Fix it' --slug 'Short Name')" 'feat/AB-1-short-name'
check 'slug: at most 5 words' "$(b --key AB-1 --title 'one two three four five six seven')" 'feat/AB-1-one-two-three-four-five'
check 'slug: at most 40 characters, no trailing dash' \
  "$(b --key AB-1 --title 'abcdefghijklmnopqrstuvwxyz abcdefghijklmnopqrstuvwxyz')" 'feat/AB-1-abcdefghijklmnopqrstuvwxyz-abcdefghijklm'
check 'slug: no ASCII words gives work' "$(b --key AB-1 --title 'Починить вход')" 'feat/AB-1-work'
team '{{TYPE}}/{{OWNER}}/{{KEY}}-{{SLUG}}'
out=$(b --key AB-1 --title 'Fix it'); rc=$?
check 'OWNER with no crew.owner: exit 2' "$rc [$out]" '2 []'
has 'OWNER with no crew.owner: says what to set' "$(cat "$T/err")" 'set crew.owner'
echo '{"crew":{"owner":"sam"}}' >"$HIGHNESS_CONFIG"
check 'OWNER from the person'"'"'s file' "$(b --key AB-1 --title 'Fix it' --type chore)" 'chore/sam/AB-1-fix-it'
team '{{KEY}}-{{TICKET}}'
out=$(b --key AB-1 --title 'Fix it'); rc=$?
check 'an unknown placeholder: exit 2' "$rc [$out]" '2 []'
team '{{KEY}}..{{SLUG}}'
out=$(b --key AB-1 --title 'Fix it'); rc=$?
check 'a name git refuses: exit 2' "$rc [$out]" '2 []'
out=$(b --key 'a b' --title 'Fix it'); rc=$?
check 'a bad key: exit 2' "$rc" 2

# --- --repo: the forge's branch rules (highness#213). Fake gh: rules/branches answers
# FAKE_RULES, rulesets/<id> answers FAKE_RULESET; FAKE_GH_FAIL fails every call, as gh does for a
# repo with no GitHub remote. Each call is logged.
mkdir -p "$T/bin"
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_GH_LOG"
[ -z "${FAKE_GH_FAIL:-}" ] || { echo 'none of the git remotes point to a known GitHub host' >&2; exit 1; }
case "$2" in
  */rules/branches/*) printf '%s\n' "${FAKE_RULES:-[]}" ;;
  */rulesets/*) printf '%s\n' "${FAKE_RULESET:-{\}}" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" FAKE_GH_LOG="$T/gh.log"
team '{{TYPE}}/{{KEY}}-{{SLUG}}'
CREATION='[{"type":"creation","ruleset_id":7},{"type":"non_fast_forward","ruleset_id":8}]'
ruleset() { jq -nc --arg b "$1" '{id: 7, name: "branch naming", enforcement: "active", current_user_can_bypass: $b,
  conditions: {ref_name: {include: ["~ALL"], exclude: ["refs/heads/task/**", "refs/heads/bug/**"]}}}'; }

rm -f "$T/gh.log"
out=$(b --key AB-1 --title 'Fix it'); rc=$?
check 'no --repo: no forge call' "$rc $out $([ -f "$T/gh.log" ] && echo called || echo none)" '0 feat/AB-1-fix-it none'
out=$(b --key AB-1 --title 'Fix it' --repo "path:$T/root"); rc=$?
check 'no creation rule: the name' "$rc $out" '0 feat/AB-1-fix-it'
has 'asks rules/branches for the name, slash kept' "$(cat "$T/gh.log")" 'api repos/{owner}/{repo}/rules/branches/feat/AB-1-fix-it'
out=$(FAKE_RULES=$CREATION FAKE_RULESET=$(ruleset never) b --key AB-1 --title 'Fix it' --repo "path:$T/root"); rc=$?
check 'a creation rule the person cannot bypass: exit 2, no name' "$rc [$out]" '2 []'
has 'refused: says which name and why' "$(cat "$T/err")" "the forge refuses to create 'feat/AB-1-fix-it' (from crew.branch '{{TYPE}}/{{KEY}}-{{SLUG}}'): ruleset \"branch naming\""
has 'refused: quotes the patterns' "$(cat "$T/err")" 'exclude: refs/heads/task/**, refs/heads/bug/**'
has 'refused: says what to set' "$(cat "$T/err")" 'set crew.branch to a name it accepts'
for by in always exempt; do
  out=$(FAKE_RULES=$CREATION FAKE_RULESET=$(ruleset $by) b --key AB-1 --title 'Fix it' --repo "path:$T/root"); rc=$?
  check "bypass $by: the name" "$rc $out" '0 feat/AB-1-fix-it'
done
out=$(FAKE_RULES=$CREATION FAKE_RULESET='{"name":"x"}' b --key AB-1 --title 'Fix it' --repo "path:$T/root"); rc=$?
check 'bypass unknown: refused' "$rc" 2
out=$(FAKE_GH_FAIL=1 b --key AB-1 --title 'Fix it' --repo "path:$T/root"); rc=$?
check 'gh fails (another forge, no network): the name, nothing said' "$rc $out [$(cat "$T/err")]" '0 feat/AB-1-fix-it []'
out=$(FAKE_RULES='{"message":"Not Found"}' b --key AB-1 --title 'Fix it' --repo "path:$T/root"); rc=$?
check 'an answer that is not a rule list: the name' "$rc $out" '0 feat/AB-1-fix-it'
echo '{}' >"$T/root/.claude/highness.json"
out=$(FAKE_RULES=$CREATION FAKE_RULESET=$(ruleset never) b --key AB-1 --title 'Fix it' --repo "path:$T/root"); rc=$?
check 'unset crew.branch: exit 1, as before' "$rc [$out]" '1 []'
echo '{}' >"$HIGHNESS_CONFIG"

# --- {{TYPE}} from the tracker's issue type (highness#184). Fake curl answers as Jira with the type
# in $T/jtype (empty: an issue with no type); FAKE_JIRA_FAIL makes it a 500. Each URL is logged.
mkcurl() {
cat >"$T/bin/curl" <<'EOS'
#!/bin/sh
cat >/dev/null
for a in "$@"; do case "$a" in http*) printf '%s\n' "$a" >>"$FAKE_CURL_LOG" ;; esac; done
[ -z "${FAKE_JIRA_FAIL:-}" ] || { printf '{"errorMessages":["boom"]}\n500'; exit 0; }
jq -cj --arg t "$(cat "$FAKE_JTYPE")" '{key: "AB-7", fields: {summary: "Fix the login", status: {name: "To Do"},
  assignee: null, issuetype: (if $t == "" then null else {name: $t} end)}}'  -n </dev/null
printf '\n200'
EOS
chmod +x "$T/bin/curl"
}
mkcurl
export FAKE_CURL_LOG="$T/curl.log" FAKE_JTYPE="$T/jtype" HI_TEST_TOKEN=tok
CRED='{"trackers": {"example.atlassian.net": {"email": "a@b", "token_env": "HI_TEST_TOKEN"}}}'
echo "$CRED" >"$HIGHNESS_CONFIG"
jteam() { # <template> <types json, or null for none>
  jq -n --arg b "$1" --argjson t "$2" '{crew: {branch: $b}, tracker: ({kind: "jira", base_url: "https://example.atlassian.net"}
    + (if $t == null then {} else {types: $t} end))}' >"$T/root/.claude/highness.json"; }
TYPES='{"Task": "task", "Bug": "bug"}'
calls() { if [ -f "$T/curl.log" ]; then echo called; else echo none; fi; }
typed() { rm -f "$T/curl.log"; printf '%s' "$1" >"$T/jtype"; shift; out=$(b --key AB-7 --title 'Fix it' "$@"); rc=$?; }

jteam '{{TYPE}}/{{KEY}}' "$TYPES"
typed Task --type fix
check 'the tracker type, mapped, beats --type' "$rc $out [$(cat "$T/err")]" '0 task/AB-7 []'
has 'the read asks Jira for the issue type' "$(cat "$T/curl.log")" 'issuetype'
typed BUG
check 'the type name matches ignoring case' "$rc $out" '0 bug/AB-7'
typed '' --type fix
check 'no type on the ticket: --type' "$rc $out" '0 fix/AB-7'
typed ''
check 'no type, no --type: feat' "$rc $out" '0 feat/AB-7'
FAKE_JIRA_FAIL=1 typed Task --type fix
check 'the read fails: --type' "$rc $out" '0 fix/AB-7'
has 'the read fails: says so' "$(cat "$T/err")" "the tracker's read of AB-7 failed"
typed Story --type fix
check 'a type the map does not name: exit 2, no guess' "$rc [$out]" '2 []'
has 'unmapped: names the type and the key to set' "$(cat "$T/err")" "'Story'"
has 'unmapped: names the key' "$(cat "$T/err")" 'tracker.types'
jteam '{{TYPE}}/{{KEY}}' '["task"]'
typed Task
check 'a map that is not an object: exit 2' "$rc [$out]" '2 []'
jteam '{{TYPE}}/{{KEY}}' null
typed Task --type fix
check 'no map: --type, the tracker is not asked' "$rc $out $(calls)" '0 fix/AB-7 none'
jteam '{{KEY}}' "$TYPES"
typed Task
check 'a template without TYPE: the tracker is not asked' "$rc $out $(calls)" '0 AB-7 none'
rm -f "$T/bin/curl"
echo '{}' >"$HIGHNESS_CONFIG"

# --- autostart: with crew.branch set, the workspace is created on the branch, then the worker
# starts in it. Fake Orca: worktree create checks out the branch in a new repo (with a -2 suffix
# when FAKE_TAKEN is set, as Orca does for a taken name); worker-start answers a receipt.
mkdir -p "$T/bin"
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "worktree create")
    printf '%s\n' "$*" >>"$FAKE_LOG.create"
    [ -z "${FAKE_CREATE_FAIL:-}" ] || { echo '{"ok":false,"error":{"message":"branch exists"}}'; exit 1; }
    br=''; prev=''
    for a in "$@"; do [ "$prev" = --branch ] && br=$a; prev=$a; done
    [ -z "${FAKE_TAKEN:-}" ] || br="$br-2"
    d="$FAKE_WS/c$(wc -l <"$FAKE_LOG.create" | tr -d ' ')"
    git init -q "$d" && git -C "$d" symbolic-ref HEAD "refs/heads/$br"
    # FAKE_SETUP=<seconds>|gate: Orca writes a runner and starts it, as its Setup terminal does; gate: it runs
    # until the test makes <runner>.go (released), so no case hangs on how fast the box is. later: it is written, and not begun yet.
    [ -z "${FAKE_YAML:-}" ] || printf 'setupAgentStartupPolicy: "wait-for-setup"\n' >"$d/orca.yaml"
    if [ -n "${FAKE_SETUP:-}" ]; then
      mkdir -p "$d/.git/orca"; r="$d/.git/orca/setup-runner.sh"
      if [ "$FAKE_SETUP" = gate ]; then echo 'i=0; until [ -e "$0.go" ] || [ ! -e "$0" ] || [ $i -ge 3000 ]; do sleep 0.1; i=$((i + 1)); done' >"$r"; else echo "sleep $FAKE_SETUP" >"$r"; fi
      [ "$FAKE_SETUP" = later ] || echo "$d/.git/orca/setup-runner.sh" >"$FAKE_WS/typed"
      [ "$FAKE_SETUP" = 0 ] || [ "$FAKE_SETUP" = later ] || (nohup bash "$d/.git/orca/setup-runner.sh" >/dev/null 2>&1 &)
    fi
    printf '{"ok":true,"result":{"worktree":{"path":"%s","branch":"refs/heads/%s"}}}\n' "$d" "$br" ;;
  "repo show")
    printf '{"ok":true,"result":{"repo":{"hookSettings":{"setupAgentStartupPolicy":"%s"}}}}\n' "${FAKE_POLICY:-start-immediately}" ;;
  "terminal list") echo '{"ok":true,"result":{"terminals":[{"handle":"term_setup"}]}}' ;;
  "terminal read")
    jq -n --arg l "$(cat "$FAKE_WS/typed" 2>/dev/null)" '{ok: true, result: {terminal: {tail: ["$ bash \($l)", ""]}}}' ;;
  "orchestration worker-start")
    printf '%s\n' "$*" >>"$FAKE_LOG"
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"message":"no such terminal"}}'; exit 1; }
    printf '{"ok":true,"result":{"dispatchId":"ctx_1","taskId":"task_1","runId":"run_aaa111","state":"ready","workspace":"repo1::/elsewhere"}}\n' ;;
  "orchestration send") echo '{"ok":true}' ;;
  "orchestration run-current") echo '{"ok":true,"result":{"runId":"run_aaa111"}}' ;;
  "account list") echo '{"ok":true,"result":{"activeAccountId":null,"accounts":[]}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$T/bin/fakeorca"
export ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_LOG="$T/starts" FAKE_WS="$T/ws"
jq -n --argjson now "$(date +%s)" 'def iso: todate | sub("Z$"; ".214621+00:00");
  {five_hour: {utilization: 20, resets_at: ($now + 14400 | iso)}, seven_day: {utilization: 20, resets_at: ($now + 518400 | iso)}}' >"$T/live.json"
echo '{"key":"AB-7","title":"Fix the login","url":"https://t/AB-7","created":"2026-01-01","type":"fix"}' >"$T/cands"
S="$T/state/crew"
reset() { rm -rf "$S" "$T/state/register" "$T/state/log.jsonl" "$T/starts" "$T/starts.create"; mkdir -p "$S/handles"; echo term_1 >"$S/handles/run_aaa111"; }
jq -n --arg root "$T/root" --arg cmd "cat '$T/cands'" \
  '{crew: {owner: "sam", autostart: {enabled: true, root: $root, candidates: $cmd, max_active: 2}}}' >"$HIGHNESS_CONFIG"

team '{{TYPE}}/{{OWNER}}/{{KEY}}-{{SLUG}}'
reset
has 'dry run: names the branch' "$(bash "$C" autostart --dry-run)" 'as fix/sam/AB-7-fix-the-login'
out=$(bash "$C" autostart)
create=$(cat "$T/starts.create" 2>/dev/null); start=$(cat "$T/starts" 2>/dev/null)
has 'create: on the rendered branch, a top-level workspace from the base' "$create" \
  "--repo path:$T/root --name AB-7 --branch fix/sam/AB-7-fix-the-login --base-branch origin/main --no-parent"
has 'start: in the created workspace, kept open' "$start" "--worktree path:$T/ws/c1 --keep-open"
lacks 'start: no creation flags' "$start" '--base-branch'
check 'facts: the created workspace and its branch' "$(bash "$C" get AB-7 | jq -r '.workspace + " " + .branch')" "$T/ws/c1 fix/sam/AB-7-fix-the-login"
has 'one log line per start' "$out" "started	AB-7	$T/ws/c1"

reset
FAKE_TAKEN=1 bash "$C" autostart >/dev/null
check 'a taken name: the facts hold the branch Orca gave' "$(bash "$C" get AB-7 | jq -r .branch)" 'fix/sam/AB-7-fix-the-login-2'

reset
out=$(FAKE_CREATE_FAIL=1 bash "$C" autostart)
has 'failed create: logged with the reason' "$out" 'failed	AB-7	workspace: orca worktree create failed: branch exists'
check 'failed create: no worker started, no facts' "$([ -f "$T/starts" ] && echo started || echo none) $(bash "$C" get AB-7 >/dev/null 2>&1 && echo facts || echo none)" 'none none'

reset
team '{{KEY}}-{{NOPE}}'
out=$(bash "$C" autostart)
has 'a broken template: logged, nothing created' "$out" 'failed	AB-7	branch: crew.branch'
check 'a broken template: no workspace' "$([ -f "$T/starts.create" ] && echo created || echo none)" none

reset
echo '{}' >"$T/root/.claude/highness.json"
bash "$C" autostart >/dev/null
check 'unset: no worktree create' "$([ -f "$T/starts.create" ] && echo created || echo none)" none
has 'unset: worker-start creates the workspace, as before' "$(cat "$T/starts")" "--worktree new-top-level --repo path:$T/root --name AB-7 --base-branch origin/main"

# autostart takes the tracker's type over the candidate's, and a failed read leaves a clean name.
cp "$HIGHNESS_CONFIG" "$T/user.keep"
jq --argjson c "$CRED" '. + $c | .crew.autostart.take = "off"' "$T/user.keep" >"$HIGHNESS_CONFIG"
mkcurl
jteam '{{TYPE}}/{{KEY}}' "$TYPES"; printf Task >"$T/jtype"
reset; rm -rf "$T/ws"/c*
bash "$C" autostart >/dev/null
has 'autostart: the branch takes the tracker type' "$(cat "$T/starts.create")" '--branch task/AB-7 '
reset; rm -rf "$T/ws"/c*
out=$(FAKE_JIRA_FAIL=1 bash "$C" autostart)
has "autostart, the read fails: the candidate's type, a clean name" "$(cat "$T/starts.create")" '--branch fix/AB-7 '
has 'autostart, the read fails: logged' "$out" "the tracker's read of AB-7 failed"
rm -f "$T/bin/curl"; cp "$T/user.keep" "$HIGHNESS_CONFIG"

# --- workspace in a wait-for-setup repo: Orca reports nothing for a plain create, so workspace
# waits for the runner it wrote to stop running. Real runner processes, a fake Orca around them.
export HI_CREW_SETUP_POLL=0.2
released() { : >"$runner.go"; local i=0; while [ "$(running)" = running ] && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done; }
ws() { rm -rf "$T/ws"/c* "$T/ws/typed" "$T/starts.create"; bash "$C" workspace --repo path:"$T/root" --name AB-8 --branch feat/AB-8 --base origin/main "$@" 2>"$T/err"; }
runner="$T/ws/c1/.git/orca/setup-runner.sh"
running() { ps -A -o args= | grep -F "$runner" | grep -Fv 'grep -F' >/dev/null && echo running || echo done; }

out=$(FAKE_POLICY=wait-for-setup FAKE_SETUP=2 ws); rc=$?
check 'wait-for-setup: returns the path once the setup is done' "$rc $out $(running)" "0 $T/ws/c1 done"

out=$(FAKE_POLICY=start-immediately FAKE_SETUP=gate ws); rc=$?
check 'start-immediately: does not wait' "$rc $out $(running)" "0 $T/ws/c1 running"
released

out=$(FAKE_POLICY=wait-for-setup FAKE_SETUP=0 ws); rc=$?
check 'setup done before the first look (typed, no process): returns' "$rc $out" "0 $T/ws/c1"

out=$(FAKE_POLICY=wait-for-setup ws); rc=$?
check 'no runner written (setup off): returns' "$rc $out" "0 $T/ws/c1"

# Orca types the runner a while after it has written it: until then nothing is done.
out=$(FAKE_POLICY=wait-for-setup FAKE_SETUP=later ws --setup-timeout 3); rc=$?
check 'a runner written and not begun yet: not taken for done' "$rc $out" "3 $T/ws/c1"

out=$(FAKE_POLICY=wait-for-setup FAKE_SETUP=gate ws --setup-timeout 1); rc=$?
check 'still running past the timeout: the path, exit 3' "$rc $out" "3 $T/ws/c1"
has 'still running: stderr carries the spec note with the runner' "$(cat "$T/err")" "grep -F '$runner'"
released

out=$(FAKE_POLICY=wait-for-setup FAKE_SETUP=gate ws --setup-timeout 0); rc=$?
check '--setup-timeout 0: does not wait' "$rc $out $(running)" "0 $T/ws/c1 running"
released

out=$(FAKE_POLICY=wait-for-setup ws --setup-timeout soon); rc=$?
check 'a bad --setup-timeout: exit 2' "$rc" 2

# orca.yaml alone can set the policy: Orca waits when either says so.
out=$(FAKE_POLICY=start-immediately FAKE_YAML=1 FAKE_SETUP=2 ws); rc=$?
check "orca.yaml's wait-for-setup alone: waits" "$rc $out $(running)" "0 $T/ws/c1 done"

# --- autostart in a wait-for-setup repo whose setup outlasts its wait: the worker starts, and its
# spec tells it to wait for the setup.
team '{{TYPE}}/{{OWNER}}/{{KEY}}-{{SLUG}}'
reset; rm -rf "$T/ws"/c* "$T/ws/typed"
FAKE_POLICY=wait-for-setup FAKE_SETUP=gate HI_CREW_AUTOSTART_SETUP_TIMEOUT=1 bash "$C" autostart >"$T/out"
has 'autostart, setup outlasts the wait: the worker still starts' "$(cat "$T/starts")" "--worktree path:$T/ws/c1 --keep-open"
has 'autostart, setup outlasts the wait: the spec says to wait for it' "$(cat "$S/specs/AB-7.md" 2>/dev/null)" 'Workspace setup still running'
released

reset; rm -rf "$T/ws"/c* "$T/ws/typed"
FAKE_POLICY=wait-for-setup FAKE_SETUP=1 bash "$C" autostart >"$T/out"
lacks 'autostart, setup done in time: no wait note in the spec' "$(cat "$S/specs/AB-7.md" 2>/dev/null)" 'Workspace setup still running'
has 'autostart, setup done in time: started' "$(cat "$T/out")" "started	AB-7	$T/ws/c1"

exit $fail
