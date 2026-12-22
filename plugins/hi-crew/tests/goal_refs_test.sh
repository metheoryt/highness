#!/usr/bin/env bash
# Work with no worker under a goal: crew.sh link <ref> <goal> keeps a pointer holding the ref
# (a PR or issue url, a ticket key, owner/repo#n), and crew.sh groups - joins the pulse's section
# lines to what holds their ref: each thing once, under its goal, the live source's line before a
# thread's note. Two things that only might be the same stay apart.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
G="$HERE/../../hi/lib/goal.sh"
R="$HERE/../../hi/lib/register.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND HI_REGISTER_SH
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
fresh() {
  rm -rf "$HIGHNESS_STATE"
  bash "$G" open ship '{"done_criterion":"it ships","appetite":"2w"}' --drive
  bash "$G" open docs '{"kind":"direction","bar":"current","budget":"1h/w"}'
}
link() { bash "$C" link "$@" 2>"$T/err"; }
refused() { # <label> <want in stderr> <link args…>
  local label=$1 want=$2 rc; shift 2
  link "$@"; rc=$?
  check "$label: exit 2" "$rc" 2
  case "$(cat "$T/err")" in *"$want"*) ok "$label: says why" ;; *) no "$label: says why: $(cat "$T/err")" ;; esac
}
entries() { bash "$R" list --kind pointer | jq -r 'select(has("key") | not) | "\(.parent):\(.refs | join(","))"' | sort | tr '\n' ' '; }
# items <lines file>: "goal[title+title …|…]" for every goal that has items, an item's lines in order.
items() {
  bash "$C" groups - <"$1" | jq -r 'select(.items | length > 0)
    | "\(.id)[\(.items | map(if .lines == [] then "(\(.title))" else (.lines | map(.title // .error) | join("+")) end) | join("|"))]"' | tr '\n' ' '
}
F=https://git.example/acme

echo '--- link: an entry that holds the ref, not a worker ticket'
fresh
link "$F/api/pulls/12" ship '{"title":"Add login","session":"s1","cwd":"/w"}' || no "link: $(cat "$T/err")"
e=$(bash "$R" list --kind pointer)
check 'the entry' "$(printf '%s' "$e" | jq -c '[.parent, .refs, .title, .session, .cwd, has("key")]')" "[\"ship\",[\"$F/api/pulls/12\"],\"Add login\",\"s1\",\"/w\",false]"
check 'no worker ticket' "$(bash "$C" list)" ''
link "$F/api/pulls/12/files" docs
check 'linking it again moves the one entry' "$(entries)" "docs:$F/api/pulls/12 "
check 'the move keeps the title' "$(bash "$R" list --kind pointer | jq -r .title)" 'Add login'
link "$F/api/pulls/12" inbox
check 'inbox unlinks' "$(entries)" "inbox:$F/api/pulls/12 "
link AB-3 ship; link 'acme/web#7' ship
check 'a ticket key and owner/repo#n' "$(entries)" "inbox:$F/api/pulls/12 ship:AB-3 ship:acme/web#7 "
check 'says what moved' "$(link AB-3 docs; cat "$T/err")" 'crew: AB-3 serves docs (was ship)'

echo '--- link: what it refuses, writing nothing'
before=$(entries)
refused 'not a ref' 'not a ticket' 'fix the login' ship
refused 'a bare number' 'not a ticket' '#12' ship
refused 'a status' 'status' AB-9 ship '{"status":"open"}'
refused 'no such goal' 'no goal nope' AB-9 nope
refused 'nothing to unlink' 'AB-9' AB-9 inbox
link "$F/one/issues/5" ship; link https://git.example/other/one/issues/5 ship
link "$F/x/one/issues/5" ship
refused 'a short ref that fits two' 'more than one' 'one#5' docs
check 'nothing was written for them' "$(entries | tr ' ' '\n' | grep -vc '/one/')" "$(printf '%s' "$before" | tr ' ' '\n' | grep -c .)"

echo '--- a goal with no worker: a tracker ticket, a PR and a thread under it'
fresh
link AB-3 ship; link "$F/api/pulls/12" ship; link 'web#7' ship '{"title":"The seven"}'
link "$F/api/pulls/99" ship '{"title":"Not listed"}'
cat >"$T/lines" <<L
{"section":"threads","group":"you","title":"thread of 12","refs":["api#12"],"next":"old words"}
{"section":"threads","group":"you","title":"thread of 7","refs":["web#7"]}
{"section":"threads","group":"you","title":"loose thread","refs":["#12"]}
{"section":"tickets","group":"you","title":"ticket 3","url":"https://jira.example/browse/AB-3","key":"AB-3"}
{"section":"my PRs","group":"you","title":"pr 12","url":"$F/api/pulls/12","next":"merge it"}
{"section":"my PRs","group":"you","title":"pr 13","url":"$F/api/pulls/13"}
{"section":"broken","error":"exit 3"}
L
check 'grouped, each once, the live line first' "$(items "$T/lines")" 'ship[pr 12+thread of 12|thread of 7|ticket 3|(Not listed)] inbox[loose thread|pr 13|exit 3] '
check 'an unlinked line says the ref to link it by' "$(bash "$C" groups - <"$T/lines" | jq -r '.items[] | select(.lines[0].title == "pr 13") | .ref')" "$F/api/pulls/13"
check 'without lines: the linked entries alone' "$(bash "$C" groups | jq -r 'select(.id == "ship") | .items | length')" 4

