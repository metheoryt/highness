# _pass.sh — the shared start of the pass*_test.sh files: the watch holds a Run itself (lib/pass.sh, highness#660),
# over the fake Orca of _restart.sh.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_restart.sh"
export HI_WATCH_FOREGROUND=1 HI_CLOSEOUT_FOREGROUND=1 HI_PASS_SETTLE=600 HI_NOTIFY=true
T=$(cd "$T" && pwd -P)
TAB=$(printf '\t')
unset CLAUDE_CODE_SESSION_ID

# on [<jq update>]: the person's own file with the setting; autostart on, over candidates of $CANDS.
on() {
  jq -n --arg c "cat '$T/pr/'\$(basename {{PR}})" --arg root "$T/root" --arg cmd "sh '$T/cands.sh' {{LABEL}}" "
    {crew: {pr_state: \$c, unattended: true, inbox: true, close_out: true,
      autostart: {enabled: true, root: \$root, candidates: \$cmd, max_active: 2}}} | ${1:-.}" >"$HIGHNESS_CONFIG"
}
# alone: no chat is open, and nothing waits to start.
alone() { world; rm -f "$T/live/term_a" "$T/live/term_b"; : >"$CANDS"; on "${1:-.}"; }
P() { cat "$S"/pass/*.json 2>/dev/null; }
prun() { P | jq -r '.run // empty'; }
pane() { P | jq -r '.handle // empty'; }
panes() { cat "$T/panes" 2>/dev/null | grep -c .; }
held_by() { cat "$T/bound/$1" 2>/dev/null; }
box() { case "${1:-}" in show|move|seen) bash "$C" inbox "$@" 2>&1 ;; *) bash "$C" inbox --root "$T/root" "$@" 2>&1 ;; esac; }
count() { box --count; }
stands() { cat "$S"/inbox/*/s-*.json 2>/dev/null | jq -r 'select(.closed == null) | .title'; }
log() { cut -f2,5,6 "$W/events" 2>/dev/null; }
# The pane's process runs while its tab is live, unless $T/shell.<handle> says a restart left a bare shell there.
export FAKE_PS; FAKE_PS=$(command -v ps)
cat >"$T/bin/ps" <<'SH'
#!/bin/sh
"$FAKE_PS" "$@"; rc=$?   # and the panes
[ "$1" != -A ] || { n=0; while IFS= read -r l; do n=$((n + 1)); [ ! -e "$FAKE_T/live/term_p$n" ] || [ -e "$FAKE_T/shell.term_p$n" ] || printf '%s\n' "$l" | sed "s/.*--command exec //; s/'//g; s/ --json$//"; done; } <"$FAKE_T/panes" 2>/dev/null
exit $rc
SH
chmod +x "$T/bin/ps"; export PATH="$T/bin:$PATH"
# chat: a session of the person is open, term_a, with a Run of its own; as_a: a command from it.
chat() { : >"$T/live/term_a"; printf term_a >"$T/bound/run_a"; echo term_a >"$S/handles/run_a"; }
as_a() { (cd "$T/root" && ORCA_TERMINAL_HANDLE=term_a bash "$C" "$@"); }
# ticket <key>: started from the chat; its Dispatch in D, its pull request open.
ticket() {
  mkdir -p "$T/ws/$1"; printf 'Do it.\n' >"$T/spec"
  as_a start "$1" --title "By hand" --spec-file "$T/spec" --repo "path:$T/root" --base main --workspace "$T/ws/$1" --root "$T/root" --decided >/dev/null 2>"$T/err" || cat "$T/err"
  D=$(bash "$C" get --last "$1" | jq -r .dispatch); echo '{"state":"open"}' >"$T/pr/$1"
  bash "$C" record "$1" "{\"pr\":\"https://forge/pr/$1\"}"
}
pr() { echo "{\"state\":\"$2\"}" >"$T/pr/$1"; }
