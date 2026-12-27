# overdue.sh — sourced by crew.sh: the entries of the register that are past their due and only the person can settle
# come to their inbox (highness#595; docs/domain.md, Pointer to work), a few at a time. Only with `crew.inbox` on. No model.
#
# Which: a pointer that no worker holds (no `key`), under a goal or none. Its time runs from when it was made, last
# decided on or, for begun work, last touched:
#   begun work found in a clone (`source: trace`, wt-begun.sh): past its due;
#   a loose end (`source: turns`): one the sweep left to the person, past its due; one no sweep could tell about twice
#     (`sweep.aged`, sweep.sh); one no sweep looked at for a week; any other after 30 days;
#   one put there by hand, with no `source`: past its due, counted from its last report.
# With `promised`, a date, none of them comes before it, and all come on it. Work linked by its refs alone (crew.sh
# link) is not here: it is read live and shown under its goal. Nor is an entry an open item is about already: it names the
# entry, its pull request or a ref of it, or is its ticket's.
#
# An item (kind `entry`) is one entry with a recommendation, `e-…`; those that look given up (their pull request was closed,
# nobody touched or could tell of them for long) are one item together, `d-…`. At most OD_FEW of them are open for a place
# of work, and as many are raised in a day, however fast they are answered. One left a week with no answer goes, and
# may come back after a week, then two, four and at most eight: silence never closes an entry.
#
#   crew.sh inbox answer <id> <reply-file>   {"answer": "done" | "drop" | "keep", "reply": "<their words>"}: over, given up,
#                                            or still wanted (it rests, as above). Of several at once, `keep` may be a
#                                            list beside it: the entries that stay
#
#   $DIR/inbox/.entries/<id>.json   the item, its `entries` as they were when it was raised. What is shown is read anew
#   $DIR/overdue/<entry>.json       {rounds, since, next}: how often it was left or kept, when last, and when it may come again (epoch)
#   $DIR/overdue/raised             the items raised in the last day, TSV: when (epoch), id, place of work
#   $DIR/overdue/at                 when the watch last looked (epoch); it looks once in HI_OVERDUE_EVERY seconds (an hour)
OD_FEW=3 OD_WEEK=604800

od_now() { if [ -n "${HIGHNESS_NOW:-}" ]; then jq -nr 'env.HIGHNESS_NOW | fromdateiso8601'; else date +%s; fi; }

# od_load: one reading of the register and the decisions, for all that a command asks below. Exit 1: they cannot be read.
OD_ALL='' OD_LOG='' OD_READ=''
# One damaged entry too: `list` names it on stderr and goes on, and it would be taken for one that left.
od_load() {
  local err rc=0; OD_READ=''
  err=$(mktemp "${TMPDIR:-/tmp}/hi-overdue.XXXXXX") || return 1
  OD_ALL=$(reg list 2>"$err") && [ ! -s "$err" ] && OD_LOG=$(reg log read --kind decision 2>"$err") || rc=1
  [ ! -s "$err" ] || cat "$err" >&2
  rm -f "$err"; [ "$rc" -eq 0 ] && OD_READ=1
}

