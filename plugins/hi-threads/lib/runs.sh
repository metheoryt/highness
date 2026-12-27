# runs.sh — sourced by crew.sh: who coordinates a Run, and taking one. Orca's binding is the only
# record of it; nothing here keeps another.
#
#   crew.sh runs            the Runs of the open tickets, TSV: run, holder, the holder's terminal, its
#                           tab title, the Run's repos (comma-separated), open tickets, open asks,
#                           and `autostart` for the Run crew.autostart.run names (listed with no open
#                           ticket too): a pool of its own, taken only on the person's word. "-" for
#                           what there is none of, "?" for open asks that could not all be read. holder (run_holder):
#                             self      this session
#                             terminal  another live terminal
#                             pass      the watch's own tab (pass.sh): no session, and none is missing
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
      [ "$h" != "${ORCA_TERMINAL_HANDLE:-}" ] || st=self
      # Known by its title too: the record of it may be lost, and nobody would look there.
      [ "$st" != terminal ] || { [ "$title" != "$PASS_TITLE" ] && ! pass_pane "$h"; } || st=pass ;;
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

# as_pool: the Run autostart's workers join, when the person named one; nothing otherwise.
as_pool() { as_get run 2>/dev/null || :; }

# may_bind <run> <run_holder's line>: a refused command may bind the Run by itself: nobody loses it,
# and it is not autostart's pool, which a session on another matter would pull in this way.
may_bind() {
  case "${2%%"$TAB"*}" in
    self) return 0 ;;
    none) [ "$1" != "$(as_pool)" ] ;;
    *) return 1 ;;
  esac
}

# run_held_why <run> <run_holder's line>: why this session may not act for <run>, and the way to.
run_held_why() {
  local who title take
  who=${2%%"$TAB"*}; title=${2##*"$TAB"}
  take="to take it here: bash $(q "$HERE/crew.sh") run --take $1, then run the same command again"
  case "$who" in
    terminal) printf '%s moved to another session (tab: %s), which coordinates it now; %s' "$1" "$title" "$take" ;;
    pass) printf 'the watch holds %s itself, so that its work goes on with every chat closed; %s' "$1" "$take" ;;
    gone) printf 'Orca no longer has %s' "$1" ;;
    unknown) printf 'cannot tell who coordinates %s (a chat or a bot has no terminal, or Orca did not say), so it was not taken; %s' "$1" "$take" ;;
    *) [ "$1" != "$(as_pool)" ] || take="it is the Run autostart starts workers under, so take it only on the person's word; $take"
      printf 'this session does not coordinate %s; %s' "$1" "$take" ;;
  esac
}

