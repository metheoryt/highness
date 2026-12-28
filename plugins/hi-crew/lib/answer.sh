# answer.sh — sourced by crew.sh: what waits for the person (inbox.sh) is answered from any session, and what
# was changed on an answer is written down with its way back (highness#648; docs/domain.md, Inbox).
#
#   crew.sh inbox answer <id> [--head <sha> | --again] <reply-file>   the person's answer to an item, given in this
#                                session, whoever holds the worker's Run. By the item's kind:
#       a question    relay's reply file (crew.sh). With as many `points` as the item has, or none and a
#                     top-level `reply` that takes every recommendation; the options are the item's own
#       a step        a yes with --head <the HEAD action-show printed>; without it a no, in their words
#       a report      {"body", "reply"}: sent to the ticket's worker while the ticket is open, else kept
#       regular work  {"answer": "keep"|"narrow"|"drop", "reply"}: is it still needed (jobs-look.sh)
#       a finding     {"answer": "yes"|"no", "reply"}
#                     Kept in answers.sh first, then mailed to the ticket's current Dispatch; that takes no Run.
#                     A worker that is gone gets it with its next Dispatch. Exit 3, nothing sent: it was
#                     answered already; says what and when. --again: a question's second answer, on the
#                     person's word. --add: a further word on an answer that stands (message.sh)
#   crew.sh inbox did <KEY> <file.json>    before a change outside a pull request, and before the worker merges its
#                                own: {what, where, on, departs, back}. On its own authority it names the rung's id,
#                                and is refused when the authority list, read now, leaves that to the person. Prints
#                                its id
#   crew.sh inbox undone <id> '<how>' [--not-done]   that change was taken back, or never made
#   crew.sh inbox done [--since <when>] [--root <dir>] [--all]   what was decided and changed without the person, in
#                                one place of work (done.jq): what left its ticket or plan first, each with its way
#                                back, the merges counted by goal. <when>: 3d, 12h, or a UTC date or time (7d)
#
# A question asked by a worker that started with crew.inbox on (its ticket's facts have asks: "file") is only a
# file: `by_file` in it, `asked_at` and `asked_text`. inbox_merge gives it, and the answer sent to it, to every
# reader of Orca's messages in their shape, so there is one way to look for an open question. An open one is
# the ticket's, whichever Dispatch asked: a worker resumed since still waits for it.
#
# A change is a `report` in the log (crew "did"; "undone" names it), so it outlives its ticket.

