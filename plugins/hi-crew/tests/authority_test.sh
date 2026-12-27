#!/usr/bin/env bash
# authority.sh and probe.sh (highness-233): the effective list, the spec's lines, the trust rule,
# the check with stubbed probes, the stock probes against a fake gh.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
A="$HERE/../lib/authority.sh"
C="$HERE/../lib/crew.sh"
P="$HERE/../lib/probe.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in the output" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
# No real Orca: spec asks the Run for a pinned root.
mkdir -p "$T/bin"; printf '#!/bin/sh\necho "{\\"ok\\":false}"; exit 1\n' >"$T/bin/orca"; chmod +x "$T/bin/orca"
export PATH="$T/bin:$PATH"
uc() { printf '%s' "$1" >"$HIGHNESS_CONFIG"; }
spec() { (cd "${1:-$T}" && bash "$C" spec --key ABC-1 --title T --no-profile 2>&1); }

# --- no list: highness's default, today's sentence exactly (two lines), merge from crew.merge
# (highness-237 added the file-ticket rung at pick: filing a ticket for a problem found along the way;
# highness-239 the reframe-ticket and drop-ticket rungs at pick: what a worker may do when its check
# of the ticket itself says no; highness-583 the judges-work rung at veto, the last line.)
OLD="- Ask when the decision is a person's: product, money, security, production, access or secrets, a
  rule's intent, anything that would undo what was agreed earlier on this ticket, filing a ticket
  for a problem found outside this one, building a different change than the ticket asks to meet its
  real need, or not building a ticket whose need is not real or not worth the change.
- Yours to do, then to say in the pull request what you did, so a person can reverse it: a change to
  what judges the work (tests, CI, graders, hooks), beyond the tests of what the ticket changes."
check 'no list: the ask sentence of old' "$(cd "$T" && bash "$A" ask)" "$OLD"
check 'no list: not set' "$(cd "$T" && bash "$A" list | jq -c '[.set, (.rungs | length), .rungs[-1].id, .rungs[-1].degree]')" '[false,12,"merge","person"]'
check 'no list: a change to what judges the work at veto' "$(cd "$T" && bash "$A" list | jq -r '.rungs[] | select(.id == "judges-work") | .degree')" veto
check 'no list: file-ticket at pick' "$(cd "$T" && bash "$A" list | jq -r '.rungs[] | select(.id == "file-ticket") | .degree')" pick
check 'no list: reframe-ticket and drop-ticket at pick' "$(cd "$T" && bash "$A" list | jq -c '[.rungs[] | select(.id == "reframe-ticket" or .id == "drop-ticket") | .degree]')" '["pick","pick"]'
# The check of the ticket itself: unconditional, with or without a list; a list may move its rungs.
has 'no list: the spec carries the ticket check' "$(spec)" 'check the ticket itself, as its owner would'
uc '{"authority":[{"id":"reframe-ticket","can":"build a better change than the ticket asks","degree":"veto"}]}'
out=$(spec)
has 'list: the spec still carries the ticket check' "$out" 'Never close or rewrite the ticket yourself'
has 'list: reframe-ticket raised to veto' "$(printf '%s' "$out" | tr '\n' ' ' | tr -s ' ')" 'so a person can reverse it: build a better change than the ticket asks.'
uc '{"authority":[{"id":"money","can":"money","degree":"pick"}]}'
out=$(spec)
has 'list without the ticket rungs: the fallback is in the spec' "$out" 'where it names neither, ask'
check 'list without the ticket rungs: no default rung added' "$(cd "$T" && bash "$A" list | jq -c '[.rungs[] | select(.id == "reframe-ticket" or .id == "drop-ticket")] | length')" 0
has 'no list: a stop without building ends with no PR' "$(rm -f "$HIGHNESS_CONFIG"; spec)" 'a
    subject that starts `not built:`'
