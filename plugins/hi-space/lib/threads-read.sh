#!/usr/bin/env bash
# threads-read.sh — read the hi-threads journal: the project a directory belongs to, the open
# threads ranked, and the same as pulse section lines.
#
# Edit lib/threads-read.sh, then run tests/sync-lib.sh, which copies lib/ into every plugin
# (tests/config_copies_test.sh checks the copies). hi-threads writes the journal and sources this
# file; hi-crew's pulse reads it, so the digest shows the threads when hi-threads is installed,
# and both relay a thread's decisions to the thread's own session.
#
# The journal: ${HIGHNESS_STATE:-${XDG_STATE_HOME:-~/.local/state}/highness}/threads/threads.json
#
#   threads-read.sh list [--all | --project <dir>] [--json]   ranked open threads (default: the
#                                                             cwd's project)
#   threads-read.sh pulse      one JSON line per thread, as hi-crew pulse.sections print, after
#                              a live check of the PRs and tickets the threads name (th_check)
#   threads-read.sh check [--all | --project <dir>] [--ttl S] [--wait]
#                              the live check alone: closes the threads whose work landed, and
#                              finishes the register's linked work whose refs all settled
#   threads-read.sh ask pr|ticket <ref>   the check's answer from GitHub, when no command is set
#   threads-read.sh project [<dir>]
#   threads-read.sh relay <cwd> <session> <brief file>   give a thread's own session the brief
set -uo pipefail
TR_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TH_DIR="${HIGHNESS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/highness}/threads"
TH_JOURNAL="$TH_DIR/threads.json"
TR_REG="${TH_DIR%/threads}/register"

# The project: the nearest directory with a repos.txt above the main checkout (an umbrella of
# nested clones), else the main checkout, else the directory itself.
th_project() {
  local d="${1:-$PWD}" common main up
  d=$(cd "$d" 2>/dev/null && pwd -P) || { printf '%s\n' "$1"; return 0; }
  common=$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || common=''
  case "$common" in
    */.git) main=${common%/.git} ;;
    '') main=$d ;;
    *) main=$(git -C "$d" rev-parse --show-toplevel 2>/dev/null) || main=$d ;;
  esac
  up=$main
  while [ -n "$up" ] && [ "$up" != / ]; do
    [ -f "$up/repos.txt" ] && { printf '%s\n' "$up"; return 0; }
    up=$(dirname "$up")
  done
  printf '%s\n' "$main"
}

_repo() { # the main checkout of a directory, or empty
  local c
  c=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 0
  case "$c" in */.git) printf '%s\n' "${c%/.git}" ;; *) git -C "$1" rev-parse --show-toplevel 2>/dev/null ;; esac
}

# Ranked: waits on the person, then left with tails, then active, waiting on others, ideas.
th_list() {
  local scope=project proj='' json=0
  while [ $# -gt 0 ]; do
    case "$1" in --all) scope=all ;; --project) proj=$2; shift ;; --json) json=1 ;; esac; shift
  done
  [ -f "$TH_JOURNAL" ] || return 0
  [ -n "$proj" ] || proj=$(th_project "$PWD")
  jq -c --arg p "$proj" --arg scope "$scope" '
    def rank: if .waits_on == "person" and .status != "idea" then 0
              elif .status == "paused" then 1 elif .status == "active" then 2
              elif .status == "waiting" then 3 elif .status == "idea" then 4 else 9 end;
    [.threads[] | select($scope == "all" or .project == $p)
     | select(.status | IN("done", "dropped") | not)]
    | sort_by(rank, -(.updated_epoch // 0)) | .[]' "$TH_JOURNAL" |
  if [ "$json" = 1 ]; then cat
  else jq -r '[.status, .waits_on, .updated[:10], (.ticket // ""), .title, .next] | @tsv'
  fi
}

# A mkdir lock; a lock older than two minutes is a dead job's and is taken over.
_lock() { # <name> [tries]
  local l="$TH_DIR/$1.lock" n=${2:-300}
  mkdir -p "$TH_DIR"
  while ! mkdir "$l" 2>/dev/null; do
    if [ -n "$(find "$l" -maxdepth 0 -mmin +2 2>/dev/null)" ]; then rm -rf "$l"; continue; fi
    n=$((n - 1)); [ "$n" -gt 0 ] || return 1
    sleep 0.2
  done
}
_unlock() { rmdir "$TH_DIR/$1.lock" 2>/dev/null; }

# The PR references and ticket keys a thread names, as the jq the check and the pulse share: in
# `pr`, "repo#12" or a PR's URL (…/pull/12, …/merge_requests/12); in `ticket`, a key ("AB-3") or
# an issue reference ("repo#4"). Each goes to the command as the journal holds it.
TR_LINKS='def links: [((.pr // "") | [scan("https?://[A-Za-z0-9_.~:/-]+/(?:pull|merge_requests)/[0-9]+"),
                                     (gsub("https?://[^ ,;]+"; "") | scan("[A-Za-z0-9_./-]+#[0-9]+"))]
                       | unique | .[] | {kind: "pr", id: .}),
                      ((.ticket // "") | [scan("[A-Za-z0-9_./-]+#[0-9]+"),
                                         (gsub("[A-Za-z0-9_./-]+#[0-9]+"; "") | scan("[A-Za-z][A-Za-z0-9_]*-[0-9]+"))]
                       | unique | .[] | {kind: "ticket", id: .})];'

