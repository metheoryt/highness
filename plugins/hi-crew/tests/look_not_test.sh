#!/usr/bin/env bash
# lib/look.sh (highness#611): the changes that go without a look, and a look that could not run.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_look.sh"

# --- without it
mkdir -p "$W/tests"
quiet() { # <name> <words>
  local o; o=$(look); case "$o" in 'No look: '*"$2"*) check "$1" "$(calls)" 0 ;; *) no "$1: got [$o]" ;; esac
}
again; lines 29 new >>"$W/a.sh"; push small; quiet 'a small change goes without it' '29 lines of code changed, under 30'
again; lines 99 doc >"$W/README.md"; lines 99 t >"$W/tests/x.sh"; lines 99 t >"$W/b_test.sh"; push docs; quiet 'documents and tests do not count' '0 lines'
again; mkdir -p "$W/tests"; lines 20 same >"$W/tests/a.js"; lines 20 same >"$W/z.js"; push twin; quiet 'a file whose copy is a test still counts' '20 lines'
again; for i in 1 2 3; do lines 20 same >"$W/c$i.sh"; done; push copies; quiet 'the same file three times counts once' '20 lines'
again; lines 60 new >>"$W/a.sh"; push big
echo '{"crew":{"merge":"on_green","bots":["rabbit"]}}' >"$HIGHNESS_CONFIG"; quiet 'a review bot in the config: none' 'a review bot is configured'
echo '{"crew":{"merge":"on_green","bots":["github-actions"]}}' >"$HIGHNESS_CONFIG"; hasnt "the forge's own CI user is no review bot" "$(look)" 'No look'; rm -f "$T/called"; rm -rf "$T/state"
bash "$C" record lib-3 "{\"workspace\":\"$W\",\"root\":\"$W\",\"pr\":\"$PR\",\"url\":\"https://github.com/acme/lib/issues/3\"}"
echo '{}' >"$HIGHNESS_CONFIG"; quiet 'a person merges: none' 'a person merges'
echo '{"crew":{"merge":"on_green","look":false}}' >"$HIGHNESS_CONFIG"; quiet 'crew.look false: none' 'crew.look is false'
mkdir -p "$W/.claude" "$T/top"; echo '{"crew":{"look":false}}' >"$W/.claude/highness.json"
echo '{"crew":{"merge":"on_green","look":true}}' >"$HIGHNESS_CONFIG"; bash "$C" record lib-3 "{\"root\":\"$T/top\"}"
quiet "a clone's own false, the root's true: none" 'crew.look is false'
git init -q "$T/top"; mkdir -p "$T/top/.claude"; echo '{"crew":{"bots":["rabbit"]}}' >"$T/top/.claude/highness.json"; echo "$merge" >"$HIGHNESS_CONFIG"
echo '{}' >"$W/.claude/highness.json"; quiet "a review bot at the root: none" 'a review bot is configured'
echo '{"crew":{"look":true}}' >"$W/.claude/highness.json"; look >/dev/null; check "a clone's own true wins over it" "$(calls)" 2
rm -f "$T/called"; rm -r "$W/.claude"; again; lines 60 new >>"$W/a.sh"; push big
echo "$merge" >"$HIGHNESS_CONFIG"
echo '{"author": {"login": "me"}, "reviews": [{"author": {"login": "rabbit"}}], "reviewRequests": []}' >"$T/who"; quiet 'someone reviewed the pull request: none' 'rabbit reviewed it'
echo '{"author": {"login": "me"}, "reviews": [], "reviewRequests": [{"login": "ann"}]}' >"$T/who"; quiet 'a person is asked to: none' 'ann is asked'
echo '{"author": {"login": "me"}, "reviews": [], "reviewRequests": [], "reviewDecision": "REVIEW_REQUIRED"}' >"$T/who"; quiet 'the repo wants an approval: none' 'approving review'
echo '{"crew":{"look":true}}' >"$HIGHNESS_CONFIG"; hasnt 'crew.look true: looked at all the same' "$(look)" 'No look'
echo "$merge" >"$HIGHNESS_CONFIG"; nobody

# --- a look that could not run is said, never "nothing found"
fresh() { again; lines 60 new >>"$W/a.sh"; push big; says; usage 30; }
missed() { # <name> <words>
  local o; o=$(look); case "$o" in 'NOT LOOKED AT: '*"$2"*) check "$1" "$(rec .status)" '"failed"' ;; *) no "$1: got [$o]" ;; esac
}
fresh; touch "$T/ghfail"; missed 'who reviews it is not known: said' 'who reviews'; rm "$T/ghfail"
usage 100; missed 'no room in the plan: said' 'cannot run it now'; rm "$T/usage"; missed 'no figures: said' 'could not be read'; usage 30
check '…and no call' "$(calls)" 0
echo 'Looks fine to me.' >"$T/says1"; missed 'no usable answer: said' 'no usable answer'
echo '{"defects": []}' >"$T/says1"; missed 'half an answer: said' 'no usable answer'
says; touch "$T/slow1"; export HI_LOOK_TIMEOUT=1; missed 'too slow: said' 'too long'; unset HI_LOOK_TIMEOUT; rm "$T/slow1"
if out=$(ans '{}'); then no 'nothing to answer after it'; else has 'nothing to answer after it' "$out" 'was not looked at'; fi
echo 'no.' >"$T/says2"; out=$(look)
has 'a failed second pass: said, the first one stands' "$out" 'The second pass failed: it gave no usable answer'
has '…its items too' "$out" 'd1 (defect)'
fresh; touch "$T/noticket"; has 'a ticket that cannot be read: said' "$(look)" 'the ticket could not be read'; rm "$T/noticket"
fresh; printf '## What\nI reasoned.\n' >"$T/body"; touch "$T/noticket"; out=$(look)
has 'no claims of what was run: said' "$out" 'no "Verified" part could be read'
has '…beside a ticket that could not be read' "$out" 'the ticket could not be read'
rm "$T/noticket"
fresh; mkdir -p "$T/ro"; printf '#!/bin/sh\ncase "$*" in *append*) cat >/dev/null; exit 2 ;; esac\nexec bash "%s" "$@"\n' "$HERE/../lib/register.sh" >"$T/ro/register.sh"
out=$(export HI_REGISTER_SH="$T/ro/register.sh"; look); rc=$?
has 'a log that cannot be written: the items are printed' "$rc $out" 'd2 (defect) b.sh:9'
has '…and it is said, with a failure' "$rc $out" 'the log could not be written'
hasnt '…and look-answer, which would refuse, is not asked for' "$out" 'look-answer lib-3'
check '…exit 2' "$rc" 2
usage 100; has '…also of a look that could not run' "$(export HI_REGISTER_SH="$T/ro/register.sh"; look)" 'NOT LOOKED AT'; usage 30
fresh; echo '{"questions": [], "defects": []}' >"$T/says1"; echo '{"defects": []}' >"$T/says2"; out=$(look)
has 'nothing found: said as that' "$out" 'nothing found'
has '…with the section to put in' "$out" '## Look before the merge'
fresh; echo x >>"$W/a.sh"; out=$(look); rc=$?; check 'uncommitted work: refused' "$rc $(calls)" '2 0'
git -C "$W" commit -qam x; out=$(look); rc=$?; has 'unpushed work: refused' "$rc $out" 'push first'

exit $fail
