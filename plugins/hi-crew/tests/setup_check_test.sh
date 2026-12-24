#!/usr/bin/env bash
# lib/setup-check.sh (highness#515): what the pulse shows of the setup and what a session start says
# of it. A fault is told once and only by an attended session, a no holds until the cause changes, the
# hook measures nothing itself, and an update under an open session is said.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
PLUGINS=$(cd "$HERE/../.." && pwd -P)
export HIGHNESS_CONFIG="$SANDBOX/user.json" HIGHNESS_STATE="$SANDBOX/state" ROWS="$SANDBOX/rows" CALLS="$SANDBOX/calls"
unset CLAUDE_CODE_ENTRYPOINT
command -v jq >/dev/null || { skip 'no jq'; assert_summary; exit 0; }
echo '{}' >"$HIGHNESS_CONFIG"

# Two plugins as a marketplace install has them, with a setup.sh that prints $ROWS.
CFG="$SANDBOX/cfg"; CACHE="$CFG/plugins/cache/highness"; INST="$CFG/plugins/installed_plugins.json"
place() { # <plugin> <version>
  local d="$CACHE/$1/$2"; mkdir -p "$d/.claude-plugin"; cp -R "$PLUGINS/$1/lib" "$d/"
  printf '{\n  "name": "%s",\n  "version": "%s"\n}\n' "$1" "$2" >"$d/.claude-plugin/plugin.json"
  printf '#!/bin/sh\necho x >>"$CALLS"\ncat "$ROWS"\n' >"$d/lib/setup.sh"
}
installed() { # <version>: what Claude Code records for both
  jq -n --arg c "$CACHE" --arg v "$1" '{version: 2, plugins: ([("hi", "hi-crew") | {key: "\(.)@highness", value: [{scope: "user", installPath: "\($c)/\(.)/\($v)", version: $v}]}] | from_entries)}' >"$INST"
}
place hi 0.1.9; place hi-crew 0.1.9; installed 0.1.9
K="$CACHE/hi-crew/0.1.9/lib/setup-check.sh" H="$CACHE/hi/0.1.9/lib/setup-check.sh"
R="$SANDBOX/repo" R2="$SANDBOX/repo2"; for d in "$R" "$R2"; do mkdir -p "$d"; git -C "$d" init -q; done
rows() { printf '%s\t%s\t%s\t%s\n' "$@" >"$ROWS"; }
k() { (cd "${AT:-$R}" && bash "$K" "$@"); }
hook() { # [<session>] [<source>]: the raw answer of hi-crew's hook
  printf '{"hook_event_name":"SessionStart","session_id":"%s","cwd":"%s","source":"%s"}' "${1:-$(mktemp -u s-XXXXXXXX)}" "${AT:-$R}" "${2:-startup}" | (cd / && bash "${COPY:-$K}" hook)
}
said() { hook "$@" | jq -r '.hookSpecificOutput.additionalContext // empty'; }
settle() { local i=0; while [ "$i" -lt 600 ] && { [ -z "$(ls "$HIGHNESS_STATE"/setup/results/*.tsv 2>/dev/null)" ] || ls -d "$HIGHNESS_STATE"/setup/lock-* >/dev/null 2>&1; }; do sleep 0.1; i=$((i + 1)); done; }
OLD='it stops if the Claude config dir it was installed from is removed (installed by an older highness)'

# --- sorting: every state setup.sh and crew.sh can print ------------------------------------
class() { rows "$1" "$2" "$3" d; k rows --all | cut -f1; }
while read -r want sec name states; do
  for s in $(printf '%s' "$states" | tr '|' ' '); do assert_eq "$name $s: $want" "$want" "$(class "$sec" "$name" "$s")"; done