# The same as plain words, unparsed: whoever compares them knows what is a ref (hi-crew's groups).
TR_REFS='[(.ticket // ""), (.pr // "") | splits("[ ,;]+") | select(. != "")]'

# The links of a register entry's refs, one per ref: {ref, kind, id}, kind null for a ref no command
# takes. An issue url on a host other than github.com is such a ref: as owner/repo#4 it could name
# another repo on GitHub.
TR_REF_LINKS='def ref_links: [.refs[] | tostring | . as $ref | gsub("^[\\s(\\[]+|[\\s)\\],;:.]+$"; "")
    | ((capture("^(?<id>https?://[A-Za-z0-9_.~:/-]+/(pulls?|merge_requests)/[0-9]+)([/?#].*)?$") | {kind: "pr", id})
       // (capture("^(?<id>https?://(www[.])?github[.]com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/issues/[0-9]+)([/?#].*)?$"; "i") | {kind: "ticket", id})
       // (capture("^https?://.*/(browse|issue)/(?<id>[A-Za-z][A-Za-z0-9_]*-[0-9]+)([/?#].*)?$") | {kind: "ticket", id})
       // (capture("^(?<id>[A-Za-z0-9_][A-Za-z0-9_./-]*#[0-9]+|[A-Za-z][A-Za-z0-9_.-]*-[0-9]+)$") | {kind: "ticket", id})
       // {kind: null, id: null}) + {ref: $ref}];'

# _tr_linked <project>: the register's linked work, one JSON line each: the pointers with refs and
# no `key` (a worker's ticket closes through crew.sh close), with their `links` and `project`: the
# one it came from (its cwd), else the one given. Nothing when the machine keeps no register.
_tr_linked() {
  local e c p
  ls "$TR_REG"/*.json >/dev/null 2>&1 || return 0
  bash "$TR_HERE/register.sh" list --kind pointer 2>/dev/null \
    | jq -c 'select((has("key") | not) and (.refs | type) == "array" and (.refs | length) > 0)' 2>/dev/null \
    | while IFS= read -r e; do
        c=$(printf '%s' "$e" | jq -r '.cwd // "" | strings'); p=$1
        [ -z "$c" ] || [ ! -d "$c" ] || p=$(th_project "$c")
        printf '%s' "$e" | jq -c --arg p "$p" "$TR_REF_LINKS"'{id, title, refs, project: $p, links: ref_links}'
      done
}

# th_check [--all | --project <dir>] [--ttl S] [--wait]: the live check. A thread is a model's
# notes, so a PR it names may have merged and a ticket closed since the note was written. The check
# asks the forge and the tracker through the team's own commands, from the config at the thread's
# project (a shared file's once the person accepted it: _tr_command):
#   threads.check.pr      {{PR}} the reference as the journal holds it ("repo#12", or the PR's URL)
#                         → one JSON object, {"state": "open|merged|closed", ...}
#   threads.check.ticket  {{KEY}} a ticket key or "repo#4" → {"state": "<name>", "resolved": true|false}
# each with {{ROOT}} the project, shell-quoted. A thread whose every PR is merged or closed and
# every ticket resolved is closed in the journal (status done, the reason in its history, an
# event with session "check"); every other thread with links carries what was found in `check`.
# A result is kept for --ttl seconds (default 300) under check/; a command that fails, prints no
# such object or runs past HI_THREADS_CHECK_TIMEOUT seconds (default 20) leaves its link
# unchecked, and a thread with an unchecked link stays open.
# The last value read stays (highness#442): each file keeps `r` and `at` from the last answer,
# `source` (the team's command, or the host GitHub was asked on) and `tried`, the last attempt that
# got no answer. A link not read in this pass shows that value apart, in the thread's `check.last`
# and linked work's `last_known`, never in `check.links`: it closes and finishes nothing. One check at a time: without --wait
# it gives up when another runs. Prints the ids it closed.
#
# The register's linked work (_tr_linked) is checked in the same pass, every project's, and with no
# journal too: _tr_settle. With a command not set, GitHub is asked in its place (th_ask), for both.
th_check() {
  local all=0 proj='' ttl=300 tries=1 now iso links kind id p cmd memo m key f n=0 res closed linked arg own src last lastv
  while [ $# -gt 0 ]; do
    case "$1" in --all) all=1 ;; --project) proj=$2; shift ;; --ttl) ttl=$2; shift ;; --wait) tries=150 ;; esac
    shift
  done
  command -v jq >/dev/null 2>&1 || return 0
  linked=$(_tr_linked "${proj:-$(th_project "$PWD")}")
  [ -n "$linked" ] || rm -f "$TH_DIR/check/unread"
  [ -f "$TH_JOURNAL" ] || [ -n "$linked" ] || { rm -f "$TH_DIR"/check/left-out/*.json; return 0; }
  [ "$all" = 1 ] || [ -n "$proj" ] || proj=$(th_project "$PWD")
  _lock check "$tries" || return 0
  mkdir -p "$TH_DIR/check"
  memo=$(mktemp -d)   # the commands, looked up once per project and kind
  now=$(date +%s)
  if [ "$all" = 1 ]; then links=$(th_list --all --json); else links=$(th_list --project "$proj" --json); fi
  links=$({ printf '%s\n' "$links" | jq -r "$TR_LINKS"' .project as $p | links[] | [.kind, .id, $p] | @tsv' 2>/dev/null
            printf '%s\n' "$linked" | jq -r '.project as $p | .links[] | select(.kind) | [.kind, .id, $p] | @tsv'; } | sort -u)
  # A left-out command of a project this pass covers but has nothing left to check is said no more.
  for f in "$TH_DIR"/check/left-out/*.json; do
    [ -f "$f" ] || continue
    key=$(jq -r '[.kind, .project] | @tsv' "$f" 2>/dev/null) || continue
    [ "$all" = 1 ] || [ "${key#*	}" = "$proj" ] || continue
    printf '%s\n' "$links" | cut -f1,3 | grep -xF "$key" >/dev/null || rm -f "$f"
  done
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    kind=$(printf '%s' "$key" | cut -f1); id=$(printf '%s' "$key" | cut -f2); p=$(printf '%s' "$key" | cut -f3)
    f="$TH_DIR/check/$(printf '%s' "$p" | cksum | cut -d' ' -f1)-$kind-$(printf '%s' "$id" | tr -c 'A-Za-z0-9_.-' '_').json"
    last=$(jq -r '"\(.at // 0) \([.at // 0, .tried // 0] | max)"' "$f" 2>/dev/null) || last='0 0'
    [ "${last% *}" -gt $((now - ttl)) ] && continue
    m="$memo/$(printf '%s' "$p|$kind" | cksum | cut -d' ' -f1)"
    [ -f "$m" ] || _tr_command "$p" "$kind" >"$m"
    cmd=$(cat "$m")
    [ -d "$p" ] || continue
    arg=$id own=1 src="the threads.check.$kind command"
    if [ -n "$cmd" ]; then
      # The ticket command takes a key or repo#4: a GitHub issue's url goes to it as owner/repo#4.
      case "$kind:$id" in ticket:http*) arg=$(_tr_issue "$id") ;; esac
    else
      case "$kind:$id" in pr:http*|ticket:http*|ticket:*/*'#'*) ;; *) continue ;; esac
      # GitHub is asked again only past the ttl of its last answer or its last failure.
      [ "${last#* }" -gt $((now - ttl)) ] && continue
      cmd="bash $(_tr_q "$TR_HERE/threads-read.sh") ask $kind {{KEY}}" own=''
      case "$id" in http*) src=$(printf '%s' "$id" | sed -E 's,^[^/]*//([^/]+)/.*$,\1,') ;; *) src=github.com ;; esac
    fi
    _tr_run "$f" "$p" "$kind" "$id" "$cmd" "$arg" "$own" "$src" &
    n=$((n + 1)); [ "$n" -lt "${HI_THREADS_CHECK_JOBS:-8}" ] || { wait; n=0; }
  done <<EOF
