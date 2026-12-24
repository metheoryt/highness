#!/usr/bin/env bash
# lib/domain.sh: where a repo's domain model and its form are (the setting, the pointer line, the
# default), and when the pulse offers a clarification session: since the newest person's mark,
# merged changes to the model on the trunk, or items the ideas list gained. bash 3.2 compatible.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
D="$HERE/../lib/domain.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/user.json" XDG_CONFIG_HOME="$T/xdg" HOME="$T/home"
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
unset ORCA_CLI_COMMAND CLAUDE_CONFIG_DIR
mkdir -p "$HOME"
printf '[user]\n\tname = t\n\temail = t@example.com\n[init]\n\tdefaultBranch = main\n' >"$GIT_CONFIG_GLOBAL"
echo '{}' >"$HIGHNESS_CONFIG"
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }

# A commit on a given day (committer and author date), on the repo in $1.
commit_on() { # <repo> <YYYY-MM-DD> <message>
  git -C "$1" add -A >/dev/null
  GIT_AUTHOR_DATE="$2T12:00:00" GIT_COMMITTER_DATE="$2T12:00:00" git -C "$1" commit -qm "$3"
}
# A repo cloned from a bare origin, so origin/HEAD names the trunk as it does in a real clone.
new_clone() { # <name>
  git init -q --bare "$T/$1.git"
  git clone -q "$T/$1.git" "$T/$1" 2>/dev/null
  mkdir -p "$T/$1/docs"
}
push() { git -C "$1" push -q origin HEAD:main 2>/dev/null; git -C "$1" remote set-head origin main >/dev/null 2>&1; }

# --- file: the setting, else the pointer line, else the default
new_clone a; A="$T/a"; A=$(cd "$A" && pwd -P)
echo x >"$A/README.md"; commit_on "$A" 2026-01-01 init
check 'file: the default with nothing set' "$(cd "$A" && bash "$D" file)" "$A/docs/domain.md	default"
printf -- '- `docs/model.md` is the domain model: the terms. Read it before a change.\n' >"$A/CLAUDE.md"
check 'file: the pointer line names it' "$(cd "$A" && bash "$D" file)" "$A/docs/model.md	pointer"
mkdir -p "$A/.claude"; echo '{"domain": {"file": "docs/law.md"}}' >"$A/.claude/highness.json"
check 'file: the setting wins over the pointer' "$(cd "$A" && bash "$D" file)" "$A/docs/law.md	setting"
check 'file: from another directory, with a dir argument' "$(cd "$T" && bash "$D" file "$A")" "$A/docs/law.md	setting"
rm -rf "$A/.claude" "$A/CLAUDE.md"

# --- form: the repo's own, else the default form carried in lib/
f=$(cd "$A" && bash "$D" form)
check 'form: the default is the copy in lib' "$f" "$(cd "$HERE/../lib" && pwd -P)/domain-model-form.md"
[ -f "$f" ] && ok 'form: the default form exists' || no "form: $f does not exist"
mkdir -p "$A/.claude"; echo '{"domain": {"form": "docs/form.md"}}' >"$A/.claude/highness.json"
check 'form: the setting names the repo'\''s own' "$(cd "$A" && bash "$D" form)" "$A/docs/form.md"
rm -rf "$A/.claude"

# --- due: counted from the newest person's mark, on origin's trunk
cat >"$A/docs/domain.md" <<'EOF'
# Domain model

A tool. (bob, 2026-01-05)

## Thing
Fact: a scan takes 10 s (measured 2026-03-01, bench.sh)
- A rule. (alice, 2026-01-10) Held by: nothing.
EOF
commit_on "$A" 2026-01-10 'model: the session'
printf -- '- one\n- two\n' >"$A/ROADMAP.md"; commit_on "$A" 2026-01-10 'roadmap'
echo '- A later rule.' >>"$A/docs/domain.md"; commit_on "$A" 2026-01-10 'same day: the session'\''s own PR'
for d in 11 12 13 14; do echo "- r$d" >>"$A/docs/domain.md"; commit_on "$A" "2026-01-$d" "model $d"; done
echo y >"$A/other.txt"; commit_on "$A" 2026-01-15 'not the model'
push "$A"
row=$(cd "$A" && bash "$D" due)
check 'due: four changes after the mark day, no growth: not due' "$row" "$A	docs/domain.md	2026-01-10	4	0	no"
check 'due: nothing to show in the pulse below the threshold' "$(cd "$A" && bash "$D" due --section)" ''
# A change committed locally but not on origin's trunk does not count.
echo '- local' >>"$A/docs/domain.md"; commit_on "$A" 2026-01-16 local
check 'due: only origin'\''s trunk counts' "$(cd "$A" && bash "$D" due | cut -f4)" 4
push "$A"
check 'due: the fifth merged change makes it due' "$(cd "$A" && bash "$D" due | cut -f4,6)" "5	yes"
s=$(cd "$A" && bash "$D" due --section)
check 'due: one pulse line' "$(printf '%s\n' "$s" | jq -r '[.section, .group, .id] | join(" ")')" "domain model you $A"
has 'due: the line says what to run' "$(printf '%s' "$s" | jq -r .next)" '/hi:domain-model clarify'
has 'due: the line gives the counts and the date' "$(printf '%s' "$s" | jq -r .next)" '5 merged changes to docs/domain.md'
has 'due: the line gives the date' "$(printf '%s' "$s" | jq -r .next)" '2026-01-10'

