#!/usr/bin/env bash
# The close-out (_closeout.sh) while a chat closes the same ticket by hand, or closes it and starts it again.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_closeout.sh"

# --- a chat at the same moment
setup 22
cat >"$T/restart" <<SH
rm -f "$T/restart"; bash "$C" close $K 2>/dev/null
SH
pass
check 'a chat closes it meanwhile: closed, not opened again' "$(facts) $(place)" 'closed gone'
setup 23
cat >"$T/restart" <<SH
rm -f "$T/restart"; bash "$C" close $K 2>/dev/null
bash "$C" record $K '{"dispatch":"ctx_b","run":"run_a","created_at":"2099-01-01T00:00:00Z"}'
SH
pass
check 'a chat closes it and starts it again meanwhile: the new start stays open' "$(bash "$C" get --last "$K" | jq -r .dispatch)" ctx_b
check 'and nothing says it was closed out' "$(told)" ''

# The same while the last close asks the forge: the event is kept by then, so the first read after it is that one.
printf '{"crew":{"pr_state":"sh {{ROOT}}/state.sh"}}' >"$T/root/.claude/highness.local.json"
cat >"$T/root/state.sh" <<SH
if [ -e "$T/meanwhile" ] && grep '^done ' "$S"/watch/*.closeout >/dev/null 2>&1; then
  mv "$T/meanwhile" "$T/meanwhile.sh"; sh "$T/meanwhile.sh" >/dev/null 2>&1; echo ran >"$T/ran"
fi
cat "$T/root/state.json"
SH
setup 26; echo "bash '$C' close $K" >"$T/meanwhile"; pass
check 'a chat closes it as the close asks the forge: no entry comes back' "$(cat "$T/ran") $(ls "$T/state/register" 2>/dev/null | grep -c "$K") $(facts)" 'ran 0 closed'
rm -f "$T/ran"
setup 27; cat >"$T/meanwhile" <<SH
bash "$C" close $K
bash "$C" record $K '{"dispatch":"ctx_b","run":"run_a","task":"task_b","workspace":"/new","created_at":"2099-01-01T00:00:00Z"}'
echo '{"state":"open"}' >"$S/watch/$K.json"
SH
pass
check 'and starts it again: the new facts and notes are untouched' \
  "$(cat "$T/ran") $(bash "$C" get --last "$K" | jq -r '"\(.dispatch) \(.task) \(.workspace)"') $(jq -r .state "$S/watch/$K.json")" 'ran ctx_b task_b /new open'

exit "$fail"
