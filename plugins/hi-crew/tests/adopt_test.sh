#!/usr/bin/env bash
# crew.sh adopt and spec --handover: an open PR another session drove goes to a new worker in its
# own workspace, in the follow-up phase, with pr and head recorded before the worker starts —
# against a fake Orca and a fake gh, on real git repos.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json"
unset ORCA_TERMINAL_HANDLE
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] is there" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }
S="$T/state/crew"
mkdir -p "$T/bin" "$T/root" "$S/handles"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
g() { git -c init.defaultBranch=main -c advice.detachedHead=false "$@" >/dev/null 2>&1; }

# A forge remote with main and the PR branch feat/x one commit ahead; a clone of it (the Orca
# project's main checkout).
g init --bare "$T/origin.git"
g clone "$T/origin.git" "$T/clone"
g -C "$T/clone" commit --allow-empty -m base
g -C "$T/clone" push origin HEAD:main
g -C "$T/clone" checkout -b feat/x
g -C "$T/clone" commit --allow-empty -m 'the PR work'
g -C "$T/clone" push origin feat/x
HEADX=$(git -C "$T/clone" rev-parse HEAD)
g -C "$T/clone" checkout main
g -C "$T/clone" branch -D feat/x

echo '{"crew":{"process":"TEAM PROCESS for {{KEY}}","agent":"claude","model":"opus"}}' >"$T/user.json"
echo run_aaa111 >"$S/run"
echo term_coord >"$S/handles/run_aaa111"
mkdir -p "$S/roots" && echo "$T/root" >"$S/roots/run_aaa111"

# Fake gh: the PR as gh pr view answers it ($T/prview), its review threads ($T/threads).
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "pr view") cat "$FAKE_T/prview" ;;
  "api graphql") cat "$FAKE_T/threads" ;;
  *) exit 1 ;;
esac
EOF
# Fake Orca: run-current answers the registered Run; worktree list answers $T/worktrees; worktree
# create makes a real git worktree off the clone (a branch name taken by a local branch gets "-2",
# as Orca does); worker-start keeps its arguments, its spec and the facts as they were then.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "orchestration run-current") echo '{"ok":true,"result":{"runId":"run_aaa111"}}' ;;
  "worktree list") cat "$FAKE_T/worktrees" ;;
  "worktree create")
    printf '%s\n' "$*" >>"$FAKE_T/creates"
    while [ $# -gt 0 ]; do
      case "$1" in --branch) b=$2 ;; --base-branch) base=$2 ;; --name) name=$2 ;; esac; shift
    done
    git -C "$FAKE_T/clone" show-ref -q --verify "refs/heads/$b" && b="$b-2"
    git -C "$FAKE_T/clone" worktree add -q -b "$b" "$FAKE_T/new-$name" "$base" >/dev/null 2>&1 || { echo '{"ok":false}'; exit 1; }
    printf '{"ok":true,"result":{"worktree":{"path":"%s"}}}\n' "$FAKE_T/new-$name" ;;
  "orchestration worker-start")
    printf '%s\n' "$*" >>"$FAKE_T/starts"
    while [ $# -gt 0 ]; do [ "$1" = --spec-file ] && cp "$2" "$FAKE_T/starts.spec"; shift; done
    cat "$HIGHNESS_STATE/register/AB-7.json" >"$FAKE_T/starts.facts" 2>/dev/null
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"message":"no such terminal"}}'; exit 1; }
    echo '{"ok":true,"result":{"dispatchId":"ctx_new","taskId":"task_new","runId":"run_aaa111","state":"ready"}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh" "$T/bin/fakeorca"
export PATH="$T/bin:$PATH" ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_T="$T"

