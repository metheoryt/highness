# start.sh — sourced by crew.sh: one worker per ticket, whatever dies and whoever races (highness#541).
#
# Every start (start, autostart through it, adopt, dispatch, resume) goes the same way: reserve the
# key, ask Orca, record the worker, take the ticket. The reservation is the ticket's own entry in the
# register, written before Orca is asked, so the entry says all along that the key is held:
#   starting      {id, pid, at, asked, prev, take, fresh}: a start that is not finished. `id` is the
#                 process that holds it, `asked` the time just before Orca was asked (absent: no worker
#                 can exist), `prev` the dispatch it replaces (resume), `take` the lock still to be
#                 written (plain | exclusive), `org` whose account it was asked on (replace.sh), `fresh` that the entry was made for this start, `made`
#                 that a start made the ticket's workspace, not a person
#   start_failed  the time a start failed for certain: it can be run again without asking Orca
# It goes only once the ticket is taken, so what a dead process left is always seen: start_settle
# finishes it or says it is free. The next start of the key runs it, and so does the watch.
#
# A start that made a workspace and no worker (highness#565) leaves the workspace to the next one: its
# path is in $DIR/starting/<KEY>.left once the entry is gone, as the watch may drop that first. One a
# person named is theirs, and never left.

# start_lock <KEY>: a short lock around one read and write of `starting`. Orca is never asked under it.
start_lock() {
  local l="$DIR/starting/$1.lock" n=0
  mkdir -p "$DIR/starting" || return 1
  until mkdir "$l" 2>/dev/null; do
    [ -z "$(find "$l" -maxdepth 0 -mmin +1 2>/dev/null)" ] || { rmdir "$l" 2>/dev/null; continue; }
    n=$((n + 1)); [ "$n" -le 100 ] || { warn "$1: $l is held by another start"; return 1; }
    sleep 0.1
  done
}
start_unlock() { rmdir "$DIR/starting/$1.lock" 2>/dev/null; }

# start_raw <KEY>: the entry as the register has it, no Orca laid over it. Exit 1 none, 2 unreadable
# or another entry's id.
start_raw() {
  local t rc
  t=$(reg get "$1" 2>/dev/null); rc=$?
  [ "$rc" -ne 1 ] || return 1
  [ "$rc" -eq 0 ] && printf '%s' "$t" | jq -e 'has("key")' >/dev/null 2>&1 || return 2
  printf '%s\n' "$t"
}

# start_put <KEY> <id> <json>: merge into the entry, only while <id> still holds the start.
start_put() {
  local t rc=1
  start_lock "$1" || return 1
  if t=$(start_raw "$1") && [ "$(printf '%s' "$t" | jq -r '.starting.id // ""')" = "$2" ]; then
    printf '%s' "$3" | reg add "$1" - && rc=0
  fi
  start_unlock "$1"
  return $rc
}

