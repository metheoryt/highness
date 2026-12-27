# wt-begun.sh — sourced by wt.sh: begun work left lying in a clone gets an entry of the register (highness#595).
#
#   wt.sh begun [--dry-run]          this repo
#   wt.sh begun --all [--dry-run]    every repo known on this machine (sw_repos), and each an open entry is about
#   wt.sh begun --timer              --all, as jobs.sh tick calls it: nothing unless `begun.enabled` is true in
#                                    the person's own file, and at most once in HI_BEGUN_EVERY seconds (a day)
#   wt.sh begun --list               the open entries it made, TSV: id, last touched, clone, title
#   wt.sh begun --drop <id>          the person gives it up: the entry leaves for the log, the clone stays as it is
#   wt.sh begun --section            the pulse's line, JSON; nothing while the setting is off
#
# Begun work is, for one branch of one clone (or one checkout on no branch): changes not committed; commits of the
# person's that are not in the trunk by content, nor at the head of a merged pull request; an open pull request of
# theirs. Together they are one entry. It is made once nothing of it moved for HI_BEGUN_QUIET seconds (3 days),
# unless an open entry has that workspace, branch or pull request already. No model.
#
# Two halves. The first only reads, a few clones at a time (bg_scan): no fetch, no lock, no write in a clone. The
# second writes the register and nothing else (bg_apply). What cannot be told adds nothing and finishes nothing, and
# is named.
#
# The entry: a pointer under the inbox with `source: trace`, `clone`, `unit` (b:<branch>, or p:<path>), `branch`, `path`
# (its checkout), `tip` (unlanded commits up to there), `dirty` (what the changes look like), `pr`, `touched`, and `ends`: what
# would show it is over. The pull request is never in `refs`: the live check would finish the entry with it, though
# commits made after its merge are nowhere else. It rises nowhere (register.sh). It ends
#   joined    a worker's entry has the work now, or the branch here that its pull request is of
#   done      it landed, nothing uncommitted is left, or its branch holds other commits now (the log keeps the old tip)
#   dropped   its branch or checkout was deleted, or its pull request closed: the log keeps the tip
#   dropped   on the person's word (--drop). The same tip and changes are not brought again; anything new on it is
#
#   $STATE/begun/last.json   the last whole pass: at, repos, read, unread [{repo, why}] (clones), unsure [{id, repo, why}]
#                            (single branches or checkouts it cannot tell of), open, added, finished
#   $STATE/begun/landed      branches whose merged pull request holds their tip, TSV: clone, branch, tip
#   $STATE/begun/asked       where the asking stopped in a clone with too many branches, TSV: clone, branch
#   $STATE/begun/tried      when the timer last began one (epoch)

BG_DIR="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/begun"

