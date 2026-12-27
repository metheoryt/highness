# answers.sh — sourced by crew.sh: a person's answers to the workers' questions, each kept until it
# reached the ticket's current worker. `relay` keeps an answer here before it sends anything, and
# `deliver` is the only place that knows how one is sent.
#
#   crew.sh deliver <KEY>   send every answer of <KEY> not delivered yet to its current worker:
#                           a reply to the question while the Dispatch that asked is live, else
#                           mail to the ticket's current Dispatch (a finished one gets a follow-up,
#                           whose new Dispatch is recorded). Prints one line per answer sent. Safe
#                           to repeat: a delivered answer is not sent again. Exit 1 when one is
#                           still undelivered, stderr says why. It never records a choice.
# `relay` ends with it, and `record` runs it whenever it records a dispatch, which every start of a
# worker does (resume, adopt, dispatch, autostart, /hi-crew:start).
#
# Store: $DIR/answers/<KEY>.jsonl, one answer per line:
#   {id, key, at, ask, asked_by, run, question, ask_body, body, choices, action?,
#    status: kept | delivered | superseded | noted, to?, delivered_at?, mail?, retry?, again?, allows?, said?,
#    from?, for?, re?, adds?, after?, on?, tried?, tried_at?, begins?, unseen?, repeat?, since?, unsure?}
# mail: the question is a file (inbox.sh), so ask is the item's id and the answer goes as mail alone.
# retry: given through `inbox answer`, so the watch sends one that Orca did not take.
# again: it replaces an earlier answer, which its mail says.
# allows: it chose an option of what can be undone. said: the person's yes in a transcript (own_yes).
# ask is the question's message id, or the action's id for a yes to an action no question asked for
# (lib/action.sh; it has no asked_by and goes as mail). asked_by is the Dispatch that asked, to the one the answer went to, choices the choice lines of
# the answer (relay writes those the log lacks). superseded: the person gave another answer to
# the same question (relay --again); it is never sent.
# A crash between the send and the mark sends that answer once more: a repeat is harmless, a lost
# answer is not.
#
# With crew.inbox on a line here is a message of the record (highness#690): what the person says to a ticket. The other
# half, what a ticket says to the person, is inbox.sh's items; message.sh has the addresses and reads both as one. Such a
# line has the envelope: from, for (never `to`: that is the Dispatch it went to, which every version reads) and re, the
# item or message it replies to. For a line with `for`, and for no other:
#   - the mail ends with [message <id>], and `tried`, the Dispatch of a try, is written before it. A try whose end is
#     not known is looked up in Orca by both before it is repeated, so it arrives once
#   - nothing is typed into a pane where a question only the person may answer waits: it stays kept
#   - a follow-up whose turn Orca did not see start is `unseen`: never sent again blind, and it stands still (pass.sh)
#     begins: at that try its worker had finished, so it was to begin a new round, which is looked for too. Until that
#     round is seen nothing else goes to the ticket: it would begin a second one
#   - what Orca did not take the watch sends again; kept for too long, it stands still (message.sh)
#   - one that is due again, its worker lost, is kept again (repeat, since), so all of this holds for it too
# unsure: kept again, with `to` still the lost worker that had it: whether that one acted on it could not be read from Orca
# (ans_due). It is sent, or delivered as it was, once that is known. It gets a `for`, so the rules above hold for it.
# adds: a further word on what was answered (inbox answer --add); its ask is its own id, and after is the ask of the
# answer it adds to, which goes first. on: "report" when it is no
# question it answers. noted: said once the ticket was closed: for the record alone, never sent.
#
# $DIR/unsent/<KEY>.jsonl is what relay kept before this file existed. Many of those were sent by
# hand since, so they are never sent from here: `stranded` shows them and a resume note carries them.

ans_file() { printf '%s/answers/%s.jsonl\n' "$DIR" "$1"; }

# ans_holder <pid>: it lives and is a crew.sh, or ps does not say what it is. One that was killed leaves its lock,
# and its id may be another program's since (highness#730).
ans_holder() {
  local args
  kill -0 "$1" 2>/dev/null || return 1
  args=$(ps -ww -p "$1" -o args= 2>/dev/null)
  case "$args" in ''|*crew.sh*) return 0 ;; esac
  return 1
}