$links
EOF
  wait
  rm -rf "$memo"
  res=$(cat "$TH_DIR"/check/*.json 2>/dev/null | jq -s -c --argjson since $((now - ttl - 60)) '
    map(select(.at >= $since and (.tried // 0) <= .at) | {key: "\(.kind)|\(.project)|\(.id)", value: .r}) | from_entries' 2>/dev/null)
  [ -n "$res" ] || res='{}'
  # The last value of each link this pass did not read: apart from the current ones, with when and
  # where it was read, so it is shown labelled and never settles anything.
  lastv=$(cat "$TH_DIR"/check/*.json 2>/dev/null | jq -s -c --argjson since $((now - ttl - 60)) '
    map(select((.at < $since or (.tried // 0) > .at) and (.r | type) == "object") | {key: "\(.kind)|\(.project)|\(.id)",
      value: ({state: .r.state} + (if .kind == "ticket" then {resolved: (.r.resolved == true)} else {} end)
              + {at, source: (.source // "an earlier check")})}) | from_entries' 2>/dev/null)
  [ -n "$lastv" ] || lastv='{}'
  [ -z "$linked" ] || _tr_settle "$linked" "$res" "$lastv"
  [ -f "$TH_JOURNAL" ] || { _unlock check; return 0; }
  iso=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  if ! _lock journal; then _unlock check; return 0; fi
  jq --argjson res "$res" --argjson lastv "$lastv" --argjson all "$all" --arg proj "$proj" --argjson now "$now" --arg iso "$iso" "$TR_LINKS"'
    def finished: if .kind == "pr" then (.r.state // "" | ascii_downcase | IN("merged", "closed"))
                  else .r.resolved == true end;
    .threads |= map(
      if (.status | IN("done", "dropped")) or ($all == 0 and .project != $proj) then .
      else .project as $p
      | [links[] | . + {r: $res["\(.kind)|\($p)|\(.id)"]}] as $c
      | if ($c | length) == 0 then .
        else .check = {at: $iso, links: [$c[] | select(.r != null) | {kind, id, state: .r.state} + (if .kind == "ticket" then {resolved: (.r.resolved == true)} else {} end)],
                       last: [$c[] | select(.r == null) | {kind, id} + ($lastv["\(.kind)|\($p)|\(.id)"] // empty)]}
        | if all($c[]; .r != null and finished) then
            .status = "done" | .waits_on = "none" | .next = "" | .open_items = [] | .updated = $iso | .updated_epoch = $now
            | .history = ((.history // []) + [{at: $iso, session: "check",
                note: ("closed by the live check: " + ([$c[] | "\(.id) \(.r.state)"] | join(", ")))}] | .[-20:])
          else . end
        end
      end)' "$TH_JOURNAL" >"$TH_JOURNAL.check" 2>/dev/null || { rm -f "$TH_JOURNAL.check"; _unlock journal; _unlock check; return 0; }
  closed=$(jq -r -n --slurpfile a "$TH_JOURNAL" --slurpfile b "$TH_JOURNAL.check" '
    ($a[0].threads | map({key: .id, value: .status}) | from_entries) as $old
    | $b[0].threads[] | select(.status == "done" and ($old[.id] // "") != "done") | .id')
  for id in $closed; do
    jq -c -n --arg at "$iso" --arg id "$id" --arg from "$(jq -r --arg id "$id" '.threads[] | select(.id == $id) | .status' "$TH_JOURNAL")" \
      '{at: $at, id: $id, from: $from, to: "done", session: "check"}' >>"$TH_DIR/events.jsonl"
  done
  mv "$TH_JOURNAL.check" "$TH_JOURNAL"
  _unlock journal
  _unlock check
  [ -z "$closed" ] || printf '%s\n' $closed
}

# _tr_settle <linked work> <results>: an entry whose every ref is settled finishes (`done`), and a
# report names each ref's state, confirmed by the forge (a PR among them) or the tracker. Settled is
# a PR merged or closed, a ticket resolved, or an issue reference that turned out a merged PR. The
# finish goes first: one refused, or that another session got to, leaves no report behind. The
# refs that could not be read are kept in check/unread for the pulse. Prints the ids it finished.
_tr_settle() {
  local row id refs
  printf '%s\n' "$1" | jq -c --slurpfile res <(printf '%s' "$2") --slurpfile lastv <(printf '%s' "${3:-"{}"}") '
    .project as $p
    | [.links[] | . + {r: (if .kind then $res[0]["\(.kind)|\($p)|\(.id)"] else null end),
                       last: (if .kind then $lastv[0]["\(.kind)|\($p)|\(.id)"] else null end)}] as $c
    | {id, title, refs,
       unread: [$c[] | select(.r == null) | .ref],
       last_known: [$c[] | select(.r == null and .last != null) | {ref} + (.last | {state, at, source})],
       settled: all($c[]; .r != null and ((.r.state // "" | tostring | ascii_downcase) as $s
         | if .kind == "pr" then ($s | IN("merged", "closed"))
           else .r.resolved == true or ($s == "merged" and (.id | test("#|/issues/"))) end)),
       by: (if any($c[]; .kind == "pr" or (.r.state // "" | tostring | ascii_downcase) == "merged") then "forge" else "tracker" end),
       result: ([$c[] | "\(.id) \(.r.state)"] | join(", "))}' >"$TH_DIR/check/linked"
  jq -c 'select(.settled | not) | {id, title, refs, unread, last_known}' "$TH_DIR/check/linked" >"$TH_DIR/check/unread"
  jq -c 'select(.settled)' "$TH_DIR/check/linked" | while IFS= read -r row; do
    id=$(printf '%s' "$row" | jq -r .id)
    # Linked to more, or taken by a worker, while the answers came: left for the next check.
    refs=$(bash "$TR_HERE/register.sh" get "$id" 2>/dev/null | jq -c 'select(has("key") | not) | .refs')
    [ "$refs" = "$(printf '%s' "$row" | jq -c .refs)" ] || continue
    bash "$TR_HERE/register.sh" finish "$id" "$(printf '%s' "$row" | jq -c '{state: "done", result}')" || continue
    printf '%s' "$row" | jq -c '{kind: "report", entry: .id, did: "finished by the live check: every ref settled", result, confirmed_by: .by}' \
      | bash "$TR_HERE/register.sh" log append -
    printf '%s\n' "$id"
  done
  rm -f "$TH_DIR/check/linked"
}

# _tr_command <project> <kind>: the project's threads.check.<kind> command, by lib/own-command.sh's
# rule: from a repo's shared file once the person has accepted the value; the local file's and the
# person's own always. The line that says one waits goes to stderr and, since the check runs where no
# one reads stderr, to check/left-out/ for the pulse (_tr_say_left_out); a lookup with nothing
# waiting clears it.
_tr_command() {
  local o
  mkdir -p "$TH_DIR/check/left-out"
  o="$TH_DIR/check/left-out/$(printf '%s' "$1|$2" | cksum | cut -d' ' -f1).json"
  (cd "$1" 2>/dev/null && CONFIG="$TR_HERE/config.sh" OWN_MAP=threads \
    && . "$TR_HERE/own-command.sh" && own_key "threads.check.$2") 2>"$o.err" || :
  if [ -s "$o.err" ]; then
    cat "$o.err" >&2
    jq -nc --arg p "$1" --arg k "$2" --rawfile l "$o.err" '{project: $p, kind: $k, line: ($l | rtrimstr("\n"))}' >"$o"
  else
    rm -f "$o"
  fi
  rm -f "$o.err"
}

# The check commands that wait for the person's yes (_tr_command), one pulse line each, for as long
# as they do: each is looked up again, since a pass covers one project and the yes may be another's.
_tr_say_left_out() {
  local f p k
  for f in "$TH_DIR"/check/left-out/*.json; do
    [ -f "$f" ] || continue
    p=$(jq -r '.project // empty' "$f" 2>/dev/null); k=$(jq -r '.kind // empty' "$f" 2>/dev/null)
    [ -z "$p" ] || [ -z "$k" ] || _tr_command "$p" "$k" >/dev/null 2>&1
  done
  cat "$TH_DIR"/check/left-out/*.json 2>/dev/null | jq -c '{section: "threads check", group: "you",
    title: "the threads.check.\(.kind) command of \(.project) waits for your yes", next: .line,
    id: "left-out|\(.project)|\(.kind)"}' 2>/dev/null
  return 0
}

_tr_issue() { printf '%s\n' "$1" | sed -E 's,^[^/]*//[^/]+/(.+)/issues/([0-9]+)$,\1#\2,'; }

# th_ask pr|ticket <ref>: the check's answer when its threads.check.* command is not set. A PR's url
# goes to forge.sh; a github.com issue, or owner/repo#4 in a project whose origin is there, to gh.
# Prints the object th_check reads; exits 1 on anything but a plain open, merged or closed.
th_ask() {
  local slug
  case "${1:-}:${2:-}" in
    pr:http*)
      bash "$TR_HERE/forge.sh" pr view "$2" | jq -ce 'select(.state | IN("open", "merged", "closed")) | {state}' ;;
    ticket:http*|ticket:*/*'#'*)
      case "$2" in
        http*) slug=$(_tr_issue "$2") ;;
        *) slug=$2; [ "$(bash "$TR_HERE/forge.sh" repo | jq -r .host)" = github.com ] || return 1 ;;
      esac
      gh api --hostname github.com "repos/${slug%#*}/issues/${slug##*#}" | jq -ce 'select(.state | IN("open", "closed"))
        | {state: (if .pull_request.merged_at then "merged" else .state end), resolved: (.state == "closed")}' ;;
    *) return 1 ;;
  esac
}

# One link's command, with a watchdog; the result lands in <file> only when it is a JSON object
# with a state. <arg> is what {{PR}} and {{KEY}} become. <own> is empty for th_ask: its failure is
# kept too, as no answer, so GitHub is asked again only past the ttl.
_tr_run() { # <file> <project> <kind> <id> <command> <arg> <own> <source>
  local line pid dog
  line=$(TR_ROOT=$(_tr_q "$2") TR_PR=$(_tr_q "$6") TR_KEY=$(_tr_q "$6") awk '
    function rep(s, ph, val,   out, i) {
      out = ""
      while ((i = index(s, ph)) > 0) { out = out substr(s, 1, i - 1) val; s = substr(s, i + length(ph)) }
      return out s
    }
    { print rep(rep(rep($0, "{{ROOT}}", ENVIRON["TR_ROOT"]), "{{PR}}", ENVIRON["TR_PR"]), "{{KEY}}", ENVIRON["TR_KEY"]) }' <<EOF
$5
EOF
)
  (cd "$2" && sh -c "$line") </dev/null >"$1.tmp" 2>/dev/null &
  pid=$!
  (sleep "${HI_THREADS_CHECK_TIMEOUT:-20}"; kill "$pid" 2>/dev/null) </dev/null >/dev/null 2>&1 &
  dog=$!
  # An answer is a JSON object with a state; an exit 0 that prints none is no answer either.
  if wait "$pid" && jq -s -c --argjson at "$(date +%s)" --arg k "$3" --arg id "$4" --arg p "$2" --arg src "$8" '
      map(select(type == "object" and has("state"))) | first // empty
      | {at: $at, kind: $k, id: $id, project: $p, source: $src, r: .}' "$1.tmp" 2>/dev/null >"$1.new" \
      && [ -s "$1.new" ]; then
    mv "$1.new" "$1"
  elif [ "$(jq -r '.r != null' "$1" 2>/dev/null)" = true ]; then
    # The source did not answer: the last value stays, with when it was read; only the try is new.
    jq -c --argjson t "$(date +%s)" '.tried = $t' "$1" >"$1.new" 2>/dev/null && mv "$1.new" "$1"
  elif [ -z "$7" ]; then
    jq -nc --argjson at "$(date +%s)" --arg k "$3" --arg id "$4" --arg p "$2" --arg src "$8" \
      '{at: $at, kind: $k, id: $id, project: $p, source: $src, r: null}' >"$1.new" && mv "$1.new" "$1"
  fi
  rm -f "$1.tmp" "$1.new"
  kill "$dog" 2>/dev/null
  return 0
}
_tr_q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# One JSON line per thread, in the shape hi-crew's pulse.sections commands print, after a live
# check (th_check --wait, --ttl 60): first the threads the check just closed, group "done"; then
# the open ones. `resume` is the line that reopens the session the thread was last worked in;
# `live` what the check read now ("repo#12 merged; AB-3 In Review"); `last_known` the links it
# could not read now, each with its last value, `at` (the epoch it was read) and `source`; `stale` is true for a thread with
# no PR and no ticket untouched for threads.check.stale_days days (default 3), which a digest
# folds into one count. `refs` are the PRs and tickets the thread names, each as the journal holds it.
# Before them, as section "linked work": the register's entries the check just finished (group
# "done", with the `goal` each served), and the refs it could not read (_tr_say_unread). First of
# all, as section "threads check": each check command that waits for the person's yes
# (_tr_say_left_out).
th_pulse() {
  local proj closed days id
  proj=$(th_project "$PWD")
  closed=$(th_check --project "$proj" --ttl "${HI_THREADS_PULSE_TTL:-60}" --wait)
  days=$( (cd "$proj" 2>/dev/null && bash "$TR_HERE/config.sh" get '.threads.check.stale_days') 2>/dev/null) || days=''
  case "$days" in ''|*[!0-9]*) days=3 ;; esac
  _tr_say_left_out
  if ls "$TR_REG"/*.json >/dev/null 2>&1; then
    for id in $closed; do
      bash "$TR_HERE/register.sh" log read --entry "$id" --kind decision 2>/dev/null | tail -1 | jq -c '
        select(.state == "done" and (.facts.refs | type) == "array")
        | {section: "linked work", group: "done", title: (.facts.title // .entry), next: "closed by the live check: \(.result)",
           id: .entry, goal: .facts.parent, refs: .facts.refs, since: .at}'
    done
    _tr_say_unread
  fi
  if [ -n "$closed" ] && [ -f "$TH_JOURNAL" ]; then
    jq -c --arg ids "$closed" '($ids | split("\n")) as $ids | .threads[] | select(.id | IN($ids[])) | {
      group: "done",
      title: (.title + (if (.ticket // "") != "" then " (" + .ticket + ")" else "" end)),
      next: (.history[-1].note // ""), id, status, url: (.pr // ""), refs: '"$TR_REFS"', since: .updated}' "$TH_JOURNAL"
  fi
  th_list --project "$proj" --json | jq -c --argjson now "$(date +%s)" --argjson days "$days" '{
    group: (if .waits_on == "person" or .status == "paused" then "you"
            elif .status == "idea" then "later"
            elif .status == "waiting" then "others" else "you" end),
    title: (.title + (if (.ticket // "") != "" then " (" + .ticket + ")" else "" end)),
    next: ((.next // "") + (if (.open_items | length) > 0 then " [+\(.open_items | length) open]" else "" end)),
    id, open_items, status, waits_on,
    live: ([.check.links[]? | "\(.id) \(.state)"] | join("; ")),
    last_known: [.check.last[]? | {id, state, at, source}],
    stale: ((.pr // "") == "" and (.ticket // "") == "" and (.updated_epoch // 0) < ($now - $days * 86400)),
    url: (.pr // ""), refs: '"$TR_REFS"', since: .updated,
    session: (.last_session // ""), cwd: (.last_cwd // ""),
    resume: (if (.last_session // "") != "" and (.last_cwd // "") != ""
             then "cd \(.last_cwd | @sh) && claude --resume \(.last_session)" else "" end)}'
}

# The refs the last check could not read, one line per entry, on every pulse while they stay
# unread (the owner's call, 2026-12-22, highness#442): with the last value of each that was ever
# read (`last_known`: state, `at` the epoch it was read, `source`), else none. The time of the read,
# never an age, so the line stays the same from one read to the next and the pulse marks it new
# only the first time. check/said, where an older copy kept what it had said once, goes.
_tr_say_unread() {
  local u="$TH_DIR/check/unread"
  rm -f "$TH_DIR/check/said" "$TH_DIR/check/said.new"
  [ -f "$u" ] || return 0
  jq -c 'select(.unread | length > 0)
    | {section: "linked work", group: "you", title: (.title // .id),
       next: "cannot read \(.unread | join(", ")): the item stays open until it can be read or you close it", id, refs,
       last_known: (.last_known // [])}' "$u"
}

# _th_session_dirs: the session registries of every Claude config dir on this machine, each once:
# CLAUDE_CONFIG_DIR's, Claude Code's default (~/.claude) and each Orca Claude profile's
# (<orca data>/claude-profiles/*/home), so a session run under another account is found too.
# HI_SESSIONS_DIRS (colon-separated) replaces the list.
_th_session_dirs() {
  local o p
  if [ -n "${HI_SESSIONS_DIRS+set}" ]; then printf '%s\n' "$HI_SESSIONS_DIRS" | tr ':' '\n'; return 0; fi
  {
    [ -n "${CLAUDE_CONFIG_DIR:-}" ] && printf '%s\n' "$CLAUDE_CONFIG_DIR/sessions"
    printf '%s\n' "$HOME/.claude/sessions"
    for o in "$HOME/Library/Application Support/orca" "$HOME/.config/orca" "$HOME/AppData/Roaming/orca"; do
      for p in "$o"/claude-profiles/*/home; do [ -d "$p" ] && printf '%s\n' "$p/sessions"; done
    done
  } | while IFS= read -r p; do
    [ -d "$p" ] || continue
    (cd "$p" && pwd -P)
  done | awk '!seen[$0]++'
}

# _th_inbox <session> <brief file>: post the brief into that session's own inbox, so it takes it
# at its next turn (at once when idle). Measured on Claude Code 2.1.332 (highness#53): each live
# session lists itself in <config>/sessions/<pid>.json with its sessionId, name, status and
# messagingSocketPath, and one JSON line written to that socket reaches it as a message from
# another session — idle it starts a turn, busy it waits for the turn's end, and on a permission
# dialog it waits too and never answers it; a default-mode session took it with no approval
# prompt. The socket answers nothing, so a post proves only that it was written. Prints
# `<name><TAB><status>` and exits 0 when one post was written; 1 when the session is not listed,
# its socket does not take a connection, or there is no nc (HI_NC) — nothing was sent then.
_th_inbox() {
  local sid brief="$2" nc="${HI_NC:-nc}" nflag='' line id d f row sock name status
  sid=$(printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]')
  command -v "$nc" >/dev/null 2>&1 || return 1
  # OpenBSD nc needs -N to close after the line; BSD nc (macOS) has no -N and closes on EOF.
  # `nc -h` exits non-zero, so its words are read apart from its status (pipefail).
  # The flags are its first bracket of letters: `[-46CDdFhklNnrStUuvZz]`.
  case "$("$nc" -h 2>&1 </dev/null | awk 'match($0, /\[-[0-9A-Za-z]+\]/) { if (!f++) print substr($0, RSTART, RLENGTH) }')" in
    *N*) nflag=-N ;;
  esac
  id=$( (uuidgen || cat /proc/sys/kernel/random/uuid) 2>/dev/null | LC_ALL=C tr '[:upper:]' '[:lower:]')
  [ -n "$id" ] || id="$(date +%s)-$$-$RANDOM"
  line=$(jq -c -n --rawfile b "$brief" --arg id "$id" \
    '{msgV: 1, msg_id: $id, type: "user", message: {role: "user", content: $b},
      priority: "next", from: "hi-threads relay"}') || return 1
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    for f in "$d"/*.json; do
      [ -f "$f" ] || continue
      row=$(jq -r --arg s "$sid" 'select(((.sessionId // "") | ascii_downcase) == $s)
        | [(.messagingSocketPath // ""), (.name // ""), (.status // "")] | @tsv' "$f" 2>/dev/null) || continue
      sock=$(printf '%s' "$row" | cut -f1); name=$(printf '%s' "$row" | cut -f2); status=$(printf '%s' "$row" | cut -f3)
      [ -n "$sock" ] && [ -e "$sock" ] || continue
      # The first post written wins: a second one would hand the session the brief twice. A
      # stale entry (its socket refuses) makes nc fail, and the next one is tried.
      if printf '%s\n' "$line" | "$nc" -U $nflag -w 3 "$sock" >/dev/null 2>&1; then
        printf '%s\t%s\n' "$name" "$status"; return 0
      fi
    done
  done <<EOF
$(_th_session_dirs)
EOF
  return 1
}

# th_relay <cwd> <session> <brief file>: give a thread's own session the brief (the decisions the
# person settled elsewhere). First that session's own inbox (_th_inbox), whatever it is doing and
# wherever it runs — a main checkout, or a worktree that holds a second session. Where it is not
# listed (not running, or a Claude Code without the inbox), `wt.sh dispatch <worktree>
# --resume <session>`, the path hi-crew's hold.sh takes to resume a paused session: typed into the
# live idle agent of that worktree, else `claude --resume <session>` in a new terminal there, the
# brief its first prompt. One call, never a retry or a wait. One line on stdout, <outcome><TAB><detail>:
#   queued <name> <status>  in the session's own inbox: taken at its next turn       exit 0
#                           (<status> idle: now; busy: when its turn ends; waiting: after
#                           the dialog it shows is answered). Never resend.
#   sent <terminal>         typed into the live session                              exit 0
#   started <terminal>      resumed in a new terminal of the worktree                exit 0
#   unconfirmed <terminal>  typed, but not seen taken: look there, never resend      exit 0
#   dialog <terminal>       resumed, but it waits on a dialog: answer it there       exit 0
#   busy busy|chat          a turn or a dialog runs there, or a chat: nothing typed  exit 3
#   manual <resume line>    neither worked: the line to run, and the brief to paste  exit 1
# wt.sh's own words go to stderr. HI_WT_SH: wt.sh (default: the one beside this script).
th_relay() {
  local cwd="${1:-}" sid="${2:-}" brief="${3:-}" wt root out='' rc=0 via handle manual inbox
  [ -n "$cwd" ] && [ -n "$sid" ] && [ -f "$brief" ] || { echo 'relay: <cwd> <session> <brief file>' >&2; return 2; }
  if inbox=$(_th_inbox "$sid" "$brief"); then
    printf 'queued\t%s\n' "$inbox"; return 0
  fi
  manual="cd $(jq -rn --arg c "$cwd" '$c | @sh') && claude --resume $sid"
  wt="${HI_WT_SH:-$TR_HERE/wt.sh}"
  if [ ! -f "$wt" ]; then
    echo "relay: no wt.sh at $wt — nothing started" >&2; rc=1
  elif ! root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null); then
    echo "relay: $cwd is not a git work tree — nothing started" >&2; rc=1
  else
    out=$(bash "$wt" dispatch "$root" --resume "$sid" --brief "$brief" </dev/null) || rc=$?
  fi
  via=$(printf '%s\n' "$out" | sed -n 1p | cut -f2); handle=$(printf '%s\n' "$out" | sed -n 1p | cut -f3)
  # 0 with `print`: no Orca and no tmux, so dispatch only printed a line — nothing started.
  case "$rc:$via" in
    0:send) printf 'sent\t%s\n' "$handle" ;;
    0:orca|0:tmux) printf 'started\t%s\n' "$handle" ;;
    5:*) printf 'unconfirmed\t%s\n' "$handle" ;;
    6:*) printf 'dialog\t%s\n' "$handle" ;;
    3:*) printf 'busy\t%s\n' "${via:-busy}"; return 3 ;;
    *) printf 'manual\t%s\n' "$manual"; return 1 ;;
  esac
}

# Run directly (hi-crew); sourced by threads.sh, which dispatches itself.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    list) shift; th_list "$@" ;;
    pulse) th_pulse ;;
    check) shift; th_check "$@" ;;
    ask) shift; th_ask "$@" ;;
    project) th_project "${2:-$PWD}" ;;
    relay) shift; th_relay "$@" ;;
    *) sed -n '2,21p' "$0" >&2; exit 2 ;;
  esac
fi
