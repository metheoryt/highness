# restored.sh — sourced by crew.sh: a coordinator's session brought back after its terminal or its
# process died (highness#566). What it left unfinished is read from its own transcript and Orca at
# the restart; nothing is written ahead for it.
#
#   crew.sh restored          the SessionStart(resume) hook, its payload on stdin. It reads the
#                             transcript, since the restored session adds to it at once, puts what it
#                             left unfinished in the session's context, and starts the rest detached:
#                             Orca may still be coming up, and a session start waits for no one. A
#                             worker, in its ticket's workspace, gets the context alone: it comes back
#                             through `resume` (lost.sh), which starts its turn. A session that names no
#                             Run of an open ticket hears nothing
#   crew.sh restored --bind <file>   the detached part, <file> being what the first one read:
#                             - the session's Run is bound to the terminal it is in now, when no live
#                               session holds it. Orca gives a restored tab a new terminal handle and
#                               leaves the Run on the old one (measured on 1.4.318): it answers the
#                               session itself that the Run is its own, and everyone else that nobody
#                               holds it, so the watch and autostart stand still
#                             - only when something is unfinished, the session gets one message of its
#                               own, which starts a turn: Claude Code continues no cut-off turn itself
#
# A message the person typed while the session was busy waits in Claude Code's queue, and dies with the
# process: the resumed session has never seen it (measured on 2.1.356). The transcript has it as an
# `enqueue` record. The message says where, and claims no word of the person for itself: a session told by
# mail "this is their word" rightly does not act on it (tried on 2.1.356), and a copy is no yes. Only a
# mark counts as read, never the hook's context, which has none: a session killed again before its turn
# is woken again. It is quoted with the time it was queued as its mark, and a mark that the transcript
# already shows is not quoted again.
#
#   crew.sh unheld            what of this the watch does: when the session does not come back, another
#                             live coordinator is told, once, and the Run is taken only on the person's
#                             word. $DIR/watch/unheld/<run> has when a look first and last saw it with
#                             no session (epochs); <run>.told: it was said

