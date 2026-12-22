# _autostart.sh — the shared start of the autostart*_test.sh files (crew.sh autostart and usage):
# a fake Orca, a fake claude, fake candidates and the helpers. Split in four (highness#194): one
# file of every case took longer than the rest of the suite run beside it.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" HI_ACCOUNT="$T/acct" HI_ORCA_PROFILES="$T/profiles"
export HI_WT_SH="$T/no-wt.sh"  # the watch's board moves never reach the real Orca through wt.sh
# The plan usage: a live answer under every line unless a test says otherwise (lib/budget.sh).
export HI_BUDGET_REFRESH=0 HI_BUDGET_RESPONSE="$T/live.json"
live() { # <5h %> <7d %> → the usage endpoint's answer, 5h resetting in 4 h, 7d in 6 days
  jq -n --argjson p5 "$1" --argjson p7 "$2" --argjson now "$(date +%s)" '
    def iso: todate | sub("Z$"; ".214621+00:00");
    {five_hour: {utilization: $p5, resets_at: ($now + 14400 | iso)},
     seven_day: {utilization: $p7, resets_at: ($now + 518400 | iso)}}' >"$T/live.json"; }
command -v jq >/dev/null && live 20 20
S="$T/state/crew"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

mkdir -p "$T/bin" "$T/root/.claude" "$T/acct" "$T/ws" "$T/other"; git -C "$T/other" init -q
# A fake claude whose `plugin list --json` answers as Claude Code 2.1.348 does (measured): every
# installed entry, whatever project pinned it, with `enabled` from the settings that apply in the
# cwd (the config dir's, then the repo's own). It eats its stdin, as a program in a read loop may.
cat >"$T/bin/fakeclaude" <<'EOF'
#!/bin/sh
cat >/dev/null
[ "$1 $2 $3" = "plugin list --json" ] && [ -z "${FAKE_LIST_FAIL:-}" ] || exit 1
for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" ./.claude/settings.json; do
  [ ! -f "$f" ] || cat "$f"
done | jq -s --slurpfile e "$FAKE_ENTRIES" '(map(.enabledPlugins // {}) | add // {}) as $on
  | $e[0] | map(. + {enabled: ($on[.id] // false)})'
EOF
chmod +x "$T/bin/fakeclaude"
export HI_CLAUDE="$T/bin/fakeclaude" FAKE_ENTRIES="$T/entries.json"
echo '[{"id":"hi-crew@highness","scope":"user"}]' >"$FAKE_ENTRIES"
echo '{"enabledPlugins":{"hi-crew@highness":true}}' >"$T/acct/settings.json"
# The coordinator root is a team's: spec refuses a root with no profile (highness#108).
git -C "$T/root" init -q && echo '{"crew": {"process": "Team process."}}' >"$T/root/.claude/highness.json"
# Fake Orca: worker-start logs its arguments and answers a receipt (or fails when FAKE_FAIL is
# set); the inbox holds one worker_done for dispatch ctx_done; send is a no-op.
cat >"$T/bin/fakeorca" <<'EOF'
#!/bin/sh
case "$1 $2" in
  # From inside a terminal Orca lets it speak only as itself (highness#555).
  "orchestration run-current"|"orchestration worker-start")
    h=$(printf '%s\n' "$@" | sed -n '/^--from$/{n;p;}')
    [ -z "${ORCA_TERMINAL_HANDLE:-}" ] || [ -z "$h" ] || [ "$h" = "$ORCA_TERMINAL_HANDLE" ] \
      || { echo '{"ok":false,"error":{"code":"consumer_fenced"}}'; exit 1; } ;;
esac
# FAKE_DEAF: the error code run-current answers with instead, `mute` for no answer at all.
case "$1 $2" in
  "orchestration worker-start")
    printf '%s\n' "$*" >>"$FAKE_LOG"
    [ -z "${FAKE_FAIL:-}" ] || { echo '{"ok":false,"error":{"message":"no such terminal"}}'; exit 1; }
    n=$(wc -l <"$FAKE_LOG" | tr -d ' ')
    mkdir -p "$FAKE_WS/w$n"
    st=ready; [ -z "${FAKE_UNSEEN:-}" ] || { st=outcome_unknown; echo 'warning: turn_start_unobserved: task typed in' >&2; }
    printf '{"ok":true,"result":{"dispatchId":"ctx_new%s","taskId":"task_%s","runId":"run_aaa111","state":"%s","workspace":"repo1::%s/w%s"}}\n' "$n" "$n" "$st" "$FAKE_WS" "$n" ;;
  "orchestration inbox")
    echo '{"ok":true,"result":{"messages":[{"id":"m1","run_id":"run_aaa111","type":"worker_done","created_at":"2026-01-01T00:00:00Z","subject":"done","payload":"{\"dispatchId\":\"ctx_done\",\"outcome\":\"succeeded\"}"}]}}' ;;
  "orchestration send") printf 'send %s\n' "$*" >>"$FAKE_LOG.send"; echo '{"ok":true}' ;;
  # The Run a terminal is bound to: FAKE_BOUND "<handle> <run>" lines (default term_1 on
  # run_aaa111); a terminal not listed is not live (Orca: stable_pane_required).
  "orchestration run-current")
    [ "${FAKE_DEAF:-}" != mute ] || exit 1
    [ -z "${FAKE_DEAF:-}" ] || { printf '{"ok":false,"error":{"code":"%s"}}\n' "$FAKE_DEAF"; exit 1; }
    r=$(printf '%s\n' "${FAKE_BOUND-term_1 run_aaa111}" | awk -v h="$h" '$1 == h { print $2; exit }')
    [ -n "$r" ] || { echo '{"ok":false,"error":{"code":"stable_pane_required"}}'; exit 1; }
    printf '{"ok":true,"result":{"runId":"%s"}}\n' "$r" ;;
  "orchestration worker-stop") printf '%s\n' "$*" >>"$FAKE_LOG.stop"
    [ -z "${FAKE_STOP_FAIL:-}" ] || { echo '{"ok":false,"error":{"message":"stop_unknown"}}'; exit 1; }
    echo '{"ok":true,"result":{"processAction":"closed_agent_terminal"}}' ;;
  "repo show") case "$*" in
    *id:other*) printf '{"ok":true,"result":{"repo":{"path":"%s"}}}\n' "$FAKE_OTHER" ;;
    *) echo '{"ok":false}'; exit 1 ;; esac ;;
  "account list") if [ -n "${FAKE_ACCOUNTS:-}" ]; then cat "$FAKE_ACCOUNTS"
    else echo '{"ok":true,"result":{"activeAccountId":null,"accounts":[]}}'; fi ;;
  *) echo '{"ok":false}'; exit 1 ;;
