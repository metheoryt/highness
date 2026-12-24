#!/usr/bin/env bash
# The authority list read live by a worker at work, and the person's "ask about everything" over it (_inbox.sh;
# lib/authority.sh, lib/crew.sh authority now | ask-all, highness#583).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
A="$HERE/../lib/authority.sh"
conf() { jq -nc --argjson l "$1" --argjson i "${2:-true}" '{crew: {inbox: $i, pr_state: "echo {}"}, authority: $l}' >"$HIGHNESS_CONFIG"; }
LIST='[{"id":"code","can":"the code","degree":"alone"},{"id":"merge","can":"merge it","degree":"veto","probe":"echo allowed","match":"gh pr merge"},{"id":"money","can":"money","degree":"pick"},{"id":"list","can":"this list","degree":"person"}]'
now() { bash "$C" authority now "${1:-K-1}" 2>&1; }
all() { bash "$C" authority ask-all --root "${2:-$T/root}" "$1" 2>&1; }
did() { jq -nc --arg o "$1" '{what: "x", where: "y", on: $o, departs: "", back: "z"}' >"$T/did.json"; box did K-1 "$T/did.json"; }
rungs() { bash "$A" --root "${1:-$T/root}" list | jq -c '[.rungs[].degree]'; }

echo '--- a rung moved while the worker is at work'
fresh; conf "$LIST"
has 'as the list is' "$(now)" 'Yours to decide: the code.'; has 'the merge line with it' "$(now)" 'Merge your own pull request'
has 'the ids to write a decision under' "$(now)" 'code (alone), merge (veto)'
case "$(did 'authority: code')" in d-*) ok 'its own decision is written down' ;; *) no 'its own decision is written down' ;; esac
conf "$(printf '%s' "$LIST" | jq -c 'map(if .id == "code" then .degree = "pick" else . end)')"
has 'moved to the person: read at the next look' "$(now)" "a person's: the code or money."
has 'and what it would write is refused' "$(did 'authority: code')" 'code is not yours now (pick)'
conf '[{"id":"x","can":"x","degree":"maybe"}]'; out=$(bash "$C" authority now K-1 2>/dev/null); check 'a list with an error: nothing printed, a failure' "$?[$out]" '2[]'
has 'and nothing written down' "$(did 'authority: code')" 'the authority list has an error'
conf "$LIST"; bash "$C" record K-3 "$(jq -nc --arg r "$T/root" '{title: "One", root: $r, workspace: "", asks: "file", pr: "https://forge/o/r/pull/3"}')"
out=$(now K-3); has 'the clone not known: it does not merge' "$out" '- Never merge.'; has 'nor is merging among what it may decide' "$out" '<id>"): code (alone)'
hasnt 'nor under its id' "$out" 'merge (veto)'; jq -nc '{what: "x", where: "y", on: "authority: merge", departs: "", back: "z"}' >"$T/did.json"
has 'nor is it written down' "$(box did K-3 "$T/did.json")" 'merge is not yours now (person)'
echo '{"state":"merged"}' >"$T/merged"; jq --arg f "$T/merged" '.crew.pr_state = "cat \"\($f)\""' "$HIGHNESS_CONFIG" >"$T/c.json"; cp "$T/c.json" "$HIGHNESS_CONFIG"; bash "$C" close K-3 >/dev/null 2>&1
check 'nor is the agent named as who merges' "$(jq -r 'select(.entry == "K-3" and .crew == "close") | "\(.result) \(.merges)"' "$T/state/log.jsonl")" 'PR merged: https://forge/o/r/pull/3 null'
check 'no such ticket: a failure' "$(now K-9 >/dev/null; echo $?)" 2

