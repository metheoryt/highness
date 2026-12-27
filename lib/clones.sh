#!/usr/bin/env bash
# clones.sh — the clones of a place of work are fresh when an agent reads them (highness#654).
#
#   clones.sh refresh    bring the clones of the cwd's place up to their trunks when 15 minutes have
#                        passed since the last time, and print what stayed old, in one line; nothing
#                        when all is current. For any agent, or a person.
#   clones.sh hook       the same as Claude Code's UserPromptSubmit hook (its JSON on stdin): what one
#                        session was told is not repeated to it, and a headless run is left alone
#   clones.sh pass <place>            one refresh; what `refresh` starts in the background
#   clones.sh one <work dir> <clone>  one clone of a pass
#
# The place is the umbrella above the cwd's main checkout, else that checkout alone, so a workspace
# refreshes the clones it was made from and never its own branch. Of an umbrella only the clones its
# repos.txt lists, inside its folder, are touched: another one there may be a copy a team rolls out
# from. A session in such a copy refreshes the listed ones.
#
# Only a clone on its trunk with no local work moves, by fast-forward: one with changes git tracks,
# commits of its own or another branch gets no fetch either. Untracked files do not hold a clone back,
# and git refuses to overwrite one, an ignored one included. The clone's git hooks do not run.
#
# The caller waits at most 30 seconds, counted from the start of the pass, which goes on without it:
# a fetch cut off half way would begin again next time, and leave its part on the disk. A clone whose
# trunk something else fetched in the last 10 minutes (a team's own start-up step, a timer) is not
# fetched again. A host that does not answer is not asked for its other clones, and is tried again
# after 3 minutes; the caller then waits 10 seconds, so a network that hangs does not hold each message for 30.
#
# `clones.refresh: false`, in the team's file or the person's own, turns it off.
# State: $state/clones/<cksum of the place>/: `result` (line 1: when the next refresh is due, when this
# one ended, the place; then <state> TAB <last good fetch> TAB <reason> TAB <clone>), `lock` and `told/<session id>`.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/clones"
EVERY=${HI_CLONES_EVERY:-900} WAIT=${HI_CLONES_WAIT:-30}
TAB=$(printf '\t') CR=$(printf '\r')
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

now() { date +%s; }

# cl_place: PLACE, and D its state dir. Exit 1 when there is nothing here to refresh.
cl_place() {
  local dir url
  PLACE=$(. "$HERE/threads-read.sh"; th_project "$PWD") && [ -n "$PLACE" ] || return 1
  # A repos.txt in a folder that is no checkout makes no umbrella: the repository is its own place.
  # Unless the file does list clones, `<dir> [<url>]`: one it leaves out may be one that must not move.
  if [ ! -d "$PLACE/.git" ]; then
    while read -r dir url _ || [ -n "$dir" ]; do
      dir=${dir%"$CR"}
      case "$dir" in ''|'#'*) ;; *) case "$url" in *[:/]*) return 1 ;; esac; [ ! -e "$PLACE/$dir/.git" ] && [ ! -e "$dir/.git" ] || return 1 ;; esac
    done <"$PLACE/repos.txt"
    PLACE=$(. "$HERE/threads-read.sh"; _repo "$PWD")
  fi 2>/dev/null
  if [ ! -d "$PLACE/.git" ]; then return 1; fi
  # A planted repos.txt must not name what is moved.
  [ ! -f "$PLACE/repos.txt" ] || [ -O "$PLACE/repos.txt" ] || return 1
  D="$STATE/$(printf '%s' "$PLACE" | cksum | tr ' ' -)"
}

# cl_due: whether the last result has run out, or is of another place or a clock since set back.
cl_due() {
  local next='' at='' place='' t
  [ ! -f "$D/result" ] || read -r next at place <"$D/result" 2>/dev/null
  case "$next$at" in ''|*[!0-9]*) return 0 ;; esac
  t=$(now)
  [ "$place" != "$PLACE" ] || [ "$t" -ge "$next" ] || [ "$t" -lt "$at" ]
}

