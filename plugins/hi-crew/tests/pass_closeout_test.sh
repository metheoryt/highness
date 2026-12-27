#!/usr/bin/env bash
# A ticket that ends with no pull request, under a Run the watch holds itself (lib/pass.sh, lib/closeout.sh,
# highness#660): closed out like a merged one, its issue never closed, its workspace gone only with nothing to lose.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_closeout.sh"
O="$T/origin.git"; G=(git -c user.name=t -c user.email=t@t)
# The forge: $T/pr.json when there is one, else none; no answer while $T/noforge is there.
cat >"$T/bin/view" <<'SH'
#!/bin/sh
[ ! -e "$FAKE/noforge" ] || exit 1
cat "$FAKE/pr.json" 2>/dev/null || echo '{"state":"none"}'
SH
chmod +x "$T/bin/view"
conf() { jq -nc --argjson c "$1" '{crew: ({close_out: true, inbox: true} + $c), forge: {commands: {pr_view: "view {{BRANCH}} {{PR}}"}}}' >"$HIGHNESS_CONFIG"; }
# A worker of run_a that reported with no pull request, on a clean branch of the trunk. wt.sh keeps it, as it does.
none() {
  setup "$1"; conf '{"unattended":true}'
  mkdir -p "$S/pass"; jq -nc --arg r "$T/root" '{root: $r, run: "run_a", handle: "term_c", mine: true}' >"$S/pass/p.json"
  rm -rf "$O" "$T/ws" "$T/pr.json"; git init -q --bare -b main "$O"; git clone -q "$O" "$T/ws" 2>/dev/null
  (cd "$T/ws" && git checkout -q -b main 2>/dev/null; "${G[@]}" commit -q --allow-empty -m one && git push -q origin main && git remote set-head origin main && git checkout -q -b "b-$1")
  printf 'no-pr' >"$T/unsafe"
  bash "$C" record "$K" "$(jq -nc --arg r "$T/root" --arg w "$T/ws" '{pr: "", unattended: true}')"
  echo m1 >"$S/watch/$K.mail"
}
out() { bash "$C" close-out >"$T/err" 2>&1; }
items() { cat "$S"/inbox/*/*.json 2>/dev/null | jq -r 'select(.closed == null) | "\(.kind): \(.title)"'; }
filed() { mkdir -p "$S/inbox/$K"; jq -nc --arg k "$K" '{id: "r-1", kind: "report", ticket: $k, dispatch: "ctx_a", closed: {at: "x", how: "nothing left"}}' >"$S/inbox/$K/r-1.json"; }

none 31; filed; out
check 'reported with no pull request: closed out, its issue left open, its label off' "$(state)" 'closed gone OPEN bug'
has 'told in the log' "$(told)" 'closed out with no pull request'
has 'its open issue named there' "$(told)" 'its issue stays open'
has 'and, with nothing said on it, in an item' "$(items)" 'its issue is still open'
echo CLOSED >"$T/issue"; bash "$C" stand-sweep; check 'the issue closed: the item is gone' "$(items)" ''

none 32; filed; echo '[{"createdAt":"2099-01-01T00:00:00Z","body":"(agent) already done in #9","author":{"login":"x"}}]' >"$T/comments"; out
check 'its issue says what it waits for: no item' "$(state)|$(items)" 'closed gone OPEN bug|'
none 33; filed; echo '[{"createdAt":"2099-01-01T00:00:00Z","body":"(agent) hi-crew took this ticket for workspace w, dispatch c.","author":{"login":"x"}}]' >"$T/comments"; out
has "the lock's own comment says nothing" "$(items)" 'its issue is still open'

none 34; out; has 'a report that did not say what it leaves: its item stays, the rest is closed' "$(items)|$(state)" 'report: reported: merged'
none 35; filed; (cd "$T/ws" && "${G[@]}" commit -q --allow-empty -m mine); out
check 'a commit the trunk lacks: the workspace stays, the ticket is closed' "$(facts) $(place)" 'closed there'
has 'and that is an item' "$(items)" 'its workspace stays'
none 36; filed; printf 'no-pr dirty' >"$T/unsafe"; out; check 'uncommitted changes: it stays' "$(facts) $(place)" 'closed there'

none 48; filed; mv "$O" "$O.off"; out; mv "$O.off" "$O"; check 'origin does not answer: nothing is claimed of its commits, asked again' "$(facts) $(place)" 'open there'
none 49; filed; printf 'no-pr\tx\nunsafe\tunpushed' >"$T/unsafe"; mv "$O" "$O.off"; out; mv "$O.off" "$O"; check 'the same with commits it cannot place: asked again' "$(facts) $(place)" 'open there'
none 51; filed; printf 'no-pr\tx\nunsafe\tleft\tx\nunsafe\tbusy' >"$T/unsafe"; mv "$O" "$O.off"; out; mv "$O.off" "$O"; check 'the same with a session at work: asked again' "$(facts) $(place)" 'open there'
none 50; filed; git -C "$T/ws" config remote.origin.followRemoteHEAD never; git -C "$T/ws" remote set-head origin -d; out; check 'no origin/HEAD: asked again' "$(facts) $(place)" 'open there'
none 47; filed; : >"$T/ws/new"; out; check 'a file no commit holds, begun after wt.sh looked: it stays' "$(facts) $(place)" 'closed there'

none 37; filed; echo '{"url":"https://github.com/team/proj/pull/7","state":"open"}' >"$T/pr.json"; out
check 'its branch has a pull request after all: not closed out' "$(facts) $(place)" 'open there'
none 38; filed; : >"$T/noforge"; out; check 'the forge does not say: not now' "$(facts) $(place) $(items)" 'open there '
out; out; has 'the third time: an item' "$(items)" 'could not close it out'; rm "$T/noforge"
# Its .git gone, inside another checkout: git there would answer for that one's branch (highness#613).
none 39; filed; rm -rf "$T/ws/.git"; git init -q -b main "$T"; out
check 'a broken workspace: not closed out' "$(facts) $(place)" 'open there'
out; out; has 'the third time: an item that says why' "$(cat "$S"/inbox/*/*.json)" 'workspace is broken'; rm -rf "$T/.git"
none 40; filed; rm -rf "$T/ws/.git"; echo 'none ctx_a' >"$S/watch/$K.closeout"; out; out; out
check 'broken since a look that found no pull request: closed, its folder stays' "$(facts) $(place)" 'closed there'
# With a second remote it may be a fork, whose pull request is in the parent: GitHub is asked of both.
none 46; filed; git -C "$T/ws" remote add upstream https://github.com/up/proj.git; out
check 'a fork, and GitHub did not say: not now' "$(facts) $(place)" 'open there'
echo '[]' >"$T/prlist"; out; check 'a fork with no pull request in either: closed out' "$(facts) $(place)" 'closed gone'; rm "$T/prlist"

