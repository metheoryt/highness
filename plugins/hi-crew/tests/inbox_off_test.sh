#!/usr/bin/env bash
# crew.inbox off (_inbox.sh): nothing changes; on: what a worker's spec says.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"

echo '--- off'
fresh; bash "$C" ask K-1 "$T/q.json" >/dev/null 2>&1; echo '{"crew":{"pr_state":"echo {}"}}' >"$HIGHNESS_CONFIG"; rm -rf "$T/state/crew/inbox"
spec() { bash "$C" spec --key K-1 --title T --root "$T/root" --repo "path:$T/ws" --no-profile "$@" 2>/dev/null; }
s=$(spec); has "off: the spec asks with Orca's ask" "$s" "Ask the coordinator with Orca's \`ask\`"
hasnt 'off: no word of items in it' "$s" ' inbox '; hasnt 'off: nor of stopped' "$s" 'stopped:'; hasnt 'off: no marks left' "$s" '{{'
check 'off: the count says nothing, and ok' "$(count; echo "$?")" 0
has 'off: ask is refused' "$(bash "$C" ask K-1 "$T/q.json" 2>&1)" "ask with Orca's own ask"
a=$(bash "$C" action K-1 "$T/step.sh"); check 'off: a step as before, with nothing new on it' "$(jq -r 'has("item")' "$T/state/crew/actions/K-1/$a.json")" false
bash "$C" watch >/dev/null 2>&1; check 'off: the watch keeps and notifies nothing' "$([ -e "$T/state/crew/inbox" ] && echo there) $(notes)" ' 1'
mkdir -p "$T/root/.claude"; echo '{"crew":{"inbox":true}}' >"$T/root/.claude/highness.json"
has "a repo's file does not turn it on" "$(cd "$T/root" && bash "$C" ask K-1 "$T/q.json" 2>&1)" 'crew.inbox is not true'
rm -r "$T/root/.claude"
on; s=$(spec); has 'on: the spec asks through the file' "$s" 'ask K-1 <file.json>'
hasnt "on: and not with Orca's" "$s" "Ask the coordinator with Orca's"
has 'on: stopped is a finished result' "$s" '"Stopped" is a finished result'; hasnt 'on: no marks left' "$s" '{{'
echo 'Review it.' >"$T/task"; s=$(spec --task-file "$T/task")
has "on, a task's worker asks as its task says, through Orca" "$s" "Ask the coordinator with Orca's"; has 'on, but about a prepared step through its item' "$s" 'ask K-1 --action <id>'; has 'on, and may stop' "$s" 'stopped:'

exit "$fail"
