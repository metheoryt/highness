#!/usr/bin/env bash
# lib/account.sh — move live agent sessions to the Claude account Orca has selected.
#
# Orca gives each managed Claude account its own config dir (claude-profiles/<id>/home) and
# links the shared parts of it, `projects/` among them, to ~/.claude. So a session's transcript
# is readable under every account, and `claude --resume <id>` continues it on another one
# (measured, highness#106). After `orca account select` a session already running stays on the
# old account. To move it, this script types `/exit` into its Orca pane and then the same
# `claude --resume <id> …` line. The pane's shell starts `claude` through Orca's wrapper
# function, which reads the selected account (ORCA_CLAUDE_PROFILE_POINTER) at every launch.
# The pane keeps its terminal handle and the session its chat, and a coordinator keeps its Run.
# An orchestration worker does not keep its Dispatch: Orca fails it as soon as the worker's
# Claude exits (stage process_exited, measured on Orca 1.4.271, highness#110; on 1.4.265 a worker
# moved between its ask and the answer had still reported, highness#106). hi-crew's
# `crew.sh resume <KEY>` gives the moved session a new Dispatch in the same pane.
#
#   account.sh target                 the selected account: config dir<TAB>email<TAB>org uuid
#   account.sh sessions               live agent sessions in Orca panes, every account, one per line:
#                                     handle<TAB>session<TAB>status<TAB>config dir<TAB>pid<TAB>cwd
#   account.sh lost <from> <to>       claude.ai connectors <from> has and <to> has not, one per line
#   account.sh same-org <dir> <dir>   exit 0 when both accounts are of one organization; 1 when they
#                                     are not, or one of the two is not known
#   account.sh move [--only <handle|session>]… [--copy <handle|session>]… [--fresh <handle|session>]…
#                   [--wait <seconds>] [--dry-run]
#                                     move every session not on the selected account (or only
#                                     the ones named), one result row each:
#                                     result<TAB>handle<TAB>session<TAB>detail
#
# To an account of another organization, or of one Orca does not name (highness#544), a session does
# not just move: its history would be copied where that organization can read it. Then:
#   - a hi-crew worker is stopped and a new one starts in its workspace, on its branch and PR
#     (crew.sh resume --replace): `replaced`; one that already reported is `left`;
#   - any other session is the person's to decide: `ask`, and nothing is done to it until they chose
#       --copy <it>    move it as below, its history with it. Claude Code asks once more, in the pane;
#                      only the person answers that
#       --fresh <it>   a new session in the same pane, told to read a summary of the old one. The
#                      summary is written under the old account, by a headless copy of the session with
#                      no tools that is not saved; without one nothing is done. `fresh`
#       neither        it stays where it is, on the old account.
#
# move, per session:
#   - waits until it is idle: its own status file says idle and Orca sees its screen idle.
#     It never types into a running turn, where the keys could answer a permission prompt.
#     Still busy after --wait seconds (default 600): `busy`, and it is left where it is.
#   - relaunches it with its own flags (--plugin-dir, the permission mode, --model…) read from
#     its argv, minus any earlier --resume/--continue/--session-id and the prompt it was started
#     with, which would be sent again. When a flag's value cannot be told from that prompt, or, on
#     macOS, which gives the argv as one text, one argument from another, it is `skipped`, with
#     the reason.
#   - claude.ai connectors are per account. One the new account lacks is named in the row, for
#     the person. The session is not told: a resumed one keeps its recorded system prompt (until
#     it is compacted, says `claude --help`), so it does not see an --append-system-prompt on the
#     relaunch line (measured, highness#356), and a message typed into its pane would start a turn
#     nobody asked for.
#   - waits until the session runs again under the new account (`moved`); else `unconfirmed`:
#     look at the pane.
#   - a question of Claude Code's that only the person may answer (the session belongs to another
#     account, copy it to this one, folder trust, external imports: lib/screen.sh) is never typed
#     into and never answered: `dialog` names the question and the pane. So is one on a pane that is
#     not being moved: a session already on the selected account, or one Claude Code does not list
#     yet because it stopped on folder trust (highness#324).
#   - copies the folder trust the person already gave the session's directory into the new
#     account's config first (wt.sh trust --here), so it is not asked again. Trust nobody gave is
#     not made: that session stops on the question, and is reported. The answer they gave to
#     "Allow external CLAUDE.md file imports?" for its repo goes the same way (highness#353).
# The session that runs this script is moved last, in the background, once its turn has ended:
# `self` names it. A session that is not in an Orca pane, or whose pane has no Orca wrapper,
# cannot be relaunched this way (`skipped`).
# Moving to another organization costs the first turn more: Claude cannot reuse thinking written
# under another organization and rereads the session (measured, Claude Code 2.1.328). `target`
# gives the org; the move says so once. --dry-run shows each such session: `would-replace`, `left`,
# `ask`, `would-fresh`.
#
# Exit: 0 every session moved (or nothing to move) · 1 a failure, or a question waits · 2 usage · 3 some still busy.
#
#   account.sh restart-mode           Orca's setting "When you switch accounts while Claude is
#                                     running in terminals": ask, restart or keep (Never restart)
#   account.sh select [--force] <id|email>
#                                     `orca account select` for Claude, only when that setting is
#                                     keep (else exit 4) and the account can run (else exit 5:
#                                     dead or limited, lib/account-health.sh; --force overrides);
#                                     on 4 or 5 nothing is selected. The system sign-in is
#                                     `system` or its email (Orca itself takes only `system`)
#   account.sh health                 each of Orca's Claude accounts: mark (* selected)<TAB>id<TAB>
#                                     email<TAB>state (ok|limited|dead|unknown)<TAB>detail
#
# Why select is guarded (measured, Orca 1.4.265, highness#106): on a switch, Orca restarts the
# Claude sessions it finds in a NEW pane with a new terminal handle. The chat survives, but a
# hi-crew worker's Dispatch is bound to the old handle: orchestration reports the worker lost
# and fails its Dispatch. Under "Always restart" every switch does that; under "Ask" a switch
# made from the status bar opens a dialog where the workers can be unticked, but a switch made
# anywhere else (the CLI included) counts as "Always restart" and restarts with no dialog. Only
# "Never restart" leaves every session in place for `move`. Orca's restart also does not reach
# every pane: two `orca agent launch` panes stayed on the old account (cause not established),
# so `move` is still the way to finish a switch.
#
# Seams: HI_ORCA (orca.sh), HI_PROC (a /proc-shaped fixture dir: <pid>/environ, <pid>/cmdline,
# <pid>/stat), HI_PS (a `ps` that pargv asks for a pid with no <pid>/cmdline, as on macOS),
# HI_CREW_SH (crew.sh), HI_CLAUDE (the claude that writes a summary), HI_SUMMARY_TIMEOUT (300 s),
# HI_MOVE_EXIT_WAIT / HI_MOVE_START_WAIT (seconds to wait for the old process to
# end and the new one to appear; default 20 and 90), HI_ACCOUNT_SELF (the pid that counts as
# this session; default the closest claude ancestor), HI_ACCOUNT_DETACH=0 (move this session in
# the foreground, for tests). bash 3.2, BSD tools.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ORCA_SH="$HERE/orca.sh"
TAB=$(printf '\t')
ORCA=''

