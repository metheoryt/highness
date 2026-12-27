#!/usr/bin/env bash
# crew.sh autostart (_autostart.sh): a root with no team profile, folder trust, and a worker
# profile that must load hi-crew in the ticket's repo.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

# As the take cases leave it: the root a GitHub clone, its team profile gone.
git -C "$T/root" remote add origin git@github.com:acme/widgets.git
rm -f "$T/root/.claude/highness.json"

# --- a root with no team profile starts nothing, and the log says why (highness#108)
reset; cfg '{}'
out=$(bash "$C" autostart 2>&1)
check 'no profile: starts nothing' "$(starts)" 0
has 'no profile: the log names the reason' "$out" 'could not build the spec: spec: no team profile at'
echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"

# --- folder trust (highness#197): crew.sh trust checks the repo's main checkout in the workers'
# config (HI_ACCOUNT here) through hi's wt.sh; autostart never grants it, and an untrusted repo
# keeps the ticket's one try
TH="$T/trusthome"; mkdir -p "$TH"
RT=$(cd "$T/root" && pwd -P)
jq -n '{numStartups: 1, projects: {"/elsewhere": {hasTrustDialogAccepted: true}}}' >"$T/acct/.claude.json"
trun_t() { HOME="$TH" CLAUDE_CONFIG_DIR="$T/acct" HI_WT_SH="$HERE/../../hi/lib/wt.sh" bash "$C" "$@"; }
out=$(trun_t trust "$T/root" 2>"$T/err"); rc=$?
check 'trust: untrusted exits 1' "$rc" 1
check 'trust: the row' "$out" "$(printf 'untrusted\t%s\t%s' "$RT" "$T/acct/.claude.json")"
check 'trust: nothing written' "$(jq -r --arg k "$RT" '.projects[$k] // "none"' "$T/acct/.claude.json")" none
trun_t trust "id:nope" >/dev/null 2>&1; check 'trust: an unknown repo cannot tell (3)' "$?" 3
HI_WT_SH="$T/no-wt.sh" bash "$C" trust "$T/root" >/dev/null 2>&1; check 'trust: no wt.sh cannot tell (3)' "$?" 3

reset; cfg '{}'
printf '%s\n' '{"key":"AB-1","title":"First","url":"https://t/AB-1","created":"2026-01-01"}' >"$T/cands1"
has 'untrusted: dry run says so' "$(CANDS="$T/cands1" trun_t autostart --dry-run)" 'untrusted'
check 'untrusted: a dry run writes nothing' "$(ls "$S/autostart" 2>/dev/null | wc -l | tr -d ' ')" 0
out=$(CANDS="$T/cands1" trun_t autostart)
check 'untrusted: starts nothing' "$(starts)" 0
has 'untrusted: the log says how to clear it' "$out" "crew.sh trust path:$T/root --grant"
check 'untrusted: the one try is kept' "$([ -f "$S/autostart/tried/AB-1" ] && echo spent || echo kept)" kept
CANDS="$T/cands1" trun_t autostart >/dev/null
check 'untrusted: logged once, not every pass' "$(grep -c 'untrusted' "$S/autostart/log")" 1
# highness#553: the log is read by no one; the pulse shows `held`.
check 'untrusted: the pulse hears, with the command' "$(bash "$C" held)" \
  "autostart skips AB-1: path:$T/root: its main checkout is not trusted in the workers' Claude config; on the person's yes: crew.sh trust path:$T/root --grant"
check 'untrusted: no trust written' "$(jq -r --arg k "$RT" '.projects[$k] // "none"' "$T/acct/.claude.json")" none

