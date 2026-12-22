# _watch_limit.sh — the shared start of the watch_limit*_test.sh files (highness#542): _autostart.sh with
# a forge and an Orca that can hang. Split in three: each hang is waited for to its limit.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"
# Long enough for a healthy ticket on a loaded box, short enough to wait for.
export HI_WATCH_LIMIT=8 HI_JOBS_SETSID=0
D="$S/watch"
# The forge: it answers with the PR's file, and hangs on a PR while hang-<n> exists.
cat >"$T/pr.sh" <<'EOF'
n=${1##*/}
[ ! -e "$T/hang-$n" ] || { echo "$$" >>"$T/hung"; sleep 600 | cat; }
cat "$T/pr-$n"
EOF
export T
# Orca: a send hangs, before it is taken, while mute exists.
mv "$T/bin/fakeorca" "$T/bin/orca2"
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
[ "$2" != send ] || [ ! -e "$T/mute" ] || sleep 600
exec "$T/bin/orca2" "$@"
EOF
chmod +x "$T/bin/fakeorca"
# Slots for the four tickets' workers and one more start.
reset; cfg '{"max_active": 5}'
jq -c --arg t "$T" '.crew += {pr_state: "sh \"\($t)/pr.sh\" {{PR}}", jobs: {j: {run: "echo x >>\"\($t)/job\"", every: "daily"}}}' \
  "$HIGHNESS_CONFIG" >"$T/c" && mv "$T/c" "$HIGHNESS_CONFIG"
st() { printf '{"state":"%s","ci":"pending","head":"c1","people":%s}\n' "$2" "$3" >"$T/pr-$1"; }
rec() { bash "$C" record "H-$1" "{\"pr\":\"https://forge/pr/$1\",\"run\":\"run_aaa111\",\"root\":\"$T/root\"}" >/dev/null; st "$1" open 0; }
look() { bash "$C" watch 2>"$T/err" >/dev/null; }
told() { grep -c -- "$1" "$T/starts.send" 2>/dev/null; }
skipped() { bash "$HERE/../lib/register.sh" log read --entry hi-crew-watch --kind report | tail -1 | jq -r '.skipped // ""'; }
