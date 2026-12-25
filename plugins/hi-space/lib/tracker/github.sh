# tracker/github.sh — GitHub Issues through gh (its own login), sourced by tracker.sh. A ticket's
# key is <repo name>-<number> (a '#' cannot be in a key), its status the role label it carries:
# tracker.statuses maps label names to roles. An open issue with no role label is todo, a closed
# one is done.

command -v gh >/dev/null 2>&1 || die 3 'gh is not installed, and GitHub Issues are read and commented through it (https://cli.github.com)'

REPO=$GITHUB
[ -n "$REPO" ] || REPO=$(cfg repo) || REPO=''
if [ -z "$REPO" ]; then
  REPO=$(git config --get remote.origin.url 2>/dev/null) || die 4 'tracker.repo is not set and this tree has no origin'
  REPO=${REPO%/}; REPO=${REPO%.git}; REPO=${REPO##*:}
  REPO=$(printf '%s' "$REPO" | awk -F/ 'NF >= 2 { print $(NF-1) "/" $NF }')
fi
case "$REPO" in */*) ;; *) die 4 "tracker.repo '$REPO' is not owner/repo" ;; esac
RNAME=${REPO##*/}

# <repo>-<n> → n, for this repo only (a repo named by --github in any case: the caller's key may not
# have GitHub's own spelling).
gh_num() {
  local n=${1##*-} k=$1 r=$RNAME
  [ -z "$GITHUB" ] || { k=$(printf '%s' "$k" | tr 'A-Z' 'a-z'); r=$(printf '%s' "$r" | tr 'A-Z' 'a-z'); }
  case "$k" in "$r-$n") ;; *) die 3 "key '$1' is not $RNAME-<number>" ;; esac
  case "$n" in ''|*[!0-9]*) die 3 "key '$1' is not $RNAME-<number>" ;; esac
  printf '%s' "$n"
}

# gh's answer, or the reason it failed as the last line.
gh_json() {
  local out
  out=$(gh "$@" 2>&1) || die 5 "gh $1 $2 failed: $(printf '%s' "$out" | tail -1)"
  printf '%s\n' "$out"
}