# A fact's measured date is not a mark: a newer fact does not move the last session.
check 'due: a Fact line'\''s date is not a person'\''s mark' "$(cd "$A" && bash "$D" due | cut -f3)" 2026-01-10

# --- the ideas list: items it gained since the mark day
new_clone b; B=$(cd "$T/b" && pwd -P)
printf '# Domain model\n\nA tool. (bob, 2026-02-01)\n' >"$B/docs/domain.md"
printf -- '- a\n' >"$B/ROADMAP.md"; commit_on "$B" 2026-02-01 model
printf -- '- b\n* c\n1. d\n  - e\nnot an item\n' >>"$B/ROADMAP.md"; commit_on "$B" 2026-02-03 ideas
push "$B"
check 'due: ROADMAP.md by default, four items more: not due' "$(cd "$B" && bash "$D" due | cut -f5,6)" "4	no"
printf -- '- f\n' >>"$B/ROADMAP.md"; commit_on "$B" 2026-02-04 more; push "$B"
check 'due: five items more is due' "$(cd "$B" && bash "$D" due | cut -f5,6)" "5	yes"
has 'due: the line names the ideas list' "$(cd "$B" && bash "$D" due --section | jq -r .next)" 'ROADMAP.md gained 5 items'
mkdir -p "$B/.claude"; echo '{"domain": {"ideas": "docs/ideas.md"}}' >"$B/.claude/highness.json"
check 'due: domain.ideas names another list (absent here: no growth)' "$(cd "$B" && bash "$D" due | cut -f5,6)" "0	no"
rm -rf "$B/.claude"

# --- idea tickets (highness#498): opened since the mark day, read from GitHub Issues by a fake gh
mkdir -p "$T/bin" "$T/gh"
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE/calls"
for a in "$@"; do case "$a" in name=*) name=${a#name=} ;; esac; done
[ ! -f "$FAKE/$name.sleep" ] || { sleep 300; : >"$FAKE/$name.gave-up"; }
[ -f "$FAKE/$name.json" ] || { echo 'HTTP 502' >&2; exit 1; }
jq -c '{data: {repository: {issues: {pageInfo: {hasNextPage: false, endCursor: null}, nodes: .}}}}' "$FAKE/$name.json"
EOF
chmod +x "$T/bin/gh"
export FAKE="$T/gh" PATH="$T/bin:$PATH"
ideas() { # <repo name> <created day>... → that repo's open idea tickets, opened at noon UTC
  local r=$1; shift
  printf '%s\n' "$@" | jq -Rn --arg r "$r" '[inputs | select(. != "")] | to_entries | map({number: (.key + 1), title: "Idea",
    body: "", url: "https://github.com/acme/\($r)/issues/\(.key + 1)", updatedAt: "2026-06-01T00:00:00Z", createdAt: "\(.value)T12:00:00Z"})' >"$FAKE/$r.json"
}
export TZ=UTC
new_clone g; G=$(cd "$T/g" && pwd -P)
printf '# Domain model\n\nA tool. (bob, 2026-02-01)\n' >"$G/docs/domain.md"; commit_on "$G" 2026-02-01 model; push "$G"
git -C "$G" remote set-url origin https://github.com/acme/g.git
ideas g 2026-01-20 2026-02-01 2026-02-02 2026-02-03 2026-02-04 2026-02-05
check 'due: idea tickets opened after the mark day count, four: not due' "$(cd "$G" && bash "$D" due | cut -f5,6)" "4	no"
ideas g 2026-01-20 2026-02-01 2026-02-02 2026-02-03 2026-02-04 2026-02-05 2026-02-06
rm -f "$FAKE/calls"
check 'due: five idea tickets since the mark is due' "$(cd "$G" && bash "$D" due | cut -f5,6)" "5	yes"
check 'due: one forge query' "$(grep -c '^api graphql' "$FAKE/calls")" 1
s=$(cd "$G" && bash "$D" due --section | jq -r .next)
has 'due: the line counts the idea tickets' "$s" '5 new idea tickets'
case "$s" in *ROADMAP*) no "due: no ideas file, not named: [$s]" ;; *) ok 'due: no ideas file, not named' ;; esac
# A repo with the file too: both count.
ideas g 2026-02-02 2026-02-03 2026-02-04
printf -- '- a\n- b\n' >"$G/ROADMAP.md"; commit_on "$G" 2026-02-05 ideas
git -C "$G" update-ref refs/remotes/origin/main HEAD
check 'due: the ideas file and the tickets add up' "$(cd "$G" && bash "$D" due | cut -f5,6)" "5	yes"
has 'due: the line gives both counts' "$(cd "$G" && bash "$D" due --section | jq -r .next)" '3 new idea tickets, ROADMAP.md gained 2 items'
# A list that shrank hides no ticket.
printf '# Domain model\n\nA tool. (bob, 2026-02-05)\n' >"$G/docs/domain.md"; commit_on "$G" 2026-02-05 session
git -C "$G" rm -q ROADMAP.md; commit_on "$G" 2026-02-06 'the list goes'
git -C "$G" update-ref refs/remotes/origin/main HEAD
ideas g 2026-02-06 2026-02-07 2026-02-08 2026-02-09 2026-02-10
check 'due: a list that shrank hides no ticket' "$(cd "$G" && bash "$D" due | cut -f5,6)" "5	yes"
# A forge that fails, or hangs: no tickets counted, the row stays, the reason on stderr.
rm "$FAKE/g.json"
out=$(cd "$G" && bash "$D" due 2>"$T/err"); rc=$?
check 'due: a forge that fails: exit 0, the row without tickets' "$rc|$(printf '%s' "$out" | cut -f5,6)" "0|0	no"
has 'due: a forge that fails is said, with its reason' "$(cat "$T/err")" 'idea tickets not counted: tracker: gh api graphql failed: HTTP 502'
for d in 06 07 08 09 10; do echo "- r$d" >>"$G/docs/domain.md"; commit_on "$G" "2026-02-$d" "m$d"; done
git -C "$G" update-ref refs/remotes/origin/main HEAD
has 'due: the pulse line says the tickets were not counted' "$(cd "$G" && bash "$D" due --section 2>/dev/null | jq -r .next)" \
  '5 merged changes to docs/domain.md, idea tickets not counted (no answer from the forge)'
