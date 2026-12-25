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

# caps_unread: the first of the items' files or folders that cannot be read; exit 1 when all can. inbox_open passes
# over such a file, and the count would come out low.
caps_unread() {
  local p files=()
  for p in "$DIR/inbox" "$DIR"/inbox/*/ "$DIR/actions" "$DIR"/actions/*/; do
    [ ! -d "$p" ] || { [ -r "$p" ] && [ -x "$p" ]; } || { printf '%s\n' "$p"; return 0; }
  done
  for p in "$DIR"/inbox/*/*.json "$DIR"/actions/*/*.json; do
    [ -e "$p" ] || continue
    [ -s "$p" ] || { printf '%s\n' "$p"; return 0; }
    files+=("$p")
  done
  [ ${#files[@]} -gt 0 ] && ! jq empty "${files[@]}" >/dev/null 2>&1 || return 1
  for p in "${files[@]}"; do jq empty "$p" >/dev/null 2>&1 || { printf '%s\n' "$p"; return 0; }; done
  return 1   # one replaced meanwhile: all can be read now
}

# caps_lines <place>: the caps reached there now, one a line: "<goal, or * for every ticket><TAB><what is held, and
# what frees it>". The words change only with the cap, so that they are logged once. Nothing with the setting off.
caps_lines() {
  local at=${1##*/} open bad='' k t rc goals=''
  inbox_on || return 0
  if ! bad=$(caps_unread); then
    if open=$(inbox_open) && open=$(printf '%s\n' "$open" | jq -c --arg r "$1" 'select((.root == $r or (.root // "") == "")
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
    else bad='the answers given'; fi
  fi
  [ -z "$bad" ] || printf '*\twhat waits for your decision in %s cannot be read (%s): no new ticket starts there by itself until it can\n' "$at" "$bad"
}

# caps_why <caps_lines' output> <goal>: why no new ticket of that goal starts by itself; nothing when one may.
caps_why() { printf '%s\n' "$1" | awk -F'\t' -v g="$2" '($1 == "*" || $1 == g) && !f { print $2; f = 1 }'; }

# caps_by_hand <KEY> <root> <its goal, or nothing> <url>: a start by hand is the person's own word: a cap is said, and it goes on.
caps_by_hand() {
  local lines goal=$3 why
  lines=$(caps_lines "$(inbox_place "$2")") && [ -n "$lines" ] || return 0
  [ -n "$goal" ] || goal=$(as_goal_of "$(jq -cn --arg k "$1" --arg u "$4" '{key: $k, url: $u}')" "$(linked_entries 2>/dev/null)")
  why=$(caps_why "$lines" "$goal")
  [ -z "$why" ] || warn "$1: $why. It starts all the same: a start by hand is your own word"
}