rm -f "$HIGHNESS_CONFIG"
# Found along the way: unconditional, with or without a list; a list may move file-ticket.
has 'no list: the spec carries Found along the way' "$(spec)" 'under a "Found along the way" heading'
uc '{"authority":[{"id":"file-ticket","can":"file a ticket for a problem found along the way","degree":"alone"}]}'
out=$(spec)
has 'list: the spec still carries Found along the way' "$out" 'never fix it silently in this pull request'
has 'list: file-ticket raised to alone' "$out" '- Yours to decide: file a ticket for a problem found along the way.'
uc '{"authority":[{"id":"money","can":"money","degree":"pick"}]}'
out=$(spec)
has 'list without file-ticket: the fallback is in the spec' "$out" 'Where Asking does not name filing, propose it in your ask.'
hasnt 'list without file-ticket: no default rung added' "$out" 'filing a ticket for a problem'
rm -f "$HIGHNESS_CONFIG"
uc '{"crew":{"merge":"on_green"}}'
check 'no list: crew.merge on_green is the merge rung at alone' "$(cd "$T" && bash "$A" merge)" alone
check 'no list, on_green: still only the old ask sentence' "$(cd "$T" && bash "$A" ask)" "$OLD"
out=$(spec)
hasnt 'no list: no conflict line in the spec' "$out" 'ask it as a conflict'
uc '{"crew":{"merge":"sometimes"}}'
if out=$(cd "$T" && bash "$A" merge 2>&1); then no 'a bad crew.merge is refused'; else has 'a bad crew.merge is refused' "$out" "crew.merge 'sometimes' is not never or on_green"; fi

# --- a list in the person's own config: rendered, merge rung honoured
uc '{"crew":{"merge":"on_green"},"authority":[
  {"id":"code","can":"the code and its tests","degree":"alone","why":"w","held":null},
  {"id":"deps","can":"a new dependency","degree":"veto","why":"w","held":null},
  {"id":"money","can":"money","degree":"pick","why":"w","held":"a budget is a person'"'"'s"},
  {"id":"merge","can":"merge my own PR","degree":"pick","why":"w","held":null},
  {"id":"prod","can":"production","degree":"person","why":"w","held":"held deliberately"}]}'
out=$(spec)
has 'list: the ask line from pick rungs' "$out" "- Ask when the decision is a person's: money."
has 'list: the person line' "$out" "they are a person's own: production."
has 'list: the alone line' "$out" '- Yours to decide: the code and its tests.'
has 'list: the veto line' "$out" 'so a person can reverse it: a new'
has 'list: the conflict line' "$out" 'ask it as a conflict'
has 'list: the merge rung (pick) wins over crew.merge' "$out" '- Never merge yourself. Once the pull request is ready for review'
hasnt 'list: no on_green line' "$out" 'Merge your own pull request'
hasnt 'list: the old sentence is gone' "$out" 'product, money, security'
# A list with no merge rung: crew.merge still decides it.
uc '{"crew":{"merge":"on_green"},"authority":[{"id":"money","can":"money","degree":"pick"}]}'
check 'list without a merge rung: crew.merge decides' "$(cd "$T" && bash "$A" merge)" alone
uc '{"authority":[{"id":"merge","can":"merge","degree":"veto"}]}'
has 'merge rung at veto: merge and say so' "$(spec)" 'say in your worker_done that you merged'
uc '{"authority":[{"id":"merge","can":"merge","degree":"person"}]}'
has 'merge rung at person: never merge' "$(spec)" "- Never merge. That is a person's call."
uc '{"authority":[{"can":"x","degree":"sometimes"}]}'
if out=$(spec); then no 'an invalid degree refuses the spec'; else has 'an invalid degree refuses the spec' "$out" 'degree "sometimes" is not alone, veto, pick or person'; fi
# Per owner: an overlay of the person's own file carries a context's list.
mkdir -p "$T/acme"; git -C "$T/acme" init -q; git -C "$T/acme" remote add origin git@forge.example:acme/app.git
uc '{"repos":{"acme":{"authority":[{"id":"merge","can":"merge","degree":"alone"}]}}}'
check 'an overlay of the person'"'"'s file is their own config' "$(cd "$T/acme" && bash "$A" merge)" alone
check 'the overlay stays with its owner' "$(cd "$T" && bash "$A" merge)" person

