# look-trials.sh — the look (lib/look.sh) tried on past changes by itself, and scored (highness#670; the
# rules: docs/domain.md, Look). Sourced by crew.sh.
#
# Edit lib/look-trials.sh, then run tests/sync-lib.sh.
#
#   crew.sh look-trials <cases.json>   when it is due, every change of the set gets its look-trial, all at once,
#                                      and one more model call says which known defects were named. Due: the
#                                      last score of this set had other prompts than now or another model than
#                                      the last look, or is LOOK_AGAIN days old, or there is none. Not
#                                      due: says so, calls no model. A job of the queue (jobs.sh)
#   crew.sh look-trials show           every score, oldest first, each with what workers did with the remarks
#                                      of the real looks on the same model and prompts
#
# The set lies in the repo whose changes it names: {"cases": [{"commit", "ticket": <a file beside it>, "known":
# [<defect>, ...]}]}. One with no known defect is a clean one: each defect named there is a false alarm.
#
# One run of a few changes is noisy, so a score that fell by LOOK_FELL or more, or to no defect named, is not settled: the set runs once
# more, and only a second fall, of the same model and prompts, is offered to the weekly sheet.
#
# Record: {kind: report, crew: look-score, score: <id>, set, model, prompt, known, found, clean, flagged (clean
# changes with a defect named), alarms (defects named on them), settled, fell, against: {found, alarms}, runs: [{head,
# look, known, found: [<its number>], defects}]}. A trial counts for the first score logged after it, so a run
# cut off goes on where it was. Exit 0: scored, not due, or no room in the plan is known now; 75: the budget line; 1: a trial or the scoring
# failed, what was done is kept; 2: refused.
# From the average so far. Four runs of the same reader named 11, 13, 11 and 10 of 13 defects, and 0, 0, 1 and 2
# on the clean changes (2026-12-27).
LOOK_FELL=3
LOOK_AGAIN=28