# One process at a time per ticket. The lock names its process, so a dead holder's is taken over.
# Held until the shell that took it exits (call it in the subshell that should hold it); taking it
# again under the same shell is free.
ANS_LOCKED=''
ans_lock() { # <KEY>
  local l n=0 p
  [ "$ANS_LOCKED" != "$1" ] || return 0
  l="$DIR/answers/$1.lock"
  mkdir -p "$DIR/answers" || return 1
  until mkdir "$l" 2>/dev/null; do
    p=$(cat "$l/pid" 2>/dev/null) || p=''
    if [ -n "$p" ] && ! ans_holder "$p"; then rm -rf "$l"; continue; fi
    if [ -z "$p" ] && [ -n "$(find "$l" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rm -rf "$l"; continue; fi
    n=$((n + 1))
    [ "$n" -le "${HI_ANSWER_WAIT_TENTHS:-600}" ] || { warn "$1: another session is sending its answers (${p:+pid $p, }$l)"; return 1; }
    sleep 0.1
  done
  trap "rm -rf $(q "$l")" EXIT
  printf '%s\n' "$$" >"$l/pid"
  ANS_LOCKED=$1
}

# ans_put <KEY> <answer json>: keep a new answer; the earlier ones to the same question are
# superseded in the same write.
ans_put() {
  local f tmp; f=$(ans_file "$1"); tmp="$f.tmp.$$"
  { [ ! -f "$f" ] || jq -c --arg ask "$(printf '%s' "$2" | jq -r .ask)" \
      'if .ask == $ask then .status = "superseded" else . end' "$f"
    printf '%s' "$2" | jq -c .; } >"$tmp" && mv "$tmp" "$f" || { rm -f "$tmp"; return 1; }
}

ans_set() { # <KEY> <id> <json to merge>
  local f tmp; f=$(ans_file "$1"); tmp="$f.tmp.$$"
  jq -c --arg id "$2" --argjson add "$3" 'if .id == $id then . + $add else . end' "$f" >"$tmp" && mv "$tmp" "$f" \
    || { rm -f "$tmp"; return 1; }
}

# ans_of <KEY> <ask>: the answer that stands for that question; nothing when there is none.
ans_of() {
  local f; f=$(ans_file "$1")
  [ ! -f "$f" ] || jq -c --arg a "$2" 'select(.ask == $a and .status != "superseded")' "$f"
}

ans_kept() { # <KEY>: exit 0 when an answer was never delivered
  local f; f=$(ans_file "$1")
  [ -f "$f" ] && [ -n "$(jq -r 'select(.status == "kept") | .id' "$f")" ]
}

# ans_choices <KEY> <answer json>: write the answer's choice lines the log does not have yet. All
# of them name the answer (`answer`), so how many are there says where a crash left off.
ans_choices() {
  local n
  n=$(choice_lines "$1" | jq -r --arg a "$(printf '%s' "$2" | jq -r .id)" 'select(.answer == $a) | "x"' | wc -l | tr -d ' ')
  printf '%s' "$2" | jq -c --argjson n "$n" '.choices[$n:][]' | choices_append
}

# ans_due <KEY> <current dispatch>: the ids of the answers to send, oldest first: the kept ones, and
# each delivered one that died with its worker: the Dispatch it went to was lost, nothing came from
# it after the answer, and the ticket has another Dispatch now. Only while Orca's inbox still
# reaches back to the question: past that, silence is not known. While Orca does not say, of the worker
# or of its mail, the answer is kept as `unsure`, never taken for not due (highness#701). One kept so
# is due as any is, and also when the inbox's reach moved past the moment it was kept, unless something still there
# shows it was heard: a repeat is harmless, a lost answer is not.
ans_due() {
  local f m='' id st to at ask was since past e
  f=$(ans_file "$1")
  jq -r 'select(.status == "kept" or .status == "delivered") | [.id, .status, .to // "-", .delivered_at // "-", .ask, .unsure // "-", .since // "-"] | @tsv' "$f" \
    | while IFS="$TAB" read -r id st to at ask was since; do
      if [ "$st" = kept ] && [ "$was" != true ]; then printf '%s\n' "$id"; continue; fi
      [ -n "$2" ] && [ "$to" != "$2" ] || continue
      e=$(dispatch_end "$to")
      # `live` is also what it says when Orca did not answer: the failed try just kept tells them apart.
      [ "$e" != live ] || worker_show "$to" 5 >/dev/null || e=unread
      if [ "$e" = lost ]; then
        [ -n "$m" ] || m=$(inbox 2>/dev/null </dev/null) || m=''
        [ -n "$m" ] || m=unread
        [ "$m" != unread ] || e=unread
      fi
      if [ "$e" = unread ]; then
        [ "$was" = true ] || ans_set "$1" "$id" "$(jq -nc --arg k "$1" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
          '{status: "kept", repeat: true, since: $now, unsure: true, for: {role: "ticket", id: $k}}')" \
          || warn "deliver: $1: $id cannot be marked to be looked at again: $f cannot be written"
        warn "deliver: $1: whether $to acted on the answer to $ask before it was lost cannot be read from Orca now; the watch looks again"
        continue
      fi
      past=''
      if [ "$e" = lost ] && [ "$was" = true ]; then
        past=$(ev_mail | jq -r --arg s "$since" '[.[].created_at | strings] | min // "" | if . > $s then "true" else "" end') || continue
      fi
      if [ "$e" = lost ] && ! printf '%s' "$m" | jq -e --arg d "$to" --arg at "$at" --arg ask "$ask" --arg past "$past" '
        ($past == "true" or any(.[]; (.id == $ask or (.item_ticket != null and .thread_id == $ask)) and .unsure == null)) and all(.[]; (.dispatch != $d and .asker != $d) or .created_at <= $at
          or ((.payload // "{}" | fromjson? // {}) .stopReason // "") == "lost")' >/dev/null 2>&1; then e=heard; fi
      if [ "$e" = lost ]; then printf '%s\n' "$id"
      # Orca still counts it running: not known yet.
      elif [ "$was" = true ] && [ "$e" != live ]; then ans_set "$1" "$id" '{"status": "delivered", "unsure": null, "repeat": null, "since": null}'; fi
    done
}

# msg_arrived <message id> <dispatch>: Orca has that message for that Dispatch. Exit 1: it has not, 2: it cannot be
# asked. By both, since the same message goes again to the worker that comes after a lost one.
msg_arrived() {
  local m; m=$(ev_mail) || return 2
  printf '%s' "$m" | jq -e --arg i "[message $1]" --arg d "dispatch:$2" 'any(.[]; .to_handle == $d and ((.body // "") | contains($i)))' >/dev/null
}
# ans_again <KEY> <message id>: it is kept again, for the worker after the lost one that had it.
ans_again() {
  ans_set "$1" "$2" "$(jq -nc --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{status: "kept", repeat: true, since: $now, to: null, tried: null, tried_at: null, begins: null, unseen: null, unsure: null}')" \
    || { warn "deliver: $1: $2 is not sent again: $(ans_file "$1") cannot be written"; return 1; }
}
# msg_pane <dispatch>: the question on that worker's pane that only the person may answer (screen.sh); exit 1: none.
msg_pane() {
  local p; p=$(worker_show "$1" | jq -r '.result.terminal // empty | strings' 2>/dev/null) || p=''
  [ -n "$p" ] && screen_waits "$(orca_cmd)" "$p"
}

cmd_deliver() {
  [ $# -eq 1 ] || die 'usage: deliver <KEY>'
  need_jq
  keyfile "$1" >/dev/null || exit 2
  deliver "$1"
}

# deliver <KEY>: see the head of this file. In a subshell, which holds the ticket's lock unless
# the caller does. DELIVERING: the follow-up's Dispatch is recorded from in here, and that record
# must not deliver again.
deliver() (
  [ -s "$(ans_file "$1")" ] || exit 0
  ans_lock "$1" || exit 1
  DELIVERING=1
  key=$1 rc=0
  f=$(ans_file "$key")
  facts=$(cmd_get "$key" 2>/dev/null) || facts='{}'
  cur=$(printf '%s' "$facts" | jq -r '.dispatch // empty'); end=lost
  [ -z "$cur" ] || end=$(dispatch_end "$cur")
  # A round sent by hand may not be recorded: the newest Dispatch in the ticket's workspace.
  if [ "$end" != live ] && d=$(worker_dispatch "$facts") && [ "$d" != "$cur" ]; then cur=$d end=$(dispatch_end "$d"); fi
  # The watch speaks from the coordinator's kept terminal: it has none of its own.
  from=()
  if [ -z "${ORCA_TERMINAL_HANDLE:-}${ORCA_AGENT_SESSION_ID:-}" ] && d=$(cat "$DIR/handles/$(printf '%s' "$facts" | jq -r '.run // "-"')" 2>/dev/null); then
    from=(--from "$d")
  fi
  bf=$(mktemp "${TMPDIR:-/tmp}/hi-crew-answer.XXXXXX") || exit 1
  # An answer replaced by --again whose round is not seen yet holds the ticket as well.
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    msg_arrived "$id" "$cur"; [ $? -ne 1 ] || continue
    warn "deliver: $key: $id may have arrived, and the round it was to begin is not seen yet"; rm -f "$bf"; exit 1
  done <<EOF
$([ "$end" != done ] || jq -r --arg d "$cur" 'select(.status == "superseded" and .begins == true and .tried == $d and .to == null) | .id' "$f")
EOF
  for id in $(ans_due "$key" "$cur"); do
    a=$(jq -c --arg id "$id" 'select(.id == $id)' "$f")
    IFS="$TAB" read -r st by ask run aid mail retry env tried <<EOF
$(printf '%s' "$a" | jq -r '(.for != null) as $env | [(if .unsure then "delivered" elif .repeat and .status == "kept" then "repeat" else .status end), .asked_by // "-", .ask, .run // "-", .action // "-", .mail // "-", .retry // (if $env then true else "-" end), $env, .tried // "-"] | @tsv')
EOF
    to='' why='' unseen='' at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    if [ "$env" = true ]; then
      if [ "$st" = delivered ]; then
        ans_again "$key" "$id" || { rc=1; continue; }
        a=$(jq -c --arg id "$id" 'select(.id == $id)' "$f") st=repeat tried=-
      fi
      # A further word goes after the answer it adds to.
      if jq -se --arg id "$id" 'first(.[] | select(.id == $id)) as $a | $a.adds == true and any(.[]; .status == "kept" and .adds != true and (.re == $a.re or .ask == $a.after))' "$f" >/dev/null; then
        warn "deliver: $key: $id is not delivered: it waits for the answer it adds to"; rc=1; continue
      fi
      # A try whose end was never noted: did it arrive?
      if [ "$tried" != - ]; then
        msg_arrived "$id" "$tried"
        case $? in
          0) at=$(printf '%s' "$a" | jq -r --arg at "$at" '.tried_at // $at')
             if [ "$(dispatch_end "$tried")" = lost ]; then
               # Delivered, to one lost since: due again only as any such is.
               ans_set "$key" "$id" "$(jq -nc --arg d "$tried" --arg at "$at" '{status: "delivered", to: $d, delivered_at: $at}')" || { rc=1; continue; }
               ans_due "$key" "$cur" | grep -xF -- "$id" >/dev/null || continue
               ans_again "$key" "$id" || { rc=1; continue; }
               a=$(jq -c --arg id "$id" 'select(.id == $id)' "$f") st=repeat tried=- at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
             elif ! printf '%s' "$a" | jq -e '.begins == true' >/dev/null; then to=$tried
             # It was to begin a round: the ticket's Dispatch now is that one, unless `resume` started a worker in the
             # place of the one tried, which is sent the message as said before.
             elif [ "$cur" = "$tried" ]; then
               warn "deliver: $key: $id has arrived, and the round it was to begin is not seen yet"; rc=1; break
             elif printf '%s' "$facts" | jq -e --arg d "$tried" '.resumed // [] | index([$d])' >/dev/null; then
               ans_again "$key" "$id" || { rc=1; continue; }
               a=$(jq -c --arg id "$id" 'select(.id == $id)' "$f") st=repeat tried=- at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
             else
               to=$cur
               worker_show "$cur" | jq -e '.result | .stage == "input_accepted" or .state == "succeeded"' >/dev/null 2>&1 \
                 || unseen=true OC_OUT=$(jq -nc --arg d "$cur" '{result: {dispatchId: $d}}')   # unseen_start reads it
               if [ "$cur" != "$(printf '%s' "$facts" | jq -r '.dispatch // empty')" ] && [ "$facts" != '{}' ]; then
                 (cmd_record "$key" "$(jq -nc --arg d "$cur" '{dispatch: $d}')") || warn "deliver: $key: its new round $cur could not be recorded; record it by hand"
                 facts=$(cmd_get "$key" 2>/dev/null) || facts='{}'
               fi
             fi ;;
          2) warn "deliver: $key: $id may have arrived already, and Orca cannot be asked now"; rc=1; continue ;;
        esac
      fi
    fi
    # A question kept as a file has no message in Orca to reply to, and its answer takes no Run.
    [ "$mail" != true ] || by=-
    if [ -z "$to" ] && [ "$st" = kept ] && [ "$by" != - ] && [ "$(dispatch_end "$by")" = live ]; then
      printf '%s' "$a" | jq -j '.body + (if .for then "\n\n[message \(.id)]" else "" end)' >"$bf"
      if [ "$env" = true ] && ! ans_set "$key" "$id" "$(jq -nc --arg d "$by" --arg at "$at" '{tried: $d, begins: false, tried_at: $at}')"; then
        warn "deliver: $key: $id is not sent: $f cannot be written"; rc=1; continue
      fi
      orca_bound "$run" orchestration reply --id "$ask" --body-file "$bf" ${from[@]+"${from[@]}"}
      if oc_ok; then to=$by
      else
        why=$(oc_said)
        # The question closed meanwhile, or it took another answer before (relay --again): as mail.
        # So does one from a session that does not hold the Run (inbox answer).
        # Unless Orca has this very reply: it took it, and did not say so.
        if [ "$env" = true ]; then
          msg_arrived "$id" "$by"
          case $? in 0) to=$by ;; 2) warn "deliver: $key: $id may have arrived already, and Orca cannot be asked now"; rc=1; continue ;; esac
        fi
        [ -n "$to" ] || case "${retry#-}$(oc_code)" in dispatch_inactive|answer_conflict|question_not_found|dispatch_not_found) ;;
          trueconsumer_fenced|truedispatch_inactive|trueanswer_conflict|truequestion_not_found|truedispatch_not_found) mail=true ;; *) end=refused ;; esac
      fi
    fi
    if [ -z "$to" ] && [ "$env" = true ] && { [ "$end" = live ] || [ "$end" = done ]; } && k=$(msg_pane "$cur"); then
      why="its pane waits on $(screen_say "$k"), which only the person can answer, there"
    elif [ -z "$to" ] && { [ "$end" = live ] || [ "$end" = done ]; }; then
      printf '%s' "$a" | jq -j '(if .status == "delivered" or .repeat then "Sent again: the worker this went to stopped without a word after it. Skip it if you already acted on it.\n\n" else "" end)
        + (if .again then "This replaces their earlier answer. Stop acting on that one, and take back what you changed on it, by its way back, unless this one says otherwise.\n\n" else "" end)
        + (if .ask == .action then "" else
          (if .adds then "The person adds to what they said on this. It takes nothing back and allows nothing new: what they said before stands."
           elif .on == "report" then "The person'"'"'s word on what your report left them:"
           else "The person'"'"'s answer to a question asked earlier on this ticket:" end) + "\n\n"
        + (.ask_body | split("\n") | map("> " + .) | join("\n")) + "\n\n" end) + .body
        + (if .allows then "\n\n---\nThis lets you do the option it chose, and only that, without asking again. Before each change outside your pull request, write it down: crew.sh inbox did \(.key) <file.json>, a JSON object {\"what\", \"where\", \"on\": \"\(.ask)\", \"back\": \"<the exact way back>\"}. Anything beyond that option is a new question; what cannot be undone goes only as a prepared step." else "" end)
        + (if .for then "\n\n[message \(.id)]" else "" end)' >"$bf"
      # A yes to an action no question asked for: its ask is the action, which Orca knows nothing of.
      for_ask=(--for "$ask"); [ "$ask" != "$aid" ] && [ "$mail" != true ] || for_ask=()
      if [ "$env" = true ] && ! ans_set "$key" "$id" "$(jq -nc --arg d "$cur" --arg e "$end" --arg at "$at" '{tried: $d, begins: ($e == "done"), tried_at: $at}')"; then
        warn "deliver: $key: $id is not sent: $f cannot be written"; rc=1; continue
      fi
      orca_bound "$(printf '%s' "$facts" | jq -r --arg r "$run" '.run // $r')" orchestration send --to "dispatch:$cur" ${for_ask[@]+"${for_ask[@]}"} \
        --subject "$key: the person's answer" --body-file "$bf" ${from[@]+"${from[@]}"}
      sent=ok
      if [ "$env" = true ]; then
        sent=$(ev_receipt "$OC_OUT")
        # No clear answer: is it there?
        if [ -z "$sent" ]; then
          msg_arrived "$id" "$cur"
          # One that was to begin a round is noted at the next look, once that round is seen: Orca may have begun it
          # even when it has no message.
          case $? in 0) [ "$end" = done ] || sent=ok OC_OUT='{"ok":true}' ;; 1) [ "$end" = done ] || sent=refused ;; esac
          if [ -z "$sent" ] && [ "$end" = done ]; then
            warn "deliver: $key: $id was sent, and the round it was to begin is not seen yet"; rc=1; break
          fi
        fi
        case "$sent" in unseen) unseen=true ;; refused) ans_set "$key" "$id" '{"tried": null}' ;; esac
      fi
      if [ "$sent" != refused ] && oc_ok; then
        to=$(printf '%s' "$OC_OUT" | jq -r '.result.dispatchId // empty | strings | select(test("^ctx_."))')
        [ -n "$to" ] || to=$cur
        if [ "$to" != "$(printf '%s' "$facts" | jq -r '.dispatch // empty')" ] && [ "$facts" != '{}' ]; then
          (cmd_record "$key" "$(printf '%s' "$OC_OUT" | jq -c --arg d "$to" '{dispatch: $d}
            + (if (.result.taskId // "" | tostring | test("^task_.")) then {task: .result.taskId} else {} end)')") \
            || warn "deliver: $key: the answer went to $to, which could not be recorded; record it by hand"
          facts=$(cmd_get "$key" 2>/dev/null) || facts='{}'
        fi
        cur=$to end=live
      else why=$(oc_said)
      fi
    fi
    if [ -z "$to" ]; then
      [ "$end" != refused ] || end=$([ -n "$cur" ] && dispatch_end "$cur" || echo lost)
      [ -n "$why" ] && [ "$end" != lost ] || why="its worker is gone${cur:+ ($cur)}; crew.sh resume $key starts it again and sends this${why:+ ($why)}"
      warn "deliver: $key: the answer to $ask is not delivered: $why"
      rc=1; continue
    fi
    if [ -n "$unseen" ]; then
      why="what you said may not have reached its worker: $(unseen_start)"
      warn "deliver: $key: $why"
      ! inbox_on || pass_stand "$key" "unseen $to" "$(inbox_place "$(facts_root "$facts")")" "$key: $why" "crew.sh inbox thread $id" "$why" || rc=1
    fi
    ans_set "$key" "$id" "$(jq -nc --arg to "$to" --arg u "$unseen" --arg now "$([ "$env" = true ] && [ "$tried" != - ] && printf '%s' "$at" || date -u +%Y-%m-%dT%H:%M:%SZ)" '{status: "delivered", to: $to, delivered_at: $now} + (if $u != "" then {unseen: true} else {} end)')" \
      || { warn "deliver: $key: the answer to $ask was sent to $to, but could not be marked: $f"; rc=1; }
    [ "$aid" = - ] || [ ! -f "$(act_meta "$key" "$aid")" ] || act_set "$(act_meta "$key" "$aid")" '{"delivered": true}'
    # The ask answered, a report on the ticket's dues. Orca took the answer, but this session wrote
    # it, so the report claims no confirmed result.
    [ "$st" != kept ] || ticket_report "$key" "$(printf '%s' "$a" | jq -c --arg to "$to" '{crew: "relay", ask, dispatch: $to,
      did: ("the person'"'"'s answer was relayed to the worker: " + .question)} + (if .action then {action} else {} end)')"
    printf 'delivered %s %s → %s\n' "$key" "$ask" "$to"
  done
  rm -f "$bf"
  # Kept, for Orca could not say whether it was heard: ans_due said so.
  ! jq -se 'any(.[]; .status == "kept" and .unsure == true)' "$f" >/dev/null 2>&1 || rc=1
  exit "$rc"
)
