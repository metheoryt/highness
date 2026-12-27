#!/usr/bin/env bash
# tests/run.sh and tests/slot.pl (highness#634): every run on a machine takes its slots from one pool; a
# killed run's tests end with it, its slots are free at once, and a neighbour's run goes on. On a copy of
# the runner with toy test files and a pool of its own, so nothing here waits for the real one.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
command -v perl >/dev/null || { echo '  skip: no perl'; exit 0; }
unset HI_RUN_ONLY HI_RUN_PID HI_RUN_OUT HI_RUN_BASE HI_RUN_WATCH HI_RUN_JOBS HI_RUN_PATHS HI_RUN_SLOTS
T=$(mktemp -d); T=$(cd "$T" && pwd -P)
# Whatever a failed case left: only processes this file started, by their ids.
trap 'for p in $(cat "$T"/pids/* 2>/dev/null); do kill -9 "$p" 2>/dev/null; done; rm -rf "$T"' EXIT
export T HI_RUN_POOL="$T/pool" HI_RUN_SLOTS=3
mkdir "$T/pids" "$T/in"

# until_ <command>...: wait for it, up to 60 s, far past what it takes on a loaded box.
until_() { local i=0; until "$@" >/dev/null 2>&1; do i=$((i + 1)); [ "$i" -lt 600 ] || return 1; sleep 0.1; done; }
# suite <dir> <n> <body>: a tree with the runner and n test files of that body.
suite() {
  local i=1; mkdir -p "$T/$1/tests"; cp "$HERE/run.sh" "$HERE/slot.pl" "$T/$1/tests/"
  while [ "$i" -le "$2" ]; do printf '%s\n' "$3" >"$T/$1/tests/t${i}_test.sh"; i=$((i + 1)); done
}
run() { bash "$T/$1/tests/run.sh" </dev/null >"$T/$1.out" 2>&1; }
# free: how many slots nobody holds, asked of the kernel.
free() { perl -MFcntl=:flock -e 'my $n = 0; for (@ARGV) { open my $f, ">>", $_ or die; $n++ if flock $f, LOCK_EX | LOCK_NB } print $n' "$T"/pool/slot-*; }
all_free() { [ "$(free)" = 3 ]; }
n_in() { ls "$T/in" | wc -l | tr -d ' '; }
is_in() { [ "$(n_in)" -ge "$1" ]; }
alive() { local p; for p in $(cat "$T"/pids/* 2>/dev/null); do ! kill -0 "$p" 2>/dev/null || echo "$p"; done; }

echo '--- two runs at once'
# Each file notes how many are at work with it, over a moment, then leaves. The first ones stay until
# the pool has been full once, so a loaded box that starts them slowly changes nothing.
busy=': >"$T/in/$$"; i=0; while [ ! -e "$T/full" ] && [ $i -lt 300 ]; do [ "$(ls "$T/in" | wc -l)" -lt 3 ] || : >"$T/full"; sleep 0.1; i=$((i + 1)); done
sleep 0.3; ls "$T/in" | wc -l >>"$T/seen"; rm "$T/in/$$"; ps -o ni= -p $$ >>"$T/nice"'
suite a 8 "$busy"; suite b 8 "$busy"
run a & a=$!; run b & b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?
check 'both pass' "$ra $rb" '0 0'
check 'every file ran, in both' "$(grep -h '^All ' "$T/a.out" "$T/b.out" | cut -d' ' -f1-5 | tr '\n' '|')" 'All 8 test files passed|All 8 test files passed|'
check 'never more at once than the pool has, and all of it used' "$(sort -n "$T/seen" | tail -1 | tr -d ' ')" 3
check 'at low priority' "$(sort -u "$T/nice" | tr -d ' ')" 19
check 'and every slot is free after' "$(free)" 3

echo '--- a file that fails, and one that leaves a process behind'
suite c 2 'true'; echo 'sleep 600 & echo $! >"$T/pids/left"; exit 3' >"$T/c/tests/t1_test.sh"
run c; check 'the run fails and names it' "$? $(grep -c 'failed under.*tests/t1_test.sh$' "$T/c.out")" '1 1'
check 'what a test left behind holds no slot' "$(free)" 3
kill -9 "$(cat "$T/pids/left")"; rm "$T/pids/left"

# A test that stays: it, its child, and a grandchild whose own parent is gone.
stay='echo $$ >"$T/pids/$$"; sleep 600 & echo $! >>"$T/pids/$$"; (sleep 600 & echo $! >>"$T/pids/$$"); : >"$T/in/$$"; wait'
for how in run group term bash; do
  echo "--- a run killed: $how"
  suite "k-$how" 6 "$stay"; suite "n-$how" 4 'echo $$ >>"$T/ran"; sleep 0.2'
  rm -f "$T/ran" "$T"/in/* "$T"/pids/*
  # A group of its own for the run, as a terminal or an agent's tool gives it. bash: the outer process
  # of a --bash run, which starts the one that runs the files.
  set --; [ "$how" != bash ] || set -- --bash "$BASH"
  set -m; bash "$T/k-$how/tests/run.sh" ${1+"$@"} </dev/null >"$T/k-$how.out" 2>&1 & k=$!; set +m
  until_ is_in 3
  check 'the pool is full' "$(free)" 0
  run "n-$how" & n=$!
  until_ grep -q '^run ' "$T/n-$how.out"
  check 'a neighbour waits' "$(cat "$T/ran" 2>/dev/null)" ''
  check 'it names the process to end' "$(sed -n 's/^run \([0-9]*\),.*/\1/p' "$T/k-$how.out")" "$k"
  case "$how" in group) kill -9 -- "-$k" ;; term) kill "$k" ;; *) kill -9 "$k" ;; esac
  wait "$k" 2>/dev/null
  wait "$n"; check 'the neighbour then runs, and passes' "$? $(wc -l <"$T/ran" | tr -d ' ')" '0 4'
  until_ all_free; check 'no slot stays taken' "$(free)" 3
  check 'its tests ended with it, and all they started' "$(alive)" ''
  check 'and it started no other file' "$(n_in)" 3
  rm -f "$T"/pids/*
done

echo '--- a part of the files (--only)'
suite o 4 'echo "$(basename "$0")" >>"$T/only"'; cp "$T/o/tests/t1_test.sh" "$T/o/tests/versions_test.sh"
part() { rm -f "$T/only"; bash "$T/o/tests/run.sh" "$@" </dev/null >"$T/o.out" 2>&1; echo "$? $(sort "$T/only" 2>/dev/null | tr '\n' ' ')"; }
check 'the named ones run, and those that always do' "$(part --only 't2 t4')" '0 t2_test.sh t4_test.sh versions_test.sh '
check 'the closing line says it was a part' "$(grep -c '^3 of 5 test files ran (--only "t2 t4") and passed' "$T/o.out") $(grep -c '^All ' "$T/o.out")" '1 0'
check 'under a named bash too' "$(part --only t2 --bash "$BASH")" '0 t2_test.sh versions_test.sh '
check 'a word that fits no file runs nothing' "$(part --only 't2 nosuch') $(grep -c '"nosuch"' "$T/o.out")" '2  1'
check 'no word runs nothing' "$(part --only ' ')" '2 '
echo 'exit 1' >"$T/o/tests/t3_test.sh"
check 'a named file that fails fails the run' "$(part --only t3) $(grep -c 'failed under.*t3_test.sh$' "$T/o.out")" '1 versions_test.sh  1'

echo '--- no perl: no pool, and it says so'
mkdir "$T/bin"; for t in bash cat sed awk tr cut sort head tail mktemp rm rmdir mkdir ln dirname basename getconf git cksum diff xargs nice sleep id jq ps ls wc; do
  p=$(command -v "$t") && ln -s "$p" "$T/bin/$t"; done
suite p 2 'true'
PATH="$T/bin" bash "$T/p/tests/run.sh" </dev/null >"$T/p.out" 2>&1
check 'the files run all the same' "$? $(grep -c 'not shared with other runs: no perl' "$T/p.out")" '0 1'

exit "$fail"
