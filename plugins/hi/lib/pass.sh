# pass.sh — sourced by crew.sh: work goes on with every chat closed (highness#660, step 4 of #581). Off unless
# `crew.unattended` and `crew.inbox` are both true in the person's own file: a repo's file never turns it on,
# and without it nothing here opens, takes or writes anything.
#
# Orca starts a worker only for a live terminal that holds the worker's Run. So the watch keeps one of its
# own for each place of work: a pane with nothing in it (pane.sh), to which it binds the place's Run from
# outside. Who holds the Run is asked of Orca at each look, never remembered:
#
#   the pane        fine. Everything that speaks "from the Run's coordinator" (handles/<run>) speaks from it
#   a live chat     left alone, whatever gave it the Run (`run --take`, or crew.autostart.run's own tab); news
#                   goes there too. The pane that lost the Run is closed
#   nobody          the pane held it last: a new pane takes it now. A chat did: after HI_PASS_SETTLE seconds
#                   (default 600) with nobody, since a restarted chat takes a while to come back
#   not known       left alone
#
# The Run is the one crew.autostart.run names, in autostart's place of work, else one made here. While a chat
# still holds the named one, it is that chat's, and starts go as they did before.
#
#   $DIR/pass/<place>.json   {root, run, handle: its pane, mine: the pane held it at the last look, none: [first,
#                            last look that saw nobody], take: who had held the Run last when a tab was
#                            opened for it and is not bound yet ("-": nobody known), was: Runs Orca has no
#                            more, at: the workspace
#                            its pane is in, when that is not the place itself}
#   $DIR/pass/<place>.fails  one line a look that could not hold it, since the last that did
#
# What happens in such a Run is sent to no chat (highness#677), but to one that took that Run itself; one word a
# person asked for comes by promise.sh. It goes (pass_told, from ev_try) to the log, $DIR/watch/events, and, unless
# its caller marked it as plain news (EV_CAUSE=news), becomes an item of the inbox, kind `stand`: what stands,
# since when, where to look. EV_CAUSE is what it rests on, "<word> <which>":
# one item for each, and pass_gone says when it no longer holds. With none it waits until the person has seen
# it, or its ticket closes.
#
#   crew.sh stand <KEY> <what>   the same, for a script beside crew.sh. Exit 1: its Run is not the watch's

PASS_TITLE='highness: holds a Run, safe to close'

PASS_ON=''
pass_on() {
  [ -n "$PASS_ON" ] || { PASS_ON=no; [ "$(bash "$CONFIG" get --user '.crew.unattended' 2>/dev/null)" != true ] || ! inbox_on || PASS_ON=yes; }
  [ "$PASS_ON" = yes ]
}

