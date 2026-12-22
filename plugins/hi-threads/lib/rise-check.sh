#!/usr/bin/env bash
# rise-check.sh — when the watch last ran the rise check, and the two facts that reach the person
# as a desktop notification (hi-crew/reference/register.md, Rise; the domain model's Status line and
# Urgent notification).
#
#   rise-check.sh stamp <stale-after-seconds> [<crew.sh>]
#                                               the rise check ran now: the watch calls it on every
#                                               look, once `register.sh rises` answered, with the
#                                               crew.sh that runs it
#   rise-check.sh status                        one segment for the person's status line: the
#                                               stamp's age (4m, 2h, 3d), dim, or red once older
#                                               than its stale-after; nothing when no watch ever
#                                               stamped on this box. A stamp gone stale notifies
#                                               once (the checker stale), whichever session's
#                                               status line sees it first; the notice gives the
#                                               command that reinstalls the watch, and names its
#                                               crew.sh when that file is gone
#   rise-check.sh slots <stale-after-seconds> <busy> <max> <jobs>
#                                               the parallel work now (highness#311): the watch
#                                               calls it at the end of every look with the busy
#                                               worker slots, their max and the recurring jobs
#                                               running; `status` then adds ⚙️ 2/3 (+1 while a job
#                                               runs) after the age, dim, and drops it once the
#                                               stamp is older than its stale-after: an old count
#                                               is not shown as a live one
#   rise-check.sh notify <title> <body>         a desktop notification: notify-send, else
#                                               osascript; nothing (exit 1) when neither is there.
#                                               HI_NOTIFY, a command given the title and the body,
#                                               stands in for both
#
# Claude Code reruns the status line after every message in every session, so `status` starts no
# process on its steady path: bash builtins only (bash 4.2+ reads the clock without `date`; 3.2
# runs one), an exec only to notify. The stamp is three lines: the epoch of the check, the
# seconds after which it counts as stale, and the crew.sh that ran it (an older highness wrote the
# first two, and reads only them); the watch writes the second from
# crew.rise_check.stale_min (default 30, three looks of the default 10-minute watch: a watch
# installed on another cron wants it set). A stamp told stale leaves `rise-check.told-<epoch>`
# beside it, created exclusively, so two sessions racing tell it once; the next stamp is a new
# occurrence.
#
# HI_NOW (epoch seconds) stands in for the clock. State: the crew dir,
# ${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/crew
set -u

DIR="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/crew"
STAMP="$DIR/rise-check"
SLOTS="$DIR/slots"

# The clock into NOW, without a fork where bash can: HI_NOW, bash 5's EPOCHSECONDS, bash 4.2's
# printf %(%s)T, else `date` (bash 3.2, macOS's own).
now() {
  NOW=''
  if [ -n "${HI_NOW:-}" ]; then NOW=$HI_NOW
  elif [ -n "${EPOCHSECONDS:-}" ]; then NOW=$EPOCHSECONDS
  elif ! printf -v NOW '%(%s)T' -1 2>/dev/null || [ -z "$NOW" ]; then NOW=$(date +%s); fi
}

cmd_notify() {
  [ $# -eq 2 ] || { echo 'usage: rise-check.sh notify <title> <body>' >&2; exit 2; }
  if [ -n "${HI_NOTIFY:-}" ]; then "$HI_NOTIFY" "$1" "$2"
  elif command -v notify-send >/dev/null 2>&1; then notify-send -a highness "$1" "$2"
  elif command -v osascript >/dev/null 2>&1; then
    osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' \
      -e 'end run' "$1" "$2" >/dev/null
  else return 1; fi
}

cmd_stamp() {
  case "${1:-}" in ''|*[!0-9]*) echo 'usage: rise-check.sh stamp <stale-after-seconds> [<crew.sh>]' >&2; exit 2 ;; esac
  local t
  mkdir -p "$DIR" || exit 1
  t="$STAMP.$$"
  now
  printf '%s\n%s\n%s\n' "$NOW" "$1" "${2:-}" >"$t" && mv -f "$t" "$STAMP"
}

