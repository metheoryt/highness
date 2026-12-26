# message.sh — sourced by crew.sh: the record of messages (highness#690; docs/domain.md, Message). Only with crew.inbox on.
#
# There is no store of its own: a message to the person is an item of the inbox (inbox.sh, action.sh for a step), one to
# a ticket is a line of answers.sh. Each is on disk before anyone is signalled, and has beside its id and its text:
#
#   from, for   who it is from and who it is meant for: a role, never a session, {"role": …, "id": …}
#                 person                   the person; no id
#                 ticket      <KEY>        whoever works on it now, or next
#                 coordinator <the place>  who coordinates that place of work. Nothing is sent to it yet; what the
#                                          coordinator hears today are events (events.sh)
#                 watch                    from alone: a script wrote it
#               `machine` beside them is kept for a name of another machine: absent, it is this one. No code reads it.
#   re          the id of the item or message it replies to
#
# One written before this has none of the three: JQ_MESSAGE says what they are, so nothing is moved or rewritten.
#
#   crew.sh inbox answer <id> --add <reply-file>   a further word of the person's on a question or a report that has its
#                                answer: {"body"[, "reply"]}. The first one stands and is still sent if it was not; this
#                                one allows nothing. The same words on the same item are the same message: sent once
#   crew.sh inbox thread [--for-person] <id>|<KEY>   the exchange that item or message is part of, or all of the ticket's,
#                                oldest first, each whole, with what became of it. Delivered is not done: only a reply
#                                says that something was acted on. Reads files alone, so a closed ticket's too
#
# A worker replies with an item that names the message in `re` (ask, action, inbox report); one that leaves nothing asks
# nothing of the person.

# msg_stuck: after so many minutes undelivered it stands still. An hour, as long as the watch waits elsewhere
# (HI_IDLE_STUCK, HI_PASS_ROUND): by then a lost worker was resumed, or something holds it that needs the person.
msg_stuck() { printf '%s\n' "${HI_MESSAGE_STUCK:-60}"; }

JQ_MESSAGE="$JQ_ITEM"'
  def from_of: .from // (if .kind == null then {role: "person"} elif .by != null or (.kind | IN("stand", "unread")) then {role: "watch"}
      else {role: "ticket", id: (.ticket // .key)} end);
  def for_of: .for // (if .kind == null then {role: "ticket", id: .key} else {role: "person"} end);
  def re_of: .re // (if .kind == null then ((.ask_body | item_of) // .action // .ask) else null end);'

# msg_known <KEY> <id>: that ticket has such an item or message.
msg_known() {
  local f
  case "$2" in ''|*[!A-Za-z0-9_:.-]*) return 1 ;; esac
  [ ! -f "$DIR/inbox/$1/$2.json" ] && [ ! -f "$DIR/actions/$1/$2.json" ] || return 0
  f=$(ans_file "$1"); [ -f "$f" ] && jq -cR 'fromjson? | objects' "$f" | jq -se --arg i "$2" 'any(.[]; .id == $i)' >/dev/null
}
# msg_re <what> <KEY> <item json>: dies when its `re` names nothing of that ticket.
msg_re() {
  local r; r=$(fact "$3" re)
  [ -z "$r" ] || msg_known "$2" "$r" || die "$1: re: $2 has no item or message $r (crew.sh inbox thread $2)"
}

# msg_note <KEY> <item file> <reply json>: what the person said of an item whose ticket is closed, for the record alone.
msg_note() (
  ans_lock "$1" || exit 1
  ans_put "$1" "$(msg_line "$1" "$2" "$3" noted "$(date -u +%Y-%m-%dT%H:%M:%SZ)-$$")"
)
# msg_line <KEY> <item file> <reply json> <status> <what makes its id its own>: a line of answers.sh.
msg_line() {
  jq -nc --slurpfile i "$2" --slurpfile r <(printf '%s' "$3") --arg k "$1" --arg s "$4" --arg n "$5" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg run "$(cmd_get --last "$1" 2>/dev/null | jq -r '.run // empty')" '$i[0] as $i | $r[0] as $r
    | {id: "\($i.id)-\($n)", key: $k, at: $at, ask: $i.id, asked_by: null, run: (if $run == "" then null else $run end), question: $i.title, ask_body: $i.title,
       body: ($r.body // $r.reply), choices: [], status: $s, from: {role: "person"}, for: {role: "ticket", id: $k}, re: $i.id}
      + (if $i.kind == "report" then {on: "report"} else {} end)'
}

# inbox_add <id> <reply json> <item file> <kind> <KEY>: inbox answer --add.
inbox_add() (
  local n; id=$1 f=$3 kind=$4 key=$5
  case "$kind" in question|report) ;; step) die "inbox answer: $id is a prepared step: it takes one yes or no, and nothing is added to it" ;;
    *) die "inbox answer: $id is a $kind: only what was said on a question or a report can be added to" ;; esac
  said=$(printf '%s' "$2" | jq -r '.body // .reply // empty | strings'); [ -n "$said" ] || die 'inbox answer: the reply file has no "body"'
  ans_lock "$key" || die 'inbox answer: nothing sent'
  answer_said "$key" "$id" "$(jq -r '.ask // .id' "$f")" >/dev/null || jq -e '.closed != null' "$f" >/dev/null \
    || die "inbox answer: nothing sent: $id has no answer to add to yet; the same without --add gives it"
  st=kept; cmd_get --last "$key" >/dev/null 2>&1 || st=noted
  line=$(msg_line "$key" "$f" "$2" "$st" "$(event_id "$said")" | jq -c --arg a "$(jq -r '.ask // .id' "$f")" '. + {ask: .id, mail: true, retry: true, adds: true, after: $a}') || die 'inbox answer: could not build the message'
  a=$(ans_file "$key"); m=$(printf '%s' "$line" | jq -r .id)
  # Open again: what was said while it was closed, which this adds to, now has someone to go to, and goes first.
  if [ "$st" = kept ]; then
    while IFS= read -r n; do
      [ -z "$n" ] || ans_set "$key" "$n" "$(jq -nc --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{status: "kept", since: $now, mail: true, retry: true}')" \
        || die "inbox answer: could not keep it in $a; nothing sent"
    done <<EOT
$([ ! -f "$a" ] || jq -r --arg i "$id" 'select(.status == "noted" and .re == $i) | .id' "$a")
EOT
  fi
  if msg_known "$key" "$m"; then
    line=$(jq -c --arg i "$m" 'select(.id == $i)' "$a")

    case "$(fact "$line" status)" in kept|noted) ;; *) printf 'sent once: it was said already, %s\n' "$(fact "$line" at)"; exit 0 ;; esac
  else ans_put "$key" "$line" || die "inbox answer: could not keep it in $a; nothing sent"; fi
  [ "$st" = kept ] || { printf 'kept: %s is closed, so no worker is sent it. What is still to do needs a ticket\n' "$key"; exit 0; }
  relay_send "$key" "$line"
)