# start_claim <KEY> <id it had> <dispatch it had> <json>: this process holds the start now, <json> its
# fields (with `starting`, or none: what is there is kept under the new id). Exit 1 when the entry
# moved on since it was read: someone else holds it.
start_claim() {
  local t rc add
  START_ID="$$.$(date +%s).$RANDOM"
  start_lock "$1" || return 1
  t=$(start_raw "$1"); rc=$?
  [ "$rc" -ne 1 ] || t='{}'
  if [ "$rc" -ne 2 ] && [ "$(printf '%s' "$t" | jq -r '"\(.starting.id // "") \(.dispatch // "")"')" = "$2 $3" ]; then
    add=$(printf '%s' "$4" | jq -c --slurpfile t <(printf '%s' "$t") --arg id "$START_ID" --argjson pid "$$" \
      --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson fresh "$([ "$rc" -eq 1 ] && echo true || echo false)" '
      $t[0] as $t | . + {start_failed: null}
      | .starting = ((if has("starting") then .starting + {fresh: ($fresh or ($t.starting.fresh // false))} else $t.starting // {} end)
          + {id: $id, pid: $pid, at: $now})')
    # facts_write, not facts_put: linked work joins the ticket when its worker is recorded, so a
    # reservation that is dropped takes no goal with it.
    (facts_write "$1" "$add"); rc=$?
  else rc=1; fi
  start_unlock "$1"
  return $rc
}

# start_alive <facts>: the process that holds the start still runs. A pid used again by another program
# is not it; past an hour (Orca hung) it is only while its command names the ticket.
start_alive() {
  local pid at args
  pid=$(printf '%s' "$1" | jq -r '.starting.pid // empty')
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null || return 1
  args=$(ps -ww -p "$pid" -o args= 2>/dev/null)
  case "$args " in *crew.sh*" $(printf '%s' "$1" | jq -r '.key // "-"') "*) return 0 ;; *crew.sh*) ;; *) return 1 ;; esac
  at=$(printf '%s' "$1" | jq -r '.starting.at // empty | fromdateiso8601? // empty')
  [ -n "$at" ] && [ $(($(date +%s) - at)) -lt 3600 ]
}

# Orca's answer to the ask for a branch's workspace takes its time, and may reach no one (highness#574).
# So the workspace carries a mark, start_mark as its comment in Orca, and $DIR/starting/<KEY>.making {id, at,
# repo} says that it was asked for, until its path is in the entry or Orca said no.
start_mark() { printf 'hi-crew:start %s' "$1"; }   # <"KEY start-id">

# start_making <KEY> <id> <repo>: Orca is asked for it now.
start_making() {
  jq -nc --arg i "$2" --arg r "$3" --argjson at "$(date +%s)" '{id: $i, at: $at, repo: $r}' >"$DIR/starting/$1.making"
}

# start_made <KEY> <id> <workspace>: Orca answered: the workspace is in the entry, and looked for no more.
start_made() {
  start_put "$1" "$2" "$(start_raw "$1" | jq -c --arg w "$3" --arg b "$(git -C "$3" branch --show-current 2>/dev/null)" \
    '{workspace: $w, branch: $b, starting: (.starting + {made: true})}')" && rm -f "$DIR/starting/$1.making"
}

# start_left <KEY>: the workspace Orca made for a start that did not live to hear it, in LEFT. Exit 0: it
# was found, there is none, or none was asked for. 2: it cannot be told, with WHY; WAIT when a later look may.
start_left() {
  local t at id out ws
  [ -f "$DIR/starting/$1.making" ] || return 0
  t=$(cat "$DIR/starting/$1.making")
  at=$(printf '%s' "$t" | jq -r '.at | numbers' 2>/dev/null); id=$(printf '%s' "$t" | jq -r '.id // empty' 2>/dev/null)
  [ -n "$at" ] && [ -n "$id" ] || { WHY="$DIR/starting/$1.making does not say which workspace Orca was asked for"; return 2; }
  # Not worth a person's look before it has taken an hour.
  [ $(($(date +%s) - at)) -ge 3600 ] || WAIT=1
  # Orca goes on with it after the one who asked has died: it may not be listed, or whole, yet.
  if [ $(($(date +%s) - at)) -lt "${HI_START_SETTLE:-120}" ] || ws_runner_running "$(start_mark "$1 $id")"; then
    WHY="Orca was asked for its workspace and may still be making it"; return 2
  fi
  out=$("$(orca_cmd)" worktree list --repo "$(printf '%s' "$t" | jq -r .repo)" --limit 10000 --json 2>/dev/null </dev/null)
  ws=$(printf '%s' "$out" | jq -rn --arg m "$(start_mark "$1 $id")" '[inputs][0]
    | if .ok == true and .result.truncated != true and (.result.worktrees | type) == "array" then .result.worktrees else error("no list") end
    | first(.[] | select(.comment == $m and (.isArchived | not)) | .path) // empty' 2>/dev/null) \
    || { WHY="Orca did not say whether it made its workspace"; return 2; }
  WAIT=''
  [ -z "$ws" ] || LEFT=$ws
}

# start_never <dispatch>: exit 0 when Orca says for certain that no worker ever ran on this Dispatch; 1
# when one did, or may still; 2 when it cannot be told. What worker-show said is in START_W. `failed`
# with no terminal is not enough (Orca 1.4.318): a worker that ran and whose terminal was released looks
# the same, so worker-read, which names the case, decides.
start_never() {
  local out
  START_W=$(worker_show "$1") || { START_W=''; return 2; }
  printf '%s' "$START_W" | jq -e '.result | .state == "failed" and (.terminal // "") == ""
    and (.stage // "" | IN("released", "process_exited", "settled") | not)' >/dev/null 2>&1 || return 1
  out=$("$(orca_cmd)" orchestration worker-read --dispatch "$1" --json 2>/dev/null </dev/null)
  printf '%s' "$out" | jq -e '.ok == false and .error.code == "worker_never_started"' >/dev/null 2>&1 || return 2
}

# start_dispatches <run>: every Dispatch of the Run, "<task> <dispatch>" lines, newest first. Exit 1 when
# a page could not be read.
start_dispatches() {
  local out at='' n=0
  while :; do
    out=$("$(orca_cmd)" orchestration worker-list --run "$1" --limit 100 ${at:+--cursor "$at"} --json 2>/dev/null </dev/null)
    printf '%s' "$out" | jq -e '.ok == true and (.result.workers | type) == "array"' >/dev/null 2>&1 || return 1
    printf '%s' "$out" | jq -r '.result.workers[] | "\(.taskId) \(.dispatchId)"'
    at=$(printf '%s' "$out" | jq -r '.result.nextCursor // empty')
    [ -n "$at" ] || return 0
    n=$((n + 1)); [ "$n" -lt 50 ] || return 1
  done
}

# start_find <facts>: the worker Orca has for a start that recorded none, as a receipt in OC_OUT
# (state outcome_unknown: no one saw it take its brief). Looked for in the Run the start named, among
# the Tasks made since it: one whose title starts with the key, or whose worker is in the ticket's
# workspace (a new one is not known before the start ends, so the title is what most have). A Task
# Orca is done with names no Dispatch: worker-list does, by the Task. A Task whose every Dispatch never
# ran is as none; the workspace Orca made for it is in LEFT. Exit 1: there is none. 2: it cannot be
# told, with WHY; WAIT when a later look may.
start_find() {
  local run key ws since out rows d w p row t list='' prev START_W
  WHY='' WAIT='' LEFT=''
  run=$(printf '%s' "$1" | jq -r '.run // empty'); key=$(printf '%s' "$1" | jq -r .key)
  ws=$(printf '%s' "$1" | jq -r "$WS_PATH")
  prev=$(printf '%s' "$1" | jq -r '.starting.prev // empty')
  since=$(printf '%s' "$1" | jq -r '(.starting.asked // .created_at // "") | fromdateiso8601? // empty')
  [ -n "$run" ] && [ -n "$since" ] || { WHY="its facts do not name the Run and the time of the start"; return 2; }
  out=$("$(orca_cmd)" orchestration task-list --run "$run" --full --json 2>/dev/null </dev/null)
  # created_at is UTC with a space ("2026-12-22 18:02:17"). Five seconds of slack; one that does not
  # read makes the list no answer.
  rows=$(printf '%s' "$out" | jq -c --arg k "$key: " --argjson s "$since" '
    select(.ok == true) | [.result.tasks[]
      | {at: (.created_at | sub(" "; "T") | sub("\\.[0-9]+"; "") | sub("Z$"; "") + "Z" | fromdateiso8601),
         d: (.dispatch_id // ""), task: .id, title: (.task_title // .title // ""), mine: (.task_title // .title // "" | startswith($k))}
      | select(.at >= $s - 5)] | sort_by(.at)' 2>/dev/null) || rows=''
  [ -n "$rows" ] || { WHY="Orca did not say what runs under $run"; return 2; }
  row=''
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    d=$(printf '%s' "$t" | jq -r .d); p=$(printf '%s' "$t" | jq -r .task)
    if [ -z "$d" ]; then
      [ -n "$list" ] || list=$(start_dispatches "$run") || { WHY="Orca did not say which workers run under $run"; return 2; }
      d=$(printf '%s\n' "$list" | awk -v t="$p" '$1 == t { print $2 }')
      [ -n "$d" ] || { WHY="Orca has its Task $p, but no worker on it yet"; return 2; }
    fi
    for w in $d; do
      [ "$w" != "$prev" ] || continue   # the worker a resume replaces is not the one it started
      start_never "$w"
      case $? in
        0) [ -n "$ws$LEFT" ] || LEFT=$(printf '%s' "$START_W" | jq -r ".result | $WS_PATH") ;;
        1) row=$(printf '%s' "$t" | jq -c --arg d "$w" '.d = $d'); break 2 ;;
        *) WHY="Orca did not say whether $w ever ran"; return 2 ;;
      esac
    done
  done <<EOF
$(printf '%s' "$rows" | jq -c 'map(select(.mine)) | reverse[]')
EOF
  [ -n "$ws" ] || ws=$LEFT
  if [ -z "$row" ] && [ -n "$ws" ]; then
    for d in $(printf '%s' "$rows" | jq -r 'reverse[] | .d | select(. != "")'); do
      [ "$d" != "$prev" ] || continue
      ! start_others "$key" "$d" "$(printf '%s' "$rows" | jq -r --arg d "$d" 'first(.[] | select(.d == $d)) | .title')" || continue
      start_never "$d" && continue
      [ -n "$START_W" ] || { WHY="Orca did not say where $d works"; return 2; }
      p=$(printf '%s' "$START_W" | jq -r '.result // {} | '"$WS_PATH")
      [ "$p" != "$ws" ] || { row=$(printf '%s' "$rows" | jq -c --arg d "$d" 'first(.[] | select(.d == $d))'); break; }
    done
  fi
  if [ -z "$row" ]; then
    # Orca makes the Task as it takes the call, so one asked this long ago made none.
    [ $(($(date +%s) - since)) -ge "${HI_START_SETTLE:-120}" ] \
      || { WHY="Orca was asked for a worker moments ago and may still be making it"; WAIT=1; return 2; }
    # A Run Orca does not have answers with an empty list too.
    [ "$rows" != '[]' ] || "$(orca_cmd)" orchestration run-show --id "$run" --json 2>/dev/null </dev/null | jq -e '.ok == true' >/dev/null 2>&1 \
      || { WHY="Orca does not know the Run $run it was started under"; return 2; }
    return 1
  fi
  d=$(printf '%s' "$row" | jq -r .d)
  w=$(worker_show "$d") || w='{}'
  # Not a worker yet, and it may never be one. Said to a person once it has taken an hour.
  ! printf '%s' "$w" | jq -e '.result | .state == "starting" and (.terminal // "") == ""' >/dev/null 2>&1 \
    || { WHY="Orca is still making its worker ($d)"; [ $(($(date +%s) - since)) -ge 3600 ] || WAIT=1; return 2; }
  OC_ERR=''
  OC_OUT=$(printf '%s' "$w" | jq -c --argjson r "$row" --arg run "$run" '
    {ok: true, result: {dispatchId: $r.d, taskId: $r.task, runId: $run, workspace: (.result.workspace // null), state: "outcome_unknown"}}')
}

# start_others <KEY> <dispatch> <its Task's title>: exit 0 when another ticket's facts, open or closed, name
# this Dispatch, or its own start is unfinished too and will look for it: two may work in one workspace.
start_others() {
  local k=${3%%: *}
  [ "$k" != "$3" ] && [ "$k" != "$1" ] || return 1
  cmd_get --any --last "$k" 2>/dev/null </dev/null | jq -e --arg d "$2" '.dispatch == $d or (.resumed // [] | index($d) != null) or (.starting | type) == "object"' >/dev/null 2>&1
}

# start_note <KEY> <receipt> [<more facts>]: the worker goes into the facts: its dispatch and task,
# the workspace and branch when the start had not named them, the dispatch it replaces (resume).
start_note() {
  local t ws='' branch='' more=${3:-}
  t=$(start_raw "$1") || t='{}'
  [ -n "$more" ] || more=$(printf '%s' "$t" | jq -c '.starting.more // {}')
  # Its questions are files alone (answer.sh). One started before that keeps asking the way it began.
  if inbox_on; then more=$(printf '%s' "$more" | jq -c '. + {asks: "file"}')
  elif [ -n "$(fact "$t" asks)" ]; then more=$(printf '%s' "$more" | jq -c '. + {asks: ""}'); fi
  if [ -z "$(printf '%s' "$t" | jq -r '.workspace // empty')" ]; then
    ws=$(printf '%s' "$2" | jq -r '.result.workspace // empty'); ws=${ws#*::}
    [ -z "$ws" ] || branch=$(git -C "$ws" branch --show-current 2>/dev/null) || branch=''
  fi
  (cmd_record "$1" "$(printf '%s' "$2" | jq -c --slurpfile t <(printf '%s' "$t") --slurpfile m <(printf '%s' "$more") \
      --arg w "$ws" --arg b "$branch" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    ($t[0].starting.prev // "") as $prev
    | {dispatch: .result.dispatchId, task: .result.taskId}
      + {orgs: (($t[0].orgs // {}) + {(.result.dispatchId): ($t[0].starting.org // "")})}
      + (if $w != "" then {workspace: $w, branch: $b} else {} end)
      + (if $prev != "" then {resumed_at: $now, resumed: (($t[0].resumed // []) + [$prev] | unique)} else {} end)
      + $m[0] + (if ($m[0].resumed_spec // "") != "" then {resumed_for: .result.dispatchId} else {} end)')")
}

# start_take <KEY> [--finish]: the lock the start still owes, then the start is finished. Exit 0
# (START_TAKE says what cmd_take did), 2 the take failed (cmd_take stopped the worker), 3 not now: the
# start stays unfinished and the watch tries again.
start_take() {
  local rc=0 how
  how=$(start_raw "$1" | jq -r '.starting.take // empty') || how=''
  if [ -n "$how" ]; then
    if [ -n "${2:-}" ]; then (cmd_take "$1" --finish) >/dev/null
    elif [ "$how" = exclusive ]; then (cmd_take "$1" --exclusive) >/dev/null
    else (cmd_take "$1") >/dev/null; fi
    rc=$?
  fi
  case $rc in 2|3) return $rc ;; esac
  start_put "$1" "$START_ID" '{"starting": null}' \
    || warn "$1: its worker runs and is recorded, but the start could not be marked finished; the watch does it"
  return 0
}

# start_settle <KEY>: what holds the key, in ST; an unfinished start whose process died is finished
# first when Orca has its worker. It starts nothing.
#   none      no open facts                    free   no worker exists: a start may go on
#   held      a worker is recorded             live   another process is starting it now
#   finished  the start left unfinished had a worker: it is recorded now, and the ticket taken
#   lost      the same, but Orca says that worker is gone already: recorded, for resume
#   pending   the same, but the ticket is not locked yet, with WHY: the watch tries again
#   stopped   the same, but the ticket could not be taken, so the worker was stopped
#   unknown   whether a worker, or a workspace, exists cannot be told, with WHY (WAIT: not yet)
# ST_ID and ST_D: the start and the dispatch it was read with, for start_claim.
start_settle() {
  start_settled "$1"
  case "$ST" in none|free) start_left "$1" || ST=unknown ;; esac
}
start_settled() {
  local t rc prev
  ST='' WHY='' WAIT='' ST_ID='' ST_D='' LEFT=''
  t=$(start_raw "$1"); rc=$?
  case $rc in
    1) ST=none; return 0 ;;
    2) ST=unknown WHY="its entry in the register cannot be read as a ticket's"; return 0 ;;
  esac
  ST_ID=$(printf '%s' "$t" | jq -r '.starting.id // ""'); ST_D=$(printf '%s' "$t" | jq -r '.dispatch // ""')
  prev=$(printf '%s' "$t" | jq -r '.starting.prev // ""')
  if [ -z "$ST_ID" ]; then
    [ -z "$ST_D" ] || { ST=held; return 0; }
    # A start that failed for certain. Facts with neither mark are an older copy's, or a worker's own
    # record on a closed ticket: Orca is asked.
    [ -z "$(printf '%s' "$t" | jq -r '.start_failed // empty')" ] || { ST=free; return 0; }
  elif start_alive "$t"; then ST=live; return 0
  elif [ "$ST_D" = "$prev" ] && [ -z "$(printf '%s' "$t" | jq -r '.starting.asked // empty')" ]; then
    ST=free; return 0
  fi
  if [ "$ST_D" = "$prev" ]; then
    start_find "$t"; rc=$?
    case $rc in
      1) ST=free; return 0 ;;
      2) ST=unknown; return 0 ;;
    esac
    start_claim "$1" "$ST_ID" "$ST_D" '{}' || { ST=live; return 0; }
    start_note "$1" "$OC_OUT" || { ST=unknown WHY='its worker runs, but could not be recorded'; return 0; }
    ST_D=$(printf '%s' "$OC_OUT" | jq -r .result.dispatchId)
  else
    start_claim "$1" "$ST_ID" "$ST_D" '{}' || { ST=live; return 0; }
  fi
  start_take "$1" --finish; rc=$?
  case $rc in
    # What start_claim reads next: the start is over.
    0) ST=finished ST_ID=''; [ "$(dispatch_end "$ST_D")" != lost ] || ST=lost ;;
    2) ST=stopped ;;
    *) ST=pending WHY="its ticket could not be read, so it is not locked yet" ;;
  esac
  return 0
}

# start_guard <verb> <KEY>: settles the key and goes on only when no worker holds it. A start that is
# finished here is this command's answer: its facts are printed, exit 0.
start_guard() {
  start_settle "$2"
  # A resume that was cut off made no worker, but the lost one's work is still there to continue.
  [ "$ST" != free ] || [ -z "$ST_D" ] || ST=held
  case "$ST" in
    none|free) return 0 ;;
    finished|pending)
      warn "$1: $2: an earlier start was cut off after its worker started; that worker, $ST_D, is recorded now, and nothing was started again${WHY:+ ($WHY; the watch tries again)}"
      start_show "$2"; exit 0 ;;
    lost) printf 'crew: %s: %s: an earlier start was cut off after its worker started, and that worker (%s) is gone: crew.sh resume %s continues it, crew.sh close %s lets it start afresh\n' "$1" "$2" "$ST_D" "$2" "$2" >&2; exit 3 ;;
    stopped) exit 4 ;;
    held) printf 'crew: %s: %s has open facts (crew.sh get %s): a worker was started on it; a lost one continues with crew.sh resume %s\n' "$1" "$2" "$2" "$2" >&2 ;;
    live) printf 'crew: %s: another session is starting %s right now; nothing started\n' "$1" "$2" >&2; exit 3 ;;
    *) start_raw "$2" >/dev/null
      # No command reads or closes such an entry.
      [ $? -ne 2 ] || ! reg get "$2" >/dev/null 2>&1 || { printf 'crew: %s: %s is the id of another entry of the register, not a ticket (register.sh get %s); nothing started\n' "$1" "$2" "$2" >&2; exit 3; }
      start_raw "$2" >/dev/null
      [ $? -ne 2 ] || { printf 'crew: %s: %s: whether a worker runs is not known: %s; nothing started. Look at its file, %s: mend it, or move it away when no worker runs\n' "$1" "$2" "$WHY" "${DIR%/crew}/register/$2.json" >&2; exit 3; }
      printf 'crew: %s: %s: whether a worker runs is not known: %s; nothing started. %s\n' "$1" "$2" "$WHY" \
        "$([ -n "$WAIT" ] && echo "Run it again in ${HI_START_SETTLE:-120} seconds" || echo "Look in Orca: crew.sh record $2 '{\"dispatch\":\"<its ctx_ id>\"}' when one runs, crew.sh close $2 when none does")" >&2; exit 3 ;;
  esac
  [ "$1" = start ] && exit 3 || exit 2
}

# start_reserve <verb> <KEY> <facts json> [<take>] [<prev dispatch>]: this process holds the key from
# here to the end of the start. What dies before Orca is asked undoes it on the way out.
start_reserve() {
  [ -n "${5:-}" ] || start_guard "$1" "$2"
  start_claim "$2" "$ST_ID" "$ST_D" "$(printf '%s' "$3" | jq -c --arg t "${4:-}" --arg p "${5:-}" '
      . + {starting: ((.starting // {}) + (if $t != "" then {take: $t} else {} end) + (if $p != "" and $p != "none" then {prev: $p} else {} end))}')" \
    || { printf 'crew: %s: another session is starting %s right now; nothing started\n' "$1" "$2" >&2; exit 3; }
  START_KEY=$2
  trap 'start_undo' EXIT
}

# start_undo: the start this process holds made no worker: an entry made for it goes, another keeps its
# facts, marked. Nothing once Orca was asked, unless its answer was a clear no (start_run).
START_KEY=''
start_undo() {
  local key=$START_KEY
  [ -n "$key" ] || return 0
  START_KEY=''
  start_drop "$key" "$START_ID"
}
# start_drop <KEY> <id>: LEFT is the workspace Orca made for it, used when the entry names none.
start_drop() {
  local t ws
  start_lock "$1" || return 1
  if t=$(start_raw "$1") && [ "$(printf '%s' "$t" | jq -r '.starting.id // ""')" = "$2" ]; then
    # A ticket's own start (a resume, an adopt and a dispatch run again in the workspace they name).
    ws=$(printf '%s' "$t" | jq -r --arg l "${LEFT:-}" 'select(.starting.take != null)
      | if .starting.made then '"$WS_PATH"' elif (.workspace // "") == "" then $l else empty end')
    [ ! -d "$ws" ] || printf '%s\n' "$ws" >"$DIR/starting/$1.left"
    # An adopt or a dispatch that Orca refused keeps its facts, as the same command runs again on them.
    if printf '%s' "$t" | jq -e '.starting | .fresh == true and (.take != null or .asked == null)' >/dev/null; then reg remove "$1"
    else
      printf '%s' "$t" | jq -c --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        '{starting: null} + (if (.dispatch // "") == "" then {start_failed: $now} else {} end)' | reg add "$1" -
    fi
  fi
  start_unlock "$1"
}

# git_store <dir>: the repository a checkout belongs to, as a path.
git_store() { (cd "$1" 2>/dev/null && d=$(git rev-parse --git-common-dir 2>/dev/null) && cd "$d" && pwd -P); }

# start_fresh <workspace> <base> <branch>: a workspace a start left, found fit, brought to the base as it is
# now and onto the branch this start names (empty: the one it is on). What cannot be done is said; the work
# can go on without it.
start_fresh() {
  local remote=${2%%/*}
  if git -C "$1" remote get-url "$remote" >/dev/null 2>&1; then
    GIT_TERMINAL_PROMPT=0 timed 60 git -C "$1" fetch -q "$remote" "${2#*/}" >/dev/null 2>&1 </dev/null || :
  fi
  git -C "$1" merge -q --ff-only "$2" >/dev/null 2>&1 </dev/null || warn "the workspace left, $1, could not be brought up to $2"
  [ -n "$3" ] && [ "$3" != "$(git -C "$1" branch --show-current 2>/dev/null)" ] || return 0
  git -C "$1" branch -m "$3" 2>/dev/null || warn "the workspace left, $1, keeps its branch: $3 could not be given to it (it may exist already)"
}

# start_unfit <workspace> <base> <repo>: why a workspace a start left is not used again: its work would be the new
# worker's without anyone having looked. Nothing when it is clean.
start_unfit() {
  local top out dir
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) && [ "$top" -ef "$1" ] \
    && out=$(git -C "$1" status --porcelain 2>/dev/null) || { echo 'git cannot read it'; return 0; }
  # The same key, started for another repo since.
  dir=$(repo_dir "$3") && dir=$(git_store "$dir") && [ "$dir" != "$(git_store "$1")" ] && { echo "it is not of the repo $3"; return 0; }
  [ -z "$out" ] || { echo 'it has uncommitted changes'; return 0; }
  # Against the base alone: work that was pushed is work too.
  out=$(git -C "$1" rev-list -n 1 HEAD --not "$2" 2>/dev/null) || { echo "git cannot compare it with $2"; return 0; }
  [ -z "$out" ] || { echo "it has commits that $2 has not"; return 0; }
  lost_beside "$1"
}

# start_refused: Orca's answer (OC_OUT) to a worker-start that failed says for certain that no worker
# came of it: an error that names no Dispatch and is no lost connection, or a Dispatch it calls failed.
# The state read is the one beside the dispatchId: a receipt has others inside (its setup's, its input's).
start_refused() {
  printf '%s' "$OC_OUT" | jq -e '
    ([.. | objects | select((.dispatchId? // "") != "") | .state? // ""]) as $d
    | if ($d | length) > 0 then ($d | all(. == "failed"))
      else .ok == false and ((.error.code? // "") | test("time|unavailable|abort|disconnect|connection|lost|unknown") | not) end' >/dev/null 2>&1
}

# start_ask <KEY> <facts json>: from here a worker may exist. The facts go with it, for whoever finds the worker
# when this process does not live to record it.
start_ask() {
  start_put "$1" "$START_ID" "$(start_raw "$1" | jq -c --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg o "$(selected_org)" --argjson m "$2" \
    '{starting: (.starting + {asked: $now, org: $o} + (if $m == {} then {} else {more: $m} end))}')" || return 1
  START_KEY=''
}

# start_run <verb> <KEY> <root> <more facts json> <worker-start args…>: the start of a reserved key:
# Orca is asked, the worker recorded (with <more facts>), the ticket taken. The receipt is OC_OUT.
# Exit 0 started; 5 started, and Orca did not see it take the brief; 1 nothing started, the
# reservation undone; 3 it cannot be told whether a worker runs (WHY), the reservation kept; 4 the
# take failed and the worker was stopped.
start_run() {
  local verb=$1 key=$2 root=$3 more=$4 rc err said; shift 4
  LEFT=''
  start_put "$key" "$START_ID" "$(place_fact "$key" '{}')" || :   # in the entry before Orca is asked: a start cut off keeps it
  start_ask "$key" "$more" || { WHY="its reservation was taken by another session"; return 1; }
  worker_start "$root" "$@"; rc=$?
  if [ $rc -eq 1 ]; then
    if start_refused; then
      WHY=$(oc_why)
      LEFT=$(printf '%s' "$OC_OUT" | jq -r "first(.. | objects | select((.dispatchId? // \"\") != \"\" and (.workspace? | type) == \"string\")) | $WS_PATH" 2>/dev/null)
      start_drop "$key" "$START_ID"; return 1; fi
    # No clear answer: Orca may have the worker all the same.
    err=$OC_ERR said=$(oc_why)
    start_find "$(start_raw "$key")" || { WHY="${said:+$said; }${WHY:-Orca shows none so far}"; return 3; }
    OC_ERR=$err rc=5
  fi
  start_note "$key" "$OC_OUT" "$more" \
    || { WHY="its worker started ($(printf '%s' "$OC_OUT" | jq -r '.result.dispatchId // "unknown"')), but could not be recorded"; return 3; }
  start_take "$key"
  case $? in 2) return 4 ;; esac
  return $rc
}

# start_ended <verb> <KEY> <start_run's exit>: what a person reads after it; exits unless a worker runs.
start_ended() {
  case $3 in
    1) printf 'crew: %s: worker-start: %s\n' "$1" "$WHY" >&2
      die "$1: worker-start failed and nothing runs; after reading failedStage (orca skills get orchestration --reference references/recovery-and-cleanup.md) run the same $1 again: $(oc_said)" ;;
    3) printf 'crew: %s: %s: whether a worker runs is not known: %s. Do not start it by hand: the watch looks again, and so does the same %s\n' "$1" "$2" "$WHY" "$1" >&2; exit 3 ;;
    4) exit 4 ;;
    5) warn "$1: $2: $(unseen_start '' brief)" ;;
  esac
  return 0
}

start_show() {
  start_raw "$1" | jq -c '{key, title, parent, workspace, branch, dispatch, task, run, agent, model, effort, taken}
    | with_entries(select(.value != null and .value != ""))'
}

# start_counted <KEY>: an unattended start whose own process did not live to count it goes against its
# direction's budget all the same (as_budget_why).
start_counted() {
  local g d
  g=$(start_raw "$1" | jq -r 'select(.autostart == true and (.resumed // []) == []) | "\(.dispatch // "") \(.parent)"') && [ -n "$g" ] || return 0
  d=${g%% *}; g=${g#* }
  # It did live to count it, and died after.
  ! awk -F'\t' -v k="$1" -v d="$d" '$2 == k && d != "" && $4 == d { f = 1 } END { exit !f }' "$AS_DIR/starts" 2>/dev/null || return 0
  mkdir -p "$AS_DIR" && printf '%s\t%s\t%s\t%s\n' "${HI_NOW:-$(date +%s)}" "$1" "$g" "$d" >>"$AS_DIR/starts"
}

# start_sweep: the watch's part: each start a dead process left is finished, or undone when no worker
# came of it, and the coordinator told; what cannot be told is said once.
start_sweep() {
  local t
  mkdir -p "$DIR/starting" || return 0
  while IFS= read -r t; do
    [ -z "$t" ] || timed "$1" start_mend "$t" </dev/null &
  done <<EOF
$(reg list --kind pointer 2>/dev/null </dev/null | jq -c 'select(has("key") and (.starting | type) == "object")')
EOF
  wait
}

# start_mend <facts json>: one of those. Cut off anywhere, the next look goes on from what it wrote.
start_mend() {
  local t=$1 key id run at told cause=start
  ! start_alive "$t" || return 0
  key=$(printf '%s' "$t" | jq -r .key); id=$(printf '%s' "$t" | jq -r .starting.id)
  [ -f "$AS_DIR/tried/$key" ] || cause=again
  run=$(printf '%s' "$t" | jq -r '.run // ""'); at=$(printf '%s' "$t" | jq -r '.url // .workspace // .title // .key')
  told=''
  start_settle "$key" 2>/dev/null </dev/null
  case "$ST" in
    finished) start_counted "$key"; cause=news told="its start was cut off after its worker started; the worker, $ST_D, is recorded now and works on" ;;
    lost) start_counted "$key"; cause="lost $ST_D" told="its start was cut off, and the worker it started ($ST_D) is gone: crew.sh resume $key continues it" ;;
    free) start_drop "$key" "$ST_ID" || return 0
      told="its start was cut off before a worker ran: nothing runs, start it again"
      # A task's worker or a handover is no ticket's start: the same command, not start.
      ! printf '%s' "$t" | jq -e '(.worker_kind // "") != ""' >/dev/null || told="its start was cut off before a worker ran: nothing runs, crew.sh dispatch $key with the same task starts it again"
      ! printf '%s' "$t" | jq -e '.handover == true' >/dev/null || told="its start was cut off before a worker ran: nothing runs, crew.sh adopt $key with the same pull request hands it over again"
      [ ! -f "$DIR/starting/$key.left" ] || told="$told (it uses the workspace left, $(cat "$DIR/starting/$key.left"))"
      [ -z "$ST_D" ] || cause="lost $ST_D" told="its resume was cut off before a worker ran: crew.sh resume $key runs it again"
      # The watch's own resume of a lost worker, not settled yet: lost.sh tells how that one ended.
      [ -z "$ST_D" ] || [ ! -e "$DIR/watch/$key.lost/$ST_D/claimed" ] || [ -e "$DIR/watch/$key.lost/$ST_D/told" ] || told='' ;;
    # The worker runs, and others may take a ticket that is not locked. The id changes with each look.
    pending) at=$(printf '%s' "$t" | jq -r '.starting.asked // .starting.at // "" | fromdateiso8601? // 0')
      [ $(($(date +%s) - at)) -ge "${HI_START_PENDING:-3600}" ] && [ "$(cat "$DIR/starting/$key.told" 2>/dev/null)" != "pending $ST_D" ] || return 0
      EV_CAUSE="unlocked $ST_D" event "$key" "$run" "$(printf '%s' "$t" | jq -r '.url // .workspace // .title // .key')" \
        "its worker, $ST_D, runs, but the ticket is still not locked: $WHY; the watch goes on trying" </dev/null \
        && printf 'pending %s\n' "$ST_D" >"$DIR/starting/$key.told"
      return 0 ;;
    unknown) [ -z "$WAIT" ] && [ "$(cat "$DIR/starting/$key.told" 2>/dev/null)" != "$id" ] || return 0
      EV_CAUSE="begun $id" event "$key" "$run" "$at" "its start was cut off, and whether a worker runs is not known: $WHY" </dev/null \
        && printf '%s\n' "$id" >"$DIR/starting/$key.told"
      return 0 ;;
  esac
  rm -f "$DIR/starting/$key.told"
  [ -z "$told" ] || EV_CAUSE=$cause event "$key" "$run" "$at" "$told$([ ! -f "$AS_DIR/tried/$key" ] || [ "$ST" != free ] || echo " (rm $AS_DIR/tried/$key lets autostart try it again)")" '' "$(as_try "$key")" </dev/null
  [ -z "$told$([ "$ST" != stopped ] || echo x)" ] || rm -f "$AS_DIR/starting/$key"
}

# setup_left <runner>: the spec paragraph for a workspace a start left before its worker ran.
setup_left() {
  cat <<EOF

## Check the workspace's setup

An earlier start made this workspace and was cut off, so its Orca setup may still run, or may not have
finished. Before you install, build, test or commit anything, wait until this prints nothing (do not
sleep-poll in the foreground, use a background wait):

    ps -A -o args= | grep -F $(q "$1") | grep -Fv 'grep -F'

Then see whether what the setup does is there; if not, run it: \`bash $(q "$1")\`.
EOF
}

# start <KEY>: see the header of crew.sh. Everything that can refuse is asked before the key is
# reserved, and the key is reserved before anything is created.
cmd_start() {
  need_jq
  local key='' title='' spec='' repo='' base='' parent='' extra='{}' type='' slug='' branch='' named_branch='' ws='' root='' named=1
  local run='' handle='' model='' effort='' decided='' take=plain setup_t=420 timeout='' name dir='' fields bad sf werr wout rc place
  local AGENT MODEL EFFORT WFLAGS WFIELD WHY SLABEL SMODEL SEFFORT LEFT='' left='' fresh='' runner=''
  [ $# -gt 0 ] && case "$1" in -*) ;; *) key=$1; shift ;; esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --title) title=${2:-}; shift 2 ;;
      --spec-file) spec=${2:-}; shift 2 ;;
      --repo) repo=${2:-}; shift 2 ;;
      --base) base=${2:-}; shift 2 ;;
      --parent) parent=${2:-}; shift 2 ;;
      --facts) extra=${2:-}; shift 2 ;;
      --type) type=${2:-}; shift 2 ;;
      --slug) slug=${2:-}; shift 2 ;;
      --branch) named_branch=1 branch=${2:-}; shift 2 ;;
      --workspace) ws=${2:-}; shift 2 ;;
      --model) model=${2:-}; shift 2 ;;
      --effort) effort=${2:-}; shift 2 ;;
      --decided) decided=1; shift ;;
      --root) root=${2:-}; shift 2 ;;
      --run) run=${2:-}; shift 2 ;;
      --from) handle=${2:-}; shift 2 ;;
      --exclusive) take=exclusive; shift ;;
      --setup-timeout) setup_t=${2:-}; shift 2 ;;
      --timeout-ms) timeout=${2:-}; shift 2 ;;
      *) die "start: unknown argument '$1'" ;;
    esac
  done
  [ -n "$key" ] && [ -n "$title" ] && [ -n "$spec" ] && [ -n "$repo" ] && [ -n "$base$ws" ] \
    || die 'usage: start <KEY> --title T --spec-file F --repo SEL --base REF [--parent GOAL] [--facts JSON] [--type X] [--slug S] [--model M] [--effort L] [--workspace P] [--root R]'
  keyfile "$key" >/dev/null || exit 2
  [ -s "$spec" ] || die "start: no spec file, or an empty one: $spec"
  [ -z "$ws" ] || { [ -d "$ws" ] && ws=$(cd "$ws" && pwd -P); } || die "start: the workspace is not a directory: '$ws'"
  fold_old
  start_guard start "$key"
  [ -n "$root" ] || { root=$(cmd_root) || exit 2; named=$(root_pinned); }
  [ -d "$root" ] || die "start: the root is not a directory: '$root'"
  if [ -z "$run" ]; then
    # The watch's own Run, when it holds one (pass.sh): this session is sent nothing of the ticket.
    pass_under start "$root" || run=$(need_run start 'this session has no hi-crew Run yet (crew.sh run <run_id>, /hi-crew:start step 4)') || exit 2
  fi
  [ -n "$handle" ] || handle=${ORCA_TERMINAL_HANDLE:-$(cat "$DIR/handles/$run" 2>/dev/null)}
  [ -n "$decided" ] || hand_small start "$(jq -cn --arg k "$key" --arg r "$repo" '{key: $k, repo: $r}')" "$root" "$named"
  worker_config "$root" "$effort" "$model"
  [ -z "$EFFORT" ] || dir=$(repo_dir "$repo") || dir=''
  worker_flags "$dir" "$AGENT" "$MODEL" "$EFFORT" || die "start: $WHY"
  # One workspace for a ticket: the one an earlier start made and never used, when it is clean, or as
  # it is when the person names it.
  left=$(start_raw "$key" 2>/dev/null | jq -r "select(.starting.made) | $WS_PATH")
  [ -n "$left" ] || left=${LEFT:-$(cat "$DIR/starting/$key.left" 2>/dev/null)}
  if [ -n "$ws" ]; then [ "$ws" -ef "$left" ] || left=''
  else
    if [ -d "$left" ]; then
      bad=$(start_unfit "$left" "$base" "$repo")
      [ -z "$bad" ] || die "start: $key: an earlier start left the workspace $left, and $bad; nothing started. Look at it first: --workspace $left starts in it as it is, and once it is removed a start makes a new one"
      ws=$left fresh=1
    else left=''; fi
  fi
  if [ -z "$named_branch" ] && [ -z "$ws" ]; then
    branch=$(cmd_branch --key "$key" --title "$title" --root "$root" --repo "$repo" --type "$type" --slug "$slug"); rc=$?
    case $rc in 0) ;; 1) branch='' ;; *) exit 2 ;; esac
  fi
  fields=$(printf '%s' "$extra" | jq -c --arg t "$title" --arg r "$repo" --arg p "$parent" --arg root "$root" --arg run "$run" \
      --arg w "$ws" --arg b "$([ -z "$ws" ] || git -C "$ws" branch --show-current 2>/dev/null)" \
      --arg a "$AGENT" --arg m "$MODEL" --arg e "$EFFORT" --arg s "$DIR/specs/$key.md" --arg left "$left" \
      --arg un "$(! pass_on || echo yes)" '
    if type != "object" then error("no object") else . end
    | . + {title: $t, repo: $r, root: $root, run: $run, agent: $a, model: $m, effort: $e, spec: $s}
      + (if $p != "" then {parent: $p} else {} end) + (if $w != "" then {workspace: $w, branch: $b} else {workspace: null, branch: null} end)
      + (if $left != "" then {starting: {made: true}} else {} end) + (if $un != "" then {unattended: true} else {} end)' 2>/dev/null) \
    || die 'start: --facts must be a JSON object'
  bad=$(record_refuses "$key" "$fields"); [ -z "$bad" ] || die "start: $bad; nothing started"
  sf=$(mktemp "${TMPDIR:-/tmp}/hi-crew-spec.XXXXXX") && cat "$spec" >"$sf" || die 'start: no temp file'
  [ -f "$DIR/specs/$key.md" ] || { mkdir -p "$DIR/specs" && cp "$sf" "$DIR/specs/$key.md"; }
  start_reserve start "$key" "$fields" "$take"
  rm -f "$DIR/starting/$key.left" "$DIR/starting/$key.making"
  if [ -n "$left" ] && [ -n "$fresh" ]; then
    start_fresh "$ws" "$base" "$branch"
    start_put "$key" "$START_ID" "$(jq -nc --arg b "$(git -C "$ws" branch --show-current 2>/dev/null)" '{branch: $b}')" || :
  fi
  # Orca runs a workspace's setup only as it makes it, and that start was cut off.
  [ -z "$left" ] || runner=$(ws_runner "$left")
  [ ! -f "$runner" ] || setup_left "$runner" >>"$sf"
  if [ -z "$ws" ] && [ -n "$branch" ]; then
    # worker-start has no branch option: create the workspace on the branch, then start in it.
    werr=$(mktemp "${TMPDIR:-/tmp}/hi-crew-ws.XXXXXX") || die 'start: no temp file'
    wout=$(cd "$root" && bash "$HERE/crew.sh" workspace --repo "$repo" --name "$key" --branch "$branch" --base "$base" \
      --setup-timeout "$setup_t" --reserved "$key $START_ID" 2>"$werr"); rc=$?
    case $rc in
      0) ;;
      # Its setup still runs: the worker is told to wait for it.
      3) cat "$werr" >>"$sf"; cat "$werr" >>"$DIR/specs/$key.md" ;;
      *) cat "$werr" >&2; rm -f "$werr" "$sf"
        [ ! -f "$DIR/starting/$key.making" ] || { printf 'crew: start: %s: whether Orca made its workspace is not known; nothing started. Run it again in %s seconds\n' "$key" "${HI_START_SETTLE:-120}" >&2; exit 3; }
        exit 2 ;;
    esac
    rm -f "$werr"
    ws=$(printf '%s\n' "$wout" | sed -n 1p)
  fi
  if [ -n "$ws" ]; then place=(--worktree "path:$ws" --keep-open)
  else
    name=$key; [ -z "$slug" ] || name="$key-$(slugify "$slug")"
    place=(--worktree new-top-level --repo "$repo" --name "$name" --base-branch "$base")
  fi
  start_run start "$key" "$root" '{}' --spec-file "$sf" --task-title "$key: $title" "${place[@]}" --agent "$AGENT" \
    ${WFLAGS[@]+"${WFLAGS[@]}"} --run "$run" ${handle:+--from "$handle"} ${timeout:+--timeout-ms "$timeout"}
  rc=$?
  rm -f "$sf"
  [ $rc -ne 1 ] || [ ! -f "$DIR/starting/$key.left" ] || WHY="$WHY (its workspace $(cat "$DIR/starting/$key.left") stays: the same start uses it again while it is clean)"
  start_ended start "$key" $rc
  [ -z "$left" ] || warn "$key: its worker is in the workspace an earlier start left, $ws, on the branch $(git -C "$ws" branch --show-current 2>/dev/null)"
  start_show "$key"
  return $rc
}
