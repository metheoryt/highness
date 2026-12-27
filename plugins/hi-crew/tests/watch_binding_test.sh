#!/usr/bin/env bash
# A watch that stands still is not `ok` (highness#605): Orca skips every run of an automation bound
# to a checkout that was removed and added again, and a watch that left no look for an hour is the
# same to the person whatever the cause. setup-status calls both stale, watch-install binds the
# automation again, and the pulse's setup check carries the line. Against a stub Orca.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
PLUGIN=$(cd -P "$HERE/.." && pwd -P)
C="$PLUGIN/lib/crew.sh"
command -v jq >/dev/null || { skip 'no jq'; assert_summary; exit 0; }
unset ORCA_TERMINAL_HANDLE CLAUDE_CODE_ENTRYPOINT
export HIGHNESS_STATE="$SANDBOX/state" HIGHNESS_CONFIG="$SANDBOX/c.json" HI_WT_SH="$SANDBOX/none" \
  ORCA_CLI_COMMAND="$SHIM/fakeorca" AUTO="$SANDBOX/auto.json" RUNS="$SANDBOX/runs.json" \
  KNOWN="$SANDBOX/known" LOG="$SANDBOX/orca.log" HI_NOW=1800000000
echo '{}' >"$HIGHNESS_CONFIG"
cat >"$SHIM/fakeorca" <<'SH'
#!/bin/sh
args="$*"
case "$1 $2" in
  "automations list")
    [ ! -e "$AUTO.deaf" ] || { echo '{"ok":false,"error":{"message":"the runtime is restarting"}}'; exit 1; }
    if [ -f "$AUTO" ]; then jq -c '{ok:true,result:{automations:[.]}}' "$AUTO"
    else echo '{"ok":true,"result":{"automations":[]}}'; fi ;;
  "automations runs") if [ -f "$RUNS" ]; then cat "$RUNS"; else echo '{"ok":true,"result":{"runs":[]}}'; fi ;;
  "automations create"|"automations edit")
    printf '%s\n' "$args" >>"$LOG"
    pre='' path=''
    while [ $# -gt 0 ]; do
      case "$1" in --precheck) pre=$2 ;; --workspace) path=${2#path:} ;; esac
      shift
    done
    [ -f "$AUTO" ] || echo '{"id":"a1","name":"hi-crew watch","enabled":true,"rrule":"*/10 * * * *"}' >"$AUTO"
    jq -c --arg p "$pre" --arg w "$path" '.enabled = true | .precheck = {command: $p}
      | if $w != "" then .runContext.path = $w else . end' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"
    echo '{"ok":true}' ;;
  "worktree show")
    p=${4#path:}
    if grep -qxF -- "$p" "$KNOWN" 2>/dev/null; then echo '{"ok":true,"result":{"worktree":{}}}'
    else echo '{"ok":false,"error":{"code":"selector_not_found"}}'; exit 1; fi ;;
  "orchestration run-list") echo '{"ok":true,"result":{"runs":[]}}' ;;
  "skills installed") echo '{"ok":true,"result":{"skills":[{"name":"orchestration"}]}}' ;;
  *) echo '{"ok":true,"result":{}}' ;;
esac
SH
chmod +x "$SHIM/fakeorca"

# The checkout the watch was installed from, a linked worktree of it, and a second checkout.
R="$SANDBOX/repo" WT="$SANDBOX/wt" O="$SANDBOX/other"
for d in "$R" "$O"; do git init -q "$d"; git -C "$d" commit -q --allow-empty -m i; done
git -C "$R" worktree add -q "$WT" -b side
STAMP="$HIGHNESS_STATE/crew/rise-check"
mkdir -p "$HIGHNESS_STATE/crew"
looked() { printf '%s\n%s\n' "$1" "${2:-1800}" >"$STAMP"; }   # <epoch> [<stale-after>]
last_run() { printf '{"ok":true,"result":{"runs":[{"status":"%s"}]}}\n' "$1" >"$RUNS"; }
known() { printf '%s\n' "$@" >"$KNOWN"; }
in_dir() { local d=$1; shift; (cd "$d" && bash "$C" "$@" 2>&1); }
watch_row() { in_dir "$R" setup-status | awk -F'\t' '$1 == "watch" { print $2 "\t" $3 }'; }
state() { watch_row | cut -f1; }
bound() { jq -r '.runContext.path // ""' "$AUTO"; }
edits() { grep -c 'automations edit' "$LOG" 2>/dev/null; }

known "$R" "$O" "$WT"
out=$(in_dir "$WT" watch-install)
assert_eq 'create from a linked worktree: bound to the main checkout' "$R" "$(bound)"
assert_eq 'a watch just installed, no look yet: ok' ok "$(state)"

# --- the list cannot be read: whether there is a watch is not known, so none is made (highness#730)
: >"$LOG"; : >"$AUTO.deaf"; out=$(in_dir "$R" watch-install); rc=$?; rm "$AUTO.deaf"
assert_eq 'no list: exit 2, no second watch, no edit' '2 0' "$rc $(grep -c . "$LOG")"
assert_contains 'no list: says why' "$out" 'the runtime is restarting'

# --- a dead binding
looked 1799999900; last_run skipped_unavailable
out=$(watch_row)
assert_eq 'last run skipped_unavailable: stale' stale "$(printf '%s' "$out" | cut -f1)"
assert_contains 'and names the checkout it is bound to' "$out" "$R"
last_run skipped_precheck
assert_eq 'last run skipped_precheck (the watch at work): ok' ok "$(state)"

