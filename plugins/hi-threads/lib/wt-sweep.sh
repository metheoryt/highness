# wt-sweep.sh — sourced by wt.sh: workspaces whose work has landed go by themselves (highness#607).
#
#   wt.sh sweep [--dry-run]          this repo's workspaces
#   wt.sh sweep --all [--dry-run]    every repo known on this machine (sw_repos)
#   wt.sh sweep --timer              --all, as jobs.sh tick calls it: nothing unless `workspaces.auto_remove`
#                                    is true in the person's own file (a repo's file never turns it on), and at
#                                    most once in HI_SWEEP_EVERY seconds (default 3600)
#
# One TSV row per workspace: removed | would (--dry-run) | stays | failed | leaked, its path, its name, why.
#
# One rule, whatever the workspace is for and whoever made it: it goes when its work has landed and nothing
# is lost with it. Losing work is the failure that matters, so it stays whenever something cannot be told: every
# check here reads its command's exit status, and a silent Orca, register, forge, tracker or process list is
# a reason to stay. The checks, the cheap ones first (sw_hold):
#   1. it can be read: not broken, not locked, its HEAD where it was listed; this session is not in it
#   2. no open entry of the register is on it (its worker may come back; the close-out removes those)
#   3. nobody is in it: no Orca agent, busy or idle, and no process of this person has its working directory
#      there, but for a shell that waits at its prompt. Another user's processes cannot be seen
#   4. nothing in it is unsaved: no operation under way, a clean status, no change hidden from it, no ignored
#      file that somebody may need (ignored.sh), no commit left on no branch, no repository inside with
#      work of its own, no mount, submodule or file that a removal would trip over
#   5. it has landed: HEAD is in the remote trunk, or a squash or a rebase left nothing of it to merge, or it is at
#      the head of a merged pull request. A pull request closed unmerged is not landed
#   6. it was left alone: for an hour when it holds commits made in it, else for a day, since one with none may
#      have been made for work about to start; and then its ticket, when it has one, is done
# 3 and 4 are asked again right before the removal, and on plain git once more after the teardown. No
# removal here passes --force: git and Orca refuse for reasons of their own too.
#
#   $STATE/workspaces/repos         main checkouts wt.sh made or swept workspaces in: how a repo is known with no Orca
#   $STATE/workspaces/removed.tsv   what went: time, path, name, branch, head, why
#   $STATE/workspaces/last, lock    the timer's last sweep (epoch); the one that runs now
#   <the worktree's git dir>/hi-sweep-failed   a removal that failed (epoch): the timer leaves it a day

SW_DIR="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/workspaces"
SW_TAB=$(printf '\t')
SW_CODE='' SW_TEXT='' SW_LAND='' SW_OPEN=''

sw_git() { git --no-optional-locks -C "$@"; }
# sw_stay <code> <text>: why it stays; exit 0, as sw_hold answers then.
sw_stay() { SW_CODE=$1 SW_TEXT=$2; return 0; }

# sw_status <workspace>: what git calls changed or untracked, whatever the person's config hides; a repo
# git cannot read is no clean one: exit 1.
sw_status() { sw_git "$1" -c core.fsmonitor=false status --porcelain --untracked-files=all --ignore-submodules=none 2>/dev/null; }

# sw_register: the open entries as workspace<TAB>key, into SW_OPEN. Exit 1: they cannot all be read.
sw_register() {
  local s=${SW_DIR%/workspaces} err
  SW_OPEN=''
  [ -d "$s/register" ] || return 0
  err=$(mktemp "${TMPDIR:-/tmp}/hi-sweep.XXXXXX") || return 1
  SW_OPEN=$(set -o pipefail; bash "$HERE/register.sh" list 2>"$err" </dev/null |
    jq -r "select(has(\"key\")) | [(($WS_PATH) // \"\"), (.key | tostring)] | @tsv" 2>>"$err" | _norm1) && [ ! -s "$err" ]
  set -- $?
  rm -f "$err"
  return "$1"
}

# sw_entry <workspace> <key>: the open entry on that path or of that ticket; <repo>#<n> is <repo>-<n> there.
sw_entry() {
  printf '%s\n' "$SW_OPEN" | awk -F'\t' -v p="$1" -v k="$(printf '%s' "$2" | tr 'A-Z#' 'a-z-')" '
    NF && !f && ($1 == p || (k != "" && tolower($2) == k)) { print $2; f = 1 } END { exit !f }'
}

