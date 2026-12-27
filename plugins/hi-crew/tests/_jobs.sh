#!/usr/bin/env bash
# _jobs.sh — the shared start of the tests of lib/jobs-look.sh (highness#603): a queue with a job j, a fake tracker, a
# fake usage answer, a clock moved by hand. No network.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
L="$HERE/../lib"; JS="$L/jobs.sh"; R="$L/register.sh"; C="$L/crew.sh"
T=$(mktemp -d); T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export LC_ALL=C TZ=UTC HIGHNESS_CONFIG="$T/user.json" HIGHNESS_STATE="$T/state" XDG_CONFIG_HOME="$T/xdg" HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/live.json" \
  HI_ACCOUNT="$T/acct" HI_JOBS_FOREGROUND=1 HI_JOBS_LIMIT=60 HI_TRACKER_SH="$T/tracker" FAKE="$T" ORCA_CLI_COMMAND="$T/none" HI_CLAUDE_DIRS="$T/none"
unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR HI_NOW HIGHNESS_NOW
mkdir -p "$T/acct" "$T/proj"; git init -q "$T/proj"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# The tracker: each call a line in $T/calls, a created ticket's body in $T/body. `refuse` there: it takes nothing.
cat >"$T/tracker" <<'SH'
case " $* " in
  *" create "*) echo "$*" >>"$FAKE/calls"; [ ! -e "$FAKE/refuse" ] || { [ ! -e "$FAKE/lost" ] || { s="$*"; printf "%s\n" "${s##* -- }"; } >"$FAKE/made"; echo 'tracker: no such label' >&2; exit 5; }; cat >"$FAKE/body"; echo "r-$(grep -c ' create ' "$FAKE/calls") https://github.com/o/r/issues/$(grep -c ' create ' "$FAKE/calls")" ;;
  *" search --filed "*) exit 3 ;;
  *" search "*) [ ! -e "$FAKE/made" ] || jq -Rc '{key: "r-9", url: "https://github.com/o/r/issues/9", title: .}' "$FAKE/made" ;;
  *" read "*) echo "$*" >"$FAKE/read"; if [ -e "$FAKE/closed" ]; then echo '{"closed":true}'; else echo '{"closed":false}'; fi ;;
  *) echo "$*" >>"$FAKE/calls"; cat >"$FAKE/said" ;;
esac
SH
B=2000000000 H=3600 D=86400   # 03:33 UTC
at() { HI_NOW=$(jq -n --argjson b "$B" --argjson x "$1" '$b + $x | floor'); HIGHNESS_NOW=$(jq -nr --argjson t "$HI_NOW" '$t | todate'); export HI_NOW HIGHNESS_NOW; }
live() { jq -nc --argjson p "$1" --argjson n "$HI_NOW" '($n + 18000 | todate | sub("Z$"; ".2+00:00")) as $r | {five_hour: {utilization: $p, resets_at: $r}, seven_day: {utilization: 10, resets_at: ($n + 500000 | todate | sub("Z$"; ".2+00:00"))}, extra_usage: {is_enabled: false}}' >"$T/live.json"; }
fresh() { rm -rf "$T/state" "$T/acct/highness-hold" "$T"/{calls,body,said,refuse,lost,made,read,closed,result,ran,count,stopped}; : >"$T/calls"; echo '{"crew":{"inbox":true,"jobs":{}}}' >"$HIGHNESS_CONFIG"; at 0; }
USE=10
tick() { live "$USE"; bash "$JS" tick >/dev/null 2>&1; }
day() { at "$1"; tick; }                                  # <seconds from B>
up() { at $(($1 - 3 * H)); tick; day "$1"; }              # the machine was up for the hours before
add() { bash "$JS" add "$1" "$(printf '%s' "$2" | jq -c --arg d "$T/proj" '. + {dir: $d}')" >/dev/null 2>&1; }
state() { bash "$JS" list | awk -F'\t' -v n="$1" '$1 == n { print $2 }'; }
runs() { grep -c . "$T/ran" 2>/dev/null || :; }
filed() { grep -c ' create ' "$T/calls"; }
box() { (cd "$T/proj" && bash "$C" inbox "$@" 2>&1); }
waits() { cat "$T/state/jobs/asks"/*.json 2>/dev/null | jq -rs --arg c "$1" '[.[] | select(.cause == $c and .closed == null) | .job] | join(" ")'; }
idof() { cat "$T/state/jobs/asks"/*.json | jq -r --arg c "$1" 'select(.cause == $c) | .id'; }
risen() { bash "$R" rises | jq -r 'select(.at == "person" and .kind == "recurring-job") | "\(.id):\(.why | join("+"))"' | tr '\n' ' '; }
echo_now='printf %s "$HI_NOW"'
RUN='"run":"echo x >>\"$FAKE/ran\"; [ ! -e \"$FAKE/good\" ] || printf %s \"$HI_NOW\" >\"$FAKE/result\"; exit \"$(cat \"$FAKE/rc\" 2>/dev/null || echo 0)\""'
CHK='"check":"cat \"$FAKE/result\" 2>/dev/null || :"'
REP='"repair":{"repo":"o/r","labels":["fix","auto"]}'
