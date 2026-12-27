#!/usr/bin/env bash
# setup.sh — what a machine and a person need before the first /hi-crew:start, and what the repo
# in the cwd needs on top. Read-only: /hi-crew:setup renders the rows, proposes one fix per gap and runs
# each only on a yes.
#
# Usage:
#   setup.sh status        one row per item: section<TAB>name<TAB>state<TAB>detail
#   setup.sh profile       the Claude Code config dir Orca starts workers under<TAB>why
#   setup.sh config-dirs   every Claude Code config dir Orca uses, the worker profile first, one
#                          per line (what /hi-crew:meet reads sessions from)
#   setup.sh loads <plugin> <repo dir> [<config dir>]
#                          does a session in that repo, under that config dir (default: the worker
#                          profile), load the plugin? Exit 0 yes, printing each entry as
#                          id<TAB>scope<TAB>installPath; 1 no; 3 cannot tell (no such dir, no
#                          claude, its plugin list failed). Asked of the repo's main checkout, so
#                          a start can ask before the workspace exists (crew.sh loads)
#
# Sections and rows:
#   machine  jq, orca, account-switch (Orca's restart-on-switch setting: ok only at Never
#            restart), launcher, plugin:<name> (each highness plugin in the worker profile: on,
#            off or double, with its source: a skills-dir link or a marketplace),
#            gone:<dir> (only when that config dir, the worker profile or another Orca uses, still
#            has a highness plugin the marketplace no longer carries: its uninstall lines),
#            profile:<dir> (every other Claude config dir Orca uses: ok, or gaps against the
#            worker profile's set), pins:<installed_plugins.json> (stale project pins) or pins ok,
#            drift:<installed_plugins.json> (live project pins at another version than the user
#            install) or drift ok, hi-crew (its crew.sh),
#            hi-crew-user (whether every config dir Orca uses enables hi-crew at user scope, so
#            a worker loads it in any repo: ok, or gaps naming the dirs that do not),
#            session-state (that hi-crew registers the session-state hooks),
#            orchestration, orca-skill, watch (these three from `crew.sh setup-status`)
#   person   config, crew.agent, crew.model, crew.effort, crew.small (only when set),
#            preferences, tracker (from crew.sh; tracker only when one is configured), session.language (set, default when null, unset), umbrella (only
#            when one is in use: ok, or a row per one the person's file does not name), overlay,
#            job:<id> (each recurring job highness recommends for the project in the cwd: on,
#            missing with the command that adds it, declined; with hi-crew on, inside a repo)
#   repo     orca-project, then every row of `repo-setup.sh status` except launcher,
#            which the machine section already has. Only inside a git work tree.
#
# hi never depends on hi-crew: its rows come from the crew.sh of the hi-crew plugin enabled in the
# worker profile, found through `claude plugin list --json`, and read `hi-crew off` without it.
#
# Seams: HI_ORCA (orca.sh), HI_CLAUDE (the claude binary, default claude), HI_CLAUDE_PROFILE
# (the worker profile, skipping Orca's account), HI_ORCA_STATE_DB (orca-state.sh).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_BIN=${HI_CLAUDE:-claude}
# Every plugin of this marketplace (.claude-plugin/marketplace.json; setup_test.sh holds the two
# lists equal to it). BUNDLE only brings others by its dependencies, so it is never missing; an
# install of it is a highness install like any other.
PLUGINS='hi hi-space hi-crew hi-guard hi-threads'
BUNDLE='highness'

_row() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4"; }

# Orca's own data dir on this box (where claude-profiles/ lives), or nothing.
_orca_dirs() {
  printf '%s\n' "$HOME/Library/Application Support/orca" "$HOME/.config/orca" "$HOME/AppData/Roaming/orca"
}