# --- trust: a clone's own file may only narrow
mkdir -p "$T/clone/.claude"; git -C "$T/clone" init -q
printf '%s' '{"authority":[
  {"id":"merge","can":"merge","degree":"alone"},
  {"id":"money","can":"money","degree":"person","why":"never here","held":"policy"},
  {"id":"deploy","can":"deploy","degree":"alone","probe":"touch '"$T"'/ran"},
  {"id":"docs","can":"the docs site","degree":"pick","probe":"touch '"$T"'/ran"}]}' >"$T/clone/.claude/highness.json"
rm -f "$HIGHNESS_CONFIG"
e=$(cd "$T/clone" && bash "$A" list)
check 'clone: a widening merge rung is ignored' "$(cd "$T/clone" && bash "$A" merge)" person
check 'clone: narrowing a default rung is honoured' "$(printf '%s' "$e" | jq -c '.rungs[] | select(.id == "money") | [.degree, .why, .held, .source]')" '["person","never here","policy","repo"]'
check 'clone: a new alone rung is ignored' "$(printf '%s' "$e" | jq '[.rungs[] | select(.id == "deploy")] | length')" 0
check 'clone: a new pick rung is added, its probe dropped' "$(printf '%s' "$e" | jq -c '.rungs[] | select(.id == "docs") | [.degree, has("probe")]')" '["pick",false]'
check 'clone: the ignored are listed' "$(printf '%s' "$e" | jq '.ignored | length')" 2
(cd "$T/clone" && bash "$A" check >/dev/null 2>&1)
if [ -e "$T/ran" ]; then no 'clone: its probes never run'; else ok 'clone: its probes never run'; fi
# crew.merge follows the same rule (highness#401): a clone's own file may only set never, and one line
# says what to add, until the person's own file has a crew.merge of its own, whichever it is.
cspec() { (cd "$T/clone" && bash "$C" spec --key ABC-1 --title T --no-profile >"$T/spec.out" 2>"$T/spec.err"); }
printf '{"crew":{"merge":"on_green"}}' >"$T/clone/.claude/highness.json"
check 'clone: on_green from its own file gives no merge' "$(cd "$T/clone" && bash "$A" merge 2>&1)" person
# --root names nothing here (highness#428): the watch's merge approver at a derived root is the same.
check 'clone: given as --root, its on_green still gives no merge' "$(cd "$T" && bash "$A" --root "$T/clone" merge 2>&1)" person
check 'clone: the dropped on_green is listed, the list still not set' "$(cd "$T/clone" && bash "$A" list | jq -c '[.set, (.ignored | length), .unnamed]')" '[false,1,null]'
has 'clone: the check says what to add' "$(cd "$T/clone" && bash "$A" check 2>&1)" "in $HIGHNESS_CONFIG"
cspec
has 'clone: the spec never merges' "$(cat "$T/spec.out")" '- Never merge.'
has 'clone: the spec command says what to add' "$(grep -v "^crew: ideas" "$T/spec.err")" '"merge": "on_green"'
hasnt 'clone: the spec does not carry it' "$(cat "$T/spec.out")" '"merge": "on_green"'
check 'clone: no pulse row' "$(cd "$T/clone" && bash "$A" check --section)" ''
uc '{"crew":{"merge":"never"}}'; cspec
check 'clone: the person said never: not told again' "$(cd "$T/clone" && bash "$A" merge)|$(grep -v "^crew: ideas" "$T/spec.err")" 'person|'
uc '{"crew":{"merge":"on_green"}}'; cspec
check 'clone: the person said on_green: it merges, nothing dropped' "$(cd "$T/clone" && bash "$A" merge)|$(grep -v "^crew: ideas" "$T/spec.err")|$(cd "$T/clone" && bash "$A" list | jq '.ignored | length')" 'alone||0'
git -C "$T/clone" remote add origin git@forge.example:acme/lib.git
uc '{"repos":{"acme/lib":{"crew":{"merge":"on_green"}}}}'
check 'clone: the person said it for this repo' "$(cd "$T/clone" && bash "$A" merge)" alone
uc '{"authority":[{"id":"merge","can":"merge","degree":"veto"}]}'; cspec
check 'clone: the person'"'"'s list has a merge rung: nothing to say' "$(cd "$T/clone" && bash "$A" merge)|$(grep -v "^crew: ideas" "$T/spec.err")" 'veto|'
uc '{"crew":{"merge":"on_green"}}'
printf '{"crew":{"merge":"never"}}' >"$T/clone/.claude/highness.json"
check 'clone: its never lowers the person'"'"'s on_green' "$(cd "$T/clone" && bash "$A" merge)" person
printf '{"crew":{"merge":"sometimes"}}' >"$T/clone/.claude/highness.json"
if out=$(cd "$T/clone" && bash "$A" merge 2>&1); then no 'clone: a bad crew.merge is refused'; else has 'clone: a bad crew.merge is refused' "$out" "'sometimes' is not never or on_green"; fi
# A repo's never holds whatever else is configured (highness#612): beside the person's local file, and
# over a merge rung of their own list.
LF="$T/clone/.claude/highness.local.json"
printf '{"crew":{"merge":"never"},"authority":[{"id":"money","can":"money","degree":"person","why":"never here"}]}' >"$T/clone/.claude/highness.json"
printf '{"docs":{"conventions":"x"}}' >"$LF"
check 'clone: a local file does not hide its never' "$(cd "$T/clone" && bash "$A" merge)" person
check 'clone: nor its narrowing rungs' "$(cd "$T/clone" && bash "$A" list | jq -r '.rungs[] | select(.id == "money") | .why')" 'never here'
printf '{"crew":{"merge":"on_green"}}' >"$LF"
check 'clone: a local on_green does not lift its never' "$(cd "$T/clone" && bash "$A" merge)" person
rm -f "$LF"
uc '{"crew":{"merge":"on_green"},"authority":[{"id":"merge","can":"merge","degree":"alone","why":"mine"}]}'
check 'clone: its never lowers the merge rung of the person'"'"'s list' "$(cd "$T/clone" && bash "$A" list | jq -c '.rungs[] | select(.id == "merge") | [.degree, .source, .why]')" \
  "[\"person\",\"repo\",\"crew.merge is never in $(cd "$T/clone" && pwd -P)/.claude/highness.json\"]"