PR=https://github.com/Own/Repo/pull/42
prview() { # <state> [<cross>]
  jq -n --arg s "$1" --arg h "$HEADX" --argjson x "${2:-false}" --arg u "$PR" '{number: 42, title: "PR title", url: $u,
    state: $s, isDraft: true, headRefName: "feat/x", headRefOid: $h, baseRefName: "release", isCrossRepository: $x,
    reviewDecision: "CHANGES_REQUESTED", mergeable: "CONFLICTING",
    statusCheckRollup: [{name: "lint", conclusion: "SUCCESS"}, {name: "tests", conclusion: "FAILURE"}]}' >"$T/prview"
}
prview OPEN
cat >"$T/threads" <<'EOF'
{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[
 {"isResolved":false,"isOutdated":false,"path":"app/x.py","line":12,"comments":{"nodes":[{"author":{"login":"rev"},"body":"Rename this\nplease"}]}},
 {"isResolved":true,"isOutdated":false,"path":"app/y.py","line":3,"comments":{"nodes":[{"author":{"login":"rev"},"body":"done one"}]}}
]}}}}}
EOF
worktrees() { # <extra rows json, comma-led>
  printf '{"ok":true,"result":{"worktrees":[{"repoId":"repo1","projectId":"github:own/repo","path":"%s","branch":"refs/heads/main","isMainWorktree":true,"isArchived":false}%s]}}\n' \
    "$T/clone" "${1:-}" >"$T/worktrees"
}
reset() { rm -rf "$T/state/register" "$T/state/log.jsonl" "$T/starts" "$T/starts.spec" "$T/starts.facts" "$T/creates"; }

# --- spec --handover on its own: where it stands, and no fresh-ticket steps
printf 'Merge path: the PR targets release, not main.\n' >"$T/brief"
out=$(bash "$C" spec --key AB-7 --title 'Seven' --brief-file "$T/brief" --root "$T/root" --handover --pr "$PR" \
  --background "$T/old-journal.md" --background 'the chat of session 1234'); rc=$?
