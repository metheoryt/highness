# promise.sh — sourced by crew.sh: what an agent or the person asked for ahead, kept with every chat closed
# (highness#677).
#
#   crew.sh link <KEY> <goal> '{"waits_on": ["<ticket key or pull request url>", ...]}'
#       "I start B once A has merged": on B's linked entry, before B has a worker and A a pull request. Autostart
#       starts B, by its label like any other, only once each of them has merged. The entry goes with the start; it
#       is one that names B alone, so a start of another ticket never takes it along.
#   crew.sh tell <KEY> merged
#       "Tell me here when it has merged", for a ticket under the Run the watch holds itself (pass.sh), whose news
#       goes into no chat: this session's Run is put on the ticket's facts (`tell`), and gets one message when its
#       pull request merges, or when it ends without that; then nothing more.
#
#   $DIR/autostart/promised/<entry>   why that start cannot come as things stand, once told. Each pass of
#                                     autostart that sees otherwise removes it, and with it the item (pass_gone)

# waits_merged <waits, a line each> <root> <the promise's time>: exit 0 each has merged; 1 not yet, 2 one never
# will, 3 not known: why, on stdout.
waits_merged() {
  local a t pr open past why='' rc=0
  while IFS= read -r a; do
    [ -n "$a" ] || continue
    open=1 past=''
    case "$a" in
      http*) pr=$a t=$(jq -cn --arg r "$2" '{root: $r}') ;;
      *) if ! t=$(cmd_get --last "$a" 2>/dev/null </dev/null); then
           open=''
           t=$(cmd_get --any --last "$a" 2>/dev/null </dev/null) || { [ $rc -ne 0 ] || rc=1 why="it waits on $a, which has had no worker here yet"; continue; }
           # A round that had ended before the promise is not what was promised.
           ! waits_past "$a" "$3" || past=1
         fi
         pr=$(fact "$t" pr) ;;
    esac
    if [ -z "$pr" ]; then
      [ -n "$open$past" ] || { printf 'it waits on %s, which ended with no pull request\n' "$a"; return 2; }
      [ $rc -ne 0 ] || { rc=1 why="it waits on $a, which has no pull request yet"; [ -z "$past" ] || why="it waits on $a, which has had no worker since"; }
      continue
    fi
    case "$(wait_state "$t" "$pr" 2>/dev/null </dev/null)" in
      merged) ;;
      closed) [ -n "$past" ] || { printf 'it waits on %s, whose pull request was closed without a merge\n' "$a"; return 2; }
        [ $rc -ne 0 ] || rc=1 why="it waits on $a, which has had no worker since" ;;
      open) [ $rc -ne 0 ] || rc=1 why="it waits on $a, which has not merged yet" ;;
      *) rc=3 why="it waits on $a, and whether that merged could not be read" ;;
    esac
  done <<EOT
$1
EOT
  [ -z "$why" ] || printf '%s\n' "$why"
  return $rc
}

# waits_past <KEY> <time>: its last round was closed before that time.
waits_past() {
  reg log read --entry "$1" --kind decision 2>/dev/null | jq -es --arg t "$2" 'map(select(.crew == "closed")) | last | (.at // "") < $t' >/dev/null
}

# waits_said <json with waits_on>: what of it the one who promises should know now, on stderr.
waits_said() {
  local a t
  for a in $(printf '%s' "$1" | jq -r '.waits_on[] | select(startswith("http") | not)'); do
    ! cmd_get --last "$a" >/dev/null 2>&1 </dev/null || continue
    if ! t=$(cmd_get --any --last "$a" 2>/dev/null </dev/null); then
      warn "link: $a has no worker here: only a pull request of its worker here counts. When someone else does it, name that pull request's url instead"
    elif [ -n "$(fact "$t" pr)" ]; then
      warn "link: the last round of $a is closed here, with $(fact "$t" pr): when that has merged the wait is over already. For a round still to come, link once it has started"
    fi
  done
}