# The local file still narrows, as it did, and still grants nothing in a clone.
printf '{}' >"$T/clone/.claude/highness.json"
printf '{"crew":{"merge":"never"}}' >"$LF"
check 'clone: a local never lowers it too' "$(cd "$T/clone" && bash "$A" merge)" person
printf '{"authority":[{"id":"merge","can":"merge","degree":"pick"}]}' >"$LF"
check 'clone: a local rung still narrows' "$(cd "$T/clone" && bash "$A" merge)" pick
uc '{}'
printf '{"crew":{"merge":"on_green"}}' >"$LF"
check 'clone: a local on_green still grants nothing, and is listed' "$(cd "$T/clone" && bash "$A" merge)|$(cd "$T/clone" && bash "$A" list | jq -r '.ignored[0]' | grep -c 'highness.local.json: crew.merge on_green')" 'person|1'
rm -f "$LF"
rm -f "$HIGHNESS_CONFIG"
# A clone cannot widen past the person's own list either.
printf '{"authority":[{"id":"merge","can":"merge","degree":"alone"}]}' >"$T/clone/.claude/highness.json"
uc '{"authority":[{"id":"merge","can":"merge","degree":"pick"}]}'
check 'clone: capped at the person'"'"'s own rung' "$(cd "$T/clone" && bash "$A" merge)" pick
rm -f "$HIGHNESS_CONFIG"

