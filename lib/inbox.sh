# inbox.sh — sourced by crew.sh: what waits for the person, one file an item, listed for one place of
# work (highness#641; docs/domain.md, Inbox). Off unless `crew.inbox` is true in the person's own file: a
# repo's file never turns it on, and without it no command here writes, no worker is told of it and the
# watch does nothing for it.
#
# An item is written before anything is signalled, by the one who has it:
#
#   crew.sh ask <KEY> <file.json>        a worker's question: the file first, then Orca's `ask` with the
#                                        same text, which names the item. Safe to run again: a question
#                                        Orca has is not asked twice. Refused, naming what is missing,
#                                        when it does not read cold (inbox_lacks)
#   crew.sh action <KEY> <script> <file.json>   a prepared step with what the person reads of it
#   crew.sh ask <KEY> --action <id>      asks for the yes to that step, with its text and its check
#   crew.sh inbox report <KEY> <file.json>      what a worker's final report leaves for the person, before its
#                                        worker_done; {"left": ""} when it leaves nothing
#   crew.sh inbox [--root <dir>]         the items with no answer, by folder, oldest first, for the place
#                                        of work <dir> (default: the cwd) is in
#   crew.sh inbox --count [--root <dir>] one short line for a status line; nothing when nothing waits, or
#                                        when the setting is off. Reads no log, no register, no Orca
#   crew.sh inbox show <id>              the whole item, and what answers it
#   crew.sh inbox move <id> talk|sign    the other folder, on the person's word
#   crew.sh inbox seen <id>              the person has read a report's item
#   crew.sh inbox settled <id> '<how>'   a question or a step that needs no answer any more: the person
#                                        answered it in the worker's own session, or said no to a step no
#                                        question asked for
#
# Files, each naming its place (`root`), its `folder` and its `kind`:
#   $DIR/inbox/<KEY>/<id>.json     a question (q-…; o-…: one asked through Orca alone) or a report (r-…)
#   $DIR/actions/<KEY>/<id>.json   a step is its action (action.sh), what the person reads in `.item`
#   $DIR/inbox/.findings/<id>.json only where a finding (findings.sh) belongs and its folder
#   $DIR/inbox/.told/<id>          its desktop notification was sent
# Nothing says "open": that is computed at every read (inbox_open). A question or a step is closed by an
# answer in answers.sh to a text that names its id, a step also by its run; the ticket's close settles
# both. A report waits, whatever became of its ticket, until `seen`. A finding is what findings.sh says.
#
# Three kinds are to come, each with its own ticket (an overdue entry, a chat, setup): a kind says what
# it must have in INBOX_LACKS and what closes it in inbox_open; a chat is never notified.

inbox_on() { [ "$(bash "$CONFIG" get --user '.crew.inbox' 2>/dev/null)" = true ]; }
inbox_need() { inbox_on || die "$1: crew.inbox is not true in your own highness config${2:+: $2}"; }

# inbox_place <dir>: the place of work it is in: the umbrella above its clone, else the main checkout.
inbox_place() { (. "$HERE/threads-read.sh"; th_project "$1"); }

# What an item of a kind lacks, one line each: jq, the item on stdin. A person reads it with nothing else
# at hand, and a script reads what it rests on.
INBOX_LACKS="$BARE_NO_RULE"'
  def said: type == "string" and test("\\S");
  def base: (if .title | said then empty else "title: one line, what this is about" end),
    (if .text | said then empty else "text: what it is about, for someone who has not followed the work" end),
    (if .undoable | type == "boolean" then empty else "undoable: true or false, can it be undone afterwards" end),
    (if (.depends_on | type) == "array" and all(.depends_on[]; said) then empty
     else "depends_on: the tickets, pull requests, files or other items it rests on, an array ([]: only its own ticket)" end);
  def point: . as $p | (if .question | said then empty else "question" end),
    (if (.options | type) == "array" and (.options | length) >= 2 and all(.options[]; type == "object") then .options[]
       | "option \"\(.name // "?")\"" as $o
       | (if .name | said then empty else "\($o): name" end), (if .loses | said then empty else "\($o): loses, what it gives up" end),
         (if .leans_on | said | not then "\($o): leans_on, the rule it follows, or `no rule: <what> vs <what>`"
          elif .leans_on | bare_no_rule then "\($o): leans_on is a bare `no rule`: write `no rule: <what it favours> vs <what it gives up>`" else empty end)
     else "options: two at least, each {name, loses, leans_on}" end),
    (if .recommended | said | not then "recommended: the name of the option you would take"
     elif any(.options[]?; .name? == $p.recommended) then empty else "recommended: \"\(.recommended)\" is no option of it" end),
    (if .doubt | said then empty else "doubt: what you are unsure of, one sentence" end),
    (if .shows | said then empty else "shows: how a wrong choice would be noticed" end);
  if type != "object" then "a JSON object"
  elif $kind == "report" then (if .left | type != "string" then "left: what is left for the person, \"\" when nothing is" elif .left | said then base else empty end)
  elif $kind == "question" then base, (if .takes == "minute" or .takes == "talk" then empty else "takes: \"minute\" or \"talk\", what an answer takes of the person" end),
    (if (.points | type) == "array" and (.points | length) > 0 and all(.points[]; type == "object")
     then .points | to_entries[] | "point \(.key + 1): \(.value | point)" else "points: at least one {question, options, recommended, doubt, shows}" end)
  else base end'

