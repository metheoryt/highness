# _watch_hang.sh — the shared start of the watch_hang*_test.sh files (highness#562): _watch_limit.sh with an Orca
# that can hang on any call. Nothing runs in the foreground here. Split in three: each hang is waited for.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_watch_limit.sh"
export HI_AUTOSTART_LIMIT=8; unset HI_WATCH_FOREGROUND
# Orca hangs on a call named in $T/hangs ("worker-start", "account list", or "all") until that file goes,
# then answers as ever. A hung call notes itself.
mv "$T/bin/fakeorca" "$T/bin/orca3"
cat >"$T/bin/fakeorca" <<'EOS'
#!/bin/sh
while grep -qxF -e all -e "$1 $2" "$T/hangs" 2>/dev/null; do echo "$1 $2 $$" >>"$T/hanging"; sleep 0.2; done
exec "$T/bin/orca3" "$@"
EOS
chmod +x "$T/bin/fakeorca"
hang() { : >"$T/hanging"; printf '%s\n' "$1" >"$T/hangs"; }
free() { rm -f "$T/hangs"; }
# until_ok <what> <command...>: wait for it, a minute at most.
until_ok() { local n=$1 i=0; shift; while ! "$@" 2>/dev/null; do [ $i -lt 600 ] || { no "$n: never came"; return 1; }; sleep 0.1; i=$((i + 1)); done; ok "$n"; }
idle() { [ ! -e "$S/autostart/lock" ]; }
reports() { bash "$HERE/../lib/register.sh" log read --entry hi-crew-watch --kind report | wc -l | tr -d ' '; }
jobbed() { [ -e "$T/job" ]; }
ended() { ! bash "$HERE/../lib/jobs.sh" list | awk -F'\t' '$2 == "running" { f = 1 } END { exit !f }' && [ ! -e "$T/state/jobs/tick.lock" ]; }
# again: the job is due once more; the last one has written its state first.
again() { until_ok 'the last job is over' ended; rm -f "$T/job"; rm -rf "$T/state/jobs"; }
paced; until_ok 'the first look: autostart is done' idle; until_ok 'the first look: its job ran' jobbed