# The Claude Code config dir Orca starts a worker under: Orca's active managed Claude account
# (`orca account list`: result.claude.activeAccountId) has its own profile at
# <orca data>/claude-profiles/<id>/home; with none, Claude Code's default, ~/.claude.
cmd_profile() {
  if [ -n "${HI_CLAUDE_PROFILE:-}" ]; then printf '%s\tHI_CLAUDE_PROFILE\n' "$HI_CLAUDE_PROFILE"; return; fi
  local O id d
  if O=$(bash "$HERE/orca.sh" resolve 2>/dev/null) && command -v "$O" >/dev/null 2>&1; then
    id=$("$O" account list --json 2>/dev/null | jq -r '.result.claude.activeAccountId // empty' 2>/dev/null)
    if [ -n "$id" ]; then
      while IFS= read -r d; do
        [ -d "$d/claude-profiles/$id/home" ] || continue
        printf '%s\tOrca'"'"'s active Claude account\n' "$d/claude-profiles/$id/home"; return
      done <<EOF
$(_orca_dirs)
EOF
      printf '%s\tOrca'"'"'s active Claude account %s has no profile dir here; the current one\n' \
        "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" "$id"; return
    fi
  fi
  printf '%s\tno managed Claude account in Orca: Claude Code'"'"'s default\n' "$HOME/.claude"
}

