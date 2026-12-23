#!/usr/bin/env bash
# lib/action.sh action-check: the independent check of a step that needs a person's yes
# (highness#501): a command that runs, else a review by a Claude model that did not work on it,
# never beyond the plan; and what the person sees with neither. A fake claude, fake usage figures.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); T=$(cd -P "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" ORCA_TERMINAL_HANDLE=term_coord
export HI_WT_SH="$T/no-wt.sh" HI_GUARD="$T/none" HI_CLAUDE_DIRS="$T/ccd" CLAUDE_CONFIG_DIR="$T/ccd" FAKE_T="$T" TMPDIR="$T"
export CLAUDE_CODE_SESSION_ID=s1 HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/usage"
unset ORCA_AGENT_SESSION_ID HI_NO_BIND ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL HI_CHECK_TIMEOUT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
command -v git >/dev/null || { echo '  skip: no git'; exit 0; }

W="$T/ws"; mkdir -p "$T/bin" "$W"; git init -q "$W"
commit() { git -C "$W" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$1"; }
commit one
echo '{}' >"$HIGHNESS_CONFIG"
TR="$T/ccd/projects/$(printf '%s' "$W" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$TR"
made_by() { # <model>…: the session's transcript
  local m; : >"$TR/s1.jsonl"
  for m in "$@"; do printf '{"type":"assistant","message":{"model":"%s"}}\n' "$m" >>"$TR/s1.jsonl"; done
}
usage() { # <week%> [<fable%>]: the endpoint's answer, with a Fable window when given
  jq -n --argjson w "$1" --argjson f "${2:-null}" '{five_hour: {utilization: 7, resets_at: null}, seven_day: {utilization: $w, resets_at: null},
    limits: ([{kind: "weekly_all", percent: $w, scope: null}]
      + (if $f == null then [] else [{kind: "weekly_scoped", percent: $f, scope: {surface: null}, scope_key: "fable"}] end))}' >"$T/usage"
}
# claude: keeps its arguments, input, key and directory; answers with $T/says as $T/as (else the model asked for).
# The usage probe (haiku), run only while HI_BUDGET_REFRESH=1, prints $T/probe and is not a review.
cat >"$T/bin/claude" <<'EOF'
#!/bin/sh
case "$*" in *'--model haiku'*) cat "$FAKE_T/probe"; exit 0 ;; esac
printf '%s\n' "$*" | tr '\n' ' ' >>"$FAKE_T/called"; echo >>"$FAKE_T/called"; cat >"$FAKE_T/got"; pwd -P >"$FAKE_T/cwd"; printf '%s' "${ANTHROPIC_API_KEY:-unset}" >"$FAKE_T/key"
while [ $# -gt 0 ]; do [ "$1" = --model ] && m=$2; shift; done
[ ! -e "$FAKE_T/slow" ] || sleep 30
as=$(cat "$FAKE_T/as" 2>/dev/null || echo "claude-$m-5")
jq -n --rawfile r "$FAKE_T/says" --arg m "$as" '{type: "result", is_error: false, result: $r, modelUsage: {($m): {}}}'
EOF
printf '#!/bin/sh\ncat >>"%s/sent"\nexit 1\n' "$T" >"$T/bin/fakeorca"
chmod +x "$T/bin/claude" "$T/bin/fakeorca"
export PATH="$T/bin:$PATH" ORCA_CLI_COMMAND="$T/bin/fakeorca"
echo '{"objects": false, "why": "The target matches the config file."}' >"$T/says"
bash "$C" record K-1 "{\"workspace\":\"$W\",\"root\":\"$W\"}"
echo "echo ran >>'$T/ran'" >"$T/step.sh"
new() { a=$(bash "$C" action K-1 "$T/step.sh"); rm -f "$T/called" "$T/as" "$T/slow"; }
rec() { jq -c "$1" "$T/state/crew/actions/K-1/$a.json"; }
show() { bash "$C" action-show K-1 "$a" | sed -n '/^---$/q;p' | tail -1; }
calls() { if [ -e "$T/called" ]; then wc -l <"$T/called" | tr -d ' '; else echo 0; fi; }
made_by claude-opus-5-6; usage 30 11

# --- none, and a check that runs
new
check 'a missing check: the person sees it' "$(show)" 'NOT INDEPENDENTLY CHECKED: no check was run'
out=$(bash "$C" action-check K-1 "$a" --run 'pwd -P; echo looked'); rc=$?
check 'a check that runs: in the workspace, its output, then the line' "$rc $(printf '%s' "$out" | tr '\n' '|')" "0 $W|looked|checked by running \`pwd -P; echo looked\`: it passed"
check 'a check that runs: shown with the step' "$(show)" 'checked by running `pwd -P; echo looked`: it passed'
check 'a check that runs: no model is called' "$(calls)" 0
out=$(bash "$C" action-check K-1 "$a" --run 'exit 3'); rc=$?
check 'a check that fails: said, exit 0' "$rc $(show)" '0 checked by running `exit 3`: it FAILED (exit 3)'
long=$(printf 'true %0400d' 0); bash "$C" action-check K-1 "$a" --run "$long; exit 4" >/dev/null
has 'a long command never hides that it failed' "$(show)" 'it FAILED (exit 4)'
bash "$C" action-check K-1 "$a" --run true >/dev/null; commit two
has 'HEAD moved since the check: it no longer counts' "$(show)" 'NOT INDEPENDENTLY CHECKED at this HEAD: it moved since the check at'

printf '#!/bin/sh\ncase "$(cat)" in *DENYME*) echo '"'"'{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"no DENYME"}}'"'"' ;; esac\n' >"$T/guard"
out=$(HI_GUARD="$T/guard" bash "$C" action-check K-1 "$a" --run "touch '$T/denied' # DENYME" 2>&1); rc=$?
check 'a command hi-guard denies: not run, refused' "$rc $out $(ls "$T/denied" 2>/dev/null)" '2 crew: action-check: not run: no DENYME. Check it with another command, or without --run: another Claude model reviews the step '
check 'a command hi-guard denies: no check stands, and the person sees why' "$(show)" 'NOT INDEPENDENTLY CHECKED: the check command was not run: no DENYME'
sed 's/"deny"/"ask"/; s/no DENYME/a person decides/' "$T/guard" >"$T/guard-ask"
out=$(HI_GUARD="$T/guard-ask" bash "$C" action-check K-1 "$a" --run "touch '$T/asked' # DENYME" 2>&1); rc=$?
check 'a command hi-guard leaves to the person: not run' "$rc $(ls "$T/asked" 2>/dev/null)" '2 '
has 'a command hi-guard leaves to the person: the worker hears why' "$out" 'not run: hi-guard leaves it to the person: a person decides'
check 'a command hi-guard leaves to the person: they see it with the step' "$(show)" 'NOT INDEPENDENTLY CHECKED: the check command was not run: hi-guard leaves it to the person: a person decides'

# --- the review: another model than any that worked on it
new; bash "$C" action-check K-1 "$a" >/dev/null
check 'made on Opus: Fable reviews it' "$(show)" \
  'reviewed by claude-fable-5, another Claude model (weaker than a check that runs: the models may share blind spots): no objection: The target matches the config file.'
has 'the reviewer gets the script' "$(cat "$T/got")" "echo ran >>'$T/ran'"
check 'the reviewer reads in the workspace' "$(cat "$T/cwd")" "$W"
has 'the reviewer has no tool that writes or runs' "$(cat "$T/called")" "--tools Read,Grep,Glob --strict-mcp-config --setting-sources  --settings"
check 'nothing of the step ran' "$(cat "$T/ran" 2>/dev/null)" ''
ANTHROPIC_API_KEY=k bash "$C" action-check K-1 "$a" >/dev/null
check 'an API key is not spent: the plan whose room was read pays' "$(cat "$T/key")" unset
for m in claude-fable-5-2 claude-sonnet-5-6; do
  made_by "$m" '<synthetic>'; new; bash "$C" action-check K-1 "$a" >/dev/null
  has "made on $m: Opus reviews it" "$(show)" 'reviewed by claude-opus-5'
done
made_by claude-sonnet-5-6 claude-opus-5-6; new; bash "$C" action-check K-1 "$a" >/dev/null
has 'a session that switched models: none of them reviews it' "$(show)" 'reviewed by claude-fable-5'

# A new worker checks what the one before it prepared: neither's model reviews it.
made_by claude-fable-5-2; new; made_by claude-opus-5-6; cp "$TR/s1.jsonl" "$TR/s2.jsonl"; made_by claude-fable-5-2
CLAUDE_CODE_SESSION_ID=s2 bash "$C" action-check K-1 "$a" >/dev/null
has "another session checks it: the preparing session's model is out too" "$(show)" 'both Opus and Fable'
check 'another session checks it: no call' "$(calls)" 0

# --- no different model: said, never passed off as checked
none() { # <name> <why> <calls>
  new; [ -z "${4:-}" ] || eval "$4"
  bash "$C" action-check K-1 "$a" >/dev/null; r=$?
  case "$(show)" in 'NOT INDEPENDENTLY CHECKED: '*"$2"*) check "$1" "$r $(calls)" "0 $3" ;; *) no "$1: got [$(show)]" ;; esac
}
made_by claude-opus-5-6 claude-fable-5-2; none 'both worked on it: said, no call' 'both Opus and Fable' 0
made_by claude-opus-5-6
usage 30;       none 'Fable not in the plan: said, no call' 'does not include fable' 0
usage 30 100;   none 'the Fable window is spent: said, no call' 'window for fable, the one model left to review it, is spent' 0
usage 100 11;   none 'the plan is spent: said, no call' 'cannot run a review by fable now: limited (7d window spent)' 0
rm "$T/usage";  none 'no usage figures: said, no call' 'usage figures could not be read, so whether it has room for a review by fable is not known (usage endpoint: ' 0
usage 30 11
CLAUDE_CODE_SESSION_ID=other; none 'an unknown maker: said, no call' 'was not found' 0; CLAUDE_CODE_SESSION_ID=s1
none 'the same model answered after all: said' 'no usable answer' 1 'echo claude-opus-5-6 >"$T/as"'
export HI_CHECK_TIMEOUT=1; none 'too slow: said' 'took too long' 1 'touch "$T/slow"'; unset HI_CHECK_TIMEOUT
echo 'Looks fine to me.' >"$T/says"; none 'no verdict in the answer: said' 'no usable answer' 1