done <<'T'
breaks machine jq missing
breaks machine orca outdated
advice machine orca unavailable|degraded
advice machine account-switch restarts
breaks machine plugin:hi-guard double
advice machine plugin:hi-guard off
fine machine plugin:hi-space off|on
advice machine profile:/a gaps
advice machine gone:/a gone
advice machine pins:/a stale
advice machine drift:/a drift
fine machine hi-crew off|ok
advice machine hi-crew unknown
advice machine session-state old
advice machine orca-skill missing
breaks machine watch stale|disabled
advice machine watch missing
unchecked machine watch unknown
unchecked machine plugins unknown
advice machine board missing
fine machine launcher missing|stale|ok
advice machine launcher foreign
fine person config none|ok
breaks person config invalid
advice person crew.agent unset
fine person crew.agent set|default
fine person crew.effort unset
breaks person crew.effort wrong
breaks person crew.model wrong
breaks person crew.small wrong
fine person crew.small set
advice person preferences missing
breaks person tracker rejected|config
advice person tracker no-token
unchecked person tracker error
advice person session.language unset
advice person umbrella unnamed
advice person job:sweep missing
fine person job:sweep on|declined
fine person overlay none|n/a|team-file
advice repo orca-project missing
advice repo orca-setup UNWIRED|TWICE|SHADOWED|CONFLICT|ABSENT
fine repo orca-setup WIRED|LEGACY
fine repo mode local|commit
fine repo delegate none|both
advice machine a-row-added-later broken
T
rows machine orca ok v machine orchestration off 'no answer'
assert_eq "orchestration off, Orca up: breaks" breaks "$(k rows | cut -f1)"
rows machine orca unavailable v machine orchestration off 'no answer'
assert_contains "orchestration off, Orca closed: not checked" "$(k rows)" 'unchecked	machine	orchestration'
rows machine plugin:hi-crew on v machine hi-crew-user gaps 'not enabled in: /b'
assert_eq "hi-crew on here, off at user scope elsewhere: breaks" breaks "$(k rows | cut -f1)"
rows machine plugin:hi-crew off v machine hi-crew-user gaps 'not enabled in: /b'
assert_not_contains "a person without hi-crew has no hi-crew fault" "$(k rows)" hi-crew-user
rows machine watch ok fine
assert_eq "nothing to do: nothing printed" '' "$(k rows)"

# --- the hook: reads the last result, measures nothing itself --------------------------------
rm -rf "$HIGHNESS_STATE"; rows machine watch stale "$OLD" machine board missing 'Review queue'
# Order, not seconds, so a loaded box changes nothing: the check still runs, held at a gate, when the hook
# returns. A hook that waits for it sits there until the check gives up, and finds that mark.
printf '#!/bin/sh\necho x >>"$CALLS"\ni=0; until [ -e "$CALLS.gate" ] || [ $i -ge 600 ]; do sleep 0.1; i=$((i + 1)); done\n[ -e "$CALLS.gate" ] || : >"$CALLS.gave-up"\ncat "$ROWS"\n' >"$CACHE/hi-crew/0.1.9/lib/setup.sh"
assert_eq "no result yet: nothing said" '' "$(said)"
assert_eq "and it does not wait for the check" '' "$(ls "$CALLS.gave-up" 2>/dev/null)"; : >"$CALLS.gate"
settle
printf '#!/bin/sh\necho x >>"$CALLS"\ncat "$ROWS"\n' >"$CACHE/hi-crew/0.1.9/lib/setup.sh"
: >"$CALLS"; txt=$(said)
assert_contains "the next start tells the fault" "$txt" "- watch stale: $OLD"
assert_not_contains "a recommendation stays in the pulse" "$txt" 'Review queue'
assert_contains "a worker says nothing" "$txt" 'a worker that another agent started, say and run nothing'
assert_contains "where the fix is" "$txt" "$CACHE/hi-crew/0.1.9/lib/setup-rows.md"
assert_contains "checked again before it is said" "$txt" "setup-check.sh' rows"
sleep 0.3; assert_eq "a fresh result: no check started" '' "$(cat "$CALLS")"
assert_eq "a headless session hears nothing" '' "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli hook)"
assert_eq "after a compaction: not said" '' "$(said s1 compact)"
assert_eq "two plugins, one session: said once" 1 "$({ COPY="$H" hook one; hook one; } | grep -c additionalContext)"
assert_contains "the hook marks nothing itself" "$(said)" '- watch stale'
assert_contains "marking it hands the line back to be said" "$(k seen watch)" "- watch stale: $OLD"
assert_eq "marked already: nothing to say" '' "$(k seen watch)"
assert_eq "told once: no later session says it" '' "$(said)"
assert_contains "the pulse still shows it" "$(k rows)" 'breaks	machine	watch	stale'
rows machine watch stale 'its script /x/crew.sh is gone'; k rows >/dev/null
assert_contains "a new cause is told" "$(said)" 'is gone'
k seen >/dev/null; assert_eq "seen with no name: all of them" '' "$(said)"