# highness#575: trust the person gave in another of their configs is copied by a real pass only; a
# dry run says it would be, and leaves the config and autostart's state as they were.
mkdir -p "$TH/.claude" "$S/autostart/failed"
jq -n --arg k "$RT" '{numStartups: 1, projects: {($k): {hasTrustDialogAccepted: true}}}' >"$TH/.claude.json"
reset; cfg '{}'; mkdir -p "$S/autostart/failed"; echo 'an old branch error' >"$S/autostart/failed/AB-1"
# Orca's cached answers are any read's, and change no decision.
snap() { (cd "$T" && find acct state -type f ! -path '*/crew/orca/*' -exec cksum {} + | sort -k3); }
# The register's inbox is made by its first reader, a preview too; a box in use has it.
bash "$HERE/../lib/register.sh" list >/dev/null
before=$(snap)
out=$(CANDS="$T/cands1" trun_t autostart --dry-run)
has 'copyable trust: a dry run says the pass would start it' "$out" 'would-start	AB-1'
has 'copyable trust: and that it would copy the trust' "$out" 'would copy'
check 'copyable trust: a dry run changes no config or state' "$(snap)" "$before"
out=$(trun_t trust "$T/root" --dry-run 2>/dev/null)
check 'trust --dry-run: the row' "$out" "$(printf 'would-copy\t%s\t%s' "$RT" "$T/acct/.claude.json")"
trun_t trust "$T/root" --dry-run --grant >/dev/null 2>&1; check 'trust --dry-run takes no --grant' "$?" 3
check 'trust --dry-run writes nothing' "$(snap)" "$before"
# No figures: the real pass would run one headless turn to read them, which writes the config.
mkdir -p "$T/probe"; printf '#!/bin/sh\ntouch "%s/probe/ran"\nexit 1\n' "$T" >"$T/probe/claude"; chmod +x "$T/probe/claude"
out=$(CANDS="$T/cands1" PATH="$T/probe:$PATH" HI_BUDGET_REFRESH=1 HI_BUDGET_RESPONSE=fail trun_t autostart --dry-run 2>&1)
check 'no figures: a dry run runs no turn' "$([ -e "$T/probe/ran" ] && echo ran || echo not)" not
has 'no figures: a dry run says the real pass would' "$out" 'would first run one turn'
CANDS="$T/cands1" trun_t autostart >/dev/null
check 'copyable trust: the real pass copies it' "$(jq -r --arg k "$RT" '.projects[$k].hasTrustDialogAccepted' "$T/acct/.claude.json")" true
check 'copyable trust: and starts' "$(starts)" 1
bash "$C" close AB-1 2>/dev/null; rm -f "$TH/.claude.json"
jq -n '{numStartups: 1, projects: {"/elsewhere": {hasTrustDialogAccepted: true}}}' >"$T/acct/.claude.json"
reset; cfg '{}'

out=$(trun_t trust "path:$T/root" --grant 2>/dev/null); rc=$?
check 'grant: exit 0' "$rc" 0
check 'grant: granted' "$(printf '%s' "$out" | cut -f1)" granted
check 'grant: trusted in the workers config' "$(jq -r --arg k "$RT" '.projects[$k].hasTrustDialogAccepted' "$T/acct/.claude.json")" true
CANDS="$T/cands1" trun_t autostart >/dev/null
check 'trusted: started' "$(starts)" 1
check 'trusted: the pulse says nothing more' "$(bash "$C" held)" ''

# --- the worker's profile must load hi-crew in the ticket's repo (highness#347): without its hooks
# the budget pause does nothing. Here it is enabled only in another project's settings (AB-2's
# repo, $T/other), and a project pin is all that is installed.
jq -n --arg p "$T/other" '[{id: "hi-crew@highness", scope: "project", projectPath: $p}]' >"$FAKE_ENTRIES"
echo '{}' >"$T/acct/settings.json"
mkdir -p "$T/other/.claude"; echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/other/.claude/settings.json"
out=$(bash "$C" loads "id:other"); check 'loads: the project that enables it: exit 0, silent' "$? [$out]" '0 []'
out=$(bash "$C" loads "$T/root"); check 'loads: enabled only at another project: exit 1' "$?" 1
has 'loads: says where and under which account' "$out" "hi-crew is not loaded in $T/root under $T/acct"
out=$(bash "$C" loads id:nope); check 'loads: an unknown repo cannot tell (3)' "$?" 3
has 'loads: cannot tell is said' "$out" 'cannot tell'

