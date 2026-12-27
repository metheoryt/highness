# replace.sh — sourced by crew.sh: a worker's chat never goes to another organization (highness#544).
#
# A chat reopened under an account of another organization is copied where that organization can read
# it. So each start records whose it was, `orgs` {<dispatch>: <organization>} in the ticket's facts, and
# `resume`, the watch's too, reopens a chat only when that is the organization of the account Orca has
# selected now. Not recorded, or not known, is another one. Otherwise a new worker starts in the same
# workspace, on the same branch and PR, told what is pushed and what is left.
#
#   crew.sh resume <KEY> --replace      the same for a worker that still runs (/hi-crew:account, when
#                       the account moved to another organization): it is stopped, then the new one
#                       starts. Refused, with nothing stopped, whatever `resume` refuses, and: it is
#                       mid-turn, another session or agent is in its workspace, no session that
#                       coordinates its Run is open. The key is reserved before the stop, so neither
#                       the watch nor another start acts meanwhile. A stop that is not proven (Orca did
#                       not confirm it, or something still runs in the workspace) starts nothing.
#                       Cut off or failed after the stop: `crew.sh resume <KEY>` starts the new one
#   crew.sh worker-at <handle> <session> [<cwd>]    the ticket whose worker that session is: <KEY>TAB
#                       live|done|lost (dispatch_end)TAB same|other: whether its chat is of the selected
#                       account's organization. Exit 1: no worker's. 2: it cannot be told