# The slots stamp is three lines: the epoch, the stale-after, then "busy max jobs".
cmd_slots() {
  local a
  [ $# -eq 4 ] || { echo 'usage: rise-check.sh slots <stale-after-seconds> <busy> <max> <jobs>' >&2; exit 2; }
  for a in "$@"; do case "$a" in ''|*[!0-9]*) echo 'rise-check.sh slots: numbers only' >&2; exit 2 ;; esac; done
  mkdir -p "$DIR" || exit 1
  now
  printf '%s\n%s\n%s %s %s\n' "$NOW" "$1" "$2" "$3" "$4" >"$SLOTS.$$" && mv -f "$SLOTS.$$" "$SLOTS"
}

# The ⚙️ segment into SEG, empty unless the slots stamp is whole and within its stale-after. NOW
# is read already.
slots_seg() {
  local at='' after='' busy='' max='' jobs='' age
  SEG=''
  [ -f "$SLOTS" ] || return 0
  { read -r at; read -r after; read -r busy max jobs; } 2>/dev/null <"$SLOTS"
  for age in "$at" "$after" "$busy" "$max" "$jobs"; do case "$age" in ''|*[!0-9]*) return 0 ;; esac; done
  age=$(( NOW - at )); [ "$age" -ge 0 ] || age=0
  [ "$age" -le "$after" ] || return 0
  SEG="⚙️ $busy/$max"
  [ "$jobs" -eq 0 ] || SEG="$SEG+$jobs"
}

# 4m, 2h, 3d: the age in its largest whole unit.
human() {
  if [ "$1" -lt 3600 ]; then printf '%sm' $(( $1 / 60 ))
  elif [ "$1" -lt 86400 ]; then printf '%sh' $(( $1 / 3600 ))
  else printf '%sd' $(( $1 / 86400 )); fi
}

cmd_status() {
  local at='' after='' by='' why age m f SEG NOW
  # No stamp of either kind (no watch on this box): nothing, before the clock (bash 3.2 forks it).
  [ -f "$STAMP" ] || [ -f "$SLOTS" ] || return 0
  now
  slots_seg
  if [ -f "$STAMP" ]; then { read -r at; read -r after; IFS= read -r by; } 2>/dev/null <"$STAMP"; fi
  case "$at" in ''|*[!0-9]*)
    # No rise stamp (or a broken one): the slots alone, when the watch stamped them.
    [ -z "$SEG" ] || printf '\033[2m%s\033[0m' "$SEG"
    return 0 ;;
  esac
  case "$after" in ''|*[!0-9]*) after=1800 ;; esac
  age=$(( NOW - at )); [ "$age" -ge 0 ] || age=0
  [ -z "$SEG" ] || SEG=" $SEG"
  if [ "$age" -le "$after" ]; then
    printf '\033[2m👁  %s%s\033[0m' "$(human "$age")" "$SEG"
    return 0
  fi
  printf '\033[0;31m👁  %s\033[0m' "$(human "$age")"
  [ -z "$SEG" ] || printf '\033[2m%s\033[0m' "$SEG"
  m="$STAMP.told-$at"
  [ -e "$m" ] && return 0
  ( set -C; : >"$m" ) 2>/dev/null || return 0
  for f in "$STAMP".told-*; do [ "$f" = "$m" ] || rm -f "$f"; done
  why='is its Orca automation alive?'
  [ -z "$by" ] || [ -f "$by" ] || why="$by is gone."
  ( cmd_notify 'highness: the rise check is stale' \
      "The hi-crew watch last ran the rise check $(human "$age") ago: $why To reinstall it: bash \"$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/crew.sh\" watch-install" \
      >/dev/null 2>&1 </dev/null & ) >/dev/null 2>&1
  return 0
}

case "${1:-}" in
  stamp) shift; cmd_stamp "$@" ;;
  slots) shift; cmd_slots "$@" ;;
  status) shift; cmd_status ;;
  notify) shift; cmd_notify "$@" ;;
  *) echo 'usage: rise-check.sh stamp <stale-after-seconds> [<crew.sh>] | slots <stale-after-seconds> <busy> <max> <jobs> | status | notify <title> <body>' >&2; exit 2 ;;
esac
