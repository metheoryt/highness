#!/usr/bin/env bash
# lib/tracker.sh — Jira, YouTrack and GitHub Issues behind one interface, against a fake curl and
# a fake gh: the credential bound to its host and never in argv, the queries, the role mapping,
# the transition choice, the exit codes; and crew.sh's {{TRACKER}}.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TR="$HERE/../lib/tracker.sh"
C="$HERE/../lib/crew.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

mkdir -p "$T/bin" "$T/root/.claude" "$T/f"
git -C "$T/root" init -q && git -C "$T/root" remote add origin https://github.com/acme/widgets.git
export HIGHNESS_CONFIG="$T/user.json" HIGHNESS_STATE="$T/state" PATH="$T/bin:$PATH" FAKE="$T/f"

# Fake curl: logs argv, the config it reads on stdin, and "METHOD URL DATA [query]"; answers from
# $FAKE/routes, lines "METHOD<TAB>url substring<TAB>code<TAB>body file", first match wins.
cat >"$T/bin/curl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/argv"
cat >>"$FAKE/stdin"
method=GET url='' data='' qs=''
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method=$2; shift 2 ;;
    --data-raw) data=$2; shift 2 ;;
    --data-urlencode) qs="$qs&$2"; shift 2 ;;
    -K|--max-time|-w) shift 2 ;;
    -*) shift ;;
    *) url=$1; shift ;;
  esac
done
printf '%s %s %s %s\n' "$method" "$url" "$data" "$qs" >>"$FAKE/req"
while IFS='	' read -r m sub code body want; do
  [ "$m" = "$method" ] || continue
  # An optional fifth column: a substring the request's body or query must hold.
  if [ -n "$want" ]; then case "$data $qs" in *"$want"*) ;; *) continue ;; esac; fi
  case "$url" in *"$sub"*) cat "$FAKE/$body"; printf '\n%s' "$code"; exit 0 ;; esac
done <"$FAKE/routes"
printf '{"errorMessages":["no route"]}\n404'
EOF
chmod +x "$T/bin/curl"
reset() { rm -f "$FAKE/argv" "$FAKE/stdin" "$FAKE/req" "$FAKE/routes"; touch "$FAKE/routes"; }
route() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "${5:-}" >>"$FAKE/routes"; }
body() { cat >"$FAKE/$1"; }
team() { printf '%s' "$1" >"$T/root/.claude/highness.json"; }
person() { printf '%s' "$1" >"$HIGHNESS_CONFIG"; }
run() { (cd "$T/root" && bash "$TR" "$@"); }

# ---------------------------------------------------------------- jira
JIRA='{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net/", "projects": ["AB"],
  "statuses": {"To Do": "todo", "In Progress": "active", "In Review": "in_review", "Done": "done", "Reopened": "bounced"},
  "fields": {"done": {"resolution": {"name": "Fixed"}}}}}'
CRED='{"trackers": {"example.atlassian.net": {"email": "ada@example.com", "token_env": "HI_TEST_TOKEN"}}}'
export HI_TEST_TOKEN=s3cret-token

reset; team '{}'; person '{}'
run status 2>"$T/err"; check "no tracker.kind → exit 4" "$?" 4
has "no tracker.kind: says so" "$(cat "$T/err")" 'no tracker.kind'

team "$JIRA"; person '{"trackers": {"other.example.com": {"email": "a@b", "token_env": "HI_TEST_TOKEN"}}}'
run status 2>"$T/err"; check "a credential for another host → exit 1" "$?" 1
check "no credential for the host: nothing is sent" "$([ -e "$FAKE/req" ] && echo sent || echo none)" none
has "no credential: names the host" "$(cat "$T/err")" 'no credential for example.atlassian.net'

# A repo cannot pick the person's overlay to get a credential: only the top level counts.
person '{"repos": {"acme": {"trackers": {"example.atlassian.net": {"email": "a@b", "token_env": "HI_TEST_TOKEN"}}}}}'
run status 2>/dev/null; check "a credential in a repo overlay is not used" "$?" 1
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net"}, "trackers": {"example.atlassian.net": {"email": "a@b", "token_env": "HI_TEST_TOKEN"}}}'
person '{}'
run status 2>/dev/null; check "a credential in the repo file is not used" "$?" 1

team "$JIRA"; person "$CRED"
body myself.json <<'EOF'
{"accountId":"1","displayName":"Ada Lovelace"}
EOF
route GET rest/api/2/myself 200 myself.json
out=$(run status); check "status: exit 0" "$?" 0
check "status: kind, site, who" "$out" 'jira https://example.atlassian.net as Ada Lovelace'
hasnt "the token is never in argv" "$(cat "$FAKE/argv")" s3cret
hasnt "the auth header is never in argv" "$(cat "$FAKE/argv")" Authorization
has "basic auth goes in the curl config on stdin" "$(cat "$FAKE/stdin")" "Authorization: Basic $(printf 'ada@example.com:s3cret-token' | base64 | tr -d '\n')"
hasnt "no redirect is followed" "$(cat "$FAKE/argv")" ' -L'

unset HI_TEST_TOKEN
person '{"trackers": {"example.atlassian.net": {"email": "ada@example.com", "token_env": "HI_TEST_TOKEN", "token_command": "printf from-command"}}}'
reset; route GET rest/api/2/myself 200 myself.json
run status >/dev/null; check "token_command when the env var is unset" "$?" 0
has "token_command's token is used" "$(cat "$FAKE/stdin")" "$(printf 'ada@example.com:from-command' | base64 | tr -d '\n')"
person '{"trackers": {"example.atlassian.net": {"auth": "bearer", "token_command": "echo pat-1"}}}'
reset; route GET rest/api/2/myself 200 myself.json
run status >/dev/null; has "bearer auth" "$(cat "$FAKE/stdin")" 'Authorization: Bearer pat-1'
# More output than a pipe holds after the token: the writer must not die of the reader's leaving (highness#481).
person '{"trackers": {"example.atlassian.net": {"auth": "bearer", "token_command": "echo pat-big; seq 1 200000"}}}'
reset; route GET rest/api/2/myself 200 myself.json
run status >/dev/null 2>&1; check "token_command with 1 MB after its first line" "$?" 0
has "... its first line is the token" "$(cat "$FAKE/stdin")" 'Authorization: Bearer pat-big'
person '{"trackers": {"example.atlassian.net": {"email": "a@b", "token_command": "true"}}}'
run status 2>/dev/null; check "a token_command that prints nothing → exit 1" "$?" 1
export HI_TEST_TOKEN=s3cret-token
person "$CRED"

body e401.json <<'EOF'
{"message":"Client must be authenticated"}
EOF
reset; route GET rest/api/2/myself 401 e401.json
run status 2>"$T/err"; check "401 → exit 2" "$?" 2
hasnt "the rejection never prints the token" "$(cat "$T/err")" s3cret
reset
run status 2>"$T/err"; check "an unknown route (HTTP 404) → exit 5" "$?" 5

team '{"tracker": {"kind": "jira", "base_url": "http://example.atlassian.net"}}'
reset; route GET rest/api/2/myself 200 myself.json
run status 2>"$T/err"; check "plain http → exit 4" "$?" 4
check "plain http: nothing is sent" "$([ -s "$FAKE/req" ] && echo sent || echo none)" none
person '{"trackers": {"example.atlassian.net": {"email": "a@b", "token_env": "HI_TEST_TOKEN", "allow_http": true}}}'
run status >/dev/null; check "plain http with allow_http" "$?" 0
team "$JIRA"; person "$CRED"

