# action.sh — sourced by crew.sh: a step that needs a person's yes, run once by the coordinator.
#
# Under Claude Code's auto mode a worker is refused an action whose approval only reached it as a
# relayed message: the classifier sees its own session, and the yes was typed in another one. So
# the worker never runs such a step itself. It prepares it as an action — the exact commands —
# and asks; the coordinator shows the action verbatim with the question, and on yes
# `crew.sh relay` runs it once in the workspace, in the session where the person said yes, records
# the result and wakes the worker with the outcome, not the instruction.
#
# A yes covers what the person was shown: the script and the code it runs, the workspace's HEAD.
# So the head travels with the yes, a compare-and-swap like `gh pr merge --match-head-commit`:
# `action-show` prints the workspace's HEAD now (and the commits since the action was prepared),
# and `relay --action <id> --head <that sha>` runs it only while the workspace's HEAD and the PR's
# head are still that sha. The worker keeps working while the ask waits (a review bot's fix round
# moves HEAD); a head that moved after the show runs nothing and keeps the action prepared, to be
# shown again with the new commits named.
#
#   crew.sh action <KEY> <script-file>   store the script as a new action of <KEY>, at the
#                                        workspace's HEAD; prints its id. Write-once: the stored
#                                        copy is read-only and its sha256 is checked before a run
#   crew.sh action-show <KEY> [<id>]     with <id>: the action, the workspace's HEAD now (to pass
#                                        to relay --head) and the commits since it was prepared,
#                                        then the script verbatim after a `---` line. Changes
#                                        nothing. Without: one line per action, TSV: id, status,
#                                        prepared_at, head
#
# Store: $DIR/actions/<KEY>/<id>.sh (the script) and <id>.json:
#   {id, key, workspace, head, pr, sha256, prepared_at, ran_head,
#    status: prepared | running | applied | failed | refused, rc, ran_at, reason, tail, delivered}
# head is where it was prepared; ran_head the head the person's yes named.
# A run happens at most once: status leaves `prepared` under a mkdir lock before the script
# starts, so a crash mid-run reads `running` and is never run again. A workspace HEAD, or a PR head
# (when the ticket has a PR and its state can be read), that is not the head the yes named stops
# the run before that, under the lock: nothing runs, nothing changes, and relay says why.
# Then, in order: the stored script still has its sha256; and hi-guard, when installed beside
# this plugin, does not deny the script as a Bash command. A check that fails refuses the action:
# nothing runs, and the worker hears why.

act_dir() { printf '%s/actions/%s\n' "$DIR" "$1"; }

act_sha() { # <file>
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

act_meta() { # <KEY> <id>
  case "$2" in ''|*[!A-Za-z0-9-]*) die "bad action id: '$2'" ;; esac
  printf '%s/%s.json\n' "$(act_dir "$1")" "$2"
}

act_set() { # <meta file> <json to merge>; it can carry a run's output: through a pipe, not argv
  local tmp="$1.tmp.$$"
  jq --slurpfile add <(printf '%s' "$2") '. + $add[0]' "$1" >"$tmp" && mv "$tmp" "$1" || { rm -f "$tmp"; return 1; }
}