# Merged before the ticket was started, on a branch of the same name: an earlier round's (highness#731).
none 52; filed; echo '{"url":"https://github.com/team/proj/pull/7","state":"merged","ended":"2020-01-01T00:00:00Z"}' >"$T/pr.json"; out
check "an earlier round's pull request is not its own: closed out as with none" "$(facts) $(place)" 'closed gone'
none 53; filed; git -C "$T/ws" remote add upstream https://github.com/up/proj.git
echo '[{"number":7,"url":"https://github.com/up/proj/pull/7","closedAt":"2020-01-01T00:00:00Z"}]' >"$T/prlist"; out
check "nor is one in a fork's parent" "$(facts) $(place)" 'closed gone'; rm "$T/prlist"

# A tracker other than GitHub Issues, whose ticket reads well: its status is not the close-out's to ask about.
printf '#!/bin/sh\ncat >/dev/null; echo asked >>"$FAKE/curl.log"\necho %s; printf 200\n' \
  "'"'{"key":"PROJ-48","fields":{"summary":"T","status":{"name":"Open","statusCategory":{"key":"new"}},"labels":[],"comment":{"comments":[]}}}'"'" >"$T/bin/curl"; chmod +x "$T/bin/curl"
none 48; filed; conf '{"unattended":true}'; jq '. + {trackers: {"jira.example": {email: "a@b", token_command: "echo t"}}}' "$HIGHNESS_CONFIG" >"$T/c" && mv "$T/c" "$HIGHNESS_CONFIG"
printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"},"tracker":{"kind":"jira","base_url":"https://jira.example"}}' >"$T/root/.claude/highness.local.json"; out
check 'a ticket in another tracker: closed out, no item about its issue' "$(facts) $(place)|$(items)" 'closed gone|'
printf '{"crew":{"pr_state":"cat {{ROOT}}/state.json"}}' >"$T/root/.claude/highness.local.json"

none 39; filed; printf '%s' "$REPORT" | sed 's/succeeded/failed/' >"$T/inbox"; out; check 'a failure reported: stays with the person' "$(facts) $(place)" 'open there'
none 40; filed; conf "{}"; out; check 'with the setting off: as before' "$(state)" 'open there OPEN in-progress bug'

none 41; filed; bash "$C" record "$K" '{"unattended":null}'; out; check 'started before the watch held its Run: left to the person' "$(facts) $(place)" 'open there'
none 42; filed; rm -rf "$T/ws"; echo 'none ctx_a' >"$S/watch/$K.closeout"; out; check 'cut off after its workspace was removed: finished by the next' "$(facts)" closed
none 43; filed; rm -rf "$T/ws"; out; check 'removed by hand: not closed on a guess' "$(facts)" open
none 44; filed; out; echo '[{"createdAt":"2099-01-01T00:00:00Z","body":"waits for a key","author":{"login":"x"}}]' >"$T/comments"
bash "$C" stand-sweep; check 'its issue says since what it waits for: the item is gone' "$(items)" ''

exit "$fail"
