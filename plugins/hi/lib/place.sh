# place.sh — sourced by crew.sh: on which Claude account an unattended worker runs (highness#604).
#
# Orca starts an agent on the account selected in it, and one selected account can be spent while another has
# room. So the watch's pass picks the account of each worker it starts or brings back: one with room under the
# person's line (budget.sh rooms), the one whose week resets first. It never selects an account in Orca and never
# touches a session that is not a worker it started. HI_WORKER_ACCOUNT carries the choice, a config dir: as_account
# (crew.sh) answers with it, so trust, the hi-crew check and the organization are those of that account.
#
#   - Within one organization a worker's chat goes along (`resume --move`). To an account of another, a new
#     worker starts on the same branch (replace.sh), and only when the person's own file allows that account for
#     the repository: `repos.<owner/repo>.crew.accounts`, emails or organization ids. No list: its own organization.
#   - Orca's `worker-start` knows no account, so the pane is opened here, its Claude started on that account, and
#     the Dispatch given to it with `--terminal` (measured on Orca 1.4.324). The permission mode is the one the
#     person set in Orca; where it cannot be read, nothing is placed and Orca starts its workers as ever.
#   - `account` in the ticket's facts is that config dir, while it is not the selected account: the budget pause
#     looks there, a later resume goes back there, and /hi-crew:account leaves that worker alone.
#
#   crew.sh elsewhere <KEY> [<config dir it stands on>]   a worker of autostart that waits for room goes on on another
#                       account. Exit 0 done, 1 nowhere to go or not now, with nothing stopped

# place_off: HI_WORKER_ACCOUNT is an account other than the one selected in Orca.
place_off() {
  local s
  [ -n "${HI_WORKER_ACCOUNT:-}" ] || return 1
  s=${HI_ACCOUNT:-$(HI_WORKER_ACCOUNT=''; as_account 2>/dev/null)} || s=''
  [ -z "$s" ] || [ ! "$HI_WORKER_ACCOUNT" -ef "$s" ]
}

# place_rooms: budget.sh rooms, read once by a pass (HI_ROOMS); nothing with one account.
place_rooms() {
  [ -n "${HI_ROOMS+x}" ] || HI_ROOMS=$(bash "$HERE/budget.sh" rooms 2>/dev/null </dev/null) || :
  export HI_ROOMS
}

# place_pick <its organization, or ''> <repo dir> [own] [<config dir not to take>]: the config dir of the first account
# with room it may run on, where hi-crew is on (without its hooks nothing pauses it, highness#347); `own`: one of its own organization first, since its chat goes there with it. Exit 1: none.
place_pick() {
  local allowed dir name org rest round
  place_rooms
  [ -n "$HI_ROOMS" ] || return 1
  # The person's own file alone: a list a repo commits would let it choose who reads its chats.
  # A repository that cannot be found has no list.
  allowed=$([ -n "$2" ] && cd "$2" 2>/dev/null && bash "$CONFIG" list --personal '.crew.accounts' 2>/dev/null) || allowed=''
  for round in ${3:+own} any; do
    while IFS="$TAB" read -r dir name org rest; do
      [ -n "$dir" ] && [ -d "$dir" ] || continue
      [ -z "${4:-}" ] || [ ! "$dir" -ef "$4" ] || continue
      if [ -z "$1" ] || [ "$org" != "$1" ]; then
        [ "$round" = any ] && printf '%s\n' "$allowed" | grep -ixF -e "$name" -e "$org" >/dev/null || continue
      fi
      [ -z "$2" ] || (HI_WORKER_ACCOUNT=$dir; cmd_loads "path:$2" --agent claude) >/dev/null 2>&1 </dev/null || continue
      printf '%s\n' "$dir"; return 0
    done <<EOT
$HI_ROOMS
EOT
  done
  return 1
}
place_name() { printf '%s\n' "$HI_ROOMS" | awk -F'\t' -v d="$1" '$1 == d { print $2 }'; }

# place_prefix <config dir>: what makes Orca's shell start claude on that account. ~/.claude is never named: set to
# it, CLAUDE_CONFIG_DIR makes Claude read another global config (highness-91).
place_prefix() {
  if [ "$1" -ef "$HOME/.claude" ]; then printf 'ORCA_CLAUDE_PROFILE_POINTER=/dev/null '
  else printf 'CLAUDE_CONFIG_DIR=%s ' "$(q "$1")"; fi
}

