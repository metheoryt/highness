# done.jq: `crew.sh inbox done` (answer.sh): what agents decided and changed without the person, for one place
# of work, to be read in a minute: what left its ticket or plan first, then what was changed outside a pull
# request, each with its way back; the rest is counted by goal (highness#583). jq -rn, with
#   $log     the log's reports: "did", "undone", "desk" (what became of a question before it reached the person) and the watch's "PR merged: <url>"
#   $steps   the prepared steps that were approved
#   $facts   the facts of every ticket, the closed ones too
#   $answers the answers, for what each change rests on and what was asked
#   $places  {<a ticket's root>: <its place of work>}
#   $root, $since, $all ("" or not), $cap: how many lines of changes one can follow
def one: tostring | gsub("[[:cntrl:]]+"; " ");
def day: .[:16] | sub("T"; " ");
def said: type == "string" and test("\\S");
def here($p): $p == $root or $p == "";
def item_of: [(. // "") | capture("\\[item (?<i>[A-Za-z0-9_-]+)\\]\\s*$") | .i] | first;
# The line of a merge: the merge rung, or one whose place opens with the pull request's url (a list's own rung
# for a public repo, an answer that said to merge, an older brief's words).
def bare: tostring | gsub("^\\s+|[\\s/]+$"; "");
# A line written before highness#583 has no `pr`: when it speaks of a merge, its place says which.
def merges: (.pr // ([select(.did | tostring | test("\\bmerg"; "i")) | .where | tostring | scan("^\\s*https?://[^\\s()<>,;]+/(?:pull|pull-requests|merge_requests)/[0-9]+")][0]) // "" | bare) as $p
  | .rung == "merge" or ($p != "" and (.where | bare | startswith($p) and (.[($p | length):] | test("^[0-9]") | not)));
def rung: .rung // (if (.on | tostring | startswith("authority:")) then "other" else null end);

# A key's last copy is its own: the open one, else the last closed (facts_ever).
($facts | map({(.key): .}) | add // {}) as $t
| def goal($k): $t[$k].parent // "inbox";
  def place($k): $t[$k].root as $r | if $r == null then "" else $places[$r] // $r end;
  ([$log[] | select(.crew == "undone")] | map({(.change): .}) | add // {}) as $undone
| def taken: $undone[.id // ""] | if . then "\(if .not_done then "NOT DONE" else "TAKEN BACK" end) \(.at | day): \(.did | one)" else empty end;
  def on: .on as $on | .entry as $k
    | ([$answers[] | select(.key == $k and .status != "superseded" and (.ask == $on or .action == $on or (.ask_body | item_of) == $on))] | last) as $w
    | "\($on | one)\(if $w then " (\($w.question | one | .[:120]) → \([$w.choices[] | .picked // .reply // "their own answer" | one] | join(", ") | .[:200]))" else "" end)";
  def change: {at, id, own: true, departs: (.departs | said), text: (["\(.entry)  \(.did | one)",
      (if .departs | said then "departs: \(.departs | one)" else empty end),
      "where: \(.where | one)   on: \(on)", "way back: \(.back | one)", taken])};
  def step: {at: .approved.at, id, own: false, departs: false, text: [
      "\(.key)  a prepared step: \(.item.title | one)  (\({applied: "it ran", failed: "it FAILED", running: "it runs now", refused: "it was NOT run", interrupted: "outcome unknown"}[.status] // .status))",
      "on: your yes to it",
      "way back: \(if .item.back then .item.back | one elif .item.undoable then "not written down; what ran: crew.sh action-show \(.key) \(.id)" else "none, it cannot be undone" end)"]};
  def show: "\(.at | day)  \(.id)  \(.text | join("\n    "))";

  [$log[] | select(.crew == "did" and .at >= $since and here(.root // ""))] as $did
| ([$did[] | select((merges | not) or (.departs | said)) | change]
   + [$steps[] | select(.approved.at >= $since and here(.item.root // "")) | step]
   | sort_by(.at) | reverse | sort_by(.departs | not)) as $changes
| [$changes[] | select(.own)] as $own
# A pull request that merged: once, at the first report of it (a close repeats the watch's, maybe weeks later).
| [$log[] | select((.result | type) == "string" and (.result | startswith("PR merged: ")) and here(place(.entry // "")))
    | {at, key: .entry, merges, pr: (.result | ltrimstr("PR merged: ") | bare)}]
  | group_by(.pr) | map(min_by(.at) | select(.at >= $since)) as $merged
| [$log[] | select(.crew == "did" and merges)
    | {pr: ((.where | tostring | [scan("https?://[^\\s()<>,;]+/(?:pull|pull-requests|merge_requests)/[0-9]+")] | first) // .pr // .where | bare), off: $undone[.id // ""].at}] as $written
# A line withdrawn before the merge speaks for nothing; one taken back after it still tells of it.
| ([$merged[] | . as $m | . + {goal: goal(.key), how: (
      if any($written[]; .pr == $m.pr and (.off == null or .off > $m.at)) then "written"
      elif .merges == "person" then "person"
      elif .merges == null then "unknown" else "silent" end)}]) as $merged
# What was added to an answer, or said once the ticket was closed, was asked by no one again.
| [$answers[] | select((.status | IN("superseded", "noted") | not) and (.adds | not) and .at >= $since and here(place(.key)))] as $asked
| [$did[] | select($undone[.id // ""].not_done | not)] as $did
| [$did[] | rung | select(. != null)] as $rungs
| def by: group_by(.) | map({n: length, r: .[0]}) | sort_by(-.n) | map("\(.r) \(.n)") | join(", ");
  ([$did[] | select($undone[.id])] | length) as $back
| [$log[] | select(.crew == "desk" and .at >= $since and here(.root // ""))] as $desk
| ([$desk[] | select(.outcome == "routed")] | sort_by(.at) | reverse) as $sent
| if $changes == [] and $merged == [] and $did == [] and $desk == [] then "nothing was decided or changed without you"
  else
    "Since \($since | if . == "" then "the beginning" else day end): decided without you \($rungs | length)\(if $rungs == [] then "" else " (\($rungs | by))" end), asked \($asked | length)\([$asked[].choices[]?.rung | strings] | if . == [] then "" else " (\(by))" end), taken back \($back)",
    (if $desk == [] then empty else "Questions looked through before they reached you: \([$desk[].outcome] | by)" end),
    (if ($own | length) > $cap then "MORE THAN ONE CAN FOLLOW: \($own | length) changes, \([$own[] | select(.departs)] | length) of them left the ticket or the plan. To have agents ask first: crew.sh authority ask-all on" else empty end),
    ((if $all != "" then $changes else $changes[:$cap] end) as $shown
      | [$shown[] | select(.departs)] as $d | [$shown[] | select(.departs | not)] as $o
      | (if $d == [] then empty else "", "left the ticket or the plan:", ($d[] | show) end),
        (if $o == [] then empty else "", "changed outside a pull request:", ($o[] | show) end),
        (($changes | length) - ($shown | length) | select(. > 0) | "", "and \(.) more: --all")),
    (if $sent == [] then empty else "", "sent on to work that has it in hand, so you were not asked:",
      ((if $all != "" then $sent else $sent[:$cap] end)[] | "\(.at | day)  \(.item // .doc // "" | one)  \(.title | one) → \(.to | one)\n    why: \(.why // "" | one)"),
      (($sent | length) - $cap | select(. > 0 and $all == "") | "and \(.) more: --all") end),
    (if $merged == [] then empty else "", "merged, by goal:",
      ($merged | group_by(.goal) | sort_by(-length)[] | . as $g
        | def n($h): [$g[] | select(.how == $h)] | length;
          "  \(.[0].goal): \(length)"
          + (n("silent") | if . > 0 then ", NOTHING WRITTEN DOWN on \(.): \([$g[] | select(.how == "silent") | .pr] | join(" "))" else "" end)
          + (n("person") | if . > 0 then ", \(.) with no line where the list has a person merge" else "" end)
          + (n("unknown") | if . > 0 then ", \(.) with no line and no word on who merges there" else "" end)) end),
    ([$did[] | select(merges and (.departs | said | not))] | sort_by(.at) | reverse
      | ([.[] | select($undone[.id // ""] | not)] | length) as $n
      | if $all == "" then (select($n > 0) | "", "\($n) merges written down as the ticket and the plan say, each with its way back: --all")
        elif . == [] then empty
        else "", "merges written down as the ticket and the plan say:", (.[] | change | show) end)
  end