# cl_running: a pass is under way; RAN is how many seconds it has run. A lock with no pid yet is one
# being taken; past a minute its pass died there.
cl_running() {
  local p at
  RAN=0
  p=$(cat "$D/lock/pid" 2>/dev/null) || p=''
  if [ -z "$p" ]; then [ -d "$D/lock" ] && [ -z "$(find "$D/lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; return; fi
  at=$(cat "$D/lock/at" 2>/dev/null)
  case "$p$at" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$p" 2>/dev/null || return 1
  RAN=$(($(now) - ${at:-0}))
  # One an hour old is no pass: its pid is another process's by now.
  [ "$RAN" -le 3600 ]
}

cl_refresh() { # [<session id>]
  local child t0 job
  cl_place || return 0
  RUNNING='' FAILED=''
  if cl_due; then
    [ "$WAIT" -le 10 ] || ! grep "^old$TAB[0-9]*${TAB}network$TAB" "$D/result" >/dev/null 2>&1 || WAIT=10
    # A process group of its own and no pipe of ours: it outlives the caller and holds nothing of it.
    set -m; bash "$HERE/clones.sh" pass "$PLACE" </dev/null >/dev/null 2>&1 & child=$!; set +m
    t0=$(now)
    while cl_due; do
      job=''; kill -0 "$child" 2>/dev/null && job=1
      if cl_running; then
        [ "$RAN" -lt "$WAIT" ] || { RUNNING=1; break; }
      elif [ -z "$job" ]; then
        break   # nobody is at it (a state dir that cannot be written): never a reason to wait
      fi
      [ $(($(now) - t0)) -lt "$WAIT" ] || { RUNNING=1; break; }
      sleep 0.2
    done
    # The pass ended with no result (a full disk): the last one no longer speaks for the clones.
    [ -n "$RUNNING" ] || [ ! -f "$D/result" ] || ! cl_due || FAILED=1
  fi
  cl_tell "${1:-}"
}

# cl_name <clone>: its name in the place, in plain characters only: the agent reads this.
cl_name() {
  local n=${1#"$PLACE"/}
  [ "$n" != "$PLACE" ] || n=${n##*/}
  printf '%s' "$n" | LC_ALL=C tr -c 'A-Za-z0-9._/-' '?' | cut -c1-80
}

cl_ago() { # <epoch>
  local s
  [ "${1:-0}" -gt 0 ] 2>/dev/null || { printf 'last refresh not known'; return; }
  s=$(($(now) - $1))
  if [ "$s" -lt 5400 ]; then printf 'last refreshed %s min ago' $((s / 60))
  elif [ "$s" -lt 172800 ]; then printf 'last refreshed %s h ago' $((s / 3600))
  else printf 'last refreshed %s days ago' $((s / 86400)); fi
}

# cl_tell [<session id>]: the line on what stayed old, unless that session has heard the same.
cl_tell() {
  local st last why p oldest='' old='' left='' key told='' umb='' text='' was='' wasleft='' leftkey=''
  case "${1:-}" in ''|*[!A-Za-z0-9_-]*) ;; *) told="$D/told/$1" ;; esac
  [ ! -f "$PLACE/repos.txt" ] || umb=1
  if [ -f "$D/result" ]; then
    while IFS="$TAB" read -r st last why p; do
      # A clone with no origin is as fresh as it gets, and has no last time.
      case "$st $last" in left*|'ok 0') ;; *) [ "${oldest:-$last}" -lt "$last" ] || oldest=$last ;; esac
      case "$st" in
        old) old="$old, $(cl_name "$p") ($(cl_ago "$last"))" ;;
        # One repository alone is where the person works: what holds it there is no news.
        left) [ -z "$umb" ] || left="$left, $(cl_name "$p") ($why)" ;;
      esac
    done < <(sed 1d "$D/result")
  fi
  [ -z "$RUNNING" ] || text=" They are still being refreshed in the background: until that ends their files may be behind the trunk (the oldest: $(cl_ago "$oldest"))."
  [ -z "$FAILED" ] || text=" The refresh failed: their files may be behind the trunk (the oldest: $(cl_ago "$oldest"))."
  [ -n "$RUNNING$FAILED" ] || [ -z "$old" ] || text=" Could not be refreshed, their files may be behind the trunk: ${old#, }. Say how old the code is when an answer rests on it."
  if [ -z "$text$left" ]; then
    [ -z "$told" ] || [ ! -f "$told" ] || rm -f "$told"
    return 0
  fi
  if [ -n "$told" ]; then
    # An age that has doubled since is news: a session lives for days.
    # So is another refresh that outlasts the wait, unless it is one more try at a network that is dead for all.
    if [ -n "$RUNNING" ]; then
      RUNNING=$(cat "$D/lock/at" 2>/dev/null)
      awk -F'\t' 'NR > 1 && $1 != "left" && $2 > 0 { if ($3 == "network") d = 1; else o = 1 } END { exit !(d && !o) }' \
        "$D/result" 2>/dev/null && RUNNING=''
    fi
    key="$RUNNING$FAILED|$(awk -F'\t' -v t="$(now)" 'NR > 1 { n = 0
      if ($2 > 0) for (h = (t - $2) / 3600; h >= 1; h /= 2) n++
      if ($1 == "old") printf "%s %s %s;", $3, $4, n }' "$D/result" 2>/dev/null)"
    leftkey=$left
    [ ! -f "$told" ] || { IFS= read -r was; IFS= read -r wasleft; } <"$told"
    [ "$was" != "$key" ] || text=''
    [ "$wasleft" != "$leftkey" ] || left=''
    mkdir -p "$D/told" 2>/dev/null && printf '%s\n%s\n' "$key" "$leftkey" >"$told" 2>/dev/null
  fi
  [ -z "$left" ] || text="$text Left as they are, for local work or no known trunk: ${left#, }."
  [ -n "$text" ] || return 0
  printf 'highness: the clones in %s that agents read.%s\n' "$PLACE" "$text"
}