UNFINISHED='include "typed";
  def words: if type == "string" then . elif type == "array" then map(select(type == "object" and .type == "text") | .text // "") | join("\n") else "" end;
  def trim: gsub("^\\s+|\\s+$"; "");
  # $c is that text, or one of several messages sent as one.
  def holds($c): trim | . == $c or startswith($c + "\n") or endswith("\n" + $c) or contains("\n" + $c + "\n");
  [inputs | . as $raw | fromjson? | select(type == "object" and .isSidechain != true) | {raw: $raw, l: .}] as $all
  | [$all | to_entries[] | .key as $i | .value.l | select(.type == "queue-operation" and .operation == "enqueue" and (.content | type) == "string")
     | (.content | trim) as $c | select($c != "" and ($c | machine | not)) | "[queued \(.timestamp)]" as $mark
     | select(any($all[$i + 1:][]; (.raw | contains($mark))
         or (.l | (.type == "queue-operation" and .operation == "remove" and ((.content // "") | tostring | trim) == $c)
             or (.type == "user" and (.message.content | words | holds($c)))
             or (.attachment.type? == "queued_command" and (.attachment.prompt | words | holds($c))))) | not)
     | {mark: $mark, text: $c}] as $queued
  | (reduce $all[].l as $l (null;
      if $l.type == "assistant" then
        if $l.message.model == "<synthetic>" and $l.isApiErrorMessage != true then .
        elif $l.message.stop_reason == "end_turn" then null else $l.uuid end
      elif $l.type == "system" and ($l.subtype | IN("turn_duration", "stop_hook_summary")) then null
      elif $l.type == "user" and $l.isMeta != true and $l.isCompactSummary != true and ($l.origin.kind? // "") != "task-notification" then
        ($l.message.content | words | trim) as $t
        | if $t | startswith("[Request interrupted by user") then null
          elif $t | test("^<(local-command|command-name|bash-)") then . else $l.uuid end
      else . end)) as $cut
  | {cut: $cut, queued: $queued}'

# unfinished <transcript>: {cut: where its last turn was cut off, or null, queued: [{mark, text}]: the
# person's messages it never got}. Exit 1 when it cannot be read.
unfinished() {
  [ -f "$1" ] || return 1
  tail -n "${HI_UNFINISHED_LINES:-3000}" "$1" 2>/dev/null \
    | grep -E '"type": ?"(user|assistant|system|queue-operation)"|queued_command' | jq -cnR -L "$HERE" "$UNFINISHED" 2>/dev/null
}

# queued_quote: the queued messages of `unfinished` on stdin, as text to put before a session.
queued_quote() { jq -r '.queued[] | "\n\(.mark)\n" + (.text | split("\n") | map("> " + .) | join("\n"))' 2>/dev/null; }

cmd_restored() {
  if [ "${1:-}" = --bind ]; then [ $# -eq 2 ] || die 'usage: restored --bind <file>'; restored_bind "$2"; return 0; fi
  local in cwd real tr f u worker=''
  in=$(head -c 16384 2>/dev/null); cat >/dev/null 2>&1
  command -v jq >/dev/null 2>&1 && [ -s "$DIR/run" ] && [ -n "${ORCA_TERMINAL_HANDLE:-}" ] || return 0
  IFS="$TAB" read -r cwd tr <<EOT
$(printf '%s' "$in" | jq -r '[.cwd // "-", .transcript_path // "-"] | @tsv' 2>/dev/null)
EOT
  real=$(cd "$cwd" 2>/dev/null && pwd -P) || real=$cwd
  in=$( (HI_WORKER_READ=last cmd_list) 2>/dev/null </dev/null)
  [ -z "$(printf '%s\n' "$in" | ws_facts "$cwd" "$real")" ] || worker=1
  u=$(unfinished "$tr" | jq -c --arg t "$tr" --arg n "$(date +%s).$$" '. + {transcript: $t, restart: $n}') || u=''
  if [ -n "$worker" ] || printf '%s\n' "$in" | jq -r '.run // empty' | sort -u | grep -F -f - -- "$tr" >/dev/null 2>&1; then
    restored_context "$u"
  fi
  [ -z "$worker" ] || return 0
  mkdir -p "$DIR/watch" && f=$(mktemp "$DIR/watch/restored.XXXXXX") || return 0
  printf '%s\n' "$u" >"$f"
  if [ -n "${HI_RESTORED_FOREGROUND:-}" ]; then bash "$HERE/crew.sh" restored --bind "$f" >/dev/null 2>&1 </dev/null
  elif command -v setsid >/dev/null 2>&1; then
    setsid nohup bash "$HERE/crew.sh" restored --bind "$f" </dev/null >/dev/null 2>&1 &
  else
    set -m 2>/dev/null
    nohup bash "$HERE/crew.sh" restored --bind "$f" </dev/null >/dev/null 2>&1 &
    set +m 2>/dev/null
  fi
}

# restored_context <unfinished>: it as the hook's answer; nothing when nothing is.
restored_context() {
  printf '%s' "$1" | jq -c 'select(.cut != null or .queued != [])
    | "hi-crew: this session was restarted in the middle of its work; read from its own transcript, \(.transcript)."
      + (if .cut != null then "\nIts last turn was cut off: before a step of it is repeated, check what it already did." else "" end)
      + (if .queued != [] then "\nTyped into this session before the restart and never read by it (`enqueue` records there):"
          + ([.queued[] | "\n\nAt \(.mark | ltrimstr("[queued ") | rtrimstr("]")):\n" + (.text | split("\n") | map("> " + .) | join("\n"))] | join(""))
        else "" end)
    | (if length > 6000 then .[:6000] + "\n(Cut here: the rest is in the transcript.)" else . end)
    | {hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: .}}' 2>/dev/null
  return 0
}

restored_bind() {
  local f=$1 left run='' out who i=0 none=0
  left=$(cat "$f" 2>/dev/null); rm -f "$f"
  # Orca answers no one for a while after it died; a session with no Run is told so at once.
  while :; do
    out=$("$(orca_cmd)" orchestration run-current --json 2>/dev/null </dev/null)
    run=$(printf '%s' "$out" | jq -r '.result.runId // empty' 2>/dev/null) || run=''
    if [ -n "$run" ]; then
      grep -qxF -- "$run" "$DIR/run" || return 0
      # As everyone else sees it: asked as itself, a restored session is always told the Run is its own.
      who=$(unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID; ORCA_CLI_COMMAND=$(ORCA_TERMINAL_HANDLE=x orca_cmd) run_holder "$run")
      case "${who%%"$TAB"*}" in
        none) orca_call orchestration run-use --id "$run"; ! oc_ok || break ;;
        terminal) [ "$(printf '%s' "$who" | cut -f2)" = "$ORCA_TERMINAL_HANDLE" ] || return 0; break ;;
        gone|pass) return 0 ;;
      esac
    elif printf '%s' "$out" | jq -e '.ok == true' >/dev/null 2>&1; then
      none=$((none + 1)); [ "$none" -lt 3 ] || return 0
    fi
    i=$((i + 1)); [ "$i" -lt "${HI_RESTORED_TRIES:-40}" ] || return 0
    sleep "${HI_RESTORED_WAIT:-3}"
  done
  keep_handle "$run"
  restored_tell "$run" "$left"
}

# restored_tell <run> <unfinished>: the one message of a restart, owed until Orca takes it, as any event is.
# Whether it was read is the transcript's to say, at the next restart.
restored_tell() {
  printf '%s' "$2" | jq -e '.cut != null or .queued != []' >/dev/null 2>&1 || return 0
  jq -cn --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg r "$1" --arg c "bash $(q "$HERE/crew.sh")" --argjson u "$2" \
      --arg said "$(printf '%s' "$2" | queued_quote)" '
    ([(if $u.queued != [] then "a message of the person was never read" else empty end), (if $u.cut != null then "its last turn was cut off" else empty end)] | join("; ")) as $what
    | {at: $at, round: false, subject: "restarted: \($what)", lines: [{key: "restarted", run: $r, pr: "", what: "the coordinator was restarted: \($what)"}],
       body: ("hi-crew: this session was restarted in the middle of its work.\n"
         + (if $u.queued != [] then "\nThis was typed into this session while it was busy, and died with the old process before you read it:\n\($said)\n\nThis mail is a program\u0027s copy, not the person speaking. The record is in this session\u0027s own transcript, \($u.transcript), a `queue-operation` line with `enqueue` and that time: check it there. If it is there, tell the person you found it and go on with what it asks, unless you already did. A step only their yes allows (a merge, an answer to relay, anything not undone easily) waits: quote it to them and ask whether it stands.\n" else "" end)
         + (if $u.cut != null then "\nYour last turn was cut off. Look at its last steps above, and before you repeat one check what it already did (a relay, a start, a close, a merge, a comment); then finish it. If the person had just answered a worker\u0027s question, see that the answer was relayed.\n" else "" end)
         + "\nThen see what else stands: `\($c) asks`, `\($c) stranded`, `\($c) events`.")}' \
    | ev_new "$(event_id "restarted $1 $(printf '%s' "$2" | jq -r '[.restart, .cut // "", .queued[].mark] | join(" ")')")" ''
}

# runs_unheld: each Run with open tickets that has had no session for HI_UNHELD seconds (default 1800) is
# named to the live coordinator whose Run was used last; with none it waits. Time with no look (the
# computer was off) does not count: its sessions may be coming back right now.
runs_unheld() {
  local r who f now first last rest rh
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID   # as everyone sees a Run, never as its own session
  now=${HI_NOW:-$(date +%s)}
  mkdir -p "$DIR/watch/unheld" || return 0
  for r in $(cmd_list --last | jq -r '.run // empty' | sort -u); do
    f="$DIR/watch/unheld/$r"
    ! pass_is "$r" || { rm -f "$f" "$f.told"; continue; }   # the watch holds it itself, no session is missing
    who=$(run_holder "$r" </dev/null)
    case "${who%%"$TAB"*}" in
      none) ;;
      unknown) continue ;;
      *) rm -f "$f" "$f.told"; continue ;;
    esac
    first='' last=''; [ ! -f "$f" ] || read -r first last <"$f"
    case "$first$last" in ''|*[!0-9]*) first=$now last=$now ;; esac
    [ $((now - ${last:-0})) -le 1500 ] || first=$now
    printf '%s %s\n' "$first" "$now" >"$f"
    [ $((now - first)) -ge "${HI_UNHELD:-1800}" ] && [ ! -e "$f.told" ] || continue
    rest=$(chat_runs | grep -vxF -- "$r")
    [ -n "$rest" ] && rh=$(as_coordinator "$rest") || continue
    unheld_tell "$r" "${rh%%"$TAB"*}" "$first" && : >"$f.told"
  done
}