# `claude plugin list --json` as the worker profile sees it, from <cwd> (default: here). The cwd
# matters: `enabled` is what the settings that apply there say, repeated on every entry of the id
# (measured on Claude Code 2.1.348).
# Not for Claude Code's default ~/.claude: set to it, CLAUDE_CONFIG_DIR makes Claude read
# ~/.claude/.claude.json instead of ~/.claude.json, a second global config (highness-91).
_plugin_list() { # <config dir> [<cwd>]
  if [ $# -gt 1 ]; then (cd "$2" 2>/dev/null && _plugin_list "$1"); return; fi
  if [ "${1%/}" = "$HOME/.claude" ]; then (unset CLAUDE_CONFIG_DIR; "$CLAUDE_BIN" plugin list --json) 2>/dev/null </dev/null
  else CLAUDE_CONFIG_DIR=$1 "$CLAUDE_BIN" plugin list --json 2>/dev/null </dev/null; fi
}

# The plugin <name> as a session in the cwd of the list loads it: every id of it the list has
# enabled, whatever scope or project its entries were installed for, since `enabled` is already
# the answer for that cwd (measured: the hooks load exactly there). @highness and @skills-dir count
# alike; more than one line is the plugin loaded twice. Prints id<TAB>scope<TAB>installPath per id,
# of its user entry when it has one, else of this project's own: the list has every project's.
_enabled() { # <plugin list> <name> [<the list's cwd>]
  local at=${3:-$PWD}
  printf '%s' "$1" | jq -r --arg n "$2" --arg d "$at" --arg b "$(_base "$at")" '
    [.[]? | select((.id // "") | startswith($n + "@")) | select(.enabled == true)]
      | sort_by(.scope != "user", ((.projectPath // "") | . != $d and . != $b)) | unique_by(.id)[]
      | [.id, .scope, (.installPath // "")] | @tsv' 2>/dev/null
}

# The gone:<dir> row, when <plugin list> has a highness plugin that left the marketplace
# (highness#459). Claude Code loads nothing of it and says so only in `claude plugin list`, as an
# error on an enabled entry; a project pin seen from outside its project reads enabled false with
# no error. An enabled entry without one loads: a newer release's plugin, not a gone one. A
# project pin is uninstalled from its project dir; one whose dir is gone is left out.
_gone_row() { # <config dir> <plugin list>
  local id sc pp out=''
  while IFS='	' read -r id sc pp; do
    [ -n "$id" ] || continue
    [ -z "$pp" ] || [ -d "$pp" ] || continue
    out="$out${out:+; }${pp:+cd '$pp' && }CLAUDE_CONFIG_DIR='$1' claude plugin uninstall $id --scope $sc"
  done <<EOF
$(printf '%s' "$2" | jq -r --arg live " $PLUGINS $BUNDLE " '
    .[]? | select((.id // "") | endswith("@highness"))
      | (.id | sub("@highness$"; "")) as $n | select($live | contains(" " + $n + " ") | not)
      | select(.enabled != true or ((.errors // []) | length > 0))
      | [.id, (.scope // "user"), (.projectPath // "")] | @tsv' 2>/dev/null)
EOF
  [ -z "$out" ] || _row machine "gone:$1" gone "not in the highness marketplace any more, so Claude Code loads nothing of it; uninstall: $out"
}

# The main checkout of the repo <dir> is in (for a worktree too); exit 1 outside a repo.
_base() { # <dir>
  local g
  g=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  g=$(cd "$g" 2>/dev/null && pwd -P) && dirname "$g"
}

cmd_loads() { # <plugin> <repo dir> [<config dir>]
  local dir list hit
  [ $# -ge 2 ] || { echo 'usage: setup.sh loads <plugin> <repo dir> [<config dir>]' >&2; return 2; }
  dir=$(_base "$2") || dir=$(cd "$2" 2>/dev/null && pwd -P) || return 3
  list=$(_plugin_list "${3:-$(cmd_profile | cut -f1)}" "$dir") || return 3
  printf '%s' "$list" | jq -e 'type == "array"' >/dev/null 2>&1 || return 3
  hit=$(_enabled "$list" "$1" "$dir")
  [ -n "$hit" ] && printf '%s\n' "$hit"
}

# Does every config dir Orca uses enable hi-crew at user scope? Enabled only in one project's
# settings, it loads for no worker in another repo, and the budget pause (hold.sh) does nothing
# there (highness#347). Asked from /, where no project's settings apply. A dir whose list fails
# is left to its own profile: or plugins row.
row_crew_user() { # <worker profile>
  local d list off=''
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    list=$(_plugin_list "$d" /) && printf '%s' "$list" | jq -e 'type == "array"' >/dev/null 2>&1 || continue
    [ -n "$(_enabled "$list" hi-crew)" ] || off="$off${off:+; }$d"
  done <<EOF
$(_config_dirs "$1")
EOF
  if [ -n "$off" ]; then _row machine hi-crew-user gaps "not enabled at user scope in: $off"
  else _row machine hi-crew-user ok 'every config dir Orca uses enables hi-crew at user scope'; fi
}

# Where one enabled entry comes from: a link in the skills dir (to a working copy: a local edit
# changes sessions without a release) or a marketplace install.
_source() { # <id> <installPath>
  local t
  case "$1" in
    *@skills-dir)
      t=$(cd -P "$2" 2>/dev/null && pwd -P) || t=$2
      printf 'link → %s' "$t" ;;
    *) printf 'marketplace %s' "${1#*@}" ;;
  esac
}

# The entries of _enabled as one phrase: "<id> (<scope>, <source>); …".
_entries() {
  local id sc ip out=''
  while IFS='	' read -r id sc ip; do
    [ -n "$id" ] || continue
    out="$out${out:+; }$id ($sc, $(_source "$id" "$ip"))"
  done <<EOF
$1
EOF
  printf '%s' "$out"
}

# Every Claude Code config dir Orca uses, the worker profile first: Orca's
# claude-observed-config-dirs.json (a JSON array of paths) and each claude-profiles/*/home.
# One line per existing dir, deduplicated by physical path.
_config_dirs() { # <worker profile>
  local d o p seen='' phys
  {
    printf '%s\n' "$1"
    while IFS= read -r o; do
      [ -n "$o" ] || continue
      [ -f "$o/claude-observed-config-dirs.json" ] \
        && jq -r '.[]? | strings' "$o/claude-observed-config-dirs.json" 2>/dev/null
      for p in "$o"/claude-profiles/*/home; do [ -d "$p" ] && printf '%s\n' "$p"; done
    done <<EOF
$(_orca_dirs)
EOF
  } | while IFS= read -r d; do
    [ -n "$d" ] && [ -d "$d" ] || continue
    phys=$(cd -P "$d" 2>/dev/null && pwd -P) || continue
    case "$seen" in *"
$phys
"*) continue ;; esac
    seen="$seen
$phys
"
    printf '%s\n' "$d"
  done
}

# Project-scope pins of highness plugins whose project dir is gone (an old worktree): reopening a
# workspace at that path loads the pinned, older code. Reads <dir>/plugins/installed_plugins.json;
# prints id<TAB>projectPath per stale pin.
_stale_pins() { # <installed_plugins.json>
  local id pp p
  jq -r '.plugins // {} | to_entries[] | .key as $k | .value[]?
         | select(.scope == "project" or .scope == "local") | [$k, (.projectPath // "")] | @tsv' \
    "$1" 2>/dev/null | while IFS='	' read -r id pp; do
    [ -n "$pp" ] && [ ! -d "$pp" ] || continue
    for p in $PLUGINS $BUNDLE; do
      case "$id" in "$p"@*) printf '%s\t%s\n' "$id" "$pp"; break ;; esac
    done
  done
}

# Live project pins of highness plugins at another version than the user-scope install of the same
# id: a session in that project runs other code than everywhere else (highness#128). A pin whose
# dir is gone is _stale_pins's, never drift; a pin with no user entry to compare is skipped. Both
# sides compare by version, then by gitCommitSha (the only signal for a plugin that declares no
# version). Prints id<TAB>scope<TAB>projectPath<TAB>pin version<TAB>user version per drift.
_drift() { # <installed_plugins.json>
  local id sc pp pv ps uv us p
  jq -r '.plugins // {} | to_entries[] | .key as $k
         | ([.value[]? | select(.scope == "user")] | first) as $u
         | select($u != null)
         | .value[]? | select(.scope == "project" or .scope == "local")
         | [$k, .scope, (.projectPath // ""), (.version // ""), (.gitCommitSha // ""),
            ($u.version // ""), ($u.gitCommitSha // "")] | @tsv' \
    "$1" 2>/dev/null | while IFS='	' read -r id sc pp pv ps uv us; do
    [ -n "$pp" ] && [ -d "$pp" ] || continue
    case " $PLUGINS $BUNDLE " in *" ${id%@*} "*) ;; *) continue ;; esac
    [ "$pv" = unknown ] && pv=''; [ "$uv" = unknown ] && uv=''
    if [ -n "$pv" ] && [ -n "$uv" ] && [ "$pv" != "$uv" ]; then :
    elif [ -n "$ps" ] && [ -n "$us" ] && [ "$ps" != "$us" ]; then
      pv="${pv:+$pv }$(printf '%.7s' "$ps")"; uv="${uv:+$uv }$(printf '%.7s' "$us")"
    else continue; fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$sc" "$pp" "$pv" "$uv"
  done
}

# The rows for every other config dir, and the stale pins and drift of all of them.
# <worker profile> <the plugins the worker profile loads, space-separated>
rows_profiles() {
  local prof=$1 want=$2 d list p hits n off dbl state file files='' phys pins any='' drift anyd=''
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    file="$d/plugins/installed_plugins.json"
    if [ -f "$file" ]; then
      phys="$(cd -P "$(dirname "$file")" && pwd -P)/installed_plugins.json"
      case "$files" in *"
$phys
"*) ;; *)
        files="$files
$phys
"
        pins=$(_stale_pins "$file" | awk -F'\t' '{ printf "%s%s → %s", (NR > 1 ? "; " : ""), $1, $2 }')
        if [ -n "$pins" ]; then _row machine "pins:$file" stale "$pins"; any=1; fi
        drift=$(_drift "$file" | awk -F'\t' '{ printf "%s%s: %s at %s (%s) vs %s (user)", (NR > 1 ? "; " : ""), $1, $3, $4, $2, $5 }')
        if [ -n "$drift" ]; then _row machine "drift:$file" drift "$drift"; anyd=1; fi ;;
      esac
    fi
    [ "$d" = "$prof" ] && continue
    if ! list=$(_plugin_list "$d") || ! printf '%s' "$list" | jq -e 'type == "array"' >/dev/null 2>&1; then
      _row machine "profile:$d" unknown "$CLAUDE_BIN plugin list --json failed"; continue
    fi
    _gone_row "$d" "$list"
    off=''; dbl=''
    for p in $PLUGINS; do
      hits=$(_enabled "$list" "$p")
      n=$(printf '%s' "$hits" | grep -c .)
      if [ "$n" -gt 1 ]; then dbl="$dbl${dbl:+; }$p twice: $(_entries "$hits")"
      elif [ "$n" -eq 0 ]; then
        case " $want " in *" $p "*) off="$off${off:+, }$p" ;; esac
      fi
    done
    state=ok
    if [ -n "$off" ] || [ -n "$dbl" ]; then state=gaps; fi
    if [ "$state" = ok ]; then
      _row machine "profile:$d" ok "loads the worker profile's highness plugins, each once"
    else
      _row machine "profile:$d" gaps "${off:+off: $off}${off:+${dbl:+ | }}${dbl:+double: $dbl}"
    fi
  done <<EOF
$(_config_dirs "$prof")
EOF
  [ -n "$any" ] || _row machine pins ok 'no project pin of a highness plugin points at a dir that is gone'
  [ -n "$anyd" ] || _row machine drift ok 'no live project pin of a highness plugin differs from its user install'
}

# Orca's account-switch setting (account.sh restart-mode). Orca restarts a session it moves to
# the new account in a new pane, so a hi-crew worker loses its Dispatch (highness#106).
rows_account_switch() {
  local m
  m=$(bash "$HERE/account.sh" restart-mode 2>/dev/null) || {
    _row machine account-switch unknown "cannot read Orca's setting \"When you switch accounts while Claude is running in terminals\""; return 0; }
  case "$m" in
    keep) _row machine account-switch ok 'Never restart: an account switch leaves every session in place; /hi-crew:account moves them, keeping each worker'"'"'s Dispatch' ;;
    restart) _row machine account-switch restarts 'Always restart: every account switch restarts the Claude sessions in new panes, and each hi-crew worker loses its Dispatch' ;;
    ask) _row machine account-switch restarts 'Ask: a switch from the status bar asks (untick the workers), but one from the CLI, /hi-crew:account or the pulse restarts every session and each hi-crew worker loses its Dispatch' ;;
  esac
}

rows_machine() {
  local prof why list p hit n loaded='' crew='' O ver js line
  if command -v jq >/dev/null 2>&1; then _row machine jq ok "$(command -v jq)"
  else _row machine jq missing 'hi and hi-crew read every Orca and Claude Code answer with jq'; fi

  js=$(bash "$HERE/orca.sh" available 2>/dev/null | sed -n 1p)
  if [ "$js" = ok ]; then
    O=$(bash "$HERE/orca.sh" resolve 2>/dev/null)
    ver=$("$O" status --json 2>/dev/null | jq -r '.result.runtime.appVersion // ""' 2>/dev/null)
    _row machine orca ok "${ver:-?} ($O)"
    rows_account_switch
  elif [ -n "$js" ]; then
    _row machine orca "${js%%:*}" "${js#*: }"
  else
    _row machine orca unavailable 'orca.sh available printed nothing'
  fi

  bash "$HERE/repo-setup.sh" launcher | sed 's/^/machine	/'

  line=$(cmd_profile); prof=${line%%	*}; why=${line#*	}
  if ! command -v "$CLAUDE_BIN" >/dev/null 2>&1; then
    _row machine plugins unknown "no $CLAUDE_BIN on PATH"
  elif ! list=$(_plugin_list "$prof") || ! printf '%s' "$list" | jq -e 'type == "array"' >/dev/null 2>&1; then
    _row machine plugins unknown "$CLAUDE_BIN plugin list --json failed for $prof"
  else
    for p in $PLUGINS; do
      hit=$(_enabled "$list" "$p")
      n=$(printf '%s' "$hit" | grep -c .)
      if [ "$n" -gt 1 ]; then
        _row machine "plugin:$p" double "loaded twice in $prof: $(_entries "$hit") — $why"
      elif [ "$n" -eq 1 ]; then
        _row machine "plugin:$p" on "$(_entries "$hit") in $prof — $why"
      else
        _row machine "plugin:$p" off "not enabled in $prof — $why; install: CLAUDE_CONFIG_DIR='$prof' claude plugin install $p@highness --scope user"
      fi
      if [ "$n" -gt 0 ]; then
        loaded="$loaded $p"
        [ "$p" = hi-crew ] && crew="$(printf '%s\n' "$hit" | sed -n 1p | cut -f3)/lib/crew.sh"
      fi
    done
    _gone_row "$prof" "$list"
    rows_profiles "$prof" "$loaded"
    row_crew_user "$prof"
  fi

  if [ -n "$crew" ] && [ -f "$crew" ]; then
    CREW_ROWS=$(cd "${TOP:-.}" && ORCA_CLI_COMMAND=${O:-${ORCA_CLI_COMMAND:-}} bash "$crew" setup-status 2>/dev/null) || CREW_ROWS=''
    if [ -n "$CREW_ROWS" ]; then _row machine hi-crew ok "$crew"
    else _row machine hi-crew unknown "$crew has no setup-status: an older hi-crew, update it"; fi
    # The session-state hooks (highness#27): without them dispatch and the watch read the screen only.
    if grep -q 'session-state\.sh' "$(dirname "$(dirname "$crew")")/hooks/hooks.json" 2>/dev/null; then
      _row machine session-state ok "hi-crew's hooks keep each session's state"
    else
      _row machine session-state old "this hi-crew registers no session-state hooks: dispatch and the watch read the screen only; update it"
    fi
    printf '%s\n' "$CREW_ROWS" | awk -F'\t' 'NF >= 2 && $1 !~ /^(crew\.|tracker$|preferences$)/ { print "machine\t" $0 }'
  else
    CREW_ROWS=''
    _row machine hi-crew off 'hi-crew is not enabled for workers: no orchestration, watch or crew rows'
  fi
}

rows_person() {
  local f o key
  f=${HIGHNESS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/highness/config.json}
  if [ ! -f "$f" ]; then _row person config none "$f"
  elif ! jq -e 'type == "object"' "$f" >/dev/null 2>&1; then _row person config invalid "$f is not a JSON object"
  else _row person config ok "$f"; fi

  printf '%s\n' "$CREW_ROWS" | awk -F'\t' 'NF >= 2 && $1 ~ /^(crew\.|tracker$|preferences$)/ { print "person\t" $0 }'

  # session.language (highness#63): read the way the session rules read it, personal file only.
  if key=$(bash "$HERE/config.sh" get --user .session.language 2>/dev/null) && [ -n "$key" ]; then
    _row person session.language set "$key"
  elif bash "$HERE/config.sh" has --user .session.language >/dev/null 2>&1; then
    _row person session.language default 'null: skills answer a wordless call in English, on purpose'
  else
    _row person session.language unset 'a wordless skill call (a bare /hi-crew:pulse) is answered in English'
  fi

  row_umbrella
  rows_jobs

  [ -n "${TOP:-}" ] || return 0
  if [ -f "$TOP/.claude/highness.json" ]; then _row person overlay team-file "$TOP/.claude/highness.json"; return; fi
  # A child clone of an umbrella takes the umbrella's team file (config.sh): say which one.
  if key=$(cd "$TOP" && bash "$HERE/config.sh" root 2>/dev/null) && [ -n "$key" ]; then
    _row person overlay team-file "$key/.claude/highness.json (the umbrella that lists this clone)"; return
  fi
  o=$(git -C "$TOP" config --get remote.origin.url 2>/dev/null) || o=''
  o=${o%/}; o=${o%.git}; o=${o##*:}
  o=$(printf '%s\n' "$o" | awk -F/ 'NF >= 2 { print tolower($(NF-1) "/" $NF) }')
  if [ -z "$o" ]; then _row person overlay n/a 'no origin: no overlay can name this repo'; return; fi
  for key in "$o" "${o%%/*}"; do
    if [ -f "$f" ] && jq -e --arg k "$key" '.repos[$k] | type == "object"' "$f" >/dev/null 2>&1; then
      _row person overlay ok "repos[\"$key\"] in $f"; return
    fi
  done
  _row person overlay none "no .claude/highness.json in the repo and no repos[\"$o\"] or repos[\"${o%%/*}\"] in $f"
}

# The recurring jobs highness recommends for the project in the cwd (jobs.sh recommended): only with
# hi-crew on, whose watch runs the queue.
rows_jobs() {
  local id state name job what
  [ -n "$TOP" ] && [ -n "$CREW_ROWS" ] || return 0
  bash "$HERE/jobs.sh" recommended "$BASE" 2>/dev/null | while IFS='	' read -r id state name job what; do
    case "$state" in
      on) _row person "job:$id" on "$name, $(printf '%s' "$job" | jq -r '.every // "daily"')" ;;
      declined) _row person "job:$id" declined "null under $name, on purpose" ;;
      umbrella) _row person "job:$id" on "the umbrella's job covers this clone" ;;
      *) _row person "job:$id" missing "$what; add: bash '$HERE/jobs.sh' add $name '$(printf '%s' "$job" | sed "s/'/'\\\\''/g")'" ;;
    esac
  done
}

# The umbrellas in use here and whether the person's own file names them (`umbrellas`, config.sh):
# the cwd's, the autostart root, and the roots hi-crew pinned for its Runs. Unnamed, an umbrella's
# commands, its authority list and its crew.merge on_green do not count (highness#393, #401).
row_umbrella() {
  local dirs d how rc seen='' ok=''
  dirs=$(pwd; bash "$HERE/config.sh" get --user .crew.autostart.root 2>/dev/null
    cat "${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}"/crew/roots/* 2>/dev/null)
  while IFS= read -r d; do
    case "$d" in '~/'*) d="$HOME/${d#??}" ;; esac
    [ -n "$d" ] && [ -d "$d" ] || continue
    how=$(cd "$d" && bash "$HERE/config.sh" trusted 2>/dev/null); rc=$?
    [ "$rc" = 0 ] && ok=1
    [ "$rc" = 3 ] || continue
    case "$seen" in *"|$how|"*) continue ;; esac
    seen="$seen|$how|"
    _row person umbrella unnamed "$how"
  done <<EOF
$(printf '%s\n' "$dirs" | sort -u)
EOF
  [ -n "$seen" ] || [ -z "$ok" ] || _row person umbrella ok 'your own config names every umbrella in use here'
}

rows_repo() {
  local sel
  [ -n "${TOP:-}" ] || return 0
  if sel=$(bash "$HERE/orca.sh" repo-selector "$BASE" 2>/dev/null); then
    _row repo orca-project ok "$sel ($BASE)"
  elif bash "$HERE/orca.sh" available >/dev/null 2>&1; then
    _row repo orca-project missing "Orca has no repo at $BASE"
  else
    _row repo orca-project unknown 'Orca is not available'
  fi
  bash "$HERE/repo-setup.sh" status 2>/dev/null | awk -F'\t' '$1 != "launcher" { print "repo\t" $0 }'
}

case "${1:-}" in
  status|profile|config-dirs) ;;
  loads) shift; cmd_loads "$@"; exit ;;
  *) echo 'usage: setup.sh status | profile | config-dirs | loads <plugin> <repo dir> [<config dir>]' >&2; exit 2 ;;
esac
TOP=''; BASE=''
if TOP=$(git rev-parse --show-toplevel 2>/dev/null); then
  TOP=$(cd "$TOP" && pwd -P)
  BASE=$(_base .)
else
  TOP=''
fi
case "$1" in
  profile) cmd_profile ;;
  config-dirs) _config_dirs "$(cmd_profile | cut -f1)" ;;
  status) CREW_ROWS=''; rows_machine; rows_person; rows_repo ;;
esac
