#!/usr/bin/env bash
# The "Already decided" part of a ticket worker's spec: the person's recorded choices and approved
# actions on the ticket, not to be asked again (highness#365). bash 3.2 compatible.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json"
unset ORCA_TERMINAL_HANDLE
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] is there" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
mkdir -p "$T/root"
spec() { bash "$C" spec --key "$1" --title One --root "$T/root" --no-profile; }
choice() { bash "$C" choice D-1 "$1" || no "choice $1"; }

hasnt 'a first worker: no such part' "$(spec D-1)" '## Already decided'
hasnt 'a first worker: no placeholder' "$(spec D-1)" '{{'

choice '{"at":"2026-01-01T10:00:00Z","ask":"m1","question":"Which store?","took":"option","picked":"one file","reply":"one file,\nplease"}'
choice '{"at":"2026-01-02T10:00:00Z","ask":"m2","question":"Which name?","took":"option","picked":"old name"}'
choice '{"at":"2026-01-03T10:00:00Z","ask":"m2","question":"The name, again?","took":"option","picked":"new name","supersedes":"2026-01-02T10:00:00Z"}'
choice '{"at":"2026-01-04T10:00:00Z","ask":"m3","question":null,"took":null}'
choice '{"at":"2026-01-05T10:00:00Z","ask":"m4","question":"Cache or not?","took":"reframed","reply":"drop the feature"}'
choice '{"at":"2026-01-05T11:00:00Z","ask":"m5","question":"Which port?","took":"option","picked":"80","reply":"yes to all","covered":true}'
choice '{"at":"2026-01-05T11:00:00Z","ask":"m5","question":"Which host?","took":"option","picked":"local","reply":"not the far one"}'
choice '{"at":"2026-01-05T12:00:00Z","ask":"m6","question":"Which log?","took":"option","picked":"plain","reply":"yes","covered":true}'
A="$T/state/crew/actions/D-1"; mkdir -p "$A"
echo '{"id":"a1","status":"applied","approved":{"at":"2026-01-06T10:00:00Z"}}' >"$A/a1.json"
echo '{"id":"a2","status":"prepared","prepared_at":"2026-01-06T10:00:00Z"}' >"$A/a2.json"
echo '{"id":"a3","status":"failed","approved":{"at":"2026-01-06T10:00:00Z"}}' >"$A/a3.json"
echo '{"id":"a4","status":"interrupted","approved":{"at":"2026-01-06T10:00:00Z"}}' >"$A/a4.json"

out=$(spec D-1)
has 'the next worker: told not to ask again' "$out" 'never ask it again'
has 'a choice, with the words on one line' "$out" '- Which store? → one file (2026-01-01). Their words: "one file, please"'
has 'the answer that replaced another' "$out" '- The name, again? → new name (2026-01-03)'
hasnt 'the replaced answer is gone' "$out" 'old name'
hasnt 'an answer with no decision is left out' "$out" '- null'
has 'a reframed question' "$out" '- Cache or not? → they reframed the question (2026-01-05). Their words: "drop the feature"'
has 'a yes to the whole list is told from an answer to one point' "$out" '- Which port? → 80 (2026-01-05). Their words: "yes to all". A reply to the list as a whole, not to this point'
has 'a point of the same list answered by itself' "$(printf '%s\n' "$out" | grep 'Which host' | sed 's/$/|/')" 'Their words: "not the far one"|'
has 'the one point of an ask, taken with a yes, is an answer to it' "$(printf '%s\n' "$out" | grep 'Which log' | sed 's/$/|/')" 'Their words: "yes"|'
has 'an action that ran' "$out" '- Action a1, approved 2026-01-06: it ran and succeeded'
hasnt 'an action no one approved yet is not decided' "$out" 'Action a2'
has 'an action that failed needs a new one' "$out" '- Action a3, approved 2026-01-06: it did not go through (failed)'
has 'an action of unknown outcome' "$out" '- Action a4, approved 2026-01-06: its outcome is unknown'
case "$out" in *'## Already decided'*'## How to work'*) ok 'it comes before the steps' ;; *) no 'it comes before the steps' ;; esac
hasnt 'another ticket has none of it' "$(spec D-2)" '## Already decided'
echo 'Review the PR.' >"$T/task"
hasnt 'a task (a second review round) asks its own' \
  "$(bash "$C" spec --key D-1 --title One --root "$T/root" --task-file "$T/task")" '## Already decided'
exit $fail
