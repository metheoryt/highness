# promise.sh — sourced by crew.sh: what an agent or the person asked for ahead, kept with every chat closed
# (highness#677).
#
#   crew.sh link <KEY> <goal> '{"waits_on": ["<ticket key or pull request url>", ...]}'
#       "I start B once A has merged": on B's linked entry, before B has a worker and A a pull request. Autostart
#       starts B, by its label like any other, only once each of them has merged. The entry goes with the start.
#   crew.sh tell <KEY> merged
#       "Tell me here when it has merged", for a ticket under the Run the watch holds itself (pass.sh), whose news
#       goes into no chat: this session's Run is put on the ticket's facts (`tell`), and gets one message when its
#       pull request merges, or when it ends without that; then nothing more.
#
#   $DIR/autostart/promised/<entry>   why that start cannot come as things stand, once told. Each pass of
#                                     autostart that sees otherwise removes it, and with it the item (pass_gone)

# waits_merged <waits, a line each> <root>: exit 0 each has merged; 1 not yet, 2 one never will: why, on stdout.
waits_merged() {
  local a t pr open why='' rc=0
  while IFS= read -r a; do
    [ -n "$a" ] || continue
    open=1
    case "$a" in
      http*) pr=$a t=$(jq -cn --arg r "$2" '{root: $r}') ;;
      *) if ! t=$(cmd_get --last "$a" 2>/dev/null </dev/null); then
           open=''
           t=$(cmd_get --any --last "$a" 2>/dev/null </dev/null) || { [ $rc -ne 0 ] || rc=1 why="it waits on $a, which has had no worker here yet"; continue; }
         fi
         pr=$(fact "$t" pr) ;;
    esac
    if [ -z "$pr" ]; then
      [ -n "$open" ] || { printf 'it waits on %s, which ended with no pull request\n' "$a"; return 2; }
      [ $rc -ne 0 ] || rc=1 why="it waits on $a, which has no pull request yet"
      continue
    fi
    case "$(wait_state "$t" "$pr" 2>/dev/null </dev/null)" in
      merged) ;;
      closed) printf 'it waits on %s, whose pull request was closed without a merge\n' "$a"; return 2 ;;
      open) [ $rc -ne 0 ] || rc=1 why="it waits on $a, which has not merged yet" ;;
      *) [ $rc -ne 0 ] || rc=1 why="it waits on $a, and whether that merged could not be read" ;;
    esac
  done <<EOT
$1
EOT
  [ -z "$why" ] || printf '%s\n' "$why"
  return $rc
}

# as_promises <candidates> <linked entries> <root> <run> <dry>: each start that waits on another ticket. Printed: the
# candidates not to start now, "<key><TAB><why>". One that cannot come as things stand is told, once.
as_promises() {
  local e id ref key why rc note
  [ -n "$5" ] || for note in "$AS_DIR"/promised/*; do
    # Started, or taken back.
    [ ! -f "$note" ] || printf '%s\n' "$2" | jq -e --arg i "${note##*/}" 'select(.id == $i and (.waits_on // []) != [])' >/dev/null 2>&1 || rm -f "$note"
  done
  printf '%s\n' "$2" | jq -c 'select((.waits_on // []) != [])' | while IFS= read -r e; do
    id=$(fact "$e" id); ref=$(printf '%s' "$e" | jq -r '.refs[0] // .id'); note="$AS_DIR/promised/$id"
    key=$(printf '%s\n' "$1" | jq -rs --argjson e "$e" "$REFS"'map(select({key, url} as $c | [$e] | linked_to($c) | length > 0) | .key) | .[0] // empty')
    why=$(waits_merged "$(printf '%s' "$e" | jq -r '.waits_on[]')" "$3" </dev/null); rc=$?
    [ $rc -eq 0 ] || [ -z "$key" ] || printf '%s\t%s\n' "$key" "$why"
    # Merged, and autostart does not have it: no later pass would say so. One it tried was told as it failed.
    [ $rc -ne 0 ] || [ -n "$key" ] || { rc=2; why='what it waited on has merged, but it is not among the tickets autostart may start (closed, taken, or without its label)'; }
    [ -z "$5" ] || continue
    if [ $rc -ne 2 ]; then rm -f "$note"; continue; fi
    [ "$(cat "$note" 2>/dev/null)" != "$why" ] || continue
    # The note first: the item rests on it, and the watch may look for it at any moment.
    mkdir -p "$AS_DIR/promised" && printf '%s\n' "$why" >"$note" || continue
    # An item lies under a ticket's key; a ref may be a url.
    [ -n "$key" ] || case "$ref" in *[!A-Za-z0-9._-]*|.*) key=_watch ;; *) key=$ref ;; esac
    EV_CAUSE="promise $id" event "$key" "$4" "$ref" "the promised start of $ref will not come: $why. Correct what it waits on, or take it back: crew.sh link $ref inbox '{\"waits_on\": []}'" </dev/null >/dev/null || rm -f "$note"
  done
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
  own=$(cmd_run) || die 'tell: this session has no hi-crew Run to be told in (crew.sh run <run_id>, /hi-crew:start step 4)'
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
    EV_CAUSE='' event "$1" "$r" "$3" "$2 (this session asked to hear of it once)" '' "tell $r $(fact "$t" created_at)" </dev/null || return 1
  done
  cmd_record "$1" '{"tell": null}'
)