# A base_url that hides another host behind the credential's host never gets past the check.
for u in 'https://evil.example#@example.atlassian.net' 'https://evil.example?@example.atlassian.net' \
         'https://evil.example\@example.atlassian.net' 'https://user@example.atlassian.net'; do
  reset; route GET rest/api/2/myself 200 myself.json
  team "{\"tracker\": {\"kind\": \"jira\", \"base_url\": $(printf '%s' "$u" | jq -R .)}}"
  run status 2>/dev/null; check "base_url $u → exit 4" "$?" 4
  check "base_url $u: nothing is sent" "$([ -s "$FAKE/req" ] && echo sent || echo none)" none
done
team "$JIRA"

team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "statuses": {"Open": "started"}}}'
run status 2>"$T/err"; check "an unknown role in tracker.statuses → exit 4" "$?" 4
team "$JIRA"

body search.json <<'EOF'
{"issues":[
 {"key":"AB-1","fields":{"summary":"First","status":{"name":"To Do","statusCategory":{"key":"new"}},"updated":"2026-01-01T10:00:00.000+0000","created":"2026-01-01T09:00:00.000+0000","labels":["auto"]}},
 {"key":"AB-2","fields":{"summary":"Second","status":{"name":"In Review","statusCategory":{"key":"indeterminate"}},"updated":"2026-01-02T10:00:00.000+0000","labels":[]}},
 {"key":"AB-3","fields":{"summary":"Third","status":{"name":"Blocked","statusCategory":{"key":"indeterminate"}},"updated":"2026-01-03T10:00:00.000+0000"}},
 {"key":"AB-4","fields":{"summary":"Fourth","status":{"name":"reopened","statusCategory":{"key":"indeterminate"}},"updated":"2026-01-04T10:00:00.000+0000"}}
],"isLast":true}
EOF
reset; route POST rest/api/3/search/jql 200 search.json
out=$(run sections); check "sections: exit 0" "$?" 0
check "sections: one line per ticket" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 4
check "todo → later, not started" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-1") | "\(.group)|\(.next)|\(.role)"')" 'later|not started|todo'
check "in_review → others" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-2") | .group')" others
check "an unmapped status: role from its category" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-3") | "\(.role)|\(.group)"')" 'active|you'
check "status names match without case" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-4") | .role')" bounced
check "title, url, since" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-1") | "\(.title)|\(.url)|\(.since)"')" \
  'AB-1 · First — To Do|https://example.atlassian.net/browse/AB-1|2026-01-01T10:00:00.000+0000'
jql=$(head -1 "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -r '.jql' 2>/dev/null)
has "sections JQL: mine" "$jql" 'assignee = currentUser()'
has "sections JQL: the projects" "$jql" 'project in ("AB")'
has "sections JQL: not the done statuses" "$jql" 'status not in ("Done")'
check "sections without sprint or handed_off: one request" "$(wc -l <"$FAKE/req" | tr -d ' ')" 1
hasnt "sections without sprint: no sprint field asked" "$(cat "$FAKE/req")" customfield
check "sections without sprint: no sprint group" "$(printf '%s\n' "$out" | jq -r 'select(.group == "sprint") | .key')" ''

# tracker.sprint: the active sprint's todo tickets are group "sprint", the rest of todo stays
# "later" as the backlog. Both value shapes: Cloud's objects, the old Data Center string.
JIRA_SPRINT='{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "projects": ["AB"],
  "statuses": {"To Do": "todo", "In Progress": "active", "QA": "testing", "Blocked": "waiting", "Done": "done"},
  "sprint": "customfield_10020"}}'
body sprint.json <<'EOF'
{"issues":[
 {"key":"AB-10","fields":{"summary":"Planned","status":{"name":"To Do","statusCategory":{"key":"new"}},"updated":"2026-01-05T10:00:00.000+0000",
  "customfield_10020":[{"id":1,"name":"Sprint 1","state":"closed"},{"id":2,"name":"Sprint 2","state":"active"}]}},
 {"key":"AB-11","fields":{"summary":"Backlog","status":{"name":"To Do","statusCategory":{"key":"new"}},"updated":"2026-01-04T10:00:00.000+0000","customfield_10020":null}},
 {"key":"AB-12","fields":{"summary":"Next sprint","status":{"name":"To Do","statusCategory":{"key":"new"}},"updated":"2026-01-03T10:00:00.000+0000",
  "customfield_10020":[{"id":3,"name":"Sprint 3","state":"future"}]}},
 {"key":"AB-13","fields":{"summary":"Old site","status":{"name":"To Do","statusCategory":{"key":"new"}},"updated":"2026-01-02T10:00:00.000+0000",
  "customfield_10020":["com.atlassian.greenhopper.service.sprint.Sprint@1a2b[id=2,rapidViewId=1,state=ACTIVE,name=Sprint 2,startDate=2026-01-01]"]}},
 {"key":"AB-14","fields":{"summary":"Started","status":{"name":"In Progress","statusCategory":{"key":"indeterminate"}},"updated":"2026-01-01T10:00:00.000+0000",
  "customfield_10020":[{"id":2,"name":"Sprint 2","state":"active"}]}}
],"isLast":true}
EOF
team "$JIRA_SPRINT"; reset; route POST rest/api/3/search/jql 200 sprint.json
out=$(run sections); check "sprint: exit 0" "$?" 0
check "sprint: the active sprint's todo → sprint" "$(printf '%s\n' "$out" | jq -r 'select(.group == "sprint") | .key' | tr '\n' ' ')" 'AB-10 AB-13 '
check "sprint: no sprint or a future one → later, the backlog" "$(printf '%s\n' "$out" | jq -r 'select(.group == "later") | .key' | tr '\n' ' ')" 'AB-11 AB-12 '
check "sprint: next says sprint or backlog" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-10" or .key == "AB-11") | .next' | tr '\n' '|')" \
  'in the sprint, not started|in the backlog, not started|'
check "sprint: an active ticket stays you" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-14") | "\(.group)|\(.next)"')" 'you|in progress'
check "sprint: the field is asked for" "$(head -1 "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -c '.fields | index("customfield_10020") != null')" true
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "sprint": "Sprint"}}'
reset; run sections 2>"$T/err"; check "sprint: not a custom field id → exit 4" "$?" 4
check "sprint: a bad field sends nothing" "$([ -s "$FAKE/req" ] && echo sent || echo none)" none

# tracker.handed_off: the person's tickets in waiting/testing that someone else holds → others,
# from a second search. The developer field, then the last assignee before the hand-off.
body mine.json <<'EOF'
{"issues":[{"key":"AB-20","fields":{"summary":"Mine","status":{"name":"In Progress","statusCategory":{"key":"indeterminate"}},"updated":"2026-01-06T10:00:00.000+0000"}}],"isLast":true}
EOF
body handed.json <<'EOF'
{"issues":[
 {"key":"AB-21","fields":{"summary":"In QA","status":{"name":"QA","statusCategory":{"key":"indeterminate"}},"updated":"2026-01-07T10:00:00.000+0000",
  "assignee":{"accountId":"2","displayName":"Bob Tester"}},
  "changelog":{"histories":[
   {"created":"2026-01-02T10:00:00.000+0000","items":[{"field":"assignee","fieldId":"assignee","from":null,"to":"1"}]},
   {"created":"2026-01-07T10:00:00.000+0000","items":[{"field":"status","fieldId":"status","from":"3","to":"4"},{"field":"assignee","fieldId":"assignee","from":"1","to":"2"}]}]}},
 {"key":"AB-22","fields":{"summary":"Passed on","status":{"name":"Blocked","statusCategory":{"key":"indeterminate"}},"updated":"2026-01-06T10:00:00.000+0000",
  "assignee":{"accountId":"3","displayName":"Cy"}},
  "changelog":{"histories":[
   {"created":"2026-01-05T10:00:00.000+0000","items":[{"field":"assignee","fieldId":"assignee","from":"2","to":"3"}]},
   {"created":"2026-01-01T10:00:00.000+0000","items":[{"field":"assignee","fieldId":"assignee","from":"1","to":"2"}]}]}}
],"isLast":true}
EOF
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "projects": ["AB"],
  "statuses": {"To Do": "todo", "In Progress": "active", "QA": "testing", "Blocked": "waiting", "Done": "done"},
  "handed_off": {"field": "customfield_10050"}}}'
