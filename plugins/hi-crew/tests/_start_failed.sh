# _start_failed.sh — the shared start of start_failed_test.sh and start_failed_not_test.sh (lib/start.sh,
# highness#565): a repo with a trunk, and a start whose process died and that Orca settled as failed.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_start.sh"

export HI_CLAUDE_DIRS="$T/none" HI_PROC="$T/noproc"
git -C "$T/root" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
git -C "$T/root" update-ref refs/remotes/origin/main HEAD
# clean: a fresh state, and no workspace of an earlier case.
# failed [<start args>…]: a start whose process died, settled by Orca as failed.
clean() {
  fresh; rm -rf "$T/ws" "$T/starts.create"; mkdir -p "$T/ws"; git -C "$T/root" worktree prune
  for b in $(git -C "$T/root" for-each-ref --format='%(refname:short)' refs/heads | grep -E '^(w[0-9]|fix/)'); do git -C "$T/root" branch -q -D "$b"; done
}
failed() { clean; (FAKE_KILL=failed kstart "$@") 2>/dev/null; }
place() { fact '.workspace | sub("^[^/]*::"; "")'; }
trees() { ls "$T/ws" | tr '\n' ' '; }
told() { cut -f5 "$S/watch/events" 2>/dev/null; }
# ran <stage> <terminal> [<state>]: the same Dispatch, but as one that got further.
ran() { : >"$T/tasks"; : >"$T/workers"; "$T/bin/fakeorca" fake settled 1 run_aaa111 'widgets-8: Eight' "$T/ws/w1" "$@"; }
watch() { bash "$C" watch >/dev/null 2>&1; }
