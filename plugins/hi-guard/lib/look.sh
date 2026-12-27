# look.sh — one fresh look at a worker's own change before the worker merges it (highness#611; the
# rules: docs/domain.md, Look). Sourced by crew.sh.
#
# Edit lib/look.sh, then run tests/sync-lib.sh.
#
#   crew.sh look <KEY>                 whether the change at HEAD needs a look, and the look: a fresh
#                                      read-only Claude session gets the ticket, the diff and a copy
#                                      of the tree, asks up to three questions and names up to three
#                                      defects; then, told it stopped too early, up to three more.
#                                      Prints them, or why there is none. Takes a few minutes. A HEAD
#                                      looked at already is printed again, not looked at twice. Exit 0
#                                      whatever it found; 2 when it cannot start (no PR recorded,
#                                      uncommitted or unpushed work)
#   crew.sh look-answer <KEY> <file>   the worker's answer to every item of the last look:
#                                      {"q1": {"did": "fixed | ticket | no", "why": "..."}, ...};
#                                      refused while one has none. Prints the pull request's section
#   crew.sh look-trial <repo> <commit> <ticket.md> [<known defect>]
#                                      the same look at a past change (one commit), in a throwaway
#                                      copy: how the look itself is measured
#
# When (look_on, look_due): the worker may merge, no review bot is listed, no bot or person reviews
# the pull request, and the change has LOOK_MIN lines of code. `crew.look` in the config: true looks
# also where someone reviews, false never.
#
# Records, in the register's log, for the weekly look at the rules (highness#601):
#   {kind: report, crew: look, look: <id>, key, pr, status: looked | failed | skipped, why, head, base,
#    since (the head of an earlier look: only what came after it was shown), lines, model, prompt (a
#    checksum of the prompts), second (why the second pass gave nothing), items: [{id, pass, kind, where, text}]}
#   {kind: report, crew: look-answer, look: <id>, key, pr, answers: {<item>: {did, why}}}
#   {kind: report, crew: look-trial, ...as look, ticket (its checksum), known}
# None names an entry: a report on one would count for the ticket's dues.

# Lines of code, added and deleted, from which a change is looked at. Chosen on this repo (2026-12-24):
# its last 60 changes leave a gap between 29 lines (one-place fixes, version bumps) and 39, and the
# smallest change of the trial, 45 lines, held two live defects. Smaller ones were not tried.
LOOK_MIN=30
# What does not count: documents, lock files and tests.
LOOK_NOT='\.(md|markdown|rst|adoc|txt|lock|svg|snap)$|(^|/)(LICENSE|CHANGELOG|go\.sum|package-lock\.json|pnpm-lock\.yaml|npm-shrinkwrap\.json)$|\.min\.(js|css)$|(^|/)(tests?|__tests__|spec|testdata|fixtures)/|(^|/)test_[^/]*$|[._-](test|spec)\.[^/]*$'

# look_bots <root>: the review bots the config lists, one per line; the forge's own CI users are none.
look_bots() {
  (cd "$1" 2>/dev/null && { bash "$CONFIG" list .crew.bots; bash "$CONFIG" list .review.bots; } 2>/dev/null) \
    | awk 'NF && !/^(github|forgejo|gitea)-actions(\[bot\])?$/'
}

# look_set <root> [<clone>]: crew.look as both say it: false when either does, else true when either does.
look_set() {
  local d v on=''
  for d in "$1" ${2:+"$2"}; do
    v=$(cd "$d" 2>/dev/null && bash "$CONFIG" get .crew.look 2>/dev/null) || v=''
    case "$v" in false) echo false; return 0 ;; true) on=true ;; esac
  done
  printf '%s\n' "$on"
}