say() { printf 'account: %s\n' "$*" >&2; }
die() { say "$*"; exit "${2:-1}"; }

usage() {
  cat >&2 <<'U'
usage: account.sh target | sessions | lost <from dir> <to dir> | same-org <dir> <dir>
       account.sh move [--only <handle|session>]… [--copy <handle|session>]… [--fresh <handle|session>]…
                       [--wait <seconds>] [--dry-run]
       account.sh restart-mode | select [--force] <id|email> | health
U
  exit 2
}

ORCA_STATE_NAME=account
. "$HERE/orca-state.sh"
. "$HERE/account-health.sh"
. "$HERE/screen.sh"
. "$HERE/hi-lib.sh"   # timed
. "$HERE/paths.sh"   # _claude_json: the config file Claude Code reads for an account
WT_SH="$HERE/wt.sh"

# Orca's default, when the setting was never changed, is ask.
cmd_restart_mode() {
  local doc m
  doc=$(orca_state_doc settings) || return 1
  m=$(printf '%s\n' "$doc" | jq -r '.claudeAccountSwitchRunningSessions // "ask"' 2>/dev/null) \
    || { say "cannot read Orca's settings"; return 1; }
  case "$m" in
    ask|restart|keep) printf '%s\n' "$m" ;;
    *) say "unknown value of Orca's account-switch setting: $m"; return 1 ;;
  esac
}

cmd_select() {
  local force=0 m home key
  [ "${1:-}" = --force ] && { force=1; shift; }
  [ $# = 1 ] && [ -n "$1" ] || usage
  m=$(cmd_restart_mode) || die "cannot tell whether Orca would restart the sessions; nothing selected"
  if [ "$m" != keep ]; then
    say "Orca's \"When you switch accounts while Claude is running in terminals\" is $(
      [ "$m" = restart ] && echo '"Always restart"' || echo '"Ask"'): a switch from here restarts every Claude session in a new pane, and each hi-crew worker loses its Dispatch. Nothing selected. Either set it to \"Never restart\" (Orca Settings → Accounts) and run this again, or switch in Orca's status bar and untick the workers in its dialog; then move the rest with account.sh move"
    exit 4
  fi
  # Can it run? Every session that moves onto a dead or spent account fails its next turn.
  home=$(home_of "$1")
  if [ -z "$home" ]; then
    say "no account $1 in \`orca account list\`: its health is not checked"
  else
    account_health "$home"
    case "$AH_STATE" in
      dead|limited)
        if [ "$force" = 0 ]; then
          say "$1 is $AH_STATE: $AH_DETAIL. Nothing selected; --force selects it anyway"
          exit 5
        fi
        say "$1 is $AH_STATE ($AH_DETAIL); selected anyway (--force)" ;;
      unknown) say "cannot tell whether $1 can run ($AH_DETAIL); selecting it" ;;
    esac
  fi
  key=$(select_key "$1")
  if ! "$ORCA" account select --agent claude --account "$key" --json </dev/null >/dev/null; then
    case "$key" in
      *@*) die "orca account select --account $key failed. Orca does not take the system sign-in's email: if $key is the account Orca lists as system (\"System default\"), run account.sh select system" ;;
      *) die "orca account select --account $key failed" ;;
    esac
  fi
  cmd_target
}

need() {
  command -v jq >/dev/null 2>&1 || die 'jq is required'
  ORCA=$(bash "$ORCA_SH" resolve 2>/dev/null) || ORCA=''
  [ -n "$ORCA" ] || die 'Orca is not available here: accounts are switched through Orca'
}

phys() { (cd -P "$1" 2>/dev/null && pwd -P) || printf '%s' "${1%/}"; }

_q() {
  case "$1" in
    ''|*[!A-Za-z0-9._/:@=+-]*) printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")" ;;
    *) printf '%s' "$1" ;;
  esac
}

# --- processes (Linux /proc; macOS ps) ---------------------------------------------------------

alive() {
  if [ -n "${HI_PROC:-}" ]; then [ -d "$HI_PROC/$1" ]; else kill -0 "$1" 2>/dev/null; fi
}

# penv <pid> <NAME>: that process's environment value, or nothing.
penv() {
  local p=${HI_PROC:-/proc}
  if [ -r "$p/$1/environ" ]; then
    tr '\0' '\n' <"$p/$1/environ" 2>/dev/null | sed -n "s/^$2=//p" | sed -n 1p
  elif [ -z "${HI_PROC:-}" ]; then
    # macOS: `ps -E` appends the environment of one's own processes to the command.
    ps -E -ww -o command= -p "$1" 2>/dev/null | tr ' ' '\n' | sed -n "s/^$2=//p" | sed -n 1p
  fi
}

# pargv <pid>: its argv, one argument per line, a newline inside one as \036. macOS has only the space-joined command line
# (`ps -o args=`): the arguments when it is certain where each one ends, else exit 1 with the
# reason in place of them: see rejoin.
pargv() {
  local p=${HI_PROC:-/proc}
  if [ -r "$p/$1/cmdline" ]; then
    tr '\n\000' '\036\n' <"$p/$1/cmdline"
  elif [ -z "${HI_PROC:-}" ] || [ -n "${HI_PS:-}" ]; then
    # A UTF-8 locale: under C, macOS `ps` writes non-ASCII text as M-x escapes.
    LC_ALL=en_US.UTF-8 "${HI_PS:-ps}" -ww -o args= -p "$1" 2>/dev/null | sed -n 1p | rejoin
  fi
}

# The note an earlier version put on the relaunch line, by its first and last words. The resumed
# session did not see it (highness#356), but one moved then still has it among its arguments: it is
# found by them and dropped, or macOS would refuse to move that session again.
NOTE_HEAD='This session moved from the Claude account'
NOTE_TAIL='say so if a task needs one.'

