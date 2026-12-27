#!/usr/bin/env bash
# crew.sh take when another machine takes the same ticket at the same moment (highness#730): the lock comment
# that stands first has it. And a take that failed is told as failed, whatever the close after it does.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

git -C "$T/root" remote add origin https://github.com/acme/widgets.git
# One issue. Its comments are lines of comments.jsonl; all of one second, as two machines' may be. `rival`:
# the lines another machine writes just before this one's comment; `after`: just after it.
cat >"$T/bin/gh" <<'EOS'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/gh.log"
one() { jq -nc --arg n "$1" --slurpfile l "$FAKE/labels" --slurpfile c "$FAKE/comments.jsonl" \
  '{number: ($n | tonumber), title: "Eight", url: "https://github.com/acme/widgets/issues/\($n)", state: "OPEN",
    labels: ($l[0] | map({name: .})), assignees: [], comments: $c, body: "", createdAt: "2026-01-01T00:00:00Z"}'; }
case "$1 $2" in
  "issue list") one 8 | jq -c '[.]' ;;
  "issue view") [ ! -e "$FAKE/deaf" ] || [ ! -s "$FAKE/comments.jsonl" ] || { echo 'HTTP 502' >&2; exit 1; }
    one "$3"; echo read >>"$FAKE/reads" ;;
  "issue edit")
    # Both machines have read before either writes.
    if [ -e "$FAKE/both" ]; then i=0; while [ "$(wc -l <"$FAKE/reads")" -lt 2 ] && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done; fi
    while [ $# -gt 0 ]; do
      case "$1" in
        --add-label) jq -c --arg l "$2" '. + [$l] | unique' "$FAKE/labels" >"$FAKE/l.$$" && mv "$FAKE/l.$$" "$FAKE/labels" ;;
        --remove-label) jq -c --arg l "$2" 'map(select(. != $l))' "$FAKE/labels" >"$FAKE/l.$$" && mv "$FAKE/l.$$" "$FAKE/labels" ;;
      esac; shift
    done ;;
  "issue comment")
    [ ! -e "$FAKE/rival" ] || { cat "$FAKE/rival" >>"$FAKE/comments.jsonl"; rm "$FAKE/rival"; }
    [ ! -e "$FAKE/mute" ] || { echo 'HTTP 403' >&2; [ ! -e "$FAKE/down" ] || mv "$FAKE/down" "$FAKE/deaf"; exit 1; }
    jq -Rsc '{body: rtrimstr("\n"), createdAt: "2030-01-01T00:00:00Z"}' >>"$FAKE/comments.jsonl"
    [ ! -e "$FAKE/landed" ] || { rm "$FAKE/landed"; echo 'HTTP 504' >&2; exit 1; }
    [ ! -e "$FAKE/after" ] || { cat "$FAKE/after" >>"$FAKE/comments.jsonl"; rm "$FAKE/after"; } ;;
  *) exit 1 ;;
esac
EOS
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" FAKE="$T"
lock() { jq -nc --arg w "$1" --arg d "$2" --arg c "${3:-2030-01-01T00:00:00Z}" '{createdAt: $c, body: "(agent) hi-crew took this ticket for workspace \($w), dispatch \($d)."}'; }
rec() { bash "$C" record widgets-8 "$(jq -nc --arg root "$T/root" --arg w "$T/ws/w9" --argjson x "${1:-null}" \
  '{repo: "acme/widgets", root: $root, dispatch: "ctx_m", run: "run_aaa111", workspace: $w} + ($x // {})')"; }
fresh() {
  reset; rm -f "$T/gh.log" "$T/reads" "$T/rival" "$T/after" "$T/deaf" "$T/mute" "$T/both" "$T/landed" "$T/down" "$T/starts.stop"
  : >"$T/comments.jsonl"; : >"$T/reads"; echo '["auto"]' >"$T/labels"
  jq -n --arg root "$T/root" '{crew: {autostart: {enabled: true, root: $root, max_active: 1}}}' >"$HIGHNESS_CONFIG"
}
labels() { jq -r 'join(" ")' "$T/labels"; }
stopped() { [ -f "$T/starts.stop" ] && echo stopped || echo running; }
facts() { bash "$C" get widgets-8 >/dev/null 2>&1 && echo open || echo closed; }

