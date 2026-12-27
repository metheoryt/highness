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
#   crew.sh action <KEY> <script-file> [<file.json>]
#                                        store the script as a new action of <KEY>, at the
#                                        workspace's HEAD; prints its id. Write-once: the stored
#                                        copy is read-only and its sha256 is checked before a run.
#                                        <file.json>: what the person reads of it, wanted when
#                                        `crew.inbox` is on, and only then (lib/inbox.sh)
#   crew.sh action-show <KEY> [<id>]     with <id>: the action, the workspace's HEAD now (to pass
#                                        to relay --head) and the commits since it was prepared,
#                                        then the script verbatim after a `---` line. Changes
#                                        nothing. Refused (exit 2) while the action is prepared
#                                        and that HEAD is not the PR's head: a yes to it could not
#                                        run. Without: one line per action, TSV: id, status,
#                                        prepared_at, head
#   crew.sh action-check <KEY> <id> [--run <command>]
#                                        the step's independent check, started by the worker before
#                                        it asks: the command, run in the workspace, or, with none, a
#                                        review by a Claude model other than the caller's own. Kept
#                                        on the action; prints the line action-show will print.
#                                        Exit 0 whatever it found
#
# Store: $DIR/actions/<KEY>/<id>.sh (the script), <id>.json.out (its output) and <id>.json:
#   {id, key, workspace, head, pr, sha256, prepared_at, by (the Claude session that did), ran_head,
#    check: null | {head, at, and one of: ran, rc | model, objects, why | none},
#    status: prepared | running | applied | failed | refused | interrupted | settled (never run: why, in reason),
#    item: what the person reads, asked_at (lib/inbox.sh; crew.inbox on),
#    approved: {head, at}, answer, pid, rc, ran_at, reason, tail, delivered}
# head is where it was prepared; approved the person's yes: the head it named (ran_head too) and
# when. answer is that yes as answers.sh keeps it, without the outcome. delivered: absent while the
# run is not settled, false once its outcome is a kept answer, true once the worker got it.
#
# A run: relay holds the ticket's answer lock (ans_lock), checks the workspace's HEAD and the PR's
# head against the yes (not them: nothing runs, nothing changes, and relay says why), and writes
# the yes with status `running`. Then it starts `crew.sh action-run`, detached: a session that ends
# or a tool call that is killed takes the wait down, not the run. The runner claims the record with
# its pid, once, then checks: the stored script still has its sha256; the HEAD; and hi-guard, when
# enabled, does not deny the script as a Bash command. A check that fails refuses the action.
# act_settle is how every run ends: the outcome and the person's words become a kept answer, its
# choices are written, for `deliver` to send. Relay calls it when it still waits, the runner when
# relay is gone, and the watch (act_sweep) when both are.
# A run happens at most once: only `prepared` is ever started, and only an unclaimed `running` is
# ever run. `running` with no process left is `interrupted`: the outcome is unknown, it is never
# run again, and the worker and the coordinator are told to check it.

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
  local item=null
  if [ $# -ge 2 ] && inbox_on; then
    [ $# -eq 3 ] || die 'action: crew.inbox is on, so a step comes with what the person reads of it: action <KEY> <script-file> <file.json>, a JSON object {title, opens, text, undoable, depends_on} (opens: one plain sentence, what this is and what their yes does) and, when there is one, {back}: the exact way back (lib/inbox.sh). Then ask for the yes with: ask <KEY> --action <id>'
    need_jq; item=$(inbox_form action step "$3") || exit 2
  else [ $# -eq 2 ] || die 'usage: action <KEY> <script-file>'; fi
  need_jq
  local key=$1 src=$2 facts ws head pr id d
  keyfile "$key" >/dev/null || exit 2
  [ "$item" = null ] || msg_re action "$key" "$item"
  [ -s "$src" ] || die "action: no script, or an empty one: $src"
  facts=$(cmd_get "$key") || die "action: no open facts for $key"
  ws=$(printf '%s' "$facts" | jq -r "$WS_PATH")
  [ -z "$ws" ] && ws=$(git rev-parse --show-toplevel 2>/dev/null)
  [ -n "$ws" ] && [ -d "$ws" ] || die "action: $key has no workspace recorded"
  head=$(git -C "$ws" rev-parse HEAD 2>/dev/null) || die "action: cannot read HEAD in $ws"
  pr=$(printf '%s' "$facts" | jq -r '.pr // empty')
  d=$(act_dir "$key"); mkdir -p "$d" || die "action: cannot write $d"
  [ "$item" = null ] || item=$(printf '%s' "$item" | jq -c --arg k "$1" --arg r "$(inbox_place "$(facts_root "$facts")")" '{from: {role: "ticket", id: $k}, for: {role: "person"}, title, opens, text, undoable, depends_on, root: $r, folder: "sign"} + (if .back then {back} else {} end) + (if .re then {re} else {} end)')
  id="a$(date -u +%Y%m%d%H%M%S)-$$"
  [ ! -e "$d/$id.sh" ] || die "action: $id exists"
  cp "$src" "$d/$id.sh" && chmod a-w "$d/$id.sh" || die "action: cannot store the script"
  jq -n --arg id "$id" --arg key "$key" --arg ws "$ws" --arg head "$head" --arg pr "$pr" \
    --arg sha "$(act_sha "$d/$id.sh")" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg by "${CLAUDE_CODE_SESSION_ID:-}" --argjson item "$item" \
    '{id: $id, key: $key, workspace: $ws, head: $head, pr: $pr, sha256: $sha, prepared_at: $now, by: $by, status: "prepared"} + (if $item == null then {} else {item: $item} end)' \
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
  local ws prep now out
  ws=$(jq -r .workspace "$m"); prep=$(jq -r .head "$m")
  now=$(git -C "$ws" rev-parse HEAD 2>/dev/null) || now=''
  if [ "$(jq -r .status "$m")" = prepared ] && [ -n "$now" ] && out=$(act_unpushed "$1" "$m" "$now"); then
    die "action-show: $2 cannot run yet: $out. Do not ask the person: their yes could not run. Once the worker has pushed, show it again"
  fi
  jq -r '"action \(.id) of \(.key): \(.status)", "workspace \(.workspace)", "prepared at HEAD \(.head)",
         (if .pr != "" then "PR \(.pr) (its head must be the same)" else empty end),
         "sha256 \(.sha256)", "prepared \(.prepared_at)",
         (if .approved then "approved \(.approved.at) at HEAD \(.approved.head): the yes is given, do not ask for it again" else empty end),
         (if .status == "interrupted" then "outcome unknown: \(.reason)" else empty end)' "$m"
  [ "$(jq -r .status "$m")" != running ] || act_alive "$m" \
    || echo 'its process is gone: outcome unknown; the watch (or the same relay again) reports it'
  if [ -z "$now" ]; then
    printf 'HEAD now: unreadable (%s)\n' "$ws"
  else
    printf 'HEAD now %s (relay --head %s)\n' "$now" "$now"
    [ "$now" = "$prep" ] || printf 'HEAD moved since it was prepared at %s: %s\n' "${prep:0:12}" "$(act_moved "$ws" "$prep" "$now")"
  fi
  act_check_line "$m" "$now"
  echo '---'
  cat "${m%.json}.sh"
}

# The independent check of a prepared action (highness#501; the rule: docs/domain.md, Irreversible
# action). The worker starts it, before its ask; the result is written here, by the script that ran
# it, never retold by the worker, and action-show prints it with the step. It advises: a missing or
# a failed check never stops the show, the ask or the run.
cmd_action_check() {
  local usage='usage: action-check <KEY> <id> [--run <command>]' m ws head cmd='' out rc
  case $# in 2) ;; 4) [ "$3" = --run ] && [ -n "$4" ] || die "$usage"; cmd=$4 ;; *) die "$usage" ;; esac
  need_jq
  keyfile "$1" >/dev/null || exit 2
  m=$(act_meta "$1" "$2"); [ -f "$m" ] || die "action-check: $1 has no action $2"
  [ "$(jq -r .status "$m")" = prepared ] || die "action-check: $2 was run already"
  [ "$(act_sha "${m%.json}.sh")" = "$(jq -r .sha256 "$m")" ] || die 'action-check: the stored script changed after it was prepared'
  ws=$(jq -r .workspace "$m")
  head=$(git -C "$ws" rev-parse HEAD 2>/dev/null) || die "action-check: cannot read HEAD in $ws"
  # Whatever cuts this one short leaves no result of an earlier check standing as its own.
  act_note "$m" '{"check": null}' || die "action-check: cannot write $m"
  if [ -n "$cmd" ]; then
    # In the worker's own tool call it is only an argument: hi-guard judges it as a command here.
    if ! out=$(act_guard <(printf '%s\n' "$cmd") "$ws" ask); then
      act_note "$m" "$(jq -nc --arg w "the check command was not run: $out" '{check: {none: $w}}')"
      die "action-check: not run: $out. Check it with another command, or without --run: another Claude model reviews the step"
    fi
    out=$(cd "$ws" && bash -c "$cmd" </dev/null 2>&1); rc=$?
    [ -z "$out" ] || printf '%s\n' "$out" | tail -n 20
    out=$(jq -nc --arg c "$cmd" --argjson rc "$rc" '{ran: $c, rc: $rc}')
  else
    out=$(act_review "$m" "$ws")
  fi
  act_note "$m" "$(printf '%s' "$out" | jq -c --arg h "$head" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{check: (. + {head: $h, at: $now})}')" \
    || die "action-check: cannot write $m"
  act_check_line "$m" "$(git -C "$ws" rev-parse HEAD 2>/dev/null)"
}

# act_set under the record's lock: a person's yes may be written to it meanwhile.
act_note() { act_lock "$1" || return 1; act_set "$1" "$2"; local rc=$?; act_unlock "$1"; return "$rc"; }

# One line on an action's check, for the person. A check counts for the HEAD it ran at: before the
# yes that is the HEAD now, after it the one the yes named.
act_check_line() { # <meta> <HEAD now>
  jq -r --arg now "$2" 'def line: gsub("[[:cntrl:]]+"; " ") | if length > 400 then .[:400] + "…" else . end;
    (.approved.head // $now) as $h | .check as $c
    | (if $c == null then "NOT INDEPENDENTLY CHECKED: no check was run"
       elif $c.none then "NOT INDEPENDENTLY CHECKED: \($c.none)"
       elif $c.ran then "checked by running `\($c.ran | if length > 200 then .[:200] + "…" else . end)`: " + (if $c.rc == 0 then "it passed" else "it FAILED (exit \($c.rc))" end)
       else "reviewed by \($c.model), another Claude model (weaker than a check that runs: the models may share blind spots): "
         + (if $c.objects then "it OBJECTS: " else "no objection: " end) + $c.why end) as $l
    | if $c == null or $c.none or $c.head == $h then $l
      else "NOT INDEPENDENTLY CHECKED at this HEAD: it moved since the check at \($c.head[:12]), which said: \($l)" end
    | line' "$1"
}

# act_review <meta> <workspace>: a review by a Claude model that did not work on the step, as JSON:
# {model, objects, why}, or {none: why there was none}. The makers are the session that prepared it
# and the caller's (a new worker can take over): every model family their transcripts show answered
# there is out, since a session can switch models half way. Opus or Fable, whichever is left (the owner's choice, 2026-12-22).
# It may cost nothing beyond the plan: with extra usage on, `claude -p` bills credits without asking.
# So the keys and providers that would bill elsewhere are unset, and the plan's own figures must show
# room; Fable is in the plan only when it has a weekly window of its own there (highness#390). Figures
# that cannot be read are said as that, never as a plan with no room (highness#511).
# No settings are loaded: a project's could bring hooks, or another key.
act_review() (
  m=$1 ws=$2
  none() { jq -nc --arg w "$1" '{none: $w}'; exit 0; }
  made=''
  for s in "$(jq -r '.by // ""' "$m")" "${CLAUDE_CODE_SESSION_ID:-}"; do
    t=$(transcript_of "$ws" "${s:--}") || none 'the session that prepared it was not found, so neither was its model'
    t=$(jq -r 'select(.type == "assistant" and .isSidechain != true) | .message.model // empty | select(. != "<synthetic>")' "$t" 2>/dev/null | sort -u)
    [ -n "$t" ] || none 'the model that prepared it is unknown'
    made="$made $t"
  done
  case "$made" in
    *opus*fable*|*fable*opus*) none 'both Opus and Fable worked on it, and no other model may review it' ;;
    *opus*) f=fable ;;
    *) f=opus ;;
  esac
  . "$HERE/account-health.sh"
  ah_plan_only
  d=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
  account_health "$d"
  case "$AH_STATE" in
    ok) ;;
    unknown) none "the Claude plan's usage figures could not be read, so whether it has room for a review by $f is not known ($AH_DETAIL)" ;;
    *) none "the Claude account cannot run a review by $f now: $AH_STATE ($AH_DETAIL)" ;;
  esac
  ah_limits "$d" "$f"
  case "$AH_LIMIT" in
    room) ;;
    none) [ "$f" != fable ] || none 'the Claude plan does not include fable, the one model left to review it' ;;
    spent) none "the Claude plan's weekly window for $f, the one model left to review it, is spent" ;;
    near) none "the usage endpoint does not answer, and the last figure for $f's own window ($AH_LIMIT_DETAIL) is too close to its limit to rely on" ;;
    *) none "the room left for $f in the Claude plan could not be read from the usage endpoint (${AH_LIMIT_DETAIL:-it answered in another shape})" ;;
  esac
  . "$HERE/hi-lib.sh"
  w=$(mktemp -d "${TMPDIR:-/tmp}/hi-check.XXXXXX") || none 'no temporary directory'
  trap 'rm -rf "$w"' EXIT
  { jq -r --arg h "$(git -C "$ws" rev-parse HEAD)" '"The step is for \(.key)" + (if .pr != "" then ", pull request \(.pr)" else "" end)
      + ". The workspace is at commit \($h); hi-crew runs the script there only while it still is, under `bash -e`. The script:\n"' "$m"
    cat "${m%.json}.sh"; } >"$w/in"
  cd "$ws" || none 'the workspace is gone'
  lang=$(person_language)   # `why` is what the person reads of it
  HI_THREADS_INNER=1 timed "${HI_CHECK_TIMEOUT:-540}" claude -p --model "$f" --output-format json --no-session-persistence \
    --tools 'Read,Grep,Glob' --strict-mcp-config --setting-sources '' --settings '{"disableAllHooks":true}' \
    --system-prompt "$(cat "$HERE/check-prompt.md")${lang:+$NL${NL}But write \`why\` in $lang; names, commands, paths and quoted words stay as they are.}" <"$w/in" >"$w/raw" 2>/dev/null
  rc=$?
  [ "$rc" != 124 ] || none "the review by $f took too long"
  # Who answered is read from the reply, not from what was asked for: Claude Code can fall back.
  jq -sce --arg f "$f" '
    flatten | map(select(type == "object" and .type == "result")) | last | select(.is_error != true)
    | (.modelUsage | keys) as $used | select(all($used[]; contains($f) or contains("haiku")))   # haiku: its small helper calls
    | ($used | map(select(contains($f))) | first // empty) as $model
    | .result | strings | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson?
    | select((.objects | type) == "boolean" and (.why | type) == "string" and .why != "")
    | {model: $model, objects, why}' "$w/raw" 2>/dev/null || none "the review by $f gave no usable answer (exit $rc)"
)