pass_file() { printf '%s/pass/%s.json\n' "$DIR" "$(event_id "$1")"; }
# pass_all: every place's record, one a line; nothing when there is none.
pass_all() {
  local f
  for f in "$DIR"/pass/*.json; do [ ! -f "$f" ] || jq -c . "$f" 2>/dev/null; done
}
# pass_is <run>: the Run is the watch's own, with the setting on.
pass_is() {
  [ -n "$1" ] && [ -d "$DIR/pass" ] && pass_on || return 1
  pass_all | jq -r '.run // empty, (.was // [])[]' | grep -xF -- "$1" >/dev/null
}
# pass_pane <handle>: that terminal is a pane of the watch's, so nobody reads what is sent to it.
pass_pane() {
  [ -n "$1" ] && [ -d "$DIR/pass" ] || return 1
  pass_all | jq -r '.handle // empty' | grep -xF -- "$1" >/dev/null
}
# chat_runs: the Runs whose kept terminal may be a session's, the one used last first.
chat_runs() {
  local r
  if [ ! -d "$DIR/pass" ]; then ls -t "$DIR/handles" 2>/dev/null; return 0; fi
  for r in $(ls -t "$DIR/handles" 2>/dev/null); do pass_pane "$(cat "$DIR/handles/$r" 2>/dev/null)" || printf '%s\n' "$r"; done
}

# pass_root: autostart's root as a directory; exit 1 when it names none.
pass_root() {
  local r; r=$(as_get root 2>/dev/null) || return 1
  case "$r" in "~"|"~/"*) r="$HOME${r#\~}" ;; esac
  [ -d "$r" ] && printf '%s\n' "$r"
}
# pass_pool <place>: the Run crew.autostart.run names, when that is autostart's place.
pass_pool() {
  local r run; run=$(as_pool); [ -n "$run" ] && r=$(pass_root) || return 0
  [ "$(inbox_place "$r")" != "$1" ] || printf '%s\n' "$run"
}

# pass_token <record>: what the pane of that record is started with, so that its process is told by it.
pass_token() { printf 'hi-pass-%s\n' "$(event_id "$1")"; }
# pass_runs <record>: its pane.sh runs. A tab alone proves nothing: one Orca brought back after a restart may keep its
# handle, its title and the Run with a bare shell in it, where what is typed is run.
pass_runs() {
  ps -A -ww -o args= 2>/dev/null | awk -v t="$(pass_token "$1")" '$NF == t && index($0, "/pane.sh ") { f = 1 } END { exit !f }'
}

# pass_sweep_panes <place> <handle to keep>: a pane of ours that holds nothing: left by a look cut off before it
# wrote the handle down, or a tab Orca brought back after a restart. Told by its whole title, in that place; the
# tab of another place, which may stand in the same clone, is in that place's record.
pass_sweep_panes() {
  local h
  for h in $(orca_terminal "$(orca_cmd)" list --worktree "path:$1" | jq -r --arg t "$PASS_TITLE" --arg k "$2" \
      '.result.terminals[]? | select(.title == $t and .handle != $k) | .handle' 2>/dev/null); do pass_pane "$h" || pass_close "$h"; done
}
pass_close() { [ -z "$1" ] || "$(orca_cmd)" terminal close --terminal "$1" --json >/dev/null 2>&1 </dev/null || :; }

# pass_open <place> <token>: a new pane, its handle in PANE, its workspace in AT. Exit 1 with WHY. A place Orca has no workspace for (an
# umbrella above its clones) gets the pane in its first clone that Orca knows.
pass_open() {
  local at=$1 cmd
  PANE='' AT=$1; cmd="exec bash $(q "$HERE/pane.sh") $2"
  orca_call terminal create --worktree "path:$at" --title "$PASS_TITLE" --command "$cmd" </dev/null
  if ! oc_ok; then
    WHY=$(oc_why)
    at=$("$(orca_cmd)" repo list --json 2>/dev/null </dev/null | jq -r --arg p "$1/" '[.result.repos[]?.path // empty | select(startswith($p))] | sort | .[0] // empty' 2>/dev/null)
    [ -n "$at" ] || return 1
    AT=$at
    orca_call terminal create --worktree "path:$at" --title "$PASS_TITLE" --command "$cmd" </dev/null
  fi
  PANE=$(printf '%s' "$OC_OUT" | jq -r '.result.terminal.handle // empty' 2>/dev/null)
  [ -n "$PANE" ] || { WHY=$(oc_why); return 1; }
}

# pass_hold <place>: its Run held by a live terminal, "<run><TAB><handle>". Exit 1 it could not be, 2 Orca does not
# say who holds it, 3 the Run is still a chat's own (crew.autostart.run), 4 it waits for a chat that may come
# back; the reason on stdout.
pass_hold() (
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  HI_NO_BIND=1; export HI_NO_BIND
  f=$(pass_file "$1") n=0 pool='' PANE='' AT='' WHY=''
  mkdir -p "$DIR/pass" "$DIR/handles" "$DIR/roots" || { echo "$DIR/pass cannot be written"; exit 1; }
  until watch_lock "$f.lock"; do
    n=$((n + 1)); [ "$n" -le "${HI_PASS_WAIT:-30}" ] || { echo 'another process is taking it right now'; exit 2; }
    sleep 1
  done
  trap 'rm -rf "$f.lock"' EXIT
  st=$(jq -c 'objects' "$f" 2>/dev/null) || st=''
  [ -n "$st" ] || st=$(jq -nc --arg r "$1" '{root: $r}')
  put() { st=$(printf '%s' "$st" | jq -c "$@") && printf '%s\n' "$st" | inbox_write "$f"; }
  run=$(fact "$st" run) h=$(fact "$st" handle) now=${HI_NOW:-$(date +%s)}
  # A place keeps the Run it has: one named in crew.autostart.run later is not switched to.
  [ -n "$run" ] || { pool=$(pass_pool "$1"); run=$pool; }
  if [ -n "$run" ]; then
    who=$(run_holder "$run" </dev/null)
    case "${who%%"$TAB"*}" in
      pass) h=$(printf '%s' "$who" | cut -f2)
        # With nothing of ours running in it, it is closed below and another takes the Run.
        if pass_runs "$f"; then
          printf '%s\n' "$h" >"$DIR/handles/$run"
          put --arg r "$run" --arg h "$h" '.run = $r | .handle = $h | .mine = true | del(.none, .take)'; printf '%s\t%s\n' "$run" "$h"; exit 0
        fi ;;
      terminal)
        pass_close "$h"
        put '.mine = false | del(.none, .handle, .take)'
        [ -z "$pool" ] || { echo "$run is held by a chat"; exit 3; }
        printf '%s\t%s\n' "$run" "$(printf '%s' "$who" | cut -f2)"; exit 0 ;;
      gone) put --arg r "$run" '.was = ((.was // []) + [$r] | unique) | del(.run, .none)' || exit 1; run='' ;;
      none)
        # A session that took it since the last look is the last holder, though no look saw it.
        # One this look was already taking when it failed or was cut off is not waited for a second time.
        last=$(cat "$DIR/handles/$run" 2>/dev/null) || last=''
        if { [ "$(fact "$st" mine)" != true ] || [ "$last" != "$h" ]; } && [ "$(fact "$st" take)" != "${last:--}" ]; then
          # Time with no look (the computer was off) does not count, as in runs_unheld.
          put --argjson n "$now" '.mine = false | .none = (if .none and $n - .none[1] <= 1500 then [.none[0], $n] else [$n, $n] end)'
          [ $((now - $(printf '%s' "$st" | jq -r '.none[0]'))) -ge "${HI_PASS_SETTLE:-600}" ] || { echo "$run has no session now, and the one it had may be coming back"; exit 4; }
        fi ;;
      *) echo "Orca did not say who holds $run"; exit 2 ;;
    esac
  fi
  pass_close "$h"
  pass_sweep_panes "$1" ''
  at=$(fact "$st" at); [ -z "$at" ] || [ "$at" = "$1" ] || pass_sweep_panes "$at" ''
  pass_open "$1" "$(pass_token "$f")" || { echo "Orca opened no tab for it: ${WHY:-no answer}"; exit 1; }
  # Before it is bound: a look cut off here leaves a pane the next one knows.
  last=$(cat "$DIR/handles/$run" 2>/dev/null) || last=''
  put --arg h "$PANE" --arg at "$AT" --arg l "${last:--}" '.handle = $h | .at = $at | .mine = false | .take = $l' || { pass_close "$PANE"; echo "$f cannot be written"; exit 1; }
  n=0
  until pass_runs "$f"; do
    n=$((n + 1)); [ "$n" -le "${HI_PASS_START:-20}" ] || { pass_close "$PANE"; put 'del(.handle)'; echo 'the tab opened, and what holds the Run did not start in it'; exit 1; }
    sleep 1
  done
  if [ -n "$run" ]; then orca_call orchestration run-use --id "$run" --from "$PANE" </dev/null
  else
    orca_call orchestration run-create --objective "hi-crew's watch: the work in ${1##*/}" --from "$PANE" </dev/null
    run=$(printf '%s' "$OC_OUT" | jq -r '.result | .runId // .run.id // empty' 2>/dev/null)
  fi
  if ! oc_ok || [ -z "$run" ]; then
    WHY=$(oc_why); pass_close "$PANE"; put 'del(.handle)'
    echo "Orca did not give the Run to the watch's tab: ${WHY:-no answer}"; exit 1
  fi
  grep -xF -- "$run" "$DIR/run" >/dev/null 2>&1 || printf '%s\n' "$run" >>"$DIR/run"
  printf '%s\n' "$PANE" >"$DIR/handles/$run"
  [ -s "$DIR/roots/$run" ] || printf '%s\n' "$1" >"$DIR/roots/$run"
  put --arg r "$run" '.run = $r | .mine = true | del(.none, .take)' || { echo "$f cannot be written"; exit 1; }
  # The tickets of a Run Orca has no more go on under this one, whichever look saw it gone: a lost worker is resumed in it.
  was=$(printf '%s' "$st" | jq -c '.was // []')
  [ "$was" = '[]' ] || cmd_list --last | jq -r --argjson w "$was" 'select(.run as $r | $w | index($r)) | .key' | while IFS= read -r k; do
    (cmd_record "$k" "$(jq -cn --arg r "$run" '{run: $r}')") >/dev/null </dev/null
  done
  printf '%s\t%s\n' "$run" "$PANE"
)