# --- trust: the umbrella's team file may widen, from the umbrella and from a child clone
U="$T/umb"; mkdir -p "$U/.claude" "$U/kid"; git -C "$U" init -q; git -C "$U/kid" init -q
printf 'kid\n' >"$U/repos.txt"
printf '{"authority":[{"id":"merge","can":"merge","degree":"alone"},{"id":"code","can":"the code","degree":"alone"}]}' >"$U/.claude/highness.json"
# Not named in the person's own file, it is a clone like any other, and one line says what to add
# (highness#393): in the list, the check, the pulse and the spec's stderr, never in the spec itself.
e=$(cd "$U" && bash "$A" list)
check 'unnamed umbrella: its list widens nothing' "$(printf '%s' "$e" | jq -r '.rungs[] | select(.id == "merge") | .degree')" person
has 'unnamed umbrella: the list says what to add' "$(printf '%s' "$e" | jq -r .unnamed)" '"umbrellas": ["'
check 'unnamed umbrella: merge prints the degree only' "$(cd "$U/kid" && bash "$A" merge 2>&1)" person
# Said no to it: neither the entry nor a way to merge is offered again (docs/configuration.md).
keep=$(cat "$HIGHNESS_CONFIG" 2>/dev/null); team=$(cat "$U/.claude/highness.json")
printf '{"crew":{"merge":"on_green"}}' >"$U/.claude/highness.json"
jq -n --arg u "$U" '{umbrellas_declined: [$u]}' >"$HIGHNESS_CONFIG"
check 'declined umbrella: nothing asks about it' "$(cd "$U" && bash "$A" list | jq -c '[.unnamed, .unmerged]')" '[null,null]'
check 'declined umbrella: its on_green still grants nothing' "$(cd "$U" && bash "$A" merge 2>/dev/null)" person
printf '%s' "$team" >"$U/.claude/highness.json"
if [ -n "$keep" ]; then printf '%s\n' "$keep" >"$HIGHNESS_CONFIG"; else rm -f "$HIGHNESS_CONFIG"; fi
has 'unnamed umbrella: the check says what to add' "$(cd "$U" && bash "$A" check 2>&1)" '"umbrellas": ["'
out=$(cd "$U" && bash "$A" check --section)
check 'unnamed umbrella: one pulse row, on the person' "$(printf '%s\n' "$out" | jq -r 'select(.next // "" | contains("\"umbrellas\": [")) | .section + "|" + .group')" 'authority|you'
(cd "$U/kid" && bash "$C" spec --key ABC-1 --title T --no-profile >"$T/spec.out" 2>"$T/spec.err")
has 'unnamed umbrella: the spec command says it' "$(grep -v "^crew: ideas" "$T/spec.err")" '"umbrellas": ["'
hasnt 'unnamed umbrella: the spec does not carry it' "$(cat "$T/spec.out")" '"umbrellas"'
has 'unnamed umbrella: the spec is whole' "$(cat "$T/spec.out")" '- Never merge.'
cp "$U/.claude/highness.json" "$T/umb.json"; printf '{"crew":{"merge":"never"}}' >"$U/.claude/highness.json"
check 'unnamed umbrella with no list: nothing to say' "$(cd "$U" && bash "$A" list | jq -r .unnamed)|$(cd "$U" && bash "$A" check --section)" 'null|'
# An umbrella whose only lost right is crew.merge says the same line, in the pulse too (highness#401).
printf '{"crew":{"merge":"on_green"}}' >"$U/.claude/highness.json"
check 'unnamed umbrella: its on_green gives no merge' "$(cd "$U/kid" && bash "$A" merge 2>&1)" person
has 'unnamed umbrella: on_green: what to add' "$(cd "$U/kid" && bash "$A" list | jq -r .unnamed)" '"umbrellas": ["'
check 'unnamed umbrella: on_green: one pulse row, no probe run' "$(cd "$U" && bash "$A" check --section | jq -r '.section + "|" + .group')" 'authority|you'
uc '{"crew":{"merge":"never"}}'
check 'unnamed umbrella: on_green: not said once the person set crew.merge' "$(cd "$U" && bash "$A" list | jq -r .unnamed)|$(cd "$U" && bash "$A" check --section)" 'null|'
uc "{\"umbrellas\":[\"$U\"]}"
check 'named umbrella: its on_green counts' "$(cd "$U/kid" && bash "$A" merge)" alone
rm -f "$HIGHNESS_CONFIG"
cp "$T/umb.json" "$U/.claude/highness.json"
uc "{\"umbrellas\":[\"$U\"]}"
check 'umbrella: nothing said' "$(cd "$U" && bash "$A" list | jq -r .unnamed)" null
if (cd "$U" && bash "$HERE/../lib/config.sh" trusted); then ok 'config.sh trusted: an umbrella'; else no 'config.sh trusted: an umbrella'; fi
if (cd "$T/clone" && bash "$HERE/../lib/config.sh" trusted); then no 'config.sh trusted: not a clone'"'"'s own file'; else ok 'config.sh trusted: not a clone'"'"'s own file'; fi
check 'umbrella: its list widens' "$(cd "$U/kid" && bash "$A" merge)" alone
check 'umbrella: from --root too' "$(cd "$T" && bash "$A" --root "$U" merge)" alone
has 'umbrella: a child clone spec has the alone line' "$(cd "$U/kid" && bash "$C" spec --key ABC-1 --title T 2>&1)" '- Yours to decide: the code.'

