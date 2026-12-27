#!/usr/bin/env bash
# register.sh — the register (what is being done) and the log (what happened). The only reader
# and writer of both; the schema is reference/register.md.
#
#   register.sh add <id> <json>            create the entry, or merge these fields into it
#   register.sh get <id>                   the entry as JSON; exit 1 when there is none, 2 when it
#                                          is there and does not read
#   register.sh list [--kind K] [--parent P]   every entry, one JSON line each, by id, with its dues
#                                          (one that does not read is named on stderr and left out)
#   register.sh unread                     the files of the entries that do not read, one per line
#   register.sh finish <id> <json>         a finished entry leaves the register: its finishing
#                                          decision (<json>: state and more) with the entry as
#                                          facts goes to the log, then the entry is removed
#   register.sh remove <id>                take an entry out whose finishing decision is logged
#   register.sh state <id>                 {"id","state","since","reported_at","owed_at","missed"},
#                                          computed from the entry and the log
#   register.sh log append <json>          append one record (report | decision | feedback)
#   register.sh log read [--entry ID] [--kind K]   the records, oldest first, one JSON line each
#
# Register: one file per entry, $STATE/register/<id>.json. Log: $STATE/log.jsonl, append-only.
# $STATE is ${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}, hi-crew's root too.
# An entry's state is never written: `add` refuses a `state` field, and `state` reads it from the
# entry's decisions in the log. Every first use creates the inbox, the direction `inbox`
# ("settle small items") whose parent is the person.
#
# An entry is a direction, a goal, or a pointer to work that lives elsewhere. A direction is
# long-lived: a bar it is held to and a budget, and no end; a goal always has an end, its done
# criterion. Before format 3 (hi-lib.sh) a direction was a `goal` with a `bar` (a standing goal), and
# before format 2 a pointer was a `small-item`: each old shape is read as the new one wherever an
# entry or a finished one's facts are read, and never written (FOLD). A `recurring-job` is a pointer
# too, whose source is the job's runs: that kind is the source's name.
#
# Exit: 0 done, 1 not found (get, state, remove, finish), 2 refused (bad usage, a field the schema
# forbids, or a state dir written by a newer highness: hi-lib.sh's hi_state_format).
set -uo pipefail

# `list` goes by id in byte order on every box, whatever the person's locale sorts by.
export LC_ALL=C

STATE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"
# A state written by a newer highness: refused, never misread (hi-lib.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/hi-lib.sh"
hi_state_format || exit 2
REG="$STATE/register"
LOG="$STATE/log.jsonl"

die() { printf 'register: %s\n' "$*" >&2; exit 2; }
# HIGHNESS_NOW (a UTC time) stands in for the clock, so a test of the dues arithmetic is exact.
now() { if [ -n "${HIGHNESS_NOW:-}" ]; then printf '%s\n' "$HIGHNESS_NOW"; else date -u +%Y-%m-%dT%H:%M:%SZ; fi; }

# FOLD: an entry as this format has it. Applied at every read, so it asks no lock and no FORMAT, an
# entry an older copy writes late is folded too, and folding twice changes nothing.
# Format 2: a `small-item` is a `pointer`. Format 3: a `goal` with a `bar` and no `done_criterion`
# (a standing goal) is a `direction`; one with both stays a goal, refused by ENTRY_RULES on write.
FOLD='def fold: if type != "object" then .
    elif .kind == "small-item" then .kind = "pointer"
    elif .kind == "goal" and has("bar") and (has("done_criterion") | not) then .kind = "direction"
    else . end;'

