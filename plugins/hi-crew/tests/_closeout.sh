# _closeout.sh — the shared start of the closeout*_test.sh files: crew.sh watch closes out a ticket whose PR merged and whose worker reported (lib/closeout.sh, highness#619):
# the issue, the workspace, the report told, the facts. Fakes: orca, wt.sh, gh, crew.pr_state.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" HI_CLAUDE_DIRS="$T/acct" FAKE="$T"
export HI_CLOSEOUT_FOREGROUND=1 HI_LOST_FOREGROUND=1 HI_WORKER_TTL=0
unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
mkdir -p "$T/bin" "$T/root/.claude"
git -C "$T/root" init -q && git -C "$T/root" remote add origin https://github.com/team/proj.git
S="$T/state/crew"

# die-now: the runner dies, and with it the group the ticket is worked in, this fake included.
cat >"$T/bin/die-now" <<'SH'
#!/bin/sh
kill -9 "$(cat "$FAKE/state/crew/watch/closeout.lock/pid")"; kill -9 0
SH
cat >"$T/bin/orca" <<'SH'
#!/bin/sh
row() { printf '{"dispatchId":"%s","state":"%s","stage":"settled","liveness":"unverifiable","terminal":"t_w","workspace":"r::%s"}' "$1" "$(cat "$FAKE/dstate")" "$FAKE/ws"; }
case "$1 $2" in
  "orchestration worker-show") printf '{"ok":true,"result":%s}\n' "$(row "$4")" ;;
  "orchestration worker-list") printf '{"ok":true,"result":{"workers":[%s]}}\n' "$(row "$(cat "$FAKE/disp")")" ;;
  "orchestration inbox") jq -c '{ok: true, result: {messages: .}}' "$FAKE/inbox" ;;
  "orchestration send") printf '%s\n' "$*" >>"$FAKE/sent"; [ ! -e "$FAKE/kill.send" ] || { rm "$FAKE/kill.send"; "$FAKE/bin/die-now"; }
    [ ! -e "$FAKE/norun" ] || { echo '{"ok":false,"error":{"code":"run_not_found"}}'; exit 1; }
    echo '{"ok":true}' ;;
  "terminal list") jq -nc --arg w "$FAKE/ws" --arg a "$(cat "$FAKE/agents")" '{ok: true, result: {terminals: ($a | split(" ")
    | map(select(. != "") | {handle: ., worktreePath: $w, connected: true, writable: true, agentIdentity: "claude"}))}}' ;;
  "worktree ps") echo '{"ok":true,"result":{"worktrees":[]}}' ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
SH
# wt.sh: `unsafe` holds the code it refuses with.
cat >"$T/bin/wt.sh" <<'SH'
#!/bin/sh
[ "$3" = remove-if-safe ] || exit 0
echo "$4" >>"$FAKE/wt.log"
[ ! -s "$FAKE/unsafe" ] || [ "$(cat "$FAKE/unsafe") ${5:-}" = "no-pr --no-pr" ] || { printf 'unsafe\t%s\twhy %s\n' "$(cat "$FAKE/unsafe")" "$(cat "$FAKE/unsafe")"; exit 3; }
rm -rf "$4"
[ ! -e "$FAKE/restart" ] || sh "$FAKE/restart"
[ ! -e "$FAKE/kill.wt" ] || { rm "$FAKE/kill.wt"; "$FAKE/bin/die-now"; }
SH
cat >"$T/bin/gh" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/gh.log"
[ ! -f "$FAKE/down" ] || { echo 'HTTP 502' >&2; exit 1; }
[ ! -f "$FAKE/slow" ] || sleep 60
# `nogh` holds the words of the one call that gets no answer.
[ ! -f "$FAKE/nogh" ] || case "$*" in *"$(cat "$FAKE/nogh")"*) echo 'HTTP 502' >&2; exit 1 ;; esac
case "$1 $2" in
  "pr view") jq -nc --arg c "$(cat "$FAKE/closes")" '{closingIssuesReferences: ($c | split(" ") | map(select(. != "") | {url: "https://github.com/team/proj/issues/\(.)"}))}' ;;
  "pr list") cat "$FAKE/prlist" || exit 1 ;;
  "issue view") case "$*" in *stateReason*) jq -nc --arg r "$(cat "$FAKE/reason")" '{stateReason: $r}'; exit 0 ;; esac
    jq -nc --arg n "$3" --arg s "$(cat "$FAKE/issue")" --slurpfile l "$FAKE/labels" --slurpfile c "$FAKE/comments" '{number: ($n | tonumber), title: "T",
      url: "https://github.com/team/proj/issues/\($n)", state: $s, labels: ($l[0] | map({name: .})), comments: $c[0], assignees: [], body: ""}' ;;
  "issue close") echo CLOSED >"$FAKE/issue"
    [ ! -e "$FAKE/kill.gh" ] || { rm "$FAKE/kill.gh"; "$FAKE/bin/die-now"; } ;;
  "issue edit") while [ $# -gt 0 ]; do [ "$1" != --remove-label ] || rm=$2; shift; done
    jq -c --arg r "$rm" 'map(select(. != $r))' "$FAKE/labels" >"$FAKE/l" && mv "$FAKE/l" "$FAKE/labels" ;;
  *) exit 1 ;;