# rejoin: one space-joined command line on stdin, its arguments one per line, or, when it cannot be
# told which words were one argument, the reason and exit 1. It never guesses (highness#341):
# - no word or one between two flags is certain. Several are one argument only when together they
#   name a file that exists and no shorter part of them does: `--plugin-dir ~/Library/Application
#   Support/orca/…` (highness#325);
# - the note an earlier version left is known by its first and last words, and left out;
# - another --append-system-prompt or --system-prompt is prose, which can hold words that look like
#   flags, so it is refused whatever it shows;
# - `ps` shows an empty argument as a double or trailing space, and a newline as \012 (measured,
#   macOS 27.2).
# What is left to assume: in any other argument, a word after a space that looks like a flag is one.
rejoin() {
  local line rest pre w flag='' out='' re='^-([A-Za-z]|-[A-Za-z])'
  local note=" --append-system-prompt $NOTE_HEAD "
  IFS= read -r line || [ -n "$line" ] || { printf 'it shows none\n'; return 1; }
  [ -n "$line" ] || { printf 'it shows none\n'; return 1; }
  while :; do
    case "$line" in *"$note"*"$NOTE_TAIL"*) ;; *) break ;; esac
    pre=${line%%"$note"*}; rest=${line#*"$note"}; rest=${rest#*"$NOTE_TAIL"}
    case "$rest" in ''|' -'*) line=$pre$rest ;; *) break ;; esac
  done
  case "$line" in
    *'  '*|*' '|' '*) printf 'an argument is empty or holds a double space\n'; return 1 ;;
    *\\[0-7][0-7][0-7]*) printf 'an argument holds a newline or another control character\n'; return 1 ;;
  esac
  set -f
  # shellcheck disable=SC2086
  set -- $line
  set +f
  case "$1" in /*) ;; *) out=$1; shift ;; esac
  rest=''
  for w in "$@" ''; do   # the empty word ends the last run
    if [ -n "$w" ] && ! [[ $w =~ $re ]]; then rest="$rest${rest:+ }$w"; continue; fi
    if [ -n "$rest" ]; then
      one_argument "$flag" "$rest" || {
        printf 'after %s it cannot be told whether "%s" is one argument or several\n' "${flag:-claude}" "$rest"
        return 1
      }
      out="$out${out:+$NL}$rest"; rest=''
    fi
    case "$w" in
      --append-system-prompt|--append-system-prompt=*|--system-prompt|--system-prompt=*)
        printf 'the text after %s can hold anything, flags too\n' "${w%%=*}"; return 1 ;;
    esac
    flag=$w
    [ -z "$w" ] || out="$out${out:+$NL}$w"
  done
  printf '%s\n' "$out"
}

# one_argument <flag before them> <words>: exit 0 when those words are certainly one argument.
one_argument() {
  local part
  case "$1" in *=*) return 1 ;; esac   # --flag=two words: the first word is in the flag
  case "$2" in *' '*) ;; *) return 0 ;; esac
  case "$2" in /*) [ -e "$2" ] || return 1 ;; *) return 1 ;; esac
  part=$2
  while :; do
    case "$part" in *' '*) part=${part% *} ;; *) return 0 ;; esac
    [ ! -e "$part" ] || return 1
  done
}

ppid_of() {
  local p=${HI_PROC:-/proc}
  if [ -r "$p/$1/stat" ]; then
    sed 's/.*) //' "$p/$1/stat" | cut -d' ' -f2
  elif [ -z "${HI_PROC:-}" ]; then
    ps -o ppid= -p "$1" 2>/dev/null | tr -d ' '
  fi
}

# --- accounts ----------------------------------------------------------------------------------

ACCOUNTS=''
accounts_json() {
  [ -n "$ACCOUNTS" ] && { printf '%s' "$ACCOUNTS"; return 0; }
  ACCOUNTS=$("$ORCA" account list --json 2>/dev/null </dev/null | jq -c '.result.claude // empty' 2>/dev/null)
  [ -n "$ACCOUNTS" ] || return 1
  printf '%s' "$ACCOUNTS"
}

# Every config dir an account of Orca's runs from: each managed account's home, and the system one.
config_dirs() {
  accounts_json | jq -r '(.accounts[]?.home), .systemDefaultHome | strings' 2>/dev/null
}

cmd_target() {
  local j
  j=$(accounts_json) || die 'cannot read `orca account list --json`'
  printf '%s' "$j" | jq -r '
    (.activeAccountIdsByRuntime.host // .activeAccountId // "system") as $id
    | ([.accounts[]? | select(.id == $id)] | first) as $a
    | if $a then [$a.home, ($a.email // ""), ($a.organizationUuid // "")]
      else [.systemDefaultHome, (.systemDefaultEmail // ""), (.systemDefaultOrganizationUuid // "")] end
    | select(.[0] != null) | @tsv'
}

# org_of <config dir>: the organization uuid Orca records for the account at that dir, or nothing. By
# identity, not by spelling: Orca's own path of a home may go through a link.
org_of() {
  local home org
  while IFS="$TAB" read -r home org; do
    [ -n "$home" ] && [ "$home" -ef "$1" ] || continue
    printf '%s' "$org"; return 0
  done <<EOF
$(accounts_json | jq -r '(.accounts[]? | [.home, (.organizationUuid // "")]), [.systemDefaultHome, (.systemDefaultOrganizationUuid // "")]
    | select((.[0] | type) == "string") | @tsv' 2>/dev/null)
EOF
}

# same_org <config dir> <config dir>: both organizations are known, and one.
same_org() {
  local a; a=$(org_of "$1")
  [ -n "$a" ] && [ "$a" = "$(org_of "$2")" ]
}

# home_of <id|email|system>: the config dir of that account, or nothing.
home_of() {
  accounts_json | jq -r --arg k "$1" '
    ([.accounts[]? | select(.id == $k or .email == $k)] | first | .home)
    // (if $k == "system" or (.systemDefaultEmail // "") == $k then .systemDefaultHome else null end) // empty' 2>/dev/null
}

# select_key <id|email|system>: what `orca account select --account` takes for it. Orca matches
# its managed accounts' ids and emails, but not the system sign-in's email (its `system` row in
# `orca account list` has none, highness#325): that email becomes `system`.
select_key() {
  local k
  k=$(accounts_json | jq -r --arg k "$1" '
    if any(.accounts[]?; .id == $k or .email == $k) then $k
    elif (.systemDefaultEmail // "") == $k then "system"
    else $k end' 2>/dev/null)
  printf '%s' "${k:-$1}"
}

# health: can each of Orca's Claude accounts run (lib/account-health.sh)? One row each:
# mark (* the selected one, else -)<TAB>id<TAB>email<TAB>state<TAB>detail. An account whose
# usage endpoint gives no figures costs one tiny `claude -p`.
cmd_health() {
  local j rows id email home act
  j=$(accounts_json) || die 'cannot read `orca account list --json`'
  act=$(printf '%s' "$j" | jq -r '.activeAccountIdsByRuntime.host // .activeAccountId // "system"')
  rows=$(printf '%s' "$j" | jq -r '(.accounts[]? | select((.home | type) == "string") | [.id, (.email // .id), .home]),
    (select((.systemDefaultHome | type) == "string") | ["system", (.systemDefaultEmail // "system"), .systemDefaultHome])
    | @tsv')
  while IFS="$TAB" read -r id email home; do
    [ -n "$id" ] && [ -d "$home" ] || continue
    account_health "$home"
    printf '%s\t%s\t%s\t%s\t%s\n' "$([ "$id" = "$act" ] && echo '*' || echo -)" "$id" "$email" "$AH_STATE" "$AH_DETAIL"
  done <<EOF
$rows
EOF
}

email_of() {
  local d; d=$(phys "$1")
  accounts_json | jq -r --arg d "$d" '
    ([.accounts[]? | select(.home == $d)] | first | .email)
    // (if .systemDefaultHome == $d then .systemDefaultEmail else null end) // $d'
}

cmd_lost() {
  [ $# -eq 2 ] || usage
  jq -rn --slurpfile a <(cat "$(_claude_json "$(cfg_dir "$1")")" 2>/dev/null || echo '{}') \
         --slurpfile b <(cat "$(_claude_json "$(cfg_dir "$2")")" 2>/dev/null || echo '{}') '
    (($a[0].claudeAiMcpEverConnected // []) - ($b[0].claudeAiMcpEverConnected // []))[]
    | sub("^claude\\.ai "; "")'
}

# --- sessions ----------------------------------------------------------------------------------

# One row per live interactive session in an Orca pane:
# handle, session, status, config dir, pid, cwd.
cmd_sessions() {
  local d f row pid h
  while IFS= read -r d; do
    [ -n "$d" ] && [ -d "$d/sessions" ] || continue
    d=$(phys "$d")
    for f in "$d"/sessions/*.json; do
      [ -f "$f" ] || continue
      row=$(jq -r 'select((.kind // "interactive") == "interactive" and (.sessionId | type) == "string")
                   | [.pid, .sessionId, (.status // "unknown"), (.cwd // "")] | @tsv' "$f" 2>/dev/null) || continue
      [ -n "$row" ] || continue
      pid=$(printf '%s' "$row" | cut -f1)
      alive "$pid" || continue
      h=$(penv "$pid" ORCA_TERMINAL_HANDLE)
      [ -n "$h" ] || continue
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$h" "$(printf '%s' "$row" | cut -f2)" \
        "$(printf '%s' "$row" | cut -f3)" "$d" "$pid" "$(printf '%s' "$row" | cut -f4)"
    done
  done <<EOF
$(config_dirs)
EOF
}

# status <config dir> <pid>: what the session's own status file says now.
status_of() { jq -r '.status // "unknown"' "$1/sessions/$2.json" 2>/dev/null || printf gone; }

# The pid of this session: the closest ancestor among the session pids given on stdin.
self_pid() {
  local pids p n=0
  pids=$(cat)
  if [ -n "${HI_ACCOUNT_SELF:-}" ]; then printf '%s' "$HI_ACCOUNT_SELF"; return 0; fi
  p=$$
  while [ -n "$p" ] && [ "$p" != 0 ] && [ "$p" != 1 ] && [ $n -lt 32 ]; do
    case "$NL$pids$NL" in *"$NL$p$NL"*) printf '%s' "$p"; return 0 ;; esac
    p=$(ppid_of "$p"); n=$((n + 1))
  done
  return 1
}
NL='
'

# The flags of Claude Code by what follows them, from `claude --help` and, for the hidden ones, from
# what the command does with them (measured, 2.1.355). A flag missing here is unknown, never guessed.
FLAGS_NONE='--allow-account-switch --allow-dangerously-skip-permissions --ax-screen-reader --background
  --bare --bg --brief --chrome --continue -c --dangerously-skip-permissions --desktop
  --disable-slash-commands --enable-auth-status --enable-auto-mode
  --exclude-dynamic-system-prompt-sections --fork-session --forward-subagent-text --ide
  --include-hook-events --include-partial-messages --init --maintenance --no-chrome
  --no-session-persistence --print -p --replay-user-messages --restricted --safe-mode
  --strict-mcp-config --verbose'
FLAGS_ONE='--advisor --agent --agent-color --agent-id --agent-name --agents --append-system-prompt
  --append-system-prompt-file --autocompact --debug-file --effort --environment --fallback-model
  --input-format --json-schema --max-budget-usd --max-thinking-tokens --max-turns --model --name -n
  --output-format --parent-session-id --permission-mode --permission-prompt-tool
  --permission-prompts --plugin-dir --plugin-dir-no-mcp --plugin-url --prefill
  --remote-control-session-name-prefix --resume-session-at --rewind-files --sdk-url --session-id
  --setting-sources --settings --system-prompt --system-prompt-file --system-prompt-snapshot
  --task-budget --team-name --teammate-mode --thinking --workload'
FLAGS_MAYBE='--cloud --debug -d --from-pr --prompt-suggestions --rc --remote-control --resume -r
  --teleport --worktree -w'
FLAGS_LIST='--add-dir --allowedTools --allowed-tools --betas --channels
  --dangerously-load-development-channels --disallowedTools --disallowed-tools --file --mcp-config
  --tools'

# relaunch_args: an argv (pargv) on stdin, the session's flags and their values from it, one per
# line, each after a "=" (so an empty value is still a line). Left out: arg0, any earlier resume, the
# note an earlier version left, and the start prompt, which --resume would send again (highness#355).
# It reads the line as Claude Code does (measured, 2.1.355): a flag that needs a value takes the next
# argument whatever it is; one that may have a value takes the next unless it starts with a dash; a
# list goes on up to the next dash; after --flag=value, and after --, a word is the prompt.
# When it cannot be told what to keep, the reason and exit 1: a flag it does not know with a word
# after it, or a kept value with a newline, which cannot be typed into a pane as one line.
relaunch_args() {
  NOTE="$NOTE_HEAD" NONE="$FLAGS_NONE" ONE="$FLAGS_ONE" MAYBE="$FLAGS_MAYBE" LIST="$FLAGS_LIST" awk '
    function kinds(list, k,   a, n, i) { n = split(list, a, " "); for (i = 1; i <= n; i++) kind[a[i]] = k }
    function put(s) {
      if (drop || why != "") return
      if (index(s, "\036")) { why = "the value of " flag " holds a newline"; return }
      out = out "=" s "\n"
    }
    function value(s) {   # the first value of a flag that needs one: the flag was held until now
      if (flag == "--append-system-prompt" && index(s, ENVIRON["NOTE"]) == 1) return
      put(flag); put(s)
    }
    BEGIN {
      kinds(ENVIRON["NONE"], "none"); kinds(ENVIRON["ONE"], "one")
      kinds(ENVIRON["MAYBE"], "maybe"); kinds(ENVIRON["LIST"], "list")
    }
    NR == 1 || why != "" || ended { next }
    st == "one" { value($0); st = ""; next }
    st == "list" { value($0); st = "more"; next }
    { dash = (length($0) > 1 && substr($0, 1, 1) == "-") }
    st == "unknown" && (!dash || $0 == "--") {
      why = "after " flag " it cannot be told whether the next argument is its value or the start prompt"; next }
    !dash && st == "maybe" { put($0); st = ""; next }
    !dash && st == "more" { put($0); next }
    { st = "" }
    $0 == "--" { ended = 1; next }
    !dash { next }   # the start prompt
    {
      flag = $0; joined = 0
      if (flag ~ /^--/) { if (i = index(flag, "=")) { flag = substr(flag, 1, i - 1); joined = 1 } }
      else if (length(flag) > 2 && flag ~ /^-[ndrw]/) { flag = substr(flag, 1, 2); joined = 1 }
      drop = (flag ~ /^(--resume|-r|--session-id|--continue|-c|--fork-session)$/)
      if (joined) { put($0); next }
      st = (flag in kind) ? kind[flag] : "unknown"
      if (st != "one" && st != "list") put($0)
    }
    END {
      # Claude Code does not start without the value: it was empty, and lost at the end of the text.
      if (st == "one" || st == "list") value("")
      if (why != "") { print why; exit 1 }
      printf "%s", out
    }'
}

# idle_wait <handle> <config dir> <pid> <deadline epoch>: exit 0 once the session is idle.
idle_wait() {
  local st
  while :; do
    st=$(status_of "$2" "$3")
    if [ "$st" = idle ] && [ "$(orca_terminal "$ORCA" wait --terminal "$1" --for tui-idle --timeout-ms 3000 |
          jq -r '.ok // false' 2>/dev/null)" = true ]; then
      # Read once more: a turn may have started between the two looks.
      [ "$(status_of "$2" "$3")" = idle ] && return 0
    fi
    [ "$(date +%s)" -lt "$4" ] || return 1
    sleep 2
  done
}

# started <config dir> <session>: the pid of a live process of that session under that dir.
started() {
  local f pid
  for f in "$1"/sessions/*.json; do
    [ -f "$f" ] || continue
    pid=$(jq -r --arg s "$2" 'select(.sessionId == $s) | .pid' "$f" 2>/dev/null)
    [ -n "$pid" ] && alive "$pid" && { printf '%s' "$pid"; return 0; }
  done
  return 1
}

# cfg_dir <config dir>: that dir as wt.sh and _claude_json take it. Claude Code's default ~/.claude is no dir at
# all: run without CLAUDE_CONFIG_DIR, it keeps its config in ~/.claude.json (highness-91).
cfg_dir() { [ "$(phys "$1")" = "$(phys "$HOME/.claude")" ] || printf '%s' "$1"; }

# dialog_row <handle> <session> <kind> [<what happened>]: the row for a pane on a question.
dialog_row() {
  printf 'dialog\t%s\t%s\t%swaits on %s. Only the person can answer it, in that pane\n' "$1" "$2" "${4:-}" "$(screen_say "$3")"
}

# waiting_panes <handles not to look at>: "<handle> <session> <kind>" (tabs) of every other agent pane that waits on one of
# the named questions, `-` for a session Claude Code does not list. Orca's list has no identity for
# a pane whose agent never got past its first question, so those are read too.
waiting_panes() {
  local h k all sid
  all=$(cmd_sessions)
  orca_terminal "$ORCA" list --limit 10000 \
    | jq -r '.result.terminals[]? | select(.connected == true and ((.agentIdentity // "claude") == "claude")) | .handle' 2>/dev/null \
    | while IFS= read -r h; do
        case "$NL$1$NL" in *"$NL$h$NL"*) continue ;; esac
        k=$(screen_waits "$ORCA" "$h") && [ "$k" != dialog ] || continue
        sid=$(printf '%s\n' "$all" | awk -F'\t' -v h="$h" '$1 == h { if (!f++) print $2 }')
        printf '%s\t%s\t%s\n' "$h" "${sid:--}" "$k"
      done
}

# lost_list <from> <to>: the lost connectors on one line, for a row.
lost_list() { cmd_lost "$1" "$2" | paste -sd, - | sed 's/,/, /g'; }

# --- another organization (highness#544) ----------------------------------------------------------

CREW_SH="${HI_CREW_SH:-$HERE/crew.sh}"
chosen() { case "$1$NL" in *"$NL$2$NL"*|*"$NL$3$NL"*) return 0 ;; esac; return 1; }

# route <handle> <session> <from dir> <to dir> <cwd>: what the move does with that session:
#   move             as ever: one organization, or the person chose to copy
#   replace:<KEY>    a hi-crew worker at work
#   left:<KEY>       a hi-crew worker that reported
#   fresh | ask      any other: the person's choice, or none yet
#   unsure           whether it is a worker cannot be told
route() {
  local w rc
  ! same_org "$3" "$4" || { echo move; return; }
  w=$(bash "$CREW_SH" worker-at "$1" "$2" "$5" 2>/dev/null </dev/null); rc=$?
  case $rc in
    0) case "$w" in *"${TAB}done${TAB}"*) echo "left:${w%%"$TAB"*}" ;; *) echo "replace:${w%%"$TAB"*}" ;; esac ;;
    1) if chosen "$copy" "$1" "$2"; then echo move
       elif chosen "$fresh" "$1" "$2"; then echo fresh
       else echo ask; fi ;;
    *) echo unsure ;;
  esac
}

# stay_row <how> <handle> <session> <from dir> <to dir>: the row of a session nothing is done to.
stay_row() {
  case "$1" in
    ask) printf 'ask\t%s\t%s\t%s and %s are not known to be of one organization, so nothing was done to it. The person decides: --copy %s moves it with its whole history, which that organization can then read; --fresh %s starts a new session in its pane from a summary of it; neither leaves it where it is\n' \
      "$2" "$3" "$(email_of "$4")" "$(email_of "$5")" "$2" "$2" ;;
    unsure) printf 'failed\t%s\t%s\tanother organization, and whether it is a hi-crew worker cannot be told now; nothing was done to it. Run the move again\n' "$2" "$3" ;;
    left:*) printf 'left\t%s\t%s\tthe worker of %s, which has reported: nothing is left to hand over, so it stays on the old account. When its ticket needs more work: crew.sh resume %s --replace\n' "$2" "$3" "${1#*:}" "${1#*:}" ;;
  esac
}

# replace_one <KEY> <handle> <session> <from dir> <pid> <deadline> <dry> <the account question it is on>
replace_one() {
  local key=$1 h=$2 sid=$3 k='' err rc
  if [ "$7" = 1 ]; then
    printf 'would-replace\t%s\t%s\tthe worker of %s, and another organization: it is stopped, its chat stays, and a new worker starts in its workspace, on its branch and PR\n' "$h" "$sid" "$key"
    return 0
  fi
  if [ -z "$8" ]; then
    k=$(screen_waits "$ORCA" "$h") || k=''
    case "$k" in
      account|copy) ;;
      '') idle_wait "$h" "$4" "$5" "$6" || { printf 'busy\t%s\t%s\tstill mid-turn; run the move again once it is idle\n' "$h" "$sid"; return 3; } ;;
      *) dialog_row "$h" "$sid" "$k"; return 1 ;;
    esac
  fi
  err=$(HI_WORKER_ACCOUNT=$(cmd_target | cut -f1) bash "$CREW_SH" resume "$key" --replace 2>&1 >/dev/null </dev/null); rc=$?
  case $rc in
    0) printf 'replaced\t%s\t%s\tthe worker of %s was stopped, its chat left where it was; a new worker has the ticket, in the same workspace\n' "$h" "$sid" "$key" ;;
    5) printf 'replaced\t%s\t%s\tthe worker of %s was stopped and a new one started, but Orca did not see it take its brief: look at its pane, never start it again\n' "$h" "$sid" "$key"; return 1 ;;
    *) printf 'failed\t%s\t%s\tthe worker of %s: %s\n' "$h" "$sid" "$key" \
         "$(printf '%s\n' "$err" | awk '/^crew: resume: /{ l = substr($0, 15) } NF { e = $0 } END { print (l != "" ? l : e) }')"; return 1 ;;
  esac
}

new_uuid() {
  local u=${HI_UUID:-}
  [ -n "$u" ] || u=$(uuidgen 2>/dev/null) || u=''
  [ -n "$u" ] || u=$(cat /proc/sys/kernel/random/uuid 2>/dev/null) || u=''
  printf '%s' "$u" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

SUMMARY_ASK='Write a handover of this session for a new one that has seen none of it and continues the work. Say, in plain text and in this order: what the person asked for and why; what is done, with paths, commits, links and ids; what is in progress and the exact next step; what was decided and by whom; what waits on whom; what was tried and failed. Leave out secrets and anything the next session does not need. Reply with the handover alone.'

# summarize <session> <config dir> <cwd> <file>: the handover of that session, written under its own
# account by a copy of it that has no tools and is not saved. Exit 1 with the reason: there is none.
summarize() {
  local out t
  out=$(cd "$3" 2>/dev/null || exit
    if [ -z "$(cfg_dir "$2")" ]; then unset CLAUDE_CONFIG_DIR; else CLAUDE_CONFIG_DIR=$2; export CLAUDE_CONFIG_DIR; fi
    # A key or token in this session's environment would send the chat to another account.
    [ -z "$(ah_token "$2")" ] || ah_plan_only
    HI_THREADS_INNER=1; export HI_THREADS_INNER
    timed "${HI_SUMMARY_TIMEOUT:-300}" "${HI_CLAUDE:-claude}" -p --resume "$1" --fork-session --no-session-persistence \
      --output-format json --strict-mcp-config --settings '{"disableAllHooks":true}' --tools '' -- "$SUMMARY_ASK" 2>/dev/null </dev/null)
  t=$(printf '%s' "$out" | jq -r 'select(.is_error != true) | .result | strings' 2>/dev/null)
  if [ -z "$(printf '%s' "$t" | tr -d ' \n\t')" ]; then
    out=$(printf '%s' "$out" | jq -r '.result | strings' 2>/dev/null | sed -n 1p | cut -c1-200)
    printf '%s' "${out:-its old account gave no answer}"
    return 1
  fi
  (umask 077; mkdir -p "$(dirname "$4")" && {
    printf '# You continue the work of an earlier session\n\n'
    printf 'It ran under an account of another organization, and its chat stays there: never look for its\n'
    printf 'transcript. This is its own summary of the work; check what it says before you rely on it. Tell the\n'
    printf 'person in two lines where things stand, then wait for them.\n\n---\n\n%s\n' "$t"
  } >"$4") || { printf 'the summary could not be written to %s' "$4"; return 1; }
}

# chat_size <config dir> <session>: how long its transcript is, to see that it went on meanwhile.
chat_size() { cat "$1"/projects/*/"$2.jsonl" 2>/dev/null | wc -c | tr -d ' '; }