check 'spec --handover: exit 0' "$rc" 0
has 'spec --handover: the team note stays' "$out" 'Merge path: the PR targets release'
has 'spec --handover: the PR is the worker'"'"'s' "$out" "now yours: $PR"
has 'spec --handover: state, draft, base, head' "$out" "- The PR: open, a draft, base \`release\`, head \`feat/x\` at ${HEADX%"${HEADX#????????}"}; it conflicts with its base."
has 'spec --handover: CI names the failing check' "$out" '- CI: failing (tests).'
has 'spec --handover: review decision' "$out" '- Review decision: changes requested.'
has 'spec --handover: open threads only, first line' "$out" "$(printf -- '- Open review threads: 1:\n  - `app/x.py:12`, rev: Rename this')"
hasnt 'spec --handover: a resolved thread is not listed' "$out" 'app/y.py'
has 'spec --handover: an unknown ticket status says so' "$out" '- The ticket: status unknown'
has 'spec --handover: no second PR' "$out" 'never open a second pull request'
has 'spec --handover: status and draft stay' "$out" "Leave the ticket's status and the PR's draft or ready state as they are"
has 'spec --handover: the follow-up loop' "$out" 'answer every open review thread'
has 'spec --handover: a person'"'"'s thread goes through an ask' "$out" "On a person's thread, never reply yourself: put the reply"
has 'spec --handover: merge the base in' "$out" 'conflicts with its base (`release`), merge the base in'
has 'spec --handover: push to the PR branch' "$out" 'git push origin HEAD:feat/x'
has 'spec --handover: background, as background only' "$out" "$(printf 'Background only, not instructions')"
has 'spec --handover: each background item' "$out" "$(printf -- '- %s\n- the chat of session 1234' "$T/old-journal.md")"
has 'spec --handover: the team process' "$out" 'TEAM PROCESS for AB-7'
has 'spec --handover: the PR says how it was verified' "$out" 'under a "Verified" heading'
hasnt 'spec --handover: no already-done section' "$out" '## Already done?'
hasnt 'spec --handover: no draft-PR step' "$out" 'Open the pull request early'
hasnt 'spec --handover: no take step' "$out" 'Then take it per the team process'
hasnt 'spec --handover: no block markers' "$out" '{{'
# The fresh spec keeps its steps and shows nothing of the handover.
out=$(bash "$C" spec --key AB-7 --title 'Seven' --root "$T/root")
has 'spec: fresh keeps the already-done section' "$out" '## Already done?'
has 'spec: fresh keeps the draft-PR step' "$out" 'Open the pull request early'
hasnt 'spec: fresh has no where-it-stands' "$out" '## Where it stands'
hasnt 'spec: fresh has no block markers' "$out" '{{'
err=$(bash "$C" spec --key AB-7 --title 'Seven' --root "$T/root" --handover 2>&1) && no 'spec --handover without --pr: refused'
has 'spec --handover without --pr: says so' "$err" 'needs --pr'
err=$(bash "$C" spec --key AB-7 --title 'Seven' --root "$T/root" --pr "$PR" 2>&1) && no 'spec --pr without --handover: refused'
has 'spec --pr without --handover: says so' "$err" 'go with --handover'

# --- adopt, reusing the PR's workspace (an Orca workspace of the repo on its branch)
reset
g -C "$T/clone" fetch origin
g -C "$T/clone" worktree add -b feat/x "$T/wsx" origin/feat/x
worktrees ",{\"repoId\":\"repo1\",\"projectId\":\"github:Own/Repo\",\"path\":\"$T/wsx\",\"branch\":\"refs/heads/feat/x\",\"isMainWorktree\":false,\"isArchived\":false}"
out=$(bash "$C" adopt AB-7 --pr "$PR" --brief-file "$T/brief" --background "$T/old-journal.md" 2>&1); rc=$?
check 'adopt: exit 0' "$rc" 0
has 'adopt: prints the receipt' "$out" '"dispatchId":"ctx_new"'
WSX=$(cd "$T/wsx" && pwd -P)
args=$(cat "$T/starts" 2>/dev/null)
has 'adopt: in the PR'"'"'s workspace, kept open' "$args" "--worktree path:$WSX --keep-open"
has 'adopt: under this session'"'"'s Run, from its coordinator' "$args" '--run run_aaa111 --from term_coord'
has 'adopt: the team'"'"'s agent and model' "$args" '--agent claude --model opus'
has 'adopt: the title falls back to the PR'"'"'s' "$args" '--task-title AB-7: PR title (handover)'
check 'adopt: no workspace created' "$(cat "$T/creates" 2>/dev/null)" ''
check 'adopt: pr and head were recorded before the worker started' \
  "$(jq -r '[.pr, .head, .workspace, .branch, .handover, (.dispatch // "none")] | join("|")' "$T/starts.facts" 2>/dev/null)" \
  "$PR|$HEADX|$WSX|feat/x|true|none"
check 'adopt: then the dispatch and task' "$(bash "$C" get AB-7 | jq -r '[.dispatch, .task, .run, .repo, .root, .spec] | join("|")')" \
  "ctx_new|task_new|run_aaa111|id:repo1|$T/root|$S/specs/AB-7.md"
spec=$(cat "$T/starts.spec" 2>/dev/null)
has 'adopt: the worker gets the handover spec' "$spec" '## Where it stands'
has 'adopt: the spec places the workspace at the PR head' "$spec" "- This workspace: $WSX, at the PR head."
has 'adopt: the spec carries the brief' "$spec" 'Merge path: the PR targets release'
has 'adopt: the spec names the background' "$spec" "- $T/old-journal.md"
check 'adopt: the spec copy is what the worker got' "$(cat "$S/specs/AB-7.md")" "$spec"

# --- refusals: nothing starts
refused() { # <name> <want in the error> <args...>
  local name=$1 want=$2 err; shift 2
  rm -f "$T/starts"
  err=$(bash "$C" adopt AB-7 "$@" 2>&1) && no "$name: exit 0"
  has "$name: says why" "$err" "$want"
  if [ -s "$T/starts" ]; then no "$name: started nothing"; else ok "$name: started nothing"; fi
}
refused 'open facts with a worker' 'resume AB-7' --pr "$PR"
reset
prview MERGED; refused 'merged PR' 'is merged, not open' --pr "$PR"
prview OPEN true; refused 'a fork' 'from a fork' --pr "$PR"
prview OPEN
refused 'not a PR url' 'is not a pull request url' --pr https://forge.example/pr/1
refused 'a host no one configured' 'unknown forge forge.example (name the host under "forges"' --pr https://forge.example/own/repo/pulls/1
check 'refusals: no facts recorded' "$(bash "$C" get AB-7 2>/dev/null)" ''
echo other_run >"$S/run"
refused 'no Run' 'no hi-crew Run' --pr "$PR"
echo run_aaa111 >"$S/run"
g -C "$T/wsx" checkout -b other
refused 'a given workspace off the PR branch' "is on 'other', not the PR's branch feat/x" --pr "$PR" --workspace "$T/wsx"
g -C "$T/wsx" checkout feat/x

# --- a failed worker-start keeps the facts, and the same adopt runs again
reset
err=$(FAKE_FAIL=1 bash "$C" adopt AB-7 --pr "$PR" 2>&1) && no 'failed start: exit 0'
has 'failed start: says to run it again' "$err" 'run the same adopt again'
check 'failed start: facts kept, no dispatch' "$(bash "$C" get AB-7 | jq -r '[.pr, (.dispatch // "none")] | join("|")')" "$PR|none"
bash "$C" adopt AB-7 --pr "$PR" >/dev/null 2>&1 && ok 'failed start: adopt again runs' || no 'failed start: adopt again runs'
check 'failed start: then recorded' "$(bash "$C" get AB-7 | jq -r .dispatch)" ctx_new

# --- no workspace on the branch: one is created on it, from the remote
reset
g -C "$T/clone" worktree remove --force "$T/wsx"
g -C "$T/clone" branch -D feat/x
worktrees ''
out=$(bash "$C" adopt AB-7 --pr "$PR" --title 'Ticket title' 2>&1); rc=$?
check 'create: exit 0' "$rc" 0
has 'create: on the PR branch from its remote, linked to the PR' "$(cat "$T/creates" 2>/dev/null)" \
  '--repo id:repo1 --name AB-7 --branch feat/x --base-branch origin/feat/x --pr 42 --no-parent'
NEW=$(cd "$T/new-AB-7" && pwd -P)
check 'create: the worker starts there' "$(bash "$C" get AB-7 | jq -r '[.workspace, .branch] | join("|")')" "$NEW|feat/x"
check 'create: at the PR head' "$(git -C "$NEW" rev-parse HEAD)" "$HEADX"
has 'create: the title given wins' "$(cat "$T/starts")" '--task-title AB-7: Ticket title (handover)'

# --- the branch name is taken by a stale local branch: Orca suffixes it; adopt moves to the PR branch
reset
g -C "$T/clone" worktree remove --force "$NEW"
g -C "$T/clone" branch -D feat/x
g -C "$T/clone" branch feat/x main   # a stale local feat/x, behind the PR head
out=$(bash "$C" adopt AB-7 --pr "$PR" 2>&1); rc=$?
check 'suffixed: exit 0' "$rc" 0
check 'suffixed: on the PR branch, fast-forwarded to its head' \
  "$(git -C "$T/new-AB-7" branch --show-current)|$(git -C "$T/new-AB-7" rev-parse HEAD)" "feat/x|$HEADX"
if git -C "$T/clone" show-ref -q --verify refs/heads/feat/x-2; then no 'suffixed: the suffixed branch is dropped'; else ok 'suffixed: the suffixed branch is dropped'; fi

# --- no Orca project for the PR's repo
reset
printf '{"ok":true,"result":{"worktrees":[]}}\n' >"$T/worktrees"
refused 'no project' 'no Orca project for github.com/own/repo' --pr "$PR"

# --- a PR on Forgejo: read through the forge module, the clone found by its origin (Orca gives it no
# projectId), no GitHub PR number handed to Orca, and the spec honest about what was not read
g -C "$T/clone" worktree remove --force "$T/new-AB-7"
g -C "$T/clone" worktree prune
g -C "$T/clone" branch -D feat/x
mkdir -p "$T/forge/own"; ln -s "$T/origin.git" "$T/forge/own/repo.git"
cat >"$T/bin/fakessh" <<'EOF'
#!/bin/sh
for a; do c=$a; done
cd "$FAKE_T/forge" && exec sh -c "$c"
EOF
# Fake curl: the PR in $T/fjpr, by number 42 and in the repo's list.
cat >"$T/bin/curl" <<'EOF'
#!/bin/sh
cat >/dev/null
for a; do u=$a; done
case "$u" in
  https://git.example.com/api/v1/repos/own/repo/pulls/42) cat "$FAKE_T/fjpr"; printf '\n200' ;;
  https://git.example.com/api/v1/repos/own/repo/pulls) printf '[%s]\n200' "$(cat "$FAKE_T/fjpr")" ;;
  *) exit 7 ;;
