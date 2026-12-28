# project.sh — sourced by the passes over a project that a model judges and a script writes for (sweep.sh,
# weekly.sh): which repos the project has, what may be written where, one pass at a time.
#
# The caller sets HERE, STATE, W (its temp dir, with the labels of what it files one a line in $W/labels) and
# BOARD (the GitHub project of it, or empty); `project` sets ROOT and fills $W/all, $W/scope and $W/not. The caller defines own_jobs (the projects with such a pass of their own, one path a line), die and
# reads DRY, PUBLIC (may it write text in public repos), LOCK and DIR (its state dir). bash 3.2, jq 1.7.

sum() { printf '%s' "$1" | cksum | cut -d' ' -f1; }

# Token-shaped strings masked, and what names this machine or its person's home taken out.
CLEAN='
  def mask: gsub("(?<k>gh[pousr]_|github_pat_|glpat-|sk-|xox[abprs]-|AKIA|eyJ)[A-Za-z0-9_.=:-]{8,}"; "\(.k)***")
    | gsub("(?<k>(?i)(password|passwd|token|secret|api[_-]?key)\\s*[:=]\\s*)[^\\s,;]+"; "\(.k)***");
  def swap($a; $b): if $a == "" then . else split($a) | join($b) end;
  def clean: mask | swap($home; "~") | gsub("/(home|Users)/[A-Za-z0-9._-]+"; "~")
    | if ($host | length) < 3 then . else gsub("(?<![A-Za-z0-9-])" + ($host | gsub("(?<c>[.])"; "[.]")) + "(?![A-Za-z0-9-])"; "this-machine") end;
  def one: gsub("\\s+"; " ") | gsub("^ | $"; "");'
