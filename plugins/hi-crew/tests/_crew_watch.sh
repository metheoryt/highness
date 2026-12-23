# _crew_watch.sh — the shared start of the crew_watch*_test.sh files: crew.sh watch against a fake
# PR state command and an orca that records what it sends, a coordinator terminal on run_w1. Split
# out of crew_test.sh (highness#194): one file held the parallel suite up.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# XDG_CONFIG_HOME too: prefs.sh's default file lives there, and the person's own must not count.
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg"
# No hi wt.sh: the watch's board moves are workspace_sync_test.sh's, never the real Orca's.
export HI_WT_SH="$T/no-wt.sh"
unset ORCA_CLI_COMMAND
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# The person's own file exists and says nothing, and $T/bin holds the fakes, as crew_test.sh's
# earlier cases left them.
printf '{}' >"$HIGHNESS_CONFIG"; mkdir -p "$T/bin"

# --- watch: a fake PR state command and an orca that records what it sends
W="$T/w"; mkdir -p "$W/bin" "$W/root"; git -C "$W/root" init -q
WR=$(cd "$W/root" && git rev-parse --show-toplevel)
export HIGHNESS_STATE="$W/state" T
cat >"$W/bin/orca" <<'EOF'
#!/bin/sh
if [ "$2" = worker-show ]; then
  case " ${FAKE_SETTLED:-} " in
    *" $4 "*) echo '{"ok":true,"result":{"state":"succeeded","stage":"settled"}}' ;;
    *) case " ${FAKE_GONE:-} " in
         *" $4 "*) echo '{"ok":false,"error":{"code":"dispatch_not_found"}}'; exit 1 ;;
         *) printf '{"ok":true,"result":{"state":"running","stage":"running"%s}}\n' "${FAKE_SCREEN:+,\"terminal\":\"term_w\"}" ;;
       esac ;;
  esac
  exit 0
fi
if [ "$1 $2" = "terminal read" ]; then printf '{"ok":true,"result":{"terminal":{"source":"screen","tail":%s}}}\n' "${FAKE_SCREEN:-[]}"; exit 0; fi
if [ "$2" = run-current ]; then printf '{"ok":true,"result":{"runId":"run_w1"}}\n'; exit 0; fi
[ "$2" = run-show ] || [ "$1 $2" = "terminal list" ] && { echo '{"ok":false}'; exit 1; }   # reads, not sends: neither is told
if [ "$2" = inbox ]; then
  if [ -n "${FAKE_INBOX:-}" ]; then cat "$FAKE_INBOX"; else echo '{"ok":true,"result":{"messages":[]}}'; fi
  exit 0
fi
if [ "$2" = worker-list ]; then
  if [ -n "${FAKE_WORKERS:-}" ]; then printf '%s\n' "$FAKE_WORKERS"; else echo '{"ok":true,"result":{"workers":[]}}'; fi
  exit 0
fi
if [ "$1 $2" = "worktree ps" ]; then
  if [ -n "${FAKE_PS:-}" ]; then cat "$FAKE_PS"; else echo '{"ok":true,"result":{"worktrees":[]}}'; fi
  exit 0
fi
[ "$1 $2" = "account list" ] && { echo '{"ok":false}'; exit 1; }   # a read: where transcripts are
printf '%s\n' "$*" >>"$SENT"
case "$*" in
  *'--to dispatch:'*) if [ -n "${FAKE_SEND_FAIL:-}" ]; then echo '{"ok":false,"error":{"code":"dispatch_inactive"}}'; exit 1; fi
                      if [ -n "${FAKE_RECEIPT:-}" ]; then printf '%s\n' "$FAKE_RECEIPT"; exit "${FAKE_RECEIPT_RC:-0}"; fi
                      echo '{"ok":true}' ;;
  # A wake to a Run: refused while $T/refuse exists; taken with its answer lost while $T/mute does.
  *'--to run:'*) [ ! -e "$T/refuse" ] || { echo '{"ok":false,"error":{"code":"run_not_found"}}'; exit 1; }
                 [ ! -e "$T/mute" ] || exit 1
                 echo '{"ok":true}' ;;
esac
EOF
chmod +x "$W/bin/orca"
export ORCA_CLI_COMMAND="$W/bin/orca" SENT="$W/sent"; : >"$SENT"
printf '{"crew":{"pr_state":"cat {{ROOT}}/state-$(basename {{PR}}).json","marker":"[bot]"}}' >"$W/root/.claude-tmp"
mkdir -p "$W/root/.claude" && mv "$W/root/.claude-tmp" "$W/root/.claude/highness.local.json"
ORCA_TERMINAL_HANDLE=term_coord bash "$C" run run_w1