# inbox_form <what> <kind> <file>: the item in it, in one line; dies naming what it lacks.
inbox_form() {
  local out
  [ -f "$3" ] || die "$1: no item file: $3"
  out=$(jq -c . "$3" 2>/dev/null) && [ -n "$out" ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || die "$1: $3 is not one JSON object"
  local lacks; lacks=$(printf '%s' "$out" | jq -r --arg kind "$2" "$INBOX_LACKS") || die "$1: $3 could not be read"
  [ -z "$lacks" ] || die "$1: refused, nothing kept and no one asked. $3 lacks:$NL$(printf '%s\n' "$lacks" | sed 's/^/  - /')"
  printf '%s\n' "$out"
}

# inbox_write <file>: stdin becomes that item, whole or not at all.
inbox_write() {
  mkdir -p "${1%/*}" && cat >"$1.tmp.$$" && [ -s "$1.tmp.$$" ] && mv "$1.tmp.$$" "$1" || { rm -f "$1.tmp.$$"; return 1; }
}
inbox_set() { jq -c "$2" "$1" | inbox_write "$1"; } # <file> <jq update>

# JQ_ITEM: is a question (its message id and its text) the one about an item ({id, kind, ask, asked_at})? The item its
# last line names says so; any other id in it is only something it rests on. One with no such line was sent
# through Orca alone: it is the item's own `ask`, or, for a step no question asked about yet, one that holds its id.
JQ_ITEM='def item_of: [(. // "") | capture("\\[item (?<i>[A-Za-z0-9_-]+)\\]\\s*$") | .i] | first;
  def about($i; $msg): (. // "") as $b | ($b | item_of) as $n
    | if $n then $n == $i.id elif $i.ask then $msg == $i.ask else $i.kind == "step" and $i.asked_at == null and ($b | contains($i.id)) end;'

# inbox_answered <KEY> <id>: the person answered the question about that item, through relay.
inbox_answered() {
  local f i; f=$(ans_file "$1"); i=$(act_meta "$1" "$2")
  [ -f "$f" ] || return 1
  if [ -f "$i" ]; then i=$(jq -c '{id, kind: "step", ask, asked_at}' "$i"); else i=$(jq -nc --arg i "$2" '{id: $i}'); fi
  jq -se --argjson i "$i" "$JQ_ITEM"'any(.[]; .ask as $q | $q == $i.id or (.ask_body | about($i; $q)))' "$f" >/dev/null 2>&1
}

# inbox_gone <KEY>: the ids of its questions and steps that need no answer any more though none was sent
# (settled), and of their messages, a JSON array: what ask_open (lost.sh) leaves out.
inbox_gone() {
  local f all=()
  for f in "$DIR/inbox/$1"/*.json "$(act_dir "$1")"/*.json; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -gt 0 ] || { echo '[]'; return 0; }
  jq -c 'select(.status == "settled" or (.kind == "question" and .closed != null)) | .id, (.ask // empty)' "${all[@]}" | jq -sc .
}

# inbox_open: every item with no answer, of every place, one JSON object a line, a finding's as it is kept.
inbox_open() {
  local f k out steps=() items=() found=() ans=()
  for f in "$DIR"/inbox/*/*.json; do [ ! -f "$f" ] || items+=("$f"); done
  for f in "$DIR"/actions/*/*.json; do [ ! -f "$f" ] || steps+=("$f"); done
  for f in "$DIR"/inbox/.findings/*.json; do [ ! -f "$f" ] || found+=("$f"); done
  [ ${#found[@]} -eq 0 ] || cat "${found[@]}"
  out=$([ ${#items[@]} -eq 0 ] || jq -c 'select(.closed == null)' "${items[@]}"
    [ ${#steps[@]} -eq 0 ] || jq -c 'select(.status == "prepared" and .item != null and .item.closed == null)
      | {id, kind: "step", ticket: .key, at: .prepared_at, asked_at, ask} + .item' "${steps[@]}")
  [ -n "$out" ] || return 0
  while IFS= read -r k; do
    f=$(ans_file "$k"); [ ! -f "$f" ] || ans+=("$f")
  done <<EOT
$(printf '%s\n' "$out" | jq -r 'select(.kind != "report") | .ticket' | sort -u)
EOT
  [ ${#ans[@]} -gt 0 ] || { printf '%s\n' "$out"; return 0; }
  printf '%s\n' "$out" | jq -c --slurpfile a <(cat "${ans[@]}") "$JQ_ITEM"'. as $i
    | select($i.kind == "report" or (any($a[]; .ask as $q | .key == $i.ticket and ($q == $i.id or (.ask_body | about($i; $q)))) | not))'
}

# inbox_full: stdin's items, a finding with its words from findings.sh; one that no longer holds is left out.
inbox_full() {
  local in all; in=$(cat)
  case "$in" in *'"kind":"finding"'*) ;; *) [ -z "$in" ] || printf '%s\n' "$in"; return 0 ;; esac
  all=$(bash "$HERE/findings.sh" list --open) || { warn 'inbox: the findings could not be read: shown without their words'; all=none; }
  printf '%s\n' "$in" | jq -c --slurpfile f <(printf '%s' "${all#none}") --arg none "$all" '. as $i
    | if .kind != "finding" then . elif $none == "none" then . + {title: "a finding about the work"}
      else ([$f[] | select(.finding == $i.id)][0] // empty) as $w
        | . + {title: $w.what, text: "Proposed: \($w.fix)", undoable: true, depends_on: [$w.goal // empty]} end'
}

# INBOX_TEXT: an item as the person and Orca's `ask` have it (jq -r; $check: a step's check line).
INBOX_TEXT='def line($l; $v): if ($v // "") == "" then empty else "\($l): \($v)" end;
  .title, "", (.text // empty), line("\nLeft for you"; .left),
  (.points // [] | to_entries[] | .key as $n | .value | "", "\($n + 1). \(.question)",
    (.options[] | "   - \(.name)", "     loses: \(.loses)", "     leans on: \(.leans_on)"),
    "   Recommended: \(.recommended)", "   Unsure: \(.doubt)", "   A wrong choice would show: \(.shows)"),
  (if .kind == "step" then "", "A prepared step, \(.id): it runs once, on your yes, at the HEAD you are shown (crew.sh action-show \(.ticket) \(.id)).", "Its check: \($check)" else empty end),
  "", (if .undoable == null then empty elif .undoable then "It can be undone afterwards." else "It CANNOT be undone afterwards." end),
  (if (.depends_on // []) == [] then empty else "Rests on: \(.depends_on | join(", "))" end)'

inbox_text() { # <item json>
  local check=''
  case "$1" in *'"kind":"step"'*) check=$(act_check_line "$(act_meta "$(fact "$1" ticket)" "$(fact "$1" id)")" "$(git -C "$(jq -r .workspace "$(act_meta "$(fact "$1" ticket)" "$(fact "$1" id)")")" rev-parse HEAD 2>/dev/null)") ;; esac
  printf '%s' "$1" | jq -r --arg check "$check" "$INBOX_TEXT"
}

# inbox_notify <item json>: one desktop notification, never repeated; a chat gets none. With no command for it
# here, or one that failed, it is tried again at the watch's next look, and the count says it meanwhile.
inbox_notify() {
  local id t="$DIR/inbox/.told" rc
  id=$(fact "$1" id)
  [ "$(fact "$1" kind)" != chat ] && [ -n "$id" ] || return 0
  mkdir -p "$t" && ( set -C; : >"$t/$id" ) 2>/dev/null || return 0
  timed "${HI_NOTIFY_LIMIT:-10}" bash "$HERE/rise-check.sh" notify \
    "highness: $([ "$(fact "$1" folder)" = talk ] && echo 'to talk over' || echo 'to sign')" \
    "$(printf '%s' "$1" | jq -r '[.ticket, .title] | map(select(. != null)) | join(": ") | gsub("[[:cntrl:]]+"; " ") | .[:200]')" >/dev/null 2>&1 </dev/null
  rc=$?
  # Cut off at the limit it may have been shown: not repeated.
  [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || rm -f "$t/$id"
  return 0
}

# inbox_new <item json, whole>: keep it and notify; kept already: nothing. Exit 1: it could not be kept.
inbox_new() {
  local f; f="$DIR/inbox/$(fact "$1" ticket)/$(fact "$1" id).json"
  [ ! -e "$f" ] || return 0
  printf '%s\n' "$1" | inbox_write "$f" || return 1
  printf '%s' "$1" | jq -e '.closed != null' >/dev/null || inbox_notify "$1"
}

# inbox_facts <what> <KEY>: the open ticket's facts, asked of no one.
inbox_facts() { keyfile "$2" >/dev/null || exit 2; cmd_get --last "$2" 2>/dev/null || die "$1: no open facts for $2"; }

cmd_ask() {
  local usage='usage: ask <KEY> <file.json> | ask <KEY> --action <id>' key=${1:-} facts it id f n text step=''
  case $# in 2) ;; 3) [ "$2" = --action ] || die "$usage"; step=$3 ;; *) die "$usage" ;; esac
  need_jq
  inbox_need ask "ask with Orca's own ask"
  facts=$(inbox_facts ask "$key") || exit 2
  if [ -n "$step" ]; then
    id=$step; f=$(act_meta "$key" "$id") || exit 2
    [ -f "$f" ] && jq -e '.item != null' "$f" >/dev/null || die "ask: $key has no action $id with what the person reads of it (crew.sh action $key <script> <file.json>)"
    jq -e '.status == "prepared" and .item.closed == null' "$f" >/dev/null && ! inbox_answered "$key" "$id" || die "ask: $id was answered or run already; prepare a new one if the step is still needed"
    it=$(jq -c '{id, kind: "step", ticket: .key, at: .prepared_at, asked_at} + .item' "$f")
  else
    it=$(inbox_form ask question "$2") || exit 2
    # The same words again after the first was closed (settled, or with its ticket) are a new question.
    n=''
    while id="q-$(event_id "$key$NL$it$n")"; f="$DIR/inbox/$key/$id.json"; [ -f "$f" ] && jq -e '.closed != null and .closed.how != "answered in Orca"' "$f" >/dev/null; do n="$n$NL"; done
    ! inbox_answered "$key" "$id" && { [ ! -f "$f" ] || jq -e '.closed == null' "$f" >/dev/null; } || die "ask: $id was answered already, no one asked: say in the text what is still open"
    # A minute's answer to what can be undone is to sign; all else is talked over.
    [ -f "$f" ] || printf '%s' "$it" | jq -c --arg id "$id" --arg k "$key" --arg r "$(inbox_place "$(facts_root "$facts")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
      {title, text, undoable, depends_on, takes, points: [.points[] | {question, options, recommended, doubt, shows}]}
      + {id: $id, kind: "question", ticket: $k, root: $r, at: $at, folder: (if .takes == "minute" and .undoable then "sign" else "talk" end)}' \
      | inbox_write "$f" || die "ask: could not keep the question in $f; no one asked"
    it=$(cat "$f")
  fi
  # Kept, so it waits for the person whatever Orca does next. For a worker at work Orca's ask returns at once;
  # one that already reported it holds until the answer, which is then in what it prints.
  inbox_notify "$it"
  if [ -z "$(fact "$it" asked_at)" ] && [ -z "$(inbox_arrived "$id")" ]; then
    text=$(inbox_text "$it")
    orca_call orchestration ask --question "$text$NL${NL}[item $id]"
    oc_ok || [ -n "$(inbox_arrived "$id")" ] || die "ask: $id is kept, but Orca did not take the question: $(oc_why). Run the same command again: it is asked once"
    printf '%s' "$OC_OUT" | jq -c '.result // empty' 2>/dev/null
  fi
  # The record's lock, for a step: a yes may be written to it meanwhile.
  if [ -n "$step" ]; then act_note "$f" "{\"asked_at\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}"
  else inbox_set "$f" ".asked_at //= \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""; fi || warn "ask: $id was asked, but that could not be noted in $f"
  printf 'asked %s: unless Orca printed the answer above, end your turn once nothing is left that does not depend on it; the answer wakes you\n' "$id"
}
# inbox_arrived <id>: the question in Orca that names the item, its id; nothing when there is none, or none can be read.
inbox_arrived() { ev_mail | jq -r --arg i "$1" "$JQ_ITEM"'[.[] | select((.type == "question" or .type == "decision_gate") and (.body | item_of) == $i) | .id] | first // empty' 2>/dev/null; }

cmd_inbox() {
  local root='' count='' sub=${1:-}
  need_jq
  case "$sub" in
    report|show|move|seen|settled|sweep) shift; inbox_need inbox; "inbox_cmd_$sub" "$@"; return ;;
  esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --count) count=1; shift ;;
      --root) root=${2:-}; [ -d "$root" ] || die "inbox: not a directory: '$root'"; shift 2 ;;
      *) die "usage: inbox [--count] [--root <dir>] | show <id> | move <id> talk|sign | seen <id> | settled <id> '<how>' | report <KEY> <file.json>" ;;
    esac
  done
  if [ -n "$count" ]; then inbox_on || return 0; else inbox_need inbox; fi
  root=$(inbox_place "${root:-$PWD}")
  # An item whose place is not known is shown in every one, never hidden.
  if [ -n "$count" ]; then
    inbox_open | jq -rs --arg r "$root" 'map(select(.root == $r or (.root // "") == ""))
      | [(map(select(.folder != "talk")) | length | select(. > 0) | "\(.) sign"), (map(select(.folder == "talk")) | length | select(. > 0) | "\(.) talk")]
      | select(length > 0) | "📥 \(join(" "))"'
    return
  fi
  inbox_open | jq -c --arg r "$root" 'select(.root == $r or (.root // "") == "")' | inbox_full | jq -rs '
    def part($n; $f): [.[] | select(if $f == "talk" then .folder == "talk" else .folder != "talk" end)] | sort_by(.at)
      | if length == 0 then empty else "\($n) (\(length))", (.[] | "  \(.id)  \(.at[:16] | sub("T"; " "))  \(.kind)\(if .ticket then "  " + .ticket else "" end)  \(.title | gsub("[[:cntrl:]]+"; " "))"
          + (if (.root // "") == "" then "  (of no known place of work)" else "" end)) end;
    if length == 0 then "nothing waits" else part("to sign"; "sign"), part("to talk over"; "talk") end'
}

# inbox_file <what> <id>: the file that holds that item.
inbox_file() {
  local f
  case "$2" in ''|*[!A-Za-z0-9_-]*) die "$1: bad item id: '$2'" ;; esac
  for f in "$DIR"/inbox/*/"$2.json" "$DIR"/inbox/.findings/"$2.json" "$DIR"/actions/*/"$2.json"; do
    [ ! -f "$f" ] || { printf '%s\n' "$f"; return 0; }
  done
  die "$1: no item $2 (crew.sh inbox)"
}
# inbox_item <what> <id>: that item while it waits; dies once it does not.
inbox_item() {
  inbox_file "$1" "$2" >/dev/null || exit 2
  inbox_open | jq -c --arg i "$2" 'select(.id == $i)' | grep . || die "$1: $2 waits for no answer any more"
}

inbox_cmd_show() {
  local it k id
  [ $# -eq 1 ] || die 'usage: inbox show <id>'
  it=$(inbox_item 'inbox show' "$1") || exit 2
  it=$(printf '%s\n' "$it" | inbox_full); [ -n "$it" ] || die "inbox show: $1 no longer holds"
  k=$(fact "$it" ticket); id=$1
  inbox_text "$it"
  printf '\n---\n%s, %s, since %s\n' "$(fact "$it" kind)${k:+ of $k}" "$([ "$(fact "$it" folder)" = talk ] && echo 'to talk over' || echo 'to sign')" "$(fact "$it" at)"
  case "$(fact "$it" kind)" in
    question) it=$(fact "$it" ask); [ -n "$it" ] || it=$(inbox_arrived "$id")
      printf 'answer: crew.sh relay %s --id %s <reply-file>\n' "$k" "${it:-<the message id in crew.sh asks>}" ;;
    step) printf 'answer: crew.sh action-show %s %s, then crew.sh relay %s --action %s --head <the HEAD shown> <reply-file>; on a no, relay without --action\n' "$k" "$id" "$k" "$id" ;;
    report) printf 'once the person has read it: crew.sh inbox seen %s\n' "$id" ;;
    finding) printf 'answer: crew.sh findings answer %s yes|no\n' "$id" ;;
  esac
}

inbox_cmd_move() {
  local f
  [ $# -eq 2 ] && { [ "$2" = talk ] || [ "$2" = sign ]; } || die 'usage: inbox move <id> talk|sign'
  inbox_item 'inbox move' "$1" >/dev/null || exit 2
  f=$(inbox_file 'inbox move' "$1") || exit 2
  case "$f" in
    "$DIR"/actions/*) act_note "$f" "$(jq -c --arg f "$2" '{item: (.item + {folder: $f})}' "$f")" ;;
    *) inbox_set "$f" ".folder = \"$2\"" ;;
  esac || die "inbox move: could not write $f"
}

inbox_cmd_seen() {
  local it
  [ $# -eq 1 ] || die 'usage: inbox seen <id>'
  it=$(inbox_item 'inbox seen' "$1") || exit 2
  [ "$(fact "$it" kind)" = report ] || die "inbox seen: $1 is a $(fact "$it" kind): it waits for an answer (crew.sh inbox show $1)"
  inbox_close "$(inbox_file 'inbox seen' "$1")" seen || die "inbox seen: could not close $1"
}

inbox_cmd_settled() {
  local it f
  [ $# -eq 2 ] && [ -n "$2" ] || die "usage: inbox settled <id> '<how>'"
  it=$(inbox_item 'inbox settled' "$1") || exit 2
  f=$(inbox_file 'inbox settled' "$1") || exit 2
  case "$(fact "$it" kind)" in
    question) inbox_close "$f" "$2" ;;
    step) act_lock "$f" || die "inbox settled: $1 is being run"
      # Never over a yes given since.
      [ "$(jq -r .status "$f")" = prepared ] && act_set "$f" "$(jq -nc --arg r "$2" '{status: "settled", reason: $r}')"
      it=$?; act_unlock "$f"; [ "$it" -eq 0 ] ;;
    *) die "inbox settled: $1 is a $(fact "$it" kind) (crew.sh inbox show $1 says what answers it)" ;;
  esac || die "inbox settled: could not close $1"
}

# inbox_close <file> <how>
inbox_close() {
  local out; out=$(jq -c --arg h "$2" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '.closed = {at: $at, how: $h}' "$1") && printf '%s\n' "$out" | inbox_write "$1"
}

# inbox_ticket_closed <KEY>: its questions and prepared steps are settled with it. Its reports wait on.
inbox_ticket_closed() {
  local f
  for f in "$DIR/inbox/$1"/*.json; do
    [ -f "$f" ] && jq -e '.kind == "question" and .closed == null' "$f" >/dev/null 2>&1 && inbox_close "$f" 'the ticket was closed'
  done
  for f in "$(act_dir "$1")"/*.json; do
    [ -f "$f" ] && jq -e '.status == "prepared" and .item != null and .item.closed == null' "$f" >/dev/null 2>&1 \
      && act_note "$f" "$(jq -c --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{item: (.item + {closed: {at: $at, how: "the ticket was closed"}})}' "$f")"
  done
  return 0
}

inbox_cmd_report() {
  local it facts d id
  [ $# -eq 2 ] || die 'usage: inbox report <KEY> <file.json>'
  facts=$(inbox_facts 'inbox report' "$1") || exit 2
  it=$(inbox_form 'inbox report' report "$2") || exit 2
  d=$(worker_dispatch "$facts" </dev/null) || d=$(fact "$facts" dispatch)
  id="r-$(event_id "$1$NL$d$NL$it")"
  it=$(printf '%s' "$it" | jq -c --arg id "$id" --arg k "$1" --arg d "$d" --arg r "$(inbox_place "$(facts_root "$facts")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {title: (.title // ""), text: (.text // ""), left, undoable, depends_on: (.depends_on // []), id: $id, kind: "report", ticket: $k, dispatch: $d, root: $r, at: $at, folder: "sign"}
    + (if .left | test("\\S") then {} else {closed: {at: $at, how: "nothing left"}} end)')
  inbox_new "$it" || die "inbox report: could not keep it in $DIR/inbox/$1"
  printf 'kept %s\n' "$id"
}

# inbox_unfiled <facts json> <dispatch> <its worker_done: {subject, body}>: a report whose worker did not say
# what it leaves for the person is an item whole: no script can tell what in it is theirs, and Orca keeps only its
# last messages. A second report of the same worker is a second item. Nothing when the worker did, or when the
# text is gone from Orca (body null) and an item has it. Exit 1: it could not be kept.
inbox_unfiled() {
  local f k gone; k=$(fact "$1" key)
  gone=$(printf '%s' "$3" | jq '.body == null') || return 1
  for f in "$DIR/inbox/$k"/r-*.json; do
    [ ! -f "$f" ] || ! jq -e --arg d "$2" --argjson gone "$gone" '.dispatch == $d and (.by == null or ($gone and .by == "watch"))' "$f" >/dev/null 2>&1 || return 0
  done
  inbox_new "$(printf '%s' "$3" | jq -c --arg id "r-$(event_id "$k${NL}unfiled $2$NL$(printf '%s' "$3" | jq -r '.subject, .body // ""')")" --arg k "$k" --arg d "$2" --arg p "$(fact "$1" pr)" \
    --arg r "$(inbox_place "$(facts_root "$1")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {id: $id, kind: "report", by: "watch", ticket: $k, dispatch: $d, root: $r, at: $at, folder: "sign", depends_on: ([$p] - [""]),
     title: ("reported: \(.subject)" | gsub("[[:cntrl:]]+"; " ")), text: "Its worker did not say what it leaves for you, so this is its whole report.", left: (if (.body // "") == "" then .subject else .body end)}')"
}

# inbox_closeout <report>: the close-out's part, in closeout_one's variables: the worker's report outlives the
# ticket, and a workspace that stays is the person's too. Exit 1: it could not be kept.
inbox_closeout() {
  inbox_on || return 0
  inbox_unfiled "$t" "$d" "$1" || return 1
  case "$PLACE" in *' stays: '*) ;; *) return 0 ;; esac
  inbox_new "$(jq -nc --arg id "r-$(event_id "$key${NL}closeout $d0")" --arg k "$key" --arg d "$d" --arg p "$pr" --arg s "$SAYS" --arg w "$PLACE" \
    --arg r "$(inbox_place "$(facts_root "$t")")" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {id: $id, kind: "report", by: "close-out", ticket: $k, dispatch: $d, root: $r, at: $at, folder: "sign", undoable: true, depends_on: [$p],
     title: "merged, but its workspace stays", text: "The watch closed the ticket out after its merge: \($s).", left: $w}')"
}

# inbox_finding <finding json>: a finding the watch brings to the person today gets its file: where it belongs
# (the place of its goal's tickets; none: unknown, shown everywhere).
inbox_finding() {
  local id g root f
  id=$(fact "$1" finding); g=$(fact "$1" goal); f="$DIR/inbox/.findings/$id.json"
  [ ! -e "$f" ] || return 0
  root=$(cmd_list --last | jq -r --arg g "${g:-inbox}" 'select((.parent // "inbox") == $g) | .root // empty' | sed -n 1p)
  [ -z "$root" ] || root=$(inbox_place "$root")
  jq -nc --arg id "$id" --arg r "$root" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{id: $id, kind: "finding", root: $r, at: $at, folder: "sign"}' | inbox_write "$f" || return 1
  inbox_notify "$(printf '%s' "$1" | jq -c '{id: .finding, kind: "finding", folder: "sign", title: .what}')"
}

# sweep: the watch's part, at each look: a finding that no longer holds loses its file, a question
# or a report sent through Orca alone is listed all the same, and what was not notified is.
inbox_cmd_sweep() {
  local f id open msgs it now=${HI_NOW:-$(date +%s)}
  set -- "$DIR"/inbox/.findings/*.json
  if [ -f "$1" ] && open=$(bash "$HERE/findings.sh" list --open); then
    open="$NL$(printf '%s\n' "$open" | jq -r .finding)$NL"
    for f in "$@"; do id=${f##*/}; case "$open" in *"$NL${id%.json}$NL"*) ;; *) rm -f "$f" ;; esac; done
  fi
  if msgs=$(inbox) && [ -n "$msgs" ]; then inbox_strays "$msgs"; fi
  inbox_open | while IFS= read -r it; do
    [ ! -e "$DIR/inbox/.told/$(fact "$it" id)" ] || continue
    # A step is prepared, then checked, then asked about: its question notifies. One never asked about, later.
    ! printf '%s' "$it" | jq -e --argjson now "$now" '.kind == "step" and .asked_at == null and $now - (.at | fromdateiso8601) < 1800' >/dev/null || continue
    it=$(printf '%s\n' "$it" | inbox_full); [ -z "$it" ] || inbox_notify "$it"
  done
}

