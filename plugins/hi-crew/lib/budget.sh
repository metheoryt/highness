#!/usr/bin/env bash
# budget.sh — may a background agent spend this account's plan right now?
#
#   budget.sh check [<config dir>]   one line saying why; exit 0 = go, 1 = hold
#   budget.sh show  [<config dir>]   window<TAB>used%<TAB>line%<TAB>resets_at (epoch or -), one per window
#   budget.sh accounts               one line per account: what agents may still spend, or why they stand
#                                    and until when; then the limits' end while they are open
#   budget.sh rooms                  the accounts a worker may be placed on now, best first (cmd_rooms)
#   budget.sh open <end> [--week]    the person gives the agents their share until <end>: 8:00 (the
#                                    next one), "2026-12-28 08:00" (local time) or +8h (cmd_open)
#   budget.sh open --week            already open: the week too, until the same end
#   budget.sh close                  they are back: their share counts again now
#   budget.sh opened                 "open until <time>", and the week too or not; exit 1 when not
#
# The person keeps a reserve of each plan window for their own sessions, and the reserve shrinks
# as the window nears its reset — the leftover of a window about to reset is lost anyway:
#
#   agents may run while  used% < 100 - reserve × (time left / window length)
#
# With the default reserve of 15, a fresh 5-hour window lets agents run up to 85%; with 1 hour
# left, up to 97%. Same for the 7-day window.
#
# "I am off till eight, spend it all" (highness#604): until then the share counts only the time after
# it. A window that resets before that is open in full; a later one keeps what they need on return:
#
#   agents may run while  used% < 100 - reserve × ((reset - end) / window length)
#
# With the week too, the 7-day window is open in full. It is kept in
# ${HIGHNESS_STATE:-~/.local/state/highness}/limits-open.json, {until, week}, on this machine and for
# every account, always with an end: past it the file says nothing, whoever is there to remove it.
#
# The figures come from lib/account-health.sh: live from the plan's usage endpoint (no tokens
# spent), with the account's own OAuth token; with no figures (401, 429, any error) one tiny
# `claude -p` refreshes the token and the call is retried once; if that gives nothing either, the
# turn's own figures count, as live as the endpoint's. A probe that fails says why: a
# dead account (payment past due, disabled, logged out) or a reached usage limit holds, and says
# so, whatever the cache or crew.budget.on_unknown says. Otherwise the statusline's cache
# (<config dir>/highness-usage.json, `crew.sh usage-save`) is used while fresh. No figure at all =
# hold, but one worker goes on (highness#604): a figure nobody can read must not stop everything.
#
# Config (the person's own, `config.sh get --user`):
#   crew.budget.five_hour_reserve   the person's share of a fresh 5-hour window, % (default 15)
#   crew.budget.seven_day_reserve   the person's share of a fresh 7-day window, % (default 15)
#   crew.budget.cache_max_age_min   how old the statusline cache may be (default 30)
#   crew.budget.on_unknown          when no figure can be read: unset, one worker goes on and the rest hold;
#                                   "hold", all of them; "go", none
#
# Fixtures: HI_NOW (epoch seconds), HI_BUDGET_RESPONSE (a file holding the endpoint's JSON, or
# the word "fail"), HI_BUDGET_REFRESH=0 (no refresh probe); account-health.sh lists the rest.
# bash 3.2, BSD tools.
set -u
export LC_ALL=C  # awk prints and reads "73.5", never a locale's "73,5"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HERE/config.sh"
. "$HERE/account-health.sh"

die() { printf 'budget: %s\n' "$*" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || die 'jq is required'

now() { printf '%s' "${HI_NOW:-$(date +%s)}"; }
num() { case "$1" in ''|*[!0-9.]*) printf '%s' "$2" ;; *) printf '%s' "$1" ;; esac; }
OPEN_FILE="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/limits-open.json"
cfg() { bash "$CONFIG" get --user ".crew.budget.$1" 2>/dev/null; }