# An old result, or one of another version, still speaks while a new check runs.
f=$(ls "$HIGHNESS_STATE"/setup/results/*.tsv); rm -f "$HIGHNESS_STATE/setup/seen.tsv"
for head in '#	0.1.9	1000' "#	0.1.8	$(date +%s)"; do
  { printf '%s\n' "$head"; sed 1d "$f"; } >"$f.n"; mv "$f.n" "$f"; : >"$CALLS"
  assert_contains "result '$head': still said" "$(said)" 'is gone'
  i=0; while [ ! -s "$CALLS" ] && [ "$i" -lt 600 ]; do sleep 0.1; i=$((i + 1)); done; settle
  assert_eq "and a check started" x "$(cat "$CALLS")"
done
# No jq is a fault too, so the hook needs none.
rows machine jq missing 'needed'; k rows >/dev/null
NOJQ="$SANDBOX/nojq"; mkdir -p "$NOJQ"
for t in bash cat sed awk tr cksum git date mkdir find rmdir basename dirname nohup sort tail head mktemp mv rm wc sleep; do ln -s "$(command -v "$t")" "$NOJQ/$t"; done
out=$(printf '{"session_id":"nj","cwd":"%s","source":"startup"}' "$R" | (cd / && PATH="$NOJQ" "$NOJQ/bash" "$K" hook))
assert_contains "without jq: said" "$(printf '%s' "$out" | jq -r .hookSpecificOutput.additionalContext)" 'jq missing'
rows person crew.effort wrong 'EVIL TEXT' person tracker config 'EVIL TEXT'; k rows >/dev/null
assert_contains "a person row: the row and its state" "$(said)" '- crew.effort wrong'
assert_not_contains "nothing of a repo file's own words" "$(said)$(k seen)" 'EVIL TEXT'
rows machine watch stale 'a "quoted" \ path	tab'; k rows >/dev/null
assert_contains "any detail is valid JSON" "$(said)" 'a "quoted" \ path'

# --- a no ------------------------------------------------------------------------------------
rm -rf "$HIGHNESS_STATE"; rows machine watch stale "$OLD"; k rows >/dev/null; k decline watch >/dev/null
assert_eq "a no: the pulse has it as declined" declined "$(k rows | cut -f1)"
assert_eq "a no: a session start says nothing" '' "$(said)"
assert_eq "a no holds in another repo" declined "$(AT=$R2 k rows | cut -f1)"
rows machine watch disabled 'turned off'; assert_eq "a new cause asks again" breaks "$(k rows | cut -f1)"
rows machine drift:/f drift 'hi@highness: /p (x) at 0.1.7 abc1234 (project) vs 0.1.9 (user)'; k rows >/dev/null; k decline drift:/f >/dev/null
rows machine drift:/f drift 'hi@highness: /p (x) at 0.1.7 abc1234 (project) vs 0.1.10 def5678 (user)'
assert_eq "a release is no new cause" declined "$(k rows | cut -f1)"
rows machine drift:/f drift 'hi@highness: /other at 0.1.7 (project) vs 0.1.9 (user)'
assert_eq "another project's drift is" advice "$(k rows | cut -f1)"
rows repo orca-setup UNWIRED 'nothing runs'; k rows >/dev/null; k decline orca-setup >/dev/null
assert_eq "a repo row's no holds there" declined "$(k rows | cut -f1)"
assert_eq "and not in another repo" advice "$(AT=$R2 k rows | cut -f1)"
rows person crew.model unset d person job:sweep missing d person umbrella unnamed d; k rows >/dev/null
for n in crew.model job:sweep umbrella; do
  k decline "$n" >/dev/null 2>&1; assert_status "$n has its own place for a no: refused" 2 $?
done
k decline nothing-here >/dev/null 2>&1; assert_status "a row the last check does not have: refused" 1 $?

# --- the plugins updated under an open session --------------------------------------------------
changed() { printf '{"session_id":"%s","file_path":"%s"}' "${1:-u}" "$INST" | bash "${COPY:-$K}" changed; }
rows machine watch ok d; k rows >/dev/null
assert_eq "the start has Claude Code watch the installs" "$INST" "$(hook | jq -r '.hookSpecificOutput.watchPaths[0]')"
assert_eq "written with no update: nothing" '' "$(changed)"
place hi-crew 0.1.10; place hi 0.1.10; installed 0.1.10
out=$(changed u | jq -r .systemMessage)
assert_contains "updated: the person is told both versions" "$out" 'updated to 0.1.10; this tab still runs 0.1.9'
assert_contains "and what to do" "$out" '/reload-plugins'
assert_eq "once a session, whichever plugin speaks" '' "$(COPY="$H" changed u)"
assert_contains "said again after /clear, by the old copy" "$(hook u clear | jq -r .systemMessage)" 'still runs 0.1.9'
assert_eq "the new copy says nothing" null "$(COPY="$CACHE/hi-crew/0.1.10/lib/setup-check.sh" hook v | jq -r .systemMessage)"
assert_contains "the pulse shows it" "$(k rows)" 'updated	session	plugins	old'
jq '.plugins["hi-crew@highness"] += [{scope: "project", installPath: "/else/plugins/cache/highness/hi-crew/0.1.9"}]' "$INST" >"$INST.n" && mv "$INST.n" "$INST"
assert_eq "a pin at this version: not old" '' "$(changed w)"
assert_eq "a copy that is no marketplace install: no watch, nothing" '' "$(COPY="$PLUGINS/hi-crew/lib/setup-check.sh" hook s9 compact)"

# --- who carries it: the session-start plugins and the one whose rows most are --------------------
for p in hi hi-space hi-crew; do
  h="$PLUGINS/$p/hooks/hooks.json"
  assert_eq "$p registers the start" 'startup|resume|clear|compact' "$(jq -r '.hooks.SessionStart[] | select(any(.hooks[]; .command | endswith("setup-check.sh\" hook"))) | .matcher' "$h")"
  assert_eq "$p registers the update" 'installed_plugins.json' "$(jq -r '.hooks.FileChanged[] | select(any(.hooks[]; .command | endswith("setup-check.sh\" changed"))) | .matcher' "$h")"
done

# --- the case that raised it, whole: a watch an older highness installed, one yes, gone -----------
rm -rf "$HIGHNESS_STATE"
cat >"$SHIM/fakeorca" <<'SH'
#!/bin/sh
case "$1 $2" in
  "status --json") echo '{"ok":true,"result":{"runtime":{"state":"ready","reachable":true,"appVersion":"1.4.318"}}}' ;;
  "automations list") jq -nc --rawfile p "$PRE" '{ok:true,result:{automations:[{id:"a1",name:"hi-crew watch",enabled:true,rrule:"r",precheck:{command:$p}}]}}' ;;
  "automations edit") while [ $# -gt 0 ]; do [ "$1" = --precheck ] && printf '%s' "$2" >"$PRE"; shift; done; echo '{"ok":true}' ;;
  "account list") echo '{"ok":true,"result":{"claude":{"activeAccountId":null}}}' ;;
  *) echo '{"ok":true,"result":{}}' ;;
esac
SH
cat >"$SHIM/fakeclaude" <<SH
#!/bin/sh
echo '[{"id":"hi-crew@highness","scope":"user","enabled":true,"installPath":"$HOME/.claude/plugins/marketplaces/highness/plugins/hi-crew"}]'
SH
chmod +x "$SHIM/fakeorca" "$SHIM/fakeclaude"
export PRE="$SANDBOX/pre" HI_ORCA="$SHIM/fakeorca" ORCA_CLI_COMMAND="$SHIM/fakeorca" HI_CLAUDE="$SHIM/fakeclaude" SHELL="${BASH:-/bin/bash}"
M="$HOME/.claude/plugins/marketplaces/highness/plugins/hi-crew"; mkdir -p "$M"
cp -R "$PLUGINS/hi-crew/lib" "$PLUGINS/hi-crew/hooks" "$PLUGINS/hi-crew/.claude-plugin" "$M/"
printf '%s' "$SHELL -lic 'bash \"$M/lib/crew.sh\" watch' </dev/null >/dev/null 2>&1; exit 1" >"$PRE"
K="$M/lib/setup-check.sh"
assert_contains "an older highness's watch: offered" "$(k rows)" "breaks	machine	watch	stale	$OLD"
assert_contains "and told at a session start" "$(said)" '- watch stale'
fix=$(sed -n 's/^- `watch missing`.*`bash <hi-crew lib>\/\(crew.sh [a-z-]*\)`.*/\1/p' "$M/lib/setup-rows.md")
assert_eq "its row names the fix" 'crew.sh watch-install' "$fix"
bash "$M"/lib/$fix >/dev/null
assert_not_contains "the fix run: the row is gone" "$(k rows)" 'watch'
assert_eq "and no session says it" '' "$(said)"
assert_summary