# place_args: the arguments Orca itself would start a Claude worker with, from the person's settings in it (its
# profile-state.db, read-only; HI_ORCA_SETTINGS, a JSON file, instead). Exit 1: not known, or a command of their own.
place_args() {
  local d s=''
  if [ -n "${HI_ORCA_SETTINGS:-}" ]; then s=$(cat "$HI_ORCA_SETTINGS" 2>/dev/null)
  else
    for d in "${XDG_CONFIG_HOME:-$HOME/.config}/orca" "$HOME/Library/Application Support/orca"; do
      [ -f "$d/profiles/local-default/profile-state.db" ] || continue
      s=$(python3 -I -c 'import sqlite3, sys
con = sqlite3.connect("file:" + sys.argv[1] + "?mode=ro", uri=True)
print(con.execute("select payload from profile_state_documents where domain = ?", ("settings",)).fetchone()[0])' \
        "$d/profiles/local-default/profile-state.db" 2>/dev/null)
      break
    done
  fi
  printf '%s' "$s" | jq -er 'select((.agentCmdOverrides.claude // "") == "")
    | select((.agentPermissionOverrides.claude // .agentPermissionDefault) == "full-access")
    | ["--dangerously-skip-permissions", (.agentDefaultArgs.claude // "" | select(. != ""))] | join(" ")' 2>/dev/null
}

# place_refused <why>: Orca was asked nothing, in the shape its refusals have (start_refused reads it).
place_refused() {
  OC_ERR='' OC_OUT=$(jq -cn --arg m "$1" '{ok: false, error: {code: "not_placed", message: $m}}')
  return 1
}

# place_start <worker-start args…>: opens a pane in the workspace those name, with Claude on HI_WORKER_ACCOUNT, and sets PLACED to
# the same arguments for that pane, and PLACED_PANE. Exit 1, the pane closed again, with OC_OUT saying why.
place_start() {
  local ws='' agent='' model='' effort='' line args av=${ORCA_CLAUDE_AGENT_VIEW_PLUGIN_DIR:-} i=0 k why=''
  PLACED=() PLACED_PANE=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --terminal) return 2 ;;   # a pane is there already
      --keep-open) shift; continue ;;
      --worktree) case "$2" in path:*) ws=${2#path:} ;; esac ;;
      --agent) agent=$2 ;;
      --model) model=$2 ;;
      --effort) effort=$2 ;;
      *) PLACED+=("$1" "$2") ;;
    esac
    shift 2
  done
  [ "$agent" = claude ] || { place_refused "only a Claude worker can be placed on an account, not $agent"; return 1; }
  [ -d "$ws" ] || { place_refused 'a worker is placed on an account only in a workspace that is there'; return 1; }
  args=$(place_args) || { place_refused "Orca's permission setting for Claude could not be read"; return 1; }
  line="$(place_prefix "$HI_WORKER_ACCOUNT")claude $args"
  [ -z "$av" ] || [ ! -d "$av" ] || line="$line --plugin-dir $(q "$av")"
  [ -z "$model" ] || line="$line --model $(q "$model")"
  [ -z "$effort" ] || line="$line --effort $(q "$effort")"
  PLACED_PANE=$("$(orca_cmd)" terminal create --worktree "path:$ws" --keep-open --title "$(basename "$ws")" --command "$line" --json 2>/dev/null </dev/null \
    | jq -r 'select(.ok == true) | .result.terminal.handle // .result.handle // empty' 2>/dev/null) || PLACED_PANE=''
  [ -n "$PLACED_PANE" ] || { place_refused 'Orca opened no terminal for it'; return 1; }
  # On that account for certain, and past every question: only a person may answer one.
  until live_sessions | { h=''; while IFS="$TAB" read -r _ _ k av; do [ "$k" != "$PLACED_PANE" ] || h=$av; done; [ -n "$h" ] && [ "$h" -ef "$HI_WORKER_ACCOUNT" ]; }; do
    if k=$(screen_waits "$(orca_cmd)" "$PLACED_PANE"); then why="its pane waited on $(screen_say "$k")"; break; fi
    i=$((i + 1))
    [ "$i" -le "${HI_RESUME_START_WAIT:-90}" ] || { why="Claude was not seen running on $HI_WORKER_ACCOUNT"; break; }
    sleep 1
  done
  if [ -z "$why" ]; then
    "$(orca_cmd)" terminal wait --terminal "$PLACED_PANE" --for tui-idle --timeout-ms 30000 --json >/dev/null 2>&1 </dev/null
    ! k=$(screen_settled "$(orca_cmd)" "$PLACED_PANE") || why="its pane waited on $(screen_say "$k")"
  fi
  [ -n "$why" ] || { PLACED+=(--terminal "$PLACED_PANE"); return 0; }
  place_close; place_refused "$why"
}
place_close() { "$(orca_cmd)" terminal close --terminal "$PLACED_PANE" --json >/dev/null 2>&1 </dev/null; }

# place_fact <KEY> <facts json>: those facts, with the account the worker gets now; the same when it is the selected
# one and no other was recorded.
place_fact() {
  if place_off; then printf '%s' "$2" | jq -c --arg a "$HI_WORKER_ACCOUNT" '. + {account: $a}'
  elif [ -n "$(start_raw "$1" 2>/dev/null | jq -r '.account // empty')" ]; then printf '%s' "$2" | jq -c '. + {account: ""}'
  else printf '%s' "$2"; fi
}

