#!/usr/bin/env bash
# channel.sh, the pulse: what came since the last acked read, read once by a tool-less model; and which
# channels are set (the fakes: _channel.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_channel.sh"

# --- the pulse
fresh; say m1 -30 Ann one; say m2 -20 Bob two
pulse() { bash "$C" sections | jq -c 'select(.section == "channel chat")'; }
out=$(pulse)
check 'one line of what was read' "$(printf '%s' "$out" | of '.[0] | "\(.title) \(.stale)"')" 'read 2 since 2026-03-01T12:00:00Z, newest at 2026-03-02T11:40:00Z false'
check 'then the findings, each with its link' "$(printf '%s' "$out" | of '.[1:] | map("\(.title) \(.url) \(.group)") | join("; ")')" \
  'summary of a message by Ann https://chat.example/m1 you; summary of a message by Bob https://chat.example/m2 you'
check 'not acked: the same again' "$(pulse | of length)" 3
bash "$C" sections --ack
at 30; say m3 20 Cat three; out=$(pulse)
check 'acked: only what came since' "$(printf '%s' "$out" | of 'map(.title) | join("; ")')" 'read 1 since 2026-03-02T11:40:00Z, newest at 2026-03-02T12:20:00Z; summary of a message by Cat'
check 'a finding is marked new, the line of the channel is not' "$(printf '%s' "$out" | of 'map(.mark // "-") | join(" ")')" '- new'
bash "$C" sections --ack; n=$(calls); out=$(pulse)
check 'nothing new: the line all the same, and no model call' "$(printf '%s' "$out" | of 'map(.title) | join(";")') $(($(calls) - n))" 'read 0 since 2026-03-02T12:20:00Z, newest at 2026-03-02T12:20:00Z 0'
at 3000
check 'an old newest item: stale, never quiet' "$(pulse | of '.[0] | "\(.stale) \(.title)"')" 'true read 0 since 2026-03-02T12:20:00Z, newest at 2026-03-02T12:20:00Z (older than 1d: stopped, or quiet?)'
touch "$T/chat.down"
for i in 1 2; do
  check "a channel that cannot be read shows its last known value, on every pulse ($i)" \
    "$(pulse | of 'map("\(.error) | \(.last_known.state) \(.last_known.at) \(.last_known.source)") | join(";")')" \
    "exit 3: cannot log in | newest item at 2026-03-02T12:20:00Z $((NOW + 180000)) channel chat"
  bash "$C" sections --ack
done
rm "$T/chat.down"; say m4 2990 Dan four
check 'and its place was kept' "$(pulse | of 'map(select(.url).url) | join(",")')" https://chat.example/m4

fresh; say m1 -30 Ann one; section >/dev/null; touch "$T/chat.down"; section >/dev/null; bash "$CH" ack; rm "$T/chat.down"
check 'an ack of a failed pass moves nothing' "$(section | of 'map(select(.url)) | length')" 1
fresh; say m1 -30 Ann one true; bash "$CH" poll chat
check 'a mention told already is not told again by the pulse' "$(section | of 'map(select(.url)) | length')" 0
fresh; say m1 -30 Ann one true; section >/dev/null; bash "$CH" ack; bash "$CH" poll chat
check 'nor one the pulse told by the watch' "$(sent)" 0

# --- how much is read
fresh; reads mentions; say m1 -30 Ann 'ZEBRA' true; say m2 -20 Bob lunch
out=$(section)
check 'mentions only: the rest is counted' "$(printf '%s' "$out" | of '.[0].title | .[:6]')" 'read 2'
check 'and only the mention reaches the model' "$(printf '%s' "$out" | of 'map(select(.url)) | length') $(grep -c lunch "$T/calls/0.in")" '1 0'
fresh; for i in 1 2 3 4 5; do say "m$i" "-$i" "A$i" "a message of some length, number $i"; done
check 'more than one call takes: all of it is read, in several' "$(HI_CHANNEL_CHARS=300 section | of 'map(select(.url)) | length') $(cat "$T/calls/"*.in | grep -c '"n":') $([ "$(calls)" -gt 1 ] && echo several)" '5 5 several'
fresh; say m1 -30 Ann one; echo 'Nothing much, Ann said hello.' >"$T/model.reply"
check 'a reply that is no JSON is still shown' "$(section | of '.[1] | "\(.title) \(.url)"')" 'Nothing much, Ann said hello. null'

# --- what a source prints
fresh; echo 'not json' >"$T/chat"; printf '#!/bin/sh\ncat "$T/chat"\n' >"$T/bin/plain"; chmod +x "$T/bin/plain"
echo '{"channels":{"chat":{"command":"plain"}}}' >"$HIGHNESS_CONFIG"
check 'lines that are no item: an error, not a quiet channel' "$(section | of '.[0].error')" 'it printed 1 lines and none is an item with an id, a time and a text'
echo '{"id":7,"time":"2026-03-02T17:00:00.123+05:30","text":"x","mention":true,"url":"javascript:x"}' >>"$T/chat"
check 'an offset time, a number for an id, a url that is no link; the bad line counted' "$(section | of 'map("\(.title) \(.url)") | join(";")')" \
  'read 1 since 2026-03-01T12:00:00Z, newest at 2026-03-02T11:30:00Z; 1 lines were no item null;summary of a message by null'

# --- where a channel is set
fresh; say m1 -30 Ann one true
U="$T/umbrella"; mkdir -p "$U/.claude"; git -C "$U" init -q; : >"$U/repos.txt"
echo '{"channels":{"chat":{"command":"chat {{SINCE}}"}}}' >"$U/.claude/highness.json"
echo '{}' >"$HIGHNESS_CONFIG"
check "a clone's committed file sets no channel" "$(cd "$U" && bash "$CH" list 2>&1)" ''
jq -nc --arg u "$U" '{umbrellas: [$u]}' >"$HIGHNESS_CONFIG"
bash "$CH" tick
check "a named umbrella's: nothing runs before the person accepts it" "$([ -f "$T/asked" ] && echo asked)$(bash "$CH" list 2>/dev/null)" ''
check 'and the pulse says it waits' "$(section | of '.[0] | "\(.section) \(.group)"')" 'sections you'
(cd "$U" && bash "$L/accept.sh" accept channels 2>&1 | sed -n 's/.*on their yes: //p' | bash >/dev/null); bash "$CH" tick
check 'accepted: it is polled, from the umbrella' "$(bash "$CH" list | jq -r .dir) $(sent)" "$U 1"
jq -nc --arg u "$U" '{umbrellas: [$u], channels: {chat: {command: "mine"}}}' >"$HIGHNESS_CONFIG"
check "the person's own wins a name" "$(bash "$CH" list | jq -r .command)" mine
echo '{"channels":{"chat":{"command":"x","reads":"some"},"a b":{"command":"x"}}}' >"$HIGHNESS_CONFIG"
check 'one set wrong says so' "$(section | of 'map(.error) | join("; ")')" 'it is set wrong: reads is mentions or all; it is set wrong: a channel name is letters, digits, . _ -'

exit $fail