# pass_tick: the watch's part, before anything that starts, resumes or tells: each place's Run is held. From the
# third look in a row that could not, it is an item. With the setting off the panes are closed, so the Runs
# read as having no session and are taken as any other is.
pass_tick() {
  local p out rc f n
  if ! pass_on; then
    [ -d "$DIR/pass" ] || return 0
    for f in "$DIR"/pass/*.json; do
      [ -f "$f" ] && p=$(jq -r '.handle // empty' "$f") && [ -n "$p" ] || continue
      pass_close "$p"
      out=$(jq -c '.mine = false | del(.handle, .none)' "$f") && printf '%s\n' "$out" | inbox_write "$f"
    done
    return 0
  fi
  while IFS= read -r p; do
    [ -n "$p" ] && [ -d "$p" ] || continue
    out=$(pass_hold "$p" </dev/null); rc=$?
    f=$(pass_file "$p"); f="${f%.json}.fails"
    case $rc in
      0|3) rm -f "$f"; continue ;;
      4) continue ;;
    esac
    printf '%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$out" >>"$f"
    n=$(wc -l <"$f" | tr -d ' ')
    [ "$n" -lt 3 ] || pass_stand _watch "hold $(event_id "$p") $(sed -n 1p "$f" | cut -f1)" "$p" \
      "the watch cannot hold its Run in ${p##*/}, so nothing starts or resumes there" "$p" "Since $(sed -n 1p "$f" | cut -f1), $n looks in a row. The last said: $out" || :
  done <<EOT
$({ pass_all | jq -r '.root // empty'; [ "$(as_get enabled)" != true ] || ! p=$(pass_root) || inbox_place "$p"; } | sort -u)
EOT
}

