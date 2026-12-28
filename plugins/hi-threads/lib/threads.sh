#!/usr/bin/env bash
# threads.sh — a per-machine journal of work threads, brought up to date after every Claude turn.
#
# A thread is one outcome the person works toward. After each turn the Stop hook starts a
# detached job that reads the session's transcript from its cursor, cuts it down (digest.jq),
# gives it with the project's open threads to a model (prompt.md) and applies the changes the
# model returns. Every session on the machine writes the one journal, so any session can read
# what the others did and left.
#
# State, under ${HIGHNESS_STATE:-${XDG_STATE_HOME:-~/.local/state}/highness}/threads/:
#   threads.json        {"threads": [ … ]}, written only under the `journal` lock
#   cursors/<session>   the transcript byte offset read so far
#   origin/<session>    where the live hook started reading a session it met mid-way
#   backfilled/<session>  the session's history was replayed
#   replayed/<session>  where a replay stopped when the model failed; the next one goes on there
#   events.jsonl        one line per status change: at, id, from, to, session
#   log                 the jobs' stderr and notes, one line per distinct message (see _log_in)
#   swept               touched by the last sweep
#
# Config (highness config.sh): threads.enabled (default true), threads.model (default sonnet),
# threads.comment.lang (en or ru), and threads.comment.commands, read from the user file only
# (see _comments); threads.check.pr, threads.check.ticket and threads.check.stale_days for the
# live check (threads-read.sh, th_check); threads.sweep.hours and threads.sweep.imported_days for
# the sweep (th_sweep), read from the user file only: the journal is the machine's, every project.
#
#   threads.sh hook-stop                Stop hook: payload on stdin; starts the job, prints nothing
#   threads.sh hook-start               SessionStart hook: the project's top open threads as context
#   threads.sh process <transcript> <session> <cwd>
#                                       read from the cursor to the end, update the journal
#   threads.sh replay <transcript> <session> <cwd> [<end>]
#                                       one turn at a time from byte 0 to <end>; posts no comments
#                                       (backfill, measuring)
#   threads.sh sessions [--days N]      this project's transcripts, oldest first (default 14 days)
#   threads.sh backfill [--days N]      replay the history of each not backfilled yet
#   threads.sh digest <transcript> [<from>]   the cut-down text from byte <from>
#   threads.sh list [--all | --project <dir>] [--json]   ranked threads (default: the cwd's project)
#   threads.sh pulse                    the threads as hi-crew pulse section lines (JSON), after a
#                                       live check
#   threads.sh check [--all | --project <dir>] [--ttl S] [--wait]
#                                       close the threads whose PRs merged and tickets closed
#                                       (threads-read.sh; also after every processed turn)
#   threads.sh sweep                    the whole journal: close what landed, age out imported
#                                       threads (th_sweep; also after a turn, once a day)
#   threads.sh log-in                   fold the lines on stdin into the log
#   threads.sh project [<dir>]          the project a directory belongs to
#   threads.sh relay <cwd> <session> <brief>   give a thread's own session the brief (threads-read.sh)
#   threads.sh fork <topic>             a side topic in a new tab: this whole conversation copied into
#                                       a new session, registered as its own thread (th_fork)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHUNK_MAX=${HI_THREADS_CHUNK_MAX:-60000}
. "$HERE/threads-read.sh"   # th_project, _repo, th_list, th_check, th_pulse, th_relay, _lock

_cfg() { bash "$HERE/config.sh" get "$1" 2>/dev/null; }
# A setting of the machine's one journal, not of the repo a session happens to run in.
_cfg_user() { bash "$HERE/config.sh" get --user "$1" 2>/dev/null; }
_log() { printf '%s\n' "$*" | _log_in; }