echo '--- one PR from a thread and from the forge, linked nowhere: once'
fresh
cat >"$T/lines" <<L
{"section":"threads","title":"by url","refs":["$F/api/pulls/12"]}
{"section":"threads","title":"by name","refs":["acme/api#12"]}
{"section":"my PRs","title":"pr 12","url":"$F/api/pulls/12"}
{"section":"team","title":"team 12","url":"$F/api/pulls/12/"}
L
check 'once' "$(items "$T/lines")" 'inbox[pr 12+team 12+by url+by name] '

echo '--- what only might be the same stays apart'
cat >"$T/lines" <<L
{"section":"threads","title":"short","refs":["api#12"]}
{"section":"my PRs","title":"acme","url":"$F/api/pulls/12"}
{"section":"my PRs","title":"other","url":"https://git.example/other/api/pulls/12"}
{"section":"my PRs","title":"suffix","url":"$F/my-api/pulls/12"}
{"section":"gl","title":"mr","url":"https://gl.example/g/s/api/-/merge_requests/12"}
{"section":"gl","title":"issue","url":"https://gl.example/g/s/api/-/issues/12"}
{"section":"k","title":"k acme","key":"lib-4","url":"$F/lib/issues/4"}
{"section":"k","title":"k other","key":"lib-4","url":"https://git.example/other/lib/issues/4"}
L
check 'apart' "$(items "$T/lines")" 'inbox[short|acme|other|suffix|mr|issue|k acme|k other] '

echo '--- longer and shorter names of one thing are one thing, with no url about'
fresh
link 'acme/web#7' ship '{"title":"seven"}'
echo '{"section":"threads","title":"short","refs":["web#7"]}' >"$T/lines"
check 'linked long, named short' "$(items "$T/lines")" 'ship[short] '
link 'web#7' docs
check 'link by the short name moves it' "$(entries)" 'docs:acme/web#7 '
fresh
link 'web#7' ship '{"title":"seven"}'
echo '{"section":"threads","title":"long","refs":["acme/web#7"]}' >"$T/lines"
check 'linked short, named long' "$(items "$T/lines")" 'ship[long] '
cat >>"$T/lines" <<L
{"section":"threads","title":"short","refs":["web-7"]}
{"section":"tickets","title":"url","url":"$F/web/issues/7"}
L
check 'url, long and short: one' "$(items "$T/lines")" 'ship[url+long+short] '
echo '{"section":"threads","title":"another owner","refs":["other/web#7"]}' >>"$T/lines"
check 'two owners: the short name is neither' "$(items "$T/lines")" 'ship[short] inbox[url+long|another owner] '
fresh
link AB-3 ship
cat >"$T/lines" <<L
{"section":"tickets","title":"tracker","url":"https://jira.example/browse/AB-3"}
{"section":"my PRs","title":"repo ab","url":"$F/ab/pulls/3"}
L
check 'a tracker key is not the repo of that name' "$(items "$T/lines")" 'ship[tracker] inbox[repo ab] '

echo '--- linked work the check just finished: in the goal it served, with nothing to link again'
fresh
cat >"$T/lines" <<L
{"section":"linked work","group":"done","title":"landed","goal":"ship","refs":["$F/api/pulls/12"]}
{"section":"linked work","group":"done","title":"old goal","goal":"gone","refs":["$F/api/pulls/14"]}
{"section":"threads","title":"its note","refs":["$F/api/pulls/12"]}
{"section":"team","title":"pr 13","url":"$F/api/pulls/13","goal":"ship"}
L
check 'its goal, else the inbox; no other section names one' "$(items "$T/lines")" 'ship[landed+its note] inbox[old goal|pr 13] '
check 'no ref to link by' "$(bash "$C" groups - <"$T/lines" | jq -r '.items[] | select(has("ref")) | .lines[0].title')" 'pr 13'

echo '--- a worker ticket: its lines under its key, in its goal'
fresh
bash "$C" record api-5 "{\"title\":\"five\",\"parent\":\"ship\",\"url\":\"$F/api/issues/5\",\"pr\":\"$F/api/pulls/6\"}"
cat >"$T/lines" <<L
{"section":"threads","title":"note","refs":["api#5"]}
{"section":"in progress","title":"issue 5","url":"$F/api/issues/5"}
L
check 'under the ticket' "$(bash "$C" groups - <"$T/lines" | jq -c 'select(.id == "ship") | [.tickets, (.items[] | [.key, (.lines | map(.title))])]')" '[["api-5"],["api-5",["issue 5","note"]]]'
link "$F/api/pulls/6" docs
check 'linking its PR links the ticket' "$(bash "$C" get api-5 | jq -r .parent) $(entries)" 'docs '

echo '--- a worker starts on linked work: one entry, the goal kept'
fresh
link "$F/api/issues/5" ship "{\"refs\":[\"$F/api/pulls/6\"]}"
bash "$C" record api-5 "{\"title\":\"five\",\"url\":\"$F/api/issues/5\"}"
check 'the ticket takes the goal and the refs' "$(bash "$C" get api-5 | jq -c '[.parent, (.refs | length)]') $(entries)" '["ship",2] '
link "$F/api/pulls/8" docs
bash "$C" record api-9 "{\"title\":\"nine\",\"parent\":\"ship\"}"
bash "$C" record api-9 "{\"pr\":\"$F/api/pulls/8\"}"
check 'a goal the ticket has stays' "$(bash "$C" get api-9 | jq -r .parent) $(entries)" 'ship '

echo '--- nobody owes a report on linked work; an item left in the inbox still rises'
fresh
link AB-3 ship; link AB-4 ship; link AB-4 inbox
later=$(jq -nr --argjson s "$(($(date -u +%s) + 5 * 86400))" '$s | todate')
check 'risen' "$(HIGHNESS_NOW=$later bash "$R" rises | jq -r 'select(.kind == "pointer") | "\(.id) \(.why | join(","))"')" 'ref-ab-4 undecided'

exit $fail