# as_under <root> <dry>: the Run a pass of autostart starts workers in and its terminal, as as_coordinator has it.
as_under() {
  local out rc
  pass_on || { as_coordinator; return; }
  if [ -n "$2" ]; then
    out=$(jq -r '.run // empty' "$(pass_file "$(inbox_place "$1")")" 2>/dev/null) || out=''
    as_coordinator "$out"; return
  fi
  out=$(pass_hold "$(inbox_place "$1")"); rc=$?
  case $rc in
    0) printf '%s\n' "$out" ;;
    3) as_coordinator ;;
    *) echo "the watch does not hold its Run: $out"; return 2 ;;
  esac
}

# pass_under <verb> <root>: this start goes under the watch's Run, for the caller's `run` and `handle`, and from
# here on this process speaks as the watch does. Exit 1: it does not, and goes as it did before.
pass_under() {
  local out rc
  pass_on || return 1
  out=$(pass_hold "$(inbox_place "$2")"); rc=$?
  case $rc in
    0) run=${out%%"$TAB"*} handle=${out#*"$TAB"}
      unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
      HI_NO_BIND=1; export HI_NO_BIND ;;
    3) return 1 ;;
    *) warn "$1: the watch does not hold its Run ($out): this ticket goes under this session's own, and needs it open"; return 1 ;;
  esac
}

# --- what happens in a Run of the watch's

# pass_told <id> <event json>: that due event, in a Run of the watch's. Exit 1: not now, it stays due.
pass_told() {
  local key run what pr cause who=log
  key=$(printf '%s' "$2" | jq -r '.lines[0].key'); run=$(printf '%s' "$2" | jq -r '.lines[0].run')
  what=$(printf '%s' "$2" | jq -r '.lines[0].what'); pr=$(printf '%s' "$2" | jq -r '.lines[0].pr')
  cause=$(fact "$2" cause)
  if [ "$(fact "$2" round)" = true ]; then
    # Its worker's own, and there is none to take it now: a lost one is resumed within a few looks.
    if ! start_raw "$key" >/dev/null 2>&1; then cause=news
    elif [ $(($(date +%s) - $(printf '%s' "$2" | jq -r '.at | fromdateiso8601? // 0'))) -lt "${HI_PASS_ROUND:-3600}" ]; then
      ev_line "$1" ''; ev_out "$1" refused; return 1
    fi
  fi
  if [ "$cause" != news ]; then
    who=inbox
    pass_stand "$key" "$cause" "$(pass_place "$run")" "$key: $what" "$pr" "$(printf '%s' "$2" | jq -r .body)" "$1" || return 1
  fi
  ev_line "$1" "$who" && ev_done "$1" || return 1
  pass_copy "$1" "$2" "$run"
  return 0
}
# pass_unrun <id> <event json>: a due event of no ticket (a mention in a channel), with the setting on and no chat open:
# an item, in the first place the watch holds a Run for.
pass_unrun() {
  local p
  pass_on && p=$(pass_all | jq -r '.root // empty' | sed -n 1p) && [ -n "$p" ] || return 1
  pass_stand _watch '' "$p" "$(printf '%s' "$2" | jq -r .subject)" "$(printf '%s' "$2" | jq -r '.lines[0].pr // ""')" \
    "$(printf '%s' "$2" | jq -r .body)" "$1" && ev_line "$1" inbox && ev_done "$1"
}
pass_place() { pass_all | jq -r --arg r "$1" 'select(.run == $r or ((.was // []) | index($r)) != null) | .root' | sed -n 1p; }

# pass_copy <id> <event json> <run>: a copy for a chat that took that Run itself (`run --take`): it coordinates it,
# as any chat with a Run does. No other chat is sent anything. Nothing waits for it.
pass_copy() {
  local who
  who=$(run_holder "$3" </dev/null)
  [ "${who%%"$TAB"*}" = terminal ] || return 0
  ev_send "$1" "run:$3" "$(printf '%s' "$who" | cut -f2)" "$(printf '%s' "$2" | jq -r .subject)" \
    "$(printf '%s' "$2" | jq -r .body) (For your information: the watch has it in hand, or in the inbox.)" </dev/null
  return 0
}

# pass_stand <KEY> <cause> <place> <title> <where> <what is known> [<event id>]: the item. The same cause again
# while it is open: its words are the newest, its time the first. Exit 1: it could not be kept.
pass_stand() {
  local id f at
  # A worker that failed and then reported well is one item: `unclosed` takes the place of its `failed`, and the other way round.
  case "$2" in 'unclosed '*) id="failed ${2#* }" ;; *) id=${2:-${7:-}} ;; esac
  id="s-$(event_id "$1$NL$id")"; f="$DIR/inbox/$1/$id.json"
  at=$(jq -r 'select(.closed == null) | .at' "$f" 2>/dev/null); [ -n "$at" ] || at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  jq -nc --arg id "$id" --arg k "$1" --arg c "$2" --arg r "$3" --arg t "$4" --arg w "$5" --arg b "$6" --arg at "$at" \
    --argjson about "$(about=$(inbox_about "$(cmd_get --any --last "$1" 2>/dev/null </dev/null)"); [ "$about" != '{}' ] || about=$(inbox_about "$(jq -nc --arg t "${EV_ABOUT:-}" '{title: $t}')"); printf '%s' "$about")" '$about +
    {id: $id, kind: "stand", from: {role: "watch"}, for: {role: "person"}, ticket: $k, root: $r, at: $at, folder: "stand", cause: $c, where: $w, depends_on: [],
     title: ($t | gsub("[[:cntrl:]]+"; " ") | .[:300]), text: $b}' | inbox_write "$f"
}