cl_lock() {
  local was
  mkdir -p "$D" 2>/dev/null || return 1
  if ! mkdir "$D/lock" 2>/dev/null; then
    was=$(cat "$D/lock/pid" 2>/dev/null)
    ! cl_running || return 1
    # Of two that find it dead, one moves it away. The other may move the lock the first has taken
    # since: that one goes back.
    mv "$D/lock" "$D/dead.$$" 2>/dev/null || return 1
    [ "$(cat "$D/dead.$$/pid" 2>/dev/null)" = "$was" ] || { mv "$D/dead.$$" "$D/lock" 2>/dev/null; return 1; }
    rm -rf "$D/dead.$$"; mkdir "$D/lock" 2>/dev/null || return 1
  fi
  now >"$D/lock/at" && printf '%s\n' "$$" >"$D/lock/pid"
}

cl_off() { # a false in any file; the team's is read by name too, since a local file's true hides it
  local team
  team=$(bash "$HERE/config.sh" team 2>/dev/null | sed -n 1p)
  [ -n "$team" ] && jq -e '.clones.refresh == false' "$team" >/dev/null 2>&1 ||
    [ "$(bash "$HERE/config.sh" get .clones.refresh 2>/dev/null)" = false ] ||
    [ "$(bash "$HERE/config.sh" get --personal .clones.refresh 2>/dev/null)" = false ]
}

