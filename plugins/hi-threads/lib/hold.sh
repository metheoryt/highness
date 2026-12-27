#!/usr/bin/env bash
# hold.sh — pause the autostarted workers of an account that crossed the person's reserve, and
# resume them once it is back under the line (highness#36). The start gate is lib/budget.sh; this
# is the same verdict for a worker that is already running.
#
#   hold.sh pass [<config dir>…]   what a watch runs each pass: mark the dirs given and every
#                                  account a worker used in the last hour, then resume
#   hold.sh mark [<config dir>]    budget.sh check; hold → write <dir>/highness-hold, go → remove it
#   hold.sh hook [--worker]        PreToolUse hook: stop this session's turn while its account holds
#   hold.sh resume                 type "continue" into every session the hook stopped whose
#                                  account no longer holds
#   hold.sh held                   the stopped sessions, TSV: workspace, session, config dir, since
#   hold.sh repoint <config dir>   the stopped sessions moved to that account: their markers follow,
#                                  then its budget is checked and they resume (cmd_repoint). Not those
#                                  of another organization: they did not move (account.sh same-org)
#   hold.sh drop <workspace> [<dir>]   the session stopped there is gone for good: forget it, its marker
#                                  kept in <dir> when named
#   hold.sh back <dir>             it was not gone after all: the markers kept there again, but where the
#                                  session of that workspace was stopped since
#   hold.sh vacant <config dir> [now|look|dry|back]  exit 0 when the place of the one that goes on with an unknown
#                                  figure (claim_one) is free, and keep it for a worker about to start
#
# Who is a worker. `--worker` says so: wt.sh dispatch --pretool puts `hold.sh hook --worker` in
# the session's own --settings, so it reaches the autostarted session and nothing else — not a
# session the person resumes there by hand. Without it (the hi-crew plugin's hook, in every
# session) only a hi-crew record with autostart: true for the session's project dir counts.
#
# Whose flag. Line 1 of <dir>/highness-hold says why; line 2, `config_dir<TAB><dir>`, names the
# account it was written for. A new Orca profile home can get a copy of another config dir's flag,
# fresh mtime and all, so a flag that names another dir is removed and holds no one (highness#255).
#
# How it stops. The hook answers {"continue": false}: Claude Code denies that one tool call and
# ends the turn; the session stays open and idle, the work in its tree as it was. Typing into it
# later continues the task (measured on Claude Code 2.1.325). The hook leaves a marker per
# workspace in $STATE/held; resume reads only those, so a session idle for any other reason (an
# open ask) is never typed into.
#
# The hook never reaches the network: it reads the flag a watch pass writes. No flag, or one older
# than HI_HOLD_MAX_AGE_MIN (default 30: the watch stopped writing it), lets the call run, as does
# any error of its own.
#
# A figure nobody can read stops all workers of the account but one (one_goes), unless crew.budget.on_unknown is "hold".
#
# State: ${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/held, log hold.log and
# unknown/ (the one that goes on, a file per account) beside it. Fixtures: HI_ORCA (the orca CLI), HI_WT_SH (wt.sh). bash 3.2, BSD tools.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
HELD="$STATE/held"
CREW="$STATE/crew"
WT_SH="${HI_WT_SH:-$HERE/wt.sh}"
. "$HERE/screen.sh"   # screen_waits: the question on a worker's pane
. "$HERE/hi-lib.sh"   # timed
. "$HERE/ws.sh"   # WS_PATH: a record's `workspace` as a path, either form it is recorded in
MAXAGE="${HI_HOLD_MAX_AGE_MIN:-30}"
case "$MAXAGE" in ''|*[!0-9]*) MAXAGE=30 ;; esac

dir_of() { local d=${1:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}}; printf '%s' "${d%/}"; }
log() { mkdir -p "$STATE" 2>/dev/null && printf '%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >>"$STATE/hold.log" 2>/dev/null; :; }

TAB="$(printf '\t')"

# own <dir>: the flag in it was written for it. An older highness writes line 1 alone, which names
# the dir too: `… on <dir>; hold` or `… on <dir> […]; hold`.
own() {
  local why='' dir=''
  { IFS= read -r why; IFS= read -r dir; } <"$1/highness-hold" 2>/dev/null
  case "$dir" in "config_dir$TAB"*) [ "${dir#*"$TAB"}" -ef "$1" ]; return ;; esac
  case "$why" in *" on $1;"*|*" on $1 "*) return 0 ;; esac
  return 1
}

