# runs.sh — sourced by crew.sh: who coordinates a Run, taking one, and which Run a repo's tickets
# belong to. Orca's binding is the only record of the first; nothing here keeps another.
#
#   crew.sh runs            the Runs of the open tickets, TSV: run, holder, the holder's terminal, its
#                           tab title, the Run's repos (comma-separated), open tickets, open asks; "-"
#                           for what there is none of. holder (run_holder):
#                             self      this session
#                             terminal  another live terminal
#                             none      no session: its terminal closed
#                             unknown   a chat or a bot may hold it, or Orca did not say. Never
#                                       taken unasked
#                             gone      Orca no longer has this Run: nothing can take it
#   crew.sh run --take <run>   this session coordinates <run> from now on: the one way to take a
#                           Run. Prints its open tickets, the goals driven and its open questions.
#                           Orca binds a session to one Run, so the Runs this session held are left
#                           with none; each that has open tickets is named. The session it was taken
#                           from is told by its next refused command (orca_bound), nothing sooner

# The ids alone, one per line.
run_ids() { cmd_list | jq -r '.run // empty' | sort -u; }

# run_holder <run>: "<holder>TAB<handle or ->TAB<title or ->", holder as above. Measured on Orca
# 1.4.311: `run-show --full` answers anyone, while `run-current --from` another terminal is fenced
# from inside one. A closed terminal's Runs get a null handle; `terminal show` still answers ok for
# it, with connected false. A null handle no terminal of ours ever asked for is a coordinator with
# no terminal (a chat, a bot), or nobody: unknown.
run_holder() {
  local h t st='' title=''
  h=$("$(orca_cmd)" orchestration run-show --id "$1" --full --json 2>/dev/null </dev/null | jq -r '
    if .ok != true then (if .error.code? == "run_not_found" then "!gone" else "!unknown" end)
    elif (.result.run | type) != "object" or (.result.run | has("coordinator_handle") | not) then "!unknown"
    else .result.run.coordinator_handle // "!null" end' 2>/dev/null)
  # No `||` on it: under pipefail it would fire on every error answer (Orca exits 1 with it).
  case "$h" in
    '!gone') printf 'gone\t-\t-\n'; return ;;
    ''|'!unknown') printf 'unknown\t-\t-\n'; return ;;
    term_*)
      t=$(orca_terminal "$(orca_cmd)" show --terminal "$h")
      st=$(printf '%s' "$t" | jq -r 'if .ok == true then (if .result.terminal.connected == false then "none" else "terminal" end)
        elif (.error.code? // "") | test("^terminal_(handle_stale|not_found|gone)$") then "none" else "unknown" end' 2>/dev/null)
      title=$(printf '%s' "$t" | jq -r '.result.terminal.title // "" | gsub("\\s+"; " ")' 2>/dev/null)
      [ "$h" != "${ORCA_TERMINAL_HANDLE:-}" ] || st=self ;;
    '!null') h=''; [ ! -s "$DIR/handles/$1" ] || st=none ;;
  esac
  # A chat's own Run, or a session whose terminal got a new handle: Orca knows the caller.
  if [ "$st" != self ] && [ -n "${ORCA_TERMINAL_HANDLE:-}${ORCA_AGENT_SESSION_ID:-}" ] \
    && [ "$("$(orca_cmd)" orchestration run-current --json 2>/dev/null </dev/null | jq -r '.result.runId // empty' 2>/dev/null)" = "$1" ]; then
    st=self
  fi
  [ "$st" != none ] || h='' title=''
  printf '%s\t%s\t%s\n' "${st:-unknown}" "${h:--}" "${title:--}"
}

# may_bind <run_holder's line>: nobody loses the Run when this session binds it.
may_bind() { case "${1%%"$TAB"*}" in self|none) return 0 ;; *) return 1 ;; esac; }

# run_held_why <run> <run_holder's line>: why this session may not act for <run>, and the way to.
run_held_why() {
  local who title take
  who=${2%%"$TAB"*}; title=${2##*"$TAB"}
  take="to take it here: bash $(q "$HERE/crew.sh") run --take $1, then run the same command again"
  case "$who" in
    terminal) printf '%s moved to another session (tab: %s), which coordinates it now; %s' "$1" "$title" "$take" ;;
    gone) printf 'Orca no longer has %s' "$1" ;;
    unknown) printf 'cannot tell who coordinates %s (a chat or a bot has no terminal, or Orca did not say), so it was not taken; %s' "$1" "$take" ;;
    *) printf 'this session does not coordinate %s; %s' "$1" "$take" ;;
  esac
}

