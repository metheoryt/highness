#!/usr/bin/env bash
# A ticket's own model (highness#552): crew.small gives the tickets that carry its label their model
# and effort, in autostart and in a start by hand (worker-flags); against a fake Orca and a fake gh.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_autostart.sh"

# Two ready issues; each one's labels are in $T/labels.<n>. FAKE_VIEW_FAIL: that issue is not read.
git -C "$T/root" remote add origin git@github.com:acme/widgets.git
export GH_T="$T"
cat >"$T/bin/gh" <<'EOS'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_T/ghlog"
issue() { printf '{"number":%s,"title":"T%s","url":"https://github.com/acme/widgets/issues/%s","state":"OPEN","labels":%s,"assignees":[],"createdAt":"2026-01-0%sT00:00:00Z"}' "$1" "$1" "$1" "$(cat "$GH_T/labels.$1")" "$1"; }
case "$1 $2" in
  "issue list") printf '[%s,%s]\n' "$(issue 1)" "$(issue 2)" ;;
  "issue view") [ "${FAKE_VIEW_FAIL:-}" != "$3" ] || { echo 'HTTP 502' >&2; exit 1; }
    issue "$3" ;;
  *) exit 0 ;;
esac
EOS
chmod +x "$T/bin/gh"
PATH="$T/bin:$PATH"
SMALL='{"model":"claude-sonnet-5-6","effort":"medium"}'
conf() { # <crew.small json> [<more crew keys>]
  jq -n --arg root "$T/root" --argjson s "$1" --argjson x "${2:-"{}"}" \
    '{crew: ({model: "opus", small: $s, autostart: {enabled: true, root: $root, max_active: 5, take: false}} + $x)}' >"$HIGHNESS_CONFIG"; }
fresh() { reset; rm -f "$T/ghlog"; echo '[{"name":"auto"},{"name":"Small"}]' >"$T/labels.1"; echo '[{"name":"auto"}]' >"$T/labels.2"; }
line() { grep -e "--name $1 " "$T/starts" 2>/dev/null; }
facts() { bash "$C" get "$1" | jq -r '"\(.model) \(.effort // "")"'; }
tried() { ls "$S/autostart/tried" 2>/dev/null | tr '\n' ' '; }

# --- autostart
fresh; conf "$SMALL"
out=$(bash "$C" autostart --dry-run)
has 'dry run: says what a small ticket runs on' "$out" ' on claude-sonnet-5-6 at medium (small): T1'
hasnt 'dry run: says nothing of it for another' "$(printf '%s\n' "$out" | grep widgets-2)" sonnet
bash "$C" autostart >/dev/null
check 'autostart: the marked ticket on the small model, the other on the default' \
  "$(for n in 1 2; do line "widgets-$n" | sed 's/.*--agent claude \(.*\) --run.*/\1/'; done)" \
  "$(printf '%s\n' '--model claude-sonnet-5-6 --effort medium' '--model opus')"
check 'autostart: the facts record each one' "$(facts widgets-1),$(facts widgets-2)" 'claude-sonnet-5-6 medium,opus '

fresh; conf null; bash "$C" autostart >/dev/null
hasnt 'no crew.small: the label means nothing' "$(cat "$T/starts")" sonnet
hasnt 'no crew.small: no ticket is read' "$(cat "$T/ghlog")" 'issue view'
fresh; conf '{"label":"tiny","model":"claude-sonnet-5-6"}' '{"effort":"high"}'; echo '[{"name":"tiny"}]' >"$T/labels.2"
bash "$C" autostart >/dev/null
has 'the label is the setting'"'"'s; its effort left out is crew.effort' "$(line widgets-2)" '--model claude-sonnet-5-6 --effort high'
has 'the label is the setting'"'"'s: another one is not it' "$(line widgets-1)" '--model opus --effort high'

fresh; conf "$SMALL"
out=$(FAKE_VIEW_FAIL=1 bash "$C" autostart)
check 'labels unreadable: only that ticket waits, no try spent' "$(started_keys)/ $(tried)" 'widgets-2 / widgets-2 '
has 'labels unreadable: said' "$out" 'whether it carries the label small could not be read'
bash "$C" autostart >/dev/null
has 'labels readable again: it starts on the small model' "$(line widgets-1)" '--model claude-sonnet-5-6 --effort medium'

