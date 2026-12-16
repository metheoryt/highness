# lib/screen.sh — sourced by crew.sh, account.sh and wt.sh: which Claude Code question waits on a pane.
#
# After an account switch Claude Code can stop a session on a question only the person may answer:
# "This session belongs to another account" (Claude Code 2.1.339), then "Copy this session to …?",
# or folder trust under the new account's config. Text typed into the pane then answers it or is
# lost (highness#324: a worker's brief). Orca does not report the account question (its agentWait
# stays empty), and a session on folder trust has no sessions/<pid>.json yet, so the rendered
# screen is the one place all of them show.
#
#   screen_question             rendered rows on stdin: prints account, copy, trust, imports or
#                               dialog (another confirm form), exit 0; nothing and exit 1 when
#                               none waits
#   screen_waits <orca> <handle>       the same, for an Orca terminal read now (about 0.2 s)
#   screen_settled <orca> <handle>     the same, read twice HI_SCREEN_GAP seconds apart (default
#                               1): a question can come up a moment after the session does
#   screen_say <kind>           the question in words, and what the person decides there
#
# It only reads. Nothing here answers a question. bash 3.2, BSD tools.

# A question that waits is the bottom of the screen: its footer, "enter to confirm · esc to exit"
# or "… esc to cancel", is the last thing on it (over two rows in a narrow pane). Under a question
# a chat only quotes come the composer and the mode line; under one already answered, a shell
# prompt. The kind is the heading nearest above the footer.
screen_question() {
  awk '
    NF { l[++k] = tolower($0) }
    function last(s, t,   p, at, off) { # where t last starts in s, 0 when it does not
      at = 0; off = 0
      while ((p = index(s, t)) > 0) { at = off + p; off += p; s = substr(s, p + 1) }
      return at
    }
    function take(name, t,   p) { p = last(d, t); if (p > best) { best = p; kind = name } }
    END {
      if (!k) exit 1
      foot = (k > 1 ? l[k - 1] " " : "") l[k]
      gsub(/[ \t]+/, " ", foot)
      if (foot !~ /enter to confirm.*esc to (exit|cancel) *$/) exit 1
      for (i = (k > 24 ? k - 23 : 1); i <= k; i++) d = d " " l[i]
      gsub(/[ \t]+/, " ", d)
      kind = "dialog"; best = 0
      take("account", "this session belongs to another account")
      take("copy", "copy this session to")
      take("trust", "a project you created or one you trust")
      take("imports", "allow external claude.md file imports")
      print kind
    }'
}

# The read keeps only a rendered screen (never the accumulated stream), and mends a lone surrogate
# escape jq 1.8 rejects (see unsurrogate in orca.sh; a whole emoji becomes two marks here, which no
# heading holds).
screen_waits() {
  "$1" terminal read --terminal "$2" --screen --json 2>/dev/null </dev/null \
    | sed -E 's/\\u[dD][89a-fA-F][0-9a-fA-F]{2}/\\ufffd/g' \
    | jq -r 'select(.result.terminal.source == "screen") | .result.terminal.tail // [] | .[]' 2>/dev/null \
    | screen_question
}

screen_settled() {
  screen_waits "$1" "$2" && return 0
  sleep "${HI_SCREEN_GAP:-1}"
  screen_waits "$1" "$2"
}

screen_say() {
  case "$1" in
    account) printf '%s' 'Claude Code'"'"'s question "This session belongs to another account": exit, change the login, or copy the session to the new account and continue' ;;
    copy) printf '%s' 'Claude Code'"'"'s question "Copy this session to …?": continuing shares its history with the new account' ;;
    trust) printf '%s' 'Claude Code'"'"'s folder-trust question: is this a folder you trust' ;;
    imports) printf '%s' 'Claude Code'"'"'s question "Allow external CLAUDE.md file imports?"' ;;
    *) printf '%s' 'a Claude Code dialog' ;;
  esac
}