touch "$FAKE/g.sleep"
out=$(cd "$G" && HI_IDEAS_TIMEOUT=1 bash "$D" due 2>"$T/err"); rc=$?
check 'due: a forge that hangs: the row stays' "$rc|$(printf '%s' "$out" | cut -f4,5,6)" "0|5	0	yes"
[ -e "$FAKE/g.gave-up" ] && no 'due: waited for a hung forge' || ok 'due: a forge that hangs is left'
has 'due: a forge that hangs is said' "$(cat "$T/err")" 'no answer in 1 s'
rm "$FAKE/g.sleep"
# Another tracker holds no idea tickets: no query, nothing said.
mkdir -p "$G/.claude"; echo '{"tracker": {"kind": "jira", "base_url": "https://example.atlassian.net"}}' >"$G/.claude/highness.json"
rm -f "$FAKE/calls"
out=$(cd "$G" && bash "$D" due 2>"$T/err" | cut -f5)
check 'due: a tracker that is not GitHub: no query, nothing said' "$out|$(cat "$FAKE/calls" 2>/dev/null)|$(cat "$T/err")" '0||'
rm -rf "$G/.claude"

# --- no mark yet: counted from the model's first commit on the trunk
new_clone c; C=$(cd "$T/c" && pwd -P)
printf '# Domain model\n\nA tool.\n' >"$C/docs/domain.md"; commit_on "$C" 2026-03-01 model
for d in 02 03 04 05 06; do echo "- r$d" >>"$C/docs/domain.md"; commit_on "$C" "2026-03-$d" "m$d"; done
push "$C"
check 'due: no mark: from the model'\''s first day' "$(cd "$C" && bash "$D" due | cut -f3,4,6)" "2026-03-01	5	yes"
has 'due: no mark: the line says no session ran yet' "$(cd "$C" && bash "$D" due --section | jq -r .next)" 'no person'\''s mark yet'

# --- a repo with no model on its trunk: no row
new_clone e; E=$(cd "$T/e" && pwd -P); echo x >"$E/x"; commit_on "$E" 2026-01-01 x; push "$E"
check 'due: no model, no row' "$(cd "$E" && bash "$D" due)" ''

# --- an umbrella root: the root and every clone it lists
U="$T/umb"; git init -q "$U"; U=$(cd "$U" && pwd -P)
printf 'a2\nb2\n' >"$U/repos.txt"; printf 'a2/\nb2/\n' >"$U/.gitignore"
echo x >"$U/README.md"; commit_on "$U" 2026-01-01 init
git clone -q "$T/a.git" "$U/a2" 2>/dev/null; git clone -q "$T/b.git" "$U/b2" 2>/dev/null
rows=$(bash "$D" --root "$U" due | cut -f1,6)
check 'due --root: an umbrella answers for each listed clone' "$rows" "$U/a2	yes
$U/b2	yes"
check 'due --root: one pulse line per due clone' "$(bash "$D" --root "$U" due --section | jq -r .id)" "$U/a2
$U/b2"

# --- the pulse: crew.sh sections carries the due line
mkdir -p "$HIGHNESS_STATE/crew"
out=$(cd "$A" && bash "$HERE/../lib/crew.sh" sections 2>/dev/null)
check 'crew.sh sections: the due model, by its repo' "$(printf '%s\n' "$out" | jq -r 'select(.section == "domain model") | .id')" "$A"

exit $fail
