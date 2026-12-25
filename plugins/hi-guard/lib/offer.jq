# offer.jq: `crew.sh authority offer` (crew.sh): the one kind of decision whose record says it should move, or
# nothing (highness#583). Only a person's yes moves it. jq -n, with
#   $list    the authority list as it is now (authority.sh list)
#   $log     the log's reports "did", "undone" and "PR merged: <url>", and the person's words on earlier offers ("offer")
#   $answers the person's answers, each choice with its rung, when it was asked and when answered
#   $settled the questions answered in the worker's own chat: what was said there is not known
#   $facts   the facts of every ticket; $places {<a ticket's root>: <its place of work>}; $root; $now (epoch)
# To asking: a kind the agents decide, when something they decided under it was taken back in the last eight weeks.
# To the agent: a kind that is asked, when all of this holds over the last eight weeks: five answers or more, the first
# three weeks old; none differed from the recommendation, and none was given where it is not known; the work waited an
# hour or more for the typical one; three things done on those answers (a change written down, or the ticket's pull
# request merged) have stood for three weeks, and nothing on those tickets was taken back. Agreement alone offers
# nothing. A kind the list holds back on purpose (`held`) is never offered, nor is a person's own.
# The record of a kind starts again at the person's last word on it; to free it, also with another model.
include "lower";
def epoch: sub("\\.[0-9]+"; "") | fromdateiso8601? // 0;
def nm: tostring | lower | gsub("^\\s+|\\s+$"; "");
def median: sort | .[(length / 2 | floor)];
def span: if . >= 172800 then "\(. / 86400 | floor) days" elif . >= 7200 then "\(. / 3600 | floor) hours" else "\(. / 60 | floor) minutes" end;
1814400 as $weeks3
| ($now - 4838400 | todate) as $recent
| ($facts | map({(.key): .}) | add // {}) as $t
| def here($k): $t[$k].root as $r | $r != null and ($places[$r] // $r) == $root;
  def model($k): $t[$k].model // "";
  def old: $now - (.at | epoch) >= $weeks3;
  ([$log[] | select(.crew == "undone" and .not_done != true)] | map({(.change): .}) | add // {}) as $undone
| ([$log[] | select(.crew == "undone" and .not_done == true) | .change]) as $never
| [$log[] | select(.crew == "offer" and .root == $root)] as $words
| [$log[] | select(.crew == "did" and .root == $root) | select((.id // "") as $i | $never | index($i) | not) | . + {off: $undone[.id // ""]}] as $did
| [$log[] | select((.result | type) == "string" and (.result | startswith("PR merged: "))) | {key: .entry, at}] as $merged
| [$answers[] | select(.status != "superseded" and here(.key)) | .key as $k | .ask as $q | .action as $a
    | .choices[]? | select(.rung != null and .took != null)
    | {key: $k, ids: [$q, $a, .ask] | map(select(. != null)), rung, at, wait: ((.at | epoch) - (.asked_at // .at | epoch)),
       changed: (.took != "option" or ((.picked // .recommended | nm) != (.recommended | nm)))}] as $asked
| [$list.rungs[] | select($list.ask_all == null and $list.errors == [] and .held == null and (.id | type) == "string") | .id as $id
    | ([$words[] | select(.rung == $id) | .at] + [$recent] | max) as $from
    | if .degree == "alone" or .degree == "veto" then
        [$did[] | select(.rung == $id and .off != null and .off.at > $from)] as $back
        | select($back != [])
        | {order: 0, weight: ($back | length), id, can, to: "pick", why: "\($back | length) decided without you and taken back, the last \($back | max_by(.off.at) | "\(.off.at[:10]): \(.did | tostring | gsub("[[:cntrl:]]+"; " ") | .[:120])")"}
      elif .degree == "pick" and .source != "repo" then   # a repo's own file may only narrow, so nothing there can free it
        ([$asked[] | select(.rung == $id)] | max_by(.at) | if . then model(.key) else "" end) as $m
        | [$asked[] | select(.rung == $id and .at > $from and model(.key) == $m)] as $a
        | ([$a[].ids[]] | unique) as $ids
        | ([$a[].key] | unique) as $keys
        | [$did[] | select(.at > $from and (.on as $on | $ids | index($on)))] as $c
        | [$a | group_by(.key)[] | .[0].key as $k | (min_by(.at).at) as $first
            | [$merged[] | select(.key == $k and .at > $first)] | select(. != []) | min_by(.at)] as $landed
        # A ticket counts once when it merged: its merge may have a line too.
        | ([$landed[], ($c[] | select(.entry as $e | any($landed[]; .key == $e) | not)) | select(old)] | length) as $stood
        | select(($a | length) >= 5 and ($a | min_by(.at) | old) and all($a[]; .changed | not)
            and all($settled[]; .at <= $from or (here(.key) | not) or (.rungs | index($id) | not))
            and all($did[]; .off == null or (.entry as $e | $keys | index($e) | not))
            and $stood >= 3 and ([$a[].wait] | median) >= 3600)
        | {order: 1, weight: ([$a[].wait] | add), id, can, to: "veto",
           why: "asked \($a | length) times, and the work waited \([$a[].wait] | median | span) for the typical answer; none changed what was recommended (that alone is no ground); \($stood) things done on those answers have stood three weeks or more, none taken back"}
      else empty end]
| sort_by(.order, -.weight)[0] // empty