# stand <KEY> <what>: hold.sh's, which sends its own mail.
cmd_stand() {
  local t
  [ $# -eq 2 ] || die 'usage: stand <KEY> <what>'
  t=$(cmd_get --last "$1" 2>/dev/null) && pass_is "$(fact "$t" run)" || return 1
  event "$1" "$(fact "$t" run)" "$(printf '%s' "$t" | jq -r ".pr // ($WS_PATH)")" "$2"
}

# pass_change <what changed on a pull request> <its url> <its head>: the cause of that event (changes(), crew.sh).
# Each kind has its own, so that none takes the place of people's words.
pass_change() {
  local b
  case "$1" in
    'PR merged') echo news ;;
    'PR closed') echo "closed $2" ;;
    'approved by '*) echo "approval $2" ;;
    'CI failed'*) echo "ci $2" ;;
    *' from review bots') echo "bots $3" ;;
    'review re-requested'*) echo "review $2" ;;
    'approval by '*) b=${1#approval by }; echo "unapproved ${b% no longer counts}" ;;
    *) echo "people $2" ;;
  esac
}

MAIL_AT='(tostring | sub(" "; "T") | sub("[.][0-9]+"; "") | sub("Z?$"; "Z") | fromdateiso8601?)'   # a message's created_at, epoch
# pass_mail <facts json> <messages>: what a worker sent its coordinator and only a coordinator would read: its
# report, and its own word that it is stuck. $DIR/watch/<KEY>.mail has the ids of those told. A question is an item already.
pass_mail() {
  local m id note key pr left=''
  # With no pull request, only the close-out goes on from a report: where it will not, that is an item.
  [ -n "$(fact "$1" pr)" ] || { [ "$(fact "$1" unattended)" = true ] && closeout_on; } || left=1
  # One it opened and did not record: this same look finds it, after this. One found closed is no news to anyone later.
  [ -z "$left" ] || ! printf '%s' "$2" | jq -e --arg d "$(fact "$1" dispatch)" 'any(.[]; .type == "worker_done" and .dispatch == $d)' >/dev/null 2>&1 \
    || ! pr=$(find_pr "$1") || ! pr_state "$(printf '%s' "$1" | jq -c --arg p "$pr" '.pr = $p')" 2>/dev/null </dev/null | jq -e '.state | IN("open", "merged")' >/dev/null 2>&1 \
    || left=''
  key=$(fact "$1" key); note="$DIR/watch/$key.mail"
  pr=$(printf '%s' "$1" | jq -r ".pr // ($WS_PATH)")
  printf '%s' "$2" | jq -c --arg d "$(fact "$1" dispatch)" --arg left "$left" 'sort_by(.created_at // "") | .[] | select($d != "" and .dispatch == $d and (.id // "") != "") | (.payload // "{}" | fromjson? // {}) as $p
      | "\(.subject // ""). \(.body // "")" as $all
      | if .type == "worker_done" and $p.outcome == "failed" then {id, cause: "failed \($d)", what: "its worker reported a failure: \($all)"}
        elif .type == "worker_done" and $left != "" then {id, cause: "unclosed \($d)", what: "its worker reported with no pull request, and nothing closes the ticket out by itself: \($all)"}
        elif .type == "worker_done" then {id, cause: "news", what: "its worker reported: \(.subject // "")"}
        elif .type == "escalation" and ($p.stopReason // "") == "" then {id, cause: "help \($d) \(.created_at | '"$MAIL_AT"' // now | floor)", what: "its worker needs someone: \($all)"}
        else empty end' 2>/dev/null \
    | while IFS= read -r m; do
      id=$(fact "$m" id)
      ! grep -xF -- "$id" "$note" >/dev/null 2>&1 || continue
      EV_CAUSE=$(fact "$m" cause) event "$key" "$(fact "$1" run)" "$pr" "$(fact "$m" what)" '' "mail $id" </dev/null \
        && printf '%s\n' "$id" >>"$note"
    done
}

# pass_idle <facts json> <messages>: a worker whose turn ended with nothing that would start the next one: no
# report, no open question, no pull request it waits on or that people look at; a merged one still wants its report. Told once HI_IDLE_STUCK minutes
# (default 60) have gone by: until then it may wait for a job of its own.
pass_idle() {
  local t=$1 key d hs at ws real
  key=$(fact "$t" key); d=$(fact "$t" dispatch)
  hs=$(hook_state "$t") && [ "$(printf '%s' "$hs" | cut -f1)" = idle ] || return 0
  at=$(printf '%s' "$hs" | cut -f2)
  case "$at" in ''|*[!0-9]*) return 0 ;; esac
  [ $(($(date +%s) - at)) -ge $((${HI_IDLE_STUCK:-60} * 60)) ] && [ "$(cat "$DIR/watch/$key.idle" 2>/dev/null)" != "$at" ] || return 0
  ! printf '%s' "$t" | jq -e '(.waits_on // []) | length > 0' >/dev/null || return 0
  [ -z "$(fact "$t" pr)" ] || jq -e --arg pr "$(fact "$t" pr)" '(.pr // $pr) == $pr and (.state == "merged" or (.state == "open" and .draft == true))' "$DIR/watch/$key.json" >/dev/null 2>&1 || return 0
  dispatch_live "$d" || return 0   # a lost one is lost.sh's
  lost_reported "$t" "$d"; [ $? -eq 1 ] || return 0
  ws=$(ask_open "$t" "$d" "$2") && [ -z "$ws" ] || return 0
  # Its question went to an agent at work, and it hears when that ends (assistant.sh). An issue nobody has may stay open for long.
  [ -z "$(desk_away "$key" | jq -c 'select(.work.agent == true)')" ] || return 0
  ws=$(printf '%s' "$t" | jq -r "$WS_PATH"); real=$(cd "$ws" 2>/dev/null && pwd -P) || real=$ws
  ! bash "$HERE/hold.sh" held | cut -f1 | grep -xF -e "$ws" -e "$real" >/dev/null || return 0
  EV_CAUSE="idle $at" event "$key" "$(fact "$t" run)" "$(printf '%s' "$t" | jq -r ".pr // ($WS_PATH)")" \
    "its worker ended its turn $((($(date +%s) - at) / 60)) min ago with no report and no question: look whether it is stuck" '' "idle $at" \
    && printf '%s\n' "$at" >"$DIR/watch/$key.idle"
}

