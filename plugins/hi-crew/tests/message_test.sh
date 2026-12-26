#!/usr/bin/env bash
# What the person says reaches whoever works on the ticket, busy, finished or gone; and what was kept before still does (_message.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_message.sh"

echo '--- a question and its answer, a report and a word on it: the worker busy or idle, finished, gone'
for what in ask report; do
  if [ $what = ask ]; then f="$T/reply" w='Take A'; else f="$T/word" w='all good'; fi
  new; $what; say "$id" "$f" >/dev/null; look
  check "$what: the worker lives: Orca has it, once" "$(to "$w")" dispatch:ctx_a
  check "$what: on disk before it was sent" "$(sort -u "$T/before" | jq -r .)" "$(row "$w" .id)"
  check "$what: from whom, for whom, on what" "$(row "$w" '"\(.from.role) \(.for.role) \(.for.id) \(.re)"')" "person ticket K-1 $id"
  check "$what: its item is a message too" "$(jq -r '"\(.from.role) \(.from.id) \(.for.role)"' "$S/inbox/K-1/$id.json")" 'ticket K-1 person'
  has "$what: the mail names it" "$(jq -r '.[-1].body' "$T/messages")" "[message $(row "$w" .id)]"
  new; $what; echo done >"$T/d/ctx_a"; say "$id" "$f" >/dev/null; look
  check "$what: finished: a new round, once" "$(to "$w") $(row "$w" .to)" 'dispatch:ctx_a ctx_f'
  new; $what; echo dead >"$T/d/ctx_a"; has "$what: gone: kept" "$(say "$id" "$f")" 'has no worker to take it now'; look; check "$what: no one is sent it" "$(to "$w")" ''
  next; look; check "$what: the next worker has it, once" "$(to "$w")" dispatch:ctx_b
done
has 'a word on a report is not called an answer to a question' "$(jq -r '.[-1].body' "$T/messages")" "word on what your report left them"

echo '--- what was there before'
new; ask; echo dead >"$T/d/ctx_a"; say "$id" "$T/reply" >/dev/null
jq -c 'del(.from, .for, .re)' "$A" >"$T/a" && cp "$T/a" "$A"; f="$S/inbox/K-1/$id.json"; jq -c 'del(.from, .for)' "$f" >"$T/a" && cp "$T/a" "$f"
has 'read as the same exchange' "$(box thread "$id")" 'the person → K-1  answer'
next; check 'and still delivered' "$(to 'Take A')" dispatch:ctx_b
new; ask; echo '{"crew":{"pr_state":"echo {}"}}' >"$HIGHNESS_CONFIG"
bash "$C" relay K-1 --id "$id" "$T/reply" >/dev/null 2>&1; check 'with crew.inbox off a line and its mail are as before' "$(row 'Take A' '.for')$(jq -r '.[-1].body' "$T/messages" | grep -c '\[message')" null0
has 'and there is no thread' "$(box thread K-1)" 'crew.inbox is not true'

exit "$fail"