reset; route POST rest/api/3/search/jql 200 handed.json 'cf[10050]'; route POST rest/api/3/search/jql 200 mine.json
out=$(run sections); check "handed_off field: exit 0" "$?" 0
check "handed_off field: own tickets, then the handed ones" "$(printf '%s\n' "$out" | jq -r '"\(.key):\(.group)"' | tr '\n' ' ')" 'AB-20:you AB-21:others AB-22:others '
check "handed_off: next names who has it" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-21") | "\(.next)|\(.handed_to)"')" 'in testing, with Bob Tester|Bob Tester'
check "handed_off: own tickets carry no handed_to" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-20") | has("handed_to")')" false
jql=$(sed -n 2p "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -r '.jql')
has "handed_off JQL: the developer field" "$jql" 'cf[10050] = currentUser()'
has "handed_off JQL: someone else holds it" "$jql" '(assignee != currentUser() OR assignee is EMPTY)'
has "handed_off JQL: the waiting and testing statuses" "$jql" 'status in ("QA", "Blocked")'
has "handed_off JQL: the projects" "$jql" 'project in ("AB")'
hasnt "handed_off field: no changelog asked" "$(sed -n 2p "$FAKE/req")" changelog

team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net",
  "statuses": {"QA": "testing", "Blocked": "waiting"}, "handed_off": {"last_assignee": true}}}'
body me1.json <<'EOF'
{"accountId":"1","displayName":"Ada Lovelace"}
EOF
reset; route GET rest/api/2/myself 200 me1.json
route POST rest/api/3/search/jql 200 handed.json 'assignee was'; route POST rest/api/3/search/jql 200 mine.json
out=$(run sections); check "handed_off last_assignee: exit 0" "$?" 0
check "last_assignee: only where the person held it before the last change" "$(printf '%s\n' "$out" | jq -r 'select(.group == "others") | .key' | tr '\n' ' ')" 'AB-21 '
has "last_assignee: the changelog is asked for" "$(grep 'assignee was' "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -r .expand)" changelog

team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "statuses": {"QA": "active"}, "handed_off": {"last_assignee": true}}}'
reset; run sections 2>"$T/err"; check "handed_off with no waiting/testing status → exit 4" "$?" 4
has "handed_off with no waiting/testing status: says so" "$(cat "$T/err")" 'waiting or testing'
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "handed_off": {"field": "x", "last_assignee": true}}}'
reset; run sections 2>/dev/null; check "handed_off with both modes → exit 4" "$?" 4
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "statuses": {"QA": "testing"}, "handed_off": {"field": "Developer"}}}'
reset; run sections 2>/dev/null; check "handed_off field not customfield_N on Jira → exit 4" "$?" 4
team "$JIRA"
# A failing search is the section's error, never an empty section.
reset; route POST rest/api/3/search/jql 401 e401.json
run sections >/dev/null 2>&1; check "sections: a rejected search → exit 2" "$?" 2
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "statuses": {"QA": "testing"}, "handed_off": {"last_assignee": true}}}'
reset; route POST rest/api/3/search/jql 401 e401.json
run sections >/dev/null 2>&1; check "sections with handed_off: a rejected first search → exit 2" "$?" 2
team '{"tracker": {"kind": "youtrack", "base_url": "https://youtrack.example.com", "sprint": "Board X: {current sprint}"}}'
person '{"trackers": {"youtrack.example.com": {"token_env": "HI_TEST_TOKEN"}}}'
body ytok.json <<'EOF'
[]
EOF
reset; route GET api/issues 401 e401.json 'current sprint'; route GET api/issues 200 ytok.json
run sections >/dev/null 2>&1; check "youtrack: a rejected sprint search → exit 2" "$?" 2
person "$CRED"; team "$JIRA"

# Data Center has no search/jql: the v2 search, paged by startAt.
body search2.json <<'EOF'
{"startAt":0,"total":1,"issues":[{"key":"AB-9","fields":{"summary":"Old","status":{"name":"In Progress","statusCategory":{"key":"indeterminate"}}}}]}
EOF
body e404.json <<'EOF'
{"errorMessages":["Not found"]}
EOF
reset; route POST rest/api/3/search/jql 404 e404.json; route POST rest/api/2/search 200 search2.json
out=$(run sections); check "v2 search when search/jql is missing" "$(printf '%s' "$out" | jq -r .key)" AB-9

