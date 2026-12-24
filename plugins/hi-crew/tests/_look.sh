# _look.sh — what the look tests share (sourced): a repo with a pull request, a fake claude, a fake gh
# and fake usage figures; git is real.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd -P "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HOME="$T/home" HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" ORCA_TERMINAL_HANDLE=term_coord
export HI_WT_SH="$T/no-wt.sh" CLAUDE_CONFIG_DIR="$T/ccd" FAKE_T="$T" TMPDIR="$T/tmp" HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/usage"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset ORCA_AGENT_SESSION_ID HI_NO_BIND ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL HI_LOOK_TIMEOUT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }

PR=https://github.com/acme/lib/pull/7
W="$T/ws"; mkdir -p "$T/bin" "$T/tmp" "$T/ccd/projects/x" "$HOME" "$W"
git init -q --bare "$T/origin.git"; git init -q "$W"; git -C "$W" checkout -q -b main; git -C "$W" remote add origin "$T/origin.git"
echo base >"$W/a.sh"; echo '.claude/' >"$W/.gitignore"; git -C "$W" add -A; git -C "$W" commit -qm base; git -C "$W" push -q origin main
git -C "$W" checkout -q -b work
lines() { awk -v n="$1" -v t="$2" 'BEGIN { for (i = 1; i <= n; i++) print t, i }'; }
push() { git -C "$W" add -A; git -C "$W" commit -qm "$1"; git -C "$W" push -q origin work; }
again() { # a fresh ticket on a fresh branch
  rm -rf "$T/state" "$T/called"; git -C "$W" checkout -q main; git -C "$W" branch -qD work; git -C "$W" checkout -q -b work; git -C "$W" push -qf origin work
  bash "$C" record lib-3 "{\"workspace\":\"$W\",\"root\":\"$W\",\"pr\":\"$PR\",\"url\":\"https://github.com/acme/lib/issues/3\"}"
}
usage() { jq -n --argjson w "$1" '{five_hour: {utilization: 7, resets_at: null}, seven_day: {utilization: $w, resets_at: null}, limits: []}' >"$T/usage"; }

# gh: the PR at origin's work branch, who reviews it ($T/who), its description ($T/body), the ticket.
cat >"$T/bin/gh" <<'SH'
#!/bin/sh
case "$*" in
  *'--json author,'*) [ -e "$FAKE_T/ghfail" ] && exit 1; cat "$FAKE_T/who" ;;
  *'--json body'*) cat "$FAKE_T/body" ;;
  'pr view'*) jq -n --arg h "$(git -C "$FAKE_T/origin.git" rev-parse work)" '{number: 7, url: "u", state: "OPEN", isDraft: false, headRefOid: $h, headRefName: "work", baseRefName: "main", isCrossRepository: false, title: "t"}' ;;
  'issue view'*) echo "$*" >>"$FAKE_T/asked"; [ -e "$FAKE_T/noticket" ] && exit 1; cat "$FAKE_T/ticket" ;;
  *) exit 1 ;;
esac
SH
# claude: keeps what it was given and a copy of what it could read; answers $T/says1, then $T/says2.
cat >"$T/bin/claude" <<'SH'
#!/bin/sh
printf '%s\n' "$*" | tr '\n' ' ' >>"$FAKE_T/called"; echo >>"$FAKE_T/called"
n=1; id=''
while [ $# -gt 0 ]; do case "$1" in --resume) n=2; id=$2 ;; --session-id) id=$2 ;; esac; shift; done
cat >"$FAKE_T/got$n"; printf '%s' "${ANTHROPIC_API_KEY:-unset}" >"$FAKE_T/key"
echo turn >>"$CLAUDE_CONFIG_DIR/projects/x/$id.jsonl"; [ "$n" = 1 ] || wc -l <"$CLAUDE_CONFIG_DIR/projects/x/$id.jsonl" | tr -d ' ' >"$FAKE_T/turns"
[ "$n" = 2 ] || { rm -rf "$FAKE_T/seen"; cp -R . "$FAKE_T/seen"; }
[ ! -e "$FAKE_T/slow$n" ] || sleep 30
sed "s#TREE#$(pwd -P)#g" "$FAKE_T/says$n" | jq -Rs '{type: "result", is_error: false, result: ., modelUsage: {"claude-opus-5-6": {}, "claude-haiku-5-5": {}}}'
SH
# orca: knows one repo, r1, which is acme/lib.
cat >"$T/bin/orca" <<'SH'
#!/bin/sh
case "$*" in 'repo show --repo id:r1 '*) echo '{"ok": true, "result": {"repo": {"gitRemoteIdentity": {"canonicalKey": "github.com/acme/lib"}}}}' ;; *) exit 1 ;; esac
SH
chmod +x "$T/bin/gh" "$T/bin/claude" "$T/bin/orca"; export PATH="$T/bin:$PATH" ORCA_CLI_COMMAND="$T/bin/orca"
calls() { if [ -e "$T/called" ]; then wc -l <"$T/called" | tr -d ' '; else echo 0; fi; }
look() { bash "$C" look lib-3 2>&1; }
rec() { bash "$HERE/../lib/register.sh" log read --kind report | jq -c 'select(.crew == "look")' | tail -1 | jq -c "$1"; }
nobody() { echo '{"author": {"login": "me"}, "reviews": [], "reviewRequests": [], "reviewDecision": ""}' >"$T/who"; }
says() {
  echo 'Here it is: {"questions": [{"where": "a.sh:1", "text": "What does @bob see\nwhen `a` is empty?"}], "defects": [{"where": "TREE/a.sh:2", "text": "It breaks."}]}' | sed 's/\\n/\\\\n/' >"$T/says1"
  sed -i.bak 's/\\\\n/\\n/' "$T/says1"; echo '{"defects": [{"where": "b.sh:9", "text": "The caller is missed."}]}' >"$T/says2"
}
merge='{"crew":{"merge":"on_green"}}'; echo "$merge" >"$HIGHNESS_CONFIG"
nobody; says; usage 30
jq -n '{number: 3, title: "Do the thing", body: "The need.", state: "OPEN", labels: [], assignees: [], url: "u", updatedAt: "", createdAt: "",
  comments: [{author: {login: "me"}, createdAt: "", body: "@boss (agent, codex) my plan is Z"}, {author: {login: "me"}, createdAt: "", body: "(agent) my direction is X"}, {author: {login: "me"}, createdAt: "", body: "(agent) hi-crew took this ticket for workspace w, dispatch d."}, {author: {login: "boss"}, createdAt: "", body: "Keep it small."}]}' >"$T/ticket"
printf '## What\nI reasoned that Y.\n\n## Verified\n- ran it at abc123\n- ```sh\n# a comment\n~~~\n```\n```one line```\nafter the block\n\n### More\n- and that\n\n## Not covered\nZ\n' >"$T/body"
ans() { printf '%s' "$1" >"$T/ans"; bash "$C" look-answer lib-3 "$T/ans" 2>&1; }