# act_unpushed <KEY> <meta> <head>: exit 0, saying why, when the ticket's PR is not at <head>: a
# deploy or a merge acts on what was pushed. No PR, or one whose head cannot be read: exit 1.
act_unpushed() {
  local ws facts pr
  [ "$(jq -r '.pr // ""' "$2")" != '' ] && facts=$(cmd_get "$1" 2>/dev/null) || return 1
  pr=$(pr_state "$facts" | jq -r '.head // empty' 2>/dev/null) || return 1
  [ -n "$pr" ] && [ "$pr" != "$3" ] || return 1
  ws=$(jq -r .workspace "$2")
  if git -C "$ws" merge-base --is-ancestor "$pr" "$3" 2>/dev/null; then
    printf 'the PR head is %s, and the workspace is %s commit(s) ahead of it at %s, not pushed: push first' \
      "${pr:0:12}" "$(git -C "$ws" rev-list --count "$pr..$3")" "${3:0:12}"
  else
    printf 'the PR head is %s, not the workspace HEAD %s: push first, or bring the workspace to the PR head' "${pr:0:12}" "${3:0:12}"
  fi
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
# not, since the person said yes to this exact text. A check command (`ask`) has no such yes, and
# no one to ask here, so for it an ask refuses too (highness#613). HI_GUARD_PROBE=1 keeps the probe out of
# hi-guard's denial log: no agent met this decision, and a deny is recorded on the action.
act_guard() { # <script> <workspace> [ask]; prints the reason and exit 1 on a deny, with `ask` on an ask too
  local g out d
  # Asked in the workspace: hi-guard may be enabled for that project only.
  g=${HI_GUARD:-$(cd "$2" 2>/dev/null && act_guard_path)} || return 0
  [ -n "$g" ] && [ -f "$g" ] || return 0
  out=$(jq -n --rawfile c "$1" --arg cwd "$2" '{tool_name: "Bash", tool_input: {command: ($c | sub("\n+$"; ""))}, cwd: $cwd}' \
    | (cd "$2" && HI_GUARD_PROBE=1 bash "$g" pretool) 2>/dev/null) || return 0
  d=$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null) || return 0
  case "$d${3:-}" in
    deny*) printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason // "hi-guard denied it"' ;;
    askask) printf '%s' "$out" | jq -r '"hi-guard leaves it to the person: \(.hookSpecificOutput.permissionDecisionReason // "it gave no reason")"' ;;
    *) return 0 ;;
  esac
  return 1
}