# place_live <facts>: the config dir its session runs on now, whatever is recorded: the person may have moved it, or
# selected another account since. Exit 1: no session of it is seen.
place_live() {
  local row
  row=$(worker_pane "$(printf '%s' "$1" | jq -r "$WS_PATH")" "$(printf '%s' "$1" | jq -r '.dispatch // empty')") || return 1
  row=${row##*"$TAB"}; [ "$row" != - ] && [ -d "$row" ] && printf '%s\n' "$row"
}

# place_back <facts>: HI_WORKER_ACCOUNT for a resume nobody chose an account for: the one it was placed on, while that has
# room; else another it may run on; else that one all the same.
place_back() {
  local was to
  [ -z "${HI_WORKER_ACCOUNT:-}" ] || return 0
  was=$(printf '%s' "$1" | jq -r '.account // empty'); [ -n "$was" ] && [ -d "$was" ] || return 0
  # A worker that is replaced leaves it, so there only the room counts.
  if [ -z "${replace:-}" ] && to=$(place_live "$1"); then HI_WORKER_ACCOUNT=$to; export HI_WORKER_ACCOUNT; return 0; fi
  place_rooms
  if printf '%s\n' "$HI_ROOMS" | cut -f1 | grep -xF -e "$was" >/dev/null; then to=$was
  else to=$(place_pick "$(place_org "$1")" "$(printf '%s' "$1" | jq -r "$WS_PATH")" own) || to=$was; fi
  HI_WORKER_ACCOUNT=$to; export HI_WORKER_ACCOUNT
}
# place_org <facts>: the organization its chat belongs to.
place_org() { printf '%s' "$1" | jq -r '(.orgs // {})[.dispatch // ""] // ""'; }

# place_dirs: the accounts the open tickets' workers were placed on, one a line.
place_dirs() { cmd_list --last | jq -r '.account // empty' 2>/dev/null | sort -u; }

cmd_elsewhere() {
  need_jq
  [ $# -ge 1 ] || die 'usage: elsewhere <KEY> [<config dir>]'
  local key=$1 at=${2:-} f ws d to err rc run m now=${HI_NOW:-$(date +%s)}
  f=$(cmd_get --last "$key" 2>/dev/null </dev/null) || return 1
  # Never a worker a person started, nor one of another agent.
  printf '%s' "$f" | jq -e '.autostart == true and (.agent // "claude") == "claude"' >/dev/null || return 1
  ws=$(printf '%s' "$f" | jq -r "$WS_PATH"); d=$(worker_dispatch "$f") && [ -d "$ws" ] || return 1
  # One that reported, or that Orca calls lost, is not waiting for room.
  dispatch_live "$d" || return 1
  [ -n "$at" ] || at=$(place_live "$f") || at=''
  [ -n "$at" ] || at=$(printf '%s' "$f" | jq -r '.account // empty')
  [ -n "$at" ] || at=$(as_account)
  # Two accounts near their line would pass it to and fro: once an hour at most.
  printf '%s' "$f" | jq -e --argjson n "$now" '(.moved_at // "" | fromdateiso8601? // 0) < $n - 3600' >/dev/null || return 1
  # Nor one whose question is still open: its answer goes to the worker that asked. Unreadable is open.
  m=$(inbox "$(printf '%s' "$f" | jq -c '[.run]')") && [ -n "$m" ] && m=$(ask_open "$f" "$d" "$m") && [ -z "$m" ] || return 1
  # A new Dispatch needs the live terminal that holds its Run: without one it would be stopped and not started.
  run=$(printf '%s' "$f" | jq -r '.run // empty'); [ -n "$run" ] \
    && (unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID; as_coordinator "$run") >/dev/null || return 1
  # Asked before anything is stopped: a new worker, if it comes to that, could not be started without them.
  place_args >/dev/null || return 1
  place_rooms
  to=$(place_pick "$(place_org "$f")" "$ws" own "$at") || return 1
  HI_WORKER_ACCOUNT=$to; export HI_WORKER_ACCOUNT
  err=$(bash "$HERE/crew.sh" resume "$key" --move 2>&1 >/dev/null </dev/null); rc=$?
  case $rc in
    0|5) (cmd_record "$key" "{\"moved_at\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}") >/dev/null 2>&1
      EV_CAUSE=news event "$key" "$(printf '%s' "$f" | jq -r '.run // empty')" "$ws" \
        "its account had no room left, so the watch moved it to $(place_name "$to")$([ $rc -eq 0 ] || echo '; Orca did not see it take its brief: look at its pane')" '' "moved $d"
      return 0 ;;
  esac
  dispatch_live "$d" || EV_CAUSE="moved $d" event "$key" "$(printf '%s' "$f" | jq -r '.run // empty')" "$ws" \
    "the watch stopped it to move it to another account, and it did not start there: crew.sh resume $key runs it again ($(printf '%s\n' "$err" | sed -n 's/^crew: //p' | tail -1 | cut -c1-200))" '' "not moved $d"
  return 1
}
