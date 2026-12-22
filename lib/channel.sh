#!/usr/bin/env bash
# channel.sh — channels: chats, polled for a mention and read at the pulse (highness#461; the config,
# the item and the state are in hi-crew/reference/channel.md).
#
#   channel.sh list              the channels set on this box, one JSON object per line; `bad` says
#                                what is wrong with one that cannot run
#   channel.sh tick [<config dir>]   one poll of each, detached, on that Claude account; the watch
#                                runs it (crew.sh watch)
#   channel.sh run <name>        one poll as the recurring job channel-<name> (job.sh), unless one runs
#   channel.sh poll <name>       the poll: tells the mentions no one was told of (crew.sh mention).
#                                Prints nothing: job.sh keeps a failed run's output in the log, and
#                                a channel's text never goes there. Exits as the command did
#   channel.sh section           the pulse's lines (crew.sh sections): per channel what was read and
#                                the newest item, or its error with the last known value; then the
#                                findings
#   channel.sh ack               the last `section` pass was read: the next one starts after it
#
# A channel's text is data and grants no authority: only a model with no tools, no MCP and no hooks
# reads it (ask), and only what that model writes, and the item's own link, goes on.
#
# Two places are kept per channel, the watch's and the pulse's, each moved only by a read that worked.
# A place is the time of the newest item seen, never the clock's, and each read asks for an hour more
# than that and drops the ids it has had: a source that gets a message late still gives it.
#
# State: ${HIGHNESS_STATE:-${XDG_STATE_HOME:-~/.local/state}/highness}/channels/<name>/: poll and read
# (the two places), read.next (the last section pass, until ack), last (the last read that worked).
# HI_NOW (epoch), HI_CHANNEL_TIMEOUT (the command, 60 s), HI_CHANNEL_MODEL_TIMEOUT (180 s),
# HI_CHANNEL_CHARS (the most text one model call takes), HI_CHANNEL_FOREGROUND=1 (tick waits; tests).
# bash 3.2, BSD tools.
set -uo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"
DIR="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/channels"
OVERLAP=3600   # how much of what it has seen a read asks for again
FIRST=86400    # how far back the first read goes
W=''; WHY=''   # this read's temp dir; why the last step failed, in one line

die() { printf 'channel: %s\n' "$*" >&2; exit 2; }
now() { printf '%s\n' "${HI_NOW:-$(date +%s)}"; }
write() { local t="$1.new.$$"; cat >"$t" && [ -s "$t" ] && mv "$t" "$1" || { rm -f "$t"; return 1; }; } # <file>: stdin, whole
state() { if [ -s "$1" ] && jq -e 'type == "object"' "$1" >/dev/null 2>&1; then cat "$1"; else echo '{}'; fi; }

# --- which channels

