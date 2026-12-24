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

echo '--- whether the repo is trusted is not told'
printf '{"key":"AB-3","title":"Third","url":"https://t/AB-3","created":"2026-01-01"}\n' >"$CANDS"
printf 'case "$*" in *trust*) sleep 600 ;; esac\n' >"$T/no-wt.sh"; bash "$C" autostart >/dev/null 2>&1; rm "$T/no-wt.sh"
check 'nothing starts, its one try is kept' "$(starts) $(ls "$S/autostart/tried" 2>/dev/null | grep -c AB-3)" '0 0'
has 'and that is said' "$(bash "$C" held)" 'autostart skips AB-3: whether path:'
cp "$T/cands0" "$CANDS"

echo '--- Orca answers nothing at all'
again; hang all; n=$(reports); look
check 'the look ends' "$(reports)" $((n + 1))
until_ok 'its job runs' jobbed
free; until_ok 'autostart ends' idle

[ "$fail" -eq 0 ] && echo 'watch_hang_steps: all ok'
exit $fail