# The statusline cache: {five_hour: {used_percentage, resets_at (epoch)}, ..., updated_at}.
parse_cache() { # <config dir>
  local age
  age=$(num "$(cfg cache_max_age_min)" 30)
  jq -r --argjson now "$(now)" --argjson age "$(awk -v a="$age" 'BEGIN { print int(a * 60) }')" '
    select(type == "object" and (.updated_at | type) == "number" and ($now - .updated_at) <= $age)
    | ["five_hour", "seven_day"][] as $w | .[$w] as $v
    | select(($v | type) == "object" and ($v.used_percentage | type) == "number" and ($v.resets_at | type) == "number")
    | "\($w)\t\($v.used_percentage)\t\($v.resets_at | floor)"' "$1/highness-usage.json" 2>/dev/null
}

# Sets ROWS (the windows) and SRC (live, turn: the health check's own turn, or cache); exit 1 when no figure can be read. A probe's
# verdict (dead, or limited with no figures) wins over the cache: it is newer than any cache.
ROWS=''; SRC=''
windows() { # <config dir>
  account_health "$1"
  if [ -n "$AH_ROWS" ]; then ROWS=$AH_ROWS; SRC=live; [ -n "$AH_LIVE" ] || SRC=turn; return 0; fi
  case "$AH_STATE" in dead|limited) ROWS=''; SRC=''; return 1 ;; esac
  ROWS=$(parse_cache "$1")
  if [ -n "$ROWS" ]; then SRC=cache; return 0; fi
  SRC=''; return 1
}

