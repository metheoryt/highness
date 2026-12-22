#!/usr/bin/env bash
# crew.sh take on a ticket in plain GitHub Issues, no tracker and no take command set: the label for
# work in progress and the lock comment (highness#404).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

git -C "$T/root" remote add origin https://github.com/acme/widgets.git
# One issue: its labels, state and comments are files. FAKE_NO_LABEL: the repo has no such label.
cat >"$T/bin/gh" <<'EOS'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/gh.log"
[ -z "${FAKE_DOWN:-}" ] || { echo 'HTTP 502' >&2; exit 1; }
one() { jq -nc --arg n "$1" --arg s "$(cat "$FAKE/issue.state")" --slurpfile l "$FAKE/labels" --argjson a "${FAKE_ASSIGNEES:-[]}" \
  '{number: ($n | tonumber), title: "Eight", url: "https://github.com/acme/widgets/issues/\($n)", state: $s,
    labels: ($l[0] | map({name: .})), assignees: $a, comments: [], body: "", createdAt: "2026-01-01T00:00:00Z"}'; }
case "$1 $2" in
  "issue list") one 8 | jq -c '[.]' ;;
  "issue view") one "$3" ;;
  "api user") echo me ;;
  "issue edit")
    while [ $# -gt 0 ]; do
      case "$1" in
        --add-label) [ -z "${FAKE_NO_LABEL:-}" ] || { echo "'$2' not found" >&2; exit 1; }
          jq -c --arg l "$2" '. + [$l]' "$FAKE/labels" >"$FAKE/l" && mv "$FAKE/l" "$FAKE/labels" ;;
        --remove-label) jq -c --arg l "$2" 'map(select(. != $l))' "$FAKE/labels" >"$FAKE/l" && mv "$FAKE/l" "$FAKE/labels" ;;
      esac; shift
    done ;;
  "issue comment") [ -z "${FAKE_NO_COMMENT:-}" ] || { echo 'HTTP 403' >&2; exit 1; }
    printf '%s ' "$5" >>"$FAKE/comments"; cat >>"$FAKE/comments" ;;
  *) exit 1 ;;
esac
EOS
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" FAKE="$T"

fresh() { # <labels> [<crew.autostart keys>]
  reset; rm -f "$T/gh.log" "$T/comments" "$T/starts.stop"; : >"$T/gh.log"; : >"$T/comments"
  echo "$1" >"$T/labels"; echo OPEN >"$T/issue.state"
  jq -n --arg root "$T/root" --argjson x "${2:-null}" '{crew: {autostart: ({enabled: true, root: $root, max_active: 1} + ($x // {}))}}' >"$HIGHNESS_CONFIG"
}
rec() { # <KEY> <repo> [<root>]
  bash "$C" record "$1" "$(jq -nc --arg r "$2" --arg root "${3:-$T/root}" --arg w "$T/ws/w9" '{repo: $r, root: $root, dispatch: "ctx_m", run: "run_aaa111", workspace: $w}')"
}
labels() { jq -r 'join(" ")' "$T/labels"; }
stopped() { [ -f "$T/starts.stop" ] && echo stopped || echo running; }
wrote() { grep -c 'issue edit\|issue comment\|issue reopen' "$T/gh.log"; }
LOCK='acme/widgets (agent) hi-crew took this ticket for workspace'

# --- autostart
fresh '["auto","ready"]'
out=$(bash "$C" autostart 2>&1)
has 'autostart: started' "$out" 'started	widgets-8'
check 'autostart: the lock comment, the workspace by its name' "$(cat "$T/comments")" "$LOCK w1, dispatch ctx_new1."
check 'autostart: in-progress is on, the other labels are the worker'"'"'s' "$(labels)" 'auto ready in-progress'
check 'autostart: recorded' "$(bash "$C" get widgets-8 | jq -r .taken_by)" github
spec=$(cat "$S/specs/widgets-8.md")
has 'the spec: its own lock is not taken for another worker'"'"'s' "$spec" 'names your dispatch is your own lock'
has 'the spec: the rest of the take step stays the worker'"'"'s' "$spec" 'Then take it per the team process'
bash "$C" take widgets-8 >/dev/null
check 'take again: no second comment' "$(grep -c 'issue comment' "$T/gh.log")" 1
bash "$C" close widgets-8 2>/dev/null
check 'close releases the lock' "$(labels)" 'auto ready'

fresh '["auto","In-Progress"]'
bash "$C" autostart >/dev/null 2>&1
check 'autostart: an issue in progress is no candidate' "$(starts)" 0

# --- the lock against another machine
fresh '["auto","in-progress"]'; rec widgets-8 acme/widgets
out=$(bash "$C" take widgets-8 --exclusive 2>&1); rc=$?
check 'exclusive, already in progress: exit 2' "$rc" 2
has 'exclusive, already in progress: says why' "$out" 'no longer ready (role active)'
check 'exclusive, already in progress: nothing written' "$(wrote)" 0
check 'exclusive, already in progress: the worker is stopped' "$(stopped)" stopped

