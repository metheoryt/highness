# closeout.sh — sourced by crew.sh: a ticket whose pull request merged and whose worker reported is closed
# out by the watch, with no chat (highness#619). Off unless `crew.close_out` is true in the person's own
# file: a repo's file never turns it on, and an update alone closes nobody's tickets.
#
# The watch starts `close-out` detached: a removal runs the repo's teardown, longer than a look may
# take. One runner at a time takes the open tickets whose merge the watch has seen (and told) one by one:
#
#   1. held     a question with no answer, an answer not delivered or a prepared step still waits for
#               the person (a step runs in the workspace): nothing is touched, and it is told once
#   2. tracker  a GitHub issue its merged PR is recorded as closing, still open and never reopened, is
#               closed; the label for work in progress comes off, open or closed. Any other tracker is
#               left alone, as `close` leaves it
#   3. place    the workspace goes through `release`, never by force; else it stays and is named
#   4. told     one event with what was done and the worker's whole report: what it leaves for the
#               person is theirs, and once closed `reports` no longer finds it. Kept on disk first
#   5. close    `close`, last: until then the ticket is open, and the next look does it all again. Each
#               step finds what an earlier one did and passes on
#
# Under a Run the watch holds itself (pass.sh) a ticket that ends with no pull request ("already done", "stopped",
# an investigation) goes the same way, once its forge says there is none. Its issue is never closed: the log
# says so, and with nothing said on it about what it waits for it is an item. Its workspace goes only when
# clean and holding no commit the trunk lacks.
#
# A worker that has not reported is lost.sh's; one that reported a failure stays with the coordinator.
# What cannot be read, and a busy worker, wait for the next look. A chat may do the same by hand at any
# moment: `release` takes a workspace that is gone, and the close is of this start of the ticket only.
#
#   $DIR/watch/<KEY>.closeout   lines, each with the Dispatch it is about: `try <dispatch>`, a look that
#                               could not finish, and `place <dispatch>`, one that could not remove the
#                               workspace (three at most of each); `<tag> <dispatch>`, what was told

closeout_on() { [ "$(bash "$CONFIG" get --user '.crew.close_out' 2>/dev/null)" = true ]; }