# od_past: the entries past their due that only the person can settle, one JSON object a line, those they must act on
# first, then the oldest. `drop`: it looks given up. Exit 1: the register or its log cannot be read.
od_past() {
  [ -n "$OD_READ" ] || od_load || return 1
  jq -nc --argjson now "$(od_now)" --slurpfile e <(printf '%s\n' "$OD_ALL") --slurpfile l <(printf '%s\n' "$OD_LOG") '
    def epoch: (strings | fromdateiso8601?) // null;
    # A due that does not read hides nothing: it is a day.
    def secs: ((strings | capture("^(?<n>[0-9]+)(?<u>[hdw])$") | (.n | tonumber) * ({h: 3600, d: 86400, w: 604800}[.u])) // 86400);
    (reduce ($l[] | select(.state != null and (.entry | type) == "string")) as $d ({}; .[$d.entry] = ([.[$d.entry], ($d.at | epoch)] | max))) as $said
    | [$e[] | select(.kind == "pointer" and (has("key") | not) and (.source == "trace" or .source == "turns" or (.source == null and (.refs // []) == []))
        and (.waits_on // []) == [])
      | (.touched | epoch) as $touched | (.sweep.verdict // "") as $v
      | ([(.created_at | epoch), $said[.id], $touched, (if .source == null then .reported_at | epoch else null end)] | max // 0) as $from
      | ($touched // $from) as $moved | (.created_at | epoch) as $e0
      | ([($said[.id] | select(. != null and . > ($e0 // 0))), (if .source == null and .reported_at != .created_at then .reported_at | epoch else null end)] | max) as $settled
      | ($now - $from) as $age | ((.promised | strings | . + "T00:00:00Z" | epoch) // null) as $by
      | select(($by == null or $now >= $by) and
          if $by != null and ($settled == null or $by >= $settled) then true
          elif .source != "turns" or $v == "person" then $age >= (.due | secs)
          elif .sweep.aged == true then true
          elif $v == "" and (.refs // []) == [] then $age >= 604800
          else $age >= 2592000 end)
      | {entry: .id, title: (.title // .id), source, at: ($moved | todate), dir: (.clone // .cwd // ""), pr: (.pr // ""), refs: (.refs // []),
         why: (.sweep.why // ""), ends: (.ends // ""), promised: (.promised // ""), session: (.session // ""),
         drop: ($by == null and if .source == "trace" then $now - $moved >= 5184000 or (.title // "" | contains("was closed without a merge"))
                else .source == "turns" and (.sweep.aged == true or ($age >= 2592000 and ($v == "" or $v == "unclear"))) end),
         advice: (if .source == "trace" then "land it, or make it a ticket for a worker" elif $v == "waiting" then "look whether what it waits for is still to come"
                  elif $v == "person" or .source == null then "do it, then say it is done" else "make it a ticket, if it is still wanted" end),
         first: ($v == "person" or $by != null)}
      | if .drop then .advice = "give it up" else . end]
    | sort_by([(.first | not), .at])[]'
}

# od_open: the open items of this kind, for the count: read from the files alone, less the entries gone from the register.
od_open() {
  local f all=() live=null
  for f in "$DIR"/inbox/.entries/*.json; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -gt 0 ] || return 0
  [ ! -d "${DIR%/crew}/register" ] || live=$(for f in "${DIR%/crew}"/register/*.json; do printf '%s\n' "${f##*/}"; done | jq -Rnc '[inputs | {(rtrimstr(".json")): true}] | add // {}')
  inbox_read . "${all[@]}" | jq -c --argjson live "$live" 'if .kind != "entry" or $live == null then . else
    .entries |= map(select($live[.entry])) | select(.entries != []) end'
}

# od_full: stdin's items, those of this kind with what holds now and in the words of WORDS; one with nothing left is left out.
od_full() {
  local in past; in=$(cat)
  case "$in" in *'"kind":"entry"'*) ;; *) [ -z "$in" ] || printf '%s\n' "$in"; return 0 ;; esac
  past=$(od_past) || { warn 'inbox: the register could not be read: overdue entries are shown as they were'; printf '%s\n' "$in"; return 0; }
  printf '%s\n' "$in" | jq -c --slurpfile p <(printf '%s\n' "$past") --argjson words "${WORDS:-[]}" "$JQ_SAY"'
    def said($sep): split($sep) | map(say) | join($sep);
    # wt-begun.sh writes the title of what it found: where, then what, in parts.
    def name: if .source != "trace" then .title else .title | (index(": ") // null) as $i
      | if $i == null then . else (.[:$i] | say) + ": " + (.[$i + 2:] | said(", ")) end end;
    def facts: (if .why != "" then .why else empty end),
      (if .promised != "" then "It was promised for \(.promised)." | say else empty end),
      (if .source == "trace" then "Last touched on \(.at[:10])." else "On the list since \(.at[:10])." end | say),
      (if .dir != "" then "It lies in \(.dir)." | say else empty end), (if .session != "" then "It was said in the session \(.session)." | say else empty end),
      (if .ends != "" then "\("It is over once" | say): \(if .source == "trace" then .ends | said("; ") else .ends end)" else empty end);
    if .kind != "entry" then . else
      (.entries | map(.entry)) as $ids | .entries = [$p[] | select(.entry as $e | $ids | index([$e]))]
      # One that looks given up no more is no part of that question.
      | if .several then .entries |= map(select(.drop)) else . end | select(.entries != [])
      | if .several then .title = ("\(.entries | length) pieces of begun work look given up" | say)
          | .opens = ("Nobody has come back to these for long. On your yes they leave the list, but for those you name; nothing in a clone is deleted." | say)
          | .text = ([(.entries[] | "", "- \(name)", "  \(.entry)", (facts | "  " + .))][1:] | join("\n"))
          | .advice = ("give them up" | say)
        else .entries[0] as $e | .title = ($e | name) | .advice = ($e.advice | say)
          | .opens = (if $e.source == "trace" then "Begun work lies in a clone and nobody holds it. Your answer keeps it on the list or takes it off; the clone stays as it is."
                       elif $e.source == "turns" then "A session left this undone and nobody has come back to it. Your answer keeps it on the list or takes it off."
                       else "This was put on the list by hand, and its time has come. Your answer keeps it there or takes it off." end | say)
          | .text = ([$e | facts] | join("\n")) end end'
}

# od_unraised: the rows of od_past no open item is about.
od_unraised() {
  local past open
  [ -n "$OD_READ" ] || od_load || return 1
  past=$(od_past) && open=$(inbox_open) || return 1
  [ -n "$past" ] || return 0
  printf '%s\n' "$past" | jq -c --slurpfile o <(printf '%s\n' "$open") --slurpfile e <(printf '%s\n' "$OD_ALL") "$REFS"'
    def ids: map(strings | select(. != "") | ascii_downcase, (canon // empty)) | unique;
    def same($a; $b): $a == $b or ($a | endswith("/" + $b)) or ($b | endswith("/" + $a));
    ($o | map(.ticket // empty)) as $t
    | ([$o[] | .ticket, .ref, .pr, (.depends_on // [])[], ((.entries // [])[] | .entry, .pr)]
       + [$e[] | select(.key != null and (.key as $k | $t | index([$k]))) | names[]] | ids) as $asked
    | . as $p | ([$p.entry, $p.pr] + $p.refs | ids) as $mine
    | select(any($mine[]; . as $m | any($asked[]; same(.; $m))) | not)'
}

# od_rest <entry>: left with no answer, or still wanted: not before a week from now, then two, four, eight.
od_rest() {
  local f="$DIR/overdue/$1.json" was
  was=$(jq -c 'objects' "$f" 2>/dev/null); [ -n "$was" ] || was='{}'
  printf '%s' "$was" | jq -c --argjson now "$(od_now)" --argjson w "$OD_WEEK" '(.rounds // 0) as $n | {rounds: ($n + 1), since: $now, next: ($now + $w * ([8, pow(2; $n)] | min))}' | inbox_write "$f"
}

# od_awake: of the rows on stdin, those that do not rest. A promised date that comes after the rest began ends it.
od_awake() {
  local f rests
  # A file that does not read hides no entry.
  rests=$(for f in "$DIR"/overdue/*.json; do [ ! -f "$f" ] || jq -c --arg e "${f##*/}" '{($e | rtrimstr(".json")): {next: (.next // 0), since: (.since // 0)}}' "$f" 2>/dev/null; done)
  jq -c --argjson now "$(od_now)" --slurpfile r <(printf '%s\n' "$rests") '($r | add // {}) as $r | ($r[.entry] // {next: 0, since: 0}) as $z
    | select($z.next <= $now or (.promised != "" and ((.promised + "T00:00:00Z" | fromdateiso8601) as $by | $by > $z.since and $by <= $now)))'
}

# overdue_pass: the watch's part.
overdue_pass() {
  local now last f it e n past free row root drops few
  now=$(od_now); last=$(cat "$DIR/overdue/at" 2>/dev/null); case "$last" in ''|*[!0-9]*) last=0 ;; esac
  [ $((now - last)) -ge "${HI_OVERDUE_EVERY:-3600}" ] || return 0
  mkdir -p "$DIR/overdue" "$DIR/inbox/.entries" && echo "$now" >"$DIR/overdue/at" || return 1
  # Nothing is judged gone, and nothing raised, by a register that does not read.
  od_load && past=$(od_past) || { warn 'overdue: the register could not be read: nothing was raised'; return 1; }
  for f in "$DIR"/inbox/.entries/*.json; do
    [ -f "$f" ] && it=$(jq -c 'select(.kind == "entry")' "$f" 2>/dev/null) && [ -n "$it" ] || continue
    n=$(printf '%s\n' "$past" | jq -r --argjson i "$it" 'select((.entry as $e | $i.entries | any(.entry == $e)) and ($i.several != true or .drop)) | .entry')
    if [ -n "$n" ]; then
      # What is no part of it any more may come by itself.
      inbox_set "$f" ".entries |= map(select(.entry | IN($(printf '%s\n' "$n" | jq -Rnc '[inputs][]' | paste -sd, -))))" || return 1
      [ $((now - $(printf '%s' "$it" | jq '.at | fromdateiso8601'))) -ge "$OD_WEEK" ] || continue
      for e in $n; do od_rest "$e" || return 1; done
    fi
    rm -f "$f"
  done
  for f in "$DIR"/overdue/*.json; do e=${f##*/}; [ ! -f "$f" ] || [ -f "${DIR%/crew}/register/$e" ] || rm -f "$f"; done
  if [ -f "$DIR/overdue/raised" ]; then
    awk -F'\t' -v t=$((now - 86400)) '$1 > t' "$DIR/overdue/raised" >"$DIR/overdue/raised.new" && mv "$DIR/overdue/raised.new" "$DIR/overdue/raised" || return 1
  fi
  free=$(od_unraised) || { warn 'overdue: the register could not be read: nothing was raised'; return 1; }
  free=$(printf '%s\n' "$free" | od_awake); [ -n "$free" ] || return 0
  # Each with its place of work, asked once for a folder; one with none is shown in every place.
  free=$(printf '%s\n' "$free" | jq -r .dir | sort -u | while IFS= read -r e; do
      [ -n "$e" ] && [ -d "$e" ] && root=$(inbox_place "$e" </dev/null) || root=''
      jq -nc --arg d "$e" --arg r "$root" '{($d): $r}'
    done | jq -sc add | jq -c --slurpfile f <(printf '%s\n' "$free") '. as $r | $f[] | . + {root: ($r[.dir] // "")}')
  while IFS= read -r root; do
    # Those open here, and those raised in the last day and answered since.
    few=$({ od_open | jq -r --arg r "$root" 'select(.root == $r) | .id'
            [ ! -f "$DIR/overdue/raised" ] || AT_ROOT=$root awk -F'\t' '$3 == ENVIRON["AT_ROOT"] { print $2 }' "$DIR/overdue/raised"; } | sort -u | grep -c .)
    few=$((OD_FEW - few))
    drops=$(printf '%s\n' "$free" | jq -sc --arg r "$root" '[.[] | select(.root == $r and .drop)] | .[:20]')
    n=$(printf '%s' "$drops" | jq length)
    # One such question at a time.
    if [ "$n" -gt 1 ] && [ "$few" -gt 0 ] && [ -z "$(od_open | jq -r --arg r "$root" 'select(.root == $r and .several) | .id')" ]; then
      od_raise "$root" true "$drops" || return 1; few=$((few - 1))
    fi
    while IFS= read -r row; do
      [ -n "$row" ] && [ "$few" -gt 0 ] || continue
      od_raise "$root" false "$row" || return 1; few=$((few - 1))
    done <<EOT
$(printf '%s\n' "$free" | jq -c --arg r "$root" --argjson n "$n" 'select(.root == $r and ((.drop | not) or $n == 1)) | [.]')
EOT
  done <<EOT
$(printf '%s\n' "$free" | jq -r .root | sort -u)
EOT
}

# od_raise <root> <several: true or false> <the rows, a JSON array>
od_raise() {
  local id now; now=$(od_now)
  id="$([ "$2" = true ] && echo d || echo e)-$(event_id "$now$NL$3")"
  printf '%s' "$3" | jq -c --arg id "$id" --arg r "$1" --argjson s "$2" --argjson at "$now" '{id: $id, kind: "entry", folder: "sign", from: {role: "watch"}, for: {role: "person"},
    root: $r, at: ($at | todate), undoable: true, several: $s, title: (if $s then "\(length) pieces of begun work look given up" else .[0].title end),
    entries: map(del(.root, .first))}' | inbox_write "$DIR/inbox/.entries/$id.json" && printf '%s\t%s\t%s\n' "$now" "$id" "$1" >>"$DIR/overdue/raised"
}

# od_said <id>: when that item was answered, and with what; nothing when it was not.
od_said() { reg log read --kind decision | jq -rs --arg i "$1" 'map(select(.item == $i and .overdue != null)) | last // empty | "\(.at): \(.overdue)"'; }

# answer_entry <id> <reply json>: the person's word on the entries of that item.
answer_entry() {
  local it a said keep='' e rc=0 to
  it=$(inbox_item 'inbox answer' "$1") || exit 2
  od_load || die "inbox answer: the register could not be read, so nothing was done: $1 still waits"
  # What was touched or settled since is not theirs to lose by this answer.
  it=$(printf '%s\n' "$it" | od_full); [ -n "$it" ] || die "inbox answer: $1 no longer holds: nothing of it is overdue now"
  a=$(fact "$2" answer); said=$(fact "$2" reply)
  case "$a" in done|drop|keep) ;; *) die 'inbox answer: this takes {"answer": "done" (it is over) | "drop" (given up) | "keep" (still wanted, it comes back later), "reply": "<their words>"}' ;; esac
  [ -n "$said" ] || die 'inbox answer: the reply file has no "reply", their words'
  keep=$(printf '%s' "$2" | jq -r '.keep // [] | if type == "array" and all(.[]; type == "string") then .[] else error("no list") end' 2>/dev/null) || die 'inbox answer: "keep" is a list of entries, by their ids'
  for e in $keep; do
    printf '%s' "$it" | jq -e --arg e "$e" 'any(.entries[]; .entry == $e)' >/dev/null || die "inbox answer: $1 has no entry $e; nothing was done"
  done
  for e in $(printf '%s' "$it" | jq -r '.entries[].entry'); do
    to=$a; case "$NL$keep$NL" in *"$NL$e$NL"*) to=keep ;; esac
    if [ "$to" = keep ]; then
      od_rest "$e" && reg log append "$(jq -nc --arg e "$e" --arg i "$1" --arg r "$said" '{kind: "decision", entry: $e, overdue: "keep", item: $i, reply: $r}')" \
        && printf 'stays on the list, and is asked about again later: %s\n' "$e" || rc=1
    elif reg finish "$e" "$(jq -nc --arg a "$to" --arg i "$1" --arg r "$said" '{state: (if $a == "drop" then "dropped" else "done" end), overdue: $a, item: $i, reply: $r}')"; then
      printf '%s: %s\n' "$([ "$to" = drop ] && echo 'given up' || echo over)" "$e"
    else rc=1; fi
  done
  [ "$rc" -eq 0 ] || die "inbox answer: not all of $1 could be written; what is left still waits"
  rm -f "$DIR/inbox/.entries/$1.json"
}

# od_unswept: how many loose ends lie where no sweep job goes (each covers its project: `dir`, an umbrella's clones with it).
od_unswept() {
  local ends d c in=''
  ends=$(printf '%s\n' "$OD_ALL" | jq -c 'select(.kind == "pointer" and .source == "turns" and (has("key") | not) and ((.refs // []) | length) == 0) | {id, d: ((.clone // "") as $c | if $c != "" then $c else .cwd // "" end)}')
  [ -n "$ends" ] || { echo 0; return 0; }
  in=$(bash "$CONFIG" get --user .crew.jobs 2>/dev/null | jq -r '.[]? | select(type == "object" and .recommended == "sweep") | .dir // empty' \
    | while IFS= read -r d; do
        case "$d" in ("~"|"~/"*) d="$HOME${d#\~}" ;; esac
        d=$(cd "$d" 2>/dev/null && pwd -P) || continue
        # As sweep.sh, loose_items, has it: an umbrella's sweep goes through any checkout under it as well.
        printf '%s\n' "$d"; [ ! -f "$d/repos.txt" ] || printf '%s/\n' "$d"
        bash "$HERE/umbrella.sh" project "$d" 2>/dev/null </dev/null | cut -f1
      done)
  printf '%s\n' "$ends" | jq -r .d | sort | uniq -c | while read -r c d; do
    # Its folder is gone: no sweep goes through it (sweep.sh).
    [ -d "$d" ] || { echo "$c"; continue; }
    d=$( . "$HERE/threads-read.sh"; r=$(_repo "$d"); cd "${r:-$d}" 2>/dev/null && pwd -P)
    printf '%s\n' "$in" | D=${d:-?} awk '$0 == ENVIRON["D"] || (/\/$/ && index(ENVIRON["D"], $0) == 1) { ok = 1 } END { exit !ok }' || echo "$c"
  done | awk '{ n += $1 } END { print n + 0 }'
}

# overdue_line: under the listing, of the whole machine: how much is open, how much is held back, when the searches last ran
# and what they could not read, so that a list that is not whole, or a search that stopped, is seen. In the words of WORDS.
overdue_line() {
  local unswept=0 rest last jobs ran on='' j
  if { [ -z "$OD_READ" ] && ! od_load; } || ! rest=$(od_unraised); then echo 'begun work: the register could not be read' | said_lines; return 0; fi
  [ "$(bash "$CONFIG" get --user '.begun.enabled' 2>/dev/null)" != true ] || on=1
  jobs=$(bash "$CONFIG" get --user .crew.jobs 2>/dev/null | jq -c '[to_entries[]? | select((.value | type) == "object" and .value.recommended == "sweep") | .key]' 2>/dev/null); [ -n "$jobs" ] || jobs='[]'
  # A job's entry is there after a failed run too: only one that ended well (register.sh, `failed`)
  # went through them, and only one of the entry as it is now.
  ran=$(printf '%s' "$jobs" | jq -r '.[]' | while IFS= read -r j; do reg log read --entry "$j" --kind report </dev/null | jq -c 'select(if (.exit | type) == "number" then .exit == 0 else .confirmed_by != "exit" end) | {(.entry): .at}'; done | jq -sc 'reduce .[] as $r ({}; . + $r)'); [ -n "$ran" ] || ran='{}'
  [ "$jobs" = '[]' ] || unswept=$(od_unswept)
  last=$(jq -c 'objects' "${DIR%/crew}/begun/last.json" 2>/dev/null); [ -n "$last" ] || last='{}'
  printf '%s\n' "$OD_ALL" | jq -rs --argjson l "$last" --argjson now "$(od_now)" --arg on "$on" --argjson jobs "$jobs" --argjson ran "$ran" --argjson unswept "${unswept:-0}" --argjson held "$(printf '%s\n' "$rest" | grep -c .)" --argjson words "${WORDS:-[]}" "$JQ_SAY"'
    [(map(select(.kind == "pointer")) | "begun work: \(length) open"), "\($held) overdue and held back",
     (if $on == "" then "the clones are not searched, that is off" elif $l.at == null then "the clones were not searched yet"
      elif $now - ($l.at | fromdateiso8601) >= 259200 then "the search of the clones has STOPPED, last on \($l.at[:10])"
      else "the clones searched on \($l.at[:10])" end),
     (if $on == "" then empty else ($l.unread // []) | map(.repo | split("/") | last) | unique | select(length > 0) | "not read in full: \(join(", "))" end),
     (if $on == "" then empty else ([$l.unsure[]?.id] - map(.id) | unique | length) | select(. > 0) | "\(.) more it could not tell of" end),
     (map(select(.kind == "recurring-job" and (($ran[.id] // "") >= (.created_at // "") and $ran[.id] != null))) as $s
      | if $jobs == [] then (if any(.[]; .source == "turns") then "no job goes through the loose ends" else empty end)
        else (if ($jobs - ($s | map(.id))) != [] then "a sweep of the loose ends has NOT RUN yet" else empty end), if $s == [] then empty else ($s | map(.reported_at // "") | min | if . == "" then "?" else .[:10] end) as $d
          | if any($s[]; (.missed // 1) > 0) then "the sweep of the loose ends has STOPPED, last on \($d)" else "the loose ends gone through on \($d)" end end end),
     (if $unswept > 0 then "\($unswept) loose ends lie where no sweep goes" else empty end)]
    | map(say) | join("; ")'
}

inbox_cmd_overdue() { overdue_pass; }