# The record's own short lock, around a status change. A holder that died is taken over.
act_lock() { # <meta>
  local n=0
  until mkdir "$1.lock" 2>/dev/null; do
    [ -z "$(find "$1.lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] || { rmdir "$1.lock" 2>/dev/null; continue; }
    n=$((n + 1)); [ "$n" -le 50 ] || return 1
    sleep 0.1
  done
}
act_unlock() { rmdir "$1.lock" 2>/dev/null; }

# Whether <pid> is the runner of <id>: its arguments name it, so a reused pid is not taken for it.
act_is_runner() { # <pid> <id>
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  case "$(ps -ww -p "$1" -o args= 2>/dev/null)" in *action-run*"$2"*) return 0 ;; esac
  return 1
}

# Whether a run still goes on: its runner, or the script itself, which can outlive a killed runner
# (and is all there is to see of a run an older hi-crew started).
act_alive() { # <meta>
  local id; id=$(jq -r .id "$1")
  act_is_runner "$(jq -r '.pid // ""' "$1")" "$id" && return 0
  ps -A -ww -o args= 2>/dev/null | grep -F -- "bash -e " | grep -F -- "/$id.sh" | grep -Fv 'grep -F' >/dev/null
}

# act_approve <KEY> <id> <head the person was shown> <answer json>: write the yes on the action and
# mark it running. Exit 2, with nothing changed, when it cannot run: no such action, run already, or
# the head moved after the person saw it.
act_approve() {
  local key=$1 id=$2 head=$3 m ws now st out
  m=$(act_meta "$key" "$id")
  [ -f "$m" ] && [ -f "${m%.json}.sh" ] || { warn "relay: $key has no action $id"; return 2; }
  ws=$(jq -r .workspace "$m")
  # The head as the person was shown it, in full (action-show prints it whole; a prefix resolves).
  if [ -d "$ws" ] && out=$(git -C "$ws" rev-parse --verify --quiet "$head^{commit}" 2>/dev/null); then head=$out; fi
  # HEAD moved after the person was shown the action (the worker kept working): their yes does not
  # cover the new commits. Nothing runs and the action stays prepared, to be shown again.
  if [ -d "$ws" ] && now=$(git -C "$ws" rev-parse HEAD 2>/dev/null) && [ "$now" != "$head" ]; then
    warn "relay: action $id not run: HEAD moved since it was shown at ${head:0:12}: $(act_moved "$ws" "$head" "$now"). It is still prepared: show it again (crew.sh action-show $key $id), ask the person in one line, and relay with the new --head"
    return 2
  fi
  if out=$(act_unpushed "$key" "$m" "$head"); then
    warn "relay: action $id not run: $out. It is still prepared: once it is pushed, relay it again"
    return 2
  fi
  act_lock "$m" || { warn "relay: action $id is being run already"; return 2; }
  st=$(jq -r .status "$m")
  if [ "$st" != prepared ]; then
    act_unlock "$m"
    warn "relay: action $id was run already ($st); an action runs once: the worker prepares a new one"
    return 2
  fi
  act_set "$m" "$(printf '%s' "$4" | jq -c --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg h "$head" \
    '{status: "running", ran_at: $now, ran_head: $h, approved: {head: $h, at: $now}, answer: .}')" || { act_unlock "$m"; return 2; }
  act_unlock "$m"
}