# selected_org: whose a chat started now is: the organization of the account Orca has selected, or,
# when Orca names none, that account itself, "dir:<its config dir>" (one account is one organization).
# With HI_WORKER_ACCOUNT, the account the pass picked (place.sh), of that one.
selected_org() {
  local o d
  o=$("$(orca_cmd)" account list --json 2>/dev/null </dev/null | jq -r --arg h "${HI_WORKER_ACCOUNT:-}" '(.result.claude // .result // {}) as $c
    | ($c.activeAccountIdsByRuntime.host // $c.activeAccountId // "system") as $id
    | ([$c.accounts[]? | select(if $h != "" then (.home // "" | rtrimstr("/")) == ($h | rtrimstr("/")) else .id == $id end)] | first) as $a
    | (if $h != "" and $a == null and ($c.systemDefaultHome // "" | rtrimstr("/")) != ($h | rtrimstr("/")) then "" elif $a then $a.organizationUuid else $c.systemDefaultOrganizationUuid end) // ""' 2>/dev/null) || o=''
  if [ -z "$o" ]; then
    d=$(as_account 2>/dev/null) || d=''
    d=$(cd -P "$d" 2>/dev/null && pwd -P) || d=''
    [ -z "$d" ] || o="dir:$d"
  fi
  printf '%s\n' "$o"
}

# orgs_carried <KEY> <facts to record>: those facts, and when they name a Dispatch with no organization
# of its own, the one it has: a follow-up round goes on in the chat of the Dispatch before it, a start
# not finished has its own. Nothing is added when that is not recorded.
orgs_carried() {
  local t
  t=$(start_raw "$1") || t='{}'
  printf '%s' "$2" | jq -c --slurpfile t <(printf '%s' "$t") '. as $p | $t[0] as $n | ($n.orgs // {}) as $w
    | if ($p.dispatch // "") == "" or ($p | has("orgs")) or ($w | has($p.dispatch)) then .
      else (if $n.starting then ($n.starting.org // "") else $w[$n.dispatch // ""] end) as $o
        | if $o == null then . else .orgs = ($w + {($p.dispatch): $o}) end
      end'
}

# chats_open <facts> <dispatch>…: those Dispatches, newest first as given, whose chat may be reopened on
# the selected account. It stops at the first that may not: a chat older than that one is not the work.
# A Dispatch the facts do not name is a follow-up round not recorded yet, in the recorded one's chat.
chats_open() {
  local f=$1; shift
  printf '%s' "$f" | jq -r --arg o "$(selected_org)" --args '. as $f | (.orgs // {}) as $w
    | label $out | $ARGS.positional[] | select(. != "") | . as $d
    | (if ($w | has($d)) or $d == $f.dispatch or (($f.resumed // []) | index([$d])) then $w[$d]
       else $w[$f.dispatch // ""] end) as $its
    | if $o != "" and $its == $o then . else break $out end' "$@"
}

# chat_here <workspace> <dispatch>…: that worker's session runs on the selected account already (moved
# within its organization, or copied by the person's own answer): its chat goes nowhere.
chat_here() {
  local sids acct pid s h dir
  acct=$(as_account 2>/dev/null) && [ -n "$acct" ] && sids=$(sessions_of "$@") || return 1
  while IFS="$TAB" read -r pid s h dir; do
    [ -n "$pid" ] || continue
    case " $sids " in *" $s "*) [ ! "$dir" -ef "$acct" ] || return 0 ;; esac
  done <<EOT
$(live_sessions)
EOT
  return 1
}

# worker_pane <workspace> <dispatch>…: "<pane>TAB<pid>TAB<config dir>" of the session that works the
# first Dispatch: the one in the pane Orca names for it, else the one with its chat, wherever it runs
# now. pid and dir are "-" when no session is seen in the pane. Exit 1: neither.
worker_pane() {
  local pane sids
  pane=$(worker_show "$2" | jq -r 'select(.ok == true) | .result.terminal // empty' 2>/dev/null) || pane=''
  sids=$(sessions_of "$@") || sids=''
  live_sessions | awk -F'\t' -v p="$pane" -v all="$sids" '
    BEGIN { n = split(all, a, " "); for (i = 1; i <= n; i++) want[a[i]] = 1 }
    p != "" && $3 == p { at = $3 "\t" $1 "\t" $4 }
    ($2 in want) && $3 != "-" { by = $3 "\t" $1 "\t" $4 }
    END { if (at != "") print at; else if (by != "") print by; else if (p != "") print p "\t-\t-"; else exit 1 }'
}

cmd_worker_at() {
  need_jq
  [ $# -ge 2 ] || die 'usage: worker-at <handle> <session> [<cwd>]'
  local all t ws d s key unsure=''
  all=$(cmd_list </dev/null) || return 2
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    d=$(printf '%s' "$t" | jq -r '.dispatch // empty'); [ -n "$d" ] || continue
    if [ "$(printf '%s' "$t" | jq -r '.terminal // empty')" != "$1" ]; then
      ws=$(printf '%s' "$t" | jq -r "$WS_PATH")
      [ -n "${3:-}" ] && [ -n "$ws" ] && [ "$3" -ef "$ws" ] || continue
      # In its workspace, in another pane: the worker when it has its chat, else someone's own session.
      if s=$(sessions_of "$ws" "$d" $(printf '%s' "$t" | jq -r '(.resumed // []) | reverse[]')); then
        case " $s " in *" $2 "*) ;; *) continue ;; esac
      elif [ -z "$(printf '%s' "$t" | jq -r '.terminal // empty')" ]; then unsure=1; continue
      else continue; fi
    fi
    key=$(printf '%s' "$t" | jq -r .key)
    printf '%s\t%s\t%s\n' "$key" "$(dispatch_end "$d")" "$([ -n "$(chats_open "$t" "$d")" ] && echo same || echo other)"
    return 0
  done <<EOT
$all
EOT
  [ -z "$unsure" ] || return 2
  return 1
}

# replace_ready <KEY> <workspace> <dispatch>…: what must hold before the worker is stopped; dies, with
# nothing stopped, when it does not. Sets RP_PANE.
replace_ready() {
  local key=$1 ws=$2 row pid dir st k; shift 2
  RP_PANE=''
  if row=$(worker_pane "$ws" "$@"); then
    IFS="$TAB" read -r RP_PANE pid dir <<<"$row"
    # The account question is the one a stop may close: the chat it asks about is not to be copied.
    if k=$(screen_waits "$(orca_cmd)" "$RP_PANE") && [ "$k" != account ] && [ "$k" != copy ]; then
      die "resume: nothing stopped: $key's pane $RP_PANE waits on $(screen_say "$k"). Only the person can answer it: once they have, run the same command again"
    fi
    if [ "$pid" != - ]; then
      st=$(jq -r '.status // "unknown"' "$dir/sessions/$pid.json" 2>/dev/null) || st=unknown
      [ "$st" = idle ] || [ -n "$k" ] || die "resume: nothing stopped: $key's session in its pane $RP_PANE is not idle ($st); run the same command again once it is"
    else
      [ -n "$k" ] || ! bash "$ORCA_SH" agents "$ws" 2>/dev/null </dev/null | awk -F'\t' -v p="$RP_PANE" '$1 == p { f = 1 } END { exit !f }' \
        || die "resume: nothing stopped: an agent runs in $key's pane $RP_PANE, and whether it is mid-turn cannot be told"
    fi
  fi
  k=$(lost_beside "$ws" "$RP_PANE")
  [ -z "$k" ] || die "resume: nothing stopped: $k, and a second worker may not start beside it: close it, then run the same command again"
}

# replace_stop <KEY> <workspace> <dispatch>: the worker is stopped, for certain; else dies, and nothing
# starts. A worker that got its Dispatch in a pane it already had (an earlier resume) keeps that
# terminal open after worker-stop, its session in it, so the pane is closed too.
replace_stop() {
  local key=$1 ws=$2 d=$3 i=0 why='' shut=''
  if dispatch_live "$d"; then
    orca_call orchestration worker-stop --dispatch "$d" </dev/null
    oc_ok || die "resume: nothing started: whether $key's worker $d stopped is not certain ($(oc_why)). Look at its pane${RP_PANE:+ $RP_PANE}; once nothing runs there, crew.sh resume $key starts the new worker"
  fi
  while :; do
    why=$(lost_beside "$ws")
    [ -n "$why" ] || ! dispatch_live "$d" || why="Orca still counts $d running"
    [ -n "$why" ] || return 0
    if [ -z "$shut" ] && [ -n "$RP_PANE" ] && [ "$i" -ge "${HI_STOP_CLOSE:-5}" ]; then
      shut=1; "$(orca_cmd)" terminal close --terminal "$RP_PANE" --json >/dev/null 2>&1 </dev/null
    fi
    [ "$i" -lt "${HI_STOP_WAIT:-30}" ] || break
    i=$((i + 1)); sleep 1
  done
  die "resume: nothing started: $key's worker $d was told to stop, but $why. Look at it; once nothing runs there, crew.sh resume $key starts the new worker"
}

# where_it_stands <workspace>: the new worker's brief on the work itself: pushed, not pushed, not committed.
where_it_stands() {
  local b r ref='' out n
  b=$(git -C "$1" branch --show-current 2>/dev/null) || b=''
  r=$(git -C "$1" config "branch.$b.pushRemote" 2>/dev/null || git -C "$1" config "branch.$b.remote" 2>/dev/null) || r=origin
  [ -z "$b" ] || ! git -C "$1" rev-parse -q --verify "refs/remotes/$r/$b" >/dev/null 2>&1 || ref="$r/$b"
  if [ -n "$ref" ]; then
    printf -- '- Pushed: `%s`, up to %s.\n' "$ref" "$(git -C "$1" log -1 --format='%h %s' "$ref" 2>/dev/null)"
    out=$(git -C "$1" log --format='%h %s' "$ref..HEAD" 2>/dev/null)
  else
    printf -- '- Pushed: nothing, as far as this clone knows: %s has no remote branch.\n' "${b:+the branch \`$b\`}${b:-the detached HEAD}"
    out=$(git -C "$1" log --format='%h %s' HEAD --not --remotes 2>/dev/null)
  fi
  if [ -n "$out" ]; then
    n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    printf -- '- Committed, not pushed (%s):\n%s\n' "$n" "$(printf '%s\n' "$out" | sed -n '1,20s/^/  - /p')"
  else printf -- '- Committed, not pushed: nothing.\n'; fi
  out=$(git -C "$1" status --short 2>/dev/null)
  if [ -n "$out" ]; then
    n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    printf -- '- Not committed (%s files), the earlier worker'"'"'s work in progress: keep it and build on it:\n\n```\n%s\n```\n' "$n" "$(printf '%s\n' "$out" | sed -n 1,30p)"
  else printf -- '- Not committed: nothing.\n'; fi
  printf -- '- Left: what the ticket and the spec below ask that the commits and the pull request do not show done.\n'
}

# fresh_brief <KEY> <workspace> <dispatch>: the opening of the note for a worker that takes over a ticket
# whose chat stays with another organization.
fresh_brief() {
  printf 'You take this ticket over from an earlier worker%s, in its workspace, on its branch and its pull\n' "${3:+ (Dispatch $3)}"
  printf 'request. The Claude account may belong to another organization now, so its chat was not carried\n'
  printf 'over. What only that chat held is gone: its plans, what it had found out, commands it left\n'
  printf 'running. Never look for its transcript: it belongs to that organization.\n\nWhere its work stands:\n\n'
  where_it_stands "$2"
  printf '\n'
}