# move_one <handle> <session> <from dir> <pid> <to dir> <deadline> <dry> <cwd> [fresh]: prints one result
# row. With fresh, a new session that reads a summary takes the pane instead of the old one's chat.
move_one() {
  local h=$1 sid=$2 from=$3 pid=$4 to=$5 deadline=$6 dry=$7 cwd=${8:-} new=${9:-} lost line a i k argv flags nsid=$2 file='' size
  if k=$(screen_waits "$ORCA" "$h"); then dialog_row "$h" "$sid" "$k"; return 1; fi
  if [ -z "$(penv "$pid" ORCA_CLAUDE_PROFILE_POINTER)" ]; then
    printf 'skipped\t%s\t%s\tits pane has no Orca claude wrapper: restart it there by hand\n' "$h" "$sid"
    return 1
  fi
  if ! argv=$(pargv "$pid"); then
    printf 'skipped\t%s\t%s\tmacOS shows its arguments as one text, and %s. Restart it in its pane by hand: /exit, then claude --resume %s with the flags it had\n' \
      "$h" "$sid" "$argv" "$sid"
    return 1
  fi
  if ! flags=$(printf '%s\n' "$argv" | relaunch_args); then
    printf 'skipped\t%s\t%s\tits start arguments cannot be carried over: %s. Restart it in its pane by hand: /exit, then claude --resume %s with the flags it had\n' \
      "$h" "$sid" "$flags" "$sid"
    return 1
  fi
  lost=$(lost_list "$from" "$to")
  if [ -n "$new" ]; then
    nsid=$(new_uuid)
    [ -n "$nsid" ] || { printf 'failed\t%s\t%s\tno id for a new session: neither uuidgen nor /proc is there\n' "$h" "$sid"; return 1; }
    file="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/account-fresh/$nsid.md"
    # One word, before the flags: no flag takes it for its value, and macOS shows it whole.
    line="claude $(_q "@$file") --session-id $nsid"
  else line="claude --resume $sid"; fi
  while IFS= read -r a; do
    [ -n "$a" ] && line="$line $(_q "${a#=}")"
  done <<EOF
$flags
EOF
  if [ "$dry" = 1 ] && [ -n "$new" ]; then
    printf 'would-fresh\t%s\t%s\ta new session in its pane, from a summary written under %s%s\n' "$h" "$sid" "$(email_of "$from")" "${lost:+${TAB}lost connectors: $lost}"
    return 0
  fi
  if [ "$dry" = 1 ]; then
    printf 'would-move\t%s\t%s\t%s%s\n' "$h" "$sid" "$line" "${lost:+${TAB}lost connectors: $lost}"
    return 0
  fi
  if ! idle_wait "$h" "$from" "$pid" "$deadline"; then
    printf 'busy\t%s\t%s\tstill mid-turn; run the move again once it is idle\n' "$h" "$sid"
    return 3
  fi
  # Again, after the wait: its status file says idle with the account question up, and /exit with
  # its Enter would answer it.
  if k=$(screen_waits "$ORCA" "$h"); then dialog_row "$h" "$sid" "$k"; return 1; fi
  if [ -n "$new" ]; then
    size=$(chat_size "$from" "$sid")
    k=$(summarize "$sid" "$from" "$cwd" "$file") \
      || { printf 'failed\t%s\t%s\tno summary, so nothing was done to it: %s. Copy it or leave it instead\n' "$h" "$sid" "$k"; return 1; }
    # The person may have typed there meanwhile: the summary has none of that.
    if [ "$(chat_size "$from" "$sid")" != "$size" ] || ! idle_wait "$h" "$from" "$pid" 0; then
      rm -f "$file"
      printf 'busy\t%s\t%s\tit went on while its summary was written; run the move again once it is idle\n' "$h" "$sid"
      return 3
    fi
    if k=$(screen_waits "$ORCA" "$h"); then rm -f "$file"; dialog_row "$h" "$sid" "$k"; return 1; fi
  fi
  [ ! -d "$cwd" ] || bash "$WT_SH" --repo "$cwd" trust --here --from "$(cfg_dir "$from")" --config-dir "$(cfg_dir "$to")" >/dev/null
  "$ORCA" terminal send --terminal "$h" --text /exit --enter --json >/dev/null 2>&1 </dev/null \
    || { printf 'failed\t%s\t%s\tcould not type /exit\n' "$h" "$sid"; return 1; }
  i=0
  while alive "$pid" && [ $i -lt "${HI_MOVE_EXIT_WAIT:-20}" ]; do sleep 1; i=$((i + 1)); done
  if alive "$pid"; then
    printf 'failed\t%s\t%s\tthe session did not exit after /exit; look at the pane\n' "$h" "$sid"
    return 1
  fi
  "$ORCA" terminal send --terminal "$h" --text "$line" --enter --json >/dev/null 2>&1 </dev/null \
    || { printf 'failed\t%s\t%s\texited, but the relaunch line was not typed: run in the pane: %s\n' "$h" "$sid" "$line"; return 1; }
  i=0
  k=''
  while ! started "$to" "$nsid" >/dev/null && [ $i -lt "${HI_MOVE_START_WAIT:-90}" ]; do
    k=$(screen_waits "$ORCA" "$h") && break   # folder trust comes before the session is listed
    sleep 1; i=$((i + 1))
  done
  [ -n "$k" ] || k=$(screen_settled "$ORCA" "$h") || k=''
  if [ -n "$k" ]; then
    dialog_row "$h" "$sid" "$k" "relaunched on $(email_of "$to")${lost:+ (lost connectors: $lost)}, but "
    return 1
  fi
  if started "$to" "$nsid" >/dev/null; then
    [ -z "$new" ] || { printf 'fresh\t%s\t%s\ta new session, %s, runs in its pane on %s and reads %s%s\n' "$h" "$sid" "$nsid" "$(email_of "$to")" "$file" "${lost:+; lost connectors: $lost}"; return 0; }
    # The account the watch had placed it on is not its own any more (place.sh).
    bash "$CREW_SH" list --last 2>/dev/null </dev/null | jq -r --arg w "$cwd" --arg a "$from" \
      'select(.account == $a and (.workspace // "" | sub("^.*::"; "")) == $w) | .key' 2>/dev/null \
      | while IFS= read -r k; do bash "$CREW_SH" record "$k" '{"account": ""}' >/dev/null 2>&1 </dev/null; done
    printf 'moved\t%s\t%s\t%s%s\n' "$h" "$sid" "$(email_of "$to")" "${lost:+; lost connectors: $lost}"
    return 0
  fi
  printf 'unconfirmed\t%s\t%s\trelaunched, but not seen running on %s: look at the pane (a dialog?)%s\n' "$h" "$sid" "$(email_of "$to")" "${lost:+; lost connectors: $lost}"
  return 1
}

# only_named <field> <field>: the rows on stdin whose handle or session (those fields) --only names
# (cmd_move's $only). Through the environment: a newline in an `awk -v` value is an error in BSD awk.
only_named() {
  ONLY="$only" awk -F'\t' -v a="$1" -v b="$2" '
    BEGIN { n = split(ENVIRON["ONLY"], o, "\n"); for (i = 1; i <= n; i++) if (o[i] != "") want[o[i]] = 1 }
    ($a in want) || ($b in want)'
}

cmd_move() {
  local waits only='' copy='' fresh='' wait=600 dry=0 to rows row h sid from pid self='' selfrow='' rc=0 r deadline orgs_differ=0 lost how k key all
  while [ $# -gt 0 ]; do
    case "$1" in
      --only) only="$only$NL${2:-}"; shift 2 ;;
      --copy) [ -n "${2:-}" ] || usage; copy="$copy$NL$2"; shift 2 ;;
      --fresh) [ -n "${2:-}" ] || usage; fresh="$fresh$NL$2"; shift 2 ;;
      --wait) wait=${2:-}; shift 2 ;;
      --dry-run) dry=1; shift ;;
      *) usage ;;
    esac
  done
  case "$wait" in ''|*[!0-9]*) usage ;; esac
  to=$(cmd_target | cut -f1) || to=''
  [ -n "$to" ] && [ -d "$to" ] || die 'cannot tell which account Orca has selected'
  to=$(phys "$to")
  rows=$(cmd_sessions | awk -F'\t' -v to="$to" '$4 != to')
  if [ -n "$only" ]; then
    rows=$(printf '%s\n' "$rows" | only_named 1 2)
  else
    # A worker the watch placed on that account stays there: it is not left over from a switch.
    rows=$(printf '%s\n' "$rows" | PLACED=$(bash "$CREW_SH" list --last 2>/dev/null </dev/null \
      | jq -r 'select((.account // "") != "") | "\(.account)\t\(.workspace // "" | sub("^.*::"; ""))"' 2>/dev/null) awk -F'\t' '
      BEGIN { n = split(ENVIRON["PLACED"], p, "\n"); for (i = 1; i <= n; i++) if (p[i] != "") at[p[i]] = 1 }
      !(($4 "\t" $6) in at)')
  fi
  # First what waits on the person in the panes this move does not touch: they were silently left
  # out (on the selected account already) or never seen (no session listed yet).
  waits=$(waiting_panes "$(printf '%s\n' "$rows" | cut -f1)$NL${ORCA_TERMINAL_HANDLE:-}")
  [ -z "$only" ] || waits=$(printf '%s\n' "$waits" | only_named 1 2)
  # A worker at work on the account question, its chat of another organization: that is not to be
  # copied, so there is nothing to answer.
  while IFS="$TAB" read -r h sid k; do
    [ -n "$h" ] || continue
    key=''
    case "$k" in account|copy)
      key=$(bash "$CREW_SH" worker-at "$h" "$sid" 2>/dev/null </dev/null) || key=''
      case "$key" in *"${TAB}done${TAB}"*|*"${TAB}same") key='' ;; *) key=${key%%"$TAB"*} ;; esac ;;
    esac
    if [ -n "$key" ]; then replace_one "$key" "$h" "$sid" '' '' 0 "$dry" "$k" || rc=1
    else dialog_row "$h" "$sid" "$k"; rc=1; fi
  done <<EOF