# opened: sets OPEN, the end of the person's word (epoch), or 0; OPEN_WEEK is 1 when it opens the week too.
OPEN=0; OPEN_WEEK=0
opened() {
  local r
  OPEN=0; OPEN_WEEK=0
  r=$(jq -r --argjson now "$(now)" 'select((.until | type) == "number" and .until > $now)
    | "\(.until | floor) \(if .week == true then 1 else 0 end)"' "$OPEN_FILE" 2>/dev/null) || return 1
  [ -n "$r" ] || return 1
  OPEN=${r% *}; OPEN_WEEK=${r#* }
}

# window used reset → window used line reset, the line being the most agents may reach.
lines() {
  local r5 r7
  r5=$(num "$(cfg five_hour_reserve)" 15); r7=$(num "$(cfg seven_day_reserve)" 15)
  opened || :
  awk -F'\t' -v now="$(now)" -v r5="$r5" -v r7="$r7" -v open="$OPEN" -v week="$OPEN_WEEK" 'BEGIN { OFS = "\t" }
    NF >= 3 {
      len = ($1 == "five_hour") ? 18000 : 604800; res = ($1 == "five_hour") ? r5 : r7
      # A window already reset, or none running yet, starts from zero, under the line of a fresh window.
      reset = ($3 != "-" && $3 <= now)
      left = ($3 == "-" || reset) ? len : $3 - now
      if (left > len) left = len
      if (open > now) { left -= open - now; if (left < 0 || (week && $1 != "five_hour")) left = 0 }
      line = 100 - res * left / len
      used = reset ? 0 : $2
      print $1, used, line, $3
    }'
}

span() { ah_span "$@"; }

# at <epoch>: that time as the person reads it.
at() { jq -nr --argjson t "$1" '$t | localtime | strftime("%Y-%m-%d %H:%M")'; }

# open <end> [--week]. An end is never left out, nor more than 7 days away: a share given for good is
# the setting's (crew.budget.*_reserve).
cmd_open() {
  local end='' week=false now t a
  for a in "$@"; do
    case "$a" in
      --week) week=true ;;
      -*) die "open: unknown argument '$a'" ;;
      *) [ -z "$end" ] || die 'open: one end; a date and a time go in one argument, "2026-12-28 08:00"'; end=$a ;;
    esac
  done
  # Said once they are open, one part changes and the other stays: "the week too" keeps the end already
  # given, "nine, not eight" keeps the week.
  opened || :
  [ -n "$end" ] || [ "$week" = false ] || [ "$OPEN" = 0 ] || end=@$OPEN
  [ "$OPEN_WEEK" = 0 ] || week=true
  [ -n "$end" ] || die 'open: say until when: open <8:00 | "2026-12-28 08:00" | +8h> [--week]'
  now=$(now)
  # Local time through jq: GNU and BSD date read a time differently. `off` is the offset at that moment.
  t=$(jq -nr --arg e "$end" --argjson now "$now" '
    def off: (localtime | mktime) - .;
    def utc: (. - ($now | off)) as $t | . - ($t | off);
    # A day is added to the date, not to now: the day the clocks change has 23 or 25 hours.
    def clock($days): ($now | localtime | strftime("%Y-%m-%d")) as $day
      | "\($day)T\($e | if test("^[0-9]:") then "0" + . else . end):00Z" | fromdateiso8601 + $days * 86400 | utc;
    if $e | test("^@[0-9]+$") then $e[1:] | tonumber
    elif $e | test("^[+][0-9]+[hm]$") then $now + ($e[1:-1] | tonumber) * (if $e | endswith("h") then 3600 else 60 end)
    elif $e | test("^([01]?[0-9]|2[0-3]):[0-5][0-9]$") then
      clock(0) | if . > $now then . else clock(1) end
    elif $e | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}[ T]([01][0-9]|2[0-3]):[0-5][0-9]$") then
      "\($e | sub(" "; "T")):00Z" | fromdateiso8601 | utc
    else empty end' 2>/dev/null)
  [ -n "$t" ] || die "open: '$end' is no time: 8:00, \"2026-12-28 08:00\" or +8h"
  [ "$t" -gt "$now" ] || die "open: $(at "$t") has passed"
  [ "$t" -le $((now + 604800)) ] || die "open: $(at "$t") is more than 7 days away; a share given for good is crew.budget.*_reserve"
  mkdir -p "${OPEN_FILE%/*}" && printf '{"until":%s,"week":%s,"at":%s}\n' "$t" "$week" "$now" >"$OPEN_FILE.$$" \
    && mv "$OPEN_FILE.$$" "$OPEN_FILE" || die "open: $OPEN_FILE cannot be written"
  cmd_opened
  if awk -v a="$(num "$(cfg five_hour_reserve)" 15)" -v b="$(num "$(cfg seven_day_reserve)" 15)" 'BEGIN { exit !(a + b == 0) }'; then
    echo 'It changes nothing: both reserves are 0 in your config (crew.budget.five_hour_reserve, seven_day_reserve), so nothing is kept for you at any time.'
  fi
}
cmd_opened() {
  opened || { echo 'not open: the usual reserve counts'; return 1; }
  printf 'open until %s%s\n' "$(at "$OPEN")" "$([ "$OPEN_WEEK" = 1 ] && echo ', the week too' || echo '; a window that resets later keeps your share of the time after that')"
}
cmd_close() {
  rm -f "$OPEN_FILE" || die "close: $OPEN_FILE cannot be removed"
  echo 'closed: the usual reserve counts; agents over it pause within ten minutes'
}

dir_of() { printf '%s' "${1:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}}"; }

cmd_show() {
  local d; d=$(dir_of "${1:-}")
  windows "$d" || return 1
  printf '%s\n' "$ROWS" | lines
}

cmd_check() {
  local d out n hold=0 w u l r part
  d=$(dir_of "${1:-}")
  if ! windows "$d"; then
    case "$AH_STATE" in
      dead) printf 'account dead on %s (%s); hold\n' "$d" "$AH_DETAIL"; return 1 ;;
      limited) printf 'account limited on %s (%s); hold\n' "$d" "$AH_DETAIL"; return 1 ;;
    esac
    # The detail says why (no token, the endpoint's code, the probe's line): without it a hold
    # that repeats every night cannot be told from the next one.
    if [ "$(cfg on_unknown)" = go ]; then printf 'usage unknown on %s (%s); go (crew.budget.on_unknown)\n' "$d" "${AH_DETAIL:-no figures}"; return 0; fi
    # Unless the person said "hold", the callers that know who is at work let one worker go on (hold.sh, crew.sh
    # autostart). To any other caller it is a hold.
    printf 'usage unknown on %s (%s); hold%s\n' "$d" "${AH_DETAIL:-no figures}" "$([ "$(cfg on_unknown)" = hold ] || echo ', one worker goes on')"; return 1
  fi
  out=''; n=$(now)
  while IFS="$(printf '\t')" read -r w u l r; do
    [ -n "$w" ] || continue
    case "$w" in five_hour) part=5h ;; *) part=7d ;; esac
    part="$part $(awk -v u="$u" 'BEGIN { printf "%g", u }')% (agents up to $(awk -v l="$l" 'BEGIN { printf "%d", l }')%"
    [ "$r" = - ] || part="$part, resets in $(span $((r - n)))"
    part="$part)"
    if awk -v u="$u" -v l="$l" 'BEGIN { exit !(u + 0 >= l + 0) }'; then hold=1; part="$part over"; fi
    out="${out:+$out; }$part"
  done <<EOF