bg_reg() { bash "$HERE/register.sh" "$@" </dev/null; }
bg_now() { printf '%s\n' "${HI_NOW:-$(date +%s)}"; }
bg_id() { # <unit>
  printf 'begun-%s-%s\n' "$(printf '%s' "${MAIN##*/}" | tr -c 'A-Za-z0-9_-' '-' | cut -c1-60)" "$(printf '%s\n%s' "$MAIN" "$1" | cksum | cut -d' ' -f1)"
}

# ── reading ──────────────────────────────────────────────────────────────────

# bg_trees: every checkout of the repo, the main one first: path, head, branch.
bg_trees() {
  sw_git "$MAIN" worktree list --porcelain 2>/dev/null | awk '
    function out() { if (p != "" && !bare) printf "%s\t%s\t%s\n", p, h, b }
    /^worktree / { out(); p = substr($0, 10); h = ""; b = ""; bare = 0; next }
    /^HEAD /     { h = substr($0, 6); next }
    /^bare/      { bare = 1; next }
    /^branch /   { b = substr($0, 8); sub(/^refs\/heads\//, "", b); next }
    END          { out() }' | _norm1
}

# bg_mtimes: of the NUL-ended paths on stdin, "<epoch> <path>" each.
bg_mtimes() {
  if stat -c %Y / >/dev/null 2>&1; then xargs -0 stat -c '%Y %n' 2>/dev/null
  else xargs -0 stat -f '%m %N' 2>/dev/null; fi
}

# bg_changes <checkout>: what is not committed there: how many files, when the last was touched, a sum that changes
# with them. Nothing when it is clean; exit 1 when git cannot say.
bg_changes() {
  local st e f n=0 sum last
  st=$(sw_status "$1") || return 1
  [ -n "$st" ] || return 0
  : >"$BG_W/files"; : >"$BG_W/dirs"
  while IFS= read -r -d '' e; do
    n=$((n + 1)); f="$1/${e#???}"
    # A rename names its source too, as a part of its own.
    case "$e" in R*|C*|?R*|?C*) IFS= read -r -d '' _ ;; esac
    if [ -e "$f" ] || [ -L "$f" ]; then printf '%s\0' "$f" >>"$BG_W/files"; continue; fi
    # A deleted file has no time; the directory it was in has.
    while [ ! -d "$f" ]; do f=${f%/*}; done
    printf '%s\0' "$f" >>"$BG_W/dirs"
  done < <(sw_git "$1" -c core.fsmonitor=false status --porcelain -z --untracked-files=all --ignore-submodules=none 2>/dev/null)
  bg_mtimes <"$BG_W/files" | sort >"$BG_W/times"
  sum=$({ printf '%s\n' "$st"; cat "$BG_W/times"; } | cksum | cut -d' ' -f1)
  last=$({ cat "$BG_W/times"; bg_mtimes <"$BG_W/dirs"; } | awk '$1 > m { m = $1 } END { print m + 0 }')
  printf '%s\t%s\t%s\n' "$n" "$last" "$sum"
}

# bg_mine <sha> <reflog's ref> <where>: a commit up to it that is not in the trunk is the person's, or was made here.
bg_mine() {
  local me
  me=$(sw_git "$3" config user.email 2>/dev/null) && [ -n "$me" ] || return 0
  sw_git "$MAIN" log --format='%ae%n%ce' "$BG_T..$1" -- 2>/dev/null | grep -Fxi -- "$me" >/dev/null ||
    sw_git "$3" reflog show --format=%gs "$2" -- 2>/dev/null | grep -E '^(commit|cherry-pick|revert)[ :(]' >/dev/null
}

# bg_landed <branch> <tip>: exit 0 landed; 1 not, BG_PR saying what its pull request is, if any; 2 it cannot be told.
bg_landed() {
  local pr oid
  BG_PR=''
  _in_trunk "$2" && return 0
  [ "$1" != "${BG_T#origin/}" ] || return 1
  # `-`: no workspace's facts speak for a bare branch.
  pr=$(_pr work '' "$1" - </dev/null); oid=$(_col "$pr" 3)
  case "$(_col "$pr" 1)" in
    merged) { [ "$2" = "$oid" ] || _behind_pr "$oid" "$2" || _merged_back "$oid" "$2"; } && return 0
      # What was merged was never fetched here (updated on the forge, or from another machine): it cannot be compared.
      sw_git "$MAIN" rev-parse -q --verify "$oid^{commit}" >/dev/null 2>&1 || return 2
      BG_PR="#$(_col "$pr" 2) was merged at another commit" ;;
    closed) BG_PR="#$(_col "$pr" 2) was closed without a merge" ;;
    open) BG_PR="#$(_col "$pr" 2) is open" ;;
    none) ;;
    *) bg_note 'its forge did not answer about every branch'; return 2 ;;
  esac
  return 1
}

bg_note() { printf '%s\n' "$1" >>"$BG_W/notes"; }  # a file: bg_over runs in a subshell
bg_known() { grep -Fx -- "$1" "$BG_W/known" >/dev/null 2>&1; }  # <unit>: an open entry is about it
bg_seen() { printf '%s\n' "$1" >>"$BG_W/seen"; }

# bg_unit <unit> <branch> <checkout> <tip> <commits> <changes, as bg_changes has them> <pr json> <last touched>
bg_unit() {
  local name=${MAIN##*/} n sum
  n=$(_col "$6" 1); sum=$(printf '%s\n' "$6" | cut -s -f3)
  jq -nc --arg id "$(bg_id "$1")" --arg u "$1" --arg b "$2" --arg p "$3" --arg tip "$4" --arg c "$5" --arg n "$n" --arg sum "$sum" \
    --argjson pr "${7:-null}" --argjson at "$8" --arg repo "$name" --arg main "$MAIN" --arg t "${BG_T:-the trunk}" --arg said "$BG_PR" '
    def many($n; $one; $more): if $n == "1" then "1 \($one)" else "\($n) \($more)" end;
    {id: $id, is: "begun", entry: ({title: ("\($repo), \(if $b != "" then "branch \($b)" else "a checkout on no branch" end): "
        + ([(if $c != "" then many($c; "commit"; "commits") + " not in \($t)" else empty end),
            (if $n != "" then many($n; "file"; "files") + " not committed" else empty end),
            (if $pr then "pull request #\($pr.number) is open" elif $said != "" then "pull request \($said)" else empty end)] | join(", "))),
      clone: $main, unit: $u, branch: $b, path: $p, tip: $tip, dirty: $sum, pr: ($pr.url // ""), touched: ($at | todate),
      ends: ([(if $c != "" or $pr then "its commits are in \($t), or its branch is deleted" else empty end),
              (if $n != "" then "nothing in it is left uncommitted" else empty end)] | join("; "))}
      | with_entries(select(.value != "")))}'
  bg_seen "$1"
}
bg_unsure() { # <unit> <why>: of this one piece; what bg_note says is of the clone
  jq -nc --arg id "$(bg_id "$1")" --arg w "$2" --arg r "$MAIN" '{id: $id, is: "unknown", why: $w, clone: $r}'; bg_seen "$1"
}

# bg_scan: this repo, on stdout: one JSON line for each piece of begun work, for each open entry whose work is no
# longer there ({is: "over", how}), for each it cannot tell of; last, {repo, trees, notes, landed, asked}.
# $HI_BEGUN_KNOWN: the register's open entries of this kind.
# The forge is asked about at most HI_BEGUN_ASKS branches (60) of a clone in one pass. A pass that stopped there says
# after which (`asked`), and the next one starts from it, so every branch has its turn. A branch that landed once is
# remembered with its tip (`landed`) and not asked about again.
bg_scan() {
  local tab now quiet trees row p h b c st sha at moved up l ahead pr prs='[]' kind unit asks=0 asked='' full=''
  tab=$(printf '\t'); now=$(bg_now); quiet=$((now - ${HI_BEGUN_QUIET:-259200}))
  BG_W=$(mktemp -d "${TMPDIR:-/tmp}/hi-begun.XXXXXX") || return 1
  trap 'rm -rf "$BG_W"' EXIT
  BG_PR=''; : >"$BG_W/notes"; : >"$BG_W/seen"; : >"$BG_W/changes"; : >"$BG_W/claimed"; : >"$BG_W/landed"
  awk -F'\t' -v m="$MAIN" '$1 == m { print $2 "\t" $3 }' "$BG_DIR/landed" >"$BG_W/landed-before" 2>/dev/null
  jq -c --arg m "$MAIN" 'select(.clone == $m)' "${HI_BEGUN_KNOWN:-/dev/null}" >"$BG_W/entries" || return 1
  jq -r .unit "$BG_W/entries" >"$BG_W/known"
  trees=$(bg_trees); [ -n "$trees" ] || return 1
  BG_T=$(_trunk) || { BG_T=''; bg_note 'origin/HEAD is not set, so its branches were not looked at (git remote set-head origin -a)'; }
  kind=$(cd "$MAIN" && bash "$HERE/forge.sh" repo 2>/dev/null </dev/null | jq -r .kind)
  case "$kind" in
    github|forgejo)
      prs=$(cd "$MAIN" && bash "$HERE/forge.sh" pr mine 2>/dev/null </dev/null) && printf '%s' "$prs" | jq -e 'type == "array"' >/dev/null 2>&1 ||
        { prs=''; bg_note 'its open pull requests could not be read'; } ;;
    unknown) bg_note 'its forge is not one highness knows, so its open pull requests were not listed' ;;
    *) bg_note 'its forge could not be told, so its open pull requests were not listed' ;;
  esac

  # What is not committed, by checkout. One on no branch is a piece of its own, with commits no branch holds.
  while IFS= read -r row; do
    p=$(_col "$row" 1); h=$(_col "$row" 2); b=$(_col "$row" 3)
    unit="b:$b"; [ -n "$b" ] || unit="p:$p"
    if [ ! -d "$p" ]; then
      # Something was seen in it that no branch holds: it went with the folder, or it is on a disk that is not here now.
      ! jq -e --arg u "$unit" --arg p "$p" 'select(.unit == $u and .path == $p and ((.dirty // "") != "" or .branch == null))' "$BG_W/entries" >/dev/null ||
        bg_unsure "$unit" "the checkout $p is not there, though git still lists it"
      continue
    fi
    c=$(bg_changes "$p") || { bg_unsure "$unit" "git could not read the checkout $p"; bg_note "git could not read the checkout $p"; continue; }
    if [ -n "$b" ]; then printf '%s\t%s\t%s\n' "$b" "$p" "$c" >>"$BG_W/changes"; continue; fi
    ahead='' at=$(_col "$c" 2)
    if [ -n "$BG_T" ]; then
      l=$(sw_git "$MAIN" rev-list --count "$h" --not --branches --remotes 2>/dev/null) || { bg_unsure "$unit" "git could not say whether the commits of $p are kept"; continue; }
      [ "$l" = 0 ] || _in_trunk "$h" || ! bg_mine "$h" HEAD "$p" || ahead=$l
    elif bg_known "$unit"; then bg_unsure "$unit" "whether the commits of $p have landed could not be told"; continue
    fi
    [ -n "$c$ahead" ] || continue
    if [ -n "$ahead" ]; then
      l=$(sw_git "$p" log -1 --format=%ct "$h" 2>/dev/null); [ "${l:-0}" -le "${at:-0}" ] || at=$l
    fi
    [ "$at" -le "$quiet" ] || bg_known "$unit" || continue
    BG_PR=''; bg_unit "$unit" '' "$p" "${ahead:+$h}" "$ahead" "$c" '' "$at"
  done <<EOF
$trees
EOF

  # Each branch, with what its checkout holds.
  while IFS="$tab" read -r sha at b; do
    [ -n "$sha" ] || continue
    # Its pull request may be from a branch of another name, the one it tracks (as _pr has it). With commits that one
    # does not have it is work of its own: cut from it, say, to go on elsewhere.
    pr=''
    if [ -n "$prs" ]; then
      pr=$(printf '%s' "$prs" | jq -c --arg b "$b" '[.[] | select((.fork | not) and .branch == $b)] | max_by(.number) // empty')
      # Only one on origin: a branch of the same name in somebody's fork is not the person's pull request.
      up=$(sw_git "$MAIN" for-each-ref --format='%(upstream)' "refs/heads/$b" 2>/dev/null)
      case "$up" in refs/remotes/origin/*) up=${up#refs/remotes/origin/} ;; *) up='' ;; esac
      if [ -z "$pr" ] && [ -n "$up" ] && [ "$up" != "${BG_T#origin/}" ]; then
        pr=$(printf '%s' "$prs" | jq -c --arg b "$up" '[.[] | select((.fork | not) and .branch == $b)] | max_by(.number) // empty')
        # Its head may never have been fetched; what was last fetched of the tracked branch says as much.
        [ -z "$pr" ] || sw_git "$MAIN" merge-base --is-ancestor "$sha" "$(printf '%s' "$pr" | jq -r .head)" 2>/dev/null ||
          sw_git "$MAIN" merge-base --is-ancestor "$sha" "$b@{upstream}" 2>/dev/null || pr=''
      fi
      [ -z "$pr" ] || printf '%s' "$pr" | jq -r .url >>"$BG_W/claimed"
    fi
    unit="b:$b"; ! grep -Fx -- "$unit" "$BG_W/seen" >/dev/null || continue
    row=$(awk -F'\t' -v b="$b" '$1 == b && !f++' "$BG_W/changes")
    p=$(_col "$row" 2); c=$(printf '%s\n' "$row" | cut -s -f3-)
    ahead='' BG_PR='' st=0
    l=$(sw_git "$MAIN" reflog show --date=unix --format=%gd -n 1 "refs/heads/$b" -- 2>/dev/null | sed 's/.*{\([0-9]*\)}$/\1/')
    case "$l" in ''|*[!0-9]*) ;; *) [ "$l" -le "$at" ] || at=$l ;; esac
    if [ -n "$pr" ]; then l=$(printf '%s' "$pr" | jq '.updated | fromdateiso8601? // 0'); [ "$l" -le "$at" ] || at=$l; fi
    moved=$(_col "$c" 2); moved=${moved:-0}
    if ! bg_known "$unit"; then
      [ "$moved" -le "$quiet" ] || { bg_seen "$unit"; continue; }
      # A branch that holds nothing of its own moves by a pull: that is nobody touching the changes in it.
      [ "$at" -le "$quiet" ] || { [ -n "$c" ] && [ -z "$pr" ] && { [ -z "$BG_T" ] || _in_trunk "$sha"; }; } || { bg_seen "$unit"; continue; }
    fi
    if [ -z "$pr" ] && grep -Fx -- "$b$tab$sha" "$BG_W/landed-before" >/dev/null; then printf '%s\t%s\n' "$b" "$sha" >>"$BG_W/landed"
    elif [ -n "$BG_T" ] && bg_mine "$sha" "refs/heads/$b" "$MAIN"; then
      # _in_trunk says no with any code but 0 (xargs's own among them); 2 is bg_landed's "cannot be told".
      if _in_trunk "$sha"; then :
      elif [ -n "$pr" ]; then st=1
      elif [ "$asks" -ge "${HI_BEGUN_ASKS:-60}" ]; then
        full=$asked; bg_unsure "$unit" "branch $b was put off to the next pass"; continue
      else
        asks=$((asks + 1)); asked=$b; bg_landed "$b" "$sha"; st=$?
        [ "$st" -ne 0 ] || printf '%s\t%s\n' "$b" "$sha" >>"$BG_W/landed"
      fi
      [ "$st" -ne 1 ] || ahead=$(sw_git "$MAIN" rev-list --count "$BG_T..$sha" 2>/dev/null)
    elif [ -z "$BG_T" ] && bg_known "$unit"; then st=2
    fi
    if [ "$st" -eq 2 ]; then bg_unsure "$unit" "whether branch $b has landed could not be told"; continue; fi
    [ -n "$ahead$c$pr" ] || continue
    # The branch's own moves count only when something of it is part of this.
    if [ -z "$ahead$pr" ] || [ "$moved" -gt "$at" ]; then at=$moved; fi
    bg_unit "$unit" "$b" "$p" "${ahead:+$sha}" "$ahead" "$c" "$pr" "$at"
  done <<EOF
$(sw_git "$MAIN" for-each-ref --format="%(objectname)$tab%(committerdate:unix)$tab%(refname:lstrip=2)" refs/heads 2>/dev/null |
  after=$(awk -F'\t' -v m="$MAIN" '$1 == m { print $2 }' "$BG_DIR/asked" 2>/dev/null) LC_ALL=C awk -F'\t' '
    BEGIN { a = ENVIRON["after"] } a != "" && ($3 "") <= a { late = late $0 "\n"; next } { print } END { printf "%s", late }')
EOF
  [ -z "$full" ] || bg_note 'it has too many branches to ask the forge about in one pass: the rest come next time'

  # Open pull requests with no branch here.
  while IFS= read -r pr; do
    [ -n "$pr" ] || continue
    b=$(printf '%s' "$pr" | jq -r .branch); unit="b:$b"
    [ "$(printf '%s' "$pr" | jq -r .fork)" != true ] || unit="pr:$(printf '%s' "$pr" | jq -r .url)"
    ! grep -Fx -- "$unit" "$BG_W/seen" >/dev/null || continue
    ! grep -Fx -- "$(printf '%s' "$pr" | jq -r .url)" "$BG_W/claimed" >/dev/null || continue
    at=$(printf '%s' "$pr" | jq '.updated | fromdateiso8601? // 0')
    [ "$at" -le "$quiet" ] || bg_known "$unit" || continue
    BG_PR=''; bg_unit "$unit" "$b" '' '' '' '' "$pr" "$at"
  done <<EOF
$([ -z "$prs" ] || printf '%s' "$prs" | jq -c '.[]')
EOF

  # The open entries nothing above speaks of: how each ended.
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    unit=$(printf '%s' "$row" | jq -r .unit)
    ! grep -Fx -- "$unit" "$BG_W/seen" >/dev/null || continue
    l=$(bg_over "$row" "$unit" "$prs") || { bg_unsure "$unit" "$l"; continue; }
    jq -nc --arg id "$(bg_id "$unit")" --arg h "$l" '{id: $id, is: "over", how: $h}'
  done <"$BG_W/entries"
  jq -nc --arg r "$MAIN" --arg t "$(printf '%s\n' "$trees" | cut -f1)" --rawfile n "$BG_W/notes" --rawfile l "$BG_W/landed" --arg f "$full" '{repo: $r, asked: $f, trees: ($t | split("\n")), landed: ($l | split("\n") | map(select(. != ""))), notes: ($n | split("\n") | map(select(. != "")) | unique)}'
}

# bg_over <entry> <unit> <the person's open pull requests, empty when not read>: how work no longer found here ended:
# landed | clean | replaced | kept | carried | deleted | closed. Exit 1 with the reason: it cannot be told.
bg_over() {
  local tip b url st p
  tip=$(printf '%s' "$1" | jq -r '.tip // ""'); b=$(printf '%s' "$1" | jq -r '.branch // ""'); url=$(printf '%s' "$1" | jq -r '.pr // ""')
  if [ -n "$tip" ]; then
    [ -n "$BG_T" ] || { echo "whether branch $b has landed could not be told"; return 1; }
    st=0; if [ -n "$b" ]; then bg_landed "$b" "$tip"; st=$?; else _in_trunk "$tip" || st=1; fi
    [ "$st" -ne 2 ] || { echo "whether branch $b has landed could not be told"; return 1; }
    [ "$st" -ne 0 ] || { echo landed; return 0; }
    # The branch is there and nothing on it is left to land: it was rewritten, or set back.
    [ -z "$b" ] || ! sw_git "$MAIN" rev-parse -q --verify "refs/heads/$b" >/dev/null 2>&1 || { echo replaced; return 0; }
    # On no branch when it was found, and a branch holds it now: that one is looked at by itself.
    [ -n "$b" ] || [ -n "$(sw_git "$MAIN" rev-list -n 1 "$tip" --not --branches --remotes 2>&1)" ] || { echo kept; return 0; }
    echo deleted; return 0
  fi
  if [ -z "$url" ]; then
    p=$(printf '%s' "$1" | jq -r '.path // ""')
    if [ -n "$p" ] && [ ! -d "$p" ]; then echo deleted; else echo clean; fi
    return 0
  fi
  # A branch here is what the pull request is of now, and speaks for it.
  ! grep -Fx -- "$url" "$BG_W/claimed" >/dev/null || { echo carried; return 0; }
  st=$(_col "$(_ask_pr pr view "$url")" 1)
  case "$st" in merged) echo landed ;; closed) echo closed ;; *) echo "the state of $url could not be told"; return 1 ;; esac
}

# ── writing ──────────────────────────────────────────────────────────────────

# BG_PLAN (jq): what each line of the scan asks of the register, one JSON object each: {do, id, row, …}. $reg: every open entry;
# $past: the last decision of each finished one of this kind; $scan: the scan's lines.
BG_PLAN='
  def short: (capture("^https?://[^/]+/(?<r>[^/]+/[^/]+)/(pulls?|issues)/(?<n>[0-9]+)") // null) | if . then "\(.r)#\(.n)" else null end;
  def named($url): ($url | ascii_downcase) as $u | ascii_downcase | . == $u or . == ($u | short);
  ($reg | map(select(.source == "trace")) | map({key: .id, value: .}) | from_entries) as $mine
  | [$reg[] | select(.source != "trace" and .kind == "pointer")
     | {id, ws: ((.workspace // "" | tostring) | sub("^[^/]*::"; "")), branch: (.branch // ""), refs: [.pr, (.refs // [])[] | strings]}] as $held
  | ([$scan[] | select(.repo) | {key: .repo, value: .trees}] | from_entries) as $trees
  # A pull request with no branch here, seen from a second clone of its repo, or beside the branch in another: once.
  | def bare: .is == "begun" and (.entry | .path == null and .tip == null);
    ([$scan[] | select(.is == "begun" and .entry.pr != null)] | group_by(.entry.pr) | map({key: .[0].entry.pr, value: ((map(select(bare | not)) + sort_by(.id))[0].id)}) | from_entries) as $first
  # The same when that other clone is not in this pass, by its open entry.
  | def elsewhere: .entry.pr as $pr | .id as $id | if bare then first($mine[] | select(.pr == $pr and .id != $id and (.clone as $c | $trees | has($c) | not)) | .id) // null else null end;
    $scan[] | select(.id) | . as $s | elsewhere as $other
  | $mine[$s.id] as $old | $s.entry as $e
  | (if (bare and $first[$e.pr] != $s.id) then
            (if $old then {do: "finish", id: $s.id, title: $old.title, state: "joined", why: "held by \($first[$e.pr])"} else empty end)
          elif $other then
            (if $old then {do: "finish", id: $s.id, title: $old.title, state: "joined", why: "held by \($other)"} else {do: "held", id: $s.id, title: $e.title, why: "held by \($other)"} end)
          elif $s.is == "unknown" then (if $old then {do: "keep", id: $s.id, title: $old.title} else empty end)
          elif $s.is == "over" then
            (if $old then {do: "finish", id: $s.id, title: $old.title, why: $s.how, state: ({deleted: "dropped", closed: "dropped", carried: "joined"}[$s.how] // "done")} else empty end)
          else
            (first($held[] | select((.ws != "" and .ws == $e.path)
              or (.ws != "" and .branch != "" and .branch == $e.branch and (.ws as $w | $trees[$e.clone] | index([$w]) != null))
              or ($e.pr and any(.refs[]; named($e.pr))))) // null)
            | . as $by
            | if $by then (if $old then {do: "finish", id: $s.id, title: $old.title, state: "joined", why: "held by \($by.id)"} else {do: "held", id: $s.id, title: $e.title, why: "held by \($by.id)"} end)
              elif $old then (if ($old | {title, clone, unit, branch, path, tip, dirty, pr, touched, ends} | with_entries(select((.value // "") != ""))) == $e then {do: "keep", id: $s.id, title: $e.title}
                else {do: "update", id: $s.id, title: $e.title, entry: ({branch: "", path: "", tip: "", dirty: "", pr: ""} + $e)} end)
              # Given up or called over on the person'"'"'s word, and nothing new on it since; less of it is nothing new.
              elif ($past[$s.id] | . != null and (.state == "dropped" or .state == "done") and .by != "begun" and
                  (.facts as $f | all("tip", "dirty", "pr"; . as $k | $e[$k] == null or $e[$k] == $f[$k]))) then {do: "given-up", id: $s.id, title: $e.title}
              else {do: "add", id: $s.id, title: $e.title, again: ($past[$s.id] != null), entry: ({kind: "pointer", parent: "inbox", source: "trace", due: "2w"} + $e)} end
          end)
  # An empty field says a former value is gone; none is kept when there was none.
  | if .do == "update" then ($mine[.id]) as $o | .entry |= with_entries(select(.value != "" or $o[.key] != null)) else . end'

# bg_apply <scan's lines> <dry or empty>: one TSV row each: what was done, the id, the title, why.
bg_apply() {
  local a id do rc=0
  bg_reg log read --kind decision >"$W/log" || return 1
  jq -c 'select((.facts | type) == "object" and .facts.source == "trace")' "$W/log" | jq -cs 'map({key: .entry, value: .}) | from_entries' >"$W/past" || return 1
  jq -nc --slurpfile reg "$W/reg" --slurpfile past "$W/past" --slurpfile scan "$1" '$past[0] as $past | '"$BG_PLAN" >"$W/plan" || return 1
  while IFS= read -r a <&3; do
    do=$(printf '%s' "$a" | jq -r .do); id=$(printf '%s' "$a" | jq -r .id)
    if [ -z "$2" ]; then
      case "$do" in
        add)
          [ "$(printf '%s' "$a" | jq .again)" = false ] || bg_reg log append "$(jq -nc --arg e "$id" '{kind: "decision", entry: $e, state: "open", by: "begun"}')" || { rc=1; continue; }
          printf '%s' "$a" | jq -c .entry | bash "$HERE/register.sh" add "$id" - || { rc=1; continue; } ;;
        update) printf '%s' "$a" | jq -c .entry | bash "$HERE/register.sh" add "$id" - || { rc=1; continue; } ;;
        finish) bg_reg finish "$id" "$(printf '%s' "$a" | jq -c '{state, by: "begun", result: .why}')" || { rc=1; continue; } ;;
      esac
    fi
    printf '%s' "$a" | jq -r '[.do, .id, .title, .why // ""] | @tsv'
  done 3<"$W/plan"
  return "$rc"
}

# bg_keep <file> <jq: its rows of a clone's last line>: writes $BG_DIR/<file> anew.
bg_keep() {
  { awk -F'\t' -v f="$W/read" 'BEGIN { while ((getline r < f) > 0) read[r] = 1 } !($1 in read)' "$BG_DIR/$1" 2>/dev/null
    jq -r 'select(.repo) | .repo as $r | '"$2"' | "\($r)\t\(.)"' "$W/scan"; } >"$BG_DIR/$1.tmp" && mv "$BG_DIR/$1.tmp" "$BG_DIR/$1"
}

# bg_repos: the repos a whole pass goes through; what could not be asked for them goes to $W/unread.
bg_repos() {
  local o
  o=$(bash "$ORCA_SH" resolve 2>/dev/null) && command -v "$o" >/dev/null 2>&1 || o=''
  if [ -n "$o" ] || sw_orca_here; then
    [ -n "$o" ] && "$o" repo list --json 2>/dev/null </dev/null | jq -e '.result.repos | type == "array"' >/dev/null 2>&1 ||
      printf 'Orca\tit did not list its repos, so one that only it knows was not looked at\n' >>"$W/unread"
  fi
  { sw_repos; jq -r .clone "$W/known"; } | awk 'NF && !seen[$0]++'
}

bg_section() {
  local at age
  [ "$(bash "$HERE/config.sh" get --user .begun.enabled 2>/dev/null)" = true ] || return 0
  at=$(jq -r '.at | fromdateiso8601' "$BG_DIR/last.json" 2>/dev/null) || at=0
  age=$((($(bg_now) - ${at:-0}) / 86400))
  bg_reg list --kind pointer | jq -cs --slurpfile l <(cat "$BG_DIR/last.json" 2>/dev/null || echo '{}') --argjson at "${at:-0}" --argjson age "$age" '
    # What it is not sure of is said beside the rest and never brings the line by itself: some of it can never be told.
    map(select(.source == "trace") | .id) as $ids | ($ids | length) as $n | ($l[0].unread // []) as $u
    | ([$l[0].unsure[]?.id] - $ids | length) as $q
    | (if $at == 0 then "no whole search has ended yet" elif $age >= 3 then "the last search ended \($age) days ago: it has stopped" else null end) as $stale
    | select($n > 0 or $stale or ($u | length) > 0)
    | {section: "begun work", group: (if $stale then "you" else "later" end), id: "begun-work",
       title: "\($n) pieces of begun work lie in the clones, held by no ticket",
       next: ([$stale, (if ($u | length) > 0 then "not all could be read: \($u | map(.repo | split("/") | last) | unique | join(", "))" else null end),
         (if $q > 0 then "\($q) more it is not sure of (highness wt begun --all --dry-run says why)" else null end), "highness wt begun --list"] | map(values) | join("; "))}'
}

cmd_begun() {
  local dry='' all='' timer='' tab r n=0 i rc=0 last repos
  tab=$(printf '\t')
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) dry=1 ;;
      --all) all=1 ;;
      --timer) all=1 timer=1 ;;
      --scan) bg_scan; return ;;
      --list) bg_reg list --kind pointer | jq -r 'select(.source == "trace") | [.id, .touched, .clone, .title] | @tsv'; return ;;
      --drop)
        bg_reg get "${2:-}" 2>/dev/null | jq -e '.source == "trace"' >/dev/null 2>&1 || { say "begun: no open entry [${2:-}] of begun work (wt.sh begun --list)"; return 1; }
        bg_reg finish "$2" '{"state": "dropped"}'; return ;;
      --section) bg_section; return ;;
      *) say "begun: unknown argument $1"; return 2 ;;
    esac
    shift
  done
  if [ -n "$timer" ]; then
    [ "$(bash "$HERE/config.sh" get --user .begun.enabled 2>/dev/null)" = true ] || return 0
    last=$(cat "$BG_DIR/tried" 2>/dev/null); case "$last" in ''|*[!0-9]*) last=0 ;; esac
    [ $(($(bg_now) - last)) -ge "${HI_BEGUN_EVERY:-86400}" ] || return 0
    # Two timers may call this, the watch and a unit whose PATH lacks Orca or gh. That one leaves the day to the
    # other; when nobody took it for a day more, it runs, and names what it could not read.
    r=''
    if [ "${HI_WT_BACKEND:-}" != git ] && sw_orca_here; then
      i=$(bash "$ORCA_SH" resolve 2>/dev/null) && command -v "$i" >/dev/null 2>&1 || r=blind
    fi
    command -v gh >/dev/null 2>&1 || [ ! -d "${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}" ] || r=blind
    if [ -n "$r" ] && [ "$last" = 0 ]; then
      # The very first: the other's turn is now, and this one's in a day.
      mkdir -p "$BG_DIR" && echo $(($(bg_now) - ${HI_BEGUN_EVERY:-86400})) >"$BG_DIR/tried"; return
    fi
    [ -z "$r" ] || [ $(($(bg_now) - last)) -ge $((2 * ${HI_BEGUN_EVERY:-86400})) ] || return 0
  fi
  W=$(mktemp -d "${TMPDIR:-/tmp}/hi-begun.XXXXXX") || return 1
  trap 'rm -rf "$W"' EXIT
  # An entry that does not read is one that may hold some of this: nothing is found without it.
  bg_reg list >"$W/reg" 2>"$W/err" && [ ! -s "$W/err" ] || { say 'begun: the register cannot be read, so nothing was looked at'; return 1; }
  jq -c 'select(.source == "trace")' "$W/reg" >"$W/known"
  : >"$W/unread"
  if [ -n "$all" ]; then repos=$(bg_repos); else repos=$MAIN; fi
  if [ -z "$dry" ]; then
    SW_DIR=$BG_DIR
    sw_lock || { [ -n "$timer" ] || say 'begun: another search is running'; return 1; }
    trap 'rm -rf "$SW_DIR/lock" "$W"' EXIT
    [ -z "$timer" ] || bg_now >"$BG_DIR/tried"
  fi
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    n=$((n + 1)); printf '%s\n' "$r" >"$W/$n.repo"
    [ -d "$r" ] || continue
    HI_BEGUN_KNOWN="$W/known" timed "${HI_BEGUN_LIMIT:-300}" bash "$HERE/wt.sh" --repo "$r" begun --scan >"$W/$n.out" 2>/dev/null </dev/null &
    [ $((n % ${HI_BEGUN_AT_ONCE:-6})) -ne 0 ] || wait
  done <<EOF
$repos
EOF
  wait
  # A clone whose scan did not reach its end is unread, whatever it said before.
  : >"$W/scan"; i=0
  while [ "$i" -lt "$n" ]; do
    i=$((i + 1)); r=$(cat "$W/$i.repo")
    if [ ! -d "$r" ]; then printf '%s\tits folder is gone\n' "$r" >>"$W/unread"
    elif jq -se 'length > 0 and (last | has("repo"))' "$W/$i.out" >/dev/null 2>&1; then
      cat "$W/$i.out" >>"$W/scan"
      jq -r 'select(.repo) | .repo as $r | .notes[] | [$r, .] | @tsv' "$W/$i.out" >>"$W/unread"
    else printf '%s\tit could not be looked at to the end\n' "$r" >>"$W/unread"; fi
  done
  bg_apply "$W/scan" "$dry" >"$W/rows" || rc=1
  if [ -z "$dry" ]; then
    # What landed, and where the asking stopped: this pass's word for the clones it read, the earlier one for the rest.
    jq -r 'select(.repo) | .repo' "$W/scan" >"$W/read"
    bg_keep landed '.landed[]' && bg_keep asked '.asked | select(. != "")' || rc=1
  fi
  cat "$W/rows"
  jq -r 'select(.is == "unknown") | ["unsure", .id, .clone, .why] | @tsv' "$W/scan"
  while IFS="$tab" read -r r i; do printf 'unread\t\t%s\t%s\n' "$r" "$i"; done <"$W/unread"
  if [ -n "$all" ] && [ -z "$dry" ] && [ "$rc" -eq 0 ]; then
    jq -nc --argjson at "$(bg_now)" --argjson n "$n" --slurpfile scan "$W/scan" --arg u "$(cat "$W/unread")" --arg open "$(bg_reg list --kind pointer | jq -c 'select(.source == "trace")' | grep -c .)" \
      --arg added "$(grep -c '^add' "$W/rows")" --arg fin "$(grep -c '^finish' "$W/rows")" '
      ($u | split("\n") | map(select(. != "") | split("\t") | {repo: .[0], why: .[1]})) as $u
      | {at: ($at | todate), repos: $n, read: ($n - ([$u[].repo | select(startswith("/"))] | unique | length)), unread: $u, unsure: [$scan[] | select(.is == "unknown") | {id, repo: .clone, why}], open: ($open | tonumber), added: ($added | tonumber), finished: ($fin | tonumber)}' \
      >"$BG_DIR/last.json.tmp" && mv "$BG_DIR/last.json.tmp" "$BG_DIR/last.json" || rc=1
  fi
  return "$rc"
}