cmd_action() {
  [ $# -eq 2 ] || die 'usage: action <KEY> <script-file>'
  need_jq
  local key=$1 src=$2 facts ws head pr id d
  keyfile "$key" >/dev/null || exit 2
  [ -s "$src" ] || die "action: no script, or an empty one: $src"
  facts=$(cmd_get "$key") || die "action: no open facts for $key"
  ws=$(printf '%s' "$facts" | jq -r "$WS_PATH")
  [ -z "$ws" ] && ws=$(git rev-parse --show-toplevel 2>/dev/null)
  [ -n "$ws" ] && [ -d "$ws" ] || die "action: $key has no workspace recorded"
  head=$(git -C "$ws" rev-parse HEAD 2>/dev/null) || die "action: cannot read HEAD in $ws"
  pr=$(printf '%s' "$facts" | jq -r '.pr // empty')
  d=$(act_dir "$key"); mkdir -p "$d" || die "action: cannot write $d"
  id="a$(date -u +%Y%m%d%H%M%S)-$$"
  [ ! -e "$d/$id.sh" ] || die "action: $id exists"
  cp "$src" "$d/$id.sh" && chmod a-w "$d/$id.sh" || die "action: cannot store the script"
  jq -n --arg id "$id" --arg key "$key" --arg ws "$ws" --arg head "$head" --arg pr "$pr" \
    --arg sha "$(act_sha "$d/$id.sh")" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{id: $id, key: $key, workspace: $ws, head: $head, pr: $pr, sha256: $sha, prepared_at: $now, status: "prepared"}' \
    >"$d/$id.json" || die "action: cannot write $d/$id.json"
  printf '%s\n' "$id"
}

cmd_action_show() {
  [ $# -ge 1 ] && [ $# -le 2 ] || die 'usage: action-show <KEY> [<id>]'
  need_jq
  local m f
  keyfile "$1" >/dev/null || exit 2
  if [ $# -eq 1 ]; then
    for f in "$(act_dir "$1")"/*.json; do
      [ -f "$f" ] && jq -r '[.id, .status, .prepared_at, .head] | @tsv' "$f"
    done
    return 0
  fi
  m=$(act_meta "$1" "$2"); [ -f "$m" ] || die "action-show: $1 has no action $2"
  local ws prep now
  ws=$(jq -r .workspace "$m"); prep=$(jq -r .head "$m")
  now=$(git -C "$ws" rev-parse HEAD 2>/dev/null) || now=''
  jq -r '"action \(.id) of \(.key): \(.status)", "workspace \(.workspace)", "prepared at HEAD \(.head)",
         (if .pr != "" then "PR \(.pr) (its head must be the same)" else empty end),
         "sha256 \(.sha256)", "prepared \(.prepared_at)"' "$m"
  if [ -z "$now" ]; then
    printf 'HEAD now: unreadable (%s)\n' "$ws"
  else
    printf 'HEAD now %s (relay --head %s)\n' "$now" "$now"
    [ "$now" = "$prep" ] || printf 'HEAD moved since it was prepared at %s: %s\n' "${prep:0:12}" "$(act_moved "$ws" "$prep" "$now")"
  fi
  echo '---'
  cat "${m%.json}.sh"
}

# What moved HEAD from <from> to <to>, on one line: the commits and their diffstat, or that <to>
# does not descend from <from> (history was rewritten).
act_moved() { # <workspace> <from> <to>
  local stat
  if git -C "$1" merge-base --is-ancestor "$2" "$3" 2>/dev/null; then
    stat=$(git -C "$1" diff --shortstat "$2" "$3" | sed 's/^ *//')
    printf '%s commit(s): %s%s' "$(git -C "$1" rev-list --count "$2..$3")" \
      "$(git -C "$1" log --format='%h %s' "$2..$3" | paste -sd ';' - | sed 's/;/; /g')" "${stat:+ ($stat)}"
  else
    printf 'now %s, which does not descend from %s (history rewritten)' \
      "$(git -C "$1" rev-parse --short=12 "$3" 2>/dev/null)" "${2:0:12}"
  fi
}

# hi-guard's hook script, the copy beside this one, when the person runs hi-guard: enabled, or
# unknown (`claude` missing or failing), where the probe errs on the side of the guard. Disabled
# or not installed: none (exit 1), since its rules are not theirs.
act_guard_path() {
  (. "$HERE/hi-lib.sh" && hi_plugin_enabled hi-guard); [ $? -eq 1 ] && return 1
  [ -f "$HERE/guard.sh" ] || return 1
  printf '%s\n' "$HERE/guard.sh"
}

# A run inside crew.sh is a subprocess: no PreToolUse hook sees its commands. So the script is
# put to hi-guard as the Bash command it would have been. A deny refuses the action; an ask does
# not, since the person said yes to this exact text. HI_GUARD_PROBE=1 keeps the probe out of
# hi-guard's denial log: no agent met this decision, and a deny is recorded on the action.
act_guard() { # <script> <workspace>; prints the reason and exit 1 on a deny
  local g out
  # Asked in the workspace: hi-guard may be enabled for that project only.
  g=${HI_GUARD:-$(cd "$2" 2>/dev/null && act_guard_path)} || return 0
  [ -n "$g" ] && [ -f "$g" ] || return 0
  out=$(jq -n --rawfile c "$1" --arg cwd "$2" '{tool_name: "Bash", tool_input: {command: ($c | sub("\n+$"; ""))}, cwd: $cwd}' \
    | (cd "$2" && HI_GUARD_PROBE=1 bash "$g" pretool) 2>/dev/null) || return 0
  printf '%s' "$out" | jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1 || return 0
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason // "hi-guard denied it"'
  return 1
}

# Run one action once, at the head the person's yes named; print the outcome as the worker should
# hear it. Exit 0 once the action is settled (applied, failed or refused); exit 2, with nothing run
# and nothing changed, when it cannot be (no such action, already run, another run holds it, the
# head moved after the person saw it).
act_run() { # <KEY> <id> <head the person was shown>
  local key=$1 id=$2 head=$3 m s ws now pr facts st reason='' out rc tail
  m=$(act_meta "$key" "$id"); s=${m%.json}.sh
  [ -f "$m" ] && [ -f "$s" ] || { printf 'crew: relay: %s has no action %s\n' "$key" "$id" >&2; return 2; }
  mkdir "$m.lock" 2>/dev/null || { printf 'crew: relay: action %s is being run already\n' "$id" >&2; return 2; }
  st=$(jq -r .status "$m")
  if [ "$st" != prepared ]; then
    rmdir "$m.lock"
    printf 'crew: relay: action %s was run already (%s); an action runs once: the worker prepares a new one\n' "$id" "$st" >&2
    return 2
  fi
  ws=$(jq -r .workspace "$m"); pr=$(jq -r '.pr // ""' "$m")
  # The head as the person was shown it, in full (action-show prints it whole; a prefix resolves).
  if [ -d "$ws" ] && out=$(git -C "$ws" rev-parse --verify --quiet "$head^{commit}" 2>/dev/null); then head=$out; fi
  # HEAD moved after the person was shown the action (the worker kept working): their yes does not
  # cover the new commits. Nothing runs and the action stays prepared, to be shown again.
  if [ -d "$ws" ] && now=$(git -C "$ws" rev-parse HEAD 2>/dev/null) && [ "$now" != "$head" ]; then
    rmdir "$m.lock"
    printf 'crew: relay: action %s not run: HEAD moved since it was shown at %s: %s. It is still prepared: show it again (crew.sh action-show %s %s), ask the person in one line, and relay with the new --head\n' \
      "$id" "${head:0:12}" "$(act_moved "$ws" "$head" "$now")" "$key" "$id" >&2
    return 2
  fi
  # The PR's head (when the ticket has a PR and its state can be read) must be it too: a deploy or
  # a merge acts on what was pushed. Not pushed yet: nothing runs, it stays prepared.
  if [ -n "$pr" ] && facts=$(cmd_get "$key" 2>/dev/null) && out=$(pr_state "$facts") \
     && out=$(printf '%s' "$out" | jq -r '.head // empty' 2>/dev/null) && [ -n "$out" ] && [ "$out" != "$head" ]; then
    rmdir "$m.lock"
    printf 'crew: relay: action %s not run: the PR head is %s, not the shown head %s (the worker has not pushed it). It is still prepared: once it is pushed, relay it again\n' \
      "$id" "${out:0:12}" "${head:0:12}" >&2
    return 2
  fi
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  act_set "$m" "$(jq -nc --arg now "$now" --arg h "$head" '{status: "running", ran_at: $now, ran_head: $h}')" || { rmdir "$m.lock"; return 2; }
  rmdir "$m.lock"
  if [ "$(act_sha "$s")" != "$(jq -r .sha256 "$m")" ]; then
    reason='the stored script changed after it was prepared'
  elif [ ! -d "$ws" ]; then
    reason="the workspace $ws is gone"
  elif [ "$(git -C "$ws" rev-parse HEAD 2>/dev/null)" != "$head" ]; then
    reason="the workspace moved from the shown head ${head:0:12} to $(git -C "$ws" rev-parse --short=12 HEAD 2>/dev/null)"
  else
    reason=$(act_guard "$s" "$ws") && reason=''
  fi
  if [ -n "$reason" ]; then
    act_set "$m" "$(jq -nc --arg r "$reason" '{status: "refused", reason: $r}')"
    printf 'hi-crew did NOT run action %s: %s. Nothing ran. If the step is still needed, prepare it again (crew.sh action) and ask again.\n' "$id" "$reason"
    return 0
  fi
  out="$m.out"
  (cd "$ws" && bash -e "$s" </dev/null >"$out" 2>&1); rc=$?
  tail=$(tail -n 20 "$out" 2>/dev/null)
  act_set "$m" "$(jq -nc --argjson rc "$rc" --rawfile t <(printf '%s' "$tail") --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{status: (if $rc == 0 then "applied" else "failed" end), rc: $rc, ran_at: $now, tail: $t}')"
  if [ "$rc" -eq 0 ]; then
    printf 'hi-crew ran action %s once, in this workspace, on the person'"'"'s yes: it succeeded (exit 0). Do not run it again.\n' "$id"
  else
    printf 'hi-crew ran action %s once, in this workspace, on the person'"'"'s yes: it FAILED (exit %s). It is not retried; do not run it yourself. Ask again with a new action if the step is still needed.\n' "$id" "$rc"
  fi
  [ -z "$tail" ] || printf 'Its output, last lines:\n%s\n' "$tail"
  return 0
}

# stranded: the answers no worker will act on, across the open tickets, one JSON object per line:
#   {key, what, ask, dispatch, since, question, workspace, session, body?, action?}
# what is
#   unanswered  asked, and the worker is gone (its Dispatch is not live): `asks` no longer shows it
#   unheard     answered, the worker is gone, and nothing came from its Dispatch after the answer;
#               kept (true) when answers.sh holds it, so the next worker is sent it again
#   undelivered relay kept the answer (answers.sh): the ticket's next worker is sent it when its
#               dispatch is recorded, or `deliver` sends it now; body is it
#   unsent      a reply an older hi-crew kept ($DIR/unsent/<KEY>.jsonl): shown, never sent from here,
#               since it may have been sent by hand; a resume note carries it
#               (with an action, its outcome: the action ran, or was refused, already)
# session is the believed live session in the ticket's workspace (session-state.sh), or "": a
# person may have resumed the work there by hand, and the answer belongs in that session.
# Each line but `undelivered` belongs to the ticket's recorded dispatch: recording the dispatch of a
# new round is what retires it.
cmd_stranded() {
  need_jq
  local m t key d ws sess f kept mine
  m=$(inbox) || exit $?
  cmd_list | while IFS= read -r t; do
    key=$(printf '%s' "$t" | jq -r .key); d=$(printf '%s' "$t" | jq -r '.dispatch // empty')
    ws=$(printf '%s' "$t" | jq -r "$WS_PATH")
    sess=''; if [ -n "$ws" ] && [ -d "$ws" ]; then sess=$(bash "$SESSION_STATE" get "$ws" 2>/dev/null | cut -f3); fi
    mine='[]'; f=$(ans_file "$key")
    [ ! -f "$f" ] || mine=$(jq -sc 'map(select(.status != "superseded") | .ask)' "$f") || mine='[]'
    f="$DIR/unsent/$key.jsonl"; kept='[]'
    if [ -f "$f" ]; then
      kept=$(jq -sc --arg d "$d" --argjson mine "$mine" 'map(select(($d == "" or .dispatch == $d) and (.ask as $a | $mine | index($a) | not)))' "$f") || kept='[]'
      printf '%s' "$kept" | jq -c --arg ws "$ws" --arg s "$sess" '.[]
        | {key, what: "unsent", ask, dispatch, since: .at, question: (.question // ""), workspace: $ws, session: $s, body}
          + (if .action then {action} else {} end)'
    fi
    f=$(ans_file "$key")
    if [ -f "$f" ]; then
      jq -c --arg ws "$ws" --arg s "$sess" 'select(.status == "kept")
        | {key, what: "undelivered", ask, dispatch: .asked_by, since: .at, question, workspace: $ws, session: $s, body}
          + (if .action then {action} else {} end)' "$f"
    fi
    [ -n "$d" ] || continue
    dispatch_live "$d" && continue
    # Only the kept replies' ids, through a pipe: their bodies can be any size.
    printf '%s' "$m" | jq -c --arg d "$d" --arg key "$key" --arg ws "$ws" --arg s "$sess" \
        --slurpfile k <(printf '%s' "$kept" | jq -c 'map(.ask)') --slurpfile mine <(printf '%s' "$mine") "$JQ_ANSWER"'
      . as $m
      | $k[0] as $k | $mine[0] as $mine
      | $m[] | select((.type == "question" or .type == "decision_gate") and .dispatch == $d)
      | select(.id as $id | $k | index($id) | not)
      | . as $q
      | ([ $m[] | select(answers($q)) | .created_at ] | min) as $ans
      | if $ans == null and ($mine | index($q.id)) then empty   # kept, or mailed to the worker
        elif $ans == null then {what: "unanswered", since: $q.created_at}
        # The "lost without reporting" notice Orca sends is not a word from the worker.
        elif ([ $m[] | select(.dispatch == $d and .created_at > $ans and .thread_id != $q.id)
                | select(((.payload // "{}" | fromjson? // {}) .stopReason // "") != "lost") ] | length) == 0
          then {what: "unheard", since: $ans} + (if $mine | index($q.id) then {kept: true} else {} end)
        else empty end
      | {key: $key} + . + {ask: $q.id, dispatch: $d, question: (($q.body // $q.subject // "") | split("\n")[0]),
                          workspace: $ws, session: $s}'
  done
  return 0
}