drop_foreign() { # <dir>
  local f="$1/highness-hold"
  [ -f "$f" ] && ! own "$1" || return 0
  log "foreign	$1	$(head -1 "$f" 2>/dev/null)"; rm -f "$f"
}

# held <dir>: the dir's own flag is there and fresh. A foreign or stale one goes as it is read.
held() {
  local f="$1/highness-hold"
  drop_foreign "$1"
  [ -f "$f" ] || return 1
  [ -n "$(find "$f" -mmin +"$MAXAGE" 2>/dev/null)" ] || return 0
  log "clear	$1	stale: not written for over $MAXAGE minutes"; rm -f "$f"; return 1
}

# mark_check <dir>: budget.sh check, cut off after HI_HOLD_CHECK_LIMIT seconds (default 500: a check that
# has a turn refresh the figures takes up to 150, after others that do the same on that account). Cut off, the usage is unknown, so the flag is still
# written: one no longer written goes stale and stops nobody.
mark_check() {
  local rc one=''
  timed "${HI_HOLD_CHECK_LIMIT:-500}" bash "$HERE/budget.sh" check "$1" 2>&1 </dev/null; rc=$?
  [ "$rc" -eq 124 ] || return "$rc"
  if [ "$(bash "$HERE/config.sh" get --user .crew.budget.on_unknown 2>/dev/null)" = go ]; then
    printf 'usage unknown on %s (the check did not end); go (crew.budget.on_unknown)\n' "$1"; return 0
  fi
  [ "$(bash "$HERE/config.sh" get --user .crew.budget.on_unknown 2>/dev/null)" = hold ] || one=', one worker goes on'
  printf 'usage unknown on %s (the check did not end); hold%s\n' "$1" "$one"; return 1
}

# one_goes <dir>: its flag holds on an unknown figure alone, which stops nothing by itself: one worker goes on
# (highness#604). Not when the person set crew.budget.on_unknown to "hold".
one_goes() {
  local why=''
  { IFS= read -r why; } <"$1/highness-hold" 2>/dev/null
  case "$why" in 'usage unknown on '*'; hold, one worker goes on') return 0 ;; esac
  return 1
}