# The ticket's clone has a file of its own, and the ticket is started from the umbrella: the clone's
# file only narrows (highness#616).
kidf() { mkdir -p "$U/kid/.claude"; printf '%s' "$1" >"$U/kid/.claude/highness.json"; }
kspec() { (cd "$1" && shift && bash "$C" spec --title T --no-profile --root "$U" "$@" 2>"$T/spec.err"); }
printf '{"crew":{"merge":"on_green"}}' >"$U/.claude/highness.json"
kidf '{"crew":{"merge":"never"}}'
has 'umbrella root: the never of a clone with no origin holds' "$(kspec "$U/kid" --key A-1)" '- Never merge.'
git -C "$U/kid" remote add origin git@forge.example:acme/kid.git
has 'umbrella root: the never of the clone it is run from holds' "$(kspec "$U/kid" --key A-1)" '- Never merge.'
has 'umbrella root: of the clone --repo names' "$(kspec "$T" --key A-1 --repo "path:$U/kid")" '- Never merge.'
has 'umbrella root: of the clone the key names' "$(kspec "$T" --key kid-1)" '- Never merge.'
check 'umbrella root: the clone is known: nothing said' "$(grep -v '^crew: ideas' "$T/spec.err")" ''
has 'umbrella root: the clone is not known: a person merges' "$(kspec "$T" --key A-1)" '- Never merge.'
has 'umbrella root: the clone is not known: said' "$(cat "$T/spec.err")" 'pass --repo'
git -C "$U/kid" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m x
git -C "$U/kid" worktree add -q "$T/kid-ws" -b old 2>/dev/null
check 'clone: a root in no git repo: its never holds, and nothing else is said' "$(mkdir -p "$T/plain"; bash "$A" --root "$T/plain" --clone "$U/kid" merge 2>&1)" person
check 'clone: a branch cut before its never does not lift it' "$(bash "$A" --root "$U" --clone "$T/kid-ws" merge)" person
mkdir -p "$T/kid-ws/.claude"; printf '{"crew":{"merge":"never"}}' >"$T/kid-ws/.claude/highness.json"; kidf '{}'
check 'clone: a never its main checkout has not pulled yet holds' "$(bash "$A" --root "$U" --clone "$T/kid-ws" merge)" person
rm -rf "$T/kid-ws/.claude"
kidf '{"docs":{"conventions":"x"}}'
has 'clone: the spec then has the worker merge' "$(printf '{"crew":{"merge":"on_green"}}' >"$U/.claude/highness.json"; kspec "$T" --key kid-1)" '- Merge your own pull request'
has 'umbrella root: a named clone that is not found is not the cwd'"'"'s: a person merges' "$(kspec "$U/kid" --key A-1 --repo "path:$U/gone")" '- Never merge.'
has 'umbrella root: a named clone that is not found: said' "$(cat "$T/spec.err")" 'pass --repo'
check 'clone: a file that says nothing of merging leaves the umbrella its on_green' "$(bash "$A" --root "$U" --clone "$U/kid" merge)" alone
rm -f "$U/kid/.claude/highness.json"
check 'clone: no file of its own: the same' "$(bash "$A" --root "$U" --clone "$U/kid" merge)" alone
check 'clone: a directory that is not there: the same' "$(bash "$A" --root "$U" --clone "$U/gone" merge)" alone
kidf '{"authority":[{"id":"merge","can":"merge","degree":"pick"},{"id":"money","can":"money","degree":"person"},{"can":"the docs site","degree":"pick"}]}'
check 'clone: its narrower merge rung holds under a named umbrella' "$(bash "$A" --root "$U" --clone "$U/kid" merge)" pick
has 'clone: its other rungs reach the Asking lines' "$(kspec "$U/kid" --key A-1)" "- Never do these yourself, and never ask to: they are a person's own: money."
mkdir -p "$T/kid-ws/.claude"; cp "$U/kid/.claude/highness.json" "$T/kid-ws/.claude/"
check 'clone: a rung both its checkouts name is there once' "$(bash "$A" --root "$U" --clone "$T/kid-ws" list | jq '[.rungs[] | select(.can == "the docs site")] | length')" 1
rm -rf "$T/kid-ws/.claude"
kidf '{}'; printf '{"crew":{"merge":"never"}}' >"$U/kid/.claude/highness.local.json"
check 'clone: a never in its local file holds too' "$(bash "$A" --root "$U" --clone "$U/kid" merge)" person
rm -f "$U/kid/.claude/highness.local.json"
printf '{"crew":{"merge":"never"}}' >"$U/.claude/highness.json"; kidf '{"crew":{"merge":"on_green"}}'
check 'clone: its on_green does not lift the never of the umbrella' "$(bash "$A" --root "$U" --clone "$U/kid" merge)" person
printf '{}' >"$U/.claude/highness.json"
check 'clone: its on_green grants nothing, and no wrong advice' "$(bash "$A" --root "$U" --clone "$U/kid" list | jq -c '[.rungs[-1].degree, .unmerged]')" '["person",null]'
kidf '{"crew":{"merge":"sometimes"}}'
if out=$(bash "$A" --root "$U" --clone "$U/kid" merge 2>&1); then no 'clone: a bad crew.merge is refused from the umbrella too'; else has 'clone: a bad crew.merge is refused from the umbrella too' "$out" "'sometimes' is not never or on_green"; fi
rm -rf "$U/kid/.claude"; cp "$T/umb.json" "$U/.claude/highness.json"