esac
SH
chmod +x "$T/bin/die-now" "$T/bin/orca" "$T/bin/wt.sh" "$T/bin/gh"
export PATH="$T/bin:$PATH" ORCA_CLI_COMMAND="$T/bin/orca" HI_WT_SH="$T/bin/wt.sh"
printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"}}' >"$T/root/.claude/highness.local.json"
echo '{"state":"merged","head":"abc"}' >"$T/root/state.json"

REPORT='[{"id":"m1","run_id":"run_a","type":"worker_done","created_at":"2026-01-02T00:00:00Z","subject":"merged","body":"Did it.\nLeft: run the \"live\" check.","payload":"{\"dispatchId\":\"ctx_a\",\"outcome\":\"succeeded\"}"}]'
on() { printf '{"crew":{"close_out":true}}' >"$HIGHNESS_CONFIG"; }
# A merged and reported ticket on issue <n>, its PR closing it; everything else at rest.
setup() { # <KEY number>
  rm -rf "$T/state" "$T/down" "$T/norun" "$T/restart" "$T/nogh" "$T/slow" "$T"/kill.*; mkdir -p "$S/handles" "$S/watch" "$T/ws/.git"; on
  echo "[]" >"$T/comments"; rm -f "$T/pr.json" "$T/noforge"
  : >"$T/sent"; : >"$T/gh.log"; : >"$T/wt.log"; : >"$T/unsafe"; : >"$T/reason"
  echo term_c >"$S/handles/run_a"; echo t_w >"$T/agents"; echo ctx_a >"$T/disp"; echo succeeded >"$T/dstate"
  echo "$1" >"$T/closes"; echo OPEN >"$T/issue"; echo '["in-progress","bug"]' >"$T/labels"; printf '%s' "$REPORT" >"$T/inbox"
  K="proj-$1"
  bash "$C" record "$K" "$(jq -nc --arg r "$T/root" --arg w "$T/ws" '{repo: "team/proj", root: $r, dispatch: "ctx_a", run: "run_a",
    workspace: $w, pr: "https://github.com/team/proj/pull/9"}')"
}
watch() { bash "$C" watch >/dev/null 2>&1; }
# The runner alone, after a look that saw the merge: a whole look takes seconds.
pass() {
  jq -nc '{state: "merged", pr: "https://github.com/team/proj/pull/9"}' >"$S/watch/$K.json"
  bash "$C" close-out >/dev/null 2>&1
}
facts() { bash "$C" get --last "$K" >/dev/null 2>&1 && echo open || echo closed; }
place() { [ -d "$T/ws" ] && echo there || echo gone; }
state() { echo "$(facts) $(place) $(cat "$T/issue") $(jq -r 'join(" ")' "$T/labels")"; }
# A report as the log keeps it, once a coordinator handled it.
logged() { bash "$HERE/../lib/register.sh" log append "$(jq -nc --arg k "$K" --arg d "$1" --arg o "$2" --arg s "$3" --arg at "$4" '{kind: "report", entry: $k, crew: "worker_done", dispatch: $d, outcome: $o, did: $s, at: $at}')"; }
told() { cut -f5 "$S/watch/events" 2>/dev/null | grep -v '^PR ' ; }
DONE='closed gone CLOSED bug'