for how in github tracker; do
  [ "$how" = github ] && echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json" \
    || echo '{"crew": {"process": "Team process."}, "tracker": {"kind": "github", "statuses": {"in-progress": "active"}}}' >"$T/root/.claude/highness.json"

  fresh; rec; lock w5 ctx_r >"$T/rival"
  out=$(bash "$C" take widgets-8 --exclusive 2>&1); rc=$?
  check "$how, another was first: exit 2, the worker stopped, its facts closed" "$rc $(stopped) $(facts)" '2 stopped closed'
  has "$how, another was first: says who has it" "$out" 'workspace w5, dispatch ctx_r'
  check "$how, another was first: the label stays, it is the other's" "$(labels)" 'auto in-progress'
  has "$how, another was first: said on the ticket" "$(tail -1 "$T/comments.jsonl")" 'workspace w5, dispatch ctx_r. That lock was first: dispatch ctx_m stops'

  fresh; rec; lock w5 ctx_r >"$T/after"
  bash "$C" take widgets-8 --exclusive >/dev/null 2>&1; rc=$?
  check "$how, another came second: taken, the worker runs" "$rc $(stopped)" '0 running'

  fresh; rec; lock w1 ctx_old 2029-01-01T00:00:00Z >"$T/comments.jsonl"
  bash "$C" take widgets-8 --exclusive >/dev/null 2>&1; rc=$?
  check "$how, a lock of an earlier round was there before: taken" "$rc $(stopped)" '0 running'

  fresh; rec; : >"$T/deaf"
  out=$(bash "$C" take widgets-8 --exclusive 2>&1); rc=$?
  check "$how, the ticket cannot be read back: taken, the worker runs" "$rc $(stopped)" '0 running'
  has "$how, the ticket cannot be read back: said" "$out" 'could not be read back'

  fresh; rec; lock w5 ctx_r >"$T/rival"; : >"$T/mute"
  out=$(bash "$C" take widgets-8 --exclusive 2>&1); rc=$?
  check "$how, another has it and this one's comment fails: exit 2, stopped, the ticket not given back" "$rc $(stopped) $(labels)" '2 stopped auto in-progress'
  has "$how, another has it and this one's comment fails: says who" "$out" 'workspace w5, dispatch ctx_r'

  fresh; rec; : >"$T/landed"
  bash "$C" take widgets-8 --exclusive >/dev/null 2>&1; rc=$?
  check "$how, the comment is there though its answer was lost: taken" "$rc $(stopped) $(labels)" '0 running auto in-progress'
  fresh; rec; lock w5 ctx_r >"$T/rival"; : >"$T/landed"
  bash "$C" take widgets-8 --exclusive >/dev/null 2>&1; rc=$?
  check "$how, the same with another first: exit 2, stopped" "$rc $(stopped) $(labels)" '2 stopped auto in-progress'
  has "$how, the same with another first: said on the ticket" "$(tail -1 "$T/comments.jsonl")" 'That lock was first: dispatch ctx_m stops'

  # A start cut off after its comment, finished later: the same question.
  fresh; rec '{"starting": {"id": "x", "asked": "2029-06-01T00:00:00Z"}}'; { lock w5 ctx_r; lock w9 ctx_m; } >"$T/comments.jsonl"
  bash "$C" take widgets-8 --finish >/dev/null 2>&1; rc=$?
  check "$how, finished later, another was first: exit 2, stopped" "$rc $(stopped)" '2 stopped'
  has "$how, finished later, another was first: said on the ticket" "$(tail -1 "$T/comments.jsonl")" 'workspace w5, dispatch ctx_r. That lock was first: dispatch ctx_m stops'
  # Jira gives its times with an offset: this lock is of an hour before the start.
  fresh; rec '{"starting": {"id": "x", "asked": "2029-06-01T00:00:00Z"}}'; { lock w1 ctx_old 2029-06-01T04:00:00.000+0500; lock w9 ctx_m 2029-06-01T05:01:00.000+0500; } >"$T/comments.jsonl"
  bash "$C" take widgets-8 --finish >/dev/null 2>&1; rc=$?
  check "$how, finished later, an earlier round's lock in another time zone: taken" "$rc $(stopped)" '0 running'
  fresh; rec '{"starting": {"id": "x", "asked": "2029-06-01T00:00:00Z"}}'; { lock w1 ctx_old 2029-01-01T00:00:00Z; lock w9 ctx_m; lock w5 ctx_r; } >"$T/comments.jsonl"
  bash "$C" take widgets-8 --finish >/dev/null 2>&1; rc=$?
  check "$how, finished later, this one was first: taken, no second comment" "$rc $(stopped) $(wc -l <"$T/comments.jsonl" | tr -d ' ')" '0 running 3'

  # Two machines at once: two states, one issue, both read before either writes.
  fresh; rec; : >"$T/both"
  HIGHNESS_STATE="$T/state2" rec '{"dispatch": "ctx_2"}'
  HIGHNESS_STATE="$T/state2" bash "$C" take widgets-8 --exclusive >/dev/null 2>&1 & p=$!
  bash "$C" take widgets-8 --exclusive >/dev/null 2>&1; rc=$?
  wait "$p"; rc2=$?
  check "$how, two machines at once: one of them has it" "$(printf '%s\n' "$rc" "$rc2" | sort | tr '\n' ' ')" '0 2 '
  rm -rf "$T/state2"