# inbox_files: the files that may hold a question kept as one, and the answers that went by mail, one a line.
inbox_files() {
  local f all=()
  for f in "$DIR"/inbox/*/q-*.json "$DIR"/actions/*/*.json "$DIR"/answers/*.jsonl; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -eq 0 ] || grep -lE '"(by_file|mail)": *true' "${all[@]}"
  return 0
}

# inbox_merge <runs json array> <files> (Orca's whole answer on stdin): its messages of those Runs, and the
# questions kept as files with the answers mailed. Prints nothing when either cannot be read, so whoever acts on
# "no open question" waits. `unsure`: Orca's mail does not reach back to that question or answer.
inbox_merge() {
  local f raw q='' a t
  raw=$(cat)
  while IFS= read -r f; do
    case "$f" in
      "$DIR"/answers/*) a=$(jq -c 'select(.mail == true and .status == "delivered") | {id, key, ask, at: .delivered_at, to, body}' "$f") ;;
      *) a=$(jq -c '(.item // .) as $i | select($i.by_file == true and $i.closed == null)
          | {id, key: (.ticket // .key), at: .asked_at, title: $i.title, body: $i.asked_text, asker: $i.asker}' "$f") ;;
    esac || { warn "$f cannot be read, so what waits for the person is not known"; return 1; }
    q="$q$a$NL"
  done <<EOT
$2
EOT
  t=$(cmd_list --last) || return 1
  printf '%s' "$raw" | jq -c --slurpfile runs <(printf '%s' "$1") --slurpfile k <(printf '%s' "$q") --slurpfile t <(printf '%s' "$t") '
    select(.ok != false) | (.result.messages // []) as $all | $runs[0] as $runs
    | ($t | map({(.key): .}) | add // {}) as $t | ([$k[] | select(.ask) | {(.ask): .}] | add // {}) as $sent
    | ([$all[].created_at | strings] | min) as $from
    | ($all | map(select(.run_id as $r | $runs | index($r))) | map(. + {dispatch: ((.payload // "{}" | fromjson? // {}) .dispatchId // "")}))
      + [$k[] | . as $m | $t[.key] as $f | select($f != null and ($f.run as $r | $runs | index($r)))
          | {id, item_ticket: .key, run_id: $f.run, created_at: .at, body}
            + (if ($all | length) >= 500 and $from > $m.at then {unsure: true} else {} end)
            + (if .ask then {type: "status", thread_id: .ask, dispatch: ""}
               else {type: "question", thread_id: .id, subject: .title, asker, dispatch: ($sent[.id].to // $f.dispatch // "")} end)]'
}

# inbox_message <KEY> <id>: that item as the message an answer goes to, read from its file alone; exit 1 when it is
# none that is answered by mail (one a worker asked through Orca has its own message there).
inbox_message() {
  local f it
  case "$2" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
  for f in "$DIR/inbox/$1/$2.json" "$DIR/actions/$1/$2.json"; do [ -f "$f" ] && break; done
  [ -f "$f" ] || return 1
  it=$(jq -c 'if .kind == "question" then select(.by_file == true) elif .kind == "report" then . else select(.item != null) | {id, kind: "step", ticket: .key, at: .prepared_at, asked_at} + .item end' "$f") && [ -n "$it" ] || return 1
  jq -nc --slurpfile i <(printf '%s' "$it") --slurpfile f <(cmd_get --last "$1" 2>/dev/null) --rawfile b <(inbox_text "$it") '
    $i[0] as $i | ($f[0] // empty) as $f | {id: $i.id, item_ticket: $i.ticket, undoable: ($i.kind == "question" and $i.undoable == true), type: "question", run_id: ($f.run // null),
      dispatch: ($f.dispatch // null), created_at: ($i.asked_at // $i.at), subject: $i.title, body: ($i.asked_text // "\($b)\n\n[item \($i.id)]")}'
}

# ask_tell <KEY> <facts> <id> <title> <text>: the coordinator, if there is one, hears of a question kept as a file: an
# event (events.sh), so it is ordinary mail that wakes it, and is tried again at each look until Orca takes it.
# From no terminal of the worker's: a worker's own status to its coordinator wakes no one.
ask_tell() (
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  HI_NO_BIND=1; export HI_NO_BIND
  jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg k "$1" --arg i "$3" --arg t "$4" --arg b "$5" --arg r "$(fact "$2" run)" \
    --arg p "$(printf '%s' "$2" | jq -r ".pr // ($WS_PATH)")" '{at: $at, round: false, cause: "news", subject: "\($k) asks: \($t)",
      body: "hi-crew question: the worker of \($k) waits for the person. It is kept in their inbox, and any session of theirs can answer it. Show it, say first where you disagree, and answer with: crew.sh inbox answer \($i) <reply-file>\n\n\($b)\n\n[item \($i)]",
      lines: [{key: $k, run: $r, pr: $p, what: "asks (\($i)): \($t)"}]}' \
    | timed "${HI_ASK_TELL_LIMIT:-60}" ev_new "ask-$3" ''
)

# ask_drop: a question answered since, whose mail to the coordinator Orca has not taken yet, is not sent any more.
ask_drop() {
  local f id open=''
  for f in "$DIR"/watch/due/ask-*.json; do
    [ -f "$f" ] || continue
    [ -n "$open" ] || { open=$(inbox_open) || return 0; open="$NL$(printf '%s\n' "$open" | jq -r .id)$NL"; }
    id=${f##*/ask-}; id=${id%.json}
    case "$open" in *"$NL$id$NL"*) ;; *) rm -f "$f" ;; esac
  done
}