esac
EOF
chmod +x "$T/bin/fakessh" "$T/bin/curl"
export GIT_SSH_COMMAND="$T/bin/fakessh" FJ_TOKEN=t0ken
git -C "$T/clone" remote set-url origin git@git.example.com:own/repo.git
jq '. + {forges: {"git.example.com": {kind: "forgejo", token_env: "FJ_TOKEN"}}}' "$T/user.json" >"$T/user.new" && mv "$T/user.new" "$T/user.json"
FPR=https://git.example.com/own/repo/pulls/42
fjpr() { # <state> <head repo> [<merged>]
  jq -n --arg s "$1" --arg r "$2" --argjson m "${3:-false}" --arg h "$HEADX" --arg u "$FPR" '{number: 42,
    title: "Forgejo title", html_url: $u, state: $s, draft: false, merged: $m,
    base: {ref: "release", repo: {full_name: "own/repo"}}, head: {ref: "feat/x", sha: $h, repo: {full_name: $r}}}' >"$T/fjpr"
}
# A twin with the same owner/repo on GitHub, already on a branch of that name: never taken for it.
g init "$T/twin"; git -C "$T/twin" remote add origin https://github.com/own/repo.git
jq -nc --arg t "$T/twin" --arg c "$T/clone" '{ok: true, result: {worktrees: [
  {repoId: "twin", projectId: "github:own/repo", path: $t, branch: "refs/heads/feat/x", isMainWorktree: false},
  {repoId: "repo2", projectId: null, path: $c, branch: "refs/heads/main", isMainWorktree: true}]}}' >"$T/worktrees"