# What a model's run looked at, and whether a line it gives as evidence stands there.
#   sources($look)  the run's stream-json events, an array, to what each tool call was and what it returned: {call, from, text}
#   found($src; $own)  the quotes, an array, that stand in a source, each with where: {quote, from}. Not a short one, nor one
#                   of the item's own words ($own), nor one that only the call itself holds.
FOUND="$CLEAN"'
  def sources($look): ([.[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | {key: .id, value: .input}] | from_entries) as $in
    | [.[] | select(.type == "user") | .message.content | arrays | .[] | select(.type == "tool_result" and .is_error != true)
      | ($in[.tool_use_id] // {}) as $i
      | {call: ([$i | .. | strings] | join(" ")),
         from: ($i.command // $i.file_path // ([$i.pattern, $i.path] | map(strings) | join(" in ")) | ltrimstr($look)),
         text: (.content | if type == "array" then map(.text? // "") | join("\n") else tostring end)}];
  def found($src; $own): ([$src[] | {from, call: (.call | one), text: (.text | one)}]) as $s
    | [arrays | .[] | strings | one | select(length >= 12)] | unique
    | map(. as $q | select($own | contains($q) | not)
        | first($s[] | select((.text | contains($q)) and (.call | contains($q) | not))) as $f | {quote: ($q | .[:500] | mask), from: ($f.from | .[:300] | mask)});'
HOST=$(uname -n 2>/dev/null); HOST=${HOST%%.*}
cleaned() { jq -Rrs --arg home "$HOME" --arg host "$HOST" "$CLEAN clean"; }

# The main checkout of a directory, or the directory.
main_of() { (. "$HERE/threads-read.sh"; r=$(_repo "$1"); [ -n "$r" ] || r=$1; cd "$r" 2>/dev/null && pwd -P); }

# project <dir>: $ROOT; $W/all, every repo a name said here can mean, and $W/scope, those this pass
# goes through (path, owner/repo, host); $W/not, the clones that have a pass of their own.
project() {
  ROOT=$(main_of "${1:-$PWD}") || die "no such directory: ${1:-}"
  bash "$HERE/umbrella.sh" project "$ROOT" >"$W/all" 2>/dev/null
  own_jobs | awk -v r="$ROOT" '$0 != r' >"$W/not"
  if [ -f "$ROOT/repos.txt" ]; then
    awk -F'\t' 'FNR == NR { no[$0] = 1; next } !($1 in no)' "$W/not" "$W/all" >"$W/scope"
    # An empty first file would make awk take the second for it.
    [ -s "$W/not" ] || cp "$W/all" "$W/scope"
  else awk -F'\t' -v r="$ROOT" '$1 == r' "$W/all" >"$W/scope"; fi
}
in_scope() { awk -F'\t' -v s="$1" -v f="${2:-1}" 'tolower($2) == tolower(s) && $3 == "github.com" { print $f; ok = 1 } END { exit !ok }' "$W/scope"; } # <owner/repo> [field]

# issues <owner/repo> [<error file>]: its open issues as GitHub has them now, pull requests left out.
issues() {
  gh api --hostname github.com --paginate "repos/$1/issues?state=open&per_page=100" 2>"${2:-$W/gh}" </dev/null \
    | jq -cs 'flatten | map(select(type == "object" and (has("pull_request") | not))) | .[]
        | {number, title, body: (.body // ""), url: .html_url, labels: [.labels[]?.name], by: .author_association, updated: .updated_at, created: .created_at}'
}
TRUSTED='def trusted: IN("OWNER", "MEMBER", "COLLABORATOR");'

public() { # <owner/repo>: it is, or nobody could say
  local c="$W/vis-$(sum "$1")"
  [ -s "$c" ] || gh repo view "$1" --json visibility --jq .visibility >"$c" 2>/dev/null </dev/null
  [ "$(cat "$c")" != PRIVATE ] && [ "$(cat "$c")" != INTERNAL ]
}

# postable <owner/repo> <file>: the text as it may be written there, on stdout. A public repo takes
# it only with --public, and only when it names no private repo of the project.
postable() {
  local slug p h
  cleaned <"$2" >"$2.clean"
  if public "$1"; then
    [ -n "$PUBLIC" ] || { WHY="$1 is public, and this job may not write there (--public)"; return 1; }
    while IFS="$TAB" read -r p slug h <&5; do
      [ "$slug" != "$1" ] && jq -Rse --arg s "$slug" '($s | split("/") | last) as $n
        | ascii_downcase | contains($s) or test("(^|[^a-z0-9_-])" + ($n | gsub("[.]"; "[.]")) + "\\s*(#[0-9]|:)")' "$2.clean" >/dev/null || continue
      [ "$h" = github.com ] && ! public "$slug" || [ "$h" != github.com ] || continue
      WHY="it names a private repo, and $1 is public"; return 1
    done 5<"$W/all"
  fi
  cat "$2.clean"
}

# file_in <owner/repo> <mark> [<most>]: file $W/post (its first line the title) as an issue there. TICKET is it as
# owner/repo#N; an open one with the mark or the same title is taken. Exit 1 with WHY when it was not filed,
# 3 when it could be but this pass has filed its <most> (FILED).
file_in() {
  local title same
  postable "$1" "$W/post" >"$W/text" || return 1
  title=$(sed -n 1p "$W/text"); sed 1d "$W/text" >"$W/body"
  issues "$1" >"$W/open" || { WHY="$1: its issues could not be read"; return 1; }
  same=$(jq -rs --arg t "$title" --arg m "$2" "$TRUSTED$SAME"'
    map(select((.by | trusted) and ((.title | same($t)) or (.body | contains($m))))) | .[0].number // empty' "$W/open")
  if [ -n "$same" ]; then TICKET="$1#$same"; return 0; fi
  [ -z "${3:-}" ] || [ "${FILED:-0}" -lt "$3" ] || return 3
  [ -z "$DRY" ] || { TICKET="$1 (new): $title"; FILED=$((${FILED:-0} + 1)); return 0; }
  make "$1" "$title" --root "$ROOT" --github "$1" || return 1
  TICKET="$1#${MADE##*/}"; FILED=$((${FILED:-0} + 1))
}
SAME='def same($t): def n: ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; " ") | gsub("^ | $"; ""); n == ($t | n);'

# make <where> <title> <tracker.sh options>...: file $W/body with the labels in $W/labels, and on BOARD when
# it is GitHub. MADE is tracker.sh's line, "<key> <url>".
make() {
  local where=$1 title=$2 l
  local -a labels=() board=()
  shift 2
  while IFS= read -r l; do [ -z "$l" ] || labels+=(--label "$l"); done <"$W/labels"
  case " $* " in *' --github '*) [ -z "$BOARD" ] || board=(--board "$BOARD") ;; esac
  MADE=$(bash "$HERE/tracker.sh" "$@" create ${board[@]+"${board[@]}"} ${labels[@]+"${labels[@]}"} -- "$title" <"$W/body" 2>"$W/made")
  # A label the tracker does not have must not lose the ticket. Nothing was made then.
  if [ -z "$MADE" ] && [ ${#labels[@]} -gt 0 ] && grep -i label "$W/made" >/dev/null; then
    warn "$where: $(tail -n 1 "$W/made"); filed without its labels"
    MADE=$(bash "$HERE/tracker.sh" "$@" create ${board[@]+"${board[@]}"} -- "$title" <"$W/body" 2>"$W/made")
  fi
  [ -n "$MADE" ] || { WHY="not filed: $(tail -n 1 "$W/made")"; return 1; }
  [ ! -s "$W/made" ] || warn "$(tail -n 1 "$W/made")"
}

# held: the budget line stopped this job's model (hold.sh hook --worker leaves a marker).
held() {
  [ -n "${HI_JOB:-}" ] || return 1
  cat "$STATE/held"/*.json 2>/dev/null | jq -se --arg j "$HI_JOB" 'any(.[]; .via == "job" and .key == $j)' >/dev/null 2>&1
}

# lock: $LOCK is this pass's; one whose process is gone is taken over. Exit 1: another is under way.
lock() {
  local p
  mkdir -p "$DIR" || return 1
  if ! mkdir "$LOCK" 2>/dev/null; then
    p=$(cat "$LOCK/pid" 2>/dev/null)
    if [ -n "$p" ]; then kill -0 "$p" 2>/dev/null && return 1
    else [ -n "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ] || return 1; fi
    rm -rf "$LOCK"; mkdir "$LOCK" 2>/dev/null || return 1
  fi
  echo $$ >"$LOCK/pid"
}