# look_on <root> <merge rung> [<clone>]: whether a worker of this context is told of the look at all.
# Prints why not and exits 1. A bot the ticket's clone lists counts as one of the root's.
look_on() {
  case "$(look_set "$1" "${3:-}")" in
    true) return 0 ;;
    false) echo 'crew.look is false'; return 1 ;;
  esac
  case "$2" in alone|veto) ;; *) echo 'a person merges, so a person looks'; return 1 ;; esac
  [ -z "$(look_bots "$1")${3:+$(look_bots "$3")}" ] || { echo 'a review bot is configured'; return 1; }
}

# look_rule <root> <merge rung> [<clone>]: the worker spec's rule, or nothing.
look_rule() {
  local before='you merge' then='  Then merge.'
  look_on "$1" "$2" "${3:-}" >/dev/null || return 0
  case "$2" in alone|veto) ;; *) before='you hand the pull request to a person (a draft: before you mark it ready)' then='' ;; esac
  printf -- '- Before %s, once the checks pass and everything is pushed, run `{{CREW}} look {{KEY}}`\n' "$before"
  cat <<'RULE'
  (allow ten minutes). When the change is substantial a fresh agent reads it; brief it on nothing.
  Check what it prints against the code; you need not agree, but answer every item as it says and put
  the section `look-answer` prints, or a NOT LOOKED AT line, in the description. After fixes, push
  and run it again. Nothing else waits for it. In "Verified", name the commit each run was made at,
  and run again what a later commit changed.
RULE
  [ -z "$then" ] || printf '%s\n' "$then"
}

# look_reviewed <pr url>: who else reviews this pull request: a bot or a person who reviewed it or was
# asked to, or a rule of the repo that wants an approval. Prints it; nothing when nobody does. Exit 1:
# it could not be read. GitHub only: elsewhere only the config's bots are known.
look_reviewed() {
  local v
  case "$1" in https://github.com/*) ;; *) return 0 ;; esac
  v=$(gh pr view "$1" --json author,reviews,reviewRequests,reviewDecision 2>/dev/null </dev/null) || return 1
  printf '%s' "$v" | jq -r '
    .author.login as $me
    | [.reviews[]? | .author.login // empty | select(. != $me and (test("^(github|forgejo|gitea)-actions") | not))] as $did
    | [.reviewRequests[]? | .login // .slug // .name // empty] as $asked
    | if ($did | length) > 0 then "\($did[0]) reviewed it"
      elif ($asked | length) > 0 then "\($asked[0]) is asked to review it"
      elif ((.reviewDecision // "") != "") then "the repo wants an approving review" else empty end' 2>/dev/null
}

# look_stat: `git … --raw --numstat --no-renames` on stdin → "<lines>" first, then "copy<TAB>path" for each
# file that only repeats another's change (the same blobs before and after: a copy kept in step),
# which is neither counted nor shown.
look_stat() {
  NOT=$LOOK_NOT awk -F '\t' '
    /^:/ { split($1, r, " "); p = $2
           k = (p ~ ENVIRON["NOT"]) " " r[3] " " r[4]   # one that does not count is never the original of one that does
           if (k in seen && seen[k] != p) dup[p] = 1; else { seen[k] = p; dup[p] = 0; own[p] = 1 }
           next }
    NF == 3 && !dup[$3] && $3 !~ ENVIRON["NOT"] { n += $1 + $2 }
    END { print n + 0; for (p in dup) if (!(p in own)) print "copy\t" p }'
}

# look_room <model>: whether the plan has room for it; prints why not and exits 1, or 3 when that is not known. HI_LOOK_ROOM=1: the caller has asked, once for
# many looks (look-trials): the endpoint refuses many questions at a time.
look_room() (
  [ -z "${HI_LOOK_ROOM:-}" ] || exit 0
  no() { echo "$1"; exit "${2:-1}"; }
  . "$HERE/account-health.sh"
  ah_plan_only
  d=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
  account_health "$d"
  case "$AH_STATE" in
    ok) ;;
    unknown) no "the Claude plan's usage figures could not be read ($AH_DETAIL)" 3 ;;
    *) no "the Claude account cannot run it now: $AH_STATE ($AH_DETAIL)" ;;
  esac
  ah_limits "$d" "$1"
  case "$AH_LIMIT" in
    room|none) ;;
    spent) no "the Claude plan's weekly window for $1 is spent" ;;
    *) no "the room left for $1 in the Claude plan could not be read" 3 ;;
  esac
)