# gh issue JSON (an array or one issue) → normalized tickets, one per line.
gh_norm() {
  jq -c --argjson statuses "$STATUSES" --arg r "$RNAME" "$JQ_DEFS"'
    (if type == "array" then .[] else . end)
    | ([.labels[]?.name | select(rolemap[ascii_downcase] != null)][0] // null) as $l
    | ((.state // "OPEN") | ascii_upcase) as $s
    | {key: "\($r)-\(.number)", title: (.title // ""),
       status: (if $s == "CLOSED" then "closed" else ($l // "open") end),
       role: (if $s == "CLOSED" then "done" elif $l then role_of($l; "todo") else "todo" end),
       url, updated: .updatedAt, created: .createdAt, labels: [.labels[]?.name], closed: ($s == "CLOSED")}
      + (if has("milestone") then {milestone: (.milestone.title // null)} else {} end)'
}

t_status() {
  local who
  who=$(gh_json api user --jq .login)
  gh_json repo view "$REPO" --json name >/dev/null
  printf 'github %s as %s\n' "$REPO" "$who"
}

# tracker.sprint: the milestone a todo issue must carry to count as the sprint's ("*": any).
t_sections() {
  [ "$HANDOFF" = null ] || die 4 'tracker.handed_off is not supported on GitHub Issues'
  if [ -z "$SPRINT" ]; then
    gh_json issue list -R "$REPO" --assignee @me --state open --limit 200 ${QUERY:+--search "$QUERY"} \
        --json number,title,url,labels,state,updatedAt,createdAt \
      | gh_norm | not_idea | jq -c --argjson statuses "$STATUSES" "$JQ_DEFS"' select(.role != "done") | section'
    return
  fi
  gh_json issue list -R "$REPO" --assignee @me --state open --limit 200 ${QUERY:+--search "$QUERY"} \
      --json number,title,url,labels,state,updatedAt,createdAt,milestone \
    | gh_norm | not_idea | jq -c --argjson statuses "$STATUSES" --arg ms "$SPRINT" "$JQ_DEFS"'
      select(.role != "done") | . + {sprint: (.milestone != null and ($ms == "*" or .milestone == $ms))} | section'
}

t_candidates() {
  gh_json issue list -R "$REPO" --label "$1" --state open --limit 100 ${QUERY:+--search "$QUERY"} \
      --json number,title,url,labels,state,createdAt \
    | gh_norm | not_idea | jq -c 'select(.role == "todo") | {key, title, url, created}'
}

# Normalized tickets without the ideas: an idea never rises as due work nor starts on its own.
not_idea() {
  jq -c --arg l "$IDEA_LABEL" 'select([.labels[]? | ascii_downcase] | index($l | ascii_downcase) | not)'
}

t_unlabel() { # <KEY> <label>
  local n
  n=$(gh_num "$1") || exit 3
  gh_json issue edit "$n" -R "$REPO" --remove-label "$2" >/dev/null
  printf '%s: label %s taken off\n' "$1" "$2"
}

# One GraphQL query, paged by gh: the open ideas, newest first, and with a key the ticket too.
IDEAS_GQL='query($owner: String!, $name: String!, $label: String!, $endCursor: String%s) {
  repository(owner: $owner, name: $name) {%s
    issues(labels: [$label], states: OPEN, first: 100, after: $endCursor,
           orderBy: {field: UPDATED_AT, direction: DESC}) {
      pageInfo { hasNextPage endCursor }
      nodes { number title body url updatedAt createdAt }
    }
  }
}'

# ideas [KEY]: see tracker.sh. Words are lower-cased, split on what is not a letter or a digit,
# kept from four letters, a plural's s dropped, common words and the idea label itself left out.
t_ideas() { # [<KEY>]
  local key=$1 n='' q out
  if [ -n "$key" ]; then
    n=$(gh_num "$key") || exit 3
    # shellcheck disable=SC2059
    q=$(printf "$IDEAS_GQL" ', $number: Int!' '
    issue(number: $number) { number title body url }')
    out=$(gh_json api graphql --paginate -f query="$q" -F owner="${REPO%%/*}" -F name="$RNAME" \
      -f label="$IDEA_LABEL" -F number="$n") || exit 5
  else
    # shellcheck disable=SC2059
    q=$(printf "$IDEAS_GQL" '' '')
    out=$(gh_json api graphql --paginate -f query="$q" -F owner="${REPO%%/*}" -F name="$RNAME" \
      -f label="$IDEA_LABEL") || exit 5
  fi
  printf '%s\n' "$out" | jq -sc --arg r "$RNAME" --arg repo "$REPO" --arg l "$IDEA_LABEL" '
    def stop: ["with","from","that","this","these","those","when","what","which","while","where",
      "there","their","they","them","then","than","into","onto","only","each","every","have","does",
      "done","after","before","about","over","also","make","made","will","would","should","could",
      "some","other","more","less","just","like","used","uses","need","needs","must","been","being",
      "were","your","ours","here","still","again","once","both","such","very","much","many","most",
      ($l | ascii_downcase)] | map({key: ., value: true}) | from_entries;
    def words: stop as $s | ascii_downcase | [splits("[^\\p{L}\\p{N}]+")]
      | map(select(length >= 4)
            | if length > 5 and endswith("ies") then .[:-3] + "y"
              elif length > 4 and endswith("s") then .[:-1] else . end
            | select($s[.] == null)) | unique;
    def esc: gsub("(?<c>[.+*?()|\\[\\]{}^$\\\\])"; "\\\(.c)");
    # #N, name#N or owner/name#N of this repo (another repo'"'"'s #N is no link), or its issue URL.
    def names($num): test("(^|[^A-Za-z0-9_./-])((\($repo | split("/")[0] | esc)/)?\($r | esc))?#\($num)([^0-9]|$)"; "i")
      or test("github\\.com/\($repo | esc)/issues/\($num)([^0-9]|$)"; "i");
    [.[].data.repository] as $pages
    | ([$pages[].issues.nodes[]] | unique_by(.number)) as $ideas
    | ($pages[0].issue // null) as $t
    | if $t == null then
        $ideas[] | {repo: $repo, key: "\($r)-\(.number)", title, url, updated: .updatedAt, created: .createdAt,
                    excerpt: ((.body // "") | gsub("\\s+"; " ") | .[:300])}
      else
        ($t.title | words) as $tw
        | ("\($t.title)\n\($t.body // "")") as $ttext
        | [ $ideas[] | select(.number != $t.number)
            | ("\(.title)\n\(.body // "")") as $itext
            | .number as $in
            | ($itext | names($t.number)) as $to
            | ($ttext | names($in)) as $from
            | ($itext | words) as $iw
            | [$tw[] | select(. as $w | $iw | index([$w]))] as $shared
            | select($to or $from or ($shared | length) >= 2)
            | {key: "\($r)-\(.number)", title, url, updated: .updatedAt,
               why: (if $to or $from then "links" else "words: \($shared | join(", "))" end),
               rank: [(if $to or $from then 1 else 0 end), ($shared | length), .updatedAt]} ]
        | sort_by(.rank) | reverse | .[:3][] | del(.rank)
      end'
}

# Issues and pull requests alike, open and closed, best match first.
t_search() { # <words>
  local out
  out=$(gh_json api -X GET search/issues -f q="repo:$REPO $1" -f per_page=50) || exit 5
  printf '%s\n' "$out" | jq -c --arg r "$RNAME" '.items[]
    | {key: "\($r)-\(.number)", kind: (if .pull_request then "pr" else "issue" end), title,
       status: (if .pull_request.merged_at then "merged" elif .draft then "draft" else .state end),
       url: .html_url, updated: .updated_at, excerpt: ((.body // "") | gsub("\\s+"; " ") | .[:160])}'
}

t_read() {
  local n
  n=$(gh_num "$1") || exit 3
  gh_json issue view "$n" -R "$REPO" --json number,title,body,state,labels,assignees,comments,url,updatedAt,createdAt \
    | jq -c '.' | {
      raw=$(cat)
      # mine: gh's own login is one of the assignees; null when gh does not say who it is.
      me='null'
      if [ "$(printf '%s' "$raw" | jq -r '(.assignees // []) | length > 0')" = true ]; then
        me=$(gh api user --jq .login 2>/dev/null) && [ -n "$me" ] && me=$(jq -cn --arg m "$me" '$m') || me='null'
      fi
      # type: the issue type (an organisation's), asked of REST since an older gh's --json has no
      # field for it; null when the issue has none or gh does not say.
      type=$(gh api "repos/$REPO/issues/$n" --jq '.type.name // empty' 2>/dev/null) || type=''
      printf '%s' "$raw" | gh_norm | jq -c --slurpfile raw <(printf '%s' "$raw") --argjson me "$me" --arg type "$type" '$raw[0] as $raw |
        . + {type: (if $type == "" then null else $type end),
             assignee: ([$raw.assignees[]?.login] | join(", ") | if . == "" then null else . end),
             mine: (if ($raw.assignees // []) == [] then false elif $me == null then null
                    else ([$raw.assignees[]?.login] | index($me) != null) end),
             description: ($raw.body // ""),
             comments: [($raw.comments // [])[] | {author: (.author.login // ""), created: .createdAt, body: (.body // "")}]}'
    }
}

t_move() { # <KEY> <role>
  local key=$1 role=$2 n cur add rm state
  n=$(gh_num "$key") || exit 3
  cur=$(gh_json issue view "$n" -R "$REPO" --json number,title,labels,state,url | gh_norm) || exit 5
  if [ "$(printf '%s' "$cur" | jq -r .role)" = "$role" ]; then
    printf '%s: already %s (%s)\n' "$key" "$role" "$(printf '%s' "$cur" | jq -r .status)"; return 0
  fi
  add=$(names_for "$role" | jq -r '.[0] // empty')
  case "$role" in todo|done) ;; *) [ -n "$add" ] || die 4 "tracker.statuses names no label for role $role" ;; esac
  # The role labels it carries that are not the new one.
  rm=$(printf '%s' "$cur" | jq -r --argjson statuses "$STATUSES" --arg add "$add" "$JQ_DEFS"'
    [.labels[] | select(rolemap[ascii_downcase] != null and . != $add)] | join(",")')
  state=$(printf '%s' "$cur" | jq -r .status)
  if [ -n "$add" ] || [ -n "$rm" ]; then
    gh_json issue edit "$n" -R "$REPO" ${add:+--add-label "$add"} ${rm:+--remove-label "$rm"} >/dev/null
  fi
  if [ "$role" = done ]; then
    gh_json issue close "$n" -R "$REPO" >/dev/null
  elif [ "$state" = closed ]; then
    gh_json issue reopen "$n" -R "$REPO" >/dev/null
  fi
  printf '%s: %s → %s\n' "$key" "$state" "${add:-$([ "$role" = done ] && echo closed || echo open)}"
}

t_comment() { # <KEY> <body>
  local n
  n=$(gh_num "$1") || exit 3
  printf '%s' "$2" | gh_json issue comment "$n" -R "$REPO" --body-file -
}

# The issue with its labels is one call. gh itself puts it on a project only after it is made, and then
# prints no URL when that fails, so the board is a call of its own.
t_create() { # <title> <body>
  local out url l why
  local -a labels=()
  [ -z "$PROJECT" ] || die 3 'create: --project is for Jira and YouTrack; a GitHub project is --board'
  while IFS= read -r l; do [ -z "$l" ] || labels+=(--label "$l"); done <<EOF
$(printf '%s' "$LABELS" | jq -r '.[]')
EOF
  ERR=$(mktemp "${TMPDIR:-/tmp}/hi-create.XXXXXX") || die 5 'no temporary file'
  trap 'rm -f "$ERR"' EXIT
  out=$(printf '%s\n' "$2" | gh issue create -R "$REPO" --title "$1" --body-file - ${labels[@]+"${labels[@]}"} 2>"$ERR")
  url=$(printf '%s\n' "$out" | grep -E '^https?://.*/issues/[0-9]+$' | tail -n 1)
  [ -n "$url" ] || die 5 "gh issue create failed: $(grep . "$ERR" | tail -n 1)"
  if [ -n "$BOARD" ] && ! why=$(gh issue edit "${url##*/}" -R "$REPO" --add-project "$BOARD" 2>&1 </dev/null); then
    printf 'tracker: %s is filed, but not on the board %s: %s\n' "$url" "$BOARD" "$(printf '%s' "$why" | tail -n 1)" >&2
  fi
  printf '%s-%s %s\n' "$RNAME" "${url##*/}" "$url"
}