# sw_cwds: pid<TAB>working directory of every process that can be seen. Exit 1 when not even this one is there.
# HI_PROC stands in for /proc (tests).
sw_cwds() {
  local l p=${HI_PROC:-/proc}
  if [ -e "$p/$$/cwd" ]; then
    l=$(ls -l "$p"/[0-9]*/cwd 2>/dev/null | sed -n "s|^.* $p/\([0-9][0-9]*\)/cwd -> |\1$SW_TAB|p")
  else
    l=$(lsof -w -n -P -d cwd -F pn 2>/dev/null | awk '/^p/ { p = substr($0, 2) } /^n/ { print p "\t" substr($0, 2) }')
  fi
  printf '%s\n' "$l" | awk -F'\t' -v me="$$" '$1 == me { f = 1 } END { exit !f }' || return 1
  printf '%s\n' "$l"
}

# sw_process <workspace>: the first process that works in it. A shell at its prompt does not count: on a
# terminal, with nothing running under it and no script or command given. Exit 1: none; 2: it cannot be told.
sw_process() {
  local in ps
  # Git Bash lists only its own processes, never a Windows one (claude.exe, an editor).
  ! command -v cygpath >/dev/null 2>&1 || return 2
  in=$(sw_cwds) || return 2
  in=$(printf '%s\n' "$in" | SW_P=$1 awk -F'\t' '$2 == ENVIRON["SW_P"] || index($2, ENVIRON["SW_P"] "/") == 1 { printf "%s ", $1 }')
  [ -n "$in" ] || return 1
  ps=$(ps -A -ww -o ppid= -o pid= -o tty= -o args= 2>/dev/null) && [ -n "$ps" ] || return 2
  printf '%s\n' "$ps" | awk -v in_="$in" '
    BEGIN { n = split(in_, a, " "); for (i = 1; i <= n; i++) want[a[i]] = 1 }
    { kids[$1]++; if ($2 in want) { tty[$2] = $3; cmd = $4; for (i = 5; i <= NF; i++) cmd = cmd " " $i; args[$2] = cmd } }
    function prompt(p,   w, c, i, sh) {
      if (kids[p] || tty[p] !~ /[0-9a-z]/) return 0
      c = split(args[p], w, " "); sh = w[1]; sub(/^-/, "", sh); sub(/^.*\//, "", sh)
      if (sh !~ /^(ba|z|fi|da|k)?sh$/) return 0
      for (i = 2; i <= c; i++) {
        if (w[i] == "--rcfile" || w[i] == "--init-file") { i++; continue }
        if (w[i] !~ /^-/ || w[i] ~ /^-[a-z]*c$/ || w[i] == "--command") return 0
      }
      return 1
    }
    END { for (i = 1; i <= n; i++) if ((a[i] in args) && !prompt(a[i])) { print a[i] ": " substr(args[a[i]], 1, 60); exit 0 } exit 1 }'
}

# sw_orca_here: Orca was used on this machine: it keeps a profile, or a workspace of this repo was made with it.
sw_orca_here() {
  local d
  [ -z "${HI_ORCA_STATE_DB:-}" ] || return 0
  for d in "$HOME/.config/orca/profiles" "$HOME/Library/Application Support/orca/profiles" \
           "$HOME/AppData/Roaming/orca/profiles" /mnt/c/Users/*/AppData/Roaming/orca/profiles; do
    [ ! -d "$d" ] || return 0
  done
  [ -n "${COMMON:-}" ] && grep -E '^backend: *orca *$' "$COMMON"/hi/*.md >/dev/null 2>&1
}

# sw_orca: Orca can be asked about this repo's workspaces, or the machine has none. Exit 1 with SW_TEXT: it is
# installed and does not answer, so who is in a workspace cannot be told, nor whether one is Orca's.
sw_orca() {
  local why
  [ "${HI_WT_BACKEND:-}" != git ] || return 0
  why=$(bash "$ORCA_SH" available 2>/dev/null </dev/null)
  case "$why" in
    ok) ;;
    'unavailable: could not resolve'*|'unavailable: orca CLI not on PATH'*)
      # A timer's bare PATH does not hold Orca's CLI: that says nothing of the machine.
      sw_orca_here || return 0
      SW_TEXT='Orca keeps its data on this machine, but its CLI is not on the PATH here, so who is in it cannot be asked'
      return 1 ;;
    *) SW_TEXT="Orca is on this machine and cannot be asked who is in it (${why:-no answer})"; return 1 ;;
  esac
  if [ "$BACKEND" = orca ]; then
    bash "$ORCA_SH" siblings "$REPO_SEL" >/dev/null 2>&1 </dev/null && return 0
  else
    why=$(bash "$ORCA_SH" repo-selector "$MAIN" 2>&1 >/dev/null </dev/null)
    case "$why" in *'no Orca repo registered'*) return 0 ;; esac
  fi
  SW_TEXT='Orca did not list its workspaces of this repo'
  return 1
}

# sw_people <workspace>: exit 0 with the reason when somebody is in it, or that cannot be told.
sw_people() {
  local l rc
  if [ -n "$ORCA" ]; then
    l=$(HI_AGENTS_STRICT=1 bash "$ORCA_SH" agents "$1" 2>/dev/null </dev/null) || { sw_stay unknown 'Orca did not say who is in it'; return; }
    [ -z "$l" ] || { sw_stay session 'an agent session is open in it'; return; }
  fi
  l=$(bash "$SS_SH" list 2>/dev/null </dev/null | cut -f8 | SW_P=$1 awk '$0 == ENVIRON["SW_P"] || index($0, ENVIRON["SW_P"] "/") == 1' | sed -n 1p)
  [ -z "$l" ] || { sw_stay session 'a Claude session works in it'; return; }
  l=$(sw_process "$1"); rc=$?
  case "$rc" in
    0) sw_stay session "a process runs in it (pid $l)" ;;
    1) return 1 ;;
    *) sw_stay unknown 'the processes on this machine cannot be listed, so whether one is in it is not known' ;;
  esac
}

# SW_STEP: awk's step(), what a line of git's log says a rebase did ("start", "pick", "abort"), or "". It is the first
# word in brackets with a colon after it: a pull's arguments before it may hold brackets, a subject after it both.
SW_STEP='function step(  s) {
  s = substr($0, index($0, "\t") + 1)
  return s ~ /^(rebase|pull)/ && match(s, /\([a-z]+\): /) ? substr(s, RSTART + 1, RLENGTH - 4) : "" }'

# _went_on <ws> <sha> <HEAD> <where HEAD went later>: exit 0 when a later commit that is kept holds <sha>, or a version of
# it: what an amend made of it, or a commit of the same author, moment and subject (a rebase keeps
# those three; so does an amend, so only one HEAD had not been on before counts, marked +, and none for what
# an amend made: it may be the original picked again).
_went_on() {
  local p=$1 h=$3 as=$2 who c v
  who=$(sw_git "$p" log -1 --format='%ae %at %s' "$2" -- 2>/dev/null) || return 1
  for c in $4; do
    v=${c%%[!+]*}; c=${c#+}
    case "$c" in *'>'*) case " $as " in *" ${c%>*} "*) as="$as ${c#*>}" ;; esac; c=${c#*>} ;; esac
    [ -z "$v" ] || [ "$(sw_git "$p" log -1 --format='%ae %at %s' "$c" -- 2>/dev/null)" != "$who" ] || as="$as $c"
    for v in $as; do
      sw_git "$p" merge-base --is-ancestor "$v" "$c" 2>/dev/null || continue
      ! _kept "$c" "$h" || return 0
      break
    done
  done
  return 1
}

# _copied <ws> <sha> <commit>,<base>: exit 0 when <sha> is in one of the two, or its change is one <commit> has since
# <base>, or one the trunk has: to the letter, but for the line numbers, which differ by the base (patch-id would
# overlook spaces, and in an older git what a binary file became). A merge is no copy. Only commits of the same
# author's moment, which a pick keeps, are compared: the trunk may have thousands since, with large files.
_copied() {
  local p=$1 to=${3%,*} on=${3#*,} v t
  for v in "$to" "$on"; do ! sw_git "$p" merge-base --is-ancestor "$2" "$v" 2>/dev/null || return 0; done
  ! sw_git "$p" rev-parse -q --verify "$2^2" >/dev/null 2>&1 || return 1
  t=$(_trunk) || t=$on
  v=$(sw_git "$p" log -1 --format=%at "$2" -- 2>/dev/null) || return 1
  { printf '%s\n' "$2"; sw_git "$p" log --no-merges --format='%at %H' "$to" "$t" --not "$on" -- 2>/dev/null | sed -n "s/^$v //p"; } |
    sw_git "$p" diff-tree --stdin --always --root -p --binary --full-index --no-ext-diff --no-textconv 2>/dev/null |
    LC_ALL=C awk 'function done() { if (n == 1) want = d; else if (n && d == want) hit = 1; d = "" }
      length($0) == 40 && !/[^0-9a-f]/ { done(); n++; next }
      /^index / { next } /^@@ / { $0 = "@@" } { d = d $0 "\n" }
      END { done(); exit !(n && (hit || want == "")) }'
}

# sw_unsaved <workspace> <its git dir> [orca|git]: exit 0 with the reason when a removal could lose something in it.
# The third says who removes it, for remove-if-safe: a workspace somebody asked to remove stays only for what
# would be lost: a hidden file only when it was changed. Orca looks into submodules itself and refuses (1.4.324;
# an older one, as git, refuses them all); what this user cannot delete is left behind and named.
sw_unsaved() {
  local p=$1 g=$2 l f sha rc h
  for f in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply sequencer; do
    [ ! -e "$g/$f" ] || { sw_stay midway "a merge, rebase or the like is under way in it ($f)"; return; }
  done
  l=$(sw_status "$p") || { sw_stay unknown 'git could not say whether it is clean'; return; }
  [ -z "$l" ] || { sw_stay dirty "uncommitted: $(printf '%s\n' "$l" | sed -n 1p | cut -c4-)"; return; }
  # assume-unchanged and skip-worktree: status says nothing of a change in these.
  # -z: without it git spells a name that is not ASCII its own way, and no such file is found.
  l=$(sw_git "$p" ls-files -v -z 2>/dev/null | tr '\012\000' '?\012') || { sw_stay unknown 'git could not list its files'; return; }
  while IFS= read -r f; do
    [ -n "$f" ] && [ -e "$p/$f" ] || continue
    [ -z "${3:-}" ] || [ -L "$p/$f" ] || [ "$(sw_git "$p" hash-object -- "$f" 2>/dev/null)" != "$(sw_git "$p" ls-files -s -- ":(literal)$f" 2>/dev/null | cut -d' ' -f2)" ] || continue
    { sw_stay hidden "git is told to overlook changes in $f"; return; }
  done <<EOF
$(printf '%s\n' "$l" | sed -n 's/^[a-zS] //p')
EOF
  l=$(sw_git "$p" ls-files -s 2>/dev/null) || { sw_stay unknown 'git could not list its files'; return; }
  if [ "${3:-}" != orca ] && { [ -d "$g/modules" ] || { [ -z "${3:-}" ] && printf '%s\n' "$l" | grep '^160000 ' >/dev/null; }; }; then
    sw_stay submodule 'it has a submodule, and git removes such a worktree only by force'; return
  fi
  l=$(ws_unknown "$p" "$MAIN"); rc=$?
  case "$rc" in
    0) sw_stay ignored "git ignores $l, and nothing says it can be made again"; return ;;
    1) ;;
    *) sw_stay unknown 'git could not list the files it ignores'; return ;;
  esac
  # Where HEAD stood when a checkout, a reset or a rebase took it away: a commit there that nothing holds now is named
  # by this worktree's own log alone, whatever became of its branch (deleted, started over, made again).
  # A line is the commit, the branch whose rebase began there (or -), then where HEAD went after that, an amend as
  # old>new. For a rebase given up: each commit it stood on, then @, where it went back to, a comma and what it was put onto.
  h=$(sw_git "$p" rev-parse HEAD 2>/dev/null)
  while IFS=' ' read -r sha f l; do
    [ -n "$sha" ] && sw_git "$p" cat-file -e "$sha^{commit}" 2>/dev/null || continue
    ! _kept "$sha" "$h" || continue
    # Given up: what it stood on is a copy of what it went back to, or was made or changed meanwhile.
    case "$f" in @*)
      _copied "$p" "$sha" "${f#@}" && continue
      sw_stay left "the commit ${sha%"${sha#????????}"} made in it is on no branch"; return ;;
    esac
    # The branch's own log says that this commit is what its rebase replaced: whoever ran it chose what to drop.
    [ "$f" = - ] || ! S=$sha awk "$SW_STEP"' $1 == ENVIRON["S"] && step() == "finish" { hit = 1 } END { exit !hit }' "$COMMON/logs/refs/heads/$f" 2>/dev/null || continue
    ! _went_on "$p" "$sha" "$h" "$l" || continue
    sw_stay left "the commit ${sha%"${sha#????????}"} made in it is on no branch"; return
  done <<EOF
$(awk "$SW_STEP"'
       { did = step(); to[NR] = $2; id[NR] = $2; if (!($2 in first)) first[$2] = NR }
       /\tcommit \(amend\)/ { to[NR] = $1 ">" $2; made[$2] = 1 }
       /\t(reset: moving to|branch: Reset to|checkout: moving from) / { last[$1] = NR }
       did == "start" { from = $1; last[from] = NR; began = NR; onto = $2 }
       did == "finish" && / returning to refs\/heads\// { s = $0; sub(/^.*returning to refs\/heads\//, "", s); if (from != "") br[began] = s; from = "" }
       did == "abort" { if (from != "") for (i = began + 1; i < NR; i++) up[id[i]] = "@" $2 "," onto; from = "" }
       function on(c, since,   i, l) { for (i = since + 1; i <= NR; i++) if (to[i] != to[i - 1]) l = l " " (first[id[i]] > since && !(c in made) ? "+" : "") to[i]; return l }
       END { for (c in up) print c, up[c]
             for (c in last) print c, (last[c] in br ? br[last[c]] : "-") on(c, last[c]) }' "$g/logs/HEAD" 2>/dev/null)
EOF
  mount 2>/dev/null | grep -F " on $p/" >/dev/null && { sw_stay mount 'something is mounted inside it'; return; }
  l=$(find "$p" \( ! -user "$(id -u)" -o -type d ! -perm -200 \) -print 2>/dev/null) || [ -n "${3:-}" ] || { sw_stay unknown 'not all of its files can be read'; return; }
  [ -z "$l" ] || [ -n "${3:-}" ] || { sw_stay undeletable "$(printf '%s\n' "$l" | sed -n 1p) cannot be deleted by this user"; return; }
  # What an ignored folder of dependencies may hold: a clone somebody works in.
  l=$(find "$p" -mindepth 2 -name .git -prune -print 2>/dev/null) || [ -n "${3:-}" ] || { sw_stay unknown 'not all of its files can be read'; return; }
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    f=${f%/.git}
    if [ "${3:-}" = orca ] && [ -f "$f/.git" ]; then   # a submodule: Orca's to judge
      case "$(sw_git "$f" rev-parse --absolute-git-dir 2>/dev/null)/" in "$g/modules/"*) continue ;; esac
    fi
    ws_repo_saved "$f" "$MAIN${f#"$p"}" || { sw_stay nested "the repository $f inside it has something that is nowhere else"; return; }
  done <<EOF
$l
EOF
  return 1
}

# sw_landed <row> <head>: exit 0, SW_LAND saying how. Exit 1 with the reason to stay.
sw_landed() {
  local p b kind key prs pr oid
  p=$(_col "$1" 1); b=$(_col "$1" 3); kind=$(_col "$1" 5); key=$(_col "$1" 6)
  if _in_trunk "$2"; then SW_LAND="its work is in $(_trunk)"; return 0; fi
  prs=$(_pr "$kind" "$key" "$b" "$p" </dev/null); pr=$(_col "$prs" 1); oid=$(_col "$prs" 3)
  case "$prs" in *"$SW_TAB"elsewhere) sw_stay not-landed "its commits are not in $(_trunk)"; return 1 ;; esac
  case "$pr" in
    merged)
      if [ -n "$oid" ] && { [ "$2" = "$oid" ] || _behind_pr "$oid" "$2" || _merged_back "$oid" "$2"; }; then
        SW_LAND="its pull request #$(_col "$prs" 2) is merged"; return 0
      fi
      sw_stay not-landed "it has commits that pull request #$(_col "$prs" 2) was merged without" ;;
    open) sw_stay not-landed "its pull request #$(_col "$prs" 2) is open" ;;
    closed) sw_stay not-landed "its pull request #$(_col "$prs" 2) was closed without a merge" ;;
    none) sw_stay not-landed "its commits are not in $(_trunk), and it has no pull request" ;;
    *) sw_stay unknown "its commits are not in $(_trunk), and its forge does not say whether a pull request holds them" ;;
  esac
  return 1
}

# sw_ticket <key> <workspace>: the ticket is done, or there is none by that key: the tracker takes no such key,
# and it was only read off the branch's name, never recorded. Exit 1 with the reason to stay.
sw_ticket() {
  local k js rc
  k=$(printf '%s' "$1" | tr '#' '-')
  if (cd "$MAIN" && bash "$HERE/config.sh" get .tracker.kind) >/dev/null 2>&1 </dev/null; then
    js=$(cd "$MAIN" && bash "${HI_TRACKER_SH:-$HERE/tracker.sh}" read "$k" 2>/dev/null </dev/null); rc=$?
  else
    js=$(cd "$MAIN" && bash "$HERE/forge.sh" repo 2>/dev/null </dev/null | jq -er 'select(.kind == "github") | .repo' 2>/dev/null) ||
      { sw_stay unknown "nothing says whether its ticket $1 is done"; return 1; }
    js=$(cd "$MAIN" && bash "${HI_TRACKER_SH:-$HERE/tracker.sh}" --github "$js" read "$k" 2>/dev/null </dev/null); rc=$?
  fi
  [ "$rc" -ne 3 ] || [ "$(_rec_get ticket "$1" workspace 2>/dev/null)" = "$2" ] || return 0
  [ "$rc" -eq 0 ] && js=$(printf '%s' "$js" | jq -er '.role // "open"' 2>/dev/null) || { sw_stay unknown "its ticket $1 could not be read"; return 1; }
  [ "$js" = done ] || { sw_stay ticket "nothing is done in it yet, and its ticket $1 is open"; return 1; }
}

# sw_quiet <workspace> <its git dir> <minutes>: exit 0 when nothing in it changed and its HEAD did not move for so long.
sw_quiet() {
  local l
  [ "$3" -gt 0 ] || return 0
  l=$(find "$1" "$2/HEAD" "$2/logs" ! -path "$1/.git" -mmin "-$3" -print 2>/dev/null) && [ -z "$l" ]
}

# sw_hold <row> [again]: exit 0 when the workspace stays, with SW_CODE and SW_TEXT; exit 1 when it may go, with
# SW_LAND. `again`: only what may have changed since it was asked, right before the removal.
sw_hold() {
  local row=$1 p h g kind key x own=''
  SW_CODE='' SW_TEXT=''
  p=$(_col "$row" 1); h=$(_col "$row" 4); kind=$(_col "$row" 5); key=$(_col "$row" 6)
  _broken "$p" && { sw_stay broken "$(_broken_text "$p")"; return; }
  case "$CALLER_PWD/" in "$p/"*) sw_stay cwd 'this session is inside it'; return ;; esac
  g=$(sw_git "$p" rev-parse --absolute-git-dir 2>/dev/null) && x=$(sw_git "$p" rev-parse --verify -q HEAD 2>/dev/null) ||
    { sw_stay unknown 'git cannot read it'; return; }
  [ "$(hi_path "$(sw_git "$p" rev-parse --show-toplevel 2>/dev/null)")" = "$p" ] || { sw_stay unknown 'git reads another checkout there'; return; }
  [ "$x" = "$h" ] && [ "$(sw_git "$p" symbolic-ref -q --short HEAD 2>/dev/null)" = "$(_col "$row" 3)" ] || { sw_stay moved 'its HEAD moved just now'; return; }
  [ ! -e "$g/locked" ] || { sw_stay locked 'it is locked (git worktree lock)'; return; }
  sw_register || { sw_stay unknown 'the register of open work cannot be read'; return; }
  [ "$kind" = ticket ] || key=''
  x=$(sw_entry "$p" "$key") && { sw_stay entry "its ticket $x is still open in the register"; return; }
  sw_people "$p" && return
  sw_unsaved "$p" "$g" && return
  [ "${2:-}" != again ] || return 1
  sw_landed "$row" "$h" || return 0
  # Commits made in this very workspace: a trunk merged into a fresh one moves its HEAD too.
  grep -E "$SW_TAB(commit|cherry-pick|revert)[ :(]" "$g/logs/HEAD" >/dev/null 2>&1 && own=1
  if [ -n "$own" ]; then
    sw_quiet "$p" "$g" "${HI_SWEEP_QUIET:-60}" || { sw_stay recent 'something in it changed within the last hour'; return; }
  else
    SW_LAND="$SW_LAND, with nothing done in it"
    sw_quiet "$p" "$g" "${HI_SWEEP_FRESH:-1440}" || { sw_stay fresh 'nothing is done in it yet, and it was made or touched within a day'; return; }
    [ -z "$key" ] || sw_ticket "$key" "$p" || return 0
  fi
  return 1
}

# sw_fetch: the trunk as it is now, or exit 1 with SW_TEXT.
sw_fetch() {
  [ -n "$(git -C "$MAIN" remote 2>/dev/null)" ] && _trunk >/dev/null || { SW_TEXT='origin/HEAD is not set here, so what has landed is not known (git remote set-head origin -a)'; return 1; }
  GIT_TERMINAL_PROMPT=0 timed "${HI_SWEEP_FETCH:-60}" git -C "$MAIN" fetch -q origin >/dev/null 2>&1 </dev/null && return 0
  SW_TEXT='origin could not be fetched, so what has landed is not known'
  return 1
}

# sw_note_repo: this repo is known from now on, with no Orca too.
sw_note_repo() {
  grep -Fx -- "$MAIN" "$SW_DIR/repos" >/dev/null 2>&1 || { mkdir -p "$SW_DIR" && printf '%s\n' "$MAIN" >>"$SW_DIR/repos"; } 2>/dev/null
  return 0
}

# sw_repos: the main checkouts known on this machine, each once: those wt.sh worked in, the person's umbrellas with
# their clones (config `umbrellas`), and Orca's.
sw_repos() {
  local r seen=''
  while IFS= read -r r; do
    [ -n "$r" ] && [ -d "$r" ] || continue
    r=$(git -C "$r" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
    [ -n "$r" ] && [ -d "$r" ] && r=$(hi_path "$r") || continue
    case "$NL$seen" in *"$NL$r$NL"*) continue ;; esac
    seen="$seen$r$NL"
    printf '%s\n' "$r"
  done <<EOF
$(sw_known)
EOF
}

# sw_known: what sw_repos goes through, as each source spells it. A function of its own: bash 3.2 cannot
# read a `case` inside $( ).
sw_known() {
  local u o c
  cat "$SW_DIR/repos" 2>/dev/null
  bash "$HERE/config.sh" list --user .umbrellas 2>/dev/null | while IFS= read -r u; do
    case "$u" in '~') u=$HOME ;; '~/'*) u="$HOME/${u#??}" ;; esac
    [ -d "$u" ] || continue
    printf '%s\n' "$u"
    (cd "$u" && bash "$UMBRELLA_SH" repos --paths) 2>/dev/null </dev/null
  done
  o=$(bash "$ORCA_SH" resolve 2>/dev/null) && command -v "$o" >/dev/null 2>&1 &&
    "$o" repo list --json 2>/dev/null </dev/null | jq -r '.result.repos[]?.path // empty' |
      while IFS= read -r c; do bash "$ORCA_SH" posix "$c"; done
  return 0
}

# sw_holder <pid>: it lives and is a wt.sh, or ps does not say what it is. A killed sweep leaves its lock, and its
# id may be another program's since (highness#730).
sw_holder() {
  local args
  kill -0 "$1" 2>/dev/null || return 1
  args=$(ps -ww -p "$1" -o args= 2>/dev/null)
  case "$args" in ''|*wt.sh*) return 0 ;; esac
  return 1
}

# sw_lock: one removing sweep at a time. A dead one's lock is taken over.
sw_lock() {
  local p
  mkdir -p "$SW_DIR" || return 1
  if ! mkdir "$SW_DIR/lock" 2>/dev/null; then
    p=$(cat "$SW_DIR/lock/pid" 2>/dev/null) || p=''
    if [ -n "$p" ]; then ! sw_holder "$p" || return 1
    else [ -n "$(find "$SW_DIR/lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] || return 1; fi
    rm -rf "$SW_DIR/lock"; mkdir "$SW_DIR/lock" 2>/dev/null || return 1
  fi
  printf '%s\n' "$$" >"$SW_DIR/lock/pid"
  trap 'rm -rf "$SW_DIR/lock"' EXIT
}

# sw_everywhere <--dry-run or empty>: each repo by a wt.sh of its own, from outside any workspace.
sw_everywhere() {
  local r all
  all=$(sw_repos)
  while IFS= read -r r; do
    [ -z "$r" ] || HI_SWEEP_LOCKED=1 bash "$HERE/wt.sh" --repo "$r" sweep ${1:+"$1"} </dev/null ||
      printf 'failed\t%s\t%s\tits workspaces could not be listed\n' "$r" "${r##*/}"
  done <<EOF
$all
EOF
}