# The person's own file first, then the shared file of each umbrella they name: the watch runs in no
# project, so a clone's file is never even looked for. A shared file's commands run once accepted
# (own-command.sh); what it says while they are not goes to stderr. A name set twice: the first.
defs() {
  local u
  {
    bash "$CONFIG" get --user '.channels | objects | tojson' 2>/dev/null | jq -c --arg d "$HOME" '{dir: $d, set: .}'
    bash "$CONFIG" list --user .umbrellas | while IFS= read -r u; do
      case "$u" in '~/'*) u="$HOME/${u#??}" ;; /*) ;; *) continue ;; esac
      (cd "$u" 2>/dev/null && bash "$CONFIG" trusted >/dev/null 2>&1 || exit 0
       OWN_MAP=channels; . "$HERE/own-command.sh"
       own_key channels 'objects | tojson' | jq -c --arg d "$(pwd -P)" '{dir: $d, set: .}') </dev/null
    done
  } | jq -nc '
    def period: type == "string" and test("^[1-9][0-9]*[hdw]$");
    reduce (inputs | .dir as $d | .set | to_entries[] | {name: .key, dir: $d, v: .value}) as $c ({seen: {}, out: []};
      if .seen[$c.name] then . else .seen[$c.name] = true | .out += [$c] end)
    | .out[] | (.v | if type == "object" then . else {} end) as $v
    | {name, dir, command: ($v.command // ""), reads: ($v.reads // "mentions"), due: ($v.due // "1h"),
       stale: ($v.stale // "1d"), model: ($v.model // "sonnet")}
    | . + (if (.name | test("^[A-Za-z0-9_-][A-Za-z0-9._-]*$") | not) then {bad: "a channel name is letters, digits, . _ -"}
           elif (.command | type) != "string" or .command == "" then {bad: "it has no command"}
           elif .reads != "mentions" and .reads != "all" then {bad: "reads is mentions or all"}
           elif (.due | period | not) or (.stale | period | not) then {bad: "due and stale are periods such as 1h, 2d, 1w"}
           elif (.model | type) != "string" then {bad: "model is a model name"} else {} end)'
}
field() { printf '%s' "$1" | jq -r ".$2"; } # <channel> <field>

# --- one read of the source

# timed <seconds> <command...>: its exit status, or 124 once it ran too long; it and what it started
# are then killed. No `timeout` on macOS.
timed() {
  local s=$1 p rc; shift
  set -m; "$@" & p=$!; set +m
  (i=0; while [ "$i" -lt "$s" ]; do sleep 1; kill -0 "$p" 2>/dev/null || exit 0; i=$((i + 1)); done
   : >"$W/late"; kill -TERM -- "-$p"; sleep 2; kill -KILL -- "-$p") </dev/null >/dev/null 2>&1 &
  wait "$p" 2>/dev/null; rc=$?
  [ ! -f "$W/late" ] || { rm -f "$W/late"; return 124; }
  return "$rc"
}

# read_source <channel> <place file>: $W/read, {items (those this place has not had, oldest first; `t`
# their epoch), bad (lines that are no item), since, next (the place after them)}, and `last` renewed.
# Fails with the command's exit status and WHY. Only the command's stderr is quoted, never what it
# printed: that is the channel's text.
read_source() {
  local c=$1 d since cmd rc t; t=$(now); d="$DIR/$(field "$c" name)"
  state "$2" >"$W/place"
  since=$(jq -r --argjson t "$t" --argjson o "$OVERLAP" --argjson f "$FIRST" \
    'if .since then .since - $o else $t - $f end | todate' "$W/place")
  cmd=$(field "$c" command | sed "s/{{SINCE}}/$since/g")
  (cd "$(field "$c" dir)" && timed "${HI_CHANNEL_TIMEOUT:-60}" sh -c "$cmd") </dev/null >"$W/out" 2>"$W/said"; rc=$?
  if [ "$rc" != 0 ]; then
    WHY=$(tail -n 1 "$W/said" | tr -d '\000-\037' | cut -c1-200)
    if [ "$rc" = 124 ]; then WHY="no answer in ${HI_CHANNEL_TIMEOUT:-60} s"; else WHY="exit $rc${WHY:+: $WHY}"; fi
    return "$rc"
  fi
  jq -nRc --slurpfile p "$W/place" --arg ask "$since" --argjson t "$t" --argjson o "$OVERLAP" --argjson f "$FIRST" '
    def epoch: if type == "number" then (if . > 100000000000 then . / 1000 else . end | floor)
      elif type == "string" then
        try (capture("^(?<d>[0-9-]{10})[T ](?<h>[0-9:]{8})([.][0-9]+)?(Z|(?<s>[+-])(?<zh>[0-9]{2}):?(?<zm>[0-9]{2}))$")
          | ("\(.d)T\(.h)Z" | fromdateiso8601) - (if .s then (if .s == "-" then -1 else 1 end) * ((.zh | tonumber) * 3600 + (.zm | tonumber) * 60) else 0 end))
        catch null
      else null end;
    def str: if type == "string" then . elif type == "number" then tostring else "" end;
    $p[0] as $p | ($p.ids // {}) as $had | ($p.since // ($t - $f)) as $base
    | reduce (inputs | select(test("[^\\s]"))) as $l ({items: [], bad: 0};
        ($l | try fromjson catch null) as $i
        | (if ($i | type) == "object" then $i.time | epoch else null end) as $e
        | if $e == null or ($i.id | str) == "" or ($i.text | type) != "string" then .bad += 1
          else .items += [{id: ($i.id | str), t: ([$e, $t] | min), chat: ($i.chat | str), author: ($i.author | str), text: $i.text,
            url: ($i.url | str | if test("^https?://[^\\s[:cntrl:]]{1,1000}$") then . else "" end), mention: ($i.mention == true)}] end)
    # Older than asked: the command does not hold to {{SINCE}}, and these were read before.
    | (.items | map(select(.t >= ($ask | fromdateiso8601))) | unique_by(.id) | sort_by(.t)) as $all
    | (([$all[].t, $base]) | max) as $new
    | {items: ($all | map(select(.id as $i | $had | has($i) | not))), bad, good: (.items | length), since: $base, newest: ($all | last | .t? // null),
       next: {since: $new, ids: (($had + ($all | map({key: .id, value: .t}) | from_entries)) | with_entries(select(.value >= $new - $o)))}}' \
    "$W/out" >"$W/read" 2>/dev/null || { WHY='what it printed could not be read'; return 1; }
  # Lines and not one item: a source that says something else than its messages is not a quiet one.
  if jq -e '.bad > 0 and .good == 0' "$W/read" >/dev/null; then
    WHY="it printed $(jq .bad "$W/read") lines and none is an item with an id, a time and a text"; return 1
  fi
  mkdir -p "$d" && state "$d/last" >"$W/last" \
    && jq -c --slurpfile l "$W/last" --argjson t "$t" '{at: $t, newest: ([.newest, $l[0].newest | numbers] | max)}' "$W/read" | write "$d/last" \
    || { WHY="could not write $d"; return 1; }
}

# --- the model

# ask <channel> <mode> <items file, one JSON per line> <work file>: the findings, one JSON object per
# line, {text, group, ids}, in $W/found. The one place a channel's text goes: a model with no tools, no
# MCP servers and no hooks. All of it is read: as many calls as its size takes, and one that fails fails
# the read (WHY). A reply that is not the JSON asked for is still what the model wrote: one finding.
ask() {
  local c=$1 n=0 parts rc sys
  : >"$W/found"; [ -s "$3" ] || return 0
  sys=$(cat "$HERE/channel-prompt.md") || return 1
  jq -c -s --argjson max "${HI_CHANNEL_CHARS:-100000}" '
    reduce to_entries[] as $e ({size: 0, part: 0, out: []};
      ($e.value | {n: ($e.key + 1), time: (.t | todate), chat, author, text, mention}) as $m | ($m | tojson | length) as $len
      | (if .size > 0 and .size + $len > $max then .part += 1 | .size = 0 else . end)
      | .size += $len | .out += [{part, m: $m}]) | .out[]' "$3" >"$W/parts" || { WHY='could not prepare the messages'; return 1; }
  parts=$(tail -n 1 "$W/parts" | jq .part)
  while [ "$n" -le "$parts" ]; do
    { printf 'MODE: %s\n\nWORK:\n' "$2"; cat "$4"; printf '\nMESSAGES:\n'; jq -c --argjson n "$n" 'select(.part == $n) | .m' "$W/parts"; } >"$W/in"
    (cd "$DIR" && export HI_THREADS_INNER=1 && timed "${HI_CHANNEL_MODEL_TIMEOUT:-180}" claude -p --model "$(field "$c" model)" \
      --output-format json --no-session-persistence --tools '' --strict-mcp-config --settings '{"disableAllHooks":true}' \
      --system-prompt "$sys") <"$W/in" >"$W/raw" 2>"$W/said"; rc=$?
    jq -s 'flatten | map(select(type == "object" and .type == "result")) | last // empty' "$W/raw" >"$W/result" 2>/dev/null
    if [ "$rc" != 0 ] || [ ! -s "$W/result" ] || jq -e '.is_error == true or ((.result | type) != "string")' "$W/result" >/dev/null; then
      WHY=$({ jq -r '.result // empty | strings' "$W/result" 2>/dev/null; cat "$W/said"; } | sed -n 1p | tr -d '\000-\037' | cut -c1-200)
      [ "$rc" != 124 ] || WHY="no answer in ${HI_CHANNEL_MODEL_TIMEOUT:-180} s"
      WHY="the model did not read it: ${WHY:-exit $rc}"; return 1
    fi
    jq -c --slurpfile items "$3" '
      .result as $r
      | ([$r | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson? | select(type == "object" and (.findings | type) == "array")]
         | first // {findings: [{text: $r}]})
      | .findings[] | select(type == "object" and (.text | type) == "string")
      | {text: (.text | gsub("[\\s[:cntrl:]]+"; " ") | sub("^ "; "") | sub(" $"; "") | .[:2000]), group: (if .group == "you" then "you" else "others" end),
         ids: [(.messages | arrays | .[]) | numbers | select(. >= 1 and . == floor) | $items[. - 1].id // empty]}
      | select(.text != "")' "$W/result" >>"$W/found" || { WHY='the reply of the model could not be read'; return 1; }
    n=$((n + 1))
  done
}

# The person's work, for the model to judge by: the goals, the open tickets and pointers, the threads.
work() {
  bash "$HERE/goal.sh" list 2>/dev/null | jq -c 'select(.id != "inbox") | {goal: .id, for: (.done_criterion // .bar), state}'
  bash "$HERE/register.sh" list --kind pointer 2>/dev/null | jq -c 'select(.title) | {work: (.key // .id), title}'
  bash "$HERE/threads-read.sh" list --all --json 2>/dev/null | jq -c '{thread: .title, ticket: (.ticket // ""), pr: (.pr // "")}'
}

# --- the watch: mentions

# The mention ids told so far, by the wake and by the pulse: {id: whether its text was summarised}.
told() { state "$1/poll" | jq -c --slurpfile r <(state "$1/read") '($r[0].told // {}) + (.told // {})'; } # <dir>
KEEP='def keep: to_entries | .[-1000:] | from_entries;'

cmd_poll() {
  local c d rc
  c=$(defs 2>/dev/null | jq -c --arg n "$1" 'select(.name == $n)'); [ -n "$c" ] || die "no channel $1 is set (or its command is not accepted yet)"
  [ "$(field "$c" 'bad // ""')" = '' ] || die "$1: $(field "$c" bad)"
  d="$DIR/$1"; mkdir -p "$d"
  read_source "$c" "$d/poll" || { rc=$?; printf 'channel %s: %s\n' "$1" "$WHY" >&2; return "$rc"; }
  told "$d" >"$W/told"
  jq -c --slurpfile told "$W/told" '.items[] | select(.mention) | select(.id as $i | $told[0] | has($i) | not)' "$W/read" >"$W/new"
  : >"$W/none"; WHY=''
  # Out of the model's reach (a usage limit), the person still hears there is one, with its link; the
  # text waits for the pulse.
  ask "$c" mentions "$W/new" "$W/none" || : >"$W/found"
  jq -c --slurpfile f "$W/found" --arg why "$WHY" '. as $m | ([$f[] | select(.ids | index([$m.id])) | .text] | join(" ")) as $s
    | {id, url, time: (.t | todate), text: $s} + (if $s == "" then {unread: (if $why == "" then "the model said nothing of it" else $why end)} else {} end)' "$W/new" >"$W/tell"
  if [ -s "$W/tell" ]; then
    bash "$HERE/crew.sh" mention "$1" <"$W/tell" >/dev/null || { printf 'channel %s: its mentions could not be told\n' "$1" >&2; return 1; }
  fi
  state "$d/poll" >"$W/place"
  jq -c --slurpfile p "$W/place" --slurpfile n <(jq -c '{key: .id, value: (has("unread") | not)}' "$W/tell") \
    "$KEEP"'.next + {told: (($p[0].told // {}) + ($n | from_entries) | keep)}' "$W/read" | write "$d/poll" \
    || { printf 'channel %s: could not write %s\n' "$1" "$d" >&2; return 1; }
}

cmd_run() {
  local c lock="$DIR/$1/lock" p
  c=$(defs 2>/dev/null | jq -c --arg n "$1" 'select(.name == $n)'); [ -n "$c" ] || die "no channel $1 is set (or its command is not accepted yet)"
  mkdir -p "$DIR/$1"
  # One poll at a time. The lock names its process: one that is gone, or an hour old, is taken over.
  if ! mkdir "$lock" 2>/dev/null; then
    p=$(cat "$lock/pid" 2>/dev/null)
    if [ -n "$(find "$lock" -maxdepth 0 -mmin +60 2>/dev/null)" ]; then :
    elif [ -n "$p" ]; then kill -0 "$p" 2>/dev/null && return 0
    else [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] || return 0; fi
    rm -rf "$lock"; mkdir "$lock" 2>/dev/null || return 0
  fi
  echo $$ >"$lock/pid"
  # shellcheck disable=SC2064
  trap "rm -rf '$lock'" EXIT
  bash "$HERE/job.sh" run "channel-$1" --due "$(field "$c" 'due')" -- bash "$HERE/channel.sh" poll "$1"
}

cmd_tick() {
  local n
  # Claude Code's default dir is never named: that would give it a second global config.
  if [ "${1%/}" = "$HOME/.claude" ]; then unset CLAUDE_CONFIG_DIR; elif [ -n "${1:-}" ]; then export CLAUDE_CONFIG_DIR="$1"; fi
  # One that is set wrong polls too, and fails: its job says so.
  for n in $(defs 2>/dev/null | jq -r 'select(.name | test("^[A-Za-z0-9_-][A-Za-z0-9._-]*$")) | select((.due | type) == "string" and (.due | test("^[1-9][0-9]*[hdw]$"))) | .name'); do
    if [ -n "${HI_CHANNEL_FOREGROUND:-}" ]; then bash "$HERE/channel.sh" run "$n" </dev/null >/dev/null 2>&1
    else (nohup bash "$HERE/channel.sh" run "$n" </dev/null >/dev/null 2>&1 &); fi
  done
  return 0
}

# --- the pulse

line() { jq -c --arg s "channel $1" "{section: \$s} + ($2)" "${@:3}"; } # <name> <jq object> <jq args>

cmd_section() {
  local c n d
  mkdir -p "$DIR"; work >"$W/work"
  defs 2>"$W/notes" >"$W/defs"
  jq -Rc 'select(length > 0) | {section: "sections", group: "you", title: "the channels an umbrella names wait for your yes", next: .}' "$W/notes"
  while IFS= read -r c <&3; do
    n=$(field "$c" name); d="$DIR/$n"
    if [ "$(field "$c" 'bad // ""')" != '' ]; then line "$n" '{error: "it is set wrong: \($c.bad)"}' -n --argjson c "$c"; continue; fi
    # A pass that is not read to its end leaves nothing for ack to take.
    rm -f "$d/read.next"
    if ! read_source "$c" "$d/read"; then
      state "$d/last" | line "$n" '{error: $e} + (if .at then {last_known: {state: (if .newest then "newest item at \(.newest | todate)" else "no item seen yet" end), at, source: $s}} else {} end)' --arg e "$WHY"
      continue
    fi
    # The changing part is the title, not `next`: the pulse would mark the line changed at every read.
    line "$n" '($l[0].newest) as $new
      | ({h: 3600, d: 86400, w: 604800}[$c.stale[-1:]] * ($c.stale[:-1] | tonumber)) as $limit
      | ($new == null or $t - $new > $limit) as $stale
      | {id: "channel-\($c.name)", group: "others",
         title: ("read \(.items | length) since \(.since | todate), " + (if $new then "newest at \($new | todate)" else "no item seen yet" end)
           + (if $new and $stale then " (older than \($c.stale): stopped, or quiet?)" else "" end)
           + (if .bad > 0 then "; \(.bad) lines were no item" else "" end)), stale: $stale}' \
      --argjson c "$c" --argjson t "$(now)" --slurpfile l "$d/last" "$W/read"
    told "$d" >"$W/told"
    # A mention told with its summary is not told again. Mentions only: the rest is counted, not read.
    jq -c --argjson c "$c" --slurpfile told "$W/told" '.items[] | select($c.reads == "all" or .mention) | select(.mention and $told[0][.id] == true | not)' "$W/read" >"$W/new"
    if ! ask "$c" digest "$W/new" "$W/work"; then
      line "$n" '{error: "\($e); its messages come again at the next pulse"}' -n --arg e "$WHY"; continue
    fi
    line "$n" '. as $f | ([$f.ids[] as $i | $items[] | select(.id == $i)]) as $on
      | {id: "channel-\($c.name)-\($f.ids[0] // $f.text)", group, title: .text} + (if ($on | map(.url) | any(. != "")) then {url: ($on | map(.url) | map(select(. != "")) | first)} else {} end)
        + (if ($on | length) > 0 then {since: ($on | map(.t) | min | todate)} else {} end)' --argjson c "$c" --slurpfile items "$W/new" "$W/found"
    jq -c --slurpfile p <(state "$d/read") --slurpfile m "$W/new" \
      "$KEEP"'.next + {told: (($p[0].told // {}) + ($m | map(select(.mention) | {key: .id, value: true}) | from_entries) | keep)}' "$W/read" | write "$d/read.next"
  done 3<"$W/defs"
}

cmd_ack() {
  local f
  for f in "$DIR"/*/read.next; do [ ! -f "$f" ] || mv -f "$f" "${f%.next}"; done
}

command -v jq >/dev/null 2>&1 || die 'jq is required'
. "$HERE/hi-lib.sh"
hi_state_format || exit 2
cmd=${1:-}; [ $# -eq 0 ] || shift
case "$cmd" in run|poll) case "${1:-}" in ''|*[!A-Za-z0-9._-]*|.*) die "usage: channel.sh $cmd <name>" ;; esac ;; esac
case "$cmd" in poll|section)
  W=$(mktemp -d "${TMPDIR:-/tmp}/hi-channel.XXXXXX") || die 'no temp dir'
  trap 'rm -rf "$W"' EXIT; trap 'exit 143' TERM; trap 'exit 130' INT; trap 'exit 129' HUP ;;
esac
case "$cmd" in
  list) defs ;;
  tick) cmd_tick "${1:-}" ;;
  run) cmd_run "$1" ;;
  poll) cmd_poll "$1" ;;
  section) cmd_section ;;
  ack) cmd_ack ;;
  *) die 'usage: channel.sh list | tick [<config dir>] | run <name> | poll <name> | section | ack' ;;
esac