$waits
EOF
  [ -n "$rows" ] || [ -z "$waits" ] || return "$rc"
  [ -n "$rows" ] || { say "nothing to move: every session is on $(email_of "$to")"; return 0; }
  self=$(printf '%s\n' "$rows" | cut -f5 | self_pid) || self=''
  for k in $copy $fresh; do
    printf '%s\n' "$rows" | cut -f1,2 | tr '\t' '\n' | grep -xF -- "$k" >/dev/null || say "$k: no such session to move"
  done
  # What becomes of each, as its seventh field; the workers first, before a session that coordinates them.
  all=$rows; rows=''
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    how=$(route "$(printf '%s' "$row" | cut -f1)" "$(printf '%s' "$row" | cut -f2)" "$(printf '%s' "$row" | cut -f4)" "$to" "$(printf '%s' "$row" | cut -f6)")
    case "$how" in replace:*) rows="$row$TAB$how$NL$rows" ;; *) rows="$rows$row$TAB$how$NL" ;; esac
  done <<EOF
$all
EOF
  deadline=$(($(date +%s) + wait))
  # Rounds: each round moves every session idle at that moment, so a busy one never holds back
  # an idle one behind it. A busy one waits for a later round, and is reported only when the
  # deadline has passed.
  local pending=$rows next out last=0
  while [ -n "$pending" ]; do
    [ "$(date +%s)" -lt "$deadline" ] || last=1
    next=''
    while IFS= read -r row; do
      [ -n "$row" ] || continue
      h=$(printf '%s' "$row" | cut -f1); sid=$(printf '%s' "$row" | cut -f2)
      from=$(printf '%s' "$row" | cut -f4); pid=$(printf '%s' "$row" | cut -f5)
      if [ -n "$self" ] && [ "$pid" = "$self" ]; then selfrow=$row; continue; fi
      how=$(printf '%s' "$row" | cut -f7)
      case "$how" in
        move) out=$(move_one "$h" "$sid" "$from" "$pid" "$to" 0 "$dry" "$(printf '%s' "$row" | cut -f6)"); r=$? ;;
        fresh) out=$(move_one "$h" "$sid" "$from" "$pid" "$to" 0 "$dry" "$(printf '%s' "$row" | cut -f6)" fresh); r=$? ;;
        replace:*) out=$(replace_one "${how#*:}" "$h" "$sid" "$from" "$pid" 0 "$dry" ''); r=$? ;;
        *) out=$(stay_row "$how" "$h" "$sid" "$from" "$to"); r=1; case "$how" in left:*) r=0 ;; esac ;;
      esac
      if [ "$r" = 3 ] && [ "$last" = 0 ]; then next="$next$row$NL"; continue; fi
      printf '%s\n' "$out"
      case "$r" in 0) [ "$how" != move ] || same_org "$from" "$to" || orgs_differ=1 ;; 3) [ "$rc" = 1 ] || rc=3 ;; *) rc=1 ;; esac
    done <<EOF