# The dues view: jq defs shared by `state` and `list`. A time that does not parse gives null, for
# that entry or record only. `dues($m; $now)` reads an entry and adds reported_at (the later of
# its created_at and $m.at[id], the epoch of its latest report that settles a due, so a reused id does not inherit the
# reports of the entry it replaces), owed_at (reported_at + due) and missed (whole dues past
# owed_at: 0 until one full due after it). A run that failed (`failed`: a non-zero exit, a run put
# off with 75 included, a kill, or an exit source that gave no number: never started) settles no due, so a job that keeps failing is missed like one
# that stopped. The coordinator works only when woken: its due runs from the first batch after
# reported_at ($m.batches: the log's `crew: batch` reports, crew.sh's batch_seen), and with none it
# owes nothing (owed_at null, missed 0).
DUES='
  def epoch: try (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) catch null;
  def period: try ((.[:-1] | tonumber) * {"h": 3600, "d": 86400, "w": 604800}[.[-1:]]) catch null;
  def failed: if (.exit | type) == "number" then .exit != 0 else .confirmed_by == "exit" end;
  def last_reports: {batches: [.[] | select(.kind == "report" and .crew == "batch") | .at | strings | epoch | values], at: (reduce (.[] | select(.kind == "report" and (.entry | type) == "string" and (failed | not))
      # A result found by a check counts from when it appeared, not from when it was seen.
      | {e: .entry, t: (.result_at // .at | if type == "string" then epoch else null end)} | select(.t != null)) as $r
    ({}; .[$r.e] = ([.[$r.e] // $r.t, $r.t] | max)))};
  # A promise with a date of its own (`promised`) is due on it, and by its period from then on.
  # $settled: when it was last reported or decided, null for never: a date already past when the entry was made still holds.
  def owed($from; $d; $settled): ((.promised | strings | . + "T00:00:00Z" | epoch) // null) as $by | if $by != null and ($settled == null or $by >= $settled) then $by else $from + $d end;
  def dues($m; $now):
    ($m.at[.id]) as $last |
    ((.created_at | if type == "string" then epoch else null end) as $c
      | if $c == null then null elif $last == null then $c else ([$c, $last] | max) end) as $r
    | ((.due // "1d") | period) as $d
    | if $r == null or $d == null then {reported_at: null, owed_at: null, missed: null}
      else (if .id == "coordinator" then [($m.batches // [])[] | select(. > $r)] | min else $r end) as $from
        | if $from == null then {reported_at: ($r | todate), owed_at: null, missed: 0} else owed($from; $d; (if $last != null and $last > (.created_at | epoch) then $last else null end)) as $o
        | {reported_at: ($r | todate), owed_at: ($o | todate),
           missed: (if $now > $o then (($now - $o) / $d | floor) else 0 end)} end end;'

# What the dues are counted from: `at` {id: epoch}, each entry's latest report that settles a due, and
# `batches`, the epochs of the coordinator's batches: one pass over the log.
last_reports() {
  if [ -f "$LOG" ]; then jq -cs "$DUES last_reports" "$LOG"; else printf '{}'; fi
}

# An id becomes a file name: letters, digits, dash, underscore, dot, no leading dot (the rule of
# hi-crew's ticket keys, so a key is an id unchanged). `person` is the top of every parent chain,
# never an entry.
check_id() {
  case "$1" in
    ''|*[!A-Za-z0-9._-]*|.*) die "bad id: '$1'" ;;
    person) die "'person' is the top of every parent chain, not an entry id" ;;
  esac
}
entry_file() { printf '%s/%s.json\n' "$REG" "$1"; }

# The schema an entry must meet once merged, as one line of reasons (empty when it holds).
ENTRY_RULES='
  def kinds: ["direction", "goal", "pointer", "recurring-job"];
  def limits_end: ["done_criterion", "appetite", "plan"];
  def limits_held: ["bar", "budget"];
  [ (if (.kind | type) != "string" or ([kinds[] as $k | $k == .kind] | any | not)
       then "kind must be one of \(kinds | join(", "))" else empty end),
    (if (.parent | type) != "string" or .parent == ""
       then "parent is required: an entry id or person" else empty end),
    (if (.due | type) != "string" or (.due | test("^[1-9][0-9]*[hdw]$") | not)
       then "due must be a period such as 1d, 12h or 2w" else empty end),
    (if has("promised") and ((.promised | type) != "string" or (.promised | test("^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$") | not))
       then "promised must be a date such as 2027-01-31" else empty end),
    (if .kind == "goal" then
       # A goal always has an end: its done criterion. A bar belongs to a direction.
       (if has("done_criterion") | not then "a goal carries a done_criterion: a goal always has an end (ongoing work is a direction, with a bar)"
        else (limits_held[] as $f | select(has($f)) | "a goal has no \($f): only a direction has one") end)
     elif .kind == "direction" then
       # A direction is held to its bar, with no end.
       (if has("bar") | not then "a direction carries a bar: the level it is held to"
        else (limits_end[] as $f | select(has($f)) | "a direction has no \($f): it has no end") end)
     else ((limits_end + limits_held)[] as $f | select(has($f))
       | "only a goal or a direction has \($f)") end)
  ] | join("; ")'

# write_entry <id> <json>: the whole entry, checked, written atomically (tmp + mv).
write_entry() {
  local f tmp bad
  f=$(entry_file "$1")
  bad=$(printf '%s' "$2" | jq -r "$ENTRY_RULES") || die "add: could not check $1"
  [ -z "$bad" ] || die "add $1: $bad"
  mkdir -p "$REG" || die "could not create $REG"
  tmp="$f.tmp.$$"
  printf '%s\n' "$2" >"$tmp" && mv "$tmp" "$f" || { rm -f "$tmp"; die "could not write $f"; }
}

# The inbox exists from the first use on. Written only while absent; two first uses racing each
# write a whole file, so the one left is whole.
ensure_inbox() {
  local f; f=$(entry_file inbox)
  [ -f "$f" ] && return 0
  write_entry inbox "$(jq -cn --arg now "$(now)" '{id: "inbox", kind: "direction",
    bar: "settle small items", parent: "person", due: "1d", created_at: $now, updated_at: $now}')"
}

# check_parent <id> <parent>: the parent is the person, or an entry that is not <id> and has not
# <id> above it.
check_parent() {
  local id=$1 p=$2 n=0
  [ "$p" = person ] && return 0
  [ "$p" != "$id" ] || die "add $id: an entry cannot be its own parent"
  check_id "$p"
  while [ "$p" != person ]; do
    [ -f "$(entry_file "$p")" ] || die "add $id: no entry '$p' to be its parent"
    [ "$p" != "$id" ] || die "add $id: parent $2 would make a loop"
    p=$(jq -r '.parent' "$(entry_file "$p")") || die "add $id: could not read $p"
    n=$((n + 1)); [ "$n" -lt 10000 ] || die "add $id: the parent chain does not end"
  done
}

cmd_add() {
  [ $# -eq 2 ] || die 'usage: add <id> <json>|-'
  # `-`: the fields on stdin, for an object too big to pass as an argument (128 KiB).
  [ "$2" != - ] || set -- "$1" "$(cat)"
  local id=$1 f merged bad t
  check_id "$id"
  f=$(entry_file "$id")
  # The object goes to jq through a pipe, never as an argument (128 KiB argv limit).
  bad=$(printf '%s' "$2" | jq -r --arg id "$id" 'if type != "object" then "the second argument must be a JSON object"
      elif has("state") then "state is computed from the log, never written"
      elif has("reported_at") or has("owed_at") or has("missed")
        then "reported_at, owed_at and missed are computed from the log, never written"
      elif has("id") and .id != $id then "its id is \(.id | tojson), not \($id)"
      else "" end' 2>/dev/null) || die 'add: the second argument must be JSON'
  [ -z "$bad" ] || die "add $id: $bad"
  t=$(now)
  if [ -f "$f" ]; then
    cmd_get "$id" >/dev/null
    merged=$(printf '%s' "$2" | jq -c --slurpfile e "$f" --arg now "$t" "$FOLD"'$e[0] + . + {updated_at: $now} | fold') || die "add: could not read $f"
  else
    merged=$(printf '%s' "$2" | jq -c --arg id "$id" --arg now "$t" "$FOLD"'{id: $id, due: "1d", created_at: $now} + . + {updated_at: $now} | fold')
  fi
  check_parent "$id" "$(printf '%s' "$merged" | jq -r '.parent // "person"')"
  write_entry "$id" "$merged"
}

cmd_get() {
  [ $# -eq 1 ] || die 'usage: get <id>'
  check_id "$1"
  local f; f=$(entry_file "$1")
  [ -f "$f" ] || return 1
  # An entry that is there and does not read (damaged, empty) is not a missing one (highness#548).
  local e; e=$(jq -c "$FOLD"'fold | objects' "$f" 2>/dev/null) && [ -n "$e" ] || die "get $1: cannot read $f"
  printf '%s\n' "$e"
}

cmd_list() {
  local kind='' parent='' f
  while [ $# -gt 0 ]; do
    case "$1" in
      --kind|--parent) [ $# -ge 2 ] || die "usage: list [--kind K] [--parent P]"
        if [ "$1" = --kind ]; then kind=$2; else parent=$2; fi; shift 2 ;;
      *) die "usage: list [--kind K] [--parent P]" ;;
    esac
  done
  [ "$kind" != small-item ] || kind=pointer
  # The log is read once for every entry; each entry gets its dues added (DUES).
  local last t; last=$(last_reports) || die "list: could not read $LOG"; t=$(now_epoch) || exit 2
  for f in "$REG"/*.json; do
    [ -f "$f" ] || continue
    # One that does not read hides no other, and is named, an empty one too: left out in silence, it would read as
    # "no such work". One that left since the glob is no fault.
    [ -s "$f" ] && jq -c --arg k "$kind" --arg p "$parent" --argjson m "$last" --argjson now "$t" "$FOLD$DUES"'
      fold | select(($k == "" or .kind == $k) and ($p == "" or .parent == $p)) | . + dues($m; $now)' "$f" 2>/dev/null \
      || [ ! -e "$f" ] || printf 'register: list: cannot read %s, so it is not in the list\n' "$f" >&2
  done
  return 0
}

# unread: the files of the entries that do not read, one per line; nothing when all do.
cmd_unread() {
  local f all=()
  for f in "$REG"/*.json; do [ ! -f "$f" ] || all+=("$f"); done
  [ ${#all[@]} -gt 0 ] || return 0
  # One jq for them all; file by file only when that one stumbled.
  [ "$(jq -c 'objects | 1' "${all[@]}" 2>/dev/null | wc -l | tr -d ' ')" != "${#all[@]}" ] || return 0
  for f in "${all[@]}"; do [ -n "$(jq -c 'objects | 1' "$f" 2>/dev/null)" ] || printf '%s\n' "$f"; done
}

# The clock (or HIGHNESS_NOW) as epoch seconds.
now_epoch() { jq -n --arg t "$(now)" "$DUES"'$t | epoch // error("bad time")' 2>/dev/null || die "not a UTC time: $(now)"; }

# The entries that name <id> as their parent, each after a space (empty when none).
children_of() {
  local g kids=''
  for g in "$REG"/*.json; do
    [ -f "$g" ] || continue
    [ "$(jq -r '.parent' "$g")" = "$1" ] && kids="$kids $(basename "$g" .json)"
  done
  printf '%s' "$kids"
}

# remove <id>: an entry leaves the register. A finished one leaves through `finish`, which logs its
# last facts first; `remove` alone is for an entry whose decision is already logged. Refused while
# another entry names it as its parent: a child would point at nothing.
cmd_remove() {
  [ $# -eq 1 ] || die 'usage: remove <id>'
  check_id "$1"
  local f kids; f=$(entry_file "$1")
  [ -f "$f" ] || return 1
  kids=$(children_of "$1")
  [ -z "$kids" ] || die "remove $1: it is the parent of$kids"
  rm -f "$f" || die "remove $1: could not delete $f"
}

# finish <id> <json>|-: a finished entry leaves the register, one rule for every kind. <json> is
# the finishing decision's own fields: `state` (the word it finished in) and any others (a result,
# a reason). The record is {kind: decision, entry: <id>, …, facts: <the entry as it was>}. Every
# check runs before anything is written; then the record goes to the log and the entry is removed.
cmd_finish() {
  [ $# -eq 2 ] || die 'usage: finish <id> <json>|-'
  check_id "$1"
  local f kids rec
  f=$(entry_file "$1")
  [ -f "$f" ] || return 1
  if [ "$2" = - ]; then rec=$(cat); else rec=$2; fi
  printf '%s' "$rec" | jq -e 'type == "object"' >/dev/null 2>&1 || die 'finish: the decision must be a JSON object'
  printf '%s' "$rec" | jq -e '(.state | type) == "string"' >/dev/null || die "finish $1: the decision needs the state it finishes in"
  printf '%s' "$rec" | jq -e 'has("kind") or has("entry") or has("facts")' >/dev/null \
    && die "finish $1: kind, entry and facts are set by finish"
  kids=$(children_of "$1")
  [ -z "$kids" ] || die "finish $1: it is the parent of$kids; finish or move them first"
  # The entry read from its file, never passed as an argument: a goal's plan can outgrow one.
  rec=$(printf '%s' "$rec" | jq -c --arg id "$1" --slurpfile e "$f" "$FOLD"'{kind: "decision", entry: $id} + . + {facts: ($e[0] | fold)}') \
    || die "finish $1: could not build the record from $f"
  log_append "$rec"
  rm -f "$f" || die "finish $1: its decision is logged, but $f could not be deleted; run remove $1"
}

# A record's state is a word; it rides only on a decision about an entry (a goal opened, driven,
# parked, done or dropped, a direction opened or closed, is his word).
LOG_RULES='
  def kinds: ["report", "decision", "feedback"];
  if type != "object" then "a record must be a JSON object"
  elif (.kind | type) != "string" or ([kinds[] as $k | $k == .kind] | any | not) then "kind must be one of \(kinds | join(", "))"
  elif has("entry") and ((.entry | type) != "string" or (.entry | test("^[A-Za-z0-9_-][A-Za-z0-9._-]*$") | not) or .entry == "person")
    then "entry must be an entry id"
  elif has("state") and (.kind != "decision" or (has("entry") | not)) then "a state rides only on a decision about an entry"
  elif has("state") and ((.state | type) != "string" or (.state | test("^[a-z][a-z-]*$") | not)) then "state must be a lowercase word"
  elif has("at") and (.at | type) != "string" then "at must be a UTC time"
  elif .kind != "report" and (has("did") or has("skipped") or has("confirmed_by"))
    then "did, skipped and confirmed_by ride only on a report"
  elif .kind == "report" and ([("did", "skipped", "result") as $f | select(has($f) and (.[$f] | type) != "string")] | length) > 0
    then "on a report, did, skipped and result are text"
  elif has("confirmed_by") and ((.confirmed_by | type) != "string" or (.confirmed_by | test("^[a-z][a-z-]*$") | not))
    then "confirmed_by must be a lowercase word: the source that confirmed the result (exit, forge, orca, tracker…)"
  elif has("confirmed_by") and (has("result") | not) then "confirmed_by confirms a result: the report has none"
  else "" end'

# log_append <record>: checks it against LOG_RULES, stamps `at` when absent, appends it.
log_append() {
  local bad line
  bad=$(printf '%s' "$1" | jq -r "$LOG_RULES" 2>/dev/null) || die 'log append: not JSON'
  [ -z "$bad" ] || die "log append: $bad"
  line=$(printf '%s' "$1" | jq -c --arg now "$(now)" '{at: $now} + .') || die 'log append: could not read the record'
  mkdir -p "$STATE" || die "could not create $STATE"
  # One write per record, so concurrent appends do not interleave inside a line.
  printf '%s\n' "$line" >>"$LOG" || die "log append: could not write $LOG"
}

cmd_log() {
  local sub=${1:-}; [ $# -eq 0 ] || shift
  case "$sub" in
    append)
      [ $# -eq 1 ] || die 'usage: log append <json>|-'
      local rec
      # `-`: the record on stdin, for one too big to pass as an argument (128 KiB).
      if [ "$1" = - ]; then rec=$(cat); else rec=$1; fi
      log_append "$rec" ;;
    read)
      local entry='' kind=''
      while [ $# -gt 0 ]; do
        case "$1" in
          --entry|--kind) [ $# -ge 2 ] || die 'usage: log read [--entry ID] [--kind K]'
            if [ "$1" = --entry ]; then entry=$2; else kind=$2; fi; shift 2 ;;
          *) die 'usage: log read [--entry ID] [--kind K]' ;;
        esac
      done
      [ -f "$LOG" ] || return 0
      # Facts of an entry finished before format 2 are folded; the record's own kind is another thing.
      jq -c --arg e "$entry" --arg k "$kind" "$FOLD"'select(($e == "" or .entry == $e) and ($k == "" or .kind == $k))
        | if (.facts | type) == "object" then .facts |= fold else . end' "$LOG" ;;
    *) die 'usage: log append <json> | log read [--entry ID] [--kind K]' ;;
  esac
}

# state <id>: the state of the entry's last decision that names one, since that decision; with
# none, open since the entry was created.
cmd_state() {
  [ $# -eq 1 ] || die 'usage: state <id>'
  check_id "$1"
  local f last=''; f=$(entry_file "$1")
  [ -f "$f" ] || return 1
  [ -f "$LOG" ] && last=$(jq -c --arg id "$1" 'select(.kind == "decision" and .entry == $id and has("state"))
    | {state, since: .at}' "$LOG" | tail -1)
  [ -n "$last" ] || last=$(jq -c '{state: "open", since: .created_at}' "$f")
  local m t; m=$(last_reports) || die "state: could not read $LOG"; t=$(now_epoch) || exit 2
  printf '%s' "$last" | jq -c --arg id "$1" --slurpfile e "$f" --argjson m "$m" --argjson now "$t" \
    "$DUES"'{id: $id} + . + ($e[0] | dues($m; $now))'
}

# rises [--at ID]: what has risen (reference/register.md, Rise), one JSON line per entry, by id.
# Three facts rise. A recurring job whose last run failed (`failed`; exit 75, put off, is none) is at
# the person at once, wherever it sits, until a run succeeds, unless its entry names a `repair`, the ticket an
# agent has it in (jobs-look.sh): then only a missed due brings it to them. The others climb: a missed report
# (`missed`, the dues view) and a pointer still in the inbox,
# undecided, past its due (`undecided`: whole dues past its state's since + due, the same
# arithmetic). Each climbs one level up its parent chain per due missed, the larger of the two, and
# stops at the person. Computed at every read from the entries and the log; nothing is written,
# so the watch can run it as often as it likes and stamp the time of its own check.
cmd_rises() {
  local at=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --at) [ $# -ge 2 ] || die 'usage: rises [--at ID]'; at=$2; shift 2 ;;
      *) die 'usage: rises [--at ID]' ;;
    esac
  done
  local m t dec='{}' runs='{}'; m=$(last_reports) || die "rises: could not read $LOG"; t=$(now_epoch) || exit 2
  # The last decision with a state per entry: {id: at}, the time its undecided clock starts from.
  if [ -f "$LOG" ]; then
    dec=$(jq -cs 'reduce (.[] | select(.kind == "decision" and (.entry | type) == "string" and has("state")
      and (.at | type) == "string")) as $d ({}; .[$d.entry] = $d.at)' "$LOG") || die "rises: could not read $LOG"
    # The runs per entry: {id: {ok: {t}, bad: {t, r, out, err}, off: the same}}: when it
    # succeeded, its last real failure since then, and its last run put off (exit 75), each with its result and
    # the end of its output. A put-off run is kept apart: it must not hide the failure before it.
    runs=$(jq -cs "$DUES"'reduce (.[] | select(.kind == "report" and (.entry | type) == "string")
      | (if failed then (if .exit == 75 then "off" else "bad" end) elif .exit == 0 or .confirmed_by == "check" then "ok" else empty end) as $w
      | {w: $w, e: .entry, t: (.at | if type == "string" then epoch else null end),
         run: {r: (.result // "exit \(.exit)"), out: ((.stdout_tail | strings) // null), err: ((.stderr_tail | strings) // null)}} | select(.t != null)) as $r
      ({}; if (.[$r.e][$r.w].t // $r.t) > $r.t or ($r.w == "bad" and (.[$r.e].ok.t // $r.t) > $r.t) then .
        elif $r.w != "ok" then .[$r.e][$r.w] = {t: $r.t} + $r.run
        else .[$r.e].ok = {t: $r.t} | if (.[$r.e].bad.t // $r.t) <= $r.t then del(.[$r.e].bad) else . end end)' "$LOG") || die "rises: could not read $LOG"
  fi
  set -- "$REG"/*.json
  [ -f "$1" ] || return 0
  jq -cs --arg at "$at" --argjson m "$m" --argjson dec "$dec" --argjson now "$t" \
    --slurpfile runs <(printf '%s' "$runs") "$FOLD$DUES"'
    map(fold) | (map({key: .id, value: .}) | from_entries) as $E
    # climb($id; $n): the entry $n levels above $id; the person once the chain ends (a parent gone
    # from the register counts as the end).
    | def climb($id; $n): if $n <= 0 or $id == "person" then $id
        else ($E[$id].parent // "person") as $p
          | (if ($E[$p] | type) == "object" then climb($p; $n - 1) else "person" end) end;
    # goal_of($id): the goal or direction the entry is shown under: itself when one, else the
    # nearest above.
    def goal_of($id): if $id == "person" or ($E[$id] | type) != "object" then null
        elif $E[$id].kind == "goal" or $E[$id].kind == "direction" then $id else goal_of($E[$id].parent // "person") end;
    .[]
    | . as $e
    | dues($m; $now) as $d
    | ((.due // "1d") | period) as $p
    | (if .kind == "pointer" and .parent == "inbox" and $p != null then
         ([(.created_at | if type == "string" then epoch else null end), ($dec[.id] // null | if type == "string" then epoch else null end)]
           | map(select(. != null)) | if length == 0 then null else max end) as $s
         | if $s == null then 0 else owed($s; $p; ((.created_at | strings | epoch) as $c | $dec[.id] | if type == "string" then epoch | select(. > $c) else null end) // null) as $o | if $now > $o then (($now - $o) / $p | floor) else 0 end end
       else 0 end) as $u
    # Begun work found in a clone (wt-begun.sh) rises nowhere: there may be many at once.
    | (.source == "trace") as $found
    | (if $found then 0 else $u end) as $u
    # No ticket `key`, but the refs or the session it came from (linked work, a loose end): no worker
    # holds it, so nobody owes its report.
    | (if $found then 0 elif .kind == "pointer" and (has("key") | not) and (((.refs // []) | length) > 0 or has("session")) then 0 else ($d.missed // 0) end) as $mi
    | ($runs[0][.id] // {}) as $x
    | (.created_at | if type == "string" then epoch else null end) as $c
    | (.kind == "recurring-job" and $x.bad != null and ($c == null or $x.bad.t >= $c) and (.repair // "") == "") as $failed
    | ([$mi, $u, (if $failed then 1 else 0 end)] | max) as $level
    | select($level >= 1)
    | (if $failed then "person" else climb(.id; $level) end) as $to
    | select($at == "" or $to == $at)
    | {id, kind, parent} + (if has("title") then {title} else {} end)
      + {why: ([if $mi >= 1 then "missed" else empty end, if $u >= 1 then "undecided" else empty end,
              if $failed then "failed" else empty end]),
         missed: $mi, undecided: $u, level: $level, at: $to, goal: goal_of(.id), owed_at: $d.owed_at}
    # A job: when it last succeeded since its entry was made, null for never; no field when no run
    # told its exit. Then its last failure since that success, or, missed
    # though it runs, its last run put off since the last report that settled, with the end of that run'"'"'s output (outside text).
    | . + (if $e.kind != "recurring-job" then {} else
          ([$x[] | .t | select($c == null or . >= $c)] | length) as $told
          | if $told == 0 then {} else {last_ok: ($x.ok.t // null | if . != null and ($c == null or . >= $c) then todate else null end)} end end)
        + ((if $failed then $x.bad else first(($x.bad, $x.off) | select(. != null and $mi >= 1 and .t >= ($d.reported_at | epoch))) // null end)
           | if . == null then {} else {last_exit: .r, failed_at: (.t | todate)}
               + (if .out then {stdout_tail: .out} else {} end) + (if .err then {stderr_tail: .err} else {} end) end)' "$@"
}

command -v jq >/dev/null 2>&1 || die 'jq is required'
cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in
  add|get|list|unread|remove|finish|state|rises|log) ensure_inbox ;;
  *) die 'usage: register.sh add|get|list|unread|remove|finish|state|rises|log …' ;;
esac
case "$cmd" in
  add) cmd_add "$@" ;;
  remove) cmd_remove "$@" ;;
  finish) cmd_finish "$@" ;;
  get) cmd_get "$@" ;;
  list) cmd_list "$@" ;;
  unread) cmd_unread ;;
  state) cmd_state "$@" ;;
  rises) cmd_rises "$@" ;;
  log) cmd_log "$@" ;;
esac
