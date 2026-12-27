#!/usr/bin/env bash
# lib/plan-order.sh (highness#595): a goal's plan is the one home of the order of work, and a script shows where its
# tickets disagree with it. It changes nothing, and what it could not read is never taken for agreement.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_sandbox.sh"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
L="$HERE/../lib"; T="$SANDBOX"; export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json"; echo '{}' >"$HIGHNESS_CONFIG"
mkdir -p "$T/bin" "$T/gh"
# gh: the issues of $T/gh/<owner>_<repo>_<n>; one that is not there is null in the answer, and gh then fails.
cat >"$T/bin/gh" <<'S'
#!/usr/bin/env bash
echo "$*" >>"$T/asked"
[ ! -e "$T/offline" ] || exit 1
rc=0; out='{}'
while read -r k o r n; do
  f="$T/gh/${o}_${r}_$n"; [ -f "$f" ] && v=$(cat "$f") || { v=null; rc=1; }
  out=$(jq -c --arg k "$k" --argjson v "$v" '.[$k] = {x: $v}' <<<"$out")
done < <(printf '%s' "$*" | grep -oE 't[0-9]+: repository\(owner: "[^"]*", name: "[^"]*"\) \{ x: issueOrPullRequest\(number: [0-9]+' | sed -E 's/: repository\(owner: "/ /; s/", name: "/ /; s/"\) \{ x: issueOrPullRequest\(number: / /')
jq -nc --argjson d "$out" '{data: $d}'; exit $rc
S
chmod +x "$T/bin/gh"; export T PATH="$T/bin:$PATH"
is() { jq -nc --arg s "$2" --arg b "${3:-}" 'if $s == "PR" then {__typename: "PullRequest"} else {__typename: "Issue", state: $s, body: $b} end' >"$T/gh/acme_app_$1"; }
at() { HIGHNESS_NOW=$(jq -nr --argjson d "$1" '1767225600 + $d * 86400 | floor | todate'); export HIGHNESS_NOW; }
goal() { bash "$L/goal.sh" open "$1" "$(jq -nc --arg p "$2" '{title: "G", done_criterion: "x", due: "1d"} + (if $p == "" then {} else {plan: $p} end)')" >/dev/null; }
under() { bash "$L/register.sh" add "$2" "$(jq -nc --arg g "$1" --argjson x "$3" '{kind: "pointer", parent: $g, title: "t"} + $x')"; }
plan() { bash "$L/plan-order.sh" "$@" 2>&1; }
sec() { bash "$L/plan-order.sh" section; }
at 0

echo '--- nobody has a goal with a plan'
check 'nothing is asked and nothing shown' "$(plan check --timer)|$(sec)|$(ls "$T/asked" 2>/dev/null)" '||'
goal bare ''; check 'nor for a goal with none' "$(sec)" ''
goal f '#2'; at 0.05; plan check --timer >/dev/null; check 'the first plan is read within the hour' "$(jq -r '.goals[].goal' "$T/state/plan-order/last.json")" f
bash "$L/register.sh" remove f; rm -rf "$T/state/plan-order"; rm -f "$T/asked"; at 0