cmd_runs() {
  need_jq
  local facts asks r
  facts=$(cmd_list | with_repo_key)
  asks=$(cmd_asks | cut -f3)
  for r in $(run_ids); do
    printf '%s\t%s\t%s\t%s\n' "$r" "$(run_holder "$r")" \
      "$(printf '%s\n' "$facts" | jq -rs --arg r "$r" 'map(select(.run == $r))
        | [(map(.repo_key // .repo // empty) | unique | join(",") | if . == "" then "-" else . end), length] | @tsv')" \
      "$(printf '%s\n' "$asks" | grep -cxF -- "$r")"
  done
}

cmd_take_run() { # <run>
  need_jq
  local r left='' root who
  case "$1" in run_*) ;; *) die "not a Run id: '$1'" ;; esac
  grep -qxF -- "$1" "$DIR/run" 2>/dev/null || run_ids | grep -qxF -- "$1" \
    || die "run --take: $1 is not a Run hi-crew knows (crew.sh runs lists those with open tickets)"
  for r in $(run_ids); do
    [ "$r" != "$1" ] || continue
    who=$(run_holder "$r")
    [ "${who%%"$TAB"*}" != self ] || left="$left $r"
  done
  orca_call orchestration run-use --id "$1"
  oc_ok || die "run --take: $1 was not taken: $(oc_why)"
  # The root its tickets were started at, when none is pinned: the cwd of a fresh session is not it.
  if [ ! -s "$DIR/roots/$1" ]; then
    root=$(cmd_list | jq -rs --arg r "$1" 'map(select(.run == $r and (.root // "") != "")) | max_by(.created_at // "") | .root // empty')
    [ -z "$root" ] || [ ! -d "$root" ] || pin_root "$1" "$root"
  fi
  cmd_run "$1"
  printf 'hi-crew: this session coordinates the Run %s now: Orca wakes it for that Run'"'"'s workers.\n' "$1"
  for r in $left; do
    printf '%s has no session now: Orca binds a session to one Run, and this one held it. Take it from another session.\n' "$r"
  done
  run_brief "$1" || printf 'It has no open tickets.\n'
  r=$(cmd_asks | awk -F'\t' -v r="$1" '$3 == r')
  [ -n "$r" ] || return 0
  printf 'Its open questions:\n%s\n' "$(printf '%s\n' "$r" | jq -rR --slurpfile t <(cmd_list) 'split("\t")
    | .[3] as $d | "- \(first($t[] | select($d != "" and .dispatch == $d) | .key) // $d) \(.[1]) \(.[0]): \(.[5])"')"
}

# run_brief <run>: its open tickets, the goals driven, and the rule on questions. Exit 1: no open
# ticket, nothing printed.
run_brief() {
  local t g
  t=$(cmd_list | jq -r --arg r "$1" 'select(.run == $r)
    | "- \(.key)\(if .title then ": " + (.title | gsub("\\s+"; " ") | .[:120]) else "" end)\(if .pr then " — " + .pr else "" end)"')
  [ -n "$t" ] || return 1
  printf 'Its open tickets (`bash %s get <KEY>` for the facts, `asks` for the open questions):\n%s\n' "$(q "$HERE/crew.sh")" "$(printf '%s\n' "$t" | head -30)"
  [ "$(printf '%s\n' "$t" | wc -l)" -le 30 ] || printf '… and more: `bash %s list`\n' "$(q "$HERE/crew.sh")"
  g=$(cmd_goals | jq -r 'select(.state == "driven" and .id != "inbox")
    | "- \(.id)\(if .title then ": " + (.title | .[:120]) else "" end)\(if (.plan // "") == "" then " (no plan recorded)" else ". Plan: " + (.plan | gsub("\\s+"; " ") | if length > 200 then .[:200] + "…" else . end) end)"' | head -10)
  [ -z "$g" ] || printf 'The goals driven now (a whole plan is the `plan` field of `bash %s goals`):\n%s\n' "$(q "$HERE/crew.sh")" "$g"
  printf "A worker's question waits for the person: show it, and send their answer only with \`crew.sh relay\`. Before you handle Orca's mail, read \"When Orca wakes you\" in the /hi-crew:start skill.\n"
}

# ---- the Run a repo's tickets belong to ----

# with_repo_key: each ticket on stdin with `repo_key`, one name for one repo however `repo` is
# written: owner/repo, path:<clone>, id:<orca id> (or the id alone), a path. It is the origin's
# owner/repo in lowercase; the path, for a repo with no origin; for a checkout that is gone, what
# the ticket's own PR or issue url says; null when nothing does. ORCA_REPOS: Orca's repo list, read
# once by a caller that asks often (orca_repos).
orca_repos() {
  local l
  l=$("$(orca_cmd)" repo list --json 2>/dev/null </dev/null | jq -c '[.result.repos[]?
    | {id, path, name: .displayName, key: (.gitRemoteIdentity.canonicalKey // "" | sub("^[^/]+/"; ""))}]' 2>/dev/null)
  printf '%s\n' "${l:-[]}"
}
with_repo_key() {
  local in repos=${ORCA_REPOS:-} r p k dirs=''
  in=$(cat); [ -n "$in" ] || return 0
  [ -n "$repos" ] || repos=$(orca_repos)
  while IFS= read -r r; do
    p=${r#path:}
    case "$p" in (/*) [ -d "$p" ] || continue ;; (*) continue ;; esac
    k=$(cd "$p" && bash "$HERE/forge.sh" repo 2>/dev/null </dev/null | jq -r '.repo // empty' 2>/dev/null) || k=''
    [ -n "$k" ] || k=$(cd "$p" && pwd -P)
    dirs="$dirs$r$TAB$k$NL"
  done < <(printf '%s\n' "$in" | jq -r --argjson repos "$repos" '(.repo // empty) as $r
    | select(any($repos[]; .path == ($r | ltrimstr("path:"))) | not) | $r' | sort -u)
  printf '%s\n' "$in" | jq -c --argjson repos "$repos" --arg dirs "$dirs" '
    ($dirs | split("\n") | map(select(. != "") | split("\t") | {key: .[0], value: .[1]}) | from_entries) as $dirs
    | (.repo // "") as $r | ($r | sub("^(path|id|name):"; "")) as $v
    | . + {repo_key: ((first($repos[] | select($v != "" and (.path == $v or .id == $v or (.name == $v and ($r | startswith("name:")))))
          | if .key != "" then .key else .path end)
        // (if $r | test("^[^/:]+/[^/:]+$") then $r else null end)
        // $dirs[$r]
        // (first((.pr, .url) | strings | capture("^https?://[^/]+/(?<s>.+?)/(-/)?(pulls?|issues|merge_requests)/[0-9]+").s))
        // null) | if . then ascii_downcase else null end)}'
}

# run_history: every ticket there ever was, for repo_run. A worker that is not a ticket's (a deep
# review) says nothing about whose repo it is.
run_history() {
  facts_ever | jq -c 'select((.run // "") != "" and (.worker_kind // "ticket") == "ticket")' | with_repo_key \
    | jq -cs 'map({key, run, repo_key, created_at, autostart}) | unique_by([.key, .run])'
}

# repo_run <repo_key> <run_history's answer>: the Run its tickets belong to; nothing when no Run ever
# carried one. A Run is not tied to a repo: a session on one project may start a ticket in another
# by hand. So a Run speaks for the repo most of its tickets are in, and of those that speak for
# this one the newest wins: one stray ticket pulls nothing, and a new session's first ticket
# does. Tickets started by hand are asked first, because a person chose their Run and autostart only
# follows; then all of them. No Run is mostly on the repo: the one that carried it last.
repo_run() {
  printf '%s' "$2" | jq -r --arg k "$1" '
    def newest: max_by(.created_at // "") | .run // empty;
    def speaks: group_by(.run) | map(
        (group_by(.repo_key) | map({k: .[0].repo_key, n: length})) as $c
        | select(any($c[]; .k == $k and .n == ($c | map(.n) | max)))
        | map(select(.repo_key == $k))[]) | newest;
    map(select(.repo_key != null))
    | first((map(select(.autostart != true)) | speaks), speaks, (map(select(.repo_key == $k)) | newest)) // empty'
}