for bad in '{"model":"sonnet"}' '"claude-sonnet-5-6"' '{"model":"bad id"}' '{"model":"claude-sonnet-5-6","effort":"lwo"}'; do
  fresh; conf "$bad"; bash "$C" autostart >/dev/null
  check "a wrong crew.small: nothing marked starts, no try spent" "$(started_keys)/ $(tried)" 'widgets-2 / widgets-2 '
  has "a wrong crew.small: setup-status says it ($bad)" "$(cd "$T/root" && bash "$C" setup-status | grep '^crew.small')" 'crew.small	wrong'
done
fresh; conf "$SMALL"
has 'crew.small: setup-status shows it' "$(cd "$T/root" && bash "$C" setup-status)" 'crew.small	set	label small: model claude-sonnet-5-6, effort medium'
# A repo's own file cannot choose it.
fresh; conf null; cp "$T/root/.claude/highness.json" "$T/team"
jq --argjson s "$SMALL" '.crew.small = $s' "$T/team" >"$T/root/.claude/highness.json"
bash "$C" autostart >/dev/null
hasnt 'a repo file cannot set crew.small' "$(cat "$T/starts")" sonnet
cp "$T/team" "$T/root/.claude/highness.json"
# A model no agent takes in crew.model fails every start: the pass is held.
fresh; conf null '{"model":"bad id"}'; out=$(bash "$C" autostart)
has 'a wrong crew.model: the pass is held' "$out" "skip	-	model 'bad id' is not a model id"
check 'a wrong crew.model: nothing started, no try spent' "$(starts) $(tried)" '0 '
has 'a wrong crew.model: setup-status says it' "$(cd "$T/root" && bash "$C" setup-status)" 'crew.model	wrong'

# --- by hand
wf() { bash "$C" worker-flags --root "$T/root" --repo "path:$T/root" "$@" 2>"$T/err"; }
fresh; conf "$SMALL"
check 'by hand: the label decides' "$(wf --key widgets-1)" "--agent 'claude' --model 'claude-sonnet-5-6' --effort 'medium'"
has 'by hand: and it is said' "$(cat "$T/err")" 'it carries the label small: model claude-sonnet-5-6, effort medium'
check 'by hand: no label, the default' "$(wf --key widgets-2)$(cat "$T/err")" "--agent 'claude' --model 'opus'"
check "by hand: the ticket's own model and effort win" "$(wf --key widgets-1 --model claude-opus-5-6 --effort low)" "--agent 'claude' --model 'claude-opus-5-6' --effort 'low'"
check 'by hand: labels unreadable, the default' "$(FAKE_VIEW_FAIL=1 wf --key widgets-1)" "--agent 'claude' --model 'opus'"
has 'by hand: labels unreadable, said' "$(cat "$T/err")" 'could not be read'
check 'by hand: a provider id of any shape passes' "$(wf --model 'p/m=v1,x~2')" "--agent 'claude' --model 'p/m=v1,x~2'"
check 'by hand: no tracker for it, the default' "$(bash "$C" worker-flags --root "$T/root" --repo "path:$T/other" --key x-1 2>"$T/err")" "--agent 'claude' --model 'opus'"
has 'by hand: no tracker for it, said' "$(cat "$T/err")" 'its label is not known: the default'
wf --model 'bad id'; check 'by hand: a malformed model, exit 2' "$?" 2
conf '{"model":"sonnet"}'; wf --key widgets-1; check 'crew.small on an alias: exit 2' "$?" 2
has 'crew.small on an alias: said' "$(cat "$T/err")" 'is an alias'
check 'crew.small on an alias: a ticket without the label starts' "$(wf --key widgets-2)" "--agent 'claude' --model 'opus'"
conf null '{"agent":"zcode","model":null}'
wf --model m; check 'an agent Orca passes no model: exit 2' "$?" 2
has 'an agent Orca passes no model: said' "$(cat "$T/err")" 'Orca passes no model to zcode'

exit $fail