# act_start <KEY> <id>: start the runner, detached: in a session (or, with no setsid, a process
# group) of its own and no child of this shell, so whatever ends the caller leaves it. Prints its pid.
act_start() {
  (
    if [ "${HI_ACTION_SETSID:-1}" != 0 ] && command -v setsid >/dev/null 2>&1; then
      setsid nohup bash "$HERE/crew.sh" action-run "$1" "$2" "$$" </dev/null >/dev/null 2>&1 &
    else
      set -m 2>/dev/null
      nohup bash "$HERE/crew.sh" action-run "$1" "$2" "$$" </dev/null >/dev/null 2>&1 &
    fi
    printf '%s\n' "$!"
  )
}

# action-run <KEY> <id> <relay's pid>: the runner; only act_start calls it. It runs nothing unless
# it is the first to claim a `running` record.
cmd_action_run() {
  [ $# -eq 3 ] || die 'action-run is started by relay --action'
  local key=$1 id=$2 m s ws head reason='' rc
  m=$(act_meta "$key" "$id"); s=${m%.json}.sh
  act_lock "$m" || exit 1
  jq -e '.status == "running" and .approved != null and .pid == null' "$m" >/dev/null 2>&1 \
    && act_set "$m" "{\"pid\": $$}" || { act_unlock "$m"; exit 1; }
  act_unlock "$m"
  ws=$(jq -r .workspace "$m"); head=$(jq -r .approved.head "$m")
  if [ "$(act_sha "$s")" != "$(jq -r .sha256 "$m")" ]; then
    reason='the stored script changed after it was prepared'
  elif [ ! -d "$ws" ]; then
    reason="the workspace $ws is gone"
  else
    reason=$(act_guard "$s" "$ws") && reason=''
    [ -n "$reason" ] || [ "$(git -C "$ws" rev-parse HEAD 2>/dev/null)" = "$head" ] \
      || reason="the workspace moved from the shown head ${head:0:12} to $(git -C "$ws" rev-parse --short=12 HEAD 2>/dev/null)"
  fi
  if [ -n "$reason" ]; then
    act_set "$m" "$(jq -nc --arg r "$reason" '{status: "refused", reason: $r}')"
  else
    (cd "$ws" && bash -e "$s" </dev/null >"$m.out" 2>&1); rc=$?
    act_set "$m" "$(jq -nc --argjson rc "$rc" --rawfile t <(act_tail "$m") --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      '{status: (if $rc == 0 then "applied" else "failed" end), rc: $rc, ran_at: $now, tail: $t}')"
  fi
  # Relay still waits: it settles the run, in the session where the person said yes.
  ! kill -0 "$3" 2>/dev/null || exit 0
  # It is gone, and its terminal may be too: speak from the coordinator's kept one, as the watch does.
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  export HI_NO_BIND=1
  act_settle "$key" "$id" && act_tell "$key" "$id"
}

act_tail() { printf '%s' "$(tail -n 20 "$1.out" 2>/dev/null)"; } # <meta>

# The outcome, as the worker should hear it.
act_outcome() { # <meta>
  jq -r 'def once: "hi-crew ran action \(.id) once, in this workspace, on the person'"'"'s yes: ";
    (if .status == "applied" then once + "it succeeded (exit 0). Do not run it again."
     elif .status == "failed" then once + "it FAILED (exit \(.rc)). It is not retried; do not run it yourself. Ask again with a new action if the step is still needed."
     elif .status == "refused" then "hi-crew did NOT run action \(.id): \(.reason). Nothing ran. If the step is still needed, prepare it again (crew.sh action) and ask again."
     else "OUTCOME UNKNOWN: hi-crew started action \(.id) at \(.ran_at) on the person'"'"'s yes, and \(.reason). It may have taken effect in full, in part or not at all. Check what it did before anything else; never run it again yourself. Prepare a new action only for what your check shows is still needed."
     end),
    (if (.tail // "") != "" then "Its output, last lines:\n\(.tail)" else empty end)' "$1"
}

act_unsettled='(.status == "running" or (.approved != null and .delivered == null))'

# act_pending [<KEY>]: the actions with a yes whose outcome is not a kept answer yet, TSV: key, id,
# the ask the yes answered (the action's id when there was none).
act_pending() {
  local f
  for f in "$DIR"/actions/${1:-*}/*.json; do
    [ -f "$f" ] && jq -r "select($act_unsettled)"' | [.key, .id, .answer.ask // .id] | @tsv' "$f" 2>/dev/null
  done
  return 0
}

# act_settle <KEY> <id>: turn a run that ended into a kept answer, for `deliver` to send. Exit 3 while it
# still goes on; 0 once its outcome is kept; 4 when it was before; 1 when that failed (call it again).
# Safe to repeat. An action run by an older hi-crew has no yes stored: its worker gets the outcome
# alone, and a ticket closed since gets nothing.
act_settle() (
  key=$1 id=$2; m=$(act_meta "$key" "$id")
  ans_lock "$key" || exit 1
  if [ "$(jq -r .status "$m")" = running ]; then
    ! act_alive "$m" || exit 3
    act_lock "$m" || exit 1
    # The runner can have ended, or claimed the record, since: only what is still so is interrupted.
    if [ "$(jq -r .status "$m")" = running ]; then
      if act_alive "$m"; then act_unlock "$m"; exit 3; fi
      act_set "$m" "$(jq -nc --rawfile t <(act_tail "$m") \
        '{status: "interrupted", reason: "its process is gone without recording a result", tail: $t}')" || { act_unlock "$m"; exit 1; }
    fi
    act_unlock "$m"
  fi
  jq -e "$act_unsettled or (.status == \"interrupted\" and .delivered == null)" "$m" >/dev/null || exit 4
  if jq -e '.answer == null' "$m" >/dev/null && ! cmd_get --last "$key" >/dev/null 2>&1; then
    act_set "$m" '{"delivered": false}'; exit
  fi
  line=$(jq -c --rawfile o <(act_outcome "$m") '
    (.answer // {id: "\(.id)-\(.ran_at)", key, at: .ran_at, ask: .id, action: .id, body: "", choices: [],
                 question: "the outcome of action \(.id)", ask_body: "", status: "kept"})
    | .body = ($o | sub("\n$"; "")) + (if .body == "" then "" else
        "\n\nThe person'"'"'s reply, for context (the step above is done with; do not run it yourself):\n" + .body end)
    | .body as $b | .choices |= map(.sent = $b)' "$m") || exit 1
  # Kept before its choices are written, as in relay; each step is skipped when it was done.
  [ -f "$(ans_file "$key")" ] && jq -e --arg i "$(printf '%s' "$line" | jq -r .id)" 'select(.id == $i)' "$(ans_file "$key")" >/dev/null \
    || ans_put "$key" "$line" || exit 1
  ans_choices "$key" "$line" || exit 1
  act_set "$m" '{"delivered": false}'
)

# One line on how a run ended, for the person.
act_said() { # <meta>
  jq -r '"action \(.id) " + (if .status == "applied" then "ran: it succeeded"
    elif .status == "failed" then "ran: it FAILED (exit \(.rc))"
    elif .status == "refused" then "was not run: \(.reason)"
    elif .status == "running" then "runs now, on the yes given \(.approved.at // .ran_at)"
    elif .status == "settled" then "was settled: \(.reason)"
    else "was cut off: outcome unknown, check what it did; it is not run again" end)' "$1"
}

# Send the outcome of a run no session waited for, and tell the coordinator.
act_tell() { # <KEY> <id>
  local m; m=$(act_meta "$1" "$2")
  # The event first: once kept it is told whatever hangs, and the answer is kept already.
  EV_CAUSE=$(jq -r 'if .status == "applied" then "news" else "action \(.id)" end' "$m") \
    event_kept "${HI_WATCH_LIMIT:-60}" "$1" "$(jq -r '.answer.run // ""' "$m" | grep . || cmd_get --any --last "$1" 2>/dev/null | jq -r '.run // empty')" \
    "$(jq -r .workspace "$m")" "$(act_said "$m")" '' "action $2"
  # Cut off, it lets go of the ticket's answers, which `relay` waits for. It may have been sent then, and is
  # sent again with the next round: told twice rather than lost.
  timed "${HI_ACTION_TELL_LIMIT:-120}" deliver "$1" </dev/null
}

# The watch's part: settle what neither relay nor the runner did. It never runs an action. Detached from
# the look, whose end does not cut it off: an action settled and not told yet would be told to no one.
act_tick() {
  act_pending | while IFS="$TAB" read -r key id ask; do act_alive "$(act_meta "$key" "$id")" || echo "$id"; done | grep . >/dev/null || return 0
  watch_detach bash "$HERE/crew.sh" action-sweep
}
cmd_action_sweep() {
  need_jq
  HI_NO_BIND=1; export HI_NO_BIND
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  mkdir -p "$DIR/watch" && runner_lock "$DIR/watch/actions.lock" || return 0
  act_sweep
}
act_sweep() {
  local key id ask
  act_pending | while IFS="$TAB" read -r key id ask; do
    ! act_alive "$(act_meta "$key" "$id")" || continue
    act_settle "$key" "$id" </dev/null && act_tell "$key" "$id" </dev/null
  done
}

# act_wait <KEY> <id> <pid>: wait for the runner, at most HI_ACTION_WAIT seconds (default 100, under
# a tool call's default limit). Exit 3 when it still runs.
act_wait() {
  local end=$((SECONDS + ${HI_ACTION_WAIT:-100})) m; m=$(act_meta "$1" "$2")
  while kill -0 "$3" 2>/dev/null; do
    # Claimed, and no longer the runner: ended, its pid reused or not reaped yet.
    ! jq -e '.pid != null' "$m" >/dev/null 2>&1 || act_is_runner "$3" "$2" || return 0
    # Not left before the runner claimed the record: with no pid there it would read as dead.
    if [ "$SECONDS" -ge "$end" ] && { jq -e '.pid != null' "$m" >/dev/null 2>&1 || [ "$SECONDS" -ge $((end + 20)) ]; }; then
      [ "$(jq -r .status "$m")" = running ] && return 3
    fi
    sleep 0.1
  done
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
  local m t key d ws sess f kept mine unread=''
  m=$(inbox) && [ -n "$m" ] || die 'stranded: the register or Orca'"'"'s inbox could not be read, so what waits is not known'
  register_whole stranded || unread=1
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
        --slurpfile k <(printf '%s' "$kept" | jq -c 'map(.ask)') --slurpfile mine <(printf '%s' "$mine") --slurpfile gone <(inbox_gone "$key") "$JQ_ANSWER$JQ_ITEM"'
      . as $m
      | $k[0] as $k | $mine[0] as $mine
      | $m[] | select((.type == "question" or .type == "decision_gate") and .dispatch == $d and (settled($gone[0] // []) | not))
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
  [ -z "$unread" ]
}
