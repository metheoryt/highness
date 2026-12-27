# lost.sh — sourced by crew.sh: a ticket's worker lost without reporting is resumed without asking,
# once per loss, within the budget (highness#543).
#
# The watch starts `resume-lost` detached: a resume takes a minute or two, and a dead terminal host
# loses every worker at once, more than one look has time for. One runner at a time takes the lost
# tickets one by one and runs `resume` for each, the same a person's yes runs.
#
# Lost is only what Orca says of an accident: the Dispatch `failed` at stage `process_exited`
# ("Agent process lost; …", "The worker's agent exited"). Measured on Orca 1.4.318, a tab closed by hand
# has the same state and stage, told apart by its error, "Terminal closed by operator request", and a
# worker stopped with worker-stop is `stopped`: someone meant those, so they stay with the person, as
# does a worker that never started and a task worker (a review).
#
# Under whose Run: only the session bound to a Run may resume there. The watch binds none and takes
# none; it speaks from the terminal of the session that holds the ticket's Run, as autostart does
# (as_coordinator). With no such session the ticket waits for the next look, as it does while the
# budget holds or while something cannot be read: no try is spent and no one is told.
#
# Two more are as lost (highness#566): a worker whose PR merged before it reported, which still owes its
# checks and its report, and one Orca calls running after a restart that left its workspace with nothing
# but orphaned terminals. One that waits on an answer is named to the coordinator, once: its question
# left `asks` with it.
#
#   $DIR/watch/<KEY>.lost/<dispatch>/seen      when a look first saw this loss (epoch). It is acted on
#                                 HI_LOST_SETTLE seconds later (default 300): an account move exits a
#                                 session and relaunches it, and a person may be resuming it right now
#                                 .../claimed  its one try is taken
#                                 .../orphan   when a look last saw it orphaned (epoch): a gap starts `seen` anew,
#                                              since panes look orphaned for a moment while Orca restores them
#                                 .../asked    the coordinator was told of its open question
#                                 .../told     how the try ended is settled: told, or nothing to tell

