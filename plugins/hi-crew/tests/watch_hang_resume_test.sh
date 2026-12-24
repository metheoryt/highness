#!/usr/bin/env bash
# crew.sh watch (highness#562): the resume of a paused worker that hangs holds no look and is not typed twice;
# the budget is checked all the same, and a check that hangs holds.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_hang.sh"

echo '--- the resume of a paused worker hangs'
H="$HERE/../lib/hold.sh"; mkdir -p "$T/state/held" "$T/ws/paused"
cat >"$T/no-wt.sh" <<'EOS'
[ "$1" = dispatch ] || exit 0
echo "$$" >>"$T/typed"; while [ -e "$T/wt-hangs" ]; do sleep 0.2; done
EOS
jq -cn --arg w "$T/ws/paused" --arg d "$T/acct" '{workspace: $w, session: "s1", config_dir: $d, key: "", via: "wt", since: "x", reason: "r"}' >"$T/state/held/1.json"
touch "$T/wt-hangs"; again; n=$(reports); look
check 'the look ends' "$(reports)" $((n + 1))
until_ok 'its job runs' jobbed
until_ok 'the resume is under way' test -s "$T/typed"
touch -t 202601010000 "$T/state/held/1.json.lock"
live 99 99; bash "$H" pass "$T/acct" >/dev/null
[ -e "$T/acct/highness-hold" ] && ok 'the budget is still checked' || no 'the budget is not checked'
live 20 20; bash "$H" pass "$T/acct" >/dev/null
check 'it is not typed twice' "$(wc -l <"$T/typed" | tr -d ' ')" 1
# The person switched the account meanwhile (hold.sh repoint).
jq -c '.config_dir = "/another"' "$T/state/held/1.json" >"$T/m" && cp "$T/m" "$T/state/held/1.json"
rm "$T/wt-hangs"; until_ok 'it ends: the pause is over' test ! -e "$T/state/held/1.json"
check 'typed once' "$(wc -l <"$T/typed" | tr -d ' ')" 1

echo '--- the budget check hangs'
mkdir -p "$T/slow"; cp -R "$HERE/../lib/." "$T/slow/"; printf 'sleep 600\n' >"$T/slow/budget.sh"
HI_HOLD_CHECK_LIMIT=2 bash "$T/slow/hold.sh" pass "$T/acct" >/dev/null
has 'cut off: no figure, so it holds' "$(sed -n 1p "$T/acct/highness-hold" 2>/dev/null)" 'the check did not end); hold'

[ "$fail" -eq 0 ] && echo 'watch_hang_resume: all ok'
exit $fail