reset; cfg '{}'
out=$(bash "$C" autostart --dry-run)
has 'not loaded: a dry run says so' "$out" 'unloaded	AB-1	hi-crew is not loaded'
has 'not loaded: a dry run still shows the other repo' "$out" 'would-start	AB-2'
check 'not loaded: a dry run writes nothing' "$(ls "$S/autostart" 2>/dev/null | wc -l | tr -d ' ')" 0
out=$(bash "$C" autostart)
check 'not loaded: only the ticket of the repo that loads it starts' "$(started_keys)" 'AB-2 '
has 'not loaded: the log says why' "$out" 'unloaded	AB-1	hi-crew is not loaded in'
check 'not loaded: the one try is kept' "$(ls "$S/autostart/tried")" AB-2
check 'not loaded: the pulse hears at once, one line per reason' "$(bash "$C" held)" \
  "autostart skips AB-1, AB-3: $(bash "$C" loads "$T/root")"
touch -d '2 hours ago' "$S/autostart/unloaded" 2>/dev/null || touch -A -020000 "$S/autostart/unloaded"
check 'not loaded: no pass in the last hour, so nothing old is said' "$(bash "$C" held)" ''
cfg '{"max_active": 1}'; bash "$C" autostart >/dev/null
has 'not loaded: a pass with every slot full leaves it standing' "$(bash "$C" held)" 'autostart skips AB-1, AB-3:'
cfg '{}'; bash "$C" autostart >/dev/null
check 'not loaded: logged once per ticket, not every pass' "$(grep -c 'unloaded' "$S/autostart/log")" 2
bash "$C" close AB-2 2>/dev/null; rm -f "$S/autostart/tried/AB-2"
{ echo '{"key":"AB-2","title":"Second","created":"2026-01-00","repo":"id:other"}'; grep -v AB-2 "$CANDS"; } >"$T/cands2"
cfg '{"max_active": 1}'; CANDS="$T/cands2" bash "$C" autostart >/dev/null
has 'the last slot filled before their turn: the skipped ones stay on the line' "$(bash "$C" held)" 'autostart skips AB-1, AB-3:'
check '... and are not logged again' "$(grep -c 'unloaded' "$S/autostart/log")" 2
cfg '{}'
printf '%s\n' '{"key":"AB-3","title":"Third","url":"https://t/AB-3"}' >"$T/cands3"
CANDS="$T/cands3" bash "$C" autostart >/dev/null
has 'a ticket that lost the label leaves the line' "$(bash "$C" held)" 'autostart skips AB-3:'
echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/acct/settings.json"
bash "$C" autostart >/dev/null
check 'enabled for the account: it starts' "$(started_keys)" 'AB-2 AB-2 AB-1 '
cfg '{"max_active": 5}'; bash "$C" autostart >/dev/null
check 'every ticket started: nothing left to say' "$(started_keys)[$(bash "$C" held)]" 'AB-2 AB-2 AB-1 AB-3 []'

reset; cfg '{}'
out=$(FAKE_LIST_FAIL=1 bash "$C" autostart)
check 'the plugin list fails: nothing starts, no try spent' "$(starts) $(ls "$S/autostart/tried" 2>/dev/null | wc -l | tr -d ' ')" '0 0'
has 'the plugin list fails: the log says it cannot tell' "$out" 'cannot tell whether a worker in'
has 'no claude on PATH: said' "$(HI_CLAUDE="$T/none" bash "$C" loads "$T/root")" 'no claude on this PATH'
echo '{}' >"$HIGHNESS_CONFIG"; bash "$C" autostart
check 'autostart off: no skips left for the pulse' "$(bash "$C" held)" ''