# msg_overdue: the watch's part, at each look: what the person said that no worker has for too long, or whose ticket was
# closed first, stands still; pass_gone takes it away once it is delivered. Also a line of an older highness that was
# given in the inbox. Once the person has seen it, it is not told again.
msg_overdue() {
  local f all=() m key id t f2 what open place
  for f in "$DIR"/answers/*.jsonl; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -gt 0 ] || return 0
  jq -cR 'fromjson? | objects | select(.status == "kept" and (.for != null or .mail == true or .retry == true))' "${all[@]}" | while IFS= read -r m; do
    key=$(fact "$m" key); id=$(fact "$m" id); open=1
    t=$(cmd_get --last "$key" 2>/dev/null </dev/null) || { open=''; t=$(cmd_get --any --last "$key" 2>/dev/null </dev/null) || t='{}'; }
    [ -z "$open" ] || printf '%s' "$m" | jq -e --arg s "$(msg_stuck)" 'now - (.since // .at | fromdateiso8601) >= ($s | tonumber) * 60' >/dev/null 2>&1 || continue
    f2="$DIR/inbox/$key/s-$(event_id "$key${NL}message $id").json"
    what='what you said has not reached its worker'
    [ -n "$open" ] || what='what you said reached no worker: the ticket is closed'
    if printf '%s' "$m" | jq -e '.repeat == true' >/dev/null; then
      what='the worker that had what you said stopped, and the next one has not got it'
      [ -n "$open" ] || what='the worker that had what you said stopped, and the ticket is closed'
    fi
    # Told already, in these words, or the person has it in hand.
    [ ! -f "$f2" ] || jq -e --arg t "$key: $what" '.closed.how == "its cause is gone" or (.closed == null and .title != $t)' "$f2" >/dev/null 2>&1 || continue
    place=$(inbox_place "$(facts_root "$t")" </dev/null)
    pass_stand "$key" "message $id" "$place" "$key: $what" "crew.sh inbox thread $id" \
      "$(printf '%s' "$m" | jq -r '"Said \(.at), and kept: whoever works on the ticket next is sent it.\n\n\(.body)"')" || warn "$key: that the message $id is not delivered could not be kept"
  done
}

# msg_all <KEY>: everything of that ticket, a JSON object a line, items first: {id, kind, at, from, for, re, ask, state, text}.
msg_all() {
  local f it items=() steps=() ans=()
  for f in "$DIR/inbox/$1"/*.json; do [ ! -f "$f" ] || items+=("$f"); done
  for f in "$DIR/actions/$1"/*.json; do [ ! -f "$f" ] || steps+=("$f"); done
  f=$(ans_file "$1")
  if [ -f "$f" ]; then
    jq . "$f" >/dev/null 2>&1 || ans=("$(inbox_unread "$f")")
    ans+=("$(jq -cR 'fromjson? | objects' "$f")")
  fi
  { [ ${#items[@]} -eq 0 ] || inbox_read . "${items[@]}"
    [ ${#steps[@]} -eq 0 ] || inbox_read 'select(.item != null) | {id, kind: "step", ticket: .key, at: .prepared_at, asked_at, status} + .item' "${steps[@]}"
  } | while IFS= read -r it; do
    jq -nc --slurpfile i <(printf '%s' "$it") --rawfile t <(inbox_text "$it" "$WORDS" </dev/null) '$i[0] + {shown: $t}'
  done
  [ ${#ans[@]} -eq 0 ] || printf '%s\n' "${ans[@]}"
}

inbox_cmd_thread() {
  local usage='usage: inbox thread [--for-person] <id>|<KEY>' id key='' f
  if [ "${1:-}" = --for-person ]; then shift; words_load; else WORDS='[]'; fi
  [ $# -eq 1 ] || die "$usage"
  id=$1
  case "$id" in ''|.*|*[!A-Za-z0-9_:.-]*) die "inbox thread: bad id: '$id'" ;; esac
  if [ -d "$DIR/inbox/$id" ] || [ -d "$DIR/actions/$id" ] || [ -f "$(ans_file "$id")" ]; then key=$id id=''
  else
    for f in "$DIR"/inbox/*/"$id.json" "$DIR"/actions/*/"$id.json"; do [ ! -f "$f" ] || { key=${f%/*}; key=${key##*/}; }; done
    [ -n "$key" ] || for f in "$DIR"/answers/*.jsonl; do
      [ ! -f "$f" ] || ! jq -cR 'fromjson? | objects' "$f" | jq -se --arg i "$id" 'any(.[]; .id == $i or .ask == $i)' >/dev/null || { key=${f##*/}; key=${key%.jsonl}; }
    done
    case "$key" in ''|.*) die "inbox thread: no exchange $id (crew.sh inbox, or a ticket's key)" ;; esac
  fi
  msg_all "$key" | jq -rs --arg id "$id" --argjson words "$WORDS" "$JQ_SAY$JQ_MESSAGE"'
    def names: [.id, .ask, re_of] | map(select(. != null));
    def linked($all): . as $s | [$all[] | names | select(any(.[]; . as $n | $s | index([$n]))) | .[]] + $s | unique;
    def who: if .role == "person" then "the person" | say elif .role == "watch" then "the watch" | say elif .role == "ticket" then .id else "\(.role) \(.id)" end;
    def min: tostring | .[:16] | sub("T"; " ");
    . as $all
    | (if $id == "" then null else ([$id] | until(. as $s | linked($all) == $s; linked($all))) end) as $in
    | [$all[] | select($in == null or .kind == "unread" or (names | any(.[]; . as $n | $in | index([$n]))))]
    | sort_by(.at // "") | if length == 0 then "nothing was said" | say else .[] end
    | . as $m | .id as $i
    | ([$all[] | select(.kind != null and .re == $i) | .id] | join(", ")) as $replies
    | ([$all[] | select(.kind == null and .status != "superseded" and (re_of == $i or .ask == $m.ask and $m.ask != null))] | length > 0) as $answered
    | (if .kind == null then
         (if .status == "kept" and .repeat then "the worker that had it stopped: not with the next one yet" elif .status == "kept" then "not delivered yet" elif .status == "superseded" then "replaced by a later answer"
          elif .status == "noted" then "kept for the record: its ticket was closed"
          elif .unseen then "sent \(.delivered_at | min), and may not have arrived" else "delivered \(.delivered_at | min)" end | say)
         + (if $replies != "" then ", " + ("replied to by \($replies)" | say) elif .status == "delivered" then ", " + ("no reply to it" | say) else "" end)
       elif .kind == "unread" then "cannot be read" | say
       elif .kind == "step" and .status != "prepared" then "ended: \(.status)" | say
       elif $answered then "answered" | say
       elif .closed != null then "closed: \(.closed.how)" | say
       elif .kind == "stand" then "stands still" | say
       else "waits for the person" | say end) as $state
    | "\(.at // "" | min)  \(from_of | who) → \(for_of | who)  \(if .kind then .kind elif .adds then "a further word" elif .on then "a word on a report" else "answer" end | say)  \(.id)",
      "    [\($state)]", ((.shown // .body // .title // "") | tostring | sub("\\s+$"; "") | split("\n")[] | if . == "" then "" else "    " + . end), ""'
}