# lost_accident: worker-show's answer on stdin is a worker lost by accident.
lost_accident() {
  jq -e '.ok == true and (.result | .state == "failed" and .stage == "process_exited"
    and ((.lastError // "") | test("operator request"; "i") | not)
    and ((.attention // []) | index("interruption") | not))' >/dev/null 2>&1
}

# lost_orphans: the keys of the tickets whose worker Orca counts running where nothing can act any more.
# Orca is asked now, so for at most HI_WATCH_LIMIT seconds: the look goes on without it.
lost_orphans() { timed "${HI_WATCH_LIMIT:-60}" cmd_orphaned 2>/dev/null </dev/null | awk -F'\t' '$4 == "live" { print $1 }'; }

# lost_tick: the watch's part: the runner starts when a ticket's worker is `failed` in what Orca last
# said, or orphaned, detached from the look, which its automation ends (as jobs.sh start does).
lost_tick() {
  cmd_list --last | jq -se 'any(.[]; .worker_read.state? == "failed")' >/dev/null 2>&1 || [ -n "$(lost_orphans)" ] || return 0
  HI_WATCH_FOREGROUND=${HI_LOST_FOREGROUND:-${HI_WATCH_FOREGROUND:-}} watch_detach bash "$HERE/crew.sh" resume-lost
}

cmd_resume_lost() {
  need_jq
  local w="$DIR/watch" t LOST_ORPHANS
  HI_NO_BIND=1; export HI_NO_BIND
  # It speaks for each Run's own session, never for the one a person ran it from.
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  mkdir -p "$w"
  watch_lock "$w/lost.lock" || return 0
  trap '[ "$(cat "$DIR/watch/lost.lock/pid" 2>/dev/null)" != "$$" ] || rm -rf "$DIR/watch/lost.lock"' EXIT
  LOST_ORPHANS=$(lost_orphans)
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    # A resume takes minutes, and a lock half an hour old is taken over (watch_lock).
    [ "$(cat "$w/lost.lock/pid" 2>/dev/null)" = "$$" ] && touch "$w/lost.lock" || return 0
    lost_ticket "$t" </dev/null
  done <<EOT
$(cmd_list </dev/null | jq -c --arg o "$LOST_ORPHANS" '.key as $k | select((.worker_read.state? == "failed" or ($o | split("\n") | index($k)) != null) and (.worker_kind // "ticket") == "ticket"
  and (.dispatch // "") != "" and (.run // "") != "" and (.starting | type) != "object" and .take_failed == null)')
EOT
}

# lost_reported <facts json> <dispatch>: whether that worker reported its end: 0 it did, 1 it did not, 2 one
# of the three that know cannot be read. Orca's state alone is not enough (a worker that reported may
# exit after), nor is the log (it has what a coordinator handled), nor the inbox (its last 500 messages).
lost_reported() {
  local m log
  m=$(worker_show "$2") || return 2
  ! printf '%s' "$m" | jq -e '.result.state? == "succeeded"' >/dev/null 2>&1 || return 0
  m=$(inbox "$(printf '%s' "$1" | jq -c '[.run]')") && printf '%s' "$m" | jq -e 'type == "array"' >/dev/null 2>&1 || return 2
  log=$(reg log read --entry "$(fact "$1" key)" --kind report 2>/dev/null) || return 2
  { printf '%s' "$m" | jq -c '.[] | select(.type == "worker_done")'; printf '%s' "$log" | jq -c 'select(.crew == "worker_done")'; } \
    | jq -se --arg d "$2" 'any(.[]; .dispatch == $d)' >/dev/null 2>&1
}

# ask_open <facts json> <dispatch> <messages>: the questions that Dispatch asked and no one answered, in one
# line; one whose answer relay keeps is answered, and one settled in the inbox (inbox.sh) needs none. Exit 1
# when that cannot be read.
ask_open() {
  local kept='[]' gone f
  f=$(ans_file "$(fact "$1" key)")
  [ ! -f "$f" ] || kept=$(jq -sc 'map(select(.status != "superseded") | .ask)' "$f") || return 1
  gone=$(inbox_gone "$(fact "$1" key)") && [ -n "$gone" ] || return 1
  printf '%s' "$3" | jq -r --arg d "$2" --argjson kept "$kept" --argjson gone "$gone" "$JQ_ANSWER$JQ_ITEM"'
    . as $m | [$m[] | select(.dispatch == $d and (.type == "question" or .type == "decision_gate")) | . as $q
      | select((any($m[]; answers($q)) or ($kept | index($q.id)) != null or settled($gone)) | not)
      | "\((.body // .subject // "") | split("\n")[0] | .[:300]) (ask \(.id))"] | join("; ")' 2>/dev/null || return 1
}

# lost_waits <facts json> <dispatch>: exit 0 when this loss is not to be resumed now, whatever the
# budget: it reported, it waits on an answer to a question it asked (once relay has the answer, the
# next worker gets it; LOST_ASK is that question), its goal is not live, its PR was closed without
# a merge, or one of these cannot be read. A pause of the budget is not asked about here: the budget itself is
# (as_usage), and once it is back nothing but a resume reaches a worker that died while it was paused.
lost_waits() {
  local t=$1 d=$2 m pr st
  LOST_ASK=''
  lost_reported "$t" "$d"; [ $? -eq 1 ] || return 0
  m=$(inbox "$(printf '%s' "$t" | jq -c '[.run]')") && [ -n "$m" ] || return 0
  LOST_ASK=$(ask_open "$t" "$d" "$m") || return 0
  [ -z "$LOST_ASK" ] || return 0
  st=$(fact "$t" parent); [ -z "$(as_goal_why "${st:-inbox}")" ] || return 0
  pr=$(fact "$t" pr)
  if [ -z "$pr" ]; then
    pr=$(find_pr "$t"); st=$?
    # The forge does not answer: its PR may be closed. For an hour, since a login that is gone never answers.
    [ $st -ne 2 ] || [ $((${now:-0} - ${seen:-0})) -ge 3600 ] || return 0
    [ $st -eq 0 ] || pr=''
  fi
  [ -n "$pr" ] || return 1
  st=$(pr_state "$(printf '%s' "$t" | jq -c --arg p "$pr" '.pr = $p')" | jq -r '.state // empty' 2>/dev/null) || st=''
  case "$st" in open|merged) return 1 ;; esac
}

# lost_ticket <facts json>: one ticket whose recorded Dispatch Orca calls failed, or running and orphaned.
lost_ticket() {
  local t=$1 key d run c now seen o at rh err rc use to why LOST_ASK
  key=$(fact "$t" key); d=$(fact "$t" dispatch); run=$(fact "$t" run)
  case "$d" in *[!A-Za-z0-9_-]*) return 0 ;; esac
  o=''
  if ! worker_show "$d" | lost_accident; then
    printf '%s\n' "$LOST_ORPHANS" | grep -xF -- "$key" >/dev/null || return 0
    o=1
  fi
  # A round sent by hand and not recorded: another Dispatch is the ticket's worker now.
  [ "$(worker_dispatch "$t")" = "$d" ] || return 0
  c="$DIR/watch/$key.lost/$d"; now=${HI_NOW:-$(date +%s)}
  mkdir -p "$c" || return 0
  if [ -e "$c/claimed" ]; then
    # Its runner died in the try, and start_sweep found no worker of it.
    [ -e "$c/told" ] || lost_tell "the watch was cut off while resuming it: nothing runs, crew.sh resume $key runs it again"
    return 0
  fi
  seen=$(cat "$c/seen" 2>/dev/null)
  if [ -n "$o" ]; then
    o=$(cat "$c/orphan" 2>/dev/null)
    case "$o" in ''|*[!0-9]*) o=0 ;; esac
    [ $((now - o)) -le 900 ] || seen=''
    printf '%s\n' "$now" >"$c/orphan"
  fi
  case "$seen" in ''|*[!0-9]*) printf '%s\n' "$now" >"$c/seen"; seen=$now ;; esac
  [ $((now - seen)) -ge "${HI_LOST_SETTLE:-300}" ] || return 0
  if lost_waits "$t" "$d"; then
    [ -n "$LOST_ASK" ] && [ ! -e "$c/asked" ] && as_coordinator "$run" >/dev/null || return 0
    # The question is an item already.
    EV_CAUSE=news event "$key" "$run" "$(printf '%s' "$t" | jq -r ".pr // ($WS_PATH)")" \
      "its worker was lost ($d) with a question still open: $LOST_ASK. Show it to the person; once their answer is relayed, the watch resumes the worker" \
      '' "asked $d $LOST_ASK" && : >"$c/asked"
    return 0
  fi
  # Lost again within an hour of a resume, whoever ran it: another would most likely go the same way.
  at=$(printf '%s' "$t" | jq -r '.resumed_at // empty | fromdateiso8601? // empty')
  if [ -n "$at" ] && [ $((seen - at)) -lt 3600 ]; then
    : >"$c/claimed"
    lost_tell "it was resumed at $(fact "$t" resumed_at) and lost again soon after, so the watch did not resume it: see why it stops, then crew.sh resume $key"
    return 0
  fi
  rh=$(as_coordinator "$run") || return 0
  # The lost one still holds a slot. With no figure it comes back when nobody goes on in its place (exit 3).
  # One autostart started: on an account with room it may run on, its own organization first (place.sh); with none,
  # the selected one decides.
  to=''; [ "$(fact "$t" autostart)" = true ] && place_args >/dev/null && place_rooms && to=$(place_pick "$(place_org "$t")" "$(printf '%s' "$t" | jq -r "$WS_PATH")" own) || to=''
  use=0; [ -n "$to" ] || { as_usage 1 >/dev/null 2>&1; use=$?; }
  case $use in 0) ;; 3) as_place 1 || return 0 ;; *) return 0 ;; esac
  mkdir "$c/claimed" 2>/dev/null || return 0
  lost_plugin
  err=$(HI_WORKER_ACCOUNT=$to bash "$HERE/crew.sh" resume "$key" --lost "$d" --from "${rh#*"$TAB"}" 2>&1 >/dev/null </dev/null); rc=$?
  case $use$rc in 30|35) ;; 3*) as_place back ;; esac
  # Exit 5 is Orca's answer as it typed the brief; measured, it often sees the turn start seconds later.
  [ $rc -ne 5 ] || ! lost_taken || rc=0
  case $rc in
    0) : >"$c/told"
      ticket_report "$key" "$(jq -cn --arg d "$d" '{crew: "watch", did: "its worker was lost; the watch resumed it", dispatch: $d}')"
      ! pass_is "$run" || EV_CAUSE=news lost_tell 'the watch resumed it'
      return 0 ;;
    5) o=$(start_raw "$key" 2>/dev/null | jq -r '.dispatch // empty')
      why='the watch resumed it, but Orca did not see the worker take its brief: look at its pane; never resume it again before that'
      # Still starting: Orca holds the brief and gives it by itself.
      worker_show "$o" | jq -e '.result.state == "starting"' >/dev/null 2>&1 || ! err=$(brief_again "$o") || why="$why. If it sits idle there with no brief, once any question on it is answered, this gives it: $err"
      EV_CAUSE="unseen $o" lost_tell "$why"; return 0 ;;
  esac
  # Someone else gave it a worker meanwhile, or is doing it now: theirs to tell.
  [ "$(start_raw "$key" 2>/dev/null | jq -r '.dispatch // empty')" = "$d" ] || { : >"$c/told"; return 0; }
  case "$err" in *"another session is starting $key"*) : >"$c/told"; return 0 ;; esac
  # Whether it made a worker is not known: start_sweep finds that out, and tells how it ended.
  ! start_raw "$key" 2>/dev/null | jq -e '(.starting | type) == "object"' >/dev/null || return 0
  why=$(printf '%s\n' "$err" | sed -n 's/^crew: resume: //p' | tail -1 | cut -c1-600)
  lost_tell "the watch could not resume it: ${why:-$(printf '%s\n' "$err" | tail -1 | cut -c1-300)}"
}
# lost_taken: Orca saw the new worker take its brief after all, within HI_LOST_TAKEN seconds (default 30).
# In lost_ticket's own variables.
lost_taken() {
  local n i=0
  n=$(start_raw "$key" 2>/dev/null | jq -r '.dispatch // empty')
  [ -n "$n" ] && [ "$n" != "$d" ] || return 1
  until worker_show "$n" | jq -e '.ok == true and .result.stage == "input_accepted"' >/dev/null 2>&1; do
    [ "$i" -lt "${HI_LOST_TAKEN:-30}" ] || return 1
    i=$((i + 3)); sleep 3
  done
}
# lost_tell <what>: the one event of a loss, in lost_ticket's own variables.
lost_tell() {
  EV_CAUSE=${EV_CAUSE:-lost $d} event "$key" "$run" "$(printf '%s' "$t" | jq -r ".pr // ($WS_PATH)")" "its worker was lost ($d); $1" '' "lost $d" && : >"$c/told"
}