# --- a start by hand
fresh '["ready"]'; rec widgets-8 "path:$T/root"
bash "$C" take widgets-8 >/dev/null 2>&1; rc=$?
check 'by hand: taken' "$rc $(cat "$T/comments")" "0 $LOCK w9, dispatch ctx_m."
fresh '["in-progress"]'; rec widgets-8 acme/widgets
FAKE_ASSIGNEES='[{"login":"bob"}]' bash "$C" take widgets-8 >/dev/null 2>&1; rc=$?
check 'by hand, in progress under someone else: exit 2, nothing written' "$rc $(wrote)" '2 0'
(cd "$T/root" && FAKE_ASSIGNEES='[{"login":"bob"}]' bash "$C" take --check widgets-8 >/dev/null 2>&1); rc=$?
check 'take --check says the same before the start' "$rc" 2
(cd "$T/root" && FAKE_ASSIGNEES='[{"login":"me"}]' bash "$C" take --check widgets-8 >/dev/null 2>&1); rc=$?
check 'take --check: their own is fine' "$rc" 0
fresh '[]'; echo CLOSED >"$T/issue.state"; rec widgets-8 acme/widgets
bash "$C" take widgets-8 >/dev/null 2>&1; rc=$?
check 'by hand, a closed issue: not reopened, the worker runs' "$rc $(wrote) $(stopped)" '1 0 running'

# --- what cannot be written never stops a worker
fresh '["auto"]'
out=$(FAKE_NO_LABEL=1 bash "$C" autostart 2>&1)
has 'no such label: started' "$out" 'started	widgets-8'
has 'no such label: said in the log' "$out" 'the label could not be set'
check 'no such label: the comment is there' "$(cat "$T/comments")" "$LOCK w1, dispatch ctx_new1."
fresh '["auto"]'
FAKE_NO_COMMENT=1 bash "$C" autostart >/dev/null 2>&1
check 'the comment fails: the label holds the lock, the worker runs' "$(labels) $(stopped)" 'auto in-progress running'
fresh '[]'; rec widgets-8 acme/widgets
FAKE_NO_LABEL=1 FAKE_NO_COMMENT=1 bash "$C" take widgets-8 --exclusive >/dev/null 2>&1; rc=$?
check 'nothing could be written: exit 1, not recorded, the worker runs' "$rc $(bash "$C" get widgets-8 | jq -r '.taken') $(stopped)" '1 null running'
fresh '[]'; rec widgets-8 acme/widgets
out=$(FAKE_DOWN=1 bash "$C" take widgets-8 --exclusive 2>&1); rc=$?
check 'the forge is down: exit 1, the worker runs' "$rc $(stopped)" '1 running'
has 'the forge is down: said' "$out" 'the issue was not read'

# --- not a GitHub ticket, or the take is off
fresh '[]'; rec AB-1 acme/widgets
bash "$C" take AB-1 >/dev/null 2>&1; rc=$?
check "another tracker's key: exit 1, nothing written" "$rc $(wrote)" '1 0'
fresh '[]' '{"take": false}'; rec widgets-8 acme/widgets
bash "$C" take widgets-8 >/dev/null 2>&1; rc=$?
check 'take false: exit 1, nothing written' "$rc $(wrote)" '1 0'
bash "$C" spec --key widgets-8 --title E --root "$T/root" >/dev/null 2>&1
check 'take false: the spec speaks of no lock' "$(grep -c 'own lock' "$S/specs/widgets-8.md")" 0

# --- an umbrella root: the issue is in the clone's repo; a clone with its own tracker is left alone
mkdir -p "$T/umb/gadgets/.claude"; git -C "$T/umb" init -q; git -C "$T/umb/gadgets" init -q
git -C "$T/umb/gadgets" remote add origin https://github.com/acme/gadgets.git
echo 'gadgets https://github.com/acme/gadgets.git' >"$T/umb/repos.txt"
fresh '[]'; rec gadgets-3 "path:$T/umb/gadgets" "$T/umb"
bash "$C" take gadgets-3 --exclusive >/dev/null 2>&1; rc=$?
check "umbrella: the clone's issue is locked" "$rc $(cat "$T/comments")" '0 acme/gadgets (agent) hi-crew took this ticket for workspace w9, dispatch ctx_m.'
fresh '["in-progress"]'
FAKE_ASSIGNEES='[{"login":"bob"}]' bash "$C" take --check gadgets-3 "$T/umb" >/dev/null 2>&1; rc=$?
check 'umbrella: take --check finds the clone by the key' "$rc" 2
echo '{"tracker": {"kind": "github"}}' >"$T/umb/gadgets/.claude/highness.json"
fresh '["in-progress"]'; rec gadgets-3 "path:$T/umb/gadgets" "$T/umb"
bash "$C" take gadgets-3 --exclusive >/dev/null 2>&1; rc=$?
check 'umbrella: a clone with tracker.kind github and no statuses: in progress is refused' "$rc $(wrote)" '2 0'
echo '{"tracker": {"kind": "jira", "base_url": "https://jira.example"}}' >"$T/umb/gadgets/.claude/highness.json"
fresh '[]'; rec gadgets-3 "path:$T/umb/gadgets" "$T/umb"
bash "$C" take gadgets-3 >/dev/null 2>&1; rc=$?
check 'umbrella: a clone with another tracker: exit 1, nothing written' "$rc $(wrote)" '1 0'

exit "$fail"