done

for take in null false; do   # with a tracker's take, and with none
  [ "$take" = null ] && echo '{"crew": {"process": "P."}, "tracker": {"kind": "github"}}' >"$T/root/.claude/highness.json" || echo '{"crew": {"process": "P."}}' >"$T/root/.claude/highness.json"
  has 'the spec: what a later lock of another means' "$(bash "$C" spec --key widgets-8 --title E --root "$T/root" 2>/dev/null | tr '\n' ' ' | tr -s ' ')" 'the ticket says which lock was first'
done
echo '{"crew": {"process": "P."}, "tracker": {"kind": "github"}}' >"$T/root/.claude/highness.json"
fresh; rec; lock w5 ctx_r >"$T/rival"; : >"$T/mute"; : >"$T/down"
printf '#!/bin/sh\n[ "$1 $2" != "orchestration send" ] || exit 1\nexec "%s" "$@"\n' "$T/bin/fakeorca" >"$T/bin/noorca"; chmod +x "$T/bin/noorca"
rm -rf "$S/watch/due"
out=$(ORCA_CLI_COMMAND="$T/bin/noorca" bash "$C" take widgets-8 --exclusive 2>&1); rc=$?
check 'the comment fails and the ticket cannot be read: stopped, the ticket not given back' "$rc $(stopped) $(labels)" '2 stopped auto in-progress'
has 'and that is said' "$out" 'whether another machine has the ticket is not known'
# No later look sees the end of it: with a cause, the item about it would close by itself (pass_gone).
check 'and it is told as what only a person ends' "$(cat "$S"/watch/due/*.json | jq -r '.cause // "none"')" none
echo '{"crew": {"process": "P."}}' >"$T/root/.claude/highness.json"
fresh; rec; lock w5 ctx_r >"$T/rival"; : >"$T/mute"; : >"$T/down"
has 'no tracker set, the comment fails and the issue cannot be read: said that another would not be seen' "$(bash "$C" take widgets-8 --exclusive 2>&1)" 'would not be seen'
fresh; : >"$T/deaf"
has 'the ticket cannot be read back: autostart notes it in its log' "$(bash "$C" autostart 2>&1)" 'its lock: the ticket could not be read back'
# Two of one second, told apart by the fraction.
fresh; rec '{"starting": {"id": "x", "asked": "2029-06-01T00:00:00Z"}}'; { lock w9 ctx_m 2029-06-01T05:01:00.900+0500; lock w5 ctx_r 2029-06-01T00:01:00.100Z; } >"$T/comments.jsonl"
bash "$C" take widgets-8 --finish >/dev/null 2>&1; rc=$?
check 'the same second, the other earlier in it: exit 2' "$rc" 2

# The one that has it closes: what the other said is no later worker's lock.
echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"
fresh; rec; bash "$C" take widgets-8 --exclusive >/dev/null 2>&1
{ lock other-name ctx_r; jq -nc '{createdAt: "2030-01-01T00:00:01Z", body: "(agent) hi-crew took this ticket for workspace w9, dispatch ctx_m. That lock was first: dispatch ctx_r stops."}'; } >>"$T/comments.jsonl"
bash "$C" close widgets-8 >/dev/null 2>&1
check 'the first one closes: its label comes off' "$(labels)" auto

# --- the take failed, the worker was stopped, and the close after it could not be done
echo '{"crew": {"process": "Team process."}, "tracker": {"kind": "github", "statuses": {"in-progress": "active"}}}' >"$T/root/.claude/highness.json"
fresh; : >"$T/mute"
# Another process holds the ticket's short lock from the stop on.
cat >"$T/bin/heldorca" <<EOS
#!/bin/sh
[ "\$2" != worker-stop ] || mkdir -p "$S/starting/widgets-8.lock"
exec "$T/bin/fakeorca" "\$@"
EOS
chmod +x "$T/bin/heldorca"
out=$(ORCA_CLI_COMMAND="$T/bin/heldorca" bash "$C" autostart 2>&1)
check 'the close fails: the worker was stopped' "$(stopped)" stopped
hasnt 'the close fails: not logged as started' "$out" 'started	widgets-8'
has 'the close fails: logged as failed, with the reason' "$out" 'failed	widgets-8	could not take the ticket (the lock comment failed'
has 'the close fails: the coordinator hears that its facts stay open, and the way on' "$(cat "$T/starts.send")" 'crew.sh close widgets-8'
hasnt 'the close fails: nor told as started' "$(cat "$T/starts.send")" 'started by autostart'

exit "$fail"