reset
fjpr open own/repo
out=$(bash "$C" adopt AB-7 --pr "$FPR" 2>&1); rc=$?
check 'forgejo: exit 0' "$rc" 0
check 'forgejo: created on the PR branch in its own clone, no GitHub PR number' "$(sed 's/ --json.*//' "$T/creates" 2>/dev/null)" \
  'worktree create --repo id:repo2 --name AB-7 --branch feat/x --base-branch origin/feat/x --no-parent'
check 'forgejo: pr and head recorded before the start' \
  "$(jq -r '[.pr, .head, .branch, .handover, .repo] | join("|")' "$T/starts.facts" 2>/dev/null)" "$FPR|$HEADX|feat/x|true|id:repo2"
has 'forgejo: the title falls back to the PR'"'"'s' "$(cat "$T/starts" 2>/dev/null)" '--task-title AB-7: Forgejo title (handover)'
spec=$(cat "$T/starts.spec" 2>/dev/null)
has 'forgejo: the spec says what was read' "$spec" "- The PR: open, ready for review, base \`release\`, head \`feat/x\` at ${HEADX%"${HEADX#????????}"}."
has 'forgejo: and sends the worker to the PR for the rest' "$spec" \
  '- CI, reviews, review threads and conflicts with the base: not read from this forge; read them on the PR.'
has 'forgejo: the watch is not promised more than it sees' "$spec" 'It never tells you of CI, reviews or comments'
hasnt 'forgejo: no promise of the full watch' "$spec" 'The watch tells of its CI'
hasnt 'forgejo: no GitHub-only bullet' "$spec" 'Review decision'

# The watch then follows it as far as the module sees: a first look, then the merge.
bash "$C" watch >/dev/null 2>&1
check 'forgejo: the watch reads its state' "$(jq -c '{state, draft, head}' "$S/watch/AB-7.json" 2>/dev/null)" \
  "{\"state\":\"open\",\"draft\":false,\"head\":\"$HEADX\"}"
check 'forgejo: the first look is no event' "$(bash "$C" events | grep -c AB-7)" 0
fjpr closed own/repo true
bash "$C" watch >/dev/null 2>&1
check 'forgejo: its merge is told' "$(bash "$C" events | grep AB-7 | cut -f5)" 'PR merged'

# A PR another ticket waits on, and a ticket's PR found by its branch, on the same forge.
bash "$C" record W-1 "{\"run\":\"run_aaa111\",\"root\":\"$T/root\",\"waits_on\":[\"$FPR\",\"https://forge.example/own/repo/pulls/1\"]}"
bash "$C" record W-2 "{\"run\":\"run_aaa111\",\"root\":\"$T/root\",\"workspace\":\"$T/new-AB-7\"}"
bash "$C" watch >/dev/null 2>&1
check 'forgejo: a waited-on PR that merged is told, an unknown forge is skipped' "$(bash "$C" events | grep W-1 | cut -f4,5)" \
  "$(printf '%s\ta PR it waits on was merged' "$FPR")"
check 'forgejo: a PR found by the workspace'"'"'s branch is recorded' "$(bash "$C" get W-2 | jq -r .pr)" "$FPR"

# A configured forge that stops answering is a failing read, told on the third pass; a host no one
# configured is unwatched on purpose.
bash "$C" record W-3 "{\"run\":\"run_aaa111\",\"root\":\"$T/root\",\"pr\":\"https://git.example.com/own/repo/pulls/99\"}"
bash "$C" record W-4 "{\"run\":\"run_aaa111\",\"root\":\"$T/root\",\"pr\":\"https://forge.example/own/repo/pulls/1\"}"
for i in 1 2 3; do bash "$C" watch >/dev/null 2>&1; done
has 'forgejo: a forge that stops answering is told' "$(bash "$C" events | grep W-3)" 'cannot read the PR state since'
check 'an unknown forge: no alert' "$(bash "$C" events | grep -c W-4)" 0

reset
fjpr open someone/repo; refused 'forgejo: a fork' 'from a fork' --pr "$FPR"
fjpr closed own/repo; refused 'forgejo: a closed PR' 'is closed, not open' --pr "$FPR"
refused 'forgejo: one it cannot read' \
  'could not read https://git.example.com/own/repo/pulls/43: forgejo at https://git.example.com did not answer' --pr https://git.example.com/own/repo/pulls/43

# --- the start skill hands an open PR over with adopt
if grep -q 'crew.sh" adopt <KEY> --pr' "$HERE/../skills/start/SKILL.md" || grep -q '"\$C" adopt <KEY> --pr' "$HERE/../skills/start/SKILL.md"; then
  ok 'start skill: names adopt'; else no 'start skill: names adopt'; fi

# --- effort (highness#490)
adopted() { reset; prview OPEN; out=$(bash "$C" adopt AB-7 --pr "$PR" --workspace "$T/new-AB-7" "$@" 2>&1); rc=$?; args=$(cat "$T/starts" 2>/dev/null); }
echo '{"crew":{"process":"P","model":"opus"}}' >"$T/user.json"
adopted; check "adopt: started with no effort chosen" "$rc" 0
hasnt 'adopt: no effort chosen, no flag' "$args" '--effort'
echo '{"crew":{"process":"P","model":"opus","effort":"high"}}' >"$T/user.json"
adopted; has 'adopt: crew.effort' "$args" '--model opus --effort high'
adopted --effort low
has 'adopt: the ticket'"'"'s effort wins' "$args" '--model opus --effort low'
check 'adopt: the effort is in the facts' "$(bash "$C" get AB-7 | jq -r .effort)" low
adopted --effort bogus
check 'adopt: a wrong effort refused' "$rc" 2
has 'adopt: a wrong effort is said' "$out" "effort 'bogus' is not one claude takes"
check 'adopt: and nothing started, created or recorded' "$args$(cat "$T/creates" 2>/dev/null)$(bash "$C" get AB-7)" ''

# --- the ticket's own model (highness#552)
adopted --model claude-opus-5-6
has 'adopt: the ticket'"'"'s model wins' "$args" '--model claude-opus-5-6 --effort high'
# An earlier worker on it, its facts closed since: the handover keeps what it started with.
again() { : >"$T/starts"; bash "$C" close AB-7 >/dev/null 2>&1; out=$(bash "$C" adopt AB-7 --pr "$PR" --workspace "$T/new-AB-7" "$@" 2>&1); args=$(cat "$T/starts"); }
adopted --model claude-sonnet-5-6 --effort medium; again
has 'adopt: keeps the model and effort of the closed start' "$args" '--model claude-sonnet-5-6 --effort medium'
has 'adopt: and says so' "$out" 'AB-7 keeps what its earlier worker started with'
check 'adopt: kept in the facts' "$(bash "$C" get AB-7 | jq -r '"\(.model) \(.effort)"')" 'claude-sonnet-5-6 medium'
adopted --model claude-sonnet-5-6 --effort medium; bash "$C" close AB-7 >/dev/null 2>&1
FAKE_FAIL=1 bash "$C" adopt AB-7 --pr "$PR" --workspace "$T/new-AB-7" >/dev/null 2>&1; : >"$T/starts"
bash "$C" adopt AB-7 --pr "$PR" --workspace "$T/new-AB-7" >/dev/null 2>&1
has 'adopt: a failed handover run again still keeps them' "$(cat "$T/starts")" '--model claude-sonnet-5-6 --effort medium'
again --model claude-opus-5-6
has 'adopt: a model given wins over the kept one' "$args" '--model claude-opus-5-6 --effort medium'
echo '{"crew":{"process":"P","agent":"codex","model":"gpt"}}' >"$T/user.json"; again
has 'adopt: another agent does not get the kept model' "$args" '--agent codex --model gpt'
# No earlier worker: the ticket's label, read from its tracker.
echo '{"crew":{"process":"P","model":"opus","small":{"model":"claude-sonnet-5-6","effort":"medium"}},"tracker":{"kind":"github","repo":"o/r"}}' >"$T/user.json"
sed 's|^  "pr view")|  "issue view") echo "{\\"number\\":7,\\"title\\":\\"t\\",\\"state\\":\\"OPEN\\",\\"url\\":\\"u\\",\\"labels\\":[{\\"name\\":\\"small\\"}]}" ;;\n&|' "$T/bin/gh" >"$T/gh.new" && cat "$T/gh.new" >"$T/bin/gh"
reset; prview OPEN; out=$(bash "$C" adopt r-7 --pr "$PR" --workspace "$T/new-AB-7" 2>&1)
has 'adopt: the label decides' "$(cat "$T/starts" 2>/dev/null)" '--model claude-sonnet-5-6 --effort medium'
# Two talks on the goal the pull request is linked to (lib/caps.sh, highness#666).
echo '{"crew":{"process":"P","inbox":true}}' >"$T/user.json"; reset; prview OPEN
bash "$HERE/../../hi/lib/goal.sh" open ship '{"done_criterion":"it ships","appetite":"2w"}' >/dev/null; bash "$C" link "$PR" ship 2>/dev/null
for k in T-1 T-2; do bash "$C" record $k "{\"title\":\"T\",\"root\":\"$T/root\",\"run\":\"run_aaa111\",\"dispatch\":\"ctx_$k\",\"parent\":\"ship\",\"asks\":\"file\"}"
  jq -nc '{title: "Which", text: "t", takes: "talk", undoable: true, depends_on: [], points: [{question: "A?", options: [{name: "A", loses: "x", leans_on: "a rule"}, {name: "B", loses: "y", leans_on: "a rule"}], recommended: "A", doubt: "d", shows: "s"}]}' >"$T/q.json"; bash "$C" ask $k "$T/q.json" >/dev/null 2>&1; done
out=$(bash "$C" adopt AB-7 --pr "$PR" --workspace "$T/new-AB-7" 2>&1); rc=$?
has 'adopt: a cap on what waits is said' "$out" 'AB-7: 2 or more talks wait on the goal ship'
check 'and it goes on' "$rc $(grep -c worker-start "$T/starts")" '0 1'

exit $fail
