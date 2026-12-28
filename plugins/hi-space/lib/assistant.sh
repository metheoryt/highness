# assistant.sh — sourced by crew.sh: a question is worked through by a fresh agent before it reaches the person
# (highness#609; docs/domain.md, Assistant). Off unless `crew.assistant` and `crew.inbox` are both true in the person's
# own file: a repo's file never turns it on, and without it a question goes to the person as it is asked.
#
#   crew.sh ask <KEY> <file.json>      keeps the question (inbox.sh) and starts the work on it, detached
#   crew.sh consider [--root <dir>] [--from <where it stands>] <file.json>
#                                      the same for a question that is no worker's: one a session raises, or an open
#                                      question of a document. The file is that of `ask`. Waits, minutes, and prints what
#                                      to do with it: nothing is kept but the log
#   crew.sh desk-run <KEY> <id>        the work on one kept question (what `ask` and the watch start)
#
# A read-only Claude session gets the question and what a script gathered (desk_given): the live workers, the open
# tickets, the other questions with their answers, the goal's plan, the authority list; it may look further. It says one of
#
#   routed     a worker at work, an open ticket or pull request covers it: it goes there, and the asker is told
#   settled    a past decision, a rule or a check answers it: the answer comes to be signed. Nothing is settled without
#              the person yet
#   enriched   it is the person's: with what was found, what fell away and what speaks against the advice
#
# and the script checks it (desk_check): a line given as ground stands in what the session read, outside the question; the
# place is open and is not the asker's own; what cannot be undone, or is a kind the list leaves to the person, is not
# settled. What fails a check is enriched, and says so.
#
# In the question's file, `work`:
#   {since, tries, at, outcome, why, answers: [{point, pick}], found, fell, against, left, doubt, ground: [{quote, from}],
#    kind, to, said: what the session said when a check made it another outcome, checked: why; failed: why there is no result}
# The worker's own points stay as asked. With no result yet it is not shown to the person, for HI_DESK_LIMIT minutes
# (default 45) at most: past that, or once `failed`, it is shown and says that nobody looked. So a crash loses nothing.
# A routed one is closed (`closed.routed`), which allows its asker nothing. When the place it went to ends, the asker is told (desk_back).
#
# In the log, for `inbox done` and the count of what the person corrected: {kind: report, crew: desk, key, item, title,
# outcome, said, to, why, rung, ground, root, doc}. What it proposed stands beside each choice (answer_points: desk, proposed).

DESK_LIMIT=$((${HI_DESK_LIMIT:-45} * 60))
DESK_TRIES=2
desk_on() { [ "$(bash "$CONFIG" get --user '.crew.assistant' 2>/dev/null)" = true ] && inbox_on; }