# closeout_due: the open tickets the watch has seen merged, and those under a Run of its own (pass.sh) whose
# worker reported with no pull request, one facts line each. Asks no one.
closeout_due() {
  cmd_list --last </dev/null | jq -c 'select((.worker_kind // "ticket") == "ticket" and (.dispatch // "") != ""
      and (.run // "") != "" and (.starting | type) != "object" and .take_failed == null)' \
    | while IFS= read -r t; do
      if [ -z "$(fact "$t" pr)" ]; then
        # Its worker told its end (pass_mail), and there is no pull request to wait for. A ticket started before
        # the watch held its Run stays with the person, as it was started.
        [ "$(fact "$t" unattended)" != true ] || [ ! -f "$DIR/watch/$(fact "$t" key).mail" ] || ! pass_is "$(fact "$t" run)" || printf '%s\n' "$t"
        continue
      fi
      jq -e --arg pr "$(fact "$t" pr)" '.state == "merged" and .pr == $pr' "$DIR/watch/$(fact "$t" key).json" >/dev/null 2>&1 \
        && printf '%s\n' "$t"
    done
  return 0
}

# closeout_tick: the watch's part, after its look at the tickets.
closeout_tick() {
  closeout_on && [ -n "$(closeout_due)" ] || return 0
  HI_WATCH_FOREGROUND=${HI_CLOSEOUT_FOREGROUND:-${HI_WATCH_FOREGROUND:-}} watch_detach bash "$HERE/crew.sh" close-out
}

cmd_close_out() {
  need_jq
  local w="$DIR/watch" t all
  closeout_on || die 'close-out: crew.close_out is not true in your own highness config: nothing done'
  HI_NO_BIND=1; export HI_NO_BIND
  unset ORCA_TERMINAL_HANDLE ORCA_AGENT_SESSION_ID
  mkdir -p "$w"
  # Out of any workspace: one is not removed from under the process that stands in it.
  cd "$DIR" || return 1
  watch_lock "$w/closeout.lock" || return 0
  trap '[ "$(cat "$DIR/watch/closeout.lock/pid" 2>/dev/null)" != "$$" ] || rm -rf "$DIR/watch/closeout.lock"' EXIT
  all=$(closeout_due)
  while IFS= read -r t; do
    [ -z "$t" ] || closeout_one "$t" </dev/null
  done <<EOT
$all
EOT
}

# closeout_one <facts json>: one ticket, for HI_CLOSEOUT_LIMIT seconds at most (default 600).
closeout_one() {
  local t=$1 key d0 run pr ws made note how='after its merge' ended='merged and reported' limit=${HI_CLOSEOUT_LIMIT:-600}
  key=$(fact "$t" key); d0=$(fact "$t" dispatch); run=$(fact "$t" run); pr=$(fact "$t" pr)
  [ -n "$pr" ] || how='with no pull request' ended='reported with no pull request'
  ws=$(printf '%s' "$t" | jq -r "$WS_PATH"); made=$(fact "$t" created_at); note="$DIR/watch/$key.closeout"
  timed "$limit" closeout_ticket "$t"
  [ $? -ne 124 ] || closeout_again "it did not finish within $limit seconds"
}

# The functions below work in closeout_one's variables.

# closeout_once <tag> <what>: an event told once for this worker.
closeout_once() {
  ! grep -xF -- "$1 $d0" "$note" >/dev/null 2>&1 || return 0
  EV_CAUSE="closeout $1" event "$key" "$run" "${pr:-$ws}" "$2" '' "closeout $1 $d0" && printf '%s %s\n' "$1" "$d0" >>"$note"
}

# closeout_tries <try|place>: how many looks could not. The workspace has its own count: a forge that was
# down for a while must not use up its three.
closeout_tries() { local n; n=$(grep -cxF -- "$1 $d0" "$note" 2>/dev/null); printf '%s\n' "${n:-0}"; }

# closeout_again <why>: not now. From the third look that could not, the coordinator knows.
closeout_again() {
  local n; n=$(closeout_tries try)
  [ "$n" -ge 3 ] || printf 'try %s\n' "$d0" >>"$note"
  [ "$n" -lt 2 ] || closeout_once again "$ended, but the watch could not close it out: $1. It is tried again at every look"
  return 0
}

# closeout_same: the ticket is still open on this same start, and no other is under way.
closeout_same() {
  [ "$(start_raw "$key" | jq -r 'select((.starting | type) != "object") | "\(.dispatch // "") \(.created_at // "")"' 2>/dev/null)" = "$d0 $made" ]
}

closeout_ticket() {
  local t=$1 d msgs rep WHY='' SAYS='' PLACE=''
  d=$(worker_dispatch "$t") || return 0
  lost_reported "$t" "$d" || return 0
  msgs=$(inbox "$(jq -cn --arg r "$run" '[$r]')") && printf '%s' "$msgs" | jq -e 'type == "array"' >/dev/null 2>&1 || return 0
  rep=$(closeout_report) || return 0
  [ "$(printf '%s' "$rep" | jq -r .outcome)" = succeeded ] || return 0
  WHY=$(closeout_open "$t") || return 0
  if [ -n "$WHY" ]; then
    closeout_once held "$ended, but not closed out: $WHY. The watch does it once that is settled; if nothing is left to settle, $([ -z "$pr" ] && echo "crew.sh close $key does" || echo "crew.sh release $key and crew.sh close $key do") it now"
    return 0
  fi
  [ -n "$pr" ] || pass_no_pr "$t" || { [ -z "$WHY" ] || closeout_again "$WHY"; return 0; }
  closeout_same || return 0
  closeout_tracker "$t" || { closeout_again "$WHY"; return 0; }
  closeout_same || return 0
  closeout_place || { printf 'place %s\n' "$d0" >>"$note"; return 0; }
  closeout_same || return 0
  inbox_closeout "$rep" || { closeout_again 'what it leaves for the person could not be kept'; return 0; }
  closeout_tell "$rep" || { closeout_again "$WHY"; return 0; }
  [ -n "$pr" ] || pass_issue "$key" "$t" || { closeout_again 'that its issue is still open could not be kept'; return 0; }
  (CLOSE_OF="$d0 $made" cmd_close "$key") || ! closeout_same || closeout_again 'its facts could not be closed'
}

# closeout_report: {outcome, subject, body} of the last report of the worker <d>, from Orca's inbox, else
# from the log, which keeps no body (null). Exit 1 when the log cannot be read.
closeout_report() {
  local r
  r=$(printf '%s' "$msgs" | jq -c --arg d "$d" '[.[] | select(.type == "worker_done" and .dispatch == $d)] | max_by(.created_at)
    | select(. != null) | {outcome: ((.payload // "{}" | fromjson? // {}) .outcome // ""), subject: (.subject // ""), body: (.body // "")}')
  if [ -z "$r" ]; then
    r=$(reg log read --entry "$key" --kind report 2>/dev/null) || return 1
    r=$(printf '%s' "$r" | jq -cs --arg d "$d" 'map(select(.crew == "worker_done" and .dispatch == $d)) | last
      | {outcome: (.outcome // ""), subject: (.did // ""), body: null}')
  fi
  # A report that names no outcome: Orca's word on the Dispatch.
  [ -n "$(printf '%s' "$r" | jq -r .outcome)" ] \
    || r=$(printf '%s' "$r" | jq -c --arg s "$(worker_show "$d" | jq -r '.result.state // ""' 2>/dev/null)" '.outcome = $s')
  printf '%s\n' "$r"
}

# closeout_open <facts json>: what of the ticket still waits for the person, or is on its way to the
# worker; nothing when it is done. Exit 1 when that cannot be read.
closeout_open() {
  local ask f x=''
  ask=$(ask_open "$1" "$d" "$msgs") || return 1
  [ -z "$ask" ] || { printf 'its worker asked something no one answered: %s\n' "$ask"; return 0; }
  ! ans_kept "$key" || { printf 'an answer has not reached its worker (crew.sh deliver %s)\n' "$key"; return 0; }
  for f in "$(act_dir "$key")"/*.json; do
    [ -f "$f" ] || continue
    # One prepared before this start of the ticket is history.
    x=$(jq -r --arg m "$made" "select((.prepared_at // \"\") >= \$m) | select(.status == \"prepared\" or $act_unsettled) | .id" "$f") || return 1
    # With crew.inbox on, the person's no to a step is the relayed answer to its question.
    [ -z "$x" ] || ! jq -e '.status == "prepared" and .item != null' "$f" >/dev/null || ! inbox_answered "$key" "$x" || continue
    [ -z "$x" ] || ! jq -e '.status == "prepared" and .item != null' "$f" >/dev/null \
      || { printf 'the step %s it prepared waits for a yes or a no (crew.sh inbox show %s)\n' "$x" "$x"; return 0; }
    [ -z "$x" ] || { printf 'the step %s it prepared was not run, or its outcome was not told (crew.sh action-show %s %s)\n' "$x" "$key" "$x"; return 0; }
  done
}

# closeout_tracker <facts json>: the ticket in its tracker; SAYS what it is now. Exit 1: not now, WHY.
closeout_tracker() {
  local cur rc url held l
  github_ticket "$1" "$(facts_root "$1")" "$(facts_named "$1")" \
    || { SAYS='its ticket is not in GitHub Issues, so its status was not touched'; return 0; }
  cur=$(route_tracker read "$key" 2>&1 </dev/null); rc=$?
  [ "$rc" -ne 3 ] || { SAYS='it is no issue of its repo'; return 0; }
  if [ "$rc" -ne 0 ] || ! printf '%s' "$cur" | jq -e 'has("labels") and has("role")' >/dev/null 2>&1; then
    WHY="its issue could not be read ($(printf '%s\n' "$cur" | tail -1))"; return 1
  fi
  held=$(issue_held "$key" "$1" "$cur") || { WHY='the register could not be read'; return 1; }
  [ -z "$held" ] || { SAYS="its issue was not touched: $held has it now"; return 0; }
  SAYS='its issue is closed'
  if [ -z "$pr" ] && [ "$(printf '%s' "$cur" | jq -r .role)" != done ]; then
    SAYS='its issue stays open (no pull request closed it): it must say what it waits for'
  elif [ "$(printf '%s' "$cur" | jq -r .role)" != done ]; then
    closeout_closes "$(printf '%s' "$cur" | jq -r .url)"
    case $? in
      0) l=$(route_tracker move "$key" done 2>&1 </dev/null) || { WHY="its issue could not be closed ($(printf '%s\n' "$l" | tail -1))"; return 1; }
        return 0 ;;   # the label went with the move
      1) SAYS='its issue stays open (its pull request does not close it, or someone opened it again): it must say what it waits for' ;;
      *) WHY='GitHub did not say whether its pull request closes its issue'; return 1 ;;
    esac
  fi
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    cur=$(route_tracker unlabel "$key" "$l" 2>&1 </dev/null) || { WHY="the label $l could not be taken off its issue ($(printf '%s\n' "$cur" | tail -1))"; return 1; }
  done <<EOT
$(issue_active "$cur")
EOT
}

# closeout_closes <issue url>: whether the merged PR closes that open issue: 0 it does, 1 it does not or
# someone opened it again, 2 it cannot be told. GitHub's own record of it, never the PR's words: a PR that says
# `Refs`, or merged into another branch than the default one, is not in it.
closeout_closes() {
  local out h
  h=${1#*://}; h=${h%%/*}
  case "$pr" in *://"$h"/*/pull/*) ;; *) return 1 ;; esac
  out=$(gh pr view "$pr" --json closingIssuesReferences 2>/dev/null </dev/null) || return 2
  printf '%s' "$out" | jq -e --arg u "$1" 'any(.closingIssuesReferences[]?; .url | ascii_downcase == ($u | ascii_downcase))' >/dev/null 2>&1 || return 1
  out=$(gh issue view "$1" --json stateReason 2>/dev/null </dev/null) || return 2
  ! printf '%s' "$out" | jq -e '.stateReason // "" | ascii_upcase == "REOPENED"' >/dev/null 2>&1
}

# closeout_place: the workspace; PLACE says where it is now. Exit 1: not now. The third look that
# could not remove it leaves it.
closeout_place() {
  local out rc x
  [ -n "$ws" ] || { PLACE='it had no workspace'; return 0; }
  [ -d "$ws" ] || { PLACE='its workspace is removed'; return 0; }
  PLACE="its workspace $ws stays: "
  x=$(cmd_list --last </dev/null | jq -rs --arg k "$key" --arg w "$ws" "[.[] | select(.key != \$k and ($WS_PATH) == \$w) | .key] | first // empty")
  [ -z "$x" ] || { PLACE="${PLACE}another open ticket, $x, has it"; return 0; }
  # Its own worker sits there idle; any other session may be the person's, or a short job about to end.
  x=$(lost_beside "$ws" "$(worker_show "$d" | jq -r '.result.terminal // empty' 2>/dev/null)")
  case "$x" in
    '')
      out=$( (if [ -n "$pr" ]; then cmd_release "$key"; else pass_release; fi) 2>&1 </dev/null); rc=$?
      [ "$rc" -ne 0 ] || { PLACE='its workspace is removed'; return 0; }
      x=$(printf '%s\n' "$out" | awk -F'\t' '$1 == "unsafe" && $2 != "busy" && $2 != "agent-unknown" && $2 != "pr-unknown" { printf "%s%s", s, $3; s = "; " }')
      [ "$rc" -ne 4 ] || x=$(printf '%s\n' "$out" | tail -1)
      [ -z "$x" ] || { PLACE="$PLACE$x"; return 0; }
      WHY=$(printf '%s\n' "$out" | awk -F'\t' '$1 == "unsafe" { print $3; next } NF { print }' | tail -1) ;;
    *) WHY=$x ;;
  esac
  [ "$(closeout_tries place)" -ge 2 ] || return 1
  PLACE="$PLACE$WHY"
}

# closeout_tell <report>: the one event, kept before the close, and the same in the log. Exit 1 when it
# could not be kept.
closeout_tell() {
  local said
  ! grep -xF -- "done $d0" "$note" >/dev/null 2>&1 || return 0
  said="$SAYS; $PLACE"
  printf '%s' "$1" | jq -c --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg k "$key" --arg r "$run" --arg p "${pr:-$ws}" --arg s "$said" --arg how "$how" '
    (if .body == null then "its text is no longer in Orca'"'"'s inbox; its subject: \(.subject)" else "\(.subject)\n\(.body)" end) as $rep
    | {at: $at, round: false, cause: "news", subject: "\($k): closed out \($how)",
       body: ("hi-crew watch: closed out \($how) on \($p): \($s). Nothing is left to close or release for it. "
         + "Tell the person only what its worker'"'"'s report leaves for them, or that the workspace stays and why. The report:\n\($rep)"),
       lines: [{key: $k, run: $r, pr: $p, what: "closed out \($how): \($s). Its worker'"'"'s report: \($rep)"}]}' \
    | ev_new "$(event_id "$key${NL}closeout done $d0")" '' || { WHY='its report could not be kept for the coordinator'; return 1; }
  ticket_report "$key" "$(printf '%s' "$1" | jq -c --arg s "$said" --arg d "$d" \
    '{crew: "close-out", did: "the watch closed it out: \($s)", dispatch: $d, outcome, subject, body}')"
  printf 'done %s\n' "$d0" >>"$note"
}