# A local file beside a named umbrella's file: the umbrella's list still counts, and its never holds
# over a local on_green and over any merge rung (highness#612).
printf '{"docs":{"conventions":"x"}}' >"$U/.claude/highness.local.json"
check 'named umbrella: a local file does not hide its list' "$(cd "$U/kid" && bash "$A" list | jq -c '[(.rungs[] | select(.id == "code") | .degree), (.rungs[] | select(.id == "merge") | .degree)]')" '["alone","alone"]'
printf '{"crew":{"merge":"never"}}' >"$U/.claude/highness.json"
printf '{"crew":{"merge":"on_green"}}' >"$U/.claude/highness.local.json"
check 'named umbrella: its never holds over a local on_green' "$(cd "$U/kid" && bash "$A" merge)" person
rm -f "$U/.claude/highness.local.json"
uc "{\"umbrellas\":[\"$U\"],\"authority\":[{\"id\":\"merge\",\"can\":\"merge\",\"degree\":\"alone\"}]}"
check 'named umbrella: its never holds over the person'"'"'s merge rung' "$(cd "$U/kid" && bash "$A" merge)" person

# --- check: stubbed probes, both directions, unchecked, failed
uc '{"authority":[
  {"id":"a","can":"give and block","degree":"alone","probe":"echo blocked"},
  {"id":"b","can":"give and allow","degree":"veto","probe":"echo allowed"},
  {"id":"c","can":"reserve and allow","degree":"pick","probe":"echo allowed"},
  {"id":"d","can":"reserve and block","degree":"person","probe":"echo blocked"},
  {"id":"e","can":"no probe","degree":"alone"},
  {"id":"f","can":"broken","degree":"pick","probe":"echo nope; exit 3"},
  {"id":"merge","can":"merge","degree":"person","probe":"{{PROBE}} merge"}]}'