# inbox_strays <messages>: what the tickets' workers sent through Orca alone: a question no one answered that
# names no item, and a report they filed nothing of. A question answered there, with no relay, is closed; a step
# is not, since no script can tell a yes there from a no: it waits for a relay, or for `settled`. The
# worker is the recorded one or, when a round was sent by hand, the one worker_dispatch finds.
inbox_strays() {
  local t key d now q id f step
  cmd_list --last | while IFS= read -r t; do
    key=$(fact "$t" key); d=$(fact "$t" dispatch); now=$(worker_dispatch "$t" </dev/null) || now=$d
    [ -n "$d$now" ] || continue
    printf '%s' "$1" | jq -c --arg d "$d" --arg now "$now" "$JQ_ANSWER$JQ_ITEM"'. as $m | sort_by(.created_at)[]
        | select((.type == "question" or .type == "decision_gate") and (.dispatch // "") != "" and (.dispatch == $d or .dispatch == $now))
        | . as $q | . + {item: (.body | item_of), answered: any($m[]; answers($q))}' \
      | while IFS= read -r q; do
        id=$(fact "$q" item); [ -n "$id" ] || id="o-$(fact "$q" id)"
        # The question of a step that waits is that step's item, and noted on it as its `ask` (JQ_ITEM).
        for step in "$(act_dir "$key")"/*.json; do
          [ -f "$step" ] && printf '%s' "$q" | jq -e --slurpfile s "$step" "$JQ_ITEM"'. as $q | $s[0] | .item != null and (.ask == $q.id
            or (.item.closed == null and (.status == "prepared" or .status == "running") and ((. + {kind: "step"}) as $i | $q.body | about($i; $q.id))))' >/dev/null || continue
          id=${step##*/}; id=${id%.json}
        done
        if [ "$(fact "$q" answered)" = true ]; then
          f="$DIR/inbox/$key/$id.json"
          [ ! -f "$f" ] || ! jq -e '.closed == null' "$f" >/dev/null || inbox_close "$f" 'answered in Orca'
          continue
        fi
        f="$(act_dir "$key")/$id.json"
        if [ -f "$f" ]; then
          [ -n "$(jq -r '.asked_at // empty' "$f")" ] || act_note "$f" "$(jq -nc --arg q "$(fact "$q" id)" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{asked_at: $at, ask: $q}')"
          continue
        fi
        [ -z "$(fact "$q" item)" ] && [ ! -e "$DIR/inbox/$key/$id.json" ] && ! inbox_answered "$key" "$(fact "$q" id)" \
          && dispatch_live "$(fact "$q" dispatch)" </dev/null || continue
        inbox_new "$(printf '%s' "$q" | jq -c --arg id "$id" --arg k "$key" --arg r "$(inbox_place "$(facts_root "$t")")" '(.body // .subject // "") as $b
          | {id: $id, kind: "question", ask: .id, ticket: $k, root: $r, at: .created_at, folder: "talk", title: ($b | split("\n") | map(select(test("\\S"))) | first // "a question" | .[:200]),
             text: "\($b)\n\n(Asked through Orca alone: its worker did not say whether it can be undone, nor what it rests on.)"}')" </dev/null \
          || warn "inbox: $key: a question could not be kept"
      done
    # A task's worker (a review) reports to the session that started it, as its guide says.
    [ "$(printf '%s' "$t" | jq -r '.worker_kind // "ticket"')" = ticket ] || continue
    q=$(printf '%s' "$1" | jq -c --arg d "$d" --arg now "$now" '[.[] | select(.type == "worker_done" and (.dispatch // "") != "" and (.dispatch == $d or .dispatch == $now))]
      | max_by(.created_at) | select(. != null) | {subject: (.subject // ""), body: (.body // ""), dispatch}')
    [ -z "$q" ] || inbox_unfiled "$t" "$(fact "$q" dispatch)" "$q"</dev/null || warn "inbox: $key: its report could not be kept"
  done
}
