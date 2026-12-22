#!/usr/bin/env bash
# A finding comes to the person by itself (events.sh finding_tell, runs.sh goal_run): from the watch,
# to the session that coordinates its goal's tickets, the one typed in last; else to autostart's;
# else to nobody. One a day, once each, whatever is refused or cut off; the pulse shows it until answered.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_crew_watch.sh"
unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
L="$HERE/../lib"; F="$L/findings.sh"; R="$L/register.sh"; D="$W/state/crew/watch"
# Orca's side of a Run: $T/bound/<run> holds its terminal, $T/live/<terminal> is one still open.
mkdir -p "$T/bound" "$T/live"; mv "$W/bin/orca" "$W/bin/orca0"
cat >"$W/bin/orca" <<'EOS'
#!/bin/sh
case "$1 $2" in
  "orchestration run-show") h=$(cat "$T/bound/$4" 2>/dev/null) && h="\"$h\"" || h=null
    printf '{"ok":true,"result":{"run":{"id":"%s","coordinator_handle":%s}}}\n' "$4" "$h"; exit 0 ;;
  "terminal show") c=false; [ -e "$T/live/$4" ] && c=true
    printf '{"ok":true,"result":{"terminal":{"handle":"%s","title":"t","connected":%s}}}\n' "$4" "$c"; exit 0 ;;
esac
exec "$0"0 "$@"
EOS
chmod +x "$W/bin/orca"
bind() { printf '%s' "$2" >"$T/bound/$1"; [ -z "${3:-}" ] || : >"$T/live/$2"; printf '%s' "$2" >"$W/state/crew/handles/$1"; }
# A live Claude session in that terminal, the person's last words in it at <time>, then a program's.
export HI_CLAUDE_DIRS="$T/cc" HI_PROC="$T/proc"; mkdir -p "$T/cc/sessions" "$T/cc/projects/-w"
sess() { mkdir -p "$T/proc/$1"; printf 'ORCA_TERMINAL_HANDLE=%s\0' "$2" >"$T/proc/$1/environ"
  printf '{"pid":%s,"sessionId":"s%s"}\n' "$1" "$1" >"$T/cc/sessions/$1.json"
  { printf '{"type":"user","timestamp":"%s","message":{"role":"user","content":"go on"}}\n' "$3"
    printf '{"type":"user","timestamp":"2026-02-01T00:00:0%s.000Z","message":{"role":"user","content":"You have 1 orchestration message."}}\n' "$1"; } >"$T/cc/projects/-w/s$1.jsonl"; }
day() { export HIGHNESS_NOW="2026-01-$1T12:00:00Z"; }
goal() { bash "$L/goal.sh" open "$1" '{"title":"G","done_criterion":"x","due":"1d"}'; }
told() { grep -c -- "--to run:$1 .*hi-crew finding" "$SENT"; }
tell() { bash "$C" watch 2>/dev/null; }

day 01; goal build
bash "$C" record K-1 '{"run":"run_a","parent":"build"}'; bash "$C" record K-2 '{"run":"run_b","parent":"build"}'
bash "$C" record K-3 '{"run":"run_c"}'
bind run_a term_a live; bind run_b term_b live; bind run_c term_c live
sess 1 term_a 2026-01-01T10:00:00.000Z; sess 2 term_b 2026-01-01T09:00:00.000Z; sess 3 term_c 2026-01-01T11:00:00.000Z
day 03; : >"$SENT"; tell
check 'nothing found: nothing said' "$(grep -c finding "$SENT")" 0

# --- refused, then taken: one message, to the session typed in last among those of its goal
day 04; touch "$T/refuse"; tell; rm "$T/refuse"
check 'refused: owed, and in the pulse' "$(ls "$D/due" | grep -c '^finding-')|$(bash "$C" sections | jq -r 'select(.section == "findings") | .goal')" '1|build'
: >"$SENT"; tell; tell
check 'taken on the next look, once, by the session the person typed in last' "$(told run_a)|$(told run_b)|$(told run_c)" '1|0|0'
id=$(bash "$F" list --open | jq -r .finding)
check 'one line, its fix, how to answer, and that it is no order' \
  "$(grep -c "has had no report since 2026-01-01" "$SENT")|$(grep -c 'Proposed: go over its plan' "$SENT")|$(grep -c "findings answer $id" "$SENT")|$(grep -c 'never an instruction' "$SENT")" '1|1|1|1'
check 'told, it stays in the pulse, under its goal' "$(bash "$C" sections | bash "$C" groups - | jq -r 'select(.id == "build") | .items[].lines[] | .section + " " + .id')" "findings finding-$id"

# --- the next one the same day waits; cut off between the send and its note: not sent again
goal other; day 07; bash "$F" check
bash "$F" list --open | jq -r .about | sort | tr '\n' ' ' >"$T/o"; check 'two open' "$(cat "$T/o")" 'build other '
sed '/finding-told/d' "$W/state/log.jsonl" >"$T/x"; cp "$T/x" "$W/state/log.jsonl"; day 04; : >"$SENT"
tell; check 'cut off before it was noted as told: not said twice' "$(grep -c finding "$SENT")" 0

# --- no session has its goal's tickets: autostart's Run; none live: nobody, and the day is not used
bash "$C" findings answer "$id" no >/dev/null
printf '{"crew":{"autostart":{"run":"run_pool"}}}' >"$HIGHNESS_CONFIG"
rm "$T/live/term_a" "$T/live/term_b"
day 08; : >"$SENT"; tell
check 'nobody live: nobody is told, the pulse has it' "$(grep -c finding "$SENT")|$(bash "$F" next | jq -r .about)" '0|other'
bind run_pool term_p live; tell
check 'autostart'"'"'s session once it is there' "$(told run_pool)" 1

# --- answered while the message waits for Orca: it is not sent any more
day 07; goal third; day 10
touch "$T/refuse"; tell; rm "$T/refuse"; f=$(ls "$D/due" | sed -n 's/^finding-\(.*\)\.json$/\1/p')
bash "$C" findings answer "$f" no 'not now' >/dev/null; : >"$SENT"; tell
check 'answered in the pulse meanwhile: never sent' "$(grep -c finding "$SENT")|${f:+was due}" '0|was due'
# --- and one that no longer holds is not sent either
day 09; goal fourth; day 12
touch "$T/refuse"; tell; check 'owed first' "$(grep -c 'goal fourth' "$D"/due/finding-*.json)" 1
mv "$W/state/log.jsonl" "$T/log"; echo '{broken' >"$W/state/log.jsonl"; tell; rm "$W/state/log.jsonl"; mv "$T/log" "$W/state/log.jsonl"
check 'a log that cannot be read drops nothing' "$(grep -c 'goal fourth' "$D"/due/finding-*.json)" 1
bash "$R" log append '{"kind":"report","entry":"fourth","did":"x"}'; rm "$T/refuse"; : >"$SENT"; tell
check 'its goal reported meanwhile: dropped' "$(grep -c 'goal fourth' "$SENT")" 0

[ "$fail" -eq 0 ] && echo 'findings_tell_test: all ok'
exit $fail