# named_repos: each ticket on stdin with `repo` as a person knows it: the register writes one repo as
# owner/repo, path:<clone> or id:<orca id> (or the id alone). One Orca does not list stays as it is.
named_repos() {
  local repos
  repos=$("$(orca_cmd)" repo list --json 2>/dev/null </dev/null | jq -c '[.result.repos[]?
    | {id, path, key: (.gitRemoteIdentity.canonicalKey // "" | sub("^[^/]+/"; ""))}]' 2>/dev/null)
  jq -c --argjson repos "${repos:-[]}" '(.repo // "") as $r | ($r | sub("^(path|id):"; "")) as $v
    | .repo = (first($repos[] | select(.path == $v or .id == $v) | .key | select(. != "")) // $r
      | if test("^[^/:]+/[^/:]+$") then ascii_downcase else . end)'
}

cmd_runs() {
  need_jq
  local facts asks r pool mark known=1
  facts=$(cmd_list) || die 'runs: the tickets could not be read, so which Runs they are under is not known'
  facts=$(printf '%s\n' "$facts" | named_repos)
  asks=$(cmd_asks | cut -f3) || known=''
  pool=$(as_pool)
  for r in $({ run_ids; printf '%s\n' "$pool"; } | awk 'NF' | sort -u); do
    mark=-; [ "$r" != "$pool" ] || mark=autostart
    printf '%s\t%s\t%s\t%s\t%s\n' "$r" "$(run_holder "$r")" \
      "$(printf '%s\n' "$facts" | jq -rs --arg r "$r" 'map(select(.run == $r))
        | [(map(.repo | select(. != "")) | unique | join(",") | if . == "" then "-" else . end), length] | @tsv')" \
      "$(if [ -n "$known" ]; then printf '%s\n' "$asks" | grep -cxF -- "$r"; else echo '?'; fi)" "$mark"
  done
}

# typed_last <terminal>: when the person last typed in the Claude session there (UTC), read from its
# transcript as the reader does (turns.jq): Orca's mail and a program's words are not theirs.
# Nothing when it cannot be told.
typed_last() {
  local prog
  prog=$(cat "$HERE/turns.jq")
  live_sessions | awk -F'\t' -v h="$1" '$3 == h { print $2 "\t" $4 }' | while IFS="$TAB" read -r s d; do
    for f in "$d"/projects/*/"$s.jsonl"; do
      [ ! -f "$f" ] || grep '"type": *"user"' "$f" | jq -rR -L "$HERE" "${prog%%\[DIGEST\]*}[empty]${prog#*\[DIGEST\]} | select(.person != null) | .at"
    done
  done 2>/dev/null | sort | tail -1
}

# goal_run <goal>: the Run whose session hears what is about that goal: of the live sessions that
# coordinate its open tickets, the one the person typed in last; else autostart's Run while a live
# session holds it. Exit 1: none, nobody is to be woken. A chat has no terminal to tell it is live by
# (run_holder, unknown), so it does not count.
goal_run() {
  local r who best='' last='' at n=0 live=''
  for r in $(cmd_list --last | jq -r --arg g "$1" 'select((.parent // "inbox") == $g) | .run // empty' | sort -u); do
    who=$(run_holder "$r")
    case "${who%%"$TAB"*}" in self|terminal) live="$live$r$TAB$(printf '%s' "$who" | cut -f2)$NL"; best=$r; n=$((n + 1)) ;; esac
  done
  if [ "$n" -gt 1 ]; then
    while IFS="$TAB" read -r r who; do
      [ -n "$r" ] || continue
      at=$(typed_last "$who")
      [[ ! "$at" > "$last" ]] || { last=$at; best=$r; }
    done <<EOT
$live
EOT
  fi
  if [ -z "$best" ]; then
    r=$(as_pool); [ -n "$r" ] || return 1
    who=$(run_holder "$r")
    case "${who%%"$TAB"*}" in self|terminal) best=$r ;; *) return 1 ;; esac
  fi
  printf '%s\n' "$best"
}

cmd_take_run() { # <run>
  need_jq
  local r left='' root='' who facts
  case "$1" in run_*) ;; *) die "not a Run id: '$1'" ;; esac
  { cat "$DIR/run" 2>/dev/null; run_ids; as_pool; } | grep -xF -- "$1" >/dev/null \
    || die "run --take: $1 is not a Run hi-crew knows (crew.sh runs lists those with open tickets)"
  # Unread, its tickets would read as none, and the Run this session leaves would not be named.
  facts=$(cmd_list) || die "run --take: $1 was not taken: the tickets could not be read"
  for r in $(run_ids); do
    [ "$r" != "$1" ] || continue
    who=$(run_holder "$r")
    [ "${who%%"$TAB"*}" != self ] || left="$left $r"
  done
  # The root its tickets were started at, when none is pinned: the cwd of a fresh session is not it, nor is it
  # taken for one when the entry that may name it cannot be read.
  if [ ! -s "$DIR/roots/$1" ]; then
    root=$(printf '%s' "$facts" | jq -rs --arg r "$1" 'map(select(.run == $r and (.root // "") != "")) | max_by(.created_at // "") | .root // empty')
    [ -n "$root" ] || register_whole 'run --take' || die "run --take: $1 was not taken: whose rules apply to it is not known"
  fi
  orca_call orchestration run-use --id "$1"
  oc_ok || die "run --take: $1 was not taken: $(oc_why)"
  [ -z "$root" ] || [ ! -d "$root" ] || pin_root "$1" "$root"
  cmd_run "$1"
  printf 'hi-crew: this session coordinates the Run %s now: Orca wakes it for that Run'"'"'s workers.\n' "$1"
  for r in $left; do
    printf '%s has no session now: Orca binds a session to one Run, and this one held it. Take it from another session.\n' "$r"
  done
  run_brief "$1" || left=none
  if ! register_whole 'run --take'; then printf 'A ticket whose entry cannot be read may be missing here, and so may the Run it is under.\n'
  elif [ "$left" = none ]; then printf 'It has no open tickets.\n'; fi
  r=$(cmd_asks | awk -F'\t' -v r="$1" '$3 == r') || printf 'Its open questions could not all be read: crew.sh asks says why.\n'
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
  printf 'Its open tickets (`bash %s get <KEY>` for the facts, `asks` for the open questions):\n%s\n' "$(q "$HERE/crew.sh")" "$(printf '%s\n' "$t" | sed -n 1,30p)"
  [ "$(printf '%s\n' "$t" | wc -l)" -le 30 ] || printf '… and more: `bash %s list`\n' "$(q "$HERE/crew.sh")"
  g=$(cmd_goals | jq -r 'select(.state == "driven" and .id != "inbox")
    | "- \(.id)\(if .title then ": " + (.title | .[:120]) else "" end)\(if (.plan // "") == "" then " (no plan recorded)" else ". Plan: " + (.plan | gsub("\\s+"; " ") | if length > 200 then .[:200] + "…" else . end) end)"' | sed -n 1,10p)
  [ -z "$g" ] || printf 'The goals driven now (a whole plan is the `plan` field of `bash %s goals`):\n%s\n' "$(q "$HERE/crew.sh")" "$g"
  printf "A worker's question waits for the person: show it, and send their answer only with \`crew.sh relay\`. Before you handle Orca's mail, read \"When Orca wakes you\" in the /hi-crew:start skill.\n"
}

