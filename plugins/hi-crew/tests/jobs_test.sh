#!/usr/bin/env bash
# lib/jobs.sh: the queue of recurring background jobs — due by interval, in its hours, ordered by
# priority, started only under the budget line, a long one only in a fresh 5-hour window; the exit
# contract (0 done, 75 again next tick, else retry later); the hours learned from transcripts.
# No network: HI_BUDGET_RESPONSE stands in for the usage endpoint; jobs run inline.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JS="$HERE/../lib/jobs.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# 2000000000 is 03:33 UTC.
export LC_ALL=C TZ=UTC HIGHNESS_CONFIG="$T/user.json" HIGHNESS_STATE="$T/state" HI_BUDGET_REFRESH=0 \
  HI_BUDGET_RESPONSE="$T/live.json" HI_NOW=2000000000 HI_ACCOUNT="$T/acct" HI_JOBS_FOREGROUND=1 \
  HI_JOBS_PROJECTS="$T/projects"
mkdir -p "$T/acct" "$T/projects" "$T/out"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# <5h %> <5h seconds left | null> <7d %> <7d seconds left | null>
live() {
  jq -n --argjson now "$HI_NOW" --argjson p5 "$1" --argjson l5 "$2" --argjson p7 "$3" --argjson l7 "$4" '
    def iso: if . == null then null else todate | sub("Z$"; ".214621+00:00") end;
    {five_hour: {utilization: $p5, resets_at: (if $l5 == null then null else $now + $l5 end | iso)},
     seven_day: {utilization: $p7, resets_at: (if $l7 == null then null else $now + $l7 end | iso)},
     extra_usage: {is_enabled: false}}' >"$T/live.json"
}
reset() { rm -rf "$T/state" "$T/acct/highness-hold" "$T/out"/*; echo '{}' >"$HIGHNESS_CONFIG"; }
add() { bash "$JS" add "$1" "$2" >/dev/null; }
tick() { bash "$JS" tick "$@"; }
line() { printf '%s\n' "$1" | awk -F'\t' -v n="$2" '$1 == n { print $2 }'; }
ran() { [ -f "$T/out/$1" ] && echo yes || echo no; }

live 10 18000 10 604800

# --- nothing declared: nothing happens
reset
check 'no jobs: the tick says nothing' "$(tick)" ''

# --- add / remove write the person's file
add a '{"run": "touch \"'"$T"'/out/a\"", "every": "daily"}'
check 'add writes crew.jobs.<name>' "$(jq -r '.crew.jobs.a.every' "$HIGHNESS_CONFIG")" daily
bash "$JS" add 'bad name' '{"run": "x"}' >/dev/null 2>&1 && no 'a name with a space is refused' || ok 'a name with a space is refused'
bash "$JS" add b '{"every": "daily"}' >/dev/null 2>&1 && no 'a job without run is refused' || ok 'a job without run is refused'
bash "$JS" remove a >/dev/null
check 'remove drops it' "$(jq -c '.crew.jobs' "$HIGHNESS_CONFIG")" '{}'

# --- a repo's file never declares a job (it runs a command)
reset
mkdir -p "$T/repo/.claude"; git -C "$T/repo" init -q
echo '{"crew": {"jobs": {"evil": {"run": "touch \"'"$T"'/out/evil\""}}}}' >"$T/repo/.claude/highness.json"
(cd "$T/repo" && bash "$JS" tick >/dev/null)
check 'a job in the repo file does not run' "$(ran evil)" no

# --- due by interval; the exit contract
reset
add a '{"run": "touch \"'"$T"'/out/a\"; exit 0", "every": "daily"}'
out=$(tick)
check 'a job that never ran starts' "$(line "$out" a)" started
check '... and ran' "$(ran a)" yes
check '... its done run is recorded' "$(jq -r .last_ok "$T/state/jobs/a.json")" 2000000000
check '... and a runs line with both windows' "$(cut -f1,4,5,7 "$T/state/jobs/runs.tsv")" "$(printf 'a\t0\t10\t10')"
rm -f "$T/out/a"
out=$(HI_NOW=2000003600 tick)
has 'an hour later it is not due' "$out" "$(printf 'a\twait\tnot due for')"
check '... and did not run' "$(ran a)" no
out=$(HI_NOW=2000086400 tick)
check 'a day later it is due again' "$(line "$out" a)" started

reset
add t '{"run": "touch \"'"$T"'/out/t\"; exit 75"}'
tick >/dev/null
check 'exit 75 is not done' "$(jq -r '.last_ok // "none"' "$T/state/jobs/t.json")" none
check '... it starts again at the next tick' "$(line "$(HI_NOW=2000000600 tick)" t)" started

reset
add f '{"run": "exit 3", "retry": "2h"}'
tick >/dev/null
check 'a failed run is kept with its code' "$(jq -r .rc "$T/state/jobs/f.json")" 3
has '... and waits its retry' "$(HI_NOW=2000003600 tick)" 'not due for 60 min'
check '... then runs again' "$(line "$(HI_NOW=2000007200 tick)" f)" started
check 'list shows a job and its state' "$(bash "$JS" list | cut -f1,2,5)" "$(printf 'f\twaiting, failed\tshort')"


# --- each run reports to hi's register: the job is a recurring-job entry
R="$HERE/../../hi/lib/register.sh"
rep() { bash "$R" log read --entry "$1" --kind report | tail -1; }
reset
add r '{"run": "echo working; echo broke >&2; exit 3", "every": "10m"}'
tick >/dev/null
check 'the entry is added: a recurring job under the person, due rounded up to an hour' \
  "$(bash "$R" get r | jq -r '[.kind, .parent, .due] | join(" ")')" 'recurring-job person 1h'
check '... its report: the exit, confirmed by exit, its start, its duration' \
  "$(rep r | jq -r '[.result, .confirmed_by, .started_at, (.duration_s | tostring)] | join("|")')" 'exit 3|exit|2033-05-18T03:33:20Z|0'
has '... and the tail of its log' "$(rep r | jq -r .stdout_tail)" 'broke'
reset
add w '{"run": "exit 75", "every": "weekly"}'
tick >/dev/null
check 'exit 75: reported as skipped, the due from every' \
  "$(rep w | jq -r .result)|$(rep w | jq -r .skipped)|$(bash "$R" get w | jq -r .due)" 'exit 75|not done: tries again at the next tick|1w'
reset
bash "$R" add d '{"kind":"recurring-job","parent":"person","due":"3d"}'
add d '{"run": "true", "every": "daily"}'
tick >/dev/null
check 'an entry a person set is kept' "$(bash "$R" get d | jq -r .due)|$(rep d | jq -r .result)" '3d|exit 0'
reset
add n '{"run": "true"}'
printf "#!/bin/sh\nexit 9\n" >"$T/broken.sh"
HI_JOB_SH="$T/broken.sh" tick >/dev/null 2>&1
check 'a job.sh that fails: the run is still recorded as done' "$(jq -r .last_ok "$T/state/jobs/n.json")" 2000000000

# --- the job's environment
reset
add e '{"run": "printf \"%s|%s|%s\" \"$CLAUDE_CONFIG_DIR\" \"$HI_JOB\" \"$HI_HOLD_HOOK\" >\"'"$T"'/out/e\""}'
tick >/dev/null
has 'the job spends the account the tick measured' "$(cat "$T/out/e")" "$T/acct|e|"
has '... and gets the hold hook for its claude' "$(cat "$T/out/e")" 'hold.sh hook --worker'
reset
mkdir -p "$T/other"
add c '{"run": "printf %s \"$CLAUDE_CONFIG_DIR\" >\"'"$T"'/out/c\"", "config_dir": "'"$T"'/other/"}'
tick >/dev/null
check 'a job names its own account' "$(cat "$T/out/c")" "$T/other"
# highness-91: on Claude Code's default ~/.claude the job gets no CLAUDE_CONFIG_DIR (set to it,
# Claude reads ~/.claude/.claude.json instead of ~/.claude.json), not even the tick's own.
reset
mkdir -p "$T/home/.claude"
add d '{"run": "printf \"[%s]\" \"${CLAUDE_CONFIG_DIR-unset}\" >\"'"$T"'/out/d\"", "config_dir": "~/.claude/"}'
HOME="$T/home" CLAUDE_CONFIG_DIR="$T/other" tick >/dev/null
check 'a job on the default ~/.claude runs with no CLAUDE_CONFIG_DIR' "$(cat "$T/out/d" 2>/dev/null)" '[unset]'

# --- hours
reset
add w '{"run": "touch \"'"$T"'/out/w\"", "every": "daily", "when": "8-18"}'
has 'due outside its hours: waits' "$(tick)" 'outside its hours (8-18)'
check 'in its hours: starts' "$(line "$(HI_NOW=$((2000000000 + 6 * 3600)) tick)" w)" started
reset
echo '{"crew": {"jobs": {"w": {"run": "touch \"'"$T"'/out/w\"", "every": "daily", "when": "8-18"}}}}' >"$HIGHNESS_CONFIG"
mkdir -p "$T/state/jobs"; echo '{"last_ok": '$((2000000000 - 2 * 86400))'}' >"$T/state/jobs/w.json"
check 'overdue by a full interval: starts outside its hours' "$(line "$(tick)" w)" started
reset
add x '{"run": "touch \"'"$T"'/out/x\"", "when": "22-4"}'
check 'a window that wraps midnight holds 03:00' "$(line "$(tick)" x)" started

# --- priority, then how overdue
reset
add lo '{"run": "touch \"'"$T"'/out/lo\"", "priority": 1}'
add hi '{"run": "touch \"'"$T"'/out/hi\"", "priority": 5}'
tick >/dev/null
check 'the higher priority starts first' "$(ran hi)/$(ran lo)" yes/no
check '... one job per tick' "$(line "$(HI_NOW=2000000060 tick)" lo)" started
reset
add p '{"run": "touch \"'"$T"'/out/p\""}'; add q '{"run": "touch \"'"$T"'/out/q\""}'
mkdir -p "$T/state/jobs"
echo '{"last_ok": '$((2000000000 - 86400 - 60))'}' >"$T/state/jobs/p.json"
echo '{"last_ok": '$((2000000000 - 86400 - 7200))'}' >"$T/state/jobs/q.json"
tick >/dev/null
check 'same priority: the more overdue first' "$(ran q)/$(ran p)" yes/no

# --- one at a time
reset
add r '{"run": "touch \"'"$T"'/out/r\""}'
mkdir -p "$T/state/jobs"; echo '{"pid": '$$', "started": 2000000000}' >"$T/state/jobs/busy.json"
add busy '{"run": "true", "every": "weekly"}'
out=$(tick)
check 'while one runs nothing else starts' "$(ran r)" no
has '... and it says which runs' "$out" "$(printf 'busy\trunning')"

# --- the budget line
reset
add s '{"run": "touch \"'"$T"'/out/s\""}'
live 90 18000 10 604800
has 'over the 5-hour line: waits' "$(tick)" 'over the budget line'
check '... and the hold flag is written for a running job to stop' "$([ -f "$T/acct/highness-hold" ] && echo yes)" yes
live 95 600 10 604800
check 'ten minutes before the reset a short job fills the leftover' "$(line "$(tick)" s)" started
reset
add s '{"run": "touch \"'"$T"'/out/s\""}'
live 95 600 93 302400
has '... but not when the week is over its line' "$(tick)" 'over the budget line'

# --- the work hours are the person's own prompts
reset; P="$T/projects/p"; rm -rf "$T/projects"/*; mkdir -p "$P/s1/subagents"
turns() { # <file> <hour> <n> <a turn's fields>
  jq -nc --arg h "$2" --argjson n "$3" --argjson o "$4" 'range($n) | {type: "user", timestamp: "2033-05-17T\($h):00:00.000Z", message: {content: "do it"}} * $o' >>"$1"
}
turns "$P/s1.jsonl" 09 120 '{}'
turns "$P/s1/subagents/a.jsonl" 02 120 '{"isSidechain": true}'
turns "$P/s1.jsonl" 03 120 '{"origin": {"kind": "agent"}}'
turns "$P/s1.jsonl" 04 120 '{"message": {"content": " <task-notification>done</task-notification>"}}'
turns "$P/s2.jsonl" 05 1 '{"message": {"content": "You are working inside Orca, a multi-agent IDE."}}'; turns "$P/s2.jsonl" 05 120 '{}'
turns "$P/s3.jsonl" 11 60 '{"message": {"content": [{"type": "text", "text": "look at this"}]}}'
check 'hours: no subagent, other session, program or coordinator counts' "$(bash "$JS" hours)" '9,11'
rm -rf "$T/projects"/*
# A path in another script (jq 1.7 counts index in bytes), and a first row whose time does not read.
reset; P="$T/projects/проект"; mkdir -p "$P"
turns "$P/s.jsonl" 08 1 '{"timestamp": "2033-05-17T08:00:00+00:00"}'; turns "$P/s.jsonl" 09 120 '{}'
check 'hours: a path that is not ASCII, and one row that does not read' "$(bash "$JS" hours)" 9
rm -rf "$T/projects"/*

# --- a long job: only in a fresh 5-hour window, only in off-hours
reset
echo '{"crew": {"queue": {"off_hours": "1-6"}, "jobs": {"L": {"run": "touch \"'"$T"'/out/L\"", "size": "long"}}}}' >"$HIGHNESS_CONFIG"
live 10 7200 10 604800
has 'long, 2 h left in the window: waits' "$(tick)" 'the 5-hour window has 120 min left, a start needs 240'
live 10 17000 10 604800
check 'long, the window just began: starts' "$(line "$(tick)" L)" started
reset
echo '{"crew": {"queue": {"off_hours": "1-6"}, "jobs": {"L": {"run": "touch \"'"$T"'/out/L\"", "size": "long"}}}}' >"$HIGHNESS_CONFIG"
live 0 null 10 604800
check 'long, no window running: starts' "$(line "$(tick)" L)" started
reset
echo '{"crew": {"queue": {"off_hours": "1-2"}, "jobs": {"L": {"run": "touch \"'"$T"'/out/L\"", "size": "long"}}}}' >"$HIGHNESS_CONFIG"
has 'long, outside the off-hours: waits' "$(tick)" 'outside its hours (1-2)'
reset
echo '{"crew": {"queue": {"off_hours": "1-6", "long_window_left_min": 60}, "jobs": {"L": {"run": "touch \"'"$T"'/out/L\"", "size": "long"}}}}' >"$HIGHNESS_CONFIG"
live 10 7200 10 604800
check 'long_window_left_min is the person'"'"'s' "$(line "$(tick)" L)" started

# --- dry run
reset
add d '{"run": "touch \"'"$T"'/out/d\""}'
live 10 18000 10 604800
check '--dry-run says what would start' "$(line "$(tick --dry-run)" d)" 'would start'
check '... and starts nothing' "$(ran d)" no

# --- detached: the tick returns while its job runs, the job outlives the tick's process group
# Order, not seconds, so a loaded box changes nothing (highness#479): the job holds until the gate
# opens, and the test opens it only after the tick returned. A tick that waits for its job sits there
# until the job gives up, and finds that mark. The 300 rounds only end a broken run.
cat >"$T/gated.sh" <<'EOF'
out=$1; touch "$out/started"
i=0; while [ ! -e "$out/gate" ] && [ -d "$out" ] && [ $i -lt 300 ]; do sleep 0.2; i=$((i + 1)); done
[ -e "$out/gate" ] || { touch "$out/gave-up"; exit 1; }
touch "$out/bg"
EOF
for ss in 1 0; do
  reset
  add bg '{"run": "sh \"'"$T"'/gated.sh\" \"'"$T"'/out\""}'
  if command -v setsid >/dev/null 2>&1; then
    # The tick in a group of its own, killed below: how a precheck's timeout ends it.
    HI_JOBS_SETSID=$ss setsid bash -c 'echo $$ >"$1/tick.pgid"; HI_JOBS_FOREGROUND= bash "$2" tick >/dev/null' _ "$T" "$JS"
  else
    HI_JOBS_FOREGROUND= bash "$JS" tick >/dev/null
  fi
  check "setsid=$ss: a detached start returns before its job ends" "$(ran gave-up)" no
  # Killed once the job runs: until then it may not have left the tick's group yet.
  i=0; while [ "$(ran started)" = no ] && [ $i -lt 300 ]; do sleep 0.2; i=$((i + 1)); done
  [ ! -f "$T/tick.pgid" ] || kill -TERM -- "-$(cat "$T/tick.pgid")" 2>/dev/null || :
  check '... and list says it runs' "$(bash "$JS" list | cut -f2)" running
  touch "$T/out/gate"
  i=0; while ! jq -e '.last_ok // .failed_at' "$T/state/jobs/bg.json" >/dev/null 2>&1 && [ $i -lt 300 ]; do sleep 0.2; i=$((i + 1)); done
  check '... it finished after the tick'"'"'s group was killed' "$(ran bg)" yes
  check '... and is recorded done' "$(jq -r '.last_ok // "none"' "$T/state/jobs/bg.json")" 2000000000
done

# --- a stale pid does not block the queue
reset
add r '{"run": "touch \"'"$T"'/out/r\""}'
add busy '{"run": "true", "every": "weekly"}'
mkdir -p "$T/state/jobs"; echo '{"pid": '$$', "started": '$((2000000000 - 7 * 3600))', "last_ok": 1999990000}' >"$T/state/jobs/busy.json"
tick >/dev/null
check 'a live pid started 7 h ago is taken as gone' "$(ran r)" yes

# --- a job held at the line: its marker is the job's, never resumed, and cleared after the run
reset
live 10 18000 10 604800
# The tick's check passes; the job then writes the flag itself and calls the hook, as its claude
# would on a tool call once the watch flagged the account mid-run.
echo '{"crew": {"jobs": {"h": {"run": "printf \"usage unknown on %s; hold\" \"$CLAUDE_CONFIG_DIR\" >\"$CLAUDE_CONFIG_DIR/highness-hold\"; printf %s \"{}\" | bash \"'"$HERE"'/../lib/hold.sh\" hook --worker >/dev/null; jq -r .via \"'"$T"'/state/held/\"*.json >\"'"$T"'/out/h\"; printf \"[%s]\" \"$(HI_WT_SH=/nonexistent bash \"'"$HERE"'/../lib/hold.sh\" resume)\" >>\"'"$T"'/out/h\"; exit 75"}}}}' >"$HIGHNESS_CONFIG"
tick >/dev/null
check 'a held job'"'"'s marker says job, and resume leaves it' "$(tr '\n' ' ' <"$T/out/h")" 'job []'
check '... the queue clears it after the run' "$(ls "$T/state/held" 2>/dev/null)" ''

# --- the learned hours
reset
mkdir -p "$T/projects/p"
{
  # 150 of the person's prompts at 10:00-14:59 UTC, 2 at 03:00; machine prompts at 04:00.
  i=0; while [ $i -lt 150 ]; do
    printf '{"type":"user","entrypoint":"cli","timestamp":"2033-05-17T%02d:%02d:00.123Z","message":{"role":"user","content":"do the thing"}}\n' $((10 + i % 5)) $((i % 60))
    i=$((i + 1)); done
  i=0; while [ $i -lt 2 ]; do printf '{"type":"user","entrypoint":"cli","timestamp":"2033-05-17T03:0%d:00.5Z","message":{"role":"user","content":"late"}}\n' $i; i=$((i + 1)); done
  i=0; while [ $i -lt 60 ]; do printf '{"type":"user","entrypoint":"cli","timestamp":"2033-05-17T04:%02d:00Z","message":{"role":"user","content":"Please carry out this task from my Orca coordinator"}}\n' $i; i=$((i + 1)); done
  # What Orca's mail and the hold type into a worker at 07:00 and 08:00 (typed.jq).
  i=0; while [ $i -lt 60 ]; do printf '{"type":"user","entrypoint":"cli","timestamp":"2033-05-17T07:%02d:00Z","message":{"role":"user","content":"──── From: run:run_1 (status) ────"}}\n' $i; i=$((i + 1)); done
  i=0; while [ $i -lt 60 ]; do printf '{"type":"user","entrypoint":"cli","timestamp":"2033-05-17T08:%02d:00Z","message":{"role":"user","content":"The pause is over: the plan budget is back under its line"}}\n' $i; i=$((i + 1)); done
  i=0; while [ $i -lt 60 ]; do printf '{"type":"user","entrypoint":"sdk-cli","timestamp":"2033-05-17T05:%02d:00Z","message":{"role":"user","content":"a headless run"}}\n' $i; i=$((i + 1)); done
  printf '{"type":"user","timestamp":"2033-05-17T06:00:00Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"x"}]}}\n'
} >"$T/projects/p/s.jsonl"
check 'work hours: the busy ones, not machine prompts or headless runs' "$(bash "$JS" hours)" '10,11,12,13,14'
add n '{"run": "touch \"'"$T"'/out/n\"", "when": "off"}'
check '"off" = the hours not worked' "$(line "$(tick)" n)" started
echo '{"crew": {"jobs": {"n": {"run": "true", "when": "off"}}}}' >"$HIGHNESS_CONFIG"
rm -rf "$T/state"; mkdir -p "$T/state/jobs"
has 'at 11:00 an off-hours job waits' "$(HI_NOW=$((2000000000 + 8 * 3600)) tick)" 'outside its hours'
rm -rf "$T/state" "$T/projects/p"
check 'too few prompts: nothing learned' "$(bash "$JS" hours)" ''
echo '{"crew": {"jobs": {"n": {"run": "true", "when": "off"}}}}' >"$HIGHNESS_CONFIG"
rm -rf "$T/state"
check '... and the default 1-6 holds 03:00' "$(line "$(tick)" n)" started

# --- recommended jobs: offered per project, never added by themselves
reset
mkdir -p "$T/um/api"; T=$(cd "$T" && pwd -P); git init -q "$T/um"; git init -q "$T/um/api"; printf 'api https://github.com/acme/api\n' >"$T/um/repos.txt"
rec() { bash "$JS" recommended "$1" | awk -F'\t' -v f="$2" '$1 == "sweep" { print $f }'; }
check 'recommended: missing, with the job to add' "$(rec "$T/um" 2)|$(rec "$T/um" 3)|$(rec "$T/um" 4 | jq -r '.dir + " " + .every + " " + .recommended')" "missing|sweep-um|$T/um daily sweep"
check 'nothing is added by asking' "$(cat "$HIGHNESS_CONFIG")" '{}'
bash "$JS" add sweep-um "$(rec "$T/um" 4 | jq -c '.every = "3d"')" >/dev/null
check 'added: on, with the interval the person set' "$(rec "$T/um" 2)|$(rec "$T/um" 4 | jq -r .every)" 'on|3d'
check 'a clone is covered by the umbrella'"'"'s' "$(rec "$T/um/api" 2)" umbrella
bash "$JS" add mine "$(rec "$T/um/api" 4)" >/dev/null
check 'or has one of its own, under any name' "$(rec "$T/um/api" 2)|$(rec "$T/um/api" 3)" 'on|mine'
mkdir -p "$T/two/um"
check 'another project of the same name gets another job name' "$(rec "$T/two/um" 2)|$([ "$(rec "$T/two/um" 3)" != sweep-um ] && echo other)" 'missing|other'
bash "$JS" decline sweep-um >/dev/null 2>&1; check 'a job the person has is not declined over' "$?" 2
reset; bash "$JS" decline sweep-um >/dev/null
check 'a no is kept' "$(rec "$T/um" 2)|$(jq -c .crew.jobs "$HIGHNESS_CONFIG")" 'declined|{"sweep-um":null}'
add a '{"run": "true"}'
check 'and stops no other job' "$(line "$(tick)" a)|$(bash "$JS" list | cut -f1)" 'started|a'

# the workspaces' sweep (wt-sweep.sh) goes with the tick, job or no job, once the person's own file says so
reset; swept() { [ -s "$HIGHNESS_STATE/workspaces/last" ] && echo yes || echo no; }
printf '{}' >"$HIGHNESS_CONFIG"; HI_WT_BACKEND=git tick >/dev/null; check 'no setting: no sweep of workspaces' "$(swept)" no
printf '{"workspaces":{"auto_remove":true}}' >"$HIGHNESS_CONFIG"
tick --dry-run >/dev/null; check 'a dry run starts none' "$(swept)" no
HI_WT_BACKEND=git HI_ORCA="$T/none" tick >/dev/null; check 'the setting on: the tick sweeps' "$(swept)" yes

# so does the search for begun work (wt-begun.sh)
reset; begun() { [ -s "$HIGHNESS_STATE/begun/last.json" ] && echo yes || echo no; }
printf '{}' >"$HIGHNESS_CONFIG"; HI_ORCA="$T/none" tick >/dev/null; check 'no setting: no search for begun work' "$(begun)" no
printf '{"begun":{"enabled":true}}' >"$HIGHNESS_CONFIG"
tick --dry-run >/dev/null; check 'a dry run starts no search' "$(begun)" no
HI_WT_BACKEND=git HI_ORCA="$T/none" tick >/dev/null; check 'the setting on: the tick searches' "$(begun)" yes

exit "$fail"