cmd_sweep() {
  local dry='' all='' timer='' rows row p name g err rc TROW nofetch='' last
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) dry=--dry-run ;;
      --all) all=1 ;;
      --timer) all=1 timer=1 ;;
      *) say "sweep: unknown argument $1"; return 2 ;;
    esac
    shift
  done
  if [ -n "$timer" ]; then
    [ "$(bash "$HERE/config.sh" get --user .workspaces.auto_remove 2>/dev/null)" = true ] || return 0
    last=$(cat "$SW_DIR/last" 2>/dev/null); case "$last" in ''|*[!0-9]*) last=0 ;; esac
    [ $(($(date +%s) - last)) -ge "${HI_SWEEP_EVERY:-3600}" ] || return 0
    # Two timers may call this, the watch and a unit whose PATH lacks Orca: that one must not use up the hour.
    if [ "${HI_WT_BACKEND:-}" != git ] && sw_orca_here; then
      p=$(bash "$ORCA_SH" resolve 2>/dev/null) && command -v "$p" >/dev/null 2>&1 || return 0
    fi
  fi
  if [ -z "$dry" ] && [ -z "${HI_SWEEP_LOCKED:-}" ]; then
    sw_lock || { [ -n "$timer" ] || say 'sweep: another sweep is running'; return 1; }
  fi
  if [ -n "$all" ]; then
    [ -z "$timer" ] || { date +%s >"$SW_DIR/last"; HI_SWEEP_TIMER=1; export HI_SWEEP_TIMER; }
    sw_everywhere "$dry"; return
  fi
  rows=$(_rows) || return 1
  [ -n "$rows" ] || return 0
  [ -n "$dry" ] || sw_note_repo
  SW_TEXT=''
  { sw_orca && sw_fetch; } || nofetch=$SW_TEXT
  # Every call in the loop reads /dev/null: the loop's stdin is the rows.
  while IFS= read -r row; do
    p=$(_col "$row" 1); name=$(_col "$row" 7)
    [ -n "$p" ] || continue
    if [ -n "$nofetch" ]; then printf 'stays\t%s\t%s\t%s\n' "$p" "$name" "$nofetch"; continue; fi
    if sw_hold "$row" </dev/null; then printf 'stays\t%s\t%s\t%s\n' "$p" "$name" "$SW_TEXT"; continue; fi
    if [ -n "$dry" ]; then printf 'would\t%s\t%s\t%s\n' "$p" "$name" "$SW_LAND"; continue; fi
    g=$(git -C "$p" rev-parse --absolute-git-dir 2>/dev/null)
    if [ -n "${HI_SWEEP_TIMER:-}" ] && [ -n "$(find "$g/hi-sweep-failed" -mmin -1440 2>/dev/null)" ]; then
      printf 'stays\t%s\t%s\tits removal failed within the last day: %s\n' "$p" "$name" "$(sed -n 1p "$g/hi-sweep-failed")"; continue
    fi
    if sw_hold "$row" again </dev/null; then printf 'stays\t%s\t%s\t%s\n' "$p" "$name" "$SW_TEXT"; continue; fi
    TROW=$row
    # Its words are kept: a failure or a leak becomes its own row, since the skills render stdout only.
    err=$(GENTLE=1; _do_remove 2>&1 >/dev/null </dev/null); rc=$?
    [ -n "$err" ] && printf '%s\n' "$err" >&2
    err=$(printf '%s\n' "$err" | sed -n 's/^wt: //p' | tail -1 | tr '\t' ' ')
    case "$rc" in
      0|4) printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$p" "$name" "$(_col "$row" 3)" "$(_col "$row" 4)" "$SW_LAND" >>"$SW_DIR/removed.tsv" ;;
      *) [ ! -d "$g" ] || printf '%s\n' "$err" >"$g/hi-sweep-failed" ;;
    esac
    case "$rc" in
      0) printf 'removed\t%s\t%s\t%s\n' "$p" "$name" "$SW_LAND" ;;
      4) printf 'leaked\t%s\t%s\tsudo rm -rf %s\n' "$p" "$name" "$(_q "$p")" ;;
      *) printf 'failed\t%s\t%s\t%s\n' "$p" "$name" "$err" ;;
    esac
  done <<EOF
$rows
EOF
  return 0
}