echo '--- ask about everything'
conf "$LIST"; all on >/dev/null
check 'what the list gave is asked, what was the person'"'"'s stays theirs' "$(rungs)" '["pick","pick","pick","person"]'
has 'a worker at work hears it' "$(now)" 'turned everything to asking'; has 'and does not merge' "$(now)" 'Never merge yourself.'
hasnt 'nothing is its own' "$(now)" 'Yours to'
has 'its decision is refused' "$(did 'authority: code')" 'turned everything to asking'; has 'so is one in the words of an old brief' "$(did 'authority: the code, its tests')" 'turned everything to asking'
check 'the list itself is as it was' "$(jq -c .authority "$HIGHNESS_CONFIG")" "$LIST"
check 'another place of work is not touched' "$(rungs "$T/other")" '["alone","veto","pick","person"]'
git -C "$T/root" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one; git -C "$T/root" worktree add -q "$T/tree" 2>/dev/null
check 'a workspace of it reads the same' "$(rungs "$T/tree")" '["pick","pick","pick","person"]'
out=$(bash "$A" --root "$T/root" check); check 'the enforcers are held against the list, not against this' "$?" 0
has 'the check says it is on' "$out" 'Ask about everything is on'; has 'and what the list says' "$out" 'pick (in the list: veto)'
has 'the pulse too' "$(bash "$A" --root "$T/root" check --section)" 'agents ask about everything here'
has 'a denial inside a rung of the list is still a conflict' "$(echo '{"command":"gh pr merge 1"}' | bash "$A" --root "$T/root" conflicts)" 'merge (veto)'
has 'twice: said' "$(all on)" 'on already'
f=$(bash "$A" --root "$T/root" ask-all-file); echo '{' >"$f"; check 'a file that does not read still asks' "$(rungs)" '["pick","pick","pick","person"]'
all off >/dev/null; check 'one word back' "$(rungs)" '["alone","veto","pick","person"]'
check 'both words are in the log' "$(jq -r 'select(.crew == "ask-all") | .word' "$T/state/log.jsonl" | paste -sd ' ' -)" 'on off'

echo "--- never from a worker's session"
mkdir -p "$T/claude/projects/p"
echo '{"type":"user","message":{"content":"You are working inside Orca, a multi-agent IDE."}}' >"$T/claude/projects/p/s1.jsonl"
has 'on: refused' "$(CLAUDE_CONFIG_DIR="$T/claude" CLAUDE_CODE_SESSION_ID=s1 all on)" "a worker's"; check 'nothing turned' "$(rungs)" '["alone","veto","pick","person"]'
all on >/dev/null
has 'off: refused' "$(CLAUDE_CONFIG_DIR="$T/claude" CLAUDE_CODE_SESSION_ID=s1 all off)" "a worker's"; check 'still on' "$(rungs)" '["pick","pick","pick","person"]'
has "off, from a ticket's workspace, whatever agent works in it: refused" "$(mkdir -p "$T/ws/sub" && cd "$T/ws/sub" && all off)" "a worker's"
has 'off, from a terminal Orca opened there: refused' "$(ORCA_WORKTREE_ID="r::$T/ws" all off)" "a worker's"; check 'on after both' "$(rungs)" '["pick","pick","pick","person"]'
all off >/dev/null

echo '--- the spec'
spec() { bash "$C" spec --key K-1 --title T --root "$T/root" --repo "path:$T/ws" --no-profile 2>/dev/null; }
has 'the brief sends the worker to the live list' "$(spec)" 'authority now K-1`: what it prints holds over the copy'
has 'and again after a compaction, before the cut' "$(jq -nc --arg c "$T/ws" '{cwd: $c}' | bash "$C" reentry | jq -r .hookSpecificOutput.additionalContext)" 'authority now K-1`'
conf "$LIST" false; has 'with the inbox off too' "$(spec)" 'authority now K-1`'; hasnt 'off: no ids, nothing is written down' "$(now)" 'by id'
echo '{}' >"$HIGHNESS_CONFIG"; has 'no list set: the asks it always had' "$(now)" 'product, money, security'
all on >/dev/null; has 'no list set, all turned to asking: said' "$(now)" 'turned everything to asking'
exit "$fail"