# JQ_DESK: `desk_waits`, a question nobody has worked through yet and that is not shown for that.
JQ_DESK='def desk_waits: .kind == "question" and .closed == null and (.work | type) == "object" and .work.outcome == null and .work.failed == null
    and ((.work.since // "" | fromdateiso8601? // 0) as $t | now - $t < '"$DESK_LIMIT"');'

# desk_held: the ids of the questions that wait for it, one a line.
desk_held() {
  local f all=()
  for f in "$DIR"/inbox/*/q-*.json; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -eq 0 ] || jq -r "$JQ_DESK"'select(type == "object" and desk_waits) | .id' "${all[@]}" 2>/dev/null
  return 0
}
# desk_asks: the lines of `asks` (stdin) without the questions that wait for it.
desk_asks() { H=$(desk_held) awk -F'\t' 'BEGIN { n = split(ENVIRON["H"], a, "\n"); for (i = 1; i <= n; i++) h[a[i]] = 1 } !($1 in h)'; }

desk_start() { watch_detach env HI_NO_BIND=1 bash "$HERE/crew.sh" desk-run "$1" "$2"; } # <KEY> <id>

# --- what the session is given

# desk_refs <facts json lines>: each ticket's key and the names its work goes by, canonical.
desk_refs() { jq -c "$REFS"'{key, names: ([.key] + [names[] | canon | select(. != null)])}'; }

# desk_workers: the tickets agents hold now, each with whether its agent lives and what it was last told.
# Of this place of work, as everything a question is weighed against or sent to (desk_here): another project has its own.
desk_workers() { # <the asker's KEY or ''>
  local t key d f told
  cmd_list --last | while IFS= read -r t; do
    key=$(fact "$t" key); d=$(fact "$t" dispatch)
    [ -n "$key" ] && [ -n "$d" ] && [ "$key" != "$1" ] && grep -xF -- "$key" "$W/here" >/dev/null || continue
    f=$(ans_file "$key"); told=''
    [ ! -f "$f" ] || told=$(jq -cR 'fromjson? | objects | select(.status == "delivered") | {at, said: (.body // "" | .[:600])}' "$f" | tail -n 3)
    printf '%s' "$t" | jq -c --slurpfile told <(printf '%s' "$told") --arg end "$(dispatch_end "$d" </dev/null)" --arg spec "$DIR/specs/$key.md" "($WS_PATH)"' as $ws
      | {ticket: .key, title, agent: ({live: "at work", done: "has reported"}[$end] // "stopped"), pr, url, refs, goal: .parent, workspace: $ws, spec: $spec, told: $told}
      | with_entries(select(.value != null and .value != "" and .value != []))'
  done
}

# desk_here <place of work>: the keys of its tickets, the closed ones too, one a line.
desk_here() {
  local all r a
  # With no root known, or one that is gone, by its workspace.
  all=$(facts_ever | jq -r "[.key, .root // \"\", (($WS_PATH) // \"\")] | @tsv" | while IFS= read -r r; do
    a=$(printf '%s' "$r" | cut -f2); [ -d "$a" ] || a=$(printf '%s' "$r" | cut -f3)
    printf '%s\t%s\n' "${r%%"$TAB"*}" "$a"
  done)
  printf '%s\n' "$all" | cut -f2 | sort -u | while IFS= read -r r; do
    [ -z "$r" ] || [ "$(inbox_place "$r" </dev/null)" != "$1" ] || printf '%s\n' "$all" | R=$r awk -F'\t' '$2 == ENVIRON["R"] { print $1 }'
  done
}

# desk_questions <the item's id>: the other questions of the last 60 days, with what the person answered.
desk_questions() {
  local f all=()
  # An answer the person gave anew stands for the one it replaced.
  { choice_lines | jq -cs '. as $all | .[] | . as $c | select(any($all[]; .supersedes != null and .supersedes == $c.at and .key == $c.key and .ask == $c.ask) | not) | select((.question // "") != "" and .took != null) | {at, ticket: .key, question: (.question[:400]), took: (.picked // null), their_words: (.reply // "" | .[:500])}'
    for f in "$DIR"/inbox/*/q-*.json; do [ ! -f "$f" ] || all+=("$f"); done
    [ ${#all[@]} -eq 0 ] || jq -c --arg i "$1" 'select(type == "object" and .id != $i and ((.closed == null) or .closed.settled or .closed.routed))
      | {id, at, ticket, question: .title, about: (.text // "" | .[:400]), state: (if .closed then "closed: \(.closed.how)" else "waits for the person" end)}' "${all[@]}" 2>/dev/null
  } | jq -cs --rawfile here "$W/here" '($here | split("\n")) as $k | (now - 5184000 | todate) as $from | map(select((.at // "") >= $from and (.ticket as $t | $k | index([$t])))) | sort_by(.at) | .[-80:][]'
}

# desk_repo <facts json> <root>: the asker's repo on GitHub, owner/repo; nothing when it is not known.
desk_repo() {
  local r
  r=$(printf '%s' "$1" | jq -r '[.url, (.refs // [])[], .pr] | map(strings | capture("^(https?://github\\.com/)?(?<r>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)(#|/(issues|pull)/)[0-9]+") | .r) | first // empty')
  [ -n "$r" ] || r=$(git -C "$2" remote get-url origin 2>/dev/null | sed -nE 's#^(https://|git@|ssh://git@)github\.com[:/]([^/]+/[^/]+)$#\2#p' | sed 's/\.git$//')
  printf '%s\n' "$r"
}

# desk_given <item json> <facts json> <root>: the prompt, but for the question itself (desk_asked): each part under its name.
# What cannot be read is said to be so.
desk_given() {
  local repo out key goal
  key=$(fact "$2" key); goal=$(fact "$2" parent)
  printf 'WORKERS:\n'; desk_workers "$key"
  printf '\nOPEN TICKETS:\n'
  repo=$(desk_repo "$2" "$3")
  if [ -z "$repo" ]; then echo 'not known: the repo is not on GitHub, or not named'
  elif out=$(gh api --hostname github.com "repos/$repo/issues?state=open&per_page=100" 2>/dev/null </dev/null \
      | jq -r --arg r "$repo" '.[] | "\($r)#\(.number)\(if .pull_request then " (pull request)" else "" end) \(.title)"'); then printf '%s\n' "$out"
  else echo "could not be read: $repo"; fi
  printf '\nOTHER QUESTIONS:\n'; desk_questions "$(fact "$1" id)"
  printf '\nGOAL:\n'; [ -z "$goal" ] || bash "$HERE/goal.sh" list 2>/dev/null </dev/null | jq -c --arg g "$goal" 'select(.id == $g) | {id, title, done_criterion, bar, plan: (.plan // "" | tostring | .[:12000])}'
  printf '\nAUTHORITY:\n'; bash "$HERE/authority.sh" --root "$3" list | jq -c '.rungs[] | {id, can, whose: ({alone: "the agent", veto: "the agent, who tells of it", pick: "the person picks", person: "the person alone"}[.degree]), why}'
}

# desk_asked <item json> <facts json> <where it stands>
desk_asked() {
  printf 'QUESTION:\n'; printf '%s' "$1" | jq '{title, opens, text, takes, undoable, depends_on, points}'
  printf '\nASKED BY:\n'
  if [ "$2" = '{}' ]; then printf '%s\n' "${3:-a session of the person}"
  else printf '%s' "$2" | jq -c '{ticket: .key, title, url, refs, pr}'; fi
}

# --- the session

# desk_ask <item json> <facts json> <root> <where it stands>: the checked result, or {none: why there is none}.
desk_ask() (
  item=$1 facts=$2 root=$3 m=opus STATE=${DIR%/crew}
  none() { jq -nc --arg w "$1" '{none: $w}'; exit 0; }
  why=$(look_room "$m") || none "$why"
  . "$HERE/account-health.sh"
  ah_plan_only
  W=$(mktemp -d "${TMPDIR:-/tmp}/hi-desk.XXXXXX") || none 'no temporary directory'
  trap 'rm -rf "$W"' EXIT
  place=$(inbox_place "$root")
  desk_here "$place" >"$W/here" 2>/dev/null
  desk_given "$item" "$facts" "$root" >"$W/given" 2>/dev/null
  desk_asked "$item" "$facts" "$4" >"$W/asked"
  look="bash $HERE/sweep.sh look"
  # What it may read, and never the files that hold secrets.
  dirs=("$STATE")
  while IFS= read -r d; do
    [ -n "$d" ] && [ -d "$d" ] || continue
    case "$d" in "$place"|"$place"/*) ;; *) dirs+=("$d") ;; esac
  done <<EOT
$(printf '%s' "$facts" | jq -r "$WS_PATH")
$(cd "$place" && bash "$HERE/umbrella.sh" project 2>/dev/null | cut -f1)
$(bash "$HERE/prefs.sh" --root "$root" paths 2>/dev/null | while IFS= read -r d; do dirname "$d"; done | sort -u)
$(claude_dirs | awk 'NF && !s[$0]++' | while IFS= read -r d; do printf '%s/projects/%s\n' "$d" "$(printf '%s' "$place" | sed 's/[^A-Za-z0-9]/-/g')"; done)
EOT
  l=$(person_language)
  { cat "$W/asked"; printf '\n'; cat "$W/given"
    printf '\nLOOK: %s\nLANGUAGE: %s\nREAD:\n%s\n' "$look" "${l:-English}" "$place"; printf '%s\n' "${dirs[@]}"; } >"$W/in"
  set=$(jq -nc '{disableAllHooks: true, permissions: {deny: ([".env*", "*.pem", "*.key", "id_*", "credentials*", ".netrc", ".npmrc", ".pypirc"] | map("Read(//**/\(.))"))}}')
  add=(); for d in "${dirs[@]}"; do add+=(--add-dir "$d"); done
  (cd "$place" && HI_THREADS_INNER=1 timed "${HI_DESK_TIMEOUT:-480}" claude -p --model "$m" \
    --restricted --permission-mode dontAsk --strict-mcp-config --no-session-persistence --output-format stream-json --verbose \
    --tools 'Read,Grep,Glob,Bash' --allowedTools "Read,Grep,Glob,Bash($look:*)" --settings "$set" \
    --system-prompt "$(cat "$HERE/assistant-prompt.md")" "${add[@]}") <"$W/in" >"$W/raw" 2>/dev/null; rc=$?
  [ "$rc" != 124 ] || none 'it took too long'
  jq -cR 'fromjson? | select(type == "object")' "$W/raw" >"$W/lines"
  jq -ces '(map(select(.type == "result")) | last | select(.is_error != true)) as $r
    | $r.result | strings | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson?
    | select(type == "object" and (.outcome | IN("routed", "settled", "enriched")))
    | . + {model: ([($r.modelUsage // {}) | keys[] | select(contains("haiku") | not)] | first // "unknown"), cost: $r.total_cost_usd}' "$W/lines" >"$W/reply" 2>/dev/null \
    || none "it gave no usable answer (exit $rc)"
  desk_check || none 'its answer could not be checked'
)

# desk_place <to> <facts json>: the place a question may go to: {key} of a ticket an agent holds, else {ref} of an open
# ticket or pull request of the project; exit 1, saying why, when it may not.
desk_place() {
  local all to key ref st
  all=$(cmd_list --last | desk_refs)
  to=$(printf '%s\n' "$all" | jq -cs --arg t "$1" --arg own "$(fact "$2" key)" "$REFS"'($t | canon // $t) as $c
    | def is: . == $c or endswith("/" + $c) or (. as $n | $c | endswith("/" + $n));
      [.[] | select(.key == $t or any(.names[]; is))] | if any(.[]; .key == $own) then {own: true} elif length == 1 then {key: .[0].key} else {} end') || return 1
  [ "$(fact "$to" own)" != true ] || { echo 'it named the ticket that asks'; return 1; }
  key=$(fact "$to" key)
  if [ -n "$key" ]; then
    grep -xF -- "$key" "$W/here" >/dev/null || { echo "what it named is no work of this project: $key"; return 1; }
    ! desk_circle "$2" "$key" || { echo 'that work waits for an answer from the ticket that asks'; return 1; }
    jq -nc --arg k "$key" '{key: $k}'; return 0
  fi
  ref=$(printf '%s' "$1" | sed -E 's,^https?://github\.com/([^/]+/[^/]+)/(issues|pull)/([0-9]+).*$,\1#\3,')
  printf '%s\n' "$ref" | grep -E '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+$' >/dev/null || { echo "it named no ticket ($(printf '%s' "$1" | cut -c1-80))"; return 1; }
  (cd "$place" && bash "$HERE/umbrella.sh" project 2>/dev/null) | awk -F'\t' -v s="${ref%#*}" 'tolower($2) == tolower(s) && $3 == "github.com" { f = 1 } END { exit !f }' \
    || { echo "what it named is in no repo of this project: ${ref%#*}"; return 1; }
  st=$(desk_state "$ref") || { echo "what it named could not be read: $ref"; return 1; }
  [ "$st" = open ] || { echo "what it named is not open: $ref"; return 1; }
  jq -nc --arg r "$ref" '{ref: $r}'
}
desk_state() { gh api --hostname github.com "repos/${1%#*}/issues/${1##*#}" --jq .state 2>/dev/null </dev/null | grep .; } # <owner/repo#N>

# JQ_AWAY: `away`, a question that was sent on to work that still goes on.
JQ_AWAY='def away: type == "object" and .closed.routed != null and .closed.back == null;'
# desk_away [<KEY>]: those questions, of one ticket or of all, one JSON object a line.
desk_away() {
  local f all=()
  for f in "$DIR"/inbox/${1:-*}/q-*.json; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -eq 0 ] || jq -c "$JQ_AWAY select(away)" "${all[@]}" 2>/dev/null
  return 0
}

# desk_circle <the asker's facts> <KEY>: a question of that ticket went to the asker, straight or by way of others, so each
# would wait for the other and nobody would answer.
desk_circle() {
  # A question may have gone to an issue before somebody took it: by the key it has now.
  desk_away | jq -se --slurpfile open <(cmd_list --last | desk_refs) --argjson f "$(printf '%s' "$1" | jq -c '{key, url, pr}')" --arg to "$2" "$REFS"'
    def key: . as $t | canon as $c | (first($open[] | select(.key == $t or ($c != null and any(.names[]; . == $c or endswith("/" + $c)))) | .key) // $t);
    map({from: .ticket, to: (.closed.routed | key)}) as $e
    | ([$f | .key, (.url, .pr | canon)] | map(strings)) as $me
    | def mine: . as $t | canon as $c | any($me[]; . == $t or ($c != null and endswith("/" + $c)));
      {seen: [$to], next: [$to]} | until(.next == []; .seen as $s | [.next[] as $n | $e[] | select(.from == $n) | .to] | unique
        | map(select(. as $x | $s | index([$x]) | not)) | {seen: ($s + .), next: .})
    | any(.seen[]; mine)' >/dev/null
}

# desk_been <the asker's KEY> <place> <item json> <the id the look says it repeats>: the same question went there already, and
# that work goes on. Asked again, its asker does not agree, so it is for the person.
desk_been() {
  [ -n "$1" ] || return 1
  desk_away "$1" | jq -se --arg p "$2" --slurpfile i <(printf '%s' "$3") --arg r "$4" 'def nm: tostring | gsub("\\s+"; " ");
    $i[0] as $i | [$i.points[]?.question | nm] as $q
    | any(.[]; .closed.routed == $p and (.id == $r or (.title | nm) == ($i.title | nm) or any(.points[]?.question | nm; . as $x | $q | index([$x]))))' >/dev/null
}

# desk_check: $W/reply as it may be used, in desk_ask's variables. A check it fails makes it `enriched`, with why.
desk_check() (
  to='{}' bad=''
  if [ "$(jq -r .outcome "$W/reply")" = routed ]; then
    if to=$(desk_place "$(jq -r '.to // "" | tostring' "$W/reply")" "$facts"); then
      ! desk_been "$(fact "$facts" key)" "$(printf '%s' "$to" | jq -r '.key // .ref')" "$item" "$(jq -r '.repeats // "" | tostring' "$W/reply")" || bad='it was sent there before, and is asked again'
    else bad=${to:-the place it named could not be read} to='{}'; fi
  fi
  bash "$HERE/authority.sh" --root "$root" --clone "$(ticket_clone "$facts" "$root" || echo -)" list >"$W/list" 2>/dev/null || echo '{"rungs": [], "errors": ["unread"]}' >"$W/list"
  . "$HERE/project.sh"
  jq -c --arg look "$look " --arg home "$HOME" --arg host "$HOST" --argjson to "$to" --arg bad "$bad" --slurpfile item <(printf '%s' "$item") \
    --slurpfile lines "$W/lines" --rawfile given "$W/given" --slurpfile list "$W/list" "$FOUND"'
    def txt($n): if type == "string" then mask | gsub("[[:cntrl:]]+"; " ") | gsub("^ +| +$"; "") | .[:$n] else "" end;
    . as $r | $item[0] as $i | ($i.points // []) as $p | $list[0] as $l
    # The question stands in its own file and in its asker: neither is ground for its answer.
    | ([$i | .. | strings | one] | join(" ")) as $own
    # What the script gave it, a line a source, each said to be what it is: the person'"'"'s own words, or an agent'"'"'s.
    | (reduce ($given | split("\n")[]) as $s ({in: "", out: []};
        if $s | test("^[A-Z ]+:$") then .in = $s[:-1]
        else .in as $in | ($s | fromjson? // null) as $o | .out += [{call: "", text: $s, from: (
          if $in == "WORKERS" then "what is known of the agent on \($o.ticket)"
          elif $in == "OPEN TICKETS" then "the title of an open ticket"
          elif $in == "GOAL" then "the plan of the goal"
          elif $in == "AUTHORITY" then "the authority list"
          else "an agent\u0027s question on \($o.ticket), \($o.at // "" | .[:10])" end)}]
          # First, so that their own words are said to be theirs.
          | if $in == "OTHER QUESTIONS" and $o.their_words != null
            then .out = [{call: "", text: "\($o.their_words)\n\($o.took // "")\n\({their_words: $o.their_words} | tojson | .[1:-1])\n\({took: $o.took} | tojson | .[1:-1])", from: "your answer on \($o.ticket), \($o.at // "" | .[:10])"}] + .out else . end end) | .out) as $src
    | (.ground // [] | found(($lines | sources($look)) + $src; $own)) as $g
    # A search stands there with its pattern: the person needs the place.
    | ($g | map(.from |= if test(" in [/~]") then (split(" in ") | last) else . end)) as $g
    | def option($n; $k): any($p[$n - 1].options[]?; .name == $k);
      def pointed: objects | select((.point | type) == "number" and .point >= 1 and .point <= ($p | length) and .point == (.point | floor));
      ([$r.answers | arrays | .[] | pointed | select(.pick as $k | .point as $n | ($k | type) == "string" and option($n; $k)) | {point, pick}] | unique_by(.point)) as $a
    | ([$r.fell | arrays | .[] | pointed | select(.option as $k | .point as $n | ($k | type) == "string" and option($n; $k)) | {point, option, why: (.why | txt(400))}]) as $fell
    | ([$p[].rung, $r.kind] | map(select(type == "string" and . != "")) | unique) as $kinds
    | [$l.rungs[] | select((.degree == "pick" or .degree == "person") and (.id as $d | $kinds | index([$d])))] as $theirs
    | (if .outcome == "routed" then
         (if $bad != "" then $bad elif $g == [] then "no line it gave as ground was found" elif (.case | txt(4000)) == "" then "it had no word for whoever has it" else "" end)
       elif .outcome == "settled" then
         (if $i.undoable != true then "it cannot be undone" elif $l.errors != [] then "the authority list could not be read"
          elif $l.ask_all != null then "you want to be asked about everything" elif $theirs != [] then "your list keeps this kind of decision for you (\($theirs[0].id))"
          elif $g == [] then "no line it gave as ground was found" elif ($a | length) != ($p | length) then "it did not answer every point with one of its options" else "" end)
       else "" end) as $no
    | {outcome: (if $no == "" then .outcome else "enriched" end), why: (.why | txt(600)), answers: $a, found: (.found | txt(1500)), fell: $fell,
       against: (.against | txt(1000)), left: (.left | txt(1000)), doubt: (.doubt | txt(600)), ground: $g[:5], kind: (([$r.kind | strings | select(. as $k | any($l.rungs[]; .id == $k))] | first) // null), model, cost}
      + (if $no == "" then {} else {said: $r.outcome, checked: $no} end)
      + (if .outcome == "routed" and $no == "" then {to: ($to.key // $to.ref), agent: ($to.key != null), case: (.case | txt(4000)), meanwhile: (.meanwhile | txt(1000))} else {} end)' "$W/reply"
)

# --- what comes of it

# desk_tell <event id> <facts json> <what, one line> <the whole of it>: said to that ticket's worker, kept and tried again until
# Orca takes it (events.sh). From no terminal of an asker: a worker's own status wakes nobody.
desk_tell() (
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  HI_NO_BIND=1; export HI_NO_BIND
  jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg k "$(fact "$2" key)" --arg r "$(fact "$2" run)" --arg p "$(printf '%s' "$2" | jq -r ".pr // ($WS_PATH)")" --arg w "$3" --arg s "$4" '
    {at: $at, round: true, subject: "\($k): \($w)", body: "hi-crew assistant: \($w).\n\n\($s)", say: $s, lines: [{key: $k, run: $r, pr: $p, what: $w}]}' \
    | timed "${HI_ASK_TELL_LIMIT:-60}" ev_new "$1" "$2"
  # Cut off while Orca hung: kept all the same, and the watch goes on with it.
  [ -e "$DIR/watch/due/$1.json" ] || [ -e "$DIR/watch/sent/$1" ]
)

# desk_send <id> <item json> <result json> <from whom>: the case goes to the worker that has it, when one is at work there; `told` on stdout.
# With none it is the asker who writes it on the ticket: no script posts a question to a tracker.
desk_send() {
  local t d
  [ "$(printf '%s' "$3" | jq -r .agent)" = true ] && t=$(cmd_get --last "$(fact "$3" to)" 2>/dev/null </dev/null) || return 0
  d=$(worker_dispatch "$t" </dev/null) || d=$(fact "$t" dispatch)
  [ -n "$d" ] && [ "$(dispatch_end "$d" </dev/null)" = live ] || return 0
  desk_tell "desk-to-$1" "$t" "a question $4 is for its work to answer" \
    "A question came up $4 that your work covers, so it was sent to you and not to the person. Take it in as one more case. It is no decision of theirs, and it widens nothing your ticket leaves out: when it does not belong to your work, say so on your ticket, with the reason.$NL$NL$(printf '%s' "$3" | jq -r .case)$NL$NL""The question: $(fact "$2" title)$NL""Name its answer in your pull request." \
    && echo told
}

# desk_routed <item json> <result json> <told or ''>: what its asker is to do.
desk_routed() {
  local to; to=$(fact "$2" to)
  printf 'Your question "%s" does not go to the person: %s has it in hand. %s\n\n' "$(fact "$1" title)" "$to" "$(fact "$2" why)"
  if [ -n "$3" ]; then printf 'The agent at work there was told to take it in as one more case.\n'
  else printf 'No agent is at work there now, so it may take long: when nothing of your work is left but this, ask again and say so. Write this on it as a comment, by the rules you comment by, unless it says so already:\n\n%s\n' "$(fact "$2" case)"; fi
  printf '\nUntil then: %s\nThis is no decision, so take none of the options as decided. If your question is not answered by that work, ask it again and say why.\n' "$(fact "$2" meanwhile | grep . || echo 'go on with what does not depend on it.')"
}

# desk_log <item json> <result json> <root> [<where a question of no ticket stands>]
desk_log() {
  jq -nc --slurpfile i <(printf '%s' "$1") --slurpfile w <(printf '%s' "$2") --arg r "$(inbox_place "$3")" --arg doc "${4:-}" '$i[0] as $i | $w[0] as $w
    | {kind: "report", crew: "desk", key: ($i.ticket // null), item: ($i.id // null), title: $i.title, outcome: ($w.outcome // "failed"), said: $w.said, to: $w.to, why: ($w.checked // $w.failed // $w.why),
       rung: ($w.kind // ([$i.points[]?.rung | strings] | first)), ground: $w.ground, model: $w.model, cost: $w.cost, root: $r} + (if $doc == "" then {} else {doc: $doc} end)
    | with_entries(select(.value != null))' | reg log append - || warn 'the outcome of a question could not be written to the log'
}

# desk_failed <file> <why>: the person gets it as it was asked, and is told that nobody looked.
desk_failed() {
  local it key id
  inbox_set "$1" ".work.failed = $(jq -n --arg w "$2" '$w')" || return 1
  it=$(cat "$1"); key=$(fact "$it" ticket); id=$(fact "$it" id)
  desk_log "$it" "$(printf '%s' "$it" | jq -c .work)" "$(fact "$it" root)"
  desk_show "$it"
}
# desk_show <item json>: it is the person's from now on, so its coordinator hears of it (answer.sh).
desk_show() {
  local key id; key=$(fact "$1" ticket); id=$(fact "$1" id)
  ask_tell "$key" "$(cmd_get --last "$key" 2>/dev/null </dev/null || echo '{}')" "$id" "$(fact "$1" title)" "$(inbox_text "$1")" || warn "$id waits for the person, but its coordinator could not be told of it"
}

desk_open() { inbox_open | jq -se --arg i "$1" 'any(.[]; .id == $i)' >/dev/null; } # <id>: it still waits for an answer

cmd_desk_run() {
  [ $# -eq 2 ] || die 'usage: desk-run <KEY> <id>'
  need_jq
  local f="$DIR/inbox/$1/$2.json" lock="$DIR/watch/desk-$2.lock" it facts root out told='' tries due='select(.closed == null and .work != null and .work.outcome == null and .work.failed == null)'
  keyfile "$1" >/dev/null || exit 2
  case "$2" in ''|*[!A-Za-z0-9_-]*) die "desk-run: bad id: $2" ;; esac
  mkdir -p "$DIR/watch"
  watch_lock "$lock" || return 0
  # shellcheck disable=SC2064
  trap "rm -rf $(q "$lock")" EXIT
  it=$(jq -ce "$due" "$f" 2>/dev/null) || return 0
  tries=$(printf '%s' "$it" | jq -r '.work.tries // 0')
  # Answered before the look was over: nothing to look through.
  desk_open "$2" || return 0
  desk_on || { desk_failed "$f" 'the assistant was turned off'; return; }
  printf '%s' "$it" | jq -e "$JQ_DESK desk_waits" >/dev/null || { desk_failed "$f" "$(printf '%s' "$it" | jq -r '.work.last // "it took too long"')"; return; }
  [ "$tries" -lt "$DESK_TRIES" ] || { desk_failed "$f" "$(printf '%s' "$it" | jq -r '.work.last // "it was cut off"')"; return; }
  facts=$(cmd_get --last "$1" 2>/dev/null) || return 0
  root=$(facts_root "$facts")
  inbox_set "$f" ".work.tries = $((tries + 1))" || return 1
  out=$(desk_ask "$it" "$facts" "$root" '') && [ -n "$out" ] || out='{"none": "it ended with no result"}'
  # Closed meanwhile, with its ticket or by its worker, or answered.
  it=$(jq -ce "$due" "$f" 2>/dev/null) && desk_open "$2" || return 0
  if [ -n "$(fact "$out" none)" ]; then
    inbox_set "$f" ".work.last = $(printf '%s' "$out" | jq .none)"
    [ $((tries + 1)) -lt "$DESK_TRIES" ] || desk_failed "$f" "$(fact "$out" none)"
    return
  fi
  if [ "$(fact "$out" outcome)" = routed ]; then
    # Its asker hears first: a crash after this repeats the word, never loses it.
    told=$(desk_send "$2" "$it" "$out" "on $1") || told=''
    desk_tell "desk-$2" "$facts" "its question went to $(fact "$out" to), which has it in hand" "$(desk_routed "$it" "$out" "$told")" \
      || { inbox_set "$f" '.work.last = "its asker could not be told where it went"'; return 1; }
    out=$(printf '%s' "$out" | jq -c --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{work: (. + {at: $at}), closed: {at: $at, how: "sent on to \(.to), which has it in hand", routed: .to}}')
  else out=$(printf '%s' "$out" | jq -c --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{work: (. + {at: $at})} + (if .outcome == "settled" then {folder: "sign"} else {} end)'); fi
  inbox_set "$f" ". * $out" || return 1
  it=$(cat "$f")
  desk_log "$it" "$(printf '%s' "$it" | jq -c .work)" "$root"
  [ "$(printf '%s' "$it" | jq -r .work.outcome)" = routed ] || desk_show "$it"
}

# desk_tick: the watch's part, at each look: a question whose work was cut off is worked through again or shown as it is,
# also once the setting is off; and the asker of one that was sent on hears when the work that had it ends.
desk_tick() {
  local f it p account all=()
  for f in "$DIR"/inbox/*/q-*.json; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -gt 0 ] || return 0
  account=''
  inbox_open | jq -r 'select(.kind == "question" and .work != null and .work.outcome == null and .work.failed == null) | [.ticket, .id] | @tsv' \
    | while IFS="$TAB" read -r it p; do
      f="$DIR/watch/desk-$p.lock"
      [ -d "$f" ] && kill -0 "$(cat "$f/pid" 2>/dev/null || echo 0)" 2>/dev/null && continue
      # On the account the watch gives its other runs, asked once.
      [ -n "$account" ] || account=$(look_account)
      watch_detach env HI_NO_BIND=1 ${account:+CLAUDE_CONFIG_DIR="$account"} bash "$HERE/crew.sh" desk-run "$it" "$p"
    done
  for f in "${all[@]}"; do
    it=$(jq -ce 'select(.closed.routed != null and .closed.back == null)' "$f" 2>/dev/null) && desk_back "$f" "$it" </dev/null
  done
  return 0
}

# desk_back <file> <item json>: what had the question is over: a ticket that was closed, an issue or pull request no longer open.
desk_back() {
  local to s t key
  to=$(printf '%s' "$2" | jq -r .closed.routed); key=$(fact "$2" ticket)
  # The person answered it meanwhile (inbox answer --again): their word stands, and nothing is said over it.
  if answer_said "$key" "$(fact "$2" id)" >/dev/null; then inbox_set "$1" ".closed.back = \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""; return; fi
  # Its asker is done too: nobody is left to hear.
  t=$(cmd_get --last "$key" 2>/dev/null) || return 0
  case "$to" in
    *'#'*) s=$(desk_state "$to") && [ "$s" != open ] || return 0 ;;
    *) ! (cmd_get --last "$to") >/dev/null 2>&1 && (cmd_get --any --last "$to") >/dev/null 2>&1 || return 0 ;;
  esac
  desk_tell "desk-back-$(fact "$2" id)" "$t" "what its question went to is over: $to" \
    "$to, which had your question \"$(fact "$2" title)\" in hand, is over. Read what came of it: when it answers the question, go on by it, and say so in your pull request; when it does not, ask again, with what you found." \
    && inbox_set "$1" ".closed.back = \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""
}

cmd_consider() {
  local usage='usage: consider [--root <dir>] [--from <where it stands>] <file.json> (its fields: ask --help)' root=$PWD from='' it out told='' id where
  while [ $# -gt 1 ]; do
    case "$1" in
      --root) root=$2; [ -d "$root" ] || die "consider: not a directory: $root"; shift 2 ;;
      --from) from=$2; shift 2 ;;
      *) die "$usage" ;;
    esac
  done
  [ $# -eq 1 ] || die "$usage"
  need_jq
  desk_on || die 'consider: crew.assistant is not true in your own highness config: put the question as you would'
  it=$(inbox_form consider question "$1" true) || exit 2
  out=$(desk_ask "$it" '{}' "$root" "$from") && [ -n "$out" ] || out='{"none": "it ended with no result"}'
  if [ -n "$(fact "$out" none)" ]; then
    desk_log "$it" "$(printf '%s' "$out" | jq -c '{failed: .none}')" "$root" "${from:-a session}"
    printf 'NOT LOOKED THROUGH: %s. Put it to the person as it is, and say so.\n' "$(fact "$out" none)"; return 0
  fi
  if [ "$(fact "$out" outcome)" = routed ]; then
    id=$(event_id "$from$NL$it") where='in a session of the person'; [ -z "$from" ] || where="in $from"
    told=$(desk_send "$id" "$it" "$out" "$where") || told=''
  fi
  desk_log "$it" "$out" "$root" "${from:-a session}"
  case "$(fact "$out" outcome)" in
    routed) desk_routed "$it" "$out" "$told"; printf 'Tell the person in one line where it went, unless they are on another subject.\n' ;;
    settled) printf 'Put it to the person to sign, in a line or two: the answer, its ground, the doubt. Take it for decided only on their word.\n\n'; inbox_text "$(printf '%s' "$it" | jq -c --argjson w "$out" '. + {kind: "question", work: $w}')" ;;
    *) printf 'It is the person'"'"'s. Put it to them with what was found, and first what speaks against the advice:\n\n'; inbox_text "$(printf '%s' "$it" | jq -c --argjson w "$out" '. + {kind: "question", work: $w}')" ;;
  esac
}