# The log holds one line per distinct message: "<last seen> <message>", or
# "<last seen> (x<count> since <first seen>) <message>" once it repeats, newest last. A job that
# fails the same way every turn (a hook warning on stderr, a usage limit) then costs one line, and
# a new error stays visible. Lines on stdin are messages seen now; a log written before this
# format is folded on the first write. Under the `log` lock; when it is busy the lines are
# appended as they are, and the next write folds them.
_log_in() {
  local new now t0
  mkdir -p "$TH_DIR"
  new=$(mktemp); now=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  grep -v '^[[:space:]]*$' >"$new"
  [ -s "$new" ] || { rm -f "$new"; return 0; }
  if ! _lock log 25; then
    sed "s/^/$now /" "$new" >>"$TH_DIR/log"; rm -f "$new"; return 0
  fi
  touch "$TH_DIR/log"
  # a line with no time takes the one before it; lines before any take the log's first time
  t0=$(grep -m1 -o '^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z' "$TH_DIR/log")
  awk -v now="$now" -v newf="$new" -v prev="${t0:-$now}" '
    function seen(t, f, n, m) {
      if (!(m in cnt)) { cnt[m] = 0; first[m] = f; last[m] = t }
      if (f < first[m]) first[m] = f
      if (t > last[m]) last[m] = t
      cnt[m] += n; ord[m] = ++k
    }
    function fold(line, t,   m, i, hdr, a) {
      m = line
      if (line ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z /) {
        t = substr(line, 1, 20); m = substr(line, 22); prev = t
        if (m ~ /^\(x[0-9]+ since [^)]*\) /) {
          i = index(m, ")"); hdr = substr(m, 2, i - 2); m = substr(m, i + 2)
          split(hdr, a, " "); seen(t, a[3], substr(a[1], 2) + 0, m); return
        }
      }
      if (m != "") seen(t, t, 1, m)
    }
    FILENAME != newf { fold($0, prev); next }
    { fold($0, now) }
    END {
      for (m in ord) at[ord[m]] = m
      for (i = 1; i <= k; i++) {
        if (!(i in at)) continue
        m = at[i]
        if (cnt[m] > 1) printf "%s (x%d since %s) %s\n", last[m], cnt[m], first[m], m
        else printf "%s %s\n", last[m], m
      }
    }' "$TH_DIR/log" "$new" >"$TH_DIR/log.new" && mv "$TH_DIR/log.new" "$TH_DIR/log"
  rm -f "$new" "$TH_DIR/log.new"
  _unlock log
}

# Complete lines of <transcript> from byte <from> into <out>; prints the new cursor.
_chunk() { # <transcript> <from> <out>
  local size
  tail -c +"$(($2 + 1))" "$1" >"$3" 2>/dev/null || : >"$3"
  if [ -s "$3" ] && [ "$(tail -c 1 "$3" | od -An -c | tr -d ' ')" != '\n' ]; then
    sed '$d' "$3" >"$3.t" && mv "$3.t" "$3"   # the last line is still being written
  fi
  size=$(wc -c <"$3" | tr -d ' ')
  printf '%s\n' "$(($2 + size))"
}

th_digest() { # <transcript> [<from>]
  local t; t=$(mktemp)
  _chunk "$1" "${2:-0}" "$t" >/dev/null
  jq -r -f "$HERE/digest.jq" "$t" 2>/dev/null
  rm -f "$t"
}

# The model's reply on stdout: a JSON object with `ops`. Input file on $1.
_model() {
  local model out err
  model=${HI_THREADS_MODEL:-$(_cfg .threads.model)}; model=${model:-sonnet}
  err=$(mktemp)
  out=$(cd "$TH_DIR" && HI_THREADS_INNER=1 claude -p --model "$model" --no-session-persistence \
        --tools '' --strict-mcp-config --settings '{"disableAllHooks":true}' \
        --system-prompt "$(cat "$HERE/prompt.md")" <"$1" 2>"$err")
  _log_in <"$err"; rm -f "$err"
  # The reply is the ops object, at times with a sentence or a code fence around it: take the
  # last {"ops": ...} that parses, from its brace to the last closing brace.
  if ! printf '%s' "$out" | jq -Rsc '. as $t | [match("\\{\\s*\"ops\"\\s*:"; "g").offset]
        | map($t[.:] | .[:rindex("}") + 1] | fromjson?
              | select(type == "object" and (.ops | type) == "array"))
        | last // empty' 2>/dev/null | grep .; then
    # Not JSON: a usage limit, an outage; its words go to the log, so the cause shows there.
    _log "model said: $(printf '%s' "$out" | tr '\n' ' ' | cut -c1-200)"
    return 1
  fi
}

# The threads the model sees: the project's open ones, and the ones closed in the last two days.
_context() { # <project> <session>
  [ -f "$TH_JOURNAL" ] || { echo '[]'; return 0; }
  jq -c --arg p "$1" --arg s "$2" --argjson now "$(date +%s)" '
    [.threads[] | select(.project == $p)
     | select((.status | IN("done", "dropped") | not) or ($now - .updated_epoch < 172800))
     | {id, title, status, next, open_items, waits_on, ticket, pr, updated,
        this_session: (.sessions | index($s) != null)}]' "$TH_JOURNAL"
}