reset; route POST rest/api/3/search/jql 200 search.json
out=$(run candidates auto); check "candidates: exit 0" "$?" 0
check "candidates: role todo only" "$(printf '%s\n' "$out" | jq -r .key | tr '\n' ' ')" 'AB-1 '
check "candidates: the autostart shape" "$(printf '%s\n' "$out" | jq -c 'keys')" '["created","key","title","url"]'
jql=$(head -1 "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -r '.jql')
has "candidates JQL: the label" "$jql" 'labels = "auto"'
has "candidates JQL: the todo statuses" "$jql" 'status in ("To Do")'
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "query": "sprint in openSprints()"}}'
reset; route POST rest/api/3/search/jql 200 search.json
run candidates 'it"s' >/dev/null
jql=$(head -1 "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -r '.jql')
has "a quote in a label is escaped" "$jql" 'labels = "it\"s"'
has "no todo statuses: the To Do category" "$jql" 'statusCategory = "To Do"'
has "tracker.query is ANDed in" "$jql" '(sprint in openSprints())'
team "$JIRA"

body issue.json <<'EOF'
{"key":"AB-1","fields":{"summary":"First","status":{"name":"To Do","statusCategory":{"key":"new"}},"labels":["auto"],
 "assignee":{"displayName":"Ada Lovelace"},"description":"Do the thing.",
 "comment":{"comments":[{"author":{"displayName":"Bob"},"created":"2026-01-02T00:00:00.000+0000","body":"Please hurry."}]}}}
EOF
reset; route GET rest/api/2/issue/AB-1 200 issue.json
out=$(run read AB-1); check "read: exit 0" "$?" 0
check "read: normalized" "$(printf '%s' "$out" | jq -r '"\(.key)|\(.role)|\(.assignee)|\(.description)|\(.comments[0].author): \(.comments[0].body)"')" \
  'AB-1|todo|Ada Lovelace|Do the thing.|Bob: Please hurry.'
check "read: no issue type on the ticket → null" "$(printf '%s' "$out" | jq -c .type)" null
jq '.fields.issuetype = {name: "Task"}' "$FAKE/issue.json" >"$FAKE/issuetyped.json"
reset; route GET rest/api/2/issue/AB-1 200 issuetyped.json
check "read: the issue type" "$(run read AB-1 | jq -r .type)" Task
has "read: asks for the issue type" "$(cat "$FAKE/req")" issuetype
run read 'AB-1;rm' 2>/dev/null; check "read: a bad key → exit 3" "$?" 3
# mine: the assignee is the credential's own user, by account id, never by display name (highness#323)
body issuemine.json <<'EOF'
{"key":"AB-1","fields":{"summary":"First","status":{"name":"In Progress","statusCategory":{"key":"indeterminate"}},"labels":[],
 "assignee":{"accountId":"acc-ada","displayName":"Ada Lovelace"},"description":"","comment":{"comments":[]}}}
EOF
body issueunassigned.json <<'EOF'
{"key":"AB-1","fields":{"summary":"First","status":{"name":"To Do","statusCategory":{"key":"new"}},"labels":[],
 "assignee":null,"description":"","comment":{"comments":[]}}}
EOF
body myself-ada.json <<'EOF'
{"accountId":"acc-ada","displayName":"Ada Lovelace"}
EOF
body myself-bob.json <<'EOF'
{"accountId":"acc-bob","displayName":"Ada Lovelace"}
EOF
reset; route GET rest/api/2/issue/AB-1 200 issuemine.json; route GET rest/api/2/myself 200 myself-ada.json
check "read: mine when the assignee is the credential's user" "$(run read AB-1 | jq -r .mine)" true
reset; route GET rest/api/2/issue/AB-1 200 issuemine.json; route GET rest/api/2/myself 200 myself-bob.json
check "read: not mine for another account with the same display name" "$(run read AB-1 | jq -r .mine)" false
reset; route GET rest/api/2/issue/AB-1 200 issuemine.json; route GET rest/api/2/myself 500 myself-ada.json
check "read: mine unknown when myself fails" "$(run read AB-1 | jq -r .mine)" null
reset; route GET rest/api/2/issue/AB-1 200 issueunassigned.json
check "read: unassigned → not mine, no myself call" "$(run read AB-1 | jq -r .mine)|$(grep -c myself "$FAKE/req")" 'false|0'

body trans.json <<'EOF'
{"transitions":[
 {"id":"11","name":"Start","to":{"name":"In Progress","statusCategory":{"key":"indeterminate"}}},
 {"id":"21","name":"Send to review","to":{"name":"In Review","statusCategory":{"key":"indeterminate"}}},
 {"id":"31","name":"Close","to":{"name":"Done","statusCategory":{"key":"done"}},
  "fields":{"resolution":{"required":true,"name":"Resolution"},"customfield_9":{"required":true,"hasDefaultValue":true}}},
 {"id":"41","name":"Ship","to":{"name":"Shipped","statusCategory":{"key":"done"}},
  "fields":{"customfield_7":{"required":true,"name":"Release"}}}]}
EOF
body empty.json <<'EOF'
{}
EOF
reset; route GET 'issue/AB-1?' 200 issue.json; route GET transitions 200 trans.json; route POST transitions 204 empty.json
out=$(run move AB-1 in_review); check "move: exit 0" "$?" 0
check "move: says from and to" "$out" 'AB-1: To Do → In Review'
check "move: the transition into a status of that role" "$(grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -c .)" '{"transition":{"id":"21"}}'
reset; route GET 'issue/AB-1?' 200 issue.json; route GET transitions 200 trans.json; route POST transitions 204 empty.json
run move AB-1 done >/dev/null
check "move: the role's fields go with it" "$(grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -c .)" \
  '{"transition":{"id":"31"},"fields":{"resolution":{"name":"Fixed"}}}'
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "transitions": {"done": "Ship"}}}'
reset; route GET 'issue/AB-1?' 200 issue.json; route GET transitions 200 trans.json; route POST transitions 204 empty.json
run move AB-1 done 2>"$T/err"; check "move: a required field not configured → exit 5" "$?" 5
has "move: names the missing field" "$(cat "$T/err")" 'customfield_7 (Release)'
check "move: nothing is posted" "$(grep -c '^POST' "$FAKE/req")" 0
team "$JIRA"
reset; route GET 'issue/AB-1?' 200 issue.json; route GET transitions 200 trans.json
run move AB-1 testing 2>"$T/err"; check "move: no transition to the role → exit 5" "$?" 5
has "move: lists the transitions there are" "$(cat "$T/err")" 'Send to review → In Review'
reset; route GET 'issue/AB-1?' 200 issue.json
out=$(run move AB-1 todo); check "move: already in the role does nothing" "$out" 'AB-1: already todo (To Do)'
run move AB-1 shipped 2>/dev/null; check "move: an unknown role → exit 3" "$?" 3

# A status in the done category that tracker.statuses leaves out is not done once statuses names a
# done status; with no statuses, two done-category targets are refused, not guessed.
body trans-rej.json <<'EOF'
{"transitions":[
 {"id":"51","name":"To Do","to":{"name":"To Do","statusCategory":{"key":"new"}}},
 {"id":"52","name":"Rejected","to":{"name":"Rejected","statusCategory":{"key":"done"}}},
 {"id":"53","name":"merged to develop","to":{"name":"Done","statusCategory":{"key":"done"}}}]}
EOF
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "statuses": {"Done": "done"}}}'
reset; route GET 'issue/AB-1?' 200 issue.json; route GET transitions 200 trans-rej.json; route POST transitions 204 empty.json
out=$(run move AB-1 done); check "move done: statuses names Done → the Done transition, not Rejected" "$out" 'AB-1: To Do → Done'
check "move done: posts Done's transition" "$(grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -c .)" '{"transition":{"id":"53"}}'
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net"}}'
reset; route GET 'issue/AB-1?' 200 issue.json; route GET transitions 200 trans-rej.json; route POST transitions 204 empty.json
run move AB-1 done 2>"$T/err"; check "move done: two done-category targets, no statuses → exit 5" "$?" 5
has "move done: names Rejected" "$(cat "$T/err")" 'Rejected → Rejected'
has "move done: names Done" "$(cat "$T/err")" 'merged to develop → Done'
has "move done: asks for tracker.transitions.done" "$(cat "$T/err")" 'tracker.transitions.done'
has "move done: or for tracker.statuses" "$(cat "$T/err")" 'name the done status in tracker.statuses'
check "move done: ambiguous → nothing is posted" "$(grep -c '^POST' "$FAKE/req")" 0
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "transitions": {"done": "merged to develop"}}}'
reset; route GET 'issue/AB-1?' 200 issue.json; route GET transitions 200 trans-rej.json; route POST transitions 204 empty.json
run move AB-1 done >/dev/null
check "move done: tracker.transitions.done settles it" "$(grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -c .)" '{"transition":{"id":"53"}}'
body issue-rej.json <<'EOF'
{"key":"AB-1","fields":{"summary":"First","status":{"name":"Rejected","statusCategory":{"key":"done"}}}}
EOF
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net", "statuses": {"Done": "done"}}}'
reset; route GET 'issue/AB-1?' 200 issue-rej.json; route GET transitions 200 trans-rej.json; route POST transitions 204 empty.json
out=$(run move AB-1 done); check "move done: an unmapped Rejected is not already done" "$out" 'AB-1: Rejected → Done'
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net"}}'
reset; route GET 'issue/AB-1?' 200 issue-rej.json
out=$(run move AB-1 done); check "move done: with no statuses, a done-category status is already done" "$out" 'AB-1: already done (Rejected)'
team "$JIRA"

reset; route POST 'issue/AB-1/comment' 201 empty.json
out=$(printf '(agent) Done in abc123.' | run comment AB-1); check "comment: exit 0" "$?" 0
check "comment: the body" "$(grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //' | jq -r .body)" '(agent) Done in abc123.'
printf '' | run comment AB-1 2>/dev/null; check "comment: an empty body → exit 3" "$?" 3