# pass_sweep: the watch's part, after its look at the tickets: an item whose cause is gone is closed.
pass_sweep() {
  local f it
  for f in "$DIR"/inbox/*/s-*.json; do
    [ -f "$f" ] && it=$(jq -c 'select(.kind == "stand" and .closed == null)' "$f" 2>/dev/null) && [ -n "$it" ] || continue
    ! pass_gone "$it" </dev/null || inbox_close "$f" 'its cause is gone'
  done
}

# pass_gone <item json>: what it rests on no longer holds. Exit 1 when it does, and when that cannot be read.
pass_gone() {
  local key cause which t rc d snap w="$DIR/watch"
  key=$(fact "$1" ticket); cause=$(fact "$1" cause); which=${cause#* }; cause=${cause%% *}; snap="$w/$key.json"
  case "$cause" in
    ''|action) return 1 ;;   # told once: it waits until it is seen
    hold) ! pass_on || [ ! -f "$DIR/pass/${which%% *}.fails" ]; return ;;
    # What the person said (message.sh): a worker has it, whether or not its ticket was closed since.
    message) jq -es --arg i "$which" 'any(.[]; .id == $i and .status != "kept")' "$(ans_file "$key")" >/dev/null 2>&1; return ;;
  esac
  t=$(start_raw "$key"); rc=$?
  [ "$rc" -ne 2 ] || return 1
  d=$(fact "$t" dispatch)
  case "$cause" in
    # It never ran, so nothing of it is in the facts: it started since, may be tried again, or is no candidate now.
    start)
      [ -z "$d" ] || return 0
      [ -f "$AS_DIR/tried/$key" ] || [ -f "$AS_DIR/failed/$key" ] || return 0
      [ -f "$AS_DIR/cands" ] && [ "$(sed -n 1p "$AS_DIR/cands")" -gt "$(printf '%s' "$1" | jq -r '.at | fromdateiso8601')" ] || return 1
      ! grep -xF -- "$key" "$AS_DIR/cands" >/dev/null; return ;;
    promise) [ ! -f "$AS_DIR/promised/$which" ]; return ;;   # promise.sh keeps that note
    again) [ -n "$d" ]; return ;;   # a start by hand that never ran
    issue) pass_issue_done "$key"; return ;;
  esac
  [ "$rc" -eq 0 ] || return 0   # its ticket closed
  # Kept so before highness#699.
  case "$cause $(fact "$1" title)" in 'failed '*': its worker reported with no pull request'*) cause=unclosed ;; esac
  case "$cause" in
    dialog) [ "$(on_prompt "$t" | cut -f1)" != "$which" ] ;;
    tool) [ "$(hook_state "$t" | cut -f1,7)" != "working$TAB$which" ] ;;
    idle) [ "$(hook_state "$t" | cut -f1,2)" != "idle$TAB$which" ] ;;
    unread) [ ! -f "$w/$key.unread" ] ;;
    skipped) [ ! -f "$w/$key.skipped" ] ;;
    closed) jq -e '.state != "closed"' "$snap" >/dev/null 2>&1 ;;
    review) jq -e '(.state | IN("merged", "closed")) or .rerequested == []' "$snap" >/dev/null 2>&1 ;;
    # An approval, or its loss, of a pull request another one has replaced: gone with it.
    unapproved) jq -e --arg w "$which" --arg pr "$(fact "$1" where)" '(.pr // $pr) != $pr or (.state | IN("merged", "closed")) or (($w | split(", ")) - (.approvals // []) == [])' "$snap" >/dev/null 2>&1 ;;
    people) jq -e '.state | IN("merged", "closed")' "$snap" >/dev/null 2>&1 ;;
    ci) jq -e '(.state | IN("merged", "closed")) or (.ci // "failure") != "failure"' "$snap" >/dev/null 2>&1 ;;
    bots) jq -e --arg h "$which" '(.state | IN("merged", "closed")) or (.head // $h) != $h' "$snap" >/dev/null 2>&1 ;;   # a push since is its answer
    # Another worker, or a report since. A turn begun since says nothing: the watch starts some itself.
    help) [ "$d" = "${which%% *}" ] || return 0
      inbox "$(printf '%s' "$t" | jq -c '[.run]')" | jq -e --arg d "$d" --argjson at "${which#* }" \
        'any(.[]; .type == "worker_done" and .dispatch == $d and (.created_at | '"$MAIL_AT"' // 0) > $at)' >/dev/null 2>&1 ;;
    approval) jq -e --arg pr "$(fact "$1" where)" '(.pr // $pr) != $pr or (.state | IN("merged", "closed")) or .approvals == []' "$snap" >/dev/null 2>&1 ;;
    # `take` is not here: another worker does not say that the ticket is taken.
    lost|failed) [ "$d" != "$which" ] ;;
    # Its pull request was found since: the ticket goes on from that.
    unclosed) [ "$d" != "$which" ] || { [ -n "$(fact "$t" pr)" ] && jq -e '.state | IN("open", "merged")' "$snap" >/dev/null 2>&1; } ;;
    unseen) [ "$d" != "$which" ] || worker_show "$d" | jq -e '.result | .stage == "input_accepted" or .state == "succeeded"' >/dev/null 2>&1 ;;
    unlocked) [ "$d" != "$which" ] || printf '%s' "$t" | jq -e '.starting == null' >/dev/null ;;
    begun) [ "$(printf '%s' "$t" | jq -r '.starting.id? // ""')" != "$which" ] ;;
    slept) d=$(printf '%s' "$t" | jq -r "$WS_PATH"); rc=$(session_of "$d" "$(fact "$t" dispatch)") && rc=$(transcript_of "$d" "$rc") && [ "$(turn_lost "$rc" | cut -d' ' -f1)" != "$which" ] ;;
    *) return 1 ;;
  esac
}

# --- a ticket that ends with no pull request (closeout.sh), in closeout_one's variables

# pass_no_pr <facts json>: its forge says that its branch has none. Exit 1: not, or not known (WHY; empty when one
# was found and recorded, which the next look goes on with).
pass_no_pr() {
  local b out HI_FORGE_SINCE
  # One an earlier round left on a branch of this name is not its own, as for find_pr.
  HI_FORGE_SINCE=$(fact "$1" created_at); export HI_FORGE_SINCE
  if [ ! -d "$ws" ]; then
    # An earlier look asked, removed the workspace and was cut off. Removed by hand, its branch may have had
    # another name since, so nothing is guessed.
    ! grep -xF -- "none $d0" "$note" >/dev/null 2>&1 || return 0
    WHY="its workspace is gone, so whether it had a pull request cannot be asked (crew.sh close $key settles it)"; return 1
  fi
  # Broken: git run there would answer for a checkout around it, or for none. An earlier look may have asked.
  [ -e "$ws/.git" ] || ! grep -xF -- "none $d0" "$note" >/dev/null 2>&1 || return 0
  [ -e "$ws/.git" ] || { WHY="its workspace is broken (its .git is gone), so whether it had a pull request cannot be asked (crew.sh close $key settles it)"; return 1; }
  b=$(git -C "$ws" branch --show-current 2>/dev/null); [ -n "$b" ] || b=$(fact "$1" branch)
  [ -n "$b" ] || { WHY='its branch is not known, so whether it had a pull request cannot be asked'; return 1; }
  if out=$(find_pr "$1") && [ -n "$out" ]; then
    (RECORD_OF=$(fact "$1" created_at); cmd_record "$key" "$(jq -cn --arg p "$out" '{pr: $p}')"); WHY=''; return 1
  fi
  WHY="its forge did not say whether $b has a pull request"
  out=$(cd "$ws" && bash "$HERE/forge.sh" pr view --head "$b" 2>/dev/null </dev/null) || return 1
  if printf '%s' "$out" | jq -e '(.url // "") != ""' >/dev/null 2>&1; then
    (RECORD_OF=$(fact "$1" created_at); cmd_record "$key" "$(printf '%s' "$out" | jq -c '{pr: .url}')"); WHY=''; return 1
  fi
  printf '%s' "$out" | jq -e '.state == "none"' >/dev/null 2>&1 || return 1
  # With a fork and its parent, one of them alone was asked.
  [ "$(git -C "$ws" remote 2>/dev/null | grep -c .)" -le 1 ] \
    || (cd "$ws" && gh pr list --head "$b" --state all --limit 20 --json number,closedAt 2>/dev/null </dev/null) | jq -e --arg s "$HI_FORGE_SINCE" "$PR_SINCE"' == []' >/dev/null 2>&1 || return 1
  WHY=''
  printf 'none %s\n' "$d0" >>"$note"
}

# pass_release: `release` for it, with the same output: removed only when clean and holding no commit the trunk
# lacks. wt.sh keeps such a workspace as one where work may be about to start; its worker reported.
pass_release() {
  local out rc n nopr='' deaf=''
  git -C "$ws" fetch -q origin 2>/dev/null </dev/null || deaf='origin could not be fetched, so what has landed is not known'
  n=$(git -C "$ws" rev-list --count HEAD --not refs/remotes/origin/HEAD 2>/dev/null) || deaf=${deaf:-'origin/HEAD is not set here, so what has landed is not known (git remote set-head origin -a)'}
  [ -n "$deaf" ] || [ "$n" != 0 ] || [ -n "$(git -C "$ws" status --porcelain 2>&1)" ] || nopr=--no-pr
  out=$(bash "$WT_SH" --repo "$ws" remove-if-safe "$ws" $nopr 2>&1 </dev/null); rc=$?
  if [ "$rc" -eq 3 ] && [ -n "$deaf" ]; then   # these rest on what origin did not say; any other reason stands
    out=$(printf '%s\n' "$out" | WHY=$deaf awk -F'\t' '$1 == "unsafe" && ($2 == "no-pr" || $2 == "unpushed" || $2 == "left") { if (!n++) print "unsafe\tunknown\t" ENVIRON["WHY"]; next } { print }')
  elif [ "$rc" -eq 3 ] && [ "$(printf '%s\n' "$out" | awk -F'\t' '$1 == "unsafe" { print $2 }')" = no-pr ]; then
    out="unsafe${TAB}no-pr${TAB}it has commits the trunk does not, and no pull request"
  fi
  printf '%s\n' "$out"
  return "$rc"
}

# pass_issue <KEY> <facts json>: a ticket closed out with its issue left open says there what it waits for, or it is
# an item. Said: any comment since its start but the lock's.
pass_issue() {
  local cur url
  github_ticket "$2" "$(facts_root "$2")" "$(facts_named "$2")" || return 0
  cur=$(route_tracker read "$1" 2>/dev/null </dev/null) || return 0
  ! pass_issue_says "$2" "$cur" || return 0
  url=$(printf '%s' "$cur" | jq -r '.url // ""')
  pass_stand "$1" "issue $url" "$(pass_place "$(fact "$2" run)")" "$1: finished, and its issue is still open with nothing said on what it waits for" "$url" \
    'The watch closed the ticket out and never closes an issue no pull request closed. Close it, or say on it what it waits for.'
}
# pass_issue_says <facts json> <the issue>: it is closed, or says what it waits for.
pass_issue_says() {
  printf '%s' "$2" | jq -e --arg s "$(fact "$1" created_at)" --arg p "$TAKE_PREFIX" \
    '.role == "done" or .role == "waiting" or any(.comments[]?; .created > $s and (.body | contains($p) | not))' >/dev/null 2>&1
}
pass_issue_done() {
  local t cur
  t=$(cmd_get --any "$1" 2>/dev/null) && github_ticket "$t" "$(facts_root "$t")" "$(facts_named "$t")" \
    && cur=$(route_tracker read "$1" 2>/dev/null </dev/null) || return 1
  pass_issue_says "$t" "$cur"
}

# pass_silent: how long the watch has not looked, for the count, once that is longer than its own stamp allows
# (rise-check.sh: three looks). Files only; no stamp at all is no look ever.
pass_silent() {
  local at='' stale='' now=${HI_NOW:-$(date +%s)}
  { IFS= read -r at; IFS= read -r stale; } 2>/dev/null <"$DIR/rise-check"
  case "$at$stale" in ''|*[!0-9]*) echo 'the watch never looked'; return 0 ;; esac
  now=$((now - at)); [ "$now" -gt "${stale:-1800}" ] || return 0
  if [ "$now" -lt 7200 ]; then now="$((now / 60)) min"; elif [ "$now" -lt 172800 ]; then now="$((now / 3600)) h"; else now="$((now / 86400)) d"; fi
  echo "the watch is silent for $now"
}
