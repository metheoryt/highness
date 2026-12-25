# project.sh — sourced by the passes over a project that a model judges and a script writes for (sweep.sh,
# weekly.sh): which repos the project has, what may be written where, one pass at a time.
#
# The caller sets HERE, STATE and W (its temp dir); `project` sets ROOT and fills $W/all, $W/scope and
# $W/not. The caller defines own_jobs (the projects with such a pass of their own, one path a line), die and
# reads PUBLIC (may it write text in public repos), LOCK and DIR (its state dir). bash 3.2, jq 1.7.

sum() { printf '%s' "$1" | cksum | cut -d' ' -f1; }

# Token-shaped strings masked, and what names this machine or its person's home taken out.
CLEAN='
  def mask: gsub("(?<k>gh[pousr]_|github_pat_|glpat-|sk-|xox[abprs]-|AKIA|eyJ)[A-Za-z0-9_.=:-]{8,}"; "\(.k)***")
    | gsub("(?<k>(?i)(password|passwd|token|secret|api[_-]?key)\\s*[:=]\\s*)[^\\s,;]+"; "\(.k)***");
  def swap($a; $b): if $a == "" then . else split($a) | join($b) end;
  def clean: mask | swap($home; "~") | gsub("/(home|Users)/[A-Za-z0-9._-]+"; "~")
    | if ($host | length) < 3 then . else gsub("(?<![A-Za-z0-9-])" + ($host | gsub("(?<c>[.])"; "[.]")) + "(?![A-Za-z0-9-])"; "this-machine") end;
  def one: gsub("\\s+"; " ") | gsub("^ | $"; "");'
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