# ---------------------------------------------------------------- youtrack
YT='{"tracker": {"kind": "youtrack", "base_url": "https://youtrack.example.com", "projects": ["AB", "Big Project"],
  "statuses": {"Open": "todo", "In Progress": "active", "In Review": "in_review", "Fixed": "done"}}}'
team "$YT"; person '{"trackers": {"youtrack.example.com": {"token_env": "HI_TEST_TOKEN"}}}'
body ytme.json <<'EOF'
{"login":"ada","fullName":"Ada Lovelace"}
EOF
reset; route GET api/users/me 200 ytme.json
out=$(run status); check "youtrack status" "$out" 'youtrack https://youtrack.example.com as Ada Lovelace'
has "youtrack: bearer by default" "$(cat "$FAKE/stdin")" 'Authorization: Bearer s3cret-token'

body ytissues.json <<'EOF'
[{"idReadable":"AB-5","summary":"Five","created":1767225600000,"updated":1767312000000,"resolved":null,"tags":[{"name":"auto"}],
  "customFields":[{"name":"State","value":{"name":"Open"}},{"name":"Assignee","value":{"login":"ada","fullName":"Ada Lovelace"}}]},
 {"idReadable":"AB-6","summary":"Six","created":1767225600000,"updated":1767312000000,"resolved":null,"tags":[],
  "customFields":[{"name":"State","value":{"name":"In Review"}}]},
 {"idReadable":"AB-7","summary":"Seven","created":1767225600000,"updated":1767312000000,"resolved":1767312000000,"tags":[],
  "customFields":[{"name":"State","value":{"name":"Won't fix"}}]}]
EOF
reset; route GET api/issues 200 ytissues.json
out=$(run sections); check "youtrack sections: exit 0" "$?" 0
check "youtrack: resolved and unmapped → done, left out" "$(printf '%s\n' "$out" | jq -r .key | tr '\n' ' ')" 'AB-5 AB-6 '
check "youtrack: role, url, since in ISO" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-5") | "\(.role)|\(.url)|\(.since)"')" \
  'todo|https://youtrack.example.com/issue/AB-5|2026-01-02T00:00:00Z'
has "youtrack sections query" "$(cat "$FAKE/req")" 'query=for: me #Unresolved project: AB, {Big Project}'
check "youtrack sections without sprint: one request" "$(wc -l <"$FAKE/req" | tr -d ' ')" 1

body ytsprint.json <<'EOF'
[{"idReadable":"AB-5","summary":"Five","customFields":[{"name":"State","value":{"name":"Open"}}]}]
EOF
body ythanded.json <<'EOF'
[{"idReadable":"AB-8","summary":"Eight","updated":1767312000000,"resolved":null,
  "customFields":[{"name":"State","value":{"name":"Testing"}},{"name":"Assignee","value":{"login":"bob","fullName":"Bob Tester"}}]}]
EOF
body ytmine2.json <<'EOF'
[{"idReadable":"AB-5","summary":"Five","updated":1767312000000,"resolved":null,"customFields":[{"name":"State","value":{"name":"Open"}}]},
 {"idReadable":"AB-9","summary":"Nine","updated":1767312000000,"resolved":null,"customFields":[{"name":"State","value":{"name":"Open"}}]}]
EOF
team '{"tracker": {"kind": "youtrack", "base_url": "https://youtrack.example.com", "projects": ["AB"],
  "statuses": {"Open": "todo", "Testing": "testing", "Fixed": "done"},
  "sprint": "Board {Team board}: {current sprint}", "handed_off": {"field": "Developer"}}}'
reset; route GET api/issues 200 ytsprint.json 'current sprint'; route GET api/issues 200 ythanded.json 'Developer: me'
route GET api/issues 200 ytmine2.json
out=$(run sections); check "youtrack sprint and handed_off: exit 0" "$?" 0
check "youtrack: groups" "$(printf '%s\n' "$out" | jq -r '"\(.key):\(.group)"' | tr '\n' ' ')" 'AB-5:sprint AB-9:later AB-8:others '
check "youtrack handed_off: with whom" "$(printf '%s\n' "$out" | jq -r 'select(.key == "AB-8") | .next')" 'in testing, with Bob Tester'
has "youtrack sprint query: the person's, ANDed with the clause" "$(cat "$FAKE/req")" 'query=for: me #Unresolved project: AB (Board {Team board}: {current sprint})'
has "youtrack handed_off query" "$(cat "$FAKE/req")" 'query=Developer: me Assignee: -me #Unresolved State: Testing project: AB'
team '{"tracker": {"kind": "youtrack", "base_url": "https://youtrack.example.com", "statuses": {"Testing": "testing"}, "handed_off": {"last_assignee": true}}}'
reset; run sections 2>"$T/err"; check "youtrack last_assignee → exit 4" "$?" 4
has "youtrack last_assignee: says Jira only" "$(cat "$T/err")" 'Jira only'
team "$YT"
reset; route GET api/issues 200 ytissues.json
out=$(run candidates auto); check "youtrack candidates" "$(printf '%s\n' "$out" | jq -r .key | tr '\n' ' ')" 'AB-5 '
has "youtrack candidates query" "$(cat "$FAKE/req")" 'query=tag: auto State: Open project: AB, {Big Project}'
team '{"tracker": {"kind": "youtrack", "base_url": "https://youtrack.example.com"}}'
run candidates auto 2>/dev/null; check "youtrack candidates with no todo state → exit 4" "$?" 4
team "$YT"

body ytissue.json <<'EOF'
{"idReadable":"AB-5","summary":"Five","resolved":null,"customFields":[{"name":"State","value":{"name":"Open"}},{"name":"Assignee","value":{"login":"ada","fullName":"Ada Lovelace"}}],
 "description":"Body.","comments":[{"text":"Hi.","created":1767312000000,"author":{"login":"bob","fullName":"Bob"}}]}
EOF
reset; route GET api/issues/AB-5 200 ytissue.json
out=$(run read AB-5)
check "youtrack read" "$(printf '%s' "$out" | jq -r '"\(.role)|\(.assignee)|\(.description)|\(.comments[0].author)|\(.comments[0].created)"')" \
  'todo|Ada Lovelace|Body.|Bob|2026-01-02T00:00:00Z'
check "youtrack read: no Type field → null" "$(run read AB-5 | jq -c .type)" null
jq '.customFields += [{name: "Type", value: {name: "Bug"}}]' "$FAKE/ytissue.json" >"$FAKE/yttyped.json"
reset; route GET api/issues/AB-5 200 yttyped.json
check "youtrack read: the Type field" "$(run read AB-5 | jq -r .type)" Bug
body ytme-bob.json <<'EOF'
{"login":"bob","fullName":"Ada Lovelace"}
EOF
reset; route GET api/issues/AB-5 200 ytissue.json; route GET api/users/me 200 ytme.json
check "youtrack read: mine by login" "$(run read AB-5 | jq -r .mine)" true
reset; route GET api/issues/AB-5 200 ytissue.json; route GET api/users/me 200 ytme-bob.json
check "youtrack read: another login is not mine" "$(run read AB-5 | jq -r .mine)" false
reset; route GET api/issues/AB-5 200 ytissue.json; route GET api/users/me 500 ytme.json
check "youtrack read: mine unknown when users/me fails" "$(run read AB-5 | jq -r .mine)" null
reset; route GET api/issues/AB-5 200 ytissue.json; route POST api/commands 200 empty.json
out=$(run move AB-5 in_review); check "youtrack move: exit 0" "$?" 0
check "youtrack move: a state command" "$(grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //; s/ *$//' | jq -c .)" \
  '{"query":"State {In Review}","issues":[{"idReadable":"AB-5"}]}'