# look_ask <tree> <first prompt's extra words>: the two passes, in one session, as JSON: {model, items,
# second} or {none: why there was no look}. On Opus, whatever wrote the change: it is what the trial ran. The
# plan pays or nobody does, as for a step's check (act_review).
look_ask() (
  tree=$1 m=opus
  none() { jq -nc --arg w "$1" '{none: $w}'; exit 0; }
  why=$(look_room "$m") || none "$why"
  . "$HERE/account-health.sh"
  ah_plan_only
  d=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
  id=$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid 2>/dev/null) || none 'no session id could be made'
  id=$(printf '%s' "$id" | tr '[:upper:]' '[:lower:]')
  # The second pass continues the first, so its transcript is kept until then, and no longer.
  trap 'for f in "$d"/projects/*/"$id".jsonl; do [ ! -f "$f" ] || { rm -rf "$f" "${f%.jsonl}"; rmdir "${f%/*}" 2>/dev/null; }; done; rm -f "$tree/../raw1" "$tree/../raw2"' EXIT
  cd "$tree" || none 'its copy of the tree is gone'
  pass() { # <--session-id | --resume> <raw file>
    HI_THREADS_INNER=1 timed "${HI_LOOK_TIMEOUT:-220}" claude -p --model "$m" --output-format json "$1" "$id" \
      --tools 'Read,Grep,Glob' --strict-mcp-config --setting-sources '' --settings '{"disableAllHooks":true}' \
      --system-prompt "$(cat "$HERE/look-prompt.md")" >"$2" 2>/dev/null
    rc=$?
  }
  # The reply's items; a reply of another shape is no answer, an empty list is one.
  items() { # <raw file> <pass>
    jq -sce --argjson p "$2" --arg t "$PWD/" '
      def list($k; $c): [(.[$k] // [])[] | {pass: $p, kind: $c, where: .where, text: .text}];
      flatten | map(select(type == "object" and .type == "result")) | last | select(.is_error != true)
      | ([(.modelUsage // {}) | keys[] | select(contains("haiku") | not)] | first // "unknown") as $model   # haiku: its small helper calls
      | .result | strings | split($t) | join("") | (index("{") // empty) as $i | .[$i:] | .[:(rindex("}") // -1) + 1] | fromjson?
      | select(type == "object" and (.defects | type) == "array" and ($p == 2 or (.questions | type) == "array"))
      | (list("questions"; "question")[:3] + list("defects"; "defect")[:3]) as $all
      | select(all($all[]; (.where | type) == "string" and (.text | type) == "string" and .text != ""))
      | {model: $model, items: $all}' "$1" 2>/dev/null
  }
  pass --session-id ../raw1 <<<'Look at the change now.'
  [ "$rc" != 124 ] || none 'it took too long'
  one=$(items ../raw1 1) || none "it gave no usable answer (exit $rc)"
  pass --resume ../raw2 <"$HERE/look-again.md"
  why=''; two=$(items ../raw2 2) || { two='{"items": []}'; why="it gave no usable answer (exit $rc)"; [ "$rc" != 124 ] || why='it took too long'; }
  printf '%s\n%s\n' "$one" "$two" | jq -sc --arg why "$why" '
    def num($c): to_entries | map({id: "\($c)\(.key + 1)"} + .value);
    (.[0].items + .[1].items) as $a
    | {model: .[0].model, second: (if $why == "" then null else $why end),
       items: (([$a[] | select(.kind == "question")] | num("q")) + ([$a[] | select(.kind == "defect")] | num("d")))}'
)

# look_tree <repo> <commit> <dir>: that commit's files, with no git history, no untracked notes and no
# link to them: nothing of the author's reasoning. By an index of its own: `git archive` leaves out what
# the repo marks export-ignore.
look_tree() {
  mkdir -p "$3" && GIT_INDEX_FILE="$3.index" git -C "$1" read-tree "$2" \
    && GIT_INDEX_FILE="$3.index" git -C "$1" checkout-index -a -q --prefix="$3/" && rm -f "$3.index" && rm -rf "$3/.hi-look" && mkdir "$3/.hi-look"
}

# look_merges <repo>: the git log option for merges: what was written by hand to resolve a conflict is the
# worker's (git 2.35 and later can tell it from the trunk's own changes); an older git leaves merges out.
look_merges() {
  if git -C "$1" log -1 --remerge-diff --format= >/dev/null 2>&1; then echo --remerge-diff; else echo --no-merges; fi
}

# look_diff <repo> <stat file> <git diff | log arguments...>: the patch without the repeated copies,
# which are named at its end.
look_diff() {
  local r=$1 st=$2 p x; shift 2
  x=()
  while IFS= read -r p; do x[${#x[@]}]=":(top,exclude,literal)$p"; done <<LIST
$(sed -n 's/^copy	//p' "$st")
LIST
  [ -n "$(sed -n 's/^copy	//p' "$st")" ] || x=()
  git -C "$r" -c core.quotepath=off "$@" --no-renames --no-ext-diff --no-textconv -p -- ':/' ${x[@]+"${x[@]}"} \
    | LC_ALL=C sed -E -e 's/^([-+ ]*(<<<<<<<|>>>>>>>|\|\|\|\|\|\|\|) [0-9a-f]+) \(.*$/\1/' -e 's/^(remerge [^:]*):.*$/\1/' \
      -e 's/^((diff --git|---|\+\+\+|Binary files) [^~]*~[0-9a-f]{7,}) \(.*$/\1/' || return 1   # a conflict's label, its header and the name of a file moved aside carry a commit's subject
  [ "${#x[@]}" -eq 0 ] || { printf '\nLeft out, each the same change as a file above (copies kept in step):\n'; sed -n 's/^copy	/  /p' "$st"; }
}

# look_ticket <facts>: the ticket as the looker reads it. What agents commented (the marker, as the
# watch reads it) is left out, as it may be the author's own reasoning, and that is said: a scope note
# may be among it.
look_ticket() {
  local key url root slug t mark
  key=$(printf '%s' "$1" | jq -r .key); url=$(printf '%s' "$1" | jq -r '.url // empty'); root=$(facts_root "$1")
  mark=$(cd "$root" && bash "$CONFIG" get .crew.marker 2>/dev/null) || mark='(agent)'
  case "$url" in
    https://github.com/*/*/issues/*)
      slug=${url#https://github.com/}; key=${url##*/}; key=${key%%[!0-9]*}; slug=${slug%%/issues/*}
      t=$(bash "$HERE/tracker.sh" --root "$root" --github "$slug" read "${slug##*/}-$key" 2>/dev/null </dev/null) ;;
    # A worker started from an umbrella has no url recorded: its tracker, else its repo's own issues.
    *) t=$(ticket_route "$1" "$root" "$(facts_named "$1")" && route_tracker read "$key" 2>/dev/null </dev/null) ;;
  esac || return 1
  printf '%s' "$t" | jq -er --arg m "$mark" --arg took "$TAKE_PREFIX" '
    def agents: sub("^\\s*(@\\S+\\s+)*"; "") | startswith($m) or (($m | endswith(")")) and startswith($m[:-1] + ","));
    [.comments[]? | (.body // "") as $b | {by: (.author // "someone"), b: $b, agents: ($b | agents)}] as $c
    | "# \(.title)\n\n\(.description // "")",
      ($c[] | select(.agents | not) | "\n---\nComment by \(.by):\n\n\(.b)"),
      ([$c[] | select(.agents and (.b | contains($took) | not))] | length | select(. > 0)
       | "\n---\nLeft out: \(.) comments by agents. The scope may have been changed in one: ask about what looks missing on purpose, do not call it a defect.")' 2>/dev/null
}

# look_claims <pr url> <workspace> <base>: the "Verified" part of the description and the commits with
# their files. Never their messages, nor the rest of the description: that is the author's reasoning.
look_claims() {
  local v
  case "$1" in https://github.com/*) ;; *) return 1 ;; esac
  v=$(gh pr view "$1" --json body --jq .body 2>/dev/null </dev/null | tr -d '\r' | awk '
    # A code block: opened by three or more of one mark, closed by as many or more with nothing after.
    match($0, /^[ \t]*([-*+]|[0-9]+[.)])?[ \t]*(```+|~~~+)/) {
      m = substr($0, 1, RLENGTH); rest = substr($0, RLENGTH + 1); sub(/^[^`~]*/, "", m)
      if (fence == "") { if (substr(m, 1, 1) == "~" || index(rest, "`") == 0) fence = m }
      else if (substr(m, 1, 1) == substr(fence, 1, 1) && length(m) >= length(fence) && rest ~ /^[ \t]*$/) fence = ""
    }
    fence == "" && /^#+[ \t]/ { match($0, /^#+/); if (on && RLENGTH <= lvl) on = 0; if (!on && tolower($0) ~ /^#+[ \t]+verified/) { on = 1; lvl = RLENGTH; next } }
    on')
  [ -n "$(printf '%s' "$v" | tr -d ' \n\t')" ] || return 1
  printf 'What the author says was run:\n\n%s\n\nThe commits, oldest first:\n' "$v"
  git -C "$2" -c core.quotepath=off log --reverse "$(look_merges "$2")" --format='%ncommit %h' --name-only "$3..HEAD"
}

look_sum() { cat "$HERE/look-prompt.md" "$HERE/look-again.md" | cksum | cut -d' ' -f1; }
look_id() { printf 'l%s-%s\n' "$(date -u +%Y%m%d%H%M%S)" "$$"; }
look_log() { reg log append - || die 'look: the log could not be written'; }
# The looks at the pull request the ticket has now, and their answers: an earlier one's are not its own.
look_all() { # <KEY>
  local pr
  pr=$(cmd_get "$1" 2>/dev/null | jq -r '.pr // empty')
  reg log read --kind report | jq -c --arg k "$1" --arg pr "$pr" 'select((.crew == "look" or .crew == "look-answer") and .key == $k and .pr == $pr)'
}

cmd_look() {
  [ $# -eq 1 ] || die 'usage: look <KEY>'
  need_jq
  local key=$1 facts ws pr root rung view head base mb last since why lines w rec out note=''
  keyfile "$key" >/dev/null || exit 2
  facts=$(cmd_get "$key") || die "look: no open facts for $key"
  pr=$(printf '%s' "$facts" | jq -r '.pr // empty'); [ -n "$pr" ] || die "look: $key has no pull request recorded: record it first"
  ws=$(printf '%s' "$facts" | jq -r "$WS_PATH"); [ -n "$ws" ] && [ -d "$ws" ] || die "look: $key has no workspace"
  root=$(facts_root "$facts")
  rung=$(bash "$HERE/authority.sh" --root "$root" --clone "$ws" merge 2>&1) || die "look: ${rung#authority: }"
  head=$(git -C "$ws" rev-parse HEAD 2>/dev/null) || die "look: cannot read HEAD in $ws"

  rec=$(jq -nc --arg id "$(look_id)" --arg k "$key" --arg pr "$pr" --arg h "$head" '{kind: "report", crew: "look", look: $id, key: $k, pr: $pr, head: $h}')
  skip() { printf '%s' "$rec" | jq -c --arg w "$1" '. + {status: "skipped", why: $w}' | look_log || exit 2; printf 'No look: %s. Nothing to answer, nothing to add to the pull request.\n' "$1"; }
  failed() {
    printf 'NOT LOOKED AT: %s. Put this line in the pull request; it does not stop the merge.\n' "$1"
    printf '%s' "$rec" | jq -c --arg w "$1" '. + {status: "failed", why: $w}' | look_log || exit 2
  }

  last=$(look_all "$key" | jq -c 'select(.crew == "look" and .status == "looked")' | tail -1)
  # Its items are answered before anything else, whoever reviews by now: only the last look takes answers.
  if [ -n "$last" ] && { [ "$(printf '%s' "$last" | jq -r .head)" = "$head" ] || look_owed "$key" "$last"; }; then
    look_show "$key" "$last"; return 0
  fi

  why=$(look_on "$root" "$rung" "$ws") || { skip "$why"; return 0; }
  if [ "$(look_set "$root" "$ws")" != true ]; then
    why=$(look_reviewed "$pr") || { failed "who reviews the pull request could not be read"; return 0; }
    [ -z "$why" ] || { skip "$why"; return 0; }
  fi

  [ -z "$(git -C "$ws" status --porcelain --untracked-files=no)" ] || die 'look: uncommitted changes: commit and push them first'
  view=$(bash "$HERE/forge.sh" --root "$root" pr view "$pr" 2>/dev/null </dev/null) || view=''
  why=$(printf '%s' "$view" | jq -r '.head // empty' 2>/dev/null)
  [ -n "$why" ] || { failed 'the pull request could not be read'; return 0; }
  [ "$why" = "$head" ] || die "look: the pull request is at ${why:0:12}, the workspace at ${head:0:12}: push first"
  base=$(printf '%s' "$view" | jq -r .base)
  git -C "$ws" fetch -q origin "$base" 2>/dev/null </dev/null && base=$(git -C "$ws" rev-parse FETCH_HEAD) \
    || base=$(git -C "$ws" rev-parse --verify --quiet "origin/$base^{commit}") || { failed 'the base branch could not be read'; return 0; }
  mb=$(git -C "$ws" merge-base "$base" HEAD) || { failed 'the change has no common commit with its base'; return 0; }

  w=$(mktemp -d "${TMPDIR:-/tmp}/hi-look.XXXXXX") && w=$(cd "$w" && pwd -P) || die 'look: no temporary directory'
  # shellcheck disable=SC2064
  trap "rm -rf $(q "$w")" EXIT
  # After a look only this branch's own later commits count: the trunk merged in is not the worker's.
  since=''; [ -z "$last" ] || since=$(printf '%s' "$last" | jq -r .head)
  if [ -n "$since" ] && git -C "$ws" merge-base --is-ancestor "$since" HEAD 2>/dev/null; then
    set -- log --reverse --full-history "$(look_merges "$ws")" --format='%ncommit %h' "$base..HEAD" "^$since"
  else since=''; set -- diff "$mb" HEAD; fi
  git -C "$ws" -c core.quotepath=off "$@" --raw --numstat --no-renames --abbrev=40 >"$w/raw" || { failed 'the diff could not be read'; return 0; }
  look_stat <"$w/raw" >"$w/stat"; lines=$(sed -n 1p "$w/stat")
  rec=$(printf '%s' "$rec" | jq -c --arg b "$mb" --arg s "$since" --argjson n "$lines" '. + {base: $b, since: (if $s == "" then null else $s end), lines: $n}')
  if [ "$lines" -lt "$LOOK_MIN" ]; then
    skip "${since:+since the look at ${since:0:12} }$lines lines of code changed, under $LOOK_MIN"
    return 0
  fi

  look_tree "$ws" HEAD "$w/tree" || { failed 'no copy of the tree could be made'; return 0; }
  look_diff "$ws" "$w/stat" "$@" >"$w/tree/.hi-look/CHANGE.diff" || { failed 'the diff could not be read'; return 0; }
  look_ticket "$facts" >"$w/tree/.hi-look/TICKET.md" \
    || { note='the ticket could not be read, so it was not given'; echo 'The ticket could not be read: judge the change by itself.' >"$w/tree/.hi-look/TICKET.md"; }
  look_claims "$pr" "$ws" "$mb" >"$w/tree/.hi-look/VERIFIED.md" \
    || { rm -f "$w/tree/.hi-look/VERIFIED.md"; note="${note:+$note; }no \"Verified\" part could be read in the pull request, so what was run was not given"; }
  out=$(look_ask "$w/tree") || out=''
  [ -n "$out" ] || out='{"none": "it ended with no result"}'
  why=$(printf '%s' "$out" | jq -r '.none // empty')
  [ -z "$why" ] || { failed "$why"; return 0; }
  rec=$(printf '%s\n%s\n' "$rec" "$out" | jq -sc --arg p "$(look_sum)" --arg n "$note" '.[0] + {status: "looked", prompt: $p} + .[1] + (if $n == "" then {} else {note: $n} end)')
  printf '%s' "$rec" | (look_log) || {
    look_items "$rec"; printf '\nThis look is not in the log, so look-answer cannot take answers: put each item with yours in the pull request by hand.\n'
    exit 2
  }
  look_show "$key" "$rec"
}

# look_owed <KEY> <look record>: whether it has items nobody answered.
look_owed() {
  look_all "$1" | jq -se --slurpfile l <(printf '%s' "$2") '$l[0].items != [] and (any(.[]; .crew == "look-answer" and .look == $l[0].look) | not)' >/dev/null
}

# look_items <look record>: what the look found, one after another.
look_items() {
  printf '%s' "$1" | jq -r '"Looked at \(.head[:12]) by \(.model), a fresh agent: \(.items | length) to answer.",
    (if .second then "The second pass failed: \(.second)." else empty end), (if .note then "Note: \(.note)." else empty end),
    (.items[] | "\n\(.id) (\(.kind)) \(.where)\n  \(.text)")'
}

# look_show <KEY> <look record>: its items and what the worker does with them.
look_show() {
  if ! look_owed "$1" "$2"; then
    if printf '%s' "$2" | jq -e '.items == []' >/dev/null; then echo 'Looked at: nothing found. For the pull request:'
    else echo 'Looked at and answered already. For the pull request:'; fi
    echo; look_section "$1"; return 0
  fi
  look_items "$2"
  printf '%s' "$2" | jq -r --arg crew "${HIGHNESS_STATE:+HIGHNESS_STATE=$(q "$HIGHNESS_STATE") }bash $(q "$HERE/crew.sh")" '
    "\nCheck each against the code. Then store an answer to every one with `\($crew) look-answer \(.key) <file>`, a JSON file:",
    "{" + ([.items[] | "\"\(.id)\": {\"did\": \"fixed | ticket | no\", \"why\": \"what was done, the ticket, or why not\"}"] | join(", ")) + "}"'
}

# look_section <KEY>: the pull request's section: every look at its change, each item with its answer.
# What a model wrote stays on one line and mentions nobody.
look_section() {
  look_all "$1" | jq -rs '
    def line: gsub("[[:cntrl:]]+"; " ") | gsub("@(?<c>[A-Za-z0-9])"; "@\u200b\(.c)");
    (map(select(.crew == "look-answer")) | map({key: .look, value: .answers}) | from_entries) as $a
    | map(select(.crew == "look")) as $all
    | "## Look before the merge", "",
      ($all[] | select(.status == "looked") | . as $l
       | "A fresh agent (\(.model)) read \(if .since then "what came after `\(.since[:12])`, " else "the change " end)at `\(.head[:12])`: "
         + (if .items == [] then "nothing found." else "\(.items | length) items." end)
         + (if .second then " Its second pass failed: \(.second | line)." else "" end) + (if .note then " \(.note | line)." else "" end),
         (if .items == [] then empty else "" end),
         (.items[] | . as $i | ($a[$l.look][.id] // {did: "NOT ANSWERED", why: ""}) as $r
          | "- **\(.kind)**, `\(.where | line | gsub("`"; ""))`: \(.text | line)",
            "  - **\($r.did)**\(if $r.why == "" then "" else ": " + ($r.why | line) end)"), ""),
      ($all | last | select(.status == "failed") | "NOT LOOKED AT `\(.head[:12])`: \(.why | line).")'
}

cmd_look_answer() {
  [ $# -eq 2 ] || die 'usage: look-answer <KEY> <file>'
  need_jq
  local l bad
  keyfile "$1" >/dev/null || exit 2
  l=$(look_all "$1" | jq -c 'select(.crew == "look" and .status == "looked")' | tail -1)
  [ -n "$l" ] || die "look-answer: $1 was not looked at"
  jq -e 'type == "object"' "$2" >/dev/null 2>&1 || die "look-answer: not a JSON object: $2"
  bad=$(jq -r --slurpfile l <(printf '%s' "$l") '. as $a | [$l[0].items[].id] as $ids
    | ($ids[] | . as $i | $a[$i] as $r
       | if ($r | type) != "object" then "\($i): no answer"
         elif ($r.did | IN("fixed", "ticket", "no") | not) then "\($i): did is not fixed, ticket or no"
         elif ($r.why | type) != "string" or ($r.why | test("\\S") | not) then "\($i): no why"
         elif $r.did == "ticket" and ($r.why | test("#[0-9]|[A-Za-z]-[0-9]|https?://") | not) then "\($i): why names no ticket"
         else empty end),
      ($a | keys[] | . as $k | select($ids | index($k) | not) | "\($k): no such item")' "$2") || die "look-answer: could not read $2"
  [ -z "$bad" ] || die "look-answer: $(printf '%s' "$bad" | paste -sd ';' - | sed 's/;/; /g')"
  jq -c --slurpfile l <(printf '%s' "$l") '{kind: "report", crew: "look-answer", look: $l[0].look, key: $l[0].key, pr: $l[0].pr, answers: map_values({did, why})}' "$2" | look_log || exit 2
  look_section "$1"
}

cmd_look_trial() {
  [ $# -ge 3 ] && [ $# -le 4 ] && [ -s "$3" ] || die 'usage: look-trial <repo> <commit> <ticket.md> [<known defect>]'
  need_jq
  local c w out
  c=$(git -C "$1" rev-parse --verify --quiet "$2^{commit}") && git -C "$1" rev-parse --verify --quiet "$c^" >/dev/null || die "look-trial: no such change: $2"
  w=$(mktemp -d "${TMPDIR:-/tmp}/hi-look.XXXXXX") && w=$(cd "$w" && pwd -P) || die 'look-trial: no temporary directory'
  # shellcheck disable=SC2064
  trap "rm -rf $(q "$w")" EXIT
  git -C "$1" -c core.quotepath=off diff "$c^" "$c" --raw --numstat --no-renames --abbrev=40 | look_stat >"$w/stat"
  look_tree "$1" "$c" "$w/tree" && look_diff "$1" "$w/stat" diff "$c^" "$c" >"$w/tree/.hi-look/CHANGE.diff" && cp "$3" "$w/tree/.hi-look/TICKET.md" \
    || die 'look-trial: no copy of the change could be made'
  out=$(look_ask "$w/tree") || out=''
  [ -n "$out" ] || out='{"none": "it ended with no result"}'
  printf '%s' "$out" | jq -c --arg id "$(look_id)" --arg h "$c" --arg p "$(look_sum)" --arg k "${4:-}" --arg t "$(cksum <"$3" | cut -d' ' -f1)" --argjson n "$(sed -n 1p "$w/stat")" '
    {kind: "report", crew: "look-trial", look: $id, head: $h, lines: $n, prompt: $p, ticket: $t, known: (if $k == "" then null else $k end)}
    + (if .none then {status: "failed", why: .none} else {status: "looked"} + . end)' | tee "$w/rec" | look_log || exit 2
  jq . "$w/rec"
}