# lost_plugin: Orca's agent-view plugin dir, which `resume` gives a session it relaunches. Orca sets
# it for its own terminals only, so it is read from a session that runs in one.
lost_plugin() {
  local pid s h dir v
  [ -z "${ORCA_CLAUDE_AGENT_VIEW_PLUGIN_DIR:-}" ] || return 0
  while IFS="$TAB" read -r pid s h dir; do
    [ -n "$pid" ] && [ "$h" != - ] || continue
    v=$(proc_env "$pid" ORCA_CLAUDE_AGENT_VIEW_PLUGIN_DIR)
    [ -z "$v" ] || { export ORCA_CLAUDE_AGENT_VIEW_PLUGIN_DIR="$v"; return 0; }
  done <<EOT
$(live_sessions)
EOT
}

# lost_beside <workspace> [<pane>]: why a new worker may not start there with no person looking: a session still
# runs in it (in another pane than <pane>, when given), or that cannot be told. Nothing when it is empty.
lost_beside() {
  local ag pid s h dir real cwd
  ag=$(bash "$ORCA_SH" agents "$1" 2>/dev/null </dev/null) || { printf 'Orca did not say what runs in %s' "$1"; return 0; }
  ag=$(printf '%s\n' "$ag" | awk -F'\t' -v p="${2:-}" 'NF && $1 != p')
  [ -z "$ag" ] || { printf 'an agent still runs in %s, in another pane than its own' "$1"; return 0; }
  real=$(cd "$1" 2>/dev/null && pwd -P) || real=$1
  while IFS="$TAB" read -r pid s h dir; do
    [ -n "$pid" ] && { [ -z "${2:-}" ] || [ "$h" != "$2" ]; } || continue
    cwd=$(jq -r '.cwd // empty' "$dir/sessions/$pid.json" 2>/dev/null)
    case "$cwd/" in "$1/"*|"$real/"*) printf 'a Claude session still runs in %s (pid %s)' "$1" "$pid"; return 0 ;; esac
  done <<EOT
$(live_sessions)
EOT
}