# as_promises <candidates> <linked entries> <root> <run> <dry>: each start that waits on another ticket. Printed: the
# candidates not to start now, "<key><TAB><why>". One that cannot come as things stand is told, once. Each is asked for
# HI_PROMISE_LIMIT seconds at most (default 20), and after AS_LIMIT in all none is asked, so a hung forge holds only
# what waits on it.
as_promises() {
  local e id ref key c why rc note since end=$((SECONDS + AS_LIMIT))
  [ -n "$5" ] || for note in "$AS_DIR"/promised/*; do
    # Started, or taken back.
    [ ! -f "$note" ] || printf '%s\n' "$2" | jq -e --arg i "${note##*/}" 'select(.id == $i and (.waits_on // []) != [])' >/dev/null 2>&1 || rm -f "$note"
  done
  printf '%s\n' "$2" | jq -c 'select((.waits_on // []) != [])' | while IFS= read -r e; do
    # The ticket promised is the first ref: any more only name what it is about.
    id=$(fact "$e" id); ref=$(printf '%s' "$e" | jq -r '.refs[0] // .id'); note="$AS_DIR/promised/$id"
    c=$(printf '%s\n' "$1" | jq -cs --arg r "$ref" "$REFS"'map(select({key, url} as $c | [{refs: [$r]}] | linked_to($c) | length > 0)) | .[0] // empty')
    key=''; [ -z "$c" ] || key=$(fact "$c" key)
    since=$(fact "$e" waits_since); rc=124
    [ "$SECONDS" -ge "$end" ] || { why=$(timed "${HI_PROMISE_LIMIT:-20}" waits_merged "$(printf '%s' "$e" | jq -r '.waits_on[]')" "$3" "$since" </dev/null); rc=$?; }
    case $rc in
      0) why=$(as_stuck "$c" "$2" "$since"); [ -z "$why" ] || { rc=2; why="what it waited on has merged, but $why"; } ;;
      1|2|3) [ -z "$key" ] || printf '%s\t%s\n' "$key" "$why" ;;
      *) rc=3; [ -z "$key" ] || printf '%s\t%s\n' "$key" 'it waits on another ticket, and whether that merged was not told in time' ;;
    esac
    [ -z "$5" ] || continue
    # Not known now: what was told stands.
    [ $rc -ne 3 ] || continue
    if [ $rc -ne 2 ]; then rm -f "$note"; continue; fi
    [ "$(cat "$note" 2>/dev/null)" != "$why" ] || continue
    # The note first: the item rests on it, and the watch may look for it at any moment.
    mkdir -p "$AS_DIR/promised" && printf '%s\n' "$why" >"$note" || continue
    # An item lies under a ticket's key; a ref may be a url.
    [ -n "$key" ] || case "$ref" in *[!A-Za-z0-9._-]*|.*) key=_watch ;; *) key=$ref ;; esac
    EV_CAUSE="promise $id" event_kept "$AS_LIMIT" "$key" "$4" "$ref" "the promised start of $ref will not come: $why. Correct that, or take it back: autostart's label off $ref first, then crew.sh link $ref $(as_keeps "$e") '{\"waits_on\": []}'" </dev/null >/dev/null || rm -f "$note"
  done
}

# as_keeps <entry>: the goal it serves, for a command that leaves it there; the inbox when that goal is over.
as_keeps() {
  local g
  g=$(fact "$1" parent)
  [ -n "$g" ] && [ -z "$(live_goal "$g")" ] || g=inbox
  printf '%s\n' "$g"
}

# as_stuck <the candidate, or empty> <linked entries> <the promise's time>: what a person must change before autostart
# starts a ticket whose wait is over; nothing when there is nothing. What may end by itself (a budget, an
# account, an answer that did not come) is no such thing: `held` says it, as for any labelled ticket.
as_stuck() {
  local at key why
  [ -n "$1" ] || { echo 'it is not among the tickets autostart may start (closed, taken, or without its label)'; return; }
  key=$(fact "$1" key)
  # A try since the promise was told as it failed.
  if at=$(cat "$AS_DIR/tried/$key" 2>/dev/null); then
    [ "$at" \> "$3" ] || echo "autostart tried it before and does not again (rm $AS_DIR/tried/$key to let it)"
    return
  fi
  why=$(as_skip_why "$1") || why=''
  [ -n "$why" ] || why=$(as_goal_why "$(as_goal_of "$1" "$2")")
  # Its repo not trusted, no hi-crew in a worker there: only a start finds that, so the pass before said it.
  [ -n "$why" ] || why=$(awk -F'\t' -v k="$key" '$1 == k && $3 == "person" && !f { print $2; f = 1 }' "$AS_DIR/unloaded" 2>/dev/null)
  [ -z "$why" ] || printf '%s\n' "$why"
}

# tell <KEY> merged
cmd_tell() {
  local t run own st
  [ $# -eq 2 ] && [ "$2" = merged ] || die 'usage: tell <KEY> merged'
  need_jq
  t=$(cmd_get --last "$1") || die "tell: no open facts for $1"
  run=$(fact "$t" run)
  st=$(jq -r --arg p "$(fact "$t" pr)" 'select($p != "" and .pr == $p) | .state // empty' "$DIR/watch/$1.json" 2>/dev/null)
  case "$st" in merged|closed) printf 'the pull request of %s is %s already; nothing more will come\n' "$1" "$st"; return 0 ;; esac
  pass_is "$run" || die "tell: $1 is not under a Run the watch holds: the session that holds its Run ($run) is told of it as before"
  own=$(need_run tell 'this session has no hi-crew Run to be told in (crew.sh run <run_id>, /hi-crew:start step 4)') || exit 2
  [ "$own" != "$run" ] || die "tell: this session holds the Run of $1 itself and hears of it all"
  cmd_record "$1" "$(printf '%s' "$t" | jq -c --arg r "$own" '{tell: ((.tell // []) + [$r] | unique)}')"
  printf 'this session is told once, when %s has merged or ended without it\n' "$1"
}

# tell_asked <KEY> <what> <where>: that word, to each session that asked, as an ordinary event of its own Run. The
# facts keep the asking until it is owed. Exit 1: it could not be kept, so the caller comes here again.
tell_asked() (
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  HI_NO_BIND=1; export HI_NO_BIND
  t=$(start_raw "$1") || return 0
  printf '%s' "$t" | jq -e '(.tell // []) != []' >/dev/null || return 0
  for r in $(printf '%s' "$t" | jq -r '.tell[]'); do
    EV_CAUSE='' event "$1" "$r" "$3" "$2 (this session asked to hear of it once)" '' "tell $r $(fact "$t" created_at) $2 $3" </dev/null || return 1
  done
  cmd_record "$1" '{"tell": null}'
)