# answers_again: the watch sends what was kept for a worker that lives, which Orca did not take at the time, or of which
# it could not say whether a worker lost since had heard it. Orca is asked about no other answer.
answers_again() {
  local f key
  for f in "$DIR"/answers/*.jsonl; do
    [ -f "$f" ] && jq -se 'any(.[]; (.mail == true or .retry == true or .for != null) and .status == "kept")' "$f" >/dev/null 2>&1 || continue
    key=${f##*/}; key=${key%.jsonl}
    cmd_get --last "$key" >/dev/null 2>&1 && deliver "$key" >/dev/null 2>&1 </dev/null
  done
  return 0
}

# --- the person's own words

# own_transcript: the transcript of the Claude Code session this runs in.
own_transcript() {
  local s=${CLAUDE_CODE_SESSION_ID:-} d f
  case "$s" in ''|*[!A-Za-z0-9-]*) return 1 ;; esac
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    f=$(ls -t "$d"/projects/*/"$s.jsonl" 2>/dev/null | sed -n 1p)
    [ -z "$f" ] || { printf '%s\n' "$f"; return 0; }
  done <<EOT
${CLAUDE_CONFIG_DIR:-}
$(claude_dirs)
EOT
  return 1
}

# own_worker: this session was started by a brief of Orca's, so what is typed in it is not the person's word.
own_worker() {
  local f; f=$(own_transcript) || return 1
  sed -n 1,80p "$f" | jq -nRe -L "$HERE" 'include "typed"; [inputs | fromjson? | objects | select(.type == "user" and .isMeta != true)
    | .message.content | body | clean | select(. != "")][0] // "" | worker' >/dev/null 2>&1
}

# own_yes <meta> <head> <reply json>: the person's yes to that step in this session's transcript, as {session, message,
# at, text}: the last thing they said after action-show printed this step at this script and HEAD, whole and equal to a
# `reply` of the file. Dies saying what is missing. No script can tell a yes from a no: the words are kept with the run.
own_yes() {
  local f out no='not run, nothing sent: this step cannot be undone, so a yes counts only as the person'"'"'s own words in this session'
  f=$(own_transcript) || die "relay: $no, and this session has no Claude Code transcript to find them in"
  ! own_worker || die "relay: $no; this session is a worker's"
  out=$(jq -nRc -L "$HERE" --slurpfile a "$1" --arg h "$2" --slurpfile r <(printf '%s' "$3") --arg s "$CLAUDE_CODE_SESSION_ID" 'include "typed";
    def norm: gsub("\\s+"; " ") | trim;
    $a[0] as $a | ([$r[0] | .reply, (.points // [])[].reply] | map(strings | norm | select(. != ""))) as $words
    | reduce (inputs | fromjson? | objects) as $e ({};
        if ($e.isSidechain != true) and ($e.message.content? | type) == "array" and any($e.message.content[] | objects | select(.type == "tool_result") | .content | body;
          contains("action \($a.id) of \($a.key):") and contains("sha256 \($a.sha256)") and contains("HEAD now \($h)")) then {shown: true}
        elif .shown then ([$e | said[] | norm]) as $t | if $t == [] then . else .last = {at: $e.timestamp, message: $e.uuid, texts: $t} end
        else . end)
    | if .shown | not then {no: "crew.sh action-show \($a.key) \($a.id) was not shown in this session at the HEAD \($h[:12]): show it, then ask"}
      elif .last == null then {no: "they have said nothing here since it was shown"}
      else .last as $l | first($l.texts[] | select(. as $t | any($words[]; . == $t))) // null
        | if . == null then {no: "the last thing they said since it was shown is \($l.texts | join(" / ") | .[:300] | tojson): put it whole and unchanged as `reply`, if it is a yes to this step"}
          else {session: $s, message: $l.message, at: $l.at, text: .} end end' "$f") && [ -n "$out" ] || die "relay: $no, and its transcript could not be read"
  [ -z "$(fact "$out" no)" ] || die "relay: $no: $(fact "$out" no)"
  printf '%s\n' "$out"
}

# --- an answer

# answer_said <KEY> <item id> [<message id>]: the answer it has, in words; exit 1 when it has none.
answer_said() {
  local f; f=$(ans_file "$1")
  [ -f "$f" ] || return 1
  jq -rs --arg i "$2" --arg m "${3:-$2}" "$JQ_ITEM"'[.[] | select(.status != "superseded" and (.ask == $i or .ask == $m or .action == $i or (.ask_body | item_of) == $i))] | last // empty
    | "\(.at): \([.choices[] | .picked // .reply // empty | tostring] | unique | join(", ") | if . == "" then "" else . + ". " end)\(.body | .[:600])"' "$f" | grep .
}
# answer_twice <what the first was>
answer_twice() { warn "nothing sent: it was answered already, $1"; exit 3; }

inbox_cmd_answer() {
  local usage='usage: inbox answer <id> [--head <sha> | --again | --add] <reply-file>' id=${1:-} head='' again='' add='' file f it kind key said='' msg rc tmp
  case $# in 2) file=$2 ;; 3) case "$2" in --again) again=$2 ;; --add) add=1 ;; *) die "$usage" ;; esac; file=$3 ;; 4) [ "$2" = --head ] && [ -n "$3" ] || die "$usage"; head=$3 file=$4 ;; *) die "$usage" ;; esac
  [ -f "$file" ] && it=$(jq -ce 'select(type == "object")' "$file" 2>/dev/null) || die "inbox answer: the reply file is not a JSON object: $file"
  ! own_worker || die "inbox answer: this session is a worker's, and an answer is the person's own. If they answered here: crew.sh inbox settled $id '<how>'"
  # An answered finding or entry has no file any more.
  if ! f=$(inbox_file 'inbox answer' "$id" 2>/dev/null); then
    said=$(finding_said "$id"); [ -n "$said" ] || said=$(od_said "$id"); [ -z "$said" ] || answer_twice "$said"
    inbox_file 'inbox answer' "$id" >/dev/null || exit 2
  fi
  # From here on nothing takes a Run: the one this session holds would be lost.
  HI_NO_BIND=1 ANSWERING=1; export HI_NO_BIND
  kind=$(jq -r 'if .item then "step" else .kind end' "$f"); key=$(jq -r '.ticket // .key // empty' "$f")
  [ -n "$kind" ] || die "inbox answer: $id cannot be read: $f"
  [ -z "$head" ] || [ "$kind" = step ] || die "inbox answer: --head is a yes to a prepared step, and $id is a $kind"
  [ -z "$again" ] || [ "$kind" = question ] || die "inbox answer: --again is a second answer to a question, and $id is a $kind"
  [ -z "$add" ] || { inbox_add "$id" "$it" "$f" "$kind" "$key"; return; }
  case "$kind" in
    finding) answer_finding "$id" "$it"; return ;;
    entry) answer_entry "$id" "$it"; return ;;
    job) [ "$(jq -r .cause "$f")" = needed ] || die "inbox answer: $id is work not done, no question: act on what it names. It goes away with the result; once in hand: crew.sh inbox seen $id"
      bash "$HERE/jobs.sh" answer "$(jq -r .job "$f")" "$(fact "$it" answer)" "$(fact "$it" reply)"; return ;;
    sheet) die "inbox answer: $id is the weekly sheet: each line has its own yes or no, crew.sh weekly answer <line> yes|no '<their words>' (crew.sh inbox show $id)" ;;
    stand) die "inbox answer: $id is what stands still, no question: act on what it names. It goes away with its cause; once in hand: crew.sh inbox seen $id" ;;
  esac
  msg=$id
  if [ "$kind" = question ] && ! jq -e '.by_file == true' "$f" >/dev/null; then
    msg=$(fact "$(cat "$f")" ask); [ -n "$msg" ] || msg=$(inbox_arrived "$id" | cut -f1)
    # Answered there with no relay, and no look has closed it yet.
    [ -n "$again" ] || [ -z "$msg" ] || said=$(ev_mail | jq -r --arg i "$msg" "$JQ_ANSWER"'map(select(answers({id: $i}))) | first // empty | "\(.created_at), in Orca itself: \(.body // .subject // "" | .[:600])"')
    [ -z "${said:-}" ] || answer_twice "$said"
    [ -n "$msg" ] || die "inbox answer: $id was asked through Orca, and its message is not found there"
  fi
  [ -n "$again" ] || ! said=$(answer_said "$key" "$id" "$msg") || answer_twice "$said"
  said=$(jq -r '(.closed // .item.closed // empty) | "\(.at): \(.how)"' "$f")
  # Answered in Orca is an answer all the same, so it can be given anew.
  # And one that was sent on to other work can still be answered by the person.
  case "$again$said" in --again*': answered in Orca'|--again*': sent on to '*) said='' ;; esac
  [ -z "$said" ] || answer_twice "$said"
  [ "$kind" != step ] || [ "$(jq -r .status "$f")" = prepared ] || answer_twice "$(act_said "$f")"
  if ! cmd_get --last "$key" >/dev/null 2>&1; then
    [ "$kind" = report ] || die "inbox answer: $key is closed, so no worker waits for this"
    said=$(printf '%s' "$it" | jq -r '.reply // .body // empty'); [ -n "$said" ] || die 'inbox answer: the reply file has no "reply"'
    (cmd_choice "$key" "$(jq -nc --arg i "$id" --arg r "$said" --arg q "$(jq -r .left "$f")" '{question: $q, recommended: null, took: "own", picked: null, reply: $r, item: $i}')") || exit 2
    msg_note "$key" "$f" "$it" || die "inbox answer: could not keep the words in $(ans_file "$key")"
    inbox_close "$f" "answered: $said" || die "inbox answer: could not close $id"
    printf 'kept: %s is closed, so no worker is sent it. What is still to do needs a ticket\n' "$key"
    return 0
  fi
  if [ "$kind" = question ]; then it=$(answer_points "$it" "$f") || exit 2; fi
  if [ "$kind" = step ] && [ -z "$head" ]; then
    # Asked through Orca, its question there is what the no answers. As a choice it is told to the next worker.
    msg=$(inbox_arrived "$id" | cut -f1); [ -n "$msg" ] || msg=$id
    it=$(printf '%s' "$it" | jq -c --arg q "The prepared step $id: $(jq -r .item.title "$f")" '. + {points: [{question: $q, recommended: null, took: "own", picked: null, reply: (.reply // .body)}]}') || exit 2
  fi
  tmp=$(mktemp "${TMPDIR:-/tmp}/hi-crew-answer.XXXXXX") || die 'inbox answer: no temp file'
  printf '%s\n' "$it" >"$tmp"
  if [ -n "$head" ]; then (cmd_relay "$key" --action "$id" --head "$head" "$tmp"); rc=$?
  else (cmd_relay "$key" --id "$msg" $again "$tmp"); rc=$?; fi
  rm -f "$tmp"
  [ "$rc" -ne 0 ] || [ "$kind" != report ] || inbox_close "$f" answered || warn "inbox answer: $id was answered, but could not be closed"
  return "$rc"
}

# answer_points <reply json> <item file>: the reply with the item's own question, options and recommendation in each
# point. Refused when a point is left out, names another question than the item's at its place, or takes what is no option.
answer_points() {
  local out
  out=$(jq -nc --slurpfile r <(printf '%s' "$1") --slurpfile i "$2" "$JQ_LOWER"'def nm: tostring | lower | gsub("^\\s+|\\s+$"; "");
    def sq: nm | gsub("\\s+"; " ");
    def stray($g; $p): first(range($g | length) as $n | ($g[$n].question // "" | sq) as $s | select($s != "" and $s != ($p[$n].question | sq)) | $n) // null;
    ($i[0].work // {}) as $w | def after($n): first($w.answers[]? | select(.point == $n + 1) | .pick) // null;
    $r[0] as $r | ($i[0].points // []) as $p | ($r.points // []) as $g
    | if $p == [] then $r
      elif ($g | type) != "array" or ($g != [] and ($g | length) != ($p | length)) then {no: "it has \($p | length) points, in this order: \([$p[].question] | join(" | ")). Give each its own"}
      elif $g == [] and ($r.reply // "") == "" then {no: "no points, and no reply that takes every recommendation"}
      # Points are taken by position, so one that names another question would be recorded against this one (highness#729).
      elif stray($g; $p) != null then stray($g; $p) as $n
        | {no: "point \($n + 1) answers \"\($g[$n].question)\", and point \($n + 1) of the item is \"\($p[$n].question)\". Its points, in this order: \([$p[].question] | join(" | ")). Put each answer to its own, the question word for word"}
      else [range($p | length) as $n | $p[$n] as $q | ($g[$n] // {}) as $a
          | $a + (if $a.took == null and $a.picked != null then {took: "option"} else {} end) + {question: $q.question, options: $q.options, recommended: $q.recommended} + (if $q.rung then {rung: $q.rung} else {} end)
            # What the look at it proposed (assistant.sh). A plain yes to an answer it found takes that one.
            | if $w.outcome == null then . else . + {desk: $w.outcome, proposed: after($n)} end
            | if (.took // "option") == "option" and .picked == null and (.reply // "") == "" and .proposed != null then
                (if .desk == "settled" then .took = "option" | .picked = .proposed elif .proposed != .recommended then .two = true else . end) else . end] as $all
        | (first($all[] | select(.two) | "\"\(.question)\" has two advices, \"\(.recommended)\" of its worker and \"\(.proposed)\" after the look at it, and the reply takes neither by name: `picked`") // null) as $two
        | ([$all[] | select((.took // "option") == "option") | . as $a | (.picked // .recommended) as $k | select(any($a.options[]; (.name | nm) == ($k | nm)) | not) | "\"\($k)\" is no option of \"\(.question)\""][0]) as $bad
        # Never guessed: their words beside no pick may well say none of them.
        | (first($all[] | select((.took // "option") == "option" and .picked == null and (.reply // "") != "") | .question) // null) as $mute
        | if $two then {no: $two} elif $mute then {no: "\"\($mute)\" has their words but not what they chose: took \"option\" with `picked`, or took \"own\""}
          elif $bad then {no: "\($bad); their own answer is took: \"own\""} else $r + {points: $all} end end') && [ -n "$out" ] || die 'inbox answer: the reply file could not be read'
  [ -z "$(fact "$out" no)" ] || die "inbox answer: nothing sent: $(fact "$out" no)"
  printf '%s\n' "$out"
}

finding_said() { bash "$HERE/findings.sh" list | jq -r --arg i "$1" 'select(.finding == $i and .answered_at != null) | "\(.answered_at): \(if .status == "declined" then "no" else "yes" end)"'; }
answer_finding() { # <id> <reply json>
  local a w was; a=$(fact "$2" answer); w=$(fact "$2" reply)
  case "$a" in yes|no) ;; *) die 'inbox answer: a finding takes {"answer": "yes"|"no", "reply": "<their words>"}' ;; esac
  was=$(finding_said "$1")
  [ -z "$was" ] || answer_twice "$was"
  bash "$HERE/findings.sh" answer "$1" "$a" "$w"
}

# --- what was decided and changed without the person

DID_FORM='{"what": "<the change, one line>",
 "where": "<the file, service or data it touches, and the machine; for a merge the pull request'"'"'s url and nothing else>",
 "on": "<the id of the item whose answer allows it>, or authority: <the id of the kind of decision, from crew.sh authority now <KEY>>",
 "departs": "<what in it is not what the ticket or the plan says, and why; \"\" when nothing is>",
 "back": "<the exact way back: the command, or the value to put back, tried where that costs nothing>"}'

# did_rung <facts> <what it names>: the rung of the list, read now, that gives this to the agent. Dies when it is the
# person's. Nothing for words that name no rung: a worker started before highness#583 writes its line of the list.
did_rung() {
  local root list out
  root=$(facts_root "$1")
  list=$(bash "$HERE/authority.sh" --root "$root" --clone "$(ticket_clone "$1" "$root" || echo -)" list) && [ -n "$list" ] \
    || die 'inbox did: the authority list could not be read, so do not do it yet: ask'
  out=$(printf '%s' "$list" | jq -c --arg n "$2" '([.rungs[] | select(.id == $n)][0]) as $r
    | if .errors != [] then {no: "the authority list has an error (\(.errors | join("; ")))"}
      elif .ask_all then {no: "the person has turned everything to asking, since \(.ask_all)"}
      elif $r == null then {known: ([.rungs[] | select(.degree == "alone" or .degree == "veto") | .id | strings] | join(", "))}
      elif $r.degree == "alone" or $r.degree == "veto" then {rung: $n}
      else {no: "\($n) is not yours now (\($r.degree))"} end') || die 'inbox did: the authority list could not be read, so do not do it yet: ask'
  [ -z "$(fact "$out" no)" ] || die "inbox did: not written down, so do not do it: $(fact "$out" no). Ask"
  [ -n "$(fact "$out" rung)" ] || warn "inbox did: \"$2\" is no id of the authority list, so this is kept under no kind. Yours now: $(fact "$out" known)"
  fact "$out" rung
}

inbox_cmd_did() {
  local it lacks on f id facts rung=''
  [ $# -eq 2 ] || die "usage: inbox did <KEY> <file.json>, before the change: $DID_FORM"
  facts=$(inbox_facts 'inbox did' "$1") || exit 2
  [ -f "$2" ] && it=$(jq -ce 'select(type == "object")' "$2" 2>/dev/null) || die "inbox did: not a JSON object: $2"
  lacks=$(printf '%s' "$it" | jq -r '. as $i | ["what", "where", "on", "back"][] | select($i[.] | type == "string" and test("\\S") | not)')
  [ -z "$lacks" ] || die "inbox did: not written down, so do not make the change yet. $2 lacks: $(printf '%s' "$lacks" | tr '\n' ' ')$NL$DID_FORM"
  on=$(fact "$it" on)
  case "$on" in
    authority:*[A-Za-z]*)
      rung=$(did_rung "$facts" "$(printf '%s' "${on#authority:}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')") || exit 2
      [ -z "$rung" ] || printf '%s' "$it" | jq -e '.departs | type == "string"' >/dev/null \
        || die "inbox did: not written down, so do not do it yet. $2 lacks: departs, \"\" when nothing in it left the ticket or the plan$NL$DID_FORM" ;;
    *) f=$(inbox_file 'inbox did' "$on") || exit 2
      [ "$(jq -r '.ticket // .key // empty' "$f")" = "$1" ] || die "inbox did: $on is no item of $1"
      jq -e '.item == null' "$f" >/dev/null || die "inbox did: $on is a prepared step: a yes runs it, and lets you do nothing yourself"
      answer_said "$1" "$on" "$(jq -r '.ask // .id' "$f")" >/dev/null || jq -e '.closed.settled == true' "$f" >/dev/null || die "inbox did: $on has no answer yet, so it allows nothing" ;;
  esac
  id="d-$(event_id "$1$NL$it$NL$(date +%s)$$")"
  printf '%s' "$it" | jq -c --arg id "$id" --arg k "$1" --arg d "$(fact "$facts" dispatch)" --arg r "$(inbox_place "$(facts_root "$facts")")" \
    --arg g "$rung" --arg p "$(fact "$facts" pr)" '{kind: "report", crew: "did", entry: $k, id: $id, did: .what, where, on, back, root: $r, dispatch: $d}
      + (if $g != "" then {rung: $g} else {} end) + (if .departs then {departs} else {} end) + (if $p != "" then {pr: $p} else {} end)' | reg log append - || die 'inbox did: the log could not be written, so do not make the change yet'
  printf '%s\n' "$id"
}

inbox_cmd_undone() {
  local e never=''
  [ "${3:-}" != --not-done ] || { never=1; set -- "$1" "$2"; }
  [ $# -eq 2 ] && [ -n "$2" ] || die "usage: inbox undone <id> '<how>' [--not-done]"
  e=$(reg log read --kind report | jq -r --arg i "$1" 'select(.crew == "did" and .id == $i) | .entry' | sed -n 1p)
  [ -n "$e" ] || die "inbox undone: no change $1 (crew.sh inbox done)"
  jq -nc --arg k "$e" --arg i "$1" --arg h "$2" --arg n "$never" '{kind: "report", crew: "undone", entry: $k, change: $i, did: $h} + (if $n != "" then {not_done: true} else {} end)' | reg log append -
}

inbox_cmd_done() {
  local since=7d root='' all=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --since) since=${2:-}; [ -n "$since" ] || die 'inbox done: --since 3d, 12h, or a UTC date'; shift 2 ;;
      --root) root=${2:-}; [ -d "$root" ] || die "inbox done: not a directory: '$root'"; shift 2 ;;
      --all) all=1; shift ;;
      *) die 'usage: inbox done [--since <when>] [--root <dir>] [--all]' ;;
    esac
  done
  since=$(jq -nr --arg s "$since" 'if $s | test("^[0-9]+[mhd]$") then (now - ($s[:-1] | tonumber) * {m: 60, h: 3600, d: 86400}[$s[-1:]] | floor | todate)
    elif $s | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}") then $s else "?" end')
  [ "$since" != '?' ] || die 'inbox done: --since takes 3d, 12h, or a UTC date (2026-12-24)'
  record_jq "$HERE/done.jq" "$(inbox_place "${root:-$PWD}")" --arg since "$since" --arg all "$all" --argjson cap 10 \
    || die 'inbox done: the log, the tickets or the answers could not be read'
}

# record_jq <file.jq> <place of work> [<more jq options>…]: that file over what was asked, answered, decided without
# the person and merged ($log, $facts, $steps, $answers, $settled, $places, $root; done.jq says what each holds).
record_jq() {
  local prog=$1 root=$2 f on=() steps=() asks=() log facts places
  shift 2
  log=$(reg log read --kind report && reg log read --kind decision | jq -c 'select(.crew == "offer")') || return 1
  for f in "$DIR"/answers/*.jsonl; do [ ! -f "$f" ] || on+=("$f"); done
  for f in "$DIR"/actions/*/*.json; do [ ! -f "$f" ] || steps+=("$f"); done
  for f in "$DIR"/inbox/*/q-*.json; do [ ! -f "$f" ] || asks+=("$f"); done
  facts=$(facts_ever) || return 1
  # Each root a ticket was started from, with its place of work: asked of git once a root.
  places=$(printf '%s\n' "$facts" | jq -r '.root // empty' | sort -u | while IFS= read -r f; do
    jq -nc --arg r "$f" --arg p "$(inbox_place "$f" </dev/null)" '{($r): $p}'
  done | jq -sc 'add // {}')
  jq -rn -L "$HERE" "$@" --arg root "$root" --argjson places "$places" \
    --slurpfile log <(printf '%s\n' "$log" | jq -c 'select(.crew == "did" or .crew == "undone" or .crew == "offer" or .crew == "desk" or ((.result | type) == "string" and (.result | startswith("PR merged: "))))') \
    --slurpfile facts <(printf '%s\n' "$facts" | jq -c '{key, root, parent, model}') \
    --slurpfile steps <([ ${#steps[@]} -eq 0 ] || jq -c 'select(.item != null and .approved != null)' "${steps[@]}") \
    --slurpfile answers <([ ${#on[@]} -eq 0 ] || cat "${on[@]}") \
    --slurpfile settled <([ ${#asks[@]} -eq 0 ] || jq -c 'select(.closed.settled == true) | {key: (.ticket // .key), at: .closed.at, rungs: [.points[]?.rung // empty]}' "${asks[@]}") -f "$prog"
}
