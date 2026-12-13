#!/usr/bin/env bash
# rise-check.sh — when the watch last ran the rise check, and the two facts that reach the person
# as a desktop notification (hi/reference/register.md, Rise; the domain model's Status line and
# Urgent notification).
#
#   rise-check.sh stamp <stale-after-seconds>   the rise check ran now: the watch calls it on every
#                                               look, once `register.sh rises` answered
#   rise-check.sh status                        one segment for the person's status line: the
#                                               stamp's age (4m, 2h, 3d), dim, or red once older
#                                               than its stale-after; nothing when no watch ever
#                                               stamped on this box. A stamp gone stale notifies
#                                               once (the checker stale), whichever session's
#                                               status line sees it first
#   rise-check.sh notify <title> <body>         a desktop notification: notify-send, else
#                                               osascript; nothing (exit 1) when neither is there.
#                                               HI_NOTIFY, a command given the title and the body,
#                                               stands in for both
#
# Claude Code reruns the status line after every message in every session, so `status` starts no
# process on its steady path: bash builtins only (bash 4.2+ reads the clock without `date`; 3.2
# runs one), an exec only to notify. The stamp is two lines, the epoch of the check and the
# seconds after which it counts as stale; the watch writes the second from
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
  case "${1:-}" in ''|*[!0-9]*) echo 'usage: rise-check.sh stamp <stale-after-seconds>' >&2; exit 2 ;; esac
  local t
  mkdir -p "$DIR" || exit 1
  t="$STAMP.$$"
  now
  printf '%s\n%s\n' "$NOW" "$1" >"$t" && mv -f "$t" "$STAMP"
}

# 4m, 2h, 3d: the age in its largest whole unit.
human() {
  if [ "$1" -lt 3600 ]; then printf '%sm' $(( $1 / 60 ))
  elif [ "$1" -lt 86400 ]; then printf '%sh' $(( $1 / 3600 ))
  else printf '%sd' $(( $1 / 86400 )); fi
}

cmd_status() {
  local at='' after='' age m f
  [ -f "$STAMP" ] || return 0
  { read -r at; read -r after; } 2>/dev/null <"$STAMP"
  case "$at" in ''|*[!0-9]*) return 0 ;; esac
  case "$after" in ''|*[!0-9]*) after=1800 ;; esac
  now
  age=$(( NOW - at )); [ "$age" -ge 0 ] || age=0
  if [ "$age" -le "$after" ]; then
    printf '\033[2m👁 %s\033[0m' "$(human "$age")"
    return 0
  fi
  printf '\033[0;31m👁 %s\033[0m' "$(human "$age")"
  m="$STAMP.told-$at"
  [ -e "$m" ] && return 0
  ( set -C; : >"$m" ) 2>/dev/null || return 0
  for f in "$STAMP".told-*; do [ "$f" = "$m" ] || rm -f "$f"; done
  ( cmd_notify 'highness: the rise check is stale' \
      "The hi-crew watch last ran the rise check $(human "$age") ago: is its Orca automation alive?" \
      >/dev/null 2>&1 </dev/null & ) >/dev/null 2>&1
  return 0
}

case "${1:-}" in
  stamp) shift; cmd_stamp "$@" ;;
  status) shift; cmd_status ;;
  notify) shift; cmd_notify "$@" ;;
  *) echo 'usage: rise-check.sh stamp <stale-after-seconds> | status | notify <title> <body>' >&2; exit 2 ;;
esac