# claim_one <dir> <workspace>: that worker is the one. The first to ask gets the place and keeps it with every tool
# call; silent for MAXAGE minutes (it ended, or waits for a person), it loses the place to the next one. Two that take
# it over at the same moment both go on for one call: at the next, the place names one of them.
claim_file() { printf '%s/unknown/%s' "$STATE" "$(printf '%s' "$1" | cksum | cut -d' ' -f1)"; }
claim_one() {
  local f was=''
  f=$(claim_file "$1"); mkdir -p "$STATE/unknown" 2>/dev/null || return 1
  { IFS= read -r was; } <"$f" 2>/dev/null
  if [ -n "$was" ] && [ "$was" != "$2" ] && [ -z "$(find "$f" -mmin +"$MAXAGE" 2>/dev/null)" ]; then return 1; fi
  [ "$was" = "$2" ] || rm -f "$f"
  if [ "$was" = "$2" ]; then touch "$f"; else (set -C; printf '%s\n' "$2" >"$f") 2>/dev/null; fi
}
unclaim() { rm -f "$(claim_file "$1")"; }
# vacant <dir> [now|look|dry|back]: exit 0 when nobody has gone on there for MAXAGE minutes, so a worker may be started; the
# place is then kept, with no name, for the first to ask. A paused worker gets it first: with one, twice as long. now:
# whoever had it is known to be gone. look, dry: only says; the time runs from the first look, dry writes nothing.
# back: the start it was kept for did not come about.
vacant() {
  local f age=$MAXAGE
  f=$(claim_file "$1"); mkdir -p "$STATE/unknown" 2>/dev/null || return 1
  if [ "${2:-}" = back ]; then [ -s "$f" ] || touch -t 200001010000 "$f"; return 0; fi
  # A queue's job never takes it.
  ! cat "$HELD"/*.json 2>/dev/null | jq -e -n --arg d "$1" 'any(inputs; .config_dir == $d and .via != "job")' >/dev/null 2>&1 || age=$((MAXAGE * 2))
  if [ "${2:-}" != now ]; then
    [ -e "$f" ] || { [ "${2:-}" = dry ] || : >"$f"; return 1; }
    [ -n "$(find "$f" -mmin +"$age" 2>/dev/null)" ] || return 1
  fi
  case "${2:-}" in look|dry) ;; *) : >"$f" ;; esac
}

cmd_mark() {
  local d r tmp
  d=$(dir_of "${1:-}")
  if r=$(mark_check "$d"); then
    drop_foreign "$d"
    if [ -f "$d/highness-hold" ]; then rm -f "$d/highness-hold"; log "clear	$d	$r"; fi
    unclaim "$d"
    printf '%s\n' "$r"; return 0
  fi
  [ -d "$d" ] || { printf '%s\n' "$r"; return 1; }
  drop_foreign "$d"
  tmp="$d/highness-hold.tmp.$$"
  [ -f "$d/highness-hold" ] || log "hold	$d	$r"
  printf '%s\nconfig_dir\t%s\n' "$(printf '%s\n' "$r" | tail -1)" "$d" >"$tmp" && mv "$tmp" "$d/highness-hold" || rm -f "$tmp"
  # From here the half hour runs in which nobody asks for the place (vacant).
  if one_goes "$d"; then [ -e "$(claim_file "$d")" ] || vacant "$d" now; else unclaim "$d"; fi
  printf '%s\n' "$r"; return 1
}

# key_for <project dir>: the hi-crew key autostarted into it, else exit 1.
key_for() {
  local k
  command -v jq >/dev/null 2>&1 || return 1
  k=$(bash "$HERE/crew.sh" list --last 2>/dev/null \
    | jq -r --arg p "$1" 'select(.autostart == true and ('"$WS_PATH"') == $p) | .key' 2>/dev/null | sed -n 1p)
  [ -n "$k" ] && printf '%s\n' "$k"
}

cmd_hook() {
  local worker='' d pd in sid key='' via
  [ "${1:-}" = --worker ] && worker=1
  d=$(dir_of)
  # A worker names its account for the passes to check (accounts/, the last hour's count).
  if [ -n "$worker" ]; then
    mkdir -p "$STATE/accounts" 2>/dev/null && printf '%s\n' "$d" >"$STATE/accounts/$(printf '%s' "$d" | cksum | cut -d' ' -f1)" 2>/dev/null
  fi
  held "$d" || return 0
  in=$(cat 2>/dev/null) || in=''
  pd=${CLAUDE_PROJECT_DIR:-}
  [ -n "$pd" ] || pd=$(printf '%s' "$in" | jq -r '.cwd // empty' 2>/dev/null) || pd=''
  [ -n "$pd" ] || pd=$PWD
  pd=$(cd "$pd" 2>/dev/null && pwd -P) || return 0
  if [ -z "$worker" ]; then key=$(key_for "$pd") || return 0; fi
  # A queued job (lib/jobs.sh sets HI_JOB): its marker tells the job it was held, and the queue
  # starts it again; resume never types into it (a headless run has no session to continue).
  via=wt; [ -n "$worker" ] || via=crew
  if [ -n "$worker" ] && [ -n "${HI_JOB:-}" ]; then via=job; key=$HI_JOB; fi
  [ "$via" = job ] || ! one_goes "$d" || ! claim_one "$d" "$pd" || return 0
  sid=$(printf '%s' "$in" | jq -r '.session_id // empty' 2>/dev/null) || sid=''
  mkdir -p "$HELD" 2>/dev/null || return 0
  jq -cn --arg w "$pd" --arg s "$sid" --arg d "$d" --arg k "$key" --arg r "$(head -1 "$d/highness-hold" 2>/dev/null)" \
    --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg via "$via" \
    '{workspace: $w, session: $s, config_dir: $d, key: $k, via: $via, since: $t, reason: $r}' \
    >"$HELD/$(printf '%s' "$pd" | cksum | cut -d' ' -f1).json" 2>/dev/null || return 0
  log "stopped	$pd	${sid:-no session id}"
  jq -cn --arg r "$(head -1 "$d/highness-hold" 2>/dev/null)" '{
    continue: false,
    stopReason: ("Paused by the plan budget (hi-crew): " + $r + ". The watch resumes this session when the account is back under its line."),
    hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
      permissionDecisionReason: "Paused by the plan budget: the account is over the reserve its owner keeps for their own sessions. Stop here; you will be told to continue."}}'
}

# The last thing in a paused worker's chat is the denial and its "stop here": told only to
# continue, workers answered that they were paused and sat idle (highness#255). So the text calls
# that denial off by name and asks for the denied call.
RESUME_TEXT='The pause is over: the plan budget is back under its line, and the "Paused by the plan budget" denial no longer applies. Run the tool call it denied again now, then carry on with the task from there; nothing was lost. Do not wait, and do not answer that you are paused: if the account goes over its line again, your next tool call is stopped for you.'

# resume_wt <marker json>: type into the session through wt.sh dispatch (a live idle session gets
# it; one that has exited is resumed, with the hook again).
resume_wt() {
  local w s d brief rc=0
  w=$(printf '%s' "$1" | jq -r .workspace); s=$(printf '%s' "$1" | jq -r '.session // ""'); d=$(printf '%s' "$1" | jq -r .config_dir)
  [ -d "$w" ] || return 2
  brief=$(mktemp "${TMPDIR:-/tmp}/hi-hold.XXXXXX") || return 1
  printf '%s\n' "$RESUME_TEXT" >"$brief"
  bash "$WT_SH" dispatch "$w" --brief "$brief" ${s:+--resume "$s"} --config-dir "$d" \
    --pretool "bash $(printf '%q' "$HERE/hold.sh") hook --worker" >/dev/null 2>&1 </dev/null || rc=$?
  rm -f "$brief"
  # 5: typed, but its taking was not seen — a second send could submit it twice
  case "$rc" in 0|5) return 0 ;; *) return 1 ;; esac
}

# resume_crew <marker json>: a hi-crew worker gets it through its dispatch, sent from its Run's
# coordinator terminal (crew.sh event's way). Exit 3: Orca began a new round with it and did not see
# the worker's turn start, so it may be lost to a dialog; the coordinator is told
# (highness#613). When not even they can be, the marker stays: a second "continue" costs less than silence.
resume_crew() {
  local k f dis run handle out st pane
  k=$(printf '%s' "$1" | jq -r .key)
  f=$(bash "$HERE/crew.sh" get "$k" 2>/dev/null) || return 2
  dis=$(printf '%s' "$f" | jq -r '.dispatch // empty'); run=$(printf '%s' "$f" | jq -r '.run // empty')
  handle=$(cat "$CREW/handles/$run" 2>/dev/null) || handle=''
  [ -n "$dis" ] && [ -n "$handle" ] || return 1
  # On a question only the person may answer, the text could be lost or answer it: the next pass.
  pane=$("${HI_ORCA:-orca}" orchestration worker-show --dispatch "$dis" --json 2>/dev/null </dev/null | jq -r '.result.terminal? // empty | strings' 2>/dev/null) || pane=''
  [ -z "$pane" ] || ! screen_waits "${HI_ORCA:-orca}" "$pane" >/dev/null || return 1
  out=$("${HI_ORCA:-orca}" orchestration send --to "dispatch:$dis" --from "$handle" --type status \
    --subject "$k: plan budget back under its line" --body "$RESUME_TEXT" --json 2>/dev/null </dev/null) || st=1
  # Only a new round's receipt has a state (events.sh ev_send).
  case "$(printf '%s' "$out" | jq -r '.result.state? // ""' 2>/dev/null)" in
    ''|ready) return "${st:-0}" ;;
    failed) return 1 ;;
  esac
  # In a Run the watch holds itself no session reads its mail (pass.sh).
  bash "$HERE/crew.sh" stand "$k" "the plan's budget is back and its worker was told to continue, but Orca did not see its turn start: a dialog on its pane may have taken the text" >/dev/null 2>&1 </dev/null && return 3
  "${HI_ORCA:-orca}" orchestration send --to "run:$run" --from "$handle" --type status \
    --subject "$k: told to continue, not seen to" \
    --body "hi-crew budget pause: the plan's budget is back and $k's worker was told to continue, but Orca did not see its turn start: a dialog on its pane may have taken the text. Look at the worker; tell it to continue only when it sits idle." \
    --json >/dev/null 2>&1 </dev/null || return 1
  return 3
}

# resume_lock <marker>: this process resumes that session. Exit 1 while another does, however long it takes:
# it hangs in the middle of typing, and a second one would type it twice.
resume_lock() {
  local l="$1.lock" p
  if ! mkdir "$l" 2>/dev/null; then
    p=$(cat "$l/pid" 2>/dev/null) || p=''
    if [ -n "$p" ]; then case "$(ps -ww -p "$p" -o args= 2>/dev/null)" in *hold.sh*) return 1 ;; esac
    else [ -n "$(find "$l" -maxdepth 0 -mmin +1 2>/dev/null)" ] || return 1; fi
    rm -rf "$l"; mkdir "$l" 2>/dev/null || return 1
  fi
  printf '%s\n' "$$" >"$l/pid"
}

cmd_resume() {
  local m
  command -v jq >/dev/null 2>&1 || return 0
  for m in "$HELD"/*.json; do
    # The accounts with room, asked once for all who wait (place.sh).
    [ ! -f "$m" ] || [ -n "${HI_ROOMS+x}" ] || { HI_ROOMS=$(bash "$HERE/budget.sh" rooms 2>/dev/null </dev/null); export HI_ROOMS; }
    [ -f "$m" ] && resume_lock "$m" || continue
    # Another pass may have resumed it before the lock.
    [ ! -f "$m" ] || resume_one "$m"
    rm -rf "$m.lock"
  done
  return 0
}

# resume_one <marker>: its lock held. The marker goes only while it is of the pause that was read: the
# session may have been stopped again since. `repoint` may have moved it to another account meanwhile.
resume_one() {
  local m=$1 j d via rc w f was
  j=$(cat "$m"); d=$(printf '%s' "$j" | jq -r '.config_dir // empty' 2>/dev/null) || return 0
  [ -n "$d" ] || { rm -f "$m"; return 0; }
  w=$(printf '%s' "$j" | jq -r '.workspace // empty')
  via=$(printf '%s' "$j" | jq -r '.via // "wt"')
  [ "$via" != job ] || return 0  # the queue's job clears it; the queue restarts the job
  # One that cannot be resumed leaves the place as it was, its age too: it must not keep others from it.
  f=$(claim_file "$d"); was="$f.$(basename "$m" .json)"; rm -f "$was"
  if held "$d"; then
    [ ! -f "$f" ] || cp -p "$f" "$was"
    if ! { one_goes "$d" && claim_one "$d" "$w"; }; then
      rm -f "$was"
      # It waits for room here: another account may have some (place.sh). Its marker goes with the move.
      if [ "$via" = crew ] && bash "$HERE/crew.sh" elsewhere "$(printf '%s' "$j" | jq -r .key)" "$d" >/dev/null 2>&1 </dev/null; then
        rm -f "$m"; log "moved	$w"; printf 'moved\t%s\n' "$w"
      fi
      return 0
    fi
  fi
  rc=0
  if [ "$via" = crew ]; then resume_crew "$j" || rc=$?; else resume_wt "$j" || rc=$?; fi
  [ "$(jq -c 'del(.config_dir)' "$m" 2>/dev/null)" = "$(printf '%s' "$j" | jq -c 'del(.config_dir)')" ] || { log "resumed-before	$(printf '%s' "$j" | jq -r .workspace)	stopped again since, or gone"; return 0; }
  case "$rc" in 0|3) rm -f "$was" ;; *) if [ -f "$was" ]; then mv "$was" "$f"; else rm -f "$f"; fi ;; esac
  case "$rc" in
    0) rm -f "$m"; log "resumed	$(printf '%s' "$j" | jq -r .workspace)"; printf 'resumed\t%s\n' "$(printf '%s' "$j" | jq -r .workspace)" ;;
    3) rm -f "$m"; log "resume-unseen	$(printf '%s' "$j" | jq -r .workspace)" ;;
    2) rm -f "$m"; log "gone	$(printf '%s' "$j" | jq -r .workspace)" ;;
    *) log "resume-failed	$(printf '%s' "$j" | jq -r .workspace)	kept for the next pass" ;;
  esac
}

# repoint <config dir>: after the sessions moved to another account (/hi-crew:account), every
# stopped session waits on that account now: rewrite the markers to it, check its budget, and
# resume what it allows. Without this a marker keeps the old account, so the resume waits for the
# old account's window, and a relaunch would go back to it (highness#106).
cmd_repoint() {
  local d m tmp
  [ $# -eq 1 ] && [ -d "$1" ] || { printf 'usage: hold.sh repoint <config dir>\n' >&2; return 2; }
  command -v jq >/dev/null 2>&1 || return 0
  d=$(dir_of "$1")
  for m in "$HELD"/*.json; do
    [ -f "$m" ] || continue
    tmp="$m.tmp.$$"
    # One the watch placed on its account (place.sh) was not moved with the others.
    [ "$(jq -r .via "$m" 2>/dev/null)" != crew ] || [ "$(bash "$HERE/crew.sh" get "$(jq -r .key "$m")" 2>/dev/null </dev/null | jq -r '.account // ""')" != "$(jq -r .config_dir "$m")" ] || continue
    # A resume there would reopen the chat under another organization (highness#544).
    bash "$HERE/account.sh" same-org "$(jq -r '.config_dir // empty' "$m" 2>/dev/null)" "$d" 2>/dev/null </dev/null || continue
    jq --arg d "$d" '.config_dir = $d' "$m" >"$tmp" 2>/dev/null && mv "$tmp" "$m" || rm -f "$tmp"
  done
  log "repoint	$d"
  cmd_mark "$d" >/dev/null || :
  cmd_resume
}

cmd_drop() {
  local m w
  [ $# -ge 1 ] && [ $# -le 2 ] && [ -n "$1" ] || { printf 'usage: hold.sh drop <workspace> [<dir>]\n' >&2; return 2; }
  for m in "$HELD"/*.json; do
    [ -f "$m" ] && w=$(jq -r '.workspace // empty' "$m" 2>/dev/null) || continue
    [ "$w" = "$1" ] || [ "$w" -ef "$1" ] || continue
    [ -z "${2:-}" ] || cp "$m" "$2/" 2>/dev/null || return 1
    rm -f "$m"; log "dropped	$w"
  done
  return 0
}

cmd_back() {
  local m
  [ $# -eq 1 ] && [ -d "$1" ] || { printf 'usage: hold.sh back <dir>\n' >&2; return 2; }
  for m in "$1"/*.json; do
    [ -f "$m" ] && [ ! -e "$HELD/${m##*/}" ] || continue
    mv "$m" "$HELD/" && log "back	$(jq -r '.workspace // empty' "$HELD/${m##*/}" 2>/dev/null)"
  done
  return 0
}

