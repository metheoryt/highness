#!/usr/bin/env bash
# lib/screen.sh: which Claude Code question waits on a rendered screen. The screens are real ones
# (Claude Code 2.1.348; the folder-trust ones of 2.1.358 too), with the names changed. A question that is only quoted in a chat, or left
# above a shell prompt, is not one that waits.
set -u
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/../lib/screen.sh"

RULE='────────────────────────────────────────'
ACCOUNT='▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
  This session belongs to another account

  Started as    another account
  Logged in as  new@x (Org)

  ❯ Exit Claude Code
    Change login
    Copy to new@x (Org) and continue

  enter to confirm · esc to exit'
COPY='▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
  Copy this session to new@x (Org)?

  Continuing this conversation in a new account shares its history, including the files that
  Claude read, with that account. Its organization'"'"'s admins may be able to read it.

    Continue
  ❯ Go Back

  enter to confirm · esc to cancel'
TRUST="$RULE
 Accessing workspace:

 /w/repo

 Quick safety check: Is this a project you created or one you trust? (Like your own code.)

 ❯ No, exit
   Yes, I trust this folder

 enter to confirm · esc to cancel"
# Since 2.1.358 the heading names what is trusted; the warning under it is the same (highness#624).
TRUST_FOLDER="$RULE
 Trust this folder?

 /w/plain

 Files here can run code without asking. Learn more

 ❯ No, exit
   Yes, I trust this folder

 enter to confirm · esc to cancel"
TRUST_NARROW="$RULE
 Trust this folder?

 │ /w/a-long-name/pla
 │ in

 Files here can run code
 without asking.
 Learn more

 ❯ No, exit
   Yes, I trust this folder

 enter to confirm · esc to cancel"
TRUST_REPO="$RULE
 Trust this repository?

 /w/repo

 Files here can run code without asking. Learn more

 ❯ No, exit
   Yes, I trust this repository

 enter to confirm · esc to cancel"
TRUST_HOME="$RULE
 Trust this repository and your home folder?

 /home/x

 Opened from /home/x/sub

 Files here can run code without asking. Learn more

 ❯ No, exit
   Yes, I trust this repository and my home folder

 enter to confirm · esc to cancel"
IMPORTS="$RULE
  Allow external CLAUDE.md file imports?
  External imports:
    /elsewhere/notes.md
  ❯ No, disable external imports
    Yes, allow external imports
  Enter to confirm · Esc to cancel"
COMPOSER="$RULE
❯
$RULE
  ⏵⏵ auto mode on (shift+tab to cycle)"

q() { printf '%s\n' "$1" | screen_question; }
assert_eq 'the account question' account "$(q "$ACCOUNT")"
assert_eq 'the copy question' copy "$(q "$COPY")"
assert_eq 'folder trust, as worded before 2.1.358' trust "$(q "$TRUST")"
assert_eq 'folder trust' trust "$(q "$TRUST_FOLDER")"
assert_eq 'folder trust in a narrow pane' trust "$(q "$TRUST_NARROW")"
assert_eq 'folder trust, for a repository' trust "$(q "$TRUST_REPO")"
assert_eq 'folder trust, for a repository that is the home folder' trust "$(q "$TRUST_HOME")"
assert_eq 'external imports' imports "$(q "$IMPORTS")"
assert_eq 'another confirm form' dialog "$(q "$RULE
  Pick a theme
  ❯ Dark
  Enter to confirm · Esc to cancel")"
assert_eq 'blank rows under it' account "$(q "$ACCOUNT

")"
assert_eq 'a narrow pane wraps the footer' account "$(q "${ACCOUNT% exit}
  exit")"
assert_eq 'the copy question drawn under the account one: the lower one waits' copy "$(q "$ACCOUNT
$COPY")"

none() { local o; o=$(q "$2"); assert_status "$1: exit 1" 1 "$?"; assert_eq "$1: nothing printed" '' "$o"; }
none 'an idle session' "● Done.
$COMPOSER"
none 'a chat that quotes the question' "● The screen says:
$ACCOUNT
$COMPOSER"
none 'a chat that quotes folder trust' "● The screen says:
$TRUST_FOLDER
$COMPOSER"
none 'a quote above a composer with no mode line' "$ACCOUNT
$RULE
❯
$RULE"
none 'a shell prompt under an answered question' "$ACCOUNT
me@box:~/w\$ "
none 'an empty screen' ''

# screen_read reads the rendered screen only: an accumulated stream can hold an old question.
cat >"$SHIM/forca" <<'S'
#!/usr/bin/env bash
jq -Rs --arg s "$SRC" '{ok: true, result: {terminal: {source: $s, tail: split("\n")}}}' <"$SCREEN"
S
chmod +x "$SHIM/forca"
export SCREEN="$SANDBOX/screen" SRC=screen
printf '%s\n' "$ACCOUNT" >"$SCREEN"
assert_eq 'a pane with the question' account "$(screen_waits "$SHIM/forca" term_1)"
assert_eq 'the accumulated stream is not a screen' '' "$(SRC=stream screen_waits "$SHIM/forca" term_1)"
assert_eq 'an unreadable pane: none' '' "$(screen_waits false term_1)"

# What the person is told: the question by its own words, and what each needs from them.
assert_contains 'account: in its words' "$(screen_say account)" '"This session belongs to another account"'
assert_contains 'copy: in its words' "$(screen_say copy)" '"Copy this session to …?"'
assert_contains 'copy: what it shares' "$(screen_say copy)" 'shares its history'
assert_contains 'trust: names it' "$(screen_say trust)" 'folder-trust'

assert_summary
