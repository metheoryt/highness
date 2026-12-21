#!/usr/bin/env bash
# lib/wt.sh list --state, continued (_wt_state.sh): Orca terminals and chat agents decide whether
# a workspace is busy. One workspace (case 2 of wt_state_test.sh, squash-merged) is enough.
. "$(cd "$(dirname "$0")" && pwd)/_wt_state.sh"

# 2. squash-merged: the branch is gone from origin, HEAD == the PR's final head → safe
P=$(mk AB-102 squash); (cd "$P" && git commit -q --allow-empty -m work)
pr task/dev/AB-102-squash MERGED 12 "$(git -C "$P" rev-parse HEAD)"
assert_eq "squash: safe via headRefOid" yes "$(col "$(st AB-102-squash)" 17)"

# 12. Orca terminals: idle passes, busy blocks
orca_on
unc() { printf '%s%s' '\\wsl.localhost\d' "$(printf '%s' "$1" | tr '/' '\\')"; }
P2=$(bash "$WT" find --ticket AB-102 | cut -f1)
jq -n --arg p "$(unc "$P2")" '{ok:true,result:{terminals:[{handle:"h9",connected:true,writable:true,worktreePath:$p,title:"t",agentIdentity:"claude"}]}}' > "$FX/terms.json"
echo '{"ok":true}' > "$FX/wait.json"
assert_eq "orca idle terminal: idle" idle "$(col "$(st AB-102-squash)" 15)"
assert_eq "orca idle terminal: still safe" yes "$(col "$(st AB-102-squash)" 17)"
echo '{"ok":false,"error":{"code":"timeout"}}' > "$FX/wait.json"
assert_eq "orca busy terminal: reason busy" busy "$(col "$(st AB-102-squash)" 18)"
assert_not_contains "state never closes a terminal" "$(logged)" "terminal close"
# a bare shell never reports tui-idle: it is not a Claude terminal, so it neither blocks nor counts
jq -n --arg p "$(unc "$P2")" '{ok:true,result:{terminals:[{handle:"h8",connected:true,writable:true,worktreePath:$p,title:"Terminal 1"}]}}' > "$FX/terms.json"
assert_eq "plain shell, wait times out: terminal none" none "$(col "$(st AB-102-squash)" 15)"
assert_eq "plain shell, wait times out: still safe" yes "$(col "$(st AB-102-squash)" 17)"
rm -f "$FX/terms.json" "$FX/wait.json"
# a chat agent has no terminal: only `worktree ps` shows it, and a working one blocks removal
chat() { jq -n --arg p "$(unc "$P2")" --arg s "$1" '{ok:true,result:{worktrees:[{path:$p,liveTerminalCount:0,agents:[
  {paneKey:"structured-agent-session-claude_1:tab",state:$s,hasLivePty:null},
  {paneKey:"pty-1:tab",state:"working",hasLivePty:true}]}]}}' > "$FX/ps.json"; }
chat working
assert_eq "orca working chat: busy" busy "$(col "$(st AB-102-squash)" 15)"
assert_eq "orca working chat: not safe" no "$(col "$(st AB-102-squash)" 17)"
assert_eq "orca working chat: reason busy" busy "$(col "$(st AB-102-squash)" 18)"
chat waiting
assert_eq "orca chat in an unknown state: busy" busy "$(col "$(st AB-102-squash)" 15)"
chat done
assert_eq "orca done chat: idle" idle "$(col "$(st AB-102-squash)" 15)"
assert_eq "orca done chat: still safe" yes "$(col "$(st AB-102-squash)" 17)"
# a terminal Orca gives a status for is judged by it, with no 2 s wait
jq -n --arg p "$(unc "$P2")" '{ok:true,result:{terminals:[{handle:"h9",connected:true,writable:true,worktreePath:$p,title:"t",agentIdentity:"claude",tabId:"T",leafId:"L"}]}}' > "$FX/terms.json"
jq -n --arg p "$(unc "$P2")" '{ok:true,result:{worktrees:[{path:$p,agents:[{paneKey:"T:L",state:"working",programStatus:{state:"working"}}]}]}}' > "$FX/ps.json"
echo '{"ok":true}' > "$FX/wait.json"; reset_log
assert_eq "orca status working: busy without waiting" busy "$(col "$(st AB-102-squash)" 15)"
assert_not_contains "orca status working: no tui-idle wait" "$(logged)" "terminal wait"
jq -n --arg p "$(unc "$P2")" '{ok:true,result:{worktrees:[{path:$p,agents:[{paneKey:"T:L",state:"done",programStatus:{state:"idle"}}]}]}}' > "$FX/ps.json"
echo '{"ok":false,"error":{"code":"timeout"}}' > "$FX/wait.json"; reset_log
assert_eq "orca status idle: idle without waiting" idle "$(col "$(st AB-102-squash)" 15)"
assert_not_contains "orca status idle: no tui-idle wait" "$(logged)" "terminal wait"
rm -f "$FX/ps.json" "$FX/terms.json" "$FX/wait.json"; orca_off

assert_summary