# --- the repo's own settings turn it off: said so, as no setup of the person's changes that
echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/acct/settings.json"
mkdir -p "$T/root/.claude"; echo '{"enabledPlugins":{"hi-crew@highness":false}}' >"$T/root/.claude/settings.json"
out=$(bash "$C" loads "$T/root"); check 'loads: turned off by the repo: exit 1' "$?" 1
has 'loads: names the file that turns it off' "$out" "$T/root/.claude/settings.json turns it off"
case "$out" in */hi-crew:setup*) no 'loads: no advice that changes nothing' ;; *) ok 'loads: no advice that changes nothing' ;; esac
# Off on the trunk, where a new workspace starts, and not in the checkout, which is behind.
rm -f "$T/root/.claude/settings.json"
check 'loads: on in the checkout and on the trunk' "$(bash "$C" loads "$T/root"; echo $?)" 0
was=$(git -C "$T/root" symbolic-ref -q refs/remotes/origin/HEAD)
b=$(echo '{"enabledPlugins":{"hi-crew@highness":false}}' | git -C "$T/root" hash-object -w --stdin)
d=$(printf '100644 blob %s\tsettings.json\n' "$b" | git -C "$T/root" mktree); d=$(printf '040000 tree %s\t.claude\n' "$d" | git -C "$T/root" mktree)
git -C "$T/root" update-ref refs/remotes/origin/off "$(git -C "$T/root" -c user.name=t -c user.email=t@example.com commit-tree -m off "$d")"
git -C "$T/root" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/off
out=$(bash "$C" loads "$T/root"); check 'loads: turned off on the trunk: exit 1' "$?" 1
has 'loads: says it is the trunk' "$out" 'turns it off on the trunk'
# Loaded another way, which that line does not turn off: a new workspace loads it too.
echo '[{"id":"hi-crew@skills-dir","scope":"user"}]' >"$FAKE_ENTRIES"; echo '{"enabledPlugins":{"hi-crew@skills-dir":true}}' >"$T/acct/settings.json"
check 'loads: the trunk turns off another install of it' "$(bash "$C" loads "$T/root"; echo $?)" 0
echo '[{"id":"hi-crew@highness","scope":"user"}]' >"$FAKE_ENTRIES"; echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/acct/settings.json"
# The person's own file for the clone goes to each workspace, and wins over the trunk.
echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/root/.claude/settings.local.json"
check 'loads: off on the trunk, on in their own file' "$(bash "$C" loads "$T/root"; echo $?)" 0
# The fake list reads no local file, so the account does not enable it either.
echo '{"enabledPlugins":{"hi-crew@highness":false}}' >"$T/root/.claude/settings.local.json"; echo '{}' >"$T/acct/settings.json"
has 'loads: off in their own file: theirs to change' "$(bash "$C" loads "$T/root")" "the person's own for this clone"
echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/acct/settings.json"
rm -f "$T/root/.claude/settings.local.json"
# The trunk has turned it on again, and the checkout is behind.
echo '{"enabledPlugins":{"hi-crew@highness":false}}' >"$T/root/.claude/settings.json"
b=$(echo '{}' | git -C "$T/root" hash-object -w --stdin)
d=$(printf '100644 blob %s\tsettings.json\n' "$b" | git -C "$T/root" mktree); d=$(printf '040000 tree %s\t.claude\n' "$d" | git -C "$T/root" mktree)
git -C "$T/root" update-ref refs/remotes/origin/off "$(git -C "$T/root" -c user.name=t -c user.email=t@example.com commit-tree -m on "$d")"
has 'loads: off in a checkout behind its trunk: bring it up' "$(bash "$C" loads "$T/root")" 'the trunk no longer does'
# On in this checkout alone, by a line the trunk does not have: a new workspace does not get it.
echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/root/.claude/settings.json"
check 'loads: on by the checkout, and by the account too' "$(bash "$C" loads "$T/root" 2>&1; echo $?)" 0
echo '{}' >"$T/acct/settings.json"
has 'loads: on by the checkout alone' "$(bash "$C" loads "$T/root"; echo $?)" "only $T/root/.claude/settings.json turns it on"
git -C "$T/root" worktree add -q --detach "$T/tree" origin/off
has 'loads: the same asked at a workspace of it' "$(bash "$C" loads "$T/tree"; echo $?)" "only $T/root/.claude/settings.json turns it on"
git -C "$T/root" worktree remove --force "$T/tree"
# The base autostart branches from, when that is another branch.
b=$(echo '{"enabledPlugins":{"hi-crew@highness":true}}' | git -C "$T/root" hash-object -w --stdin)
d=$(printf '100644 blob %s\tsettings.json\n' "$b" | git -C "$T/root" mktree); d=$(printf '040000 tree %s\t.claude\n' "$d" | git -C "$T/root" mktree)
git -C "$T/root" update-ref refs/remotes/origin/on "$(git -C "$T/root" -c user.name=t -c user.email=t@example.com commit-tree -m base "$d")"
check 'loads: on at the base of the start' "$(HI_LOADS_BASE=origin/on bash "$C" loads "$T/root"; echo $?)" 0
reset; echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"; cfg '{"base": "origin/on"}'; bash "$C" autostart >/dev/null 2>&1; a=$(started_keys)
reset; cfg '{"base": "origin/off"}'; bash "$C" autostart >/dev/null 2>&1; check 'autostart asks at its own base' "$a/$(started_keys)" 'AB-1 AB-2 /AB-2 '
rm -f "$T/root/.claude/settings.json"
has 'loads: on at the trunk, the checkout behind' "$(HI_LOADS_BASE=origin/on bash "$C" loads "$T/root")" 'that checkout is behind its trunk'
echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/root/.claude/settings.json"; echo '[]' >"$FAKE_ENTRIES"
has 'loads: on in both and not installed: setup, not an update of the checkout' "$(HI_LOADS_BASE=origin/on bash "$C" loads "$T/root")" '/hi-crew:setup enables it'
echo '[{"id":"hi-crew@highness","scope":"user"}]' >"$FAKE_ENTRIES"; rm -f "$T/root/.claude/settings.json"
git -C "$T/root" update-ref -d refs/remotes/origin/on
rm -f "$T/root/.claude/settings.json"
if [ -n "$was" ]; then git -C "$T/root" symbolic-ref refs/remotes/origin/HEAD "$was"; else git -C "$T/root" symbolic-ref -d refs/remotes/origin/HEAD; fi
git -C "$T/root" update-ref -d refs/remotes/origin/off
echo '{}' >"$T/acct/settings.json"
check 'loads: another agent has no plugin to load' "$(bash "$C" loads "$T/root" --agent codex; echo $?)" 0