# --- no trace
looked 1799996000
out=$(watch_row)
assert_eq 'no look for over an hour: stale' stale "$(printf '%s' "$out" | cut -f1)"
assert_contains 'and says since when' "$out" 'since 2027-01-15T06:53:20Z'
assert_eq 'the same words an hour later: a told fault is not told again' "$out" "$(HI_NOW=1800003600 watch_row)"
looked 1799997000
assert_eq 'a look 50 minutes old: ok' ok "$(state)"
looked 1799990000 14400
assert_eq 'a slower watch, stale-after 4h: ok after 2h46' ok "$(state)"
rm -f "$STAMP"
jq -c '.createdAt = 1799990000000' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"
assert_eq 'never looked, installed hours ago: stale' stale "$(state)"

# An automation made after the last look: the old stamp is not about it.
looked 1799000000
jq -c '.createdAt = 1799999900000' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"
assert_eq 'installed just now, a stamp from before it: ok' ok "$(state)"
jq -c 'del(.createdAt)' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"

# Orca says when it ran it and when it runs it next, so no schedule is guessed: a slow one, a new
# one or one that pauses for the night is not silent between its runs.
orca_runs() { # <lastRunAt second | null> <nextRunAt second>
  jq -c --argjson l "$1" --argjson n "$2" '.lastRunAt = (if $l == null then null else $l * 1000 end) | .nextRunAt = $n * 1000' \
    "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"; }
last_run skipped_precheck
every() { jq -c --arg r "$1" '.rrule = $r' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"; }
# Every 10 minutes: an hour without a look is silence, whatever Orca says comes next.
looked 1799990000; orca_runs 1799990020 1800000600
assert_eq 'every 10 minutes, the next run moves on but none comes: stale' stale "$(state)"
every '0 */4 * * *'
looked 1799960000; orca_runs 1799960020 1800003600
assert_eq 'ran and looked 11h ago, next run in an hour: ok' ok "$(state)"
rm -f "$STAMP"; jq -c '.createdAt = 1799990000000' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"; orca_runs null 1800003600
assert_eq 'new, its first run not due yet: ok' ok "$(state)"
jq -c 'del(.createdAt)' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"
looked 1799990000; orca_runs 1799999400 1800000600
assert_eq 'Orca runs it, no look comes of it: stale' stale "$(state)"
looked 1799990000; orca_runs 1799990020 1799990600
assert_eq 'its next run hours late: stale' stale "$(state)"
jq -c 'del(.lastRunAt, .nextRunAt)' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"; every '*/10 * * * *'

# The same checkout removed and added again a second time is a new fault, so a told or declined
# one is not the same words.
printf '{"ok":true,"result":{"runs":[{"status":"skipped_unavailable","scheduledFor":1799990000000}]}}\n' >"$RUNS"
first=$(watch_row)
printf '{"ok":true,"result":{"runs":[{"status":"skipped_unavailable","scheduledFor":1799999000000}]}}\n' >"$RUNS"
assert_eq 'a second dead binding reads differently' differs "$([ "$first" = "$(watch_row)" ] && echo same || echo differs)"

# --- the repair: the checkout removed and added again, same path
looked 1799000000; last_run skipped_unavailable; : >"$LOG"
out=$(in_dir "$O" watch-install)
assert_contains 'the edit binds again, to the checkout it was on' "$(cat "$LOG")" "--workspace path:$R"
assert_eq 'not to where it was run from' "$R" "$(bound)"
assert_contains 'says the row clears at the next look' "$out" 'next look'
looked 1800000000; last_run skipped_precheck
assert_eq 'after the next look: ok' ok "$(state)"

# --- the bound checkout is gone for good: the one it is run from
known "$O" "$WT"
out=$(in_dir "$O" watch-install)
assert_eq 'bound path unknown to Orca: the current main checkout' "$O" "$(bound)"

# --- neither is known: the precheck is still written, and it fails plainly
known "$WT"; : >"$LOG"
out=$(in_dir "$R" watch-install); rc=$?
assert_status 'neither known: fails' 2 "$rc"
assert_contains 'and says what stays bound' "$out" "$O"
assert_eq 'the precheck is written all the same' 1 "$(edits)"
assert_not_contains 'without a binding' "$(cat "$LOG")" '--workspace'

# --- the schedule and a folder workspace are the person's: kept unless asked
known "$R" "$O"; : >"$LOG"
in_dir "$R" watch-install >/dev/null
assert_not_contains 'no cron given: the edit keeps the schedule' "$(cat "$LOG")" '--trigger'
: >"$LOG"; in_dir "$R" watch-install '0 */4 * * *' >/dev/null
assert_contains 'a cron given: set' "$(cat "$LOG")" '--trigger 0 */4 * * *'
jq -c '.workspaceId = "folder:f1"' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"; : >"$LOG"
in_dir "$O" watch-install >/dev/null; rc=$?
assert_status 'bound to a folder workspace: updated' 0 "$rc"
assert_not_contains 'and left where it is' "$(cat "$LOG")" '--workspace'
jq -c 'del(.workspaceId)' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"

# --- the pulse: its setup check carries the line (highness#515)
cat >"$SHIM/claude" <<SH
#!/bin/sh
case "\$1 \$2" in
  "plugin list") echo '[{"id":"hi-crew@highness","scope":"user","enabled":true,"installPath":"$PLUGIN"}]' ;;
esac
SH
chmod +x "$SHIM/claude"
export HI_CLAUDE="$SHIM/claude"
known "$R"; jq -c --arg p "$R" '.runContext.path = $p' "$AUTO" >"$AUTO.new" && mv "$AUTO.new" "$AUTO"
last_run skipped_precheck; looked 1799996000; orca_runs 1799996020 1800000600
out=$(cd "$R" && bash "$PLUGIN/lib/setup-check.sh" rows 2>&1)
assert_contains 'the pulse setup check: a watch silent for an hour breaks' "$out" "breaks	machine	watch	stale	no look since"

assert_summary