$pending
EOF
    pending=$next
    [ -z "$pending" ] || sleep "${HI_MOVE_ROUND:-5}"
  done
  if [ -n "$selfrow" ]; then
    h=$(printf '%s' "$selfrow" | cut -f1); sid=$(printf '%s' "$selfrow" | cut -f2)
    from=$(printf '%s' "$selfrow" | cut -f4); how=$(printf '%s' "$selfrow" | cut -f7)
    lost=$(lost_list "$from" "$to")
    r=''; [ "$how" != fresh ] || r=', as a new session from a summary'
    case "$how" in
      move|fresh) ;;
      replace:*|left:*) printf 'failed\t%s\t%s\tthis session is the worker of %s, and another organization: a worker cannot replace itself. Run the move from another session\n' "$h" "$sid" "${how#*:}"
        return 1 ;;
      *) stay_row "$how" "$h" "$sid" "$from" "$to"; return 1 ;;
    esac
    if [ "$dry" = 1 ]; then
      printf 'self\t%s\t%s\tthis session; it would move once its turn ends%s%s\n' "$h" "$sid" "$r" "${lost:+; lost connectors: $lost}"
    elif [ "${HI_ACCOUNT_DETACH:-1}" = 0 ]; then
      move_one "$h" "$sid" "$(printf '%s' "$selfrow" | cut -f4)" "$self" "$to" "$deadline" 0 "$(printf '%s' "$selfrow" | cut -f6)" "${how#move}" || rc=1
    else
      # The move waits for this turn to end, so it runs on after this script: detached from the
      # session's process group, which /exit takes down.
      local log="${XDG_STATE_HOME:-$HOME/.local/state}/highness/account-move.log"
      mkdir -p "$(dirname "$log")" 2>/dev/null
      # The person's choice goes along: the run it starts decides anew.
      set -- --only "$h" --wait "$wait"
      if [ "$how" = fresh ]; then set -- "$@" --fresh "$h"; elif ! same_org "$from" "$to"; then set -- "$@" --copy "$h"; fi
      if command -v setsid >/dev/null 2>&1; then
        HI_ACCOUNT_SELF='-' setsid nohup bash "$0" move "$@" >>"$log" 2>&1 </dev/null &
      else
        HI_ACCOUNT_SELF='-' nohup bash "$0" move "$@" >>"$log" 2>&1 </dev/null &
      fi
      printf 'self\t%s\t%s\tthis session moves once its turn ends%s (log: %s)%s\n' "$h" "$sid" "$r" "$log" "${lost:+; lost connectors: $lost}"
    fi
  fi
  [ "$orgs_differ" = 0 ] || [ "$dry" = 1 ] || say "the first turn of a session moved to another organization rereads its chat: Claude cannot reuse thinking written under another one, so that turn is slower and costs more"
  return "$rc"
}

[ $# -ge 1 ] || usage
verb=$1; shift
case "$verb" in
  target)   need; cmd_target ;;
  sessions) need; cmd_sessions ;;
  lost)     command -v jq >/dev/null 2>&1 || die 'jq is required'; cmd_lost "$@" ;;
  move)     need; cmd_move "$@" ;;
  same-org) [ $# -eq 2 ] || usage; need; same_org "$1" "$2" ;;
  restart-mode) command -v jq >/dev/null 2>&1 || die 'jq is required'; cmd_restart_mode ;;
  select)   need; cmd_select "$@" ;;
  health)   need; cmd_health ;;
  *) usage ;;
esac