# --- one pass asks claude for its plugins once per repo, and says what a repo's file could not grant
reset; cfg '{"max_active": 5}'; echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/acct/settings.json"
echo '{"crew": {"process": "Team process.", "merge": "on_green"}}' >"$T/root/.claude/highness.json"
printf '#!/bin/sh\necho x >>"%s"\nexec "%s" "$@"\n' "$T/asked" "$HI_CLAUDE" >"$T/claude-counted"; chmod +x "$T/claude-counted"
out=$(HI_CLAUDE="$T/claude-counted" bash "$C" autostart 2>&1)
check 'two tickets of one repo and one of another: two looks' "$(started_keys)$(grep -c x "$T/asked")" 'AB-1 AB-2 AB-3 2'
has 'a file that grants nothing: noted with the start' "$out" 'grants nothing'
echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"

# Only a Claude worker loads a Claude plugin: another agent's start is not held for it.
reset; cfg '{}'; echo '{}' >"$T/acct/settings.json"
echo '{"crew": {"process": "Team process.", "agent": "codex"}}' >"$T/root/.claude/highness.json"
bash "$C" autostart >/dev/null
check 'another agent: not checked' "$(started_keys)" 'AB-1 AB-2 '
check 'another agent by the repo config: a start by hand warns of nothing' "$(cd "$T/root" && bash "$C" loads "$T/root"; echo $?)" 0

# A link in the skills dir loads it too.
reset; cfg '{}'; echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"
echo '[{"id":"hi-crew@skills-dir","scope":"user"}]' >"$FAKE_ENTRIES"
echo '{"enabledPlugins":{"hi-crew@skills-dir":true}}' >"$T/acct/settings.json"
bash "$C" autostart >/dev/null
check 'loaded through the skills dir: starts' "$(started_keys)" 'AB-1 AB-2 '


exit $fail
