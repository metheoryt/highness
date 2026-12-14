# ws.sh — sourced by crew.sh, retro.sh and hold.sh: how the facts' `workspace` reads as a path.
#
# /hi-crew:start records what worker-start answered, Orca's worktree id "<repo id>::<path>";
# autostart records the bare path. Both read as the path. WS_PATH is a jq filter on the facts
# object: the path, or nothing when no workspace is recorded.
WS_PATH='.workspace // empty | sub("^[^/]*::"; "")'
