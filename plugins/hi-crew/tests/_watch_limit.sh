# _watch_limit.sh — the shared start of the watch_limit*_test.sh files (highness#542): _autostart.sh with
# a forge and an Orca that can hang. Split in three: each hang is waited for to its limit.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"
# Long enough for a healthy ticket, short enough to wait for; paced, below, raises it on a slow box.
export HI_WATCH_LIMIT=8 HI_JOBS_SETSID=0
# What the look runs detached is waited for, so a test reads it when the look returns.
export HI_WATCH_FOREGROUND=1
D="$S/watch"
# The forge: it answers with the PR's file, and hangs on a PR while hang-<n> exists. A hung call notes when
# it finds another one still hanging: they hang side by side (order, not seconds: load changes nothing). It
# notes itself first, so of two that start together one sees the other.
cat >"$T/pr.sh" <<'EOF'
n=${1##*/}
[ ! -e "$T/hang-$n" ] || { echo "$$" >>"$T/hung"
  for p in $(cat "$T/hung"); do [ "$p" = "$$" ] || ! kill -0 "$p" 2>/dev/null || : >"$T/hung.together"; done
  sleep 600 | cat; }
cat "$T/pr-$n"
EOF
export T
# Orca: a send hangs, before it is taken, while mute exists, and notes the same.
mv "$T/bin/fakeorca" "$T/bin/orca2"
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
[ "$2" != send ] || [ ! -e "$T/mute" ] || {
  echo "$$" >>"$T/sends"
  for p in $(cat "$T/sends"); do [ "$p" = "$$" ] || ! kill -0 "$p" 2>/dev/null || : >"$T/sends.together"; done
  sleep 600; }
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
# paced: a look with nothing hung, and the limit from the time it took: a ticket is a part of a look, so on
# a box too busy to look at one in 8 s the limit grows with it, and only a hung call meets it.
paced() {
  local s=$SECONDS; : >"$T/cands0"; CANDS="$T/cands0" HI_WATCH_LIMIT=600 HI_WATCH_TOTAL=3000 look; s=$((SECONDS - s))
  [ "$s" -le 8 ] || HI_WATCH_LIMIT=$s
  export HI_WATCH_TOTAL=$((HI_WATCH_LIMIT * 5))
}
told() { grep -c -- "$1" "$T/starts.send" 2>/dev/null; }
skipped() { bash "$HERE/../lib/register.sh" log read --entry hi-crew-watch --kind report | tail -1 | jq -r '.skipped // ""'; }