echo '--- what disagrees'
goal g 'Bring it home. Done: #1. Beside it #6 since May. The order: #2 -> #3 (first half) -> #4 -> acme/app#5 -> #6, see https://github.com/acme/app/pull/40 and #41. Later: #7, utf-8, other#9.'
is 1 CLOSED; is 2 OPEN; is 3 OPEN 'Text
- **After** #5 (which brings the list), before #2.
After all of #7 it is easy.'; is 4 OPEN '**After** #1 and #2. See #6.'; is 5 OPEN; is 6 OPEN 'After #5.'; is 7 OPEN '**After** #6.'; is 8 OPEN; is 41 PR
for i in 3 8; do under g "n$i" "{\"refs\":[\"acme/app#$i\"]}"; done; under g w10 '{"key":"app-10","url":"https://github.com/acme/app/issues/10"}'; is 10 CLOSED
under g l1 '{"source":"turns","refs":["acme/app#11"]}'; is 11 OPEN
has 'before the first check it says so' "$(sec)" 'No check of the plans'
sums() { cat "$T"/state/register/* "$T/state/log.jsonl" 2>/dev/null | cksum; ls "$T/state/register"; }
was=$(sums); O=$(plan check)
has 'a closed ticket still in the list, and no pull request' "$O" 'closed, still in the list: acme/app#1
'
has 'an open one under the goal that it lacks; no closed one, and no loose end' "$O" 'open under it, not in the list: acme/app#8
'
has 'a ticket before one it comes after, by the arrows and not by where it is first named' "$O" 'out of order: acme/app#2 stands before acme/app#3, which it comes after, acme/app#3 stands before acme/app#5, which it comes after
'
has 'what it could not place is said' "$O" 'could not be read or placed: other#9'
hasnt 'a word with a number is no ticket' "$O" utf-8
check 'the plan, the entries and the log are as they were' "$(sums)" "$was"
check 'one call for them all' "$(grep -c graphql "$T/asked")" 1
S=$(sec); has 'the pulse has it, one line a goal' "$(printf '%s\n' "$S" | jq -r '"\(.id): \(.next)"')" 'plan-order-g: closed, still in the list: acme/app#1; open under it'
check 'and only that' "$(printf '%s\n' "$S" | grep -c .)" 1

echo '--- the plan corrected, the goal parked'
bash "$L/register.sh" add g '{"plan":"#3 -> #2"}'
check 'a plan corrected since is not blamed for what it was' "$(sec)" ''
rm -f "$T/gh/acme_app_2"; O=$(plan check g); has 'a ticket that is not there is said, the others are read' "$O" 'or placed: acme/app#2'; has 'and only that goal is read' "$O" 'g:'
is 2 OPEN; is 3 OPEN; is 8 CLOSED; plan check >/dev/null; check 'all agrees: nothing' "$(sec)" ''

goal s 'First #2 -> #5 and #4 -> #6 (with #9) -> https://forge.example/a/b/issues/12, XY-7. See https://example.com/x'; is 4 OPEN; is 5 OPEN '**After** #4.'; is 6 OPEN '**After** #4 and #9.'; is 9 OPEN
under s x9 '{"key":"XY-9","url":"https://forge.example/a/b/issues/12"}'; under s x8 '{"refs":["what-8"]}'
has 'a plan of which nothing can be read is no lost connection' "$(plan check s)" 'or placed: #2, #4, #5, #6, https://forge.example/a/b/issues/12, what-8, xy-7'
under s x6 '{"refs":["acme/app#6"]}'; O=$(plan check s)
hasnt 'those of one step have no order between them, and one in parentheses is an aside' "$O" 'out of order'
has 'another forge, and a key nobody knows, are said and not dropped' "$O" 'or placed: https://forge.example/a/b/issues/12, what-8, xy-7'
hasnt 'an entry the plan names by its link is in the list' "$O" 'xy-9'
bash "$L/register.sh" remove x9; bash "$L/register.sh" remove x8; bash "$L/register.sh" remove x6; bash "$L/goal.sh" drop s 'over' >/dev/null 2>&1 || bash "$L/register.sh" remove s
goal a 'See [the list](https://github.com/acme/app/issues/3) -> #2 (after #1, split out #8). https://forge.example/a/b/issues/12'; is 8 OPEN; is 9 OPEN
under a a8 '{"refs":["https://github.com/acme/app/pull/40","acme/app#41","acme/app#8"]}'; under a a9 '{"key":"acme/app#9","url":"https://forge.example/a/b/issues/1"}'; O=$(plan check a)
has 'an aside is no part of the list, nor is a link that only begins the same; a pull request linked first hides no issue' "$O" 'open under it, not in the list: acme/app#8, acme/app#9
'
hasnt 'nor is a closed one in it blamed' "$O" 'closed,'; hasnt 'the target of a link is read' "$O" 'acme/app#3'
for i in a8 a9 a; do bash "$L/register.sh" remove $i; done; is 8 CLOSED
goal b '(#8 -> #2)'; under b b8 '{"refs":["acme/app#8"]}'; has 'a plan all in parentheses is not taken for an empty one' "$(plan check b)" 'every ticket it names stands in parentheses'
bash "$L/register.sh" add b '{"plan":"#4 -> #5"}'; is 4 OPEN '**After [[Bug] #99, the list](https://github.com/acme/app/issues/5) (long ago).**'; is 5 OPEN; bash "$L/register.sh" remove b8; under b b4 '{"refs":["acme/app#4"]}'
has 'what a ticket waits for may be a link' "$(plan check b)" 'acme/app#4 stands before acme/app#5'; bash "$L/register.sh" add b '{"plan":"[#5](docs/x.md) -> https://jira.example/projects/ZZ/issues/ZZ-3"}'; under b b5 '{"refs":["acme/app#8","acme/web#3"]}'; under b b6 '{"refs":["nobody#3","acme/app#41"]}'; O=$(plan check b)
has 'a link to a page is its text, another tracker is said, and so is an entry with nothing but a pull request that reads' "$O" 'or placed: nobody#3, zz-3'
hasnt 'and a second repo in an entry leaves the bare numbers readable' "$O" '#5'; for i in b5 b6 b4 b; do bash "$L/register.sh" remove $i; done; is 4 OPEN

echo '--- silence is no agreement'
at 3.1; has 'a check that stopped says so, though all agreed' "$(sec)" 'STOPPED, last on 2026-01-01'
touch "$T/offline"; has 'nothing could be read: said' "$(plan check; echo "exit $?")" 'exit 1'; has 'and the last check stands' "$(sec)" 'last on 2026-01-01'
: >"$T/asked"; plan check --timer >/dev/null; plan check --timer >/dev/null; check 'the watch asks once' "$(grep -c graphql "$T/asked")" 1
rm "$T/offline"; at 3.2; plan check --timer; check 'and again in an hour, not a day' "$(sec)" ''
: >"$T/asked"; at 3.9; plan check --timer; check 'then once a day' "$(cat "$T/asked")" ''; at 4.3; plan check --timer >/dev/null; check 'the day after it does' "$(grep -c graphql "$T/asked")" 1

at 4.32; bash "$L/register.sh" add g '{"plan":"#3 -> #2, #1"}'; plan check --timer >/dev/null; check 'a plan corrected since is not read at once' "$(sec)" ''
at 4.4; plan check --timer >/dev/null; has 'but within the hour' "$(sec)" 'still in the list: acme/app#1'
: >"$T/asked"; at 4.5; plan check --timer >/dev/null; check 'and then no more' "$(cat "$T/asked")" ''
bash "$L/goal.sh" park g >/dev/null; for d in 6 8 10; do at $d; plan check --timer >/dev/null; done; bash "$L/goal.sh" drive g >/dev/null
hasnt 'all parked meanwhile: it did not stop' "$(sec)" STOPPED

at 18; plan check >/dev/null; at 20; echo '{' >"$T/state/register/bad.json"; plan check --timer >/dev/null; rm "$T/state/register/bad.json"; at 20.05; : >"$T/asked"; plan check --timer >/dev/null
check 'a register that did not read: tried again in an hour too' "$(grep -c graphql "$T/asked")" 1

echo '--- a tracker with keys'
mkdir -p "$T/repo"; mkdir "$T/lib2"; cp "$L"/* "$T/lib2/" 2>/dev/null
printf '#!/usr/bin/env bash\n[ "$2" = "$T/repo" ] || exit 1\ncase "$4" in AB-1) echo %s ;; AB-2) echo %s ;; *) exit 3 ;; esac\n' "'{\"closed\":true}'" "'{\"closed\":false,\"role\":\"todo\",\"description\":\"After AB-4.\"}'" >"$T/lib2/tracker.sh"
goal k 'AB-1, then AB-2 and AB-4'; under k AB-2 "{\"key\":\"AB-2\",\"root\":\"$T/repo\"}"
O=$(bash "$T/lib2/plan-order.sh" check k); has 'read through the tracker of their repo' "$O" 'closed, still in the list: ab-1'; has 'one it does not know is said' "$O" 'or placed: ab-4'
exit $fail