mkdir -p "$T/gh"; cat >"$T/gh/gh" <<'EOF'
#!/bin/sh
echo "$*" >>"$GH_LOG"
case "$*" in
  *'-i user'*) printf 'HTTP/2.0 200 OK\r\nX-Oauth-Scopes: repo, read:org\r\n\r\n{}\n' ;;
  *'/protection/required_pull_request_reviews'*) echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;;
  *'rules/branches/'*) echo "${GH_RULES:-0}" ;;
  *'branches/'*) echo "${GH_PROTECTED:-false}" ;;
  *'.default_branch'*) echo main ;;
  *'permissions'*) echo "${GH_PUSH:-true}" ;;
esac
EOF
chmod +x "$T/gh/gh"; export GH_LOG="$T/gh.log"; : >"$GH_LOG"
out=$(cd "$T" && PATH="$T/gh:$PATH" bash "$A" check); rc=$?
check 'check: exit 1 on a mismatch' "$rc" 1
has 'check: given, blocked' "$out" 'probe: blocked  MISMATCH: the list gives it to the agent (alone), the enforcer blocks it'
has 'check: reserved, allowed' "$out" 'probe: allowed  MISMATCH: the list reserves it (pick), the enforcer permits it'
has 'check: unchecked' "$out" 'probe: unchecked'
has 'check: a failed probe' "$out" 'probe: failed: exit 3: nope'
has 'check: held shown' "$out" 'held: no: simply not reached yet'
has 'check: the stock merge probe runs' "$out" "$(printf 'merge  person  merge  [personal]\n  why: -\n  held: no: simply not reached yet\n  probe: allowed  MISMATCH')"
j=$(cd "$T" && PATH="$T/gh:$PATH" bash "$A" check --json)
check 'check --json: one row per rung, the matches clean' "$(printf '%s' "$j" | jq -sc 'map([.id, .result, (.mismatch != null)])')" \
  '[["a","blocked",true],["b","allowed",false],["c","allowed",true],["d","blocked",false],["e","unchecked",false],["f","failed: exit 3: nope",false],["merge","allowed",true]]'
s=$(cd "$T" && PATH="$T/gh:$PATH" bash "$A" check --section)
check 'section: the mismatches for the person, the failed probe for others' "$(printf '%s' "$s" | jq -sc 'map([.section, .group])')" \
  '[["authority","you"],["authority","you"],["authority","others"],["authority","you"]]'
check 'crew.sh authority runs the check' "$(cd "$T" && PATH="$T/gh:$PATH" bash "$C" authority --root "$T" --json | jq -sc 'length')" 7
rm -f "$HIGHNESS_CONFIG"
check 'section: nothing when no list is set' "$(cd "$T" && PATH="$T/gh:$PATH" bash "$A" check --section)" ''
check 'check without a list: exit 0 unless the merge probe disagrees' "$(cd "$T" && GH_PUSH=false PATH="$T/gh:$PATH" bash "$A" check >/dev/null; echo $?)" 0

# --- the stock probes, against the fake gh: only GETs
: >"$GH_LOG"
check 'probe merge: may push' "$(PATH="$T/gh:$PATH" bash "$P" merge)" allowed
check 'probe merge: may not' "$(GH_PUSH=false PATH="$T/gh:$PATH" bash "$P" merge)" blocked
check 'probe review: unprotected' "$(PATH="$T/gh:$PATH" bash "$P" review)" allowed
check 'probe review: a ruleset requires a review' "$(GH_RULES=1 PATH="$T/gh:$PATH" bash "$P" review)" blocked
check 'probe review: protected, no review rule' "$(GH_PROTECTED=true PATH="$T/gh:$PATH" bash "$P" review)" allowed
check 'probe scope: carried' "$(PATH="$T/gh:$PATH" bash "$P" scope read:org)" allowed
check 'probe scope: not carried' "$(PATH="$T/gh:$PATH" bash "$P" scope admin:org)" blocked
check 'probes: every call a GET' "$(grep -vc '^api -X GET' "$GH_LOG")" 0
if PATH="$T/gh:$PATH" GH_PUSH=maybe bash "$P" merge >/dev/null 2>&1; then no 'probe: an odd answer fails'; else ok 'probe: an odd answer fails'; fi

exit $fail