reset; route POST api/issues/AB-5/comments 200 empty.json
printf 'Hello' | run comment AB-5 >/dev/null
check "youtrack comment" "$(grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //; s/ *$//' | jq -c .)" '{"text":"Hello"}'
reset; route GET api/issues 200 ytmine2.json
check "youtrack search: --not by key" "$(run search --not AB-9 'late: #fee' | jq -r '"\(.key)|\(.title)"')" 'AB-5|Five'
has "youtrack search: words only, in the team's projects" "$(cat "$FAKE/req")" 'query=project: AB, {Big Project} late fee sort by: updated desc'

# ---------------------------------------------------------------- jira search (highness#535)
# Words only, and what --not names is left out by the script, never by its reader.
team "$JIRA"; person "$CRED"
body jsearch.json <<'EOF'
{"issues":[{"key":"AB-1","fields":{"summary":"One","status":{"name":"Done"},"updated":"u"}},
 {"key":"AB-12","fields":{"summary":"Twelve","status":{"name":"To Do"},"updated":"u"}}]}
EOF
reset; route POST rest/api/3/search/jql 200 jsearch.json
out=$(run search --not ab-1 'late "fee" -x'); check "jira search: exit 0" "$?" 0
check "jira search: --not leaves out that ticket, not one its key starts" "$(printf '%s\n' "$out" | jq -r '"\(.key)|\(.status)"')" 'AB-12|To Do'
check "jira search: words only, in the team's projects" "$(sed 's/^POST [^ ]* //; s/ *$//' "$FAKE/req" | jq -r .jql)" \
  'project in ("AB") AND text ~ "late fee x" ORDER BY updated DESC'
run search --not AB-1 2>/dev/null; check "search with no words → exit 3" "$?" 3
reset; route POST rest/api/3/search/jql 401 jsearch.json
run search late >/dev/null 2>&1; check "search: a rejected credential → exit 2" "$?" 2

# ---------------------------------------------------------------- github
# Fake gh: logs its argv; answers from $FAKE/gh-<first two args>.json.
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/gh"
case "$1 $2" in
  "issue list") cat "$FAKE/gh-list.json" ;;
  "issue view") cat "$FAKE/gh-view.json" ;;
  "api user") echo ada ;;
  "api -X") cat "$FAKE/gh-search.json" ;;
  "api repos/acme/widgets/issues/3") [ -f "$FAKE/gh-type" ] && cat "$FAKE/gh-type" || exit 1 ;;
  "repo view") echo '{"name":"widgets"}' ;;
  "issue comment") cat >"$FAKE/gh-comment"; echo https://github.com/acme/widgets/issues/3#c1 ;;
  "issue edit") [ ! -f "$FAKE/no-board" ] || { echo "'Plans' not found" >&2; exit 1; } ;;
  "issue close"|"issue reopen") : ;;
  "issue create") cat >"$FAKE/gh-body"; case "$*" in *gone*) echo "could not add label: 'gone' not found" >&2; exit 1 ;; esac
    echo 'a notice' >&2; echo https://github.com/acme/widgets/issues/12 ;;
  *) echo "unknown: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh"
team '{"tracker": {"kind": "github", "statuses": {"in-progress": "active", "in-review": "in_review", "needs-decision": "waiting"}}}'
person '{}'
cat >"$FAKE/gh-list.json" <<'EOF'
[{"number":3,"title":"Three","url":"https://github.com/acme/widgets/issues/3","state":"OPEN","labels":[{"name":"bug"},{"name":"In-Progress"}],"updatedAt":"2026-01-03T00:00:00Z","createdAt":"2026-01-01T00:00:00Z"},
 {"number":4,"title":"Four","url":"https://github.com/acme/widgets/issues/4","state":"OPEN","labels":[{"name":"auto"}],"updatedAt":"2026-01-04T00:00:00Z","createdAt":"2026-01-02T00:00:00Z"}]
EOF
rm -f "$FAKE/gh"
out=$(run sections); check "github sections: exit 0" "$?" 0
check "github: the key is <repo>-<n>" "$(printf '%s\n' "$out" | jq -r .key | tr '\n' ' ')" 'widgets-3 widgets-4 '
check "github: a role label sets the role" "$(printf '%s\n' "$out" | jq -r 'select(.key == "widgets-3") | "\(.role)|\(.status)"')" 'active|In-Progress'
check "github: no role label → todo" "$(printf '%s\n' "$out" | jq -r 'select(.key == "widgets-4") | .role')" todo
has "github sections: mine, in the origin's repo" "$(cat "$FAKE/gh")" 'issue list -R acme/widgets --assignee @me --state open'
hasnt "github sections without sprint: no milestone asked" "$(cat "$FAKE/gh")" milestone
check "github without sprint: todo is later" "$(printf '%s\n' "$out" | jq -r 'select(.key == "widgets-4") | "\(.group)|\(.next)"')" 'later|not started'
cp "$FAKE/gh-list.json" "$FAKE/gh-list.keep"
cat >"$FAKE/gh-list.json" <<'EOF'
[{"number":5,"title":"Five","url":"https://github.com/acme/widgets/issues/5","state":"OPEN","labels":[],"milestone":{"number":1,"title":"Sprint 7","dueOn":null},"updatedAt":"2026-01-05T00:00:00Z"},
 {"number":6,"title":"Six","url":"https://github.com/acme/widgets/issues/6","state":"OPEN","labels":[],"milestone":{"number":2,"title":"Later","dueOn":null},"updatedAt":"2026-01-05T00:00:00Z"},
 {"number":7,"title":"Seven","url":"https://github.com/acme/widgets/issues/7","state":"OPEN","labels":[],"milestone":null,"updatedAt":"2026-01-05T00:00:00Z"}]