cmd_held() {
  local m
  for m in "$HELD"/*.json; do
    [ -f "$m" ] || continue
    jq -r '[.workspace, .session, .config_dir, .since] | @tsv' "$m" 2>/dev/null
  done
  return 0
}

# pass: the dirs given, every account a worker ran a tool on in the last hour (the hook's
# accounts/), and every account a stopped session waits on — each checked once. Only those: an
# account nothing runs on is not asked (a stale token there would cost a refresh each pass). So
# the flag of an account that went idle is never cleared by a check: reading the flag of every
# config dir Orca uses, and of ~/.claude, drops a stale or foreign one, with no budget asked.
cmd_pass() {
  local d f
  {
    for d in "$@"; do printf '%s\n' "$(dir_of "$d")"; done
    find "$STATE/accounts" -type f -mmin -60 2>/dev/null | while IFS= read -r f; do head -1 "$f"; done
    cmd_held | cut -f3
  } | awk 'NF && !seen[$0]++' | { while IFS= read -r d; do cmd_mark "$d" >/dev/null & done; wait; }
  { printf '%s\n' "$HOME/.claude"; bash "$HERE/setup.sh" config-dirs 2>/dev/null; } \
    | while IFS= read -r d; do held "$d" || :; done
  cmd_resume
}

sub=${1:-}; [ $# -gt 0 ] && shift
case "$sub" in
  pass) cmd_pass "$@" ;;
  mark) cmd_mark "$@" ;;
  hook) cmd_hook "$@"; exit 0 ;;
  resume) cmd_resume ;;
  held) cmd_held ;;
  repoint) cmd_repoint "$@" ;;
  drop) cmd_drop "$@" ;;
  back) cmd_back "$@" ;;
  vacant) vacant "$(dir_of "${1:-}")" "${2:-}" ;;
  *) printf 'usage: hold.sh pass|mark|hook|resume|held|repoint <config dir>|drop <workspace> [<dir>]|back <dir>|vacant <config dir> [now|look|dry|back]\n' >&2; exit 2 ;;
esac