cl_pass() { # <place>
  local t next
  cd "$1" 2>/dev/null && cl_place && [ "$PLACE" = "$1" ] || return 0
  cl_lock || return 0
  W=''
  trap '[ -z "$W" ] || rm -rf "$W"; [ "$(cat "$D/lock/pid" 2>/dev/null)" != "$$" ] || rm -rf "$D/lock"' EXIT
  cl_due || return 0
  W=$(mktemp -d "${TMPDIR:-/tmp}/hi-clones.XXXXXX") || return 1
  : >"$W/rows"
  if ! cl_off; then
    [ ! -f "$D/result" ] || cp "$D/result" "$W/before"
    if [ -f "$PLACE/repos.txt" ]; then bash "$HERE/umbrella.sh" repos --paths 2>/dev/null
    else printf '%s\n' "$PLACE"; fi | while IFS= read -r p; do
      case "$p" in
        "$PLACE"|"$PLACE"/*) printf '%s\0' "$p" ;;
        *) printf 'left\t0\toutside this folder\t%s\n' "$p" >>"$W/rows" ;;
      esac
    done >"$W/list"
    # Nobody is there to answer a prompt.
    export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true SSH_ASKPASS_REQUIRE=never GCM_INTERACTIVE=never LC_ALL=C
    # xargs may run its command once on an empty list.
    [ ! -s "$W/list" ] || xargs -0 -n 1 -P 8 bash "$HERE/clones.sh" one "$W" <"$W/list" >>"$W/rows"
  fi
  t=$(now)
  next=$(awk -F'\t' -v t="$t" -v every="$EVERY" '
    BEGIN { n = t + every }
    $1 == "ok" && $2 > 0 && $2 + every < n { n = $2 + every }
    $1 == "old" && $3 == "network" { down = 1 }
    END { if (down && t + 180 < n) n = t + 180; print n }' "$W/rows")
  { printf '%s %s %s\n' "$next" "$t" "$PLACE"; sort -t "$TAB" -k4 "$W/rows"; } >"$D/result.$$" && mv -f "$D/result.$$" "$D/result"
  [ ! -d "$D/told" ] || find "$D/told" -type f -mtime +14 -exec rm -f {} + 2>/dev/null
}

# cl_fetched <clone> <trunk>: when the clone's last fetch, whoever ran it, brought its trunk. git
# empties FETCH_HEAD as a fetch starts, so one that failed or still runs has no line for it. Not told
# with a second remote, whose trunk has the same name.
cl_fetched() {
  local f="$1/.git/FETCH_HEAD"
  [ "$(git -C "$1" remote 2>/dev/null)" = origin ] && grep -F "branch '$2' of " "$f" >/dev/null 2>&1 || { echo 0; return; }
  stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0
}

NET='Could not resolve|emporary failure in name|nodename nor servname|[Nn]etwork is (unreachable|down)|No route to host|[Tt]imed out|[Cc]onnection (refused|reset|closed)|(Could not|Failed to) connect'

cl_one() { # <work dir> <clone>: prints its row
  local w=$1 last why='' trunk seen host down out rc pre f g
  CLONE=$2   # not a local: timed has names of its own, and g runs under it
  . "$HERE/hi-lib.sh"
  row() { printf '%s\t%s\t%s\t%s\n' "$1" "${last:-0}" "$2" "$CLONE"; }
  # Looks only: --no-optional-locks keeps status from writing the index.
  g() { git --no-optional-locks -C "$CLONE" -c core.hooksPath=/dev/null -c core.fsmonitor=false \
    -c submodule.recurse=false -c gc.auto=0 -c maintenance.auto=false -c merge.autoStash=false "$@"; }
  cl_work() { # why: what in the clone holds it where it is
    local st
    if [ "$(g symbolic-ref -q --short HEAD 2>/dev/null)" != "$trunk" ]; then why='not on its trunk'
    elif [ -e "$CLONE/.git/MERGE_HEAD" ] || [ -e "$CLONE/.git/CHERRY_PICK_HEAD" ] || [ -e "$CLONE/.git/REVERT_HEAD" ] ||
      [ -d "$CLONE/.git/rebase-apply" ] || [ -d "$CLONE/.git/rebase-merge" ]; then why='a merge or rebase under way'
    # Submodules keep the commit they are at, so they read as changed after a fast-forward.
    elif ! st=$(g status --porcelain --untracked-files=no --ignore-submodules=all 2>/dev/null); then why='git cannot read it'
    elif [ -n "$st" ]; then why='uncommitted changes'
    # A fetch that prunes drops the ref of a trunk the remote renamed: then what no remote branch has
    # is the clone's own, and without any the next fetch finds the trunk gone.
    elif g rev-parse -q --verify "refs/remotes/origin/$trunk" >/dev/null 2>&1; then
      g merge-base --is-ancestor HEAD "refs/remotes/origin/$trunk" 2>/dev/null || why='commits its remote trunk lacks'
    elif [ -n "$(g rev-list -n 1 HEAD --not --remotes=origin 2>/dev/null)" ]; then why='commits its remote trunk lacks'; fi
  }
  last=$(awk -F'\t' -v p="$CLONE" 'NR > 1 && $4 == p { print $2 }' "$w/before" 2>/dev/null)

  g config --get remote.origin.url >/dev/null 2>&1 || { row ok 'no origin'; return; }
  trunk=$(g symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null); trunk=${trunk#refs/remotes/origin/}
  if [ ! -d "$CLONE/.git" ]; then why='not a clone of its own'
  elif [ "$(g rev-parse --is-shallow-repository 2>/dev/null)" != false ]; then why='a shallow clone'
  elif [ -z "$trunk" ]; then why='origin/HEAD not set'
  else cl_work; fi
  [ -z "$why" ] || { row left "$why"; return; }

  seen=$(cl_fetched "$CLONE" "$trunk")
  if [ $(($(now) - seen)) -ge $((EVERY * 2 / 3)) ]; then
    [ "$seen" -le "${last:-0}" ] || last=$seen
    host=$(g config --get remote.origin.url); host=${host#*://}; host=${host#*@}; host=${host%%[:/]*}
    down="$w/down.$(printf '%s' "$host" | cksum | tr ' ' -)"
    [ ! -e "$down" ] || { row old network; return; }
    # The person's own ssh command, when they have one, stays as it is.
    [ -n "${GIT_SSH_COMMAND:-}${GIT_SSH:-}" ] || g config --get core.sshCommand >/dev/null 2>&1 ||
      export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=10 -o ServerAliveCountMax=3'
    pre=$(ls "$CLONE/.git/objects/pack" 2>/dev/null)
    out=$(timed "${HI_CLONES_FETCH:-900}" g fetch -q --no-recurse-submodules origin 2>&1 </dev/null); rc=$?
    if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -F 'cannot lock ref' >/dev/null; then
      sleep 1   # another fetch of this clone was at it
      out=$(timed "${HI_CLONES_FETCH:-900}" g fetch -q --no-recurse-submodules origin 2>&1 </dev/null); rc=$?
    fi
    if [ "$rc" -eq 124 ]; then
      # A fetch that was cut off leaves its half pack behind, each time.
      for f in "$CLONE"/.git/objects/pack/tmp_*; do
        [ -e "$f" ] && ! printf '%s\n' "$pre" | grep -Fx -- "${f##*/}" >/dev/null && rm -f "$f"
      done
    fi
    if [ "$rc" -ne 0 ]; then
      if [ "$rc" -eq 124 ] || printf '%s' "$out" | grep -E "$NET" >/dev/null; then : >"$down"; row old network
      else row old refused; fi
      return
    fi
    # The local ref outlives a trunk the remote renamed or removed, and looks current for ever.
    grep -F "branch '$trunk' of " "$CLONE/.git/FETCH_HEAD" >/dev/null 2>&1 || { row old 'trunk gone'; return; }
    seen=$(now)
  fi
  last=$seen
  if [ "$(g rev-parse HEAD)" != "$(g rev-parse "refs/remotes/origin/$trunk")" ]; then
    # The fetch may have taken minutes, with the session at work in the clone.
    cl_work; [ -z "$why" ] || { row left "$why"; return; }
    g merge -q --ff-only --no-overwrite-ignore "refs/remotes/origin/$trunk" >/dev/null 2>&1 </dev/null ||
      { row left 'cannot be fast-forwarded'; return; }
  fi
  row ok ''
}

case "${1:-}" in
  refresh) cl_refresh ;;
  hook)
    in=$(cat)
    case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) exit 0 ;; esac
    cl_refresh "$(printf '%s' "$in" | jq -r '.session_id // empty' 2>/dev/null)"
    exit 0 ;;
  pass) cl_pass "${2:-}" ;;
  one) cl_one "${2:-}" "${3:-}" ;;
  *) echo 'usage: clones.sh refresh | hook' >&2; exit 2 ;;
esac