$(printf '%s\n' "$ROWS" | lines)
EOF
  ! opened || out="$out, open until $(at "$OPEN")$([ "$OPEN_WEEK" != 1 ] || echo ' with the week')"
  if [ "$hold" = 1 ]; then printf '%s on %s [%s]; hold\n' "$out" "$d" "$SRC"; return 1; fi
  printf '%s on %s [%s]; go\n' "$out" "$d" "$SRC"
}

orca_cmd() {
  if [ -n "${ORCA_CLI_COMMAND:-}" ]; then printf '%s\n' "$ORCA_CLI_COMMAND"; return; fi
  if [ "$(uname -s)" = Linux ] && [ -z "${ORCA_TERMINAL_HANDLE:-}" ]; then echo orca-ide; return; fi
  echo orca
}
# account_rows: Orca's Claude accounts, the system sign-in among them unless it is one of the others too:
# id<TAB>email<TAB>config dir<TAB>organization<TAB>1 when it is the selected one.
account_rows() {
  "$(orca_cmd)" account list --json 2>/dev/null </dev/null | jq -r '(.result.claude // empty)
    | (.activeAccountIdsByRuntime.host // .activeAccountId // "system") as $a
    | [.accounts[]? | [.email, .organizationUuid]] as $in
    | (.accounts[]? | select((.home | type) == "string") | [.id, (.email // .id), .home, .organizationUuid]),
      (select((.systemDefaultHome | type) == "string" and (.systemDefaultEmail // "") != "")
        | select([.systemDefaultEmail, .systemDefaultOrganizationUuid] as $s | $in | index([$s]) == null)
        | ["system", .systemDefaultEmail, .systemDefaultHome, .systemDefaultOrganizationUuid])
    | (.[2] | rtrimstr("/")) as $h
    | [.[0], .[1], $h, (.[3] // "dir:\($h)"), (if .[0] == $a then "1" else "0" end)] | @tsv' 2>/dev/null
}

# rooms: the accounts under their line now, for a worker to be placed on (place.sh), the one whose week resets first at
# the top, the selected one before another of the same time: config dir<TAB>email<TAB>organization<TAB>the check's
# line. Exit 1: none, or one account only, which `check` answers for; then nothing is asked.
cmd_rooms() {
  local rows id name home org sel tmp i=0
  rows=$(account_rows)
  [ "$(printf '%s\n' "$rows" | awk 'NF' | wc -l)" -gt 1 ] || return 1
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/hi-budget.XXXXXX") || die 'rooms: no temporary directory'
  while IFS="$(printf '\t')" read -r id name home org sel; do
    [ -d "$home" ] || continue
    i=$((i + 1))
    { ! cmd_check "$home" >"$tmp/$i.says" \
        || printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
          "$(printf '%s\n' "$ROWS" | awk -F'\t' '$1 == "seven_day" && $3 != "-" { r = $3 } END { print (r == "" ? 9999999999 : r) }')" \
          "$((1 - sel))" "$home" "$name" "$org" "$(cat "$tmp/$i.says")" >"$tmp/$i.row"; } </dev/null &
  done <<EOF
$rows
EOF
  wait
  rows=$(cat "$tmp"/*.row 2>/dev/null | sort -t "$(printf '\t')" -k1,1n -k2,2n | cut -f3-); rm -rf "${tmp:?}"
  [ -n "$rows" ] && printf '%s\n' "$rows"
}

# account_says <config dir>: what agents may still spend there, or why they stand and until when. The line only
# rises while nothing is spent, so a window over it is under it again at reset - (100 - used) × length / reserve,
# and a spent one at its reset; with both over, the later one counts.
account_says() {
  local n w u l r name res len t until=0 room='' why=''
  if ! windows "$1"; then
    case "$AH_STATE" in dead|limited) printf 'agents stand: account %s (%s)\n' "$AH_STATE" "$AH_DETAIL"; return ;; esac
    case "$(cfg on_unknown)" in hold) t='agents stand' ;; go) t='agents go on' ;; *) t='one worker goes on' ;; esac
    printf 'usage unknown (%s): %s\n' "${AH_DETAIL:-no figures}" "$t"; return
  fi
  n=$(now)
  while IFS="$(printf '\t')" read -r w u l r; do
    case "$w" in
      five_hour) name=5h; len=18000; res=$(num "$(cfg five_hour_reserve)" 15) ;;
      seven_day) name=7d; len=604800; res=$(num "$(cfg seven_day_reserve)" 15) ;;
      *) continue ;;
    esac
    if awk -v u="$u" -v l="$l" 'BEGIN { exit !(u + 0 >= l + 0) }'; then
      why="${why:+$why; }$name $(awk -v u="$u" -v l="$l" 'BEGIN { if (u >= 100) printf "%g%%, spent", u; else printf "%g%%, over the %d%% they may reach now", u, l }')"
      [ "$r" != - ] || continue
      t=$(awk -v r="$r" -v u="$u" -v len="$len" -v res="$res" 'BEGIN { x = (u < 100 && res > 0) ? (100 - u) * len / res : 0; printf "%d", r - x }')
      [ "$t" -le "$until" ] || until=$t
    else
      t=$(awk -v u="$u" -v l="$l" 'BEGIN { printf "%d", l - u }')
      if [ -z "$room" ]; then room="$t points of the $name window"; else room="$room and $t of the $name one"; fi
      [ "$r" = - ] || [ "$r" -le "$n" ] || room="$room (resets $(at "$r"))"
    fi
  done <<EOF
$(printf '%s\n' "$ROWS" | lines)
EOF
  if [ -z "$why" ]; then printf 'agents may spend %s\n' "$room"
  elif [ "$until" -gt "$n" ]; then printf 'agents stand until %s: %s\n' "$(at "$until")" "$why"
  else printf 'agents stand: %s\n' "$why"; fi
}

# accounts: every account of Orca's, and the sign-in outside it unless it is one of them; asked side by side, since
# one whose endpoint gives nothing costs a small turn. Without Orca, this session's own.
cmd_accounts() {
  local rows id name home tmp i=0
  rows=$(account_rows | awk -F'\t' -v OFS='\t' '{ print $1, $2 ($5 == 1 ? " (selected)" : ""), $3 }')
  [ -n "$rows" ] || rows=$(printf '%s\t%s\t%s' own "$(dir_of '')" "$(dir_of '')")
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/hi-budget.XXXXXX") || die 'accounts: no temporary directory'
  while IFS="$(printf '\t')" read -r id name home; do
    [ -n "$id" ] && [ -d "$home" ] || continue
    i=$((i + 1))
    { printf '%s: %s\n' "$name" "$(account_says "$home")" >"$tmp/$(printf '%03d' "$i")"; } </dev/null &
  done <<EOF
$rows
EOF
  wait
  cat "$tmp"/* 2>/dev/null; rm -rf "$tmp"
  ! opened || cmd_opened
}

sub=${1:-}; [ $# -gt 0 ] && shift
case "$sub" in
  check) cmd_check "$@" ;;
  show) cmd_show "$@" ;;
  accounts) cmd_accounts ;;
  rooms) cmd_rooms ;;
  open) cmd_open "$@" ;;
  close) cmd_close ;;
  opened) cmd_opened ;;
  *) die 'usage: budget.sh check|show [<config dir>] | accounts | rooms | open <end> [--week] | close | opened' ;;
esac
