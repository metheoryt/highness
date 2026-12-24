#!/usr/bin/env bash
# crew.sh watch (highness#562): a hung telling, a hung candidates command and an Orca that answers nothing are
# cut off: the look ends, the later steps run, and what was owed is told later, once.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_hang.sh"

echo '--- a start that died: its telling hangs'
cp "$T/cands0" "$CANDS"; mkdir -p "$S/autostart/starting"
printf '999999999\trun_aaa111\thttps://t/AB-8\n' >"$S/autostart/starting/AB-8"
again; hang 'orchestration send'; n=$(reports); look
check 'the look ends' "$(reports)" $((n + 1))
until_ok 'its job runs' jobbed
free; look; look
check 'told once' "$(told 'AB-8: an unattended start failed')" 1

echo '--- the candidates command hangs'
jq '.crew.autostart.candidates = "sleep 600"' "$HIGHNESS_CONFIG" >"$T/c"; cp "$HIGHNESS_CONFIG" "$T/c0"; cp "$T/c" "$HIGHNESS_CONFIG"
again; n=$(reports); look
check 'the look ends' "$(reports)" $((n + 1))
until_ok 'its job runs' jobbed
until_ok 'the pass gives up, and says so' grep -q 'the candidates command failed.*no answer within' "$S/autostart/held"
until_ok 'and ends' idle
cp "$T/c0" "$HIGHNESS_CONFIG"

echo '--- Orca answers nothing at all'
again; hang all; n=$(reports); look
check 'the look ends' "$(reports)" $((n + 1))
until_ok 'its job runs' jobbed
free; until_ok 'autostart ends' idle

[ "$fail" -eq 0 ] && echo 'watch_hang_steps: all ok'
exit $fail
