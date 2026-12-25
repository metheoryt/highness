# caps.sh — sourced by crew.sh: what waits for the person does not pile up faster than they decide (highness#666,
# step 5 of #581; docs/domain.md, Inbox). Only with `crew.inbox` true in the person's own file.
#
#   CAP_ITEMS  questions and prepared steps asked about, in either folder, waiting in a place of work: at that
#              many the watch starts no new ticket there
#   CAP_TALKS  of those, in the folder "to talk over" and of tickets that serve one goal: at that many it starts
#              none of that goal. The inbox, where a ticket with no goal sits, is no goal
#
# A cap holds new starts alone: what runs, is resumed, answered or closed out never asks here. It is read from the
# items at each question and kept nowhere, so an answer frees it with nothing else to do. What cannot be read
# holds like a full inbox: a guess would open more.
CAP_ITEMS=5 CAP_TALKS=2

# caps_whole <file or folder>…: each can be read, and an item's file holds one object. inbox_open passes over one that does not.
caps_whole() {
  local f items=() ans=()
  for f in "$@"; do
    case "$f" in *.json) items+=("$f") ;; *.jsonl) ans+=("$f") ;; *) [ -r "$f" ] && [ -x "$f" ] || return 1 ;; esac
  done
  [ ${#items[@]} -eq 0 ] || [ "$(jq -rn 'reduce inputs as $i ({}; .[input_filename] += (if $i | type == "object" then 1 else 2 end))
    | to_entries[] | select(.value == 1) | .key' "${items[@]}" 2>/dev/null | grep -c .)" -eq ${#items[@]} ] || return 1
  [ ${#ans[@]} -eq 0 ] || jq -n 'if all(inputs; type == "object") then empty else error("no object") end' "${ans[@]}" >/dev/null 2>&1
}

# caps_unread <place>: CAPS_BAD, the first file or folder of what waits there that cannot be read; else CAPS_LEFT, the
# files inbox_open is to leave out, one a line: the findings, and any that cannot be read and does not count: a report or
# what stands still, of a ticket that is closed (its questions and steps went with it) or of another place. Whose it
# is, its name says; a ticket whose place is not known may be of this one.
caps_unread() {
  local p k t files=()
  CAPS_BAD='' CAPS_LEFT=$(printf '%s\n' "$DIR"/inbox/.findings/*.json)
  for p in "$DIR/inbox" "$DIR/actions" "$DIR/answers"; do
    [ ! -d "$p" ] || caps_whole "$p" || { CAPS_BAD=$p; return 0; }
  done
  for p in "$DIR"/inbox/*/ "$DIR"/actions/*/ "$DIR"/inbox/*/*.json "$DIR"/actions/*/*.json "$DIR"/answers/*.jsonl; do
    [ ! -e "$p" ] || files+=("$p")
  done
  # One reading of them all; only when that fails, one by one.
  [ ${#files[@]} -gt 0 ] && ! caps_whole "${files[@]}" || return 0
  for p in "${files[@]}"; do
    ! caps_whole "$p" || continue
    k=${p%/}; case "$k" in *.json) k=${k%/*} ;; esac; k=${k##*/}; k=${k%.jsonl}
    case "$p" in "$DIR"/inbox/*/[rs]-*.json) ;; *)
      t=$(start_raw "$k")
      case $? in
        0) t=$(fact "$t" root); [ -d "$t" ] && [ "$(inbox_place "$t")" != "$1" ] || { CAPS_BAD=$p; return 0; } ;;
        1) ;;
        *) CAPS_BAD=$p; return 0 ;;
      esac ;;
    esac
    CAPS_LEFT="$CAPS_LEFT$NL$p"
  done
}

# caps_lines <place>: the caps reached there now, one a line: "<goal, or * for every ticket><TAB><what is held, and
# what frees it>". The words change only with the cap, so that they are logged once. Nothing with the setting off.
caps_lines() {
  local CAPS_BAD CAPS_LEFT at=${1##*/} open bad k t rc goals=''
  inbox_on || return 0
  caps_unread "$1"; bad=$CAPS_BAD
  if [ -z "$bad" ]; then
    if open=$(inbox_open "$CAPS_LEFT") && open=$(printf '%s\n' "$open" | jq -c --arg r "$1" 'select((.root == $r or (.root // "") == "")
        and (.kind == "question" or (.kind == "step" and (.asked_at // "") != "")))'); then
      [ "$(printf '%s\n' "$open" | grep -c .)" -lt "$CAP_ITEMS" ] || printf '*\t%s or more questions and prepared steps wait for your decision in %s: no new ticket starts there by itself until fewer than %s do\n' "$CAP_ITEMS" "$at" "$CAP_ITEMS"
      while IFS= read -r k; do
        [ -n "$k" ] || continue
        t=$(start_raw "$k"); rc=$?
        [ "$rc" -ne 2 ] || { bad="the register's entry of $k"; break; }
        goals="$goals$(printf '%s' "$t" | jq -r '.parent // "inbox"')$NL"
      done <<EOT
$(printf '%s\n' "$open" | jq -r 'select(.folder == "talk") | .ticket')
EOT
      printf '%s' "$goals" | sort | uniq -c | awk -v n="$CAP_TALKS" -v at="$at" '$1 >= n && $2 != "inbox" {
        printf "%s\t%s or more talks wait on the goal %s in %s: no new ticket of %s starts there by itself until fewer than %s do\n", $2, n, $2, at, $2, n }'
    else bad="$DIR/inbox"; fi
  fi
  [ -z "$bad" ] || printf '*\twhat waits for your decision in %s cannot be read (%s): no new ticket starts there by itself until it can\n' "$at" "$bad"
}

# caps_why <caps_lines' output> <goal>: why no new ticket of that goal starts by itself; nothing when one may.
caps_why() { printf '%s\n' "$1" | awk -F'\t' -v g="$2" '($1 == "*" || $1 == g) && !f { print $2; f = 1 }'; }

# caps_by_hand <KEY> <root> <the facts it is given>: a worker put on a ticket by hand (start, adopt) is the person's own
# word: a cap is said, and it goes on. Its goal is the one facts_put gives it: named, kept from before, or linked.
caps_by_hand() {
  local lines goal why t
  lines=$(caps_lines "$(inbox_place "$2")") && [ -n "$lines" ] || return 0
  t=$(start_raw "$1") || t='{}'
  t=$(printf '%s' "$t" | jq -c --argjson new "$3" --arg k "$1" '. + ($new | with_entries(select(.value != null))) + {key: $k}')
  goal=$(fact "$t" parent)
  case "$goal" in ''|inbox) goal=$(linked_entries 2>/dev/null | jq -rs --argjson c "$t" "$REFS"'linked_to($c) | goal_of // "inbox"') ;; esac
  why=$(caps_why "$lines" "$goal")
  [ -z "$why" ] || warn "$1: $why. It starts all the same: a start by hand is your own word"
}