esac
EOF
chmod +x "$T/bin/fakeorca"
export FAKE_OTHER="$T/other" ORCA_CLI_COMMAND="$T/bin/fakeorca" FAKE_LOG="$T/starts" FAKE_WS="$T/ws"

# Fake candidates: the command gets the label as $1 and prints the tickets that carry it.
cat >"$T/cands.sh" <<'EOF'
#!/bin/sh
[ "$1" = "${WANT_LABEL:-auto}" ] || exit 0
cat "$CANDS"
EOF
export CANDS="$T/cands"
cat >"$CANDS" <<'EOF'
{"key":"AB-3","title":"Third","url":"https://t/AB-3","created":"2026-01-03"}
{"key":"AB-1","title":"First","url":"https://t/AB-1","created":"2026-01-01"}
{"key":"AB-2","title":"Second","url":"https://t/AB-2","created":"2026-01-02","repo":"id:other"}
EOF

cfg() { # <extra json merged into crew.autostart>
  jq -n --arg root "$T/root" --arg cmd "sh '$T/cands.sh' {{LABEL}}" --argjson x "$1" \
    '{crew: {autostart: ({enabled: true, root: $root, candidates: $cmd, max_active: 2} + $x)}}' >"$HIGHNESS_CONFIG"
}
reset() { rm -rf "$S" "$T/state/register" "$T/state/log.jsonl" "$T/starts" "$T/starts.send" "$T/acct/highness-usage.json"; mkdir -p "$S/handles"; echo term_1 >"$S/handles/run_aaa111"; }
starts() { [ -f "$T/starts" ] && wc -l <"$T/starts" | tr -d ' ' || echo 0; }
started_keys() { [ -f "$T/starts" ] && sed -n 's/.*--name \([^ ]*\) .*/\1/p' "$T/starts" | tr '\n' ' '; }