EOF
team '{"tracker": {"kind": "github", "sprint": "Sprint 7"}}'
rm -f "$FAKE/gh"; out=$(run sections); check "github sprint: exit 0" "$?" 0
check "github sprint: by milestone title" "$(printf '%s\n' "$out" | jq -r '"\(.key):\(.group)"' | tr '\n' ' ')" 'widgets-5:sprint widgets-6:later widgets-7:later '
has "github sprint: the milestone is asked for" "$(cat "$FAKE/gh")" milestone
team '{"tracker": {"kind": "github", "sprint": "*"}}'
out=$(run sections)
check "github sprint *: any milestone" "$(printf '%s\n' "$out" | jq -r 'select(.group == "sprint") | .key' | tr '\n' ' ')" 'widgets-5 widgets-6 '
team '{"tracker": {"kind": "github", "handed_off": {"field": "x"}}}'
run sections 2>/dev/null; check "github handed_off → exit 4" "$?" 4
mv "$FAKE/gh-list.keep" "$FAKE/gh-list.json"
team '{"tracker": {"kind": "github", "statuses": {"in-progress": "active", "in-review": "in_review", "needs-decision": "waiting"}}}'
out=$(run candidates auto); check "github candidates" "$(printf '%s\n' "$out" | jq -r .key | tr '\n' ' ')" 'widgets-4 '
run read other-3 2>/dev/null; check "github read: another repo's key → exit 3" "$?" 3
cat >"$FAKE/gh-view.json" <<'EOF'
{"number":3,"title":"Three","url":"https://github.com/acme/widgets/issues/3","state":"OPEN","labels":[{"name":"in-progress"}],"body":"Text.","assignees":[{"login":"ada"}],"comments":[{"author":{"login":"bob"},"createdAt":"2026-01-05T00:00:00Z","body":"Ok."}]}
EOF
out=$(run read widgets-3)
check "github read" "$(printf '%s' "$out" | jq -r '"\(.role)|\(.assignee)|\(.description)|\(.comments[0].author)"')" 'active|ada|Text.|bob'
check "github read: no issue type (gh api fails) → null" "$(printf '%s' "$out" | jq -c .type)" null
echo Feature >"$FAKE/gh-type"
check "github read: the issue type" "$(run read widgets-3 | jq -r .type)" Feature
rm -f "$FAKE/gh-type"
check "github read: mine when gh's login is an assignee" "$(printf '%s' "$out" | jq -r .mine)" true
sed 's/"login":"ada"}\]/"login":"carol"}]/' "$FAKE/gh-view.json" >"$FAKE/gh-view.tmp" && mv "$FAKE/gh-view.tmp" "$FAKE/gh-view.json"
check "github read: another assignee is not mine" "$(run read widgets-3 | jq -r .mine)" false
sed 's/"assignees":\[{"login":"carol"}\]/"assignees":[]/' "$FAKE/gh-view.json" >"$FAKE/gh-view.tmp" && mv "$FAKE/gh-view.tmp" "$FAKE/gh-view.json"
rm -f "$FAKE/gh"
check "github read: unassigned is not mine, no login asked" "$(run read widgets-3 | jq -r .mine)|$(grep -c 'api user' "$FAKE/gh")" 'false|0'
rm -f "$FAKE/gh"
out=$(run move widgets-3 in_review); check "github move: exit 0" "$?" 0
has "github move: swaps the role labels" "$(cat "$FAKE/gh")" 'issue edit 3 -R acme/widgets --add-label in-review --remove-label in-progress'
rm -f "$FAKE/gh"; run move widgets-3 done >/dev/null
has "github move to done: closes" "$(cat "$FAKE/gh")" 'issue close 3 -R acme/widgets'
run move widgets-3 testing 2>/dev/null; check "github move: a role with no label → exit 4" "$?" 4
printf 'Note.' | run comment widgets-3 >/dev/null
check "github comment: the body on stdin" "$(cat "$FAKE/gh-comment")" 'Note.'
cat >"$FAKE/gh-search.json" <<'EOF'
{"items":[{"number":3,"title":"Three","state":"open","html_url":"https://github.com/acme/widgets/issues/3","updated_at":"u","body":"a\n b"},
 {"number":8,"title":"Eight","state":"closed","html_url":"https://github.com/acme/widgets/pull/8","updated_at":"u","body":null,"pull_request":{"merged_at":"2026-01-01"}},
 {"number":9,"title":"Nine","state":"open","draft":true,"html_url":"https://github.com/acme/widgets/pull/9","updated_at":"u","body":"","pull_request":{"merged_at":null}},
 {"number":33,"title":"Thirty","state":"open","html_url":"https://github.com/acme/widgets/issues/33","updated_at":"u","body":""}]}
EOF
found() { jq -r '"\(.key):\(.kind):\(.status)"' | tr '\n' ' '; }
rm -f "$FAKE/gh"
check "github search: pull requests too, with their state" "$(run search 'late fees' | found)" \
  'widgets-3:issue:open widgets-8:pr:merged widgets-9:pr:draft widgets-33:issue:open '
has "github search: this repo only" "$(cat "$FAKE/gh")" 'q=repo:acme/widgets late fees'
check "github search: --not by key, number and URL" \
  "$(run search --not widgets-3 --not '#8' --not https://github.com/acme/widgets/pull/9 late | found)" 'widgets-33:issue:open '
check "github search: several keys after one --not are all left out" \
  "$(run search --not widgets-3 8 '#9' late | found)" 'widgets-33:issue:open '
rm -f "$FAKE/gh"
out=$(run search '--not widgets-3 --not 8' late 2>/dev/null); check "search: options glued into one word → exit 3, nothing shown" "$?|$out" '3|'
out=$(run search late --not 3 2>/dev/null); check "search: --not after the words → exit 3, nothing shown" "$?|$out" '3|'
check "search: a refused call asks nothing" "$([ -e "$FAKE/gh" ] && echo asked || echo none)" none
check "github search --or: each part asked, a ticket printed once" "$(run search --not 3 late fees --or overdue | found)" \
  'widgets-8:pr:merged widgets-9:pr:draft widgets-33:issue:open '
check "github search --or: one query a part" "$(grep -o 'q=repo.* -f' "$FAKE/gh" | sort | tr '\n' ' ')" \
  'q=repo:acme/widgets late fees -f q=repo:acme/widgets overdue -f '
mv "$FAKE/gh-search.json" "$FAKE/gh-search.keep"
run search late >/dev/null 2>&1; check "github search: gh fails → exit 5, never an empty answer" "$?" 5
mv "$FAKE/gh-search.keep" "$FAKE/gh-search.json"
rm -f "$FAKE/gh"; run search 'repo:evil/x is:open' >/dev/null
has "github search: query syntax in the words is dropped" "$(cat "$FAKE/gh")" 'q=repo:acme/widgets repo evil x is open'
team '{}'
check "search: no kind, an origin on github.com" "$(run search --not 3 late | found)" 'widgets-8:pr:merged widgets-9:pr:draft widgets-33:issue:open '
rm -f "$FAKE/gh"; run --github acme/other search late >/dev/null
has "search --github: that repo" "$(cat "$FAKE/gh")" 'q=repo:acme/other late'

# ---------------------------------------------------------------- github create (highness#597)
file() { printf '%s\n' "${BODY-Broken.}" | run "$@" 2>"$T/err"; }   # create, with a body
team '{"tracker": {"kind": "github"}}'; rm -f "$FAKE/gh"
check "github create: the key and the url" "$(file create --label bug --label 'two words' --board Plans 'Fix  it')" 'widgets-12 https://github.com/acme/widgets/issues/12'
check "github create: the issue with its labels is one call, the board the next" "$(cat "$FAKE/gh")" \
  "$(printf 'issue create -R acme/widgets --title Fix it --body-file - --label bug --label two words\nissue edit 12 -R acme/widgets --add-project Plans')"
check "github create: the body" "$(cat "$FAKE/gh-body")" Broken.
touch "$FAKE/no-board"
check "github create: a board that fails does not lose the ticket" "$(file create --board Plans T; echo "$?")" "$(printf 'widgets-12 https://github.com/acme/widgets/issues/12\n0')"
has "github create: and is said" "$(cat "$T/err")" "not on the board Plans: 'Plans' not found"
rm -f "$FAKE/no-board" "$FAKE/gh"
file create --label gone --board Plans T; check "github create: a label it does not have → exit 5" "$?" 5
has "github create: in gh's words" "$(cat "$T/err")" "could not add label: 'gone' not found"
check "github create: nothing is done after a refusal" "$(grep -c . "$FAKE/gh")" 1
rm -f "$FAKE/gh"
BODY='' file create T; check "create: no body → exit 3" "$?" 3
file create ' '; check "create: an empty title → exit 3" "$?" 3
file create --project AB T; check "github create: --project → exit 3" "$?" 3
file create T --label bug; check "create: an option after the title → exit 3" "$?" 3
check "create: a refused call asks nothing" "$([ -e "$FAKE/gh" ] && echo asked || echo none)" none
team '{}'; check "create: no kind, an origin on github.com" "$(file create T)" 'widgets-12 https://github.com/acme/widgets/issues/12'
rm -f "$FAKE/gh"; file --github acme/other create T >/dev/null
has "create --github: that repo" "$(cat "$FAKE/gh")" 'issue create -R acme/other'