_apply() { # <ops-json> <session> <cwd> <project>
  local repo now iso closed replay=false
  repo=$(_repo "$3"); now=$(date +%s); iso=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  [ -z "${HI_THREADS_REPLAY:-}" ] || replay=true
  _lock journal || { _log "apply: journal lock busy, dropped ops for $2"; return 1; }
  [ -f "$TH_JOURNAL" ] || echo '{"threads":[]}' >"$TH_JOURNAL"
  # `imported`: the thread was made by a replay of an old session (backfill) and no live turn
  # touched it since; the sweep ages such threads out (th_sweep).
  jq --argjson ops "$1" --arg s "$2" --arg cwd "$3" --arg p "$4" --arg repo "$repo" \
     --argjson now "$now" --arg iso "$iso" --argjson replay "$replay" '
    def fields: with_entries(select(.key | IN("title","status","next","open_items","waits_on","ticket","pr")))
                | with_entries(select(.value != null and .value != ""));
    def touch($o): .updated = $iso | .updated_epoch = $now | .last_session = $s | .last_cwd = $cwd
      | if $replay then . else .imported = false end
      | .sessions = ((.sessions // []) + [$s] | unique)
      | .repos = ((.repos // []) + (if $repo == "" then [] else [$repo] end) | unique)
      | .history = ((.history // []) + [{at: $iso, session: $s, note: ($o.note // "")}] | .[-20:]);
    reduce ($ops.ops | to_entries[]) as $e (.;
      $e.value as $o
      | if $o.op == "create" then
          .threads += [({id: ("t" + ($now | tostring) + "-" + ($e.key | tostring)), project: $p,
                         created: $iso, status: "active", open_items: [], waits_on: "none",
                         ticket: "", pr: "", next: "", title: "", imported: $replay} + ($o | fields)
                        + (if ($o.parent // "") != "" then {parent: $o.parent} else {} end) | touch($o))]
        elif ($o.op == "update" or $o.op == "close") and ($o.id | type) == "string" then
          .threads |= map(if .id == $o.id then
                            (. + ($o | fields)
                             | if $o.op == "close" then .status = ($o.status // "done") else . end
                             | if .status | IN("done", "dropped")
                               then .waits_on = "none" | .next = "" | .open_items = [] else . end
                             | touch($o))
                          else . end)
        else . end)' "$TH_JOURNAL" >"$TH_JOURNAL.new" 2>"$TH_JOURNAL.err" || { _log_in <"$TH_JOURNAL.err"; rm -f "$TH_JOURNAL.new" "$TH_JOURNAL.err"; _unlock journal; return 1; }
  rm -f "$TH_JOURNAL.err"
  # one event per status change, for whatever acts on a thread going quiet or closing
  jq -c -n --slurpfile a "$TH_JOURNAL" --slurpfile b "$TH_JOURNAL.new" --arg s "$2" --arg iso "$iso" '
    ($a[0].threads | map({key: .id, value: .status}) | from_entries) as $old
    | $b[0].threads[] | select(.status != ($old[.id] // "new"))
    | {at: $iso, id, from: ($old[.id] // "new"), to: .status, session: $s}' >"$TH_JOURNAL.ev" 2>/dev/null
  cat "$TH_JOURNAL.ev" >>"$TH_DIR/events.jsonl"
  mv "$TH_JOURNAL.new" "$TH_JOURNAL"
  closed=$(jq -r 'select(.to | IN("done", "dropped")) | .id' "$TH_JOURNAL.ev" 2>/dev/null)
  rm -f "$TH_JOURNAL.ev"
  _unlock journal
  _comments $closed
}

# Secrets never leave in a comment: token-shaped strings are masked.
_scrub() {
  sed -E -e 's/(gh[pousr]_|github_pat_|glpat-|sk-|xox[abp]-|perm:|AKIA)[A-Za-z0-9_.=:-]+/\1***/g' \
         -e 's/[A-Za-z0-9_+\/=-]{40,}/***/g'
}

# A thread that closed, or stayed paused for threads.comment.quiet_minutes (default 120), gets a
# comment in its ticket with what happened since the last one; a paused thread with nothing new
# gets none, so a thread going back and forth does not post twice.
# threads.comment.commands (user config only: it runs code) is a list of
#   {"match": "<regex on the ticket key>", "project": "<regex on the project dir>", "command": "…"}
# (either regex may be left out); the first match runs, with the ticket key in HI_THREAD_TICKET,
# the project in HI_THREAD_PROJECT and the comment on stdin. The command decides whether the
# ticket is one to comment on (the person's own, say) and exits 0 either way; a non-zero exit is
# retried on the next job. threads.comment.lang: en (default) or ru.
_comments() { # <ids of the threads this apply closed>
  local cmds lang quiet ids id th key cmd text
  [ -z "${HI_THREADS_NO_COMMENT:-}" ] || return 0   # replay and backfill: history is not news
  cmds=$(bash "$HERE/config.sh" get --user .threads.comment.commands 2>/dev/null) || return 0
  lang=$(_cfg .threads.comment.lang); lang=${lang:-en}
  quiet=$(_cfg .threads.comment.quiet_minutes); quiet=${quiet:-120}
  _lock comments 50 || return 0
  ids=$( { for id in "$@"; do printf '%s\n' "$id"; done
           jq -r --argjson cut "$(( $(date +%s) - quiet * 60 ))" '.threads[]
             | select(.status == "paused" and .updated_epoch < $cut and (.ticket // "") != ""
                      and any(.history[]; (.sent // false) | not)) | .id' \
             "$TH_JOURNAL" 2>/dev/null; } | sort -u)
  for id in $ids; do
    th=$(jq -c --arg id "$id" '.threads[] | select(.id == $id)' "$TH_JOURNAL")
    key=$(printf '%s' "$th" | jq -r '.ticket // ""')
    [ -n "$key" ] || continue
    cmd=$(printf '%s' "$cmds" | jq -r --arg k "$key" --arg p "$(printf '%s' "$th" | jq -r .project)" \
          '[.[] | select((.match // "") as $m | $k | test($m))
                | select((.project // "") as $r | $p | test($r))][0].command // empty' 2>/dev/null)
    [ -n "$cmd" ] || continue
    if [ "$(printf '%s' "$th" | jq -r '[.history[] | select(((.sent // false) | not) and .note != "")] | length')" = 0 ]; then
      _mark_commented "$id"; continue
    fi
    text=$(printf '%s' "$th" | jq -r --arg lang "$lang" '
      (if $lang == "ru" then {paused: "на паузе", done: "сделано", dropped: "отказались",
                              did: "Что сделано", left: "Осталось", next: "Дальше",
                              head: "Журнал агента"}
       else {paused: "paused", done: "done", dropped: "dropped", did: "Done so far",
             left: "Left", next: "Next", head: "Agent journal"} end) as $w
      | "\($w.head): «\(.title)» — \($w[.status])."
        + ([.history[] | select((.sent // false) | not) | .note | select(. != "")] as $n
           | if ($n | length) > 0 then "\n\n\($w.did):\n" + ($n | map("- " + .) | join("\n")) else "" end)
        + (if (.open_items | length) > 0 and .status == "paused"
           then "\n\n\($w.left):\n" + (.open_items | map("- " + .) | join("\n")) else "" end)
        + (if (.next // "") != "" and .status == "paused" then "\n\n\($w.next): \(.next)" else "" end)' | _scrub)
    if printf '%s\n' "$text" | (cd "$TH_DIR" && HI_THREAD_TICKET=$key HI_THREAD_PROJECT=$(printf '%s' "$th" | jq -r .project) \
         sh -c "$cmd") >"$TH_DIR/comment.out" 2>&1; then _mark_commented "$id"
    else echo "comment: command failed for $key" >>"$TH_DIR/comment.out"; fi
    _log_in <"$TH_DIR/comment.out"; rm -f "$TH_DIR/comment.out"
  done
  _unlock comments
}

_mark_commented() { # <id>
  _lock journal || return 0
  jq --arg id "$1" --argjson now "$(date +%s)" \
    '.threads |= map(if .id == $id then .commented_epoch = $now | .history |= map(.sent = true) else . end)' "$TH_JOURNAL" >"$TH_JOURNAL.new" \
    && mv "$TH_JOURNAL.new" "$TH_JOURNAL"
  _unlock journal
}

# Give one digest to the model and apply its ops. Splits a digest larger than CHUNK_MAX.
_update() { # <digest-file> <session> <cwd> <project>
  local in parts p ops
  [ -s "$1" ] || return 0
  parts=$(mktemp -d)
  awk -v max="$CHUNK_MAX" -v dir="$parts" '
    { if (size > 0 && size + length($0) > max) { n++; size = 0 } ; f = sprintf("%s/%04d", dir, n);
      print > f; size += length($0) + 1 }' "$1"
  for p in "$parts"/*; do
    in=$(mktemp)
    { printf 'THREADS:\n%s\n\nSESSION: %s in %s\n\nACTIVITY:\n' "$(_context "$4" "$2")" "$2" "$3"; cat "$p"; } >"$in"
    if ops=$(_model "$in") && [ -n "$ops" ]; then _apply "$ops" "$2" "$3" "$4"
    else _log "model: no usable reply for $2"; rm -f "$in"; rm -rf "$parts"; return 1; fi
    rm -f "$in"
  done
  rm -rf "$parts"
}

th_process() { # <transcript> <session> <cwd>
  local tr=$1 sid=$2 cwd=$3 cur new chunk dig proj
  [ -f "$tr" ] || return 0
  mkdir -p "$TH_DIR/cursors"
  _lock "s-$sid" 1 || return 0   # a job for this session is running; it loops until the end
  proj=$(th_project "$cwd")
  if [ ! -f "$TH_DIR/cursors/$sid" ]; then
    # A session met for the first time (a resumed or forked one, or the plugin is new): read from
    # the turn that just ended; what came before is history, for backfill, which posts nothing.
    mkdir -p "$TH_DIR/origin"
    LC_ALL=C _turns "$tr" | tail -1 >"$TH_DIR/origin/$sid"
    cp "$TH_DIR/origin/$sid" "$TH_DIR/cursors/$sid"
  fi
  while :; do
    cur=$(cat "$TH_DIR/cursors/$sid" 2>/dev/null); cur=${cur:-0}
    chunk=$(mktemp); dig=$(mktemp)
    new=$(_chunk "$tr" "$cur" "$chunk")
    [ "$new" -gt "$cur" ] || { rm -f "$chunk" "$dig"; break; }
    jq -r -f "$HERE/digest.jq" "$chunk" >"$dig" 2>/dev/null
    if _update "$dig" "$sid" "$cwd" "$proj"; then echo "$new" >"$TH_DIR/cursors/$sid"
    else rm -f "$chunk" "$dig"; break; fi
    rm -f "$chunk" "$dig"
  done
  _unlock "s-$sid"
  # Close what landed elsewhere (a PR merged, a ticket closed), so the next session's list is true.
  th_check --project "$proj" --ttl "${HI_THREADS_CHECK_TTL:-600}" >/dev/null
  # Once in threads.sweep.hours (default 24; 0 turns it off), the whole journal.
  local hours; hours=$(_cfg_user .threads.sweep.hours); case "$hours" in ''|*[!0-9]*) hours=24 ;; esac
  if [ "$hours" -gt 0 ] && { [ ! -f "$TH_DIR/swept" ] ||
       [ -n "$(find "$TH_DIR/swept" -maxdepth 0 -mmin +$((hours * 60 - 1)) 2>/dev/null)" ]; }; then
    th_sweep >/dev/null
  fi
}

# th_sweep: the whole journal, every project, brought in line with what happened.
#   1. The live check over all of it (th_check --all): a thread whose PRs all merged or closed and
#      whose tickets are all resolved is closed. Only an answer the team's command gave counts: a
#      command that fails, is rate-limited, times out or prints no state leaves the link unknown,
#      and a thread with an unknown link stays open.
#   2. The age-out: a thread imported from an old session (backfill) that no live turn touched for
#      threads.sweep.imported_days days (default 14; 0 turns it off) is dropped, never deleted:
#      status dropped, aged_out the time, the reason in its history, an event from session
#      "sweep". It posts no ticket comment. A journal from before the `imported` field counts a
#      thread imported when none of its sessions was ever read live (no origin/<session>) and
#      each was replayed (backfilled/ or replayed/).
# One sweep at a time. Prints the ids it closed or dropped.
th_sweep() {
  local days now iso cut legacy ids
  [ -f "$TH_JOURNAL" ] || return 0
  _lock sweep 1 || return 0
  touch "$TH_DIR/swept"
  th_check --all --ttl "${HI_THREADS_CHECK_TTL:-600}" --wait
  days=$(_cfg_user .threads.sweep.imported_days); case "$days" in ''|*[!0-9]*) days=14 ;; esac
  if [ "$days" -gt 0 ] && _lock journal; then
    now=$(date +%s); iso=$(date -u '+%Y-%m-%dT%H:%M:%SZ'); cut=$((now - days * 86400))
    # sessions only ever replayed: replayed, and never met by the live hook
    legacy=$( { ls "$TH_DIR/backfilled" "$TH_DIR/replayed" 2>/dev/null | grep -v ':$' | sort -u
                ls "$TH_DIR/origin" 2>/dev/null | sed 's/^/-/'; } | jq -R -s -c '
              split("\n") | map(select(. != "")) as $l
              | ($l | map(select(startswith("-")) | .[1:])) as $live
              | [$l[] | select(startswith("-") | not) | select(IN($live[]) | not)]')
    jq --argjson cut "$cut" --argjson days "$days" --arg iso "$iso" --argjson replayed "$legacy" '
      def imported: if has("imported") then .imported == true
                    else (.sessions // []) as $s | ($s | length) > 0 and all($s[]; IN($replayed[])) end;
      .threads |= map(
        if (.status | IN("done", "dropped") | not) and imported and (.updated_epoch // 0) < $cut then
          .status = "dropped" | .waits_on = "none" | .next = "" | .open_items = [] | .aged_out = $iso
          | .history = ((.history // []) + [{at: $iso, session: "sweep", sent: true,
              note: "aged out: imported from an old session, untouched for \($days) days"}] | .[-20:])
        else . end)' "$TH_JOURNAL" >"$TH_JOURNAL.sweep" 2>/dev/null || rm -f "$TH_JOURNAL.sweep"
    if [ -s "$TH_JOURNAL.sweep" ]; then
      ids=$(jq -c -n --slurpfile a "$TH_JOURNAL" --slurpfile b "$TH_JOURNAL.sweep" --arg iso "$iso" '
        ($a[0].threads | map({key: .id, value: .status}) | from_entries) as $old
        | $b[0].threads[] | select(.status == "dropped" and ($old[.id] // "") != "dropped")
        | {at: $iso, id, from: ($old[.id] // "new"), to: "dropped", session: "sweep"}')
      [ -z "$ids" ] || printf '%s\n' "$ids" >>"$TH_DIR/events.jsonl"
      mv "$TH_JOURNAL.sweep" "$TH_JOURNAL"
      [ -z "$ids" ] || printf '%s\n' "$ids" | jq -r .id
    fi
    _unlock journal
  fi
  _unlock sweep
}

# Byte offsets where a person's prompt starts: the turn boundaries.
_turns() { # <transcript>
  awk '{ if ($0 ~ /^\{"type":"user"/ || $0 ~ /"type":"user"/) {
           if ($0 ~ /"isMeta":true/ || $0 ~ /"tool_result"/ || $0 ~ /"isSidechain":true/) {} else print off + 0 }
         off += length($0) + 1 }' "$1"
}

# One turn at a time, from where an earlier replay of the session stopped (replayed/<session>).
# The first turn the model fails on (a usage limit, an outage) stops it there, so a run of
# failures does not mark a session done or burn through the rest; run it again later.
th_replay() { # <transcript> <session> <cwd> [<end byte>]
  local tr=$1 sid=$2 cwd=$3 end=${4:-} proj b prev chunk dig t rc=0
  proj=$(th_project "$cwd"); mkdir -p "$TH_DIR/replayed"
  export HI_THREADS_NO_COMMENT=1 HI_THREADS_REPLAY=1
  _lock "s-$sid" 600 || { _log "replay: $sid is locked by a live job"; return 1; }
  prev=$(cat "$TH_DIR/replayed/$sid" 2>/dev/null); prev=${prev:-0}
  [ -n "$end" ] || end=$(wc -c <"$tr" | tr -d ' ')
  t=$(mktemp); LC_ALL=C _turns "$tr" | awk -v e="$end" '$1 < e' >"$t"; echo "$end" >>"$t"
  while IFS= read -r b; do
    [ "$b" -gt "$prev" ] || continue
    chunk=$(mktemp); dig=$(mktemp)
    head -c "$b" "$tr" | tail -c +"$((prev + 1))" >"$chunk"
    jq -r -f "$HERE/digest.jq" "$chunk" >"$dig" 2>/dev/null
    if ! _update "$dig" "$sid" "$cwd" "$proj"; then
      _log "replay: $sid stopped at byte $prev, the model failed"; rc=1
      rm -f "$chunk" "$dig"; break
    fi
    rm -f "$chunk" "$dig"; prev=$b
  done <"$t"
  rm -f "$t"
  if [ "$rc" = 0 ]; then
    mkdir -p "$TH_DIR/cursors" "$TH_DIR/backfilled"
    [ -f "$TH_DIR/cursors/$sid" ] || echo "$prev" >"$TH_DIR/cursors/$sid"
    touch "$TH_DIR/backfilled/$sid"; rm -f "$TH_DIR/replayed/$sid"
  else
    echo "$prev" >"$TH_DIR/replayed/$sid"
  fi
  _unlock "s-$sid"
  return $rc
}

# This project's sessions on the machine, oldest first: <transcript><TAB><session><TAB><cwd>.
th_sessions() { # [--days N]
  local days=14 proj f cwd
  [ "${1:-}" = --days ] && days=$2
  proj=$(th_project "$PWD")
  find "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/" -mindepth 2 -maxdepth 2 -name '*.jsonl' \
       -mtime -"$days" 2>/dev/null |
  while IFS= read -r f; do
    grep -m1 -q '"entrypoint":"sdk-cli"' "$f" 2>/dev/null && continue
    cwd=$(grep -m1 -o '"cwd":"[^"]*"' "$f" 2>/dev/null | sed 's/^"cwd":"//; s/"$//')
    [ -n "$cwd" ] && [ -d "$cwd" ] || continue
    [ "$(th_project "$cwd")" = "$proj" ] || continue
    printf '%s\t%s\t%s\t%s\n' "$(stat -f %m "$f" 2>/dev/null || stat -c %Y "$f")" "$f" "$(basename "$f" .jsonl)" "$cwd"
  done | sort -n | cut -f2-
}

# Replay the history of every session of this project not backfilled yet: up to where the live
# hook started reading it, or the whole transcript when the hook never ran there.
th_backfill() { # [--days N]
  local f sid cwd
  th_sessions "$@" | while IFS="$(printf '\t')" read -r f sid cwd; do
    [ -f "$TH_DIR/backfilled/$sid" ] && continue
    _log "backfill: $sid"
    th_replay "$f" "$sid" "$cwd" "$(cat "$TH_DIR/origin/$sid" 2>/dev/null)" ||
      { _log "backfill: stopped at $sid; run it again later, it goes on from there"; return 1; }
  done
}

# th_fork <topic>: split a side topic off the conversation into a session of its own. Claude
# Code's `--resume <this session> --fork-session --session-id <new>` copies the whole
# conversation into a new session and leaves this one as it is; it opens in a new Orca terminal of
# the same directory, with an opening that names the topic. Before it opens, the fork is a thread
# of its own in the journal under the new session id, with `parent` the thread this session was
# on, so the Stop hook updates that thread instead of making a second one; a session met for the
# first time is read from its last turn (th_process), so the copied history is not journaled
# again. Nothing goes back into this session: where and the pulse show how the fork ended.
# This session: HI_THREADS_SESSION, else CLAUDE_CODE_SESSION_ID. Its permission mode, model and
# effort go to the fork: from HI_THREADS_ARGV (one argument per line), else the argv of
# CLAUDE_PID. HI_ORCA: the orca binary (default: orca on PATH). One line on stdout:
#   opened <terminal> <session>   a new Orca terminal runs the fork          exit 0
#   manual <line>                 no Orca: the line to run in a terminal     exit 1
th_fork() {
  local topic="${1:-}" sid=${HI_THREADS_SESSION:-${CLAUDE_CODE_SESSION_ID:-}} cwd=$PWD new proj parent op
  local argv flags opening line orca js handle root
  [ -n "$topic" ] || { echo 'fork: <topic>' >&2; return 2; }
  case "$sid" in ''|*[!A-Za-z0-9_-]*) echo 'fork: no session id to fork (run it from a Claude Code session)' >&2; return 2 ;; esac
  new=${HI_UUID:-$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid 2>/dev/null)}
  new=$(printf '%s' "$new" | LC_ALL=C tr '[:upper:]' '[:lower:]')
  [ -n "$new" ] || { echo 'fork: cannot make a session id (no HI_UUID, uuidgen or /proc uuid)' >&2; return 1; }
  proj=$(th_project "$cwd"); mkdir -p "$TH_DIR"
  parent=$(jq -r --arg s "$sid" --arg p "$proj" '[.threads[] | select(.project == $p)
            | select((.sessions // []) | index($s)) | select(.status | IN("done", "dropped") | not)]
            | max_by(.updated_epoch) | .id // empty' "$TH_JOURNAL" 2>/dev/null)
  op=$(jq -n -c --arg t "$topic" --arg p "$parent" --arg s "$sid" \
       '{ops: [{op: "create", title: $t, status: "active", waits_on: "person", parent: $p,
                note: ("split off session " + $s + " as a side topic")}]}')
  _apply "$op" "$new" "$cwd" "$proj" || { echo 'fork: could not write the journal' >&2; return 1; }
  # Only flags that keep the fork working the same way; never the parent's prompt, name or ids.
  if [ -n "${HI_THREADS_ARGV+x}" ]; then argv=$HI_THREADS_ARGV
  elif [ -n "${CLAUDE_PID:-}" ] && [ -r "/proc/$CLAUDE_PID/cmdline" ]; then argv=$(tr '\0' '\n' <"/proc/$CLAUDE_PID/cmdline")
  elif [ -n "${CLAUDE_PID:-}" ]; then argv=$(ps -o args= -p "$CLAUDE_PID" 2>/dev/null | tr ' ' '\n')
  else argv=''; fi
  flags=$(printf '%s\n' "$argv" | awk '
    take { printf " %s", $0; take = 0; next }
    $0 == "--dangerously-skip-permissions" || $0 == "--allow-dangerously-skip-permissions" { printf " %s", $0; next }
    $0 == "--permission-mode" || $0 == "--model" || $0 == "--effort" { printf " %s", $0; take = 1; next }
    $0 ~ /^--(permission-mode|model|effort)=[A-Za-z0-9._:-]+$/ { printf " %s", $0 }')
  opening="This session is a fork of the conversation above, opened in its own tab for one side topic: $topic. The main conversation goes on in the other tab: stay on this topic here, and do not act on the main topic's open decisions or files. Start by saying in two or three lines, in the language of the conversation, what you take the side topic to be and where you would begin."
  line="claude$flags --resume $sid --fork-session --session-id $new --name $(jq -rn --arg t "$topic" '$t | @sh') $(jq -rn --arg o "$opening" '$o | @sh')"
  [ -z "${CLAUDE_CONFIG_DIR:-}" ] || line="env CLAUDE_CONFIG_DIR=$(jq -rn --arg c "$CLAUDE_CONFIG_DIR" '$c | @sh') $line"
  line="cd $(jq -rn --arg c "$cwd" '$c | @sh') && $line"
  bash "$HERE/tab-title.sh" given "$new" "$topic" || :
  orca=${HI_ORCA:-orca}
  root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || root=$cwd
  if command -v "$orca" >/dev/null 2>&1 &&
     js=$("$orca" terminal create --worktree "path:$root" --command "$line" --json 2>/dev/null) &&
     [ "$(printf '%s' "$js" | jq -r '.ok // false' 2>/dev/null)" = true ]; then
    handle=$(printf '%s' "$js" | jq -r '.result.terminal.handle // .result.handle // ""' 2>/dev/null)
    printf 'opened\t%s\t%s\n' "$handle" "$new"; return 0
  fi
  printf 'manual\t%s\n' "$line"; return 1
}

th_hook_stop() {
  local in tr sid cwd
  [ -z "${HI_THREADS_INNER:-}" ] || { cat >/dev/null; return 0; }
  in=$(cat)
  [ "$(_cfg .threads.enabled)" = false ] && return 0
  tr=$(printf '%s' "$in" | jq -r '.transcript_path // empty' 2>/dev/null)
  sid=$(printf '%s' "$in" | jq -r '.session_id // empty' 2>/dev/null)
  cwd=$(printf '%s' "$in" | jq -r '.cwd // empty' 2>/dev/null)
  case "$sid" in ''|*[!A-Za-z0-9_-]*) return 0 ;; esac
  [ -f "$tr" ] && [ -d "$cwd" ] || return 0
  # headless runs (claude -p: reviewers, judges, nightly jobs) are not the person's work
  case "${CLAUDE_CODE_ENTRYPOINT:-$(grep -m1 -o '"entrypoint":"[^"]*"' "$tr" 2>/dev/null)}" in
    *sdk-cli*) return 0 ;;
  esac
  mkdir -p "$TH_DIR"
  (cd "$cwd" && { nohup bash "$HERE/threads.sh" process "$tr" "$sid" "$cwd" </dev/null 2>&1 |
                  nohup bash "$HERE/threads.sh" log-in; } >/dev/null 2>&1 &)
  return 0
}

th_hook_start() {
  local top n
  cat >/dev/null 2>&1
  [ -z "${HI_THREADS_INNER:-}" ] || return 0
  [ "$(_cfg .threads.enabled)" = false ] && return 0
  top=$(th_list --json 2>/dev/null | sed -n 1,5p | jq -r '
    "- [\(.status)\(if .waits_on == "person" then ", waits on you" else "" end)] \(.title)"
    + (if (.ticket // "") != "" then " (\(.ticket))" else "" end)
    + (if (.next // "") != "" then " — next: \(.next)" else "" end)' | cut -c1-300)
  [ -n "$top" ] || return 0
  n=$(th_list --json 2>/dev/null | wc -l | tr -d ' ')
  jq -n -c --arg m "Open work threads in this project, from all sessions on this machine (top 5 of $n, most urgent first; /hi-crew:pulse shows them with tickets and PRs, /hi-threads:where only the threads):
$top" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $m}}'
}

cmd=${1:-}; [ $# -gt 0 ] && shift
# A state written by a newer highness: refused, never misread; a hook does nothing and lets the
# session go on.
. "$HERE/hi-lib.sh"
if ! hi_state_format 2>/dev/null; then
  case "$cmd" in hook-*) exit 0 ;; *) hi_state_format; exit 2 ;; esac
fi
case "$cmd" in
  hook-stop) th_hook_stop ;;
  hook-start) th_hook_start ;;
  process) th_process "$@" ;;
  replay) th_replay "$@" ;;
  sessions) th_sessions "$@" ;;
  backfill) th_backfill "$@" ;;
  digest) th_digest "$@" ;;
  list) th_list "$@" ;;
  pulse) th_pulse ;;
  check) th_check "$@" ;;
  sweep) th_sweep ;;
  log-in) _log_in ;;
  project) th_project "${1:-$PWD}" ;;
  relay) th_relay "$@" ;;
  fork) th_fork "$@" ;;
  *) sed -n '2,48p' "$0" >&2; exit 2 ;;
esac
