#!/usr/bin/env bash
# pane.sh — what runs in the pane that holds a Run for the watch (lib/pass.sh). It holds nothing itself: Orca
# binds a Run to a terminal, and this one only has to be there. No shell prompt stands behind it, and
# whatever is typed or mailed into it is read and dropped, never run. bash 3.2.
main() {
  trap '' INT QUIT TSTP
  stty -echo 2>/dev/null
  printf '%s\n' "hi-crew's watch holds a Run with this tab, so that work goes on with every chat closed." \
    'Nothing typed here is read. Closing the tab does no harm: the watch opens it again at its next look.'
  # An end of input is a Ctrl-D, or the terminal is gone: then this goes too, so that it never stands for a tab
  # that has something else in it.
  while :; do IFS= read -r -t 60 _ || [ $? -gt 128 ] || { stty size >/dev/null 2>&1 || exit 0; sleep 1; }; done
}
# Read whole before it runs, and never past this line: an update may remove the file meanwhile.
main; exit