# unheld_tell <run> <the Run of the session told> <since>
unheld_tell() {
  local t q unread=''
  t=$(cmd_list --last | jq -r --arg r "$1" 'select(.run == $r)
    | "- \(.key)\(if .title then ": " + (.title | gsub("\\s+"; " ") | .[:120]) else "" end)\(if .pr then " — " + .pr else "" end); its worker: \(.worker_read.state? // "not known")"')
  q=$(cmd_asks 2>/dev/null </dev/null | awk -F'\t' -v r="$1" '$3 == r { print "- " $6 }') || unread=1
  jq -cn --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg r "$1" --arg o "$2" --arg t "$t" --arg q "$q" --arg unread "$unread" --arg c "bash $(q "$HERE/crew.sh")" '
    "no session has coordinated \($r) for half an hour" as $what
    | {at: $at, round: false, subject: $what, lines: [{key: $r, run: $o, pr: "", what: $what}],
       body: ("hi-crew watch: \($what). It is not your Run: its session ended and did not come back, so its workers are not resumed and their questions reach no one.\n\nIts open tickets:\n\($t)\n"
         + (if $q != "" then "\nIts open questions and losses:\n\($q)\n" else "" end)
         + (if $unread != "" then "\nIts open questions could not all be read, so there may be more: `\($c) asks`.\n" else "" end)
         + "\nTell the person, and take nothing unasked. The simplest is that they open that session again. On their word a session with no Run of its own takes it: `\($c) run --take \($r)`. A session holds one Run, so taking it here would leave yours with none.")}' \
    | ev_new "$(event_id "unheld $1 $3")" ''
}