# lt_state <set> <prompt> <{<head>: <its ticket's checksum>}>: {why (null: not due), confirm, model, prev, done: {<head>:
# its trial}}. prev, what a score is held against, is the average since the last fall that was told: against the last
# one alone a slow slide would never be a fall, against the best one a lucky run would make falls of ordinary ones.
lt_state() {
  reg log read --kind report | jq -cs --arg set "$1" --arg p "$2" --argjson heads "$3" --argjson now "${HI_NOW:-$(date +%s)}" --argjson days "$LOOK_AGAIN" '
    ([.[] | select((.crew == "look" or .crew == "look-trial") and .status == "looked" and .model != "unknown") | .model] | last) as $m
    | [.[] | select(.crew == "look-score" and .set == $set)] as $s | ($s | last) as $last
    | [$s[] | select(.settled)] as $ok | ($ok | last) as $new
    | $ok[(($ok | map(.prompt != $p) | rindex(true)) // -1) + 1:] as $same   # since the prompts are what they are
    # A fall that was told is the measure only until the next score: a repaired look is held against what it does now.
    | ($ok[(($ok | map(.fell) | rindex(true)) // -1) + 1:] | if . == [] then $ok[-1:] else . end) as $base
    | ($last != null and $last.settled == false and $last.prompt == $p and $last.model == $m) as $confirm
    | {model: $m, first: (if $confirm then $last.at else null end), confirm: (if $confirm then $last.score else null end),
       prev: ($base | if . == [] then null else {found: (map(.found) | add / length), alarms: (map(.alarms) | add / length), runs: map({at, prompt, model})} end),
       why: (if $confirm then "to see whether its fall repeats" elif $new == null then "this set has no score yet"
         elif $new.prompt != $p then "its instructions changed"
         # One tried lately with these prompts is not tried again at each turn between two models.
         elif $m != null and all($same[]; .model != $m) then "the model behind it is now \($m)"
         elif any($same[]; ($m == null or .model == $m) and .at > ($now - $days * 86400 | todate)) then null
         else "the last score is \($days) days old" end),
       done: (.[((map(.score == $last.score and .crew == "look-score") | rindex(true)) // -1) + 1:]
         | map(select(.crew == "look-trial" and .status == "looked" and .second == null and .prompt == $p and .model == $m and .ticket != null and .ticket == $heads[.head]
             and .at > ($now - 7 * 86400 | todate))
           | {(.head): .}) | add // {})}'
}

# lt_judge <dir>: which known defects ($1/known) the remarks name, into $1/found: [{change, known, by}]
lt_judge() (
  . "$HERE/account-health.sh"
  ah_plan_only
  cd "$1" || exit 1
  HI_THREADS_INNER=1 timed "${HI_LOOK_TIMEOUT:-220}" claude -p --model opus --output-format json --no-session-persistence --tools '' --strict-mcp-config \
    --setting-sources '' --settings '{"disableAllHooks":true}' --system-prompt "$(cat "$HERE/look-score.md")" <known >raw 2>/dev/null || exit 1
  jq -sce --slurpfile k known 'flatten | map(select(type == "object" and .type == "result")) | last | select(.is_error != true)
    | .result | strings | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson? | .found | arrays
    # Only a defect and a remark it was given count, each defect once.
    | map(objects | . as $f | select(any($k[]; .change == $f.change and any(.known[]; .n == $f.known) and any(.remarks[]; .id == $f.by))) | {change, known, by})
    | unique_by([.change, .known])' raw >found
)

cmd_look_trials() {
  [ $# -eq 1 ] || die 'usage: look-trials <cases.json> | show'
  need_jq
  [ "$1" != show ] || { lt_show; return; }
  local dir repo set prompt heads w st c t k bad score line
  [ -f "$1" ] && dir=$(cd "$(dirname "$1")" && pwd -P) || die "look-trials: no such file: $1"
  repo=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || die "look-trials: $1 is in no git repo"
  w=$(mktemp -d "${TMPDIR:-/tmp}/hi-trials.XXXXXX") || die 'look-trials: no temporary directory'
  # shellcheck disable=SC2064
  trap "rm -rf $(q "$w")" EXIT
  jq -ce '.cases | select(type == "array" and length > 0 and all(.[]; (.commit | strings | test("^[0-9a-f]{40}$")) and (.ticket | strings | test("^[^/]+$"))
    and (.known | type) == "array" and all(.known[]; type == "string"))) | .[]' "$1" >"$w/cases" 2>/dev/null \
    || die "look-trials: $1 wants {\"cases\": [{\"commit\": <all 40 digits>, \"ticket\": <a file beside it>, \"known\": [<defect>]}]}"
  bad=$(jq -r .ticket "$w/cases" | while IFS= read -r t; do [ -s "$dir/$t" ] || echo "$t"; done); [ -z "$bad" ] || die "look-trials: no such ticket: $bad"
  # The scorer's own prompt is a part of the measure: with another one the scores are not compared either.
  set=$( (cat "$HERE/look-score.md" "$1"; jq -r .ticket "$w/cases" | while IFS= read -r t; do cat "$dir/$t"; done) | cksum | cut -d' ' -f1)
  prompt=$(look_sum); heads=$(while IFS= read -r c; do
    jq -nc --argjson c "$c" --arg t "$(lt_sum "$dir/$(printf '%s' "$c" | jq -r .ticket)")" '{($c.commit): $t}'
  done <"$w/cases" | jq -cs add)

  while :; do
    st=$(lt_state "$set" "$prompt" "$heads") || die 'look-trials: the log could not be read'
    [ "$(printf '%s' "$st" | jq -r '.why // empty')" ] || { echo 'not due'; return 0; }
    printf 'the look is tried on past changes: %s\n' "$(printf '%s' "$st" | jq -r .why)"
    lt_room || { echo 'stopped at the budget line'; exit 75; }
    # No failure, which would come to the person, nor a try at every tick: the job asks again on its next day.
    bad=$(look_room opus) || { echo "not now: $bad"; return 0; }
    while IFS= read -r c <&3; do
      k=$(printf '%s' "$c" | jq -r .commit); t=$(printf '%s' "$c" | jq -r .ticket)
      [ "$(printf '%s' "$st" | jq --arg h "$k" '.done | has($h)')" = false ] || continue
      HI_LOOK_ROOM=1 bash "$HERE/crew.sh" look-trial "$repo" "$k" "$dir/$t" "$(printf '%s' "$c" | jq -r '.known | join("; ")')" >"$w/$k.out" 2>&1 </dev/null 3<&- &
    done 3<"$w/cases"
    wait
    # The trials may have run on another model than the last look: what they say of it is read again.
    st=$(lt_state "$set" "$prompt" "$heads") || die 'look-trials: the log could not be read'
    bad=$(printf '%s' "$st" | jq -r --argjson h "$heads" '.done as $d | $h | keys_unsorted[] | select($d[.] == null)')
    if [ -n "$bad" ]; then
      printf '%s\n' "$bad" | while IFS= read -r k; do
        printf 'crew: look-trials: %s was not tried: %s\n' "${k:0:12}" "$([ -f "$w/$k.out" ] || echo 'its trial ran on another model than the rest'; jq -r '.why // .second // empty' "$w/$k.out" 2>/dev/null || tail -1 "$w/$k.out" 2>/dev/null)"
      done >&2
      exit 1
    fi
    jq -c --argjson s "$st" 'select(.known != []) | {change: .commit[:12], known: (.known | to_entries | map({n: (.key + 1), text: .value})), remarks: ($s.done[.commit].items | map({id, where, text}))}' "$w/cases" >"$w/known"
    echo '[]' >"$w/found"
    if [ -s "$w/known" ]; then
      lt_room || { echo 'stopped at the budget line'; exit 75; }
      lt_judge "$w" || { echo 'crew: look-trials: the scoring gave no usable answer; the trials are kept' >&2; exit 1; }
    fi
    score=$(jq -cs --argjson s "$st" --slurpfile f "$w/found" --arg id "$(look_id)" --arg set "$set" --arg p "$prompt" --argjson by "$LOOK_FELL" '
      map(. as $c | $s.done[.commit] as $t | {head: .commit, look: $t.look, known: (.known | length),
        found: [$f[0][] | select(.change == $c.commit[:12]) | .known], defects: ([$t.items[] | select(.kind == "defect")] | length)}) as $r
      | {kind: "report", crew: "look-score", score: $id, set: $set, model: $s.model, prompt: $p, known: ($r | map(.known) | add), found: ($r | map(.found | length) | add),
         clean: ([$r[] | select(.known == 0)] | length), flagged: ([$r[] | select(.known == 0 and .defects > 0)] | length),
         alarms: ([$r[] | select(.known == 0) | .defects] | add // 0), against: ($s.prev | if . then {found, alarms} else null end), runs: $r}
      | .fell = ($s.prev != null and ((.found == 0 and $s.prev.found > 0) or .found <= $s.prev.found - $by or .alarms >= $s.prev.alarms + $by))
      | .settled = (.fell == false or $s.confirm != null)' "$w/cases") || die 'look-trials: the score could not be counted'
    if [ "$(printf '%s' "$score" | jq '.fell and .settled')" = true ]; then
      # Offered before it is logged: a line that could not be kept is tried again, and its key brings it once.
      line=$(printf '%s' "$score" | jq -c --argjson s "$st" '$s.prev as $p
        # What changed among the scores it is held against and since, each with the day of the first score that had it.
        | ($p.runs + [{prompt, model, at: $s.first}]) as $r
        | def seen(f): [range(1; $r | length) as $i | select(($r[$i] | f) != ($r[$i - 1] | f)) | $r[$i].at[:10]] | last // empty;
        {type: "look", key: $s.confirm,
        text: ("The fresh agent that reads a change before its merge got worse, twice: of \(.known) known defects it named \(.found), on average \($p.found | . * 10 | round / 10) before; false ones on clean changes \(.alarms), \($p.alarms | . * 10 | round / 10) before. Changed in that time: "
          + ([(seen(.prompt) | "its instructions, \(.)"), (seen(.model) | "its model, \(.)")] | if . == [] then "neither its instructions nor its model" else join("; ") end) + "."),
        do: "File a ticket to repair it, from what changed last: go through or put back lib/look-prompt.md and lib/look-again.md, or pin the earlier model in lib/look.sh while there is one. The scores: crew.sh look-trials show"}')
      bash "$HERE/weekly.sh" offer "$line" >/dev/null || { echo 'crew: look-trials: the line for the weekly sheet could not be kept' >&2; exit 1; }
    fi
    printf '%s' "$score" | look_log || exit 2
    lt_show | tail -2
    [ "$(printf '%s' "$score" | jq .settled)" = false ] || return 0
  done
}

# lt_sum <file>
lt_sum() { cksum <"$1" | cut -d' ' -f1; }
# Under the queue: is there room before the budget line (a trial runs no hook that would stop it).
lt_room() { [ -z "${HI_JOB:-}" ] || bash "$HERE/budget.sh" check ${CLAUDE_CONFIG_DIR:+"$CLAUDE_CONFIG_DIR"} >/dev/null 2>&1; }

lt_show() {
  reg log read --kind report | jq -rs '
    (map(select(.crew == "look-answer") | {(.look): [.answers[].did]}) | add // {}) as $a
    | ([.[] | select(.crew == "look" and .status == "looked")] | group_by([.model, .prompt]) | map({("\(.[0].model) \(.[0].prompt)"): (map($a[.look] // []) | add)}) | add // {}) as $did
    | [.[] | select(.crew == "look-score")] | if . == [] then "no score yet" else .[]
      | ($did["\(.model) \(.prompt)"] // []) as $r
      | "\(.at[:10])  \(.model)  prompts \(.prompt)  set \(.set): named \(.found) of \(.known) known defects; \(.flagged) of \(.clean) clean changes flagged, \(.alarms) defects named there; "
        + (if $r == [] then "no real look answered yet" else "workers fixed or ticketed \(([$r[] | select(. != "no")] | length) * 100 / ($r | length) | round)% of \($r | length) remarks" end)
        + (if .fell then (if .settled then "; worse, seen twice" else "; worse, not settled: run again" end) else "" end) end'
}