# ---------------------------------------------------------------- jira and youtrack create
sent() { grep '^POST' "$FAKE/req" | sed 's/^POST [^ ]* //; s/ *$//' | jq -cS .; }
posts() { grep -c '^POST' "$FAKE/req" 2>/dev/null; }
team "$JIRA"; person "$CRED"
echo '{"id":"10000","key":"AB-24","self":"https://example.atlassian.net/rest/api/2/issue/10000"}' | body made.json
reset; route POST rest/api/2/issue 201 made.json
check "jira create: the key and the url" "$(file create --label bug 'Fix "it"')" 'AB-24 https://example.atlassian.net/browse/AB-24'
check "jira create: one call, in the only project, a Task" "$(sent)" \
  '{"fields":{"description":"Broken.","issuetype":{"name":"Task"},"labels":["bug"],"project":{"key":"AB"},"summary":"Fix \"it\""}}'
team "$(printf '%s' "$JIRA" | jq -c '.tracker.projects = ["AB", "CD"] | .tracker.create = {type: "Bug", fields: {customfield_7: {value: "x"}, labels: ["agent"]}}')"
reset; route POST rest/api/2/issue 201 made.json
file create T; check "jira create: several projects, none named → exit 4" "$?" 4
has "jira create: they are named" "$(cat "$T/err")" 'AB, CD'
check "jira create: and nothing is sent" "$([ -e "$FAKE/req" ] && echo sent || echo none)" none
file create --project CD --label bug T >/dev/null
check "jira create: --project, and the type and fields of tracker.create" "$(sent)" \
  '{"fields":{"customfield_7":{"value":"x"},"description":"Broken.","issuetype":{"name":"Bug"},"labels":["agent","bug"],"project":{"key":"CD"},"summary":"T"}}'
team "$(printf '%s' "$JIRA" | jq -c '.tracker.create = {fields: []}')"
file create T; check "jira create: fields of a wrong shape → exit 4" "$?" 4
team "$JIRA"
echo '{"errorMessages":["Field '"'priority'"' is required"],"errors":{"customfield_7":"Team is required.","components":"Component/s is required."}}' | body required.json
reset; route POST rest/api/2/issue 400 required.json
file create T; check "jira create: a tracker that wants more fields → exit 5" "$?" 5
has "jira create: each one, in Jira's words" "$(cat "$T/err")" "Field 'priority' is required; customfield_7: Team is required.; components: Component/s is required."
printf '' | body nothing.json; reset; route POST rest/api/2/issue '' nothing.json
file create T; check "jira create: no answer → exit 5" "$?" 5
has "jira create: which is not a no" "$(cat "$T/err")" 'the ticket may be there all the same'
reset; route POST rest/api/2/issue 502 nothing.json
file create T; has "jira create: nor is a gateway's error" "$(cat "$T/err")" 'the ticket may be there all the same'
team "$(printf '%s' "$JIRA" | jq -c '.tracker.create = {project: "ZZ"}')"
jq -nc '{issues: [range(30) | {key: "ZZ-\(.)", fields: {summary: "T", status: {name: "Done"}}}]}' | body many.json
reset; route POST rest/api/3/search/jql 200 many.json
check "jira search --filed: every match, where create files" "$(run search --filed late | grep -c .)|$(sent | jq -r .jql)" '30|project in ("ZZ") AND text ~ "late" ORDER BY updated DESC'
check "jira search: at most 15" "$(run search late | grep -c .)" 15
team "$JIRA"; mkdir -p "$T/plain"
reset; route POST rest/api/2/issue 201 made.json
check "a second --root wins" "$(cd / && printf x | bash "$TR" --root "$T/plain" --root "$T/root" create T)" 'AB-24 https://example.atlassian.net/browse/AB-24'
file create --board Plans T; check "jira create: --board → exit 3" "$?" 3

team '{"tracker": {"kind": "youtrack", "base_url": "https://youtrack.example.com", "create": {"project": "ab", "fields": [{"name": "Type", "$type": "SingleEnumIssueCustomField", "value": {"name": "Bug"}}]}}}'
person '{"trackers": {"youtrack.example.com": {"token_env": "HI_TEST_TOKEN"}}}'
echo '[{"shortName":"ABC","name":"Ab","id":"0-7"},{"shortName":"AB","name":"Alpha","id":"0-2"}]' | body ytprojects.json
echo '[{"id":"6-1","name":"bug report"},{"id":"6-2","name":"Bug"}]' | body yttags.json
echo '{"idReadable":"AB-39","tags":[{"id":"6-2"}],"$type":"Issue"}' | body ytmade.json
yt() { reset; route GET api/admin/projects 200 ytprojects.json; route GET api/tags 200 yttags.json; route POST api/issues "$1" "$2"; }
yt 200 ytmade.json
check "youtrack create: the key and the url" "$(file create --label bug T; cat "$T/err")" 'AB-39 https://youtrack.example.com/issue/AB-39'
check "youtrack create: one call, by the ids of the project and the tag" "$(sent)" \
  '{"customFields":[{"$type":"SingleEnumIssueCustomField","name":"Type","value":{"name":"Bug"}}],"description":"Broken.","project":{"id":"0-2"},"summary":"T","tags":[{"id":"6-2"}]}'
yt 200 ytmade.json; file create --label gone T; check "youtrack create: no such tag → exit 5" "$?" 5
has "youtrack create: the label is named" "$(cat "$T/err")" "no tag for the label 'gone'"
check "youtrack create: and nothing is made" "$(posts)" 0
yt 200 ytmade.json; file create --project ZZ T; check "youtrack create: no such project → exit 5, nothing made" "$?|$(posts)" '5|0'
echo '{"error":"Field required","error_description":"Type is required","error_field":"Type"}' | body ytrequired.json
yt 400 ytrequired.json; file create T; check "youtrack create: a required field → exit 5" "$?" 5
has "youtrack create: in YouTrack's words" "$(cat "$T/err")" 'Type is required'
echo '{"idReadable":"AB-39","tags":[]}' | body ytbare.json
yt 200 ytbare.json; check "youtrack create: a label that did not take keeps the ticket" "$(file create --label bug T)" 'AB-39 https://youtrack.example.com/issue/AB-39'
has "youtrack create: and is said" "$(cat "$T/err")" '1 of its labels did not take'

# ---------------------------------------------------------------- crew.sh {{TRACKER}}
# The sections are the person's own: a clone's own file never names a command that runs.
person '{"pulse": {"sections": [{"name": "tickets", "command": "{{TRACKER}} sections"}]}}'
team '{"tracker": {"kind": "github"}, "crew": {"process": "Read the ticket: {{TRACKER}} read {{KEY}}"}}'
out=$(cd "$T/root" && bash "$C" sections | jq -c 'select(.section == "tickets")')
check "pulse.sections: {{TRACKER}} runs the adapter" "$(printf '%s\n' "$out" | jq -r .key | tr '\n' ' ')" 'widgets-3 widgets-4 '
out=$(cd "$T/root" && bash "$C" spec --key widgets-3 --title Three)
has "crew.process: {{TRACKER}} and {{KEY}} filled" "$out" "tracker.sh' --root '$(cd "$T/root" && git rev-parse --show-toplevel)' read widgets-3"
has "spec: how a worker files a ticket" "$out" "tracker.sh' --root '$(cd "$T/root" && git rev-parse --show-toplevel)' create [--label"
hasnt "spec: no {{TRACKER}} left" "$out" '{{TRACKER}}'
team '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net"}}'
out=$(cd "$T/root" && bash "$C" sections | jq -c 'select(.section == "tickets")')
has "a failing adapter shows as the section's error" "$(printf '%s' "$out" | jq -r .error)" 'no credential for example.atlassian.net'

exit $fail