# --- the usage endpoint at 429 throughout (highness#511): the probe's turn carries the 5h and 7d
# figures as they are now, and Fable's own window is the one the endpoint last gave.
probe() { # <week 0..1>
  jq -nc --argjson w "$1" '{type: "rate_limit_event", rate_limit_info: {unifiedWindows: {five_hour: {utilization: 0.19, resetsAt: 4000000000}, seven_day: {utilization: $w, resetsAt: 4000000000}}}},
    {type: "result", is_error: false, result: "ok"}' >"$T/probe"
}
echo '{"objects": false, "why": "The target matches the config file."}' >"$T/says"
echo '{"claudeAiOauth": {"accessToken": "sk-test"}}' >"$T/ccd/.credentials.json"
export HI_BUDGET_REFRESH=1 HI_NOW=2000000000; K="$T/ccd/highness-limits.json"
seen() { usage 30 "$1"; HI_BUDGET_RESPONSE="$T/usage"; new; bash "$C" action-check K-1 "$a" >/dev/null; HI_BUDGET_RESPONSE=fail; }
seen 11; probe 0.31; HI_NOW=2000001200
new; bash "$C" action-check K-1 "$a" >/dev/null
has 'the endpoint does not answer, the plan has room: reviewed' "$(show)" 'reviewed by claude-fable-5'
probe 1; none '…the week is spent by now: said, no call' 'limited (7d window spent' 0
echo ok >"$T/probe"; none '…the turn carries no figures: said, no call, however fresh the kept window' 'usage figures could not be read' 0
probe 0.31; HI_NOW=2000001801; none "…Fable's window read over 30 minutes ago: said, no call" 'the room left for fable in the Claude plan could not be read' 0
HI_NOW=2000000000; seen 85; none "…Fable's window close to its limit: said, no call" 'too close to its limit to rely on' 0
rm "$K"; none "…Fable's window never read: said, no call" 'the room left for fable in the Claude plan could not be read' 0
unset HI_NOW; export HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/usage"; usage 30 11

# --- it advises: an objection is shown, and the yes works as before
echo 'Here: {"objects": true, "why": "It deletes\nthe wrong folder."}' | sed 's/\\n/\\\\n/' >"$T/says"
new; bash "$C" action-check K-1 "$a" >/dev/null
has 'an objection: shown' "$(show)" 'it OBJECTS: It deletes'
echo '{"body":"yes","points":[]}' >"$T/r"
bash "$C" relay K-1 --action "$a" --head "$(git -C "$W" rev-parse HEAD)" "$T/r" >/dev/null 2>&1
check 'an objection does not stop the yes' "$(cat "$T/ran") $(rec .status)" 'ran "applied"'
if bash "$C" action-check K-1 "$a" --run true >/dev/null 2>&1; then no 'a step that ran is not checked again'; else ok 'a step that ran is not checked again'; fi
has 'a step that ran keeps the check the yes was given on' "$(show)" 'it OBJECTS'
if bash "$C" action-check K-1 "$a" --run 2>/dev/null; then no 'a --run with no command is refused'; else ok 'a --run with no command is refused'; fi

exit $fail
