# _wt_state.sh — the shared start of the wt_state*_test.sh files (lib/wt.sh list --state): a repo
# with an ignored .claude/ and a main memory copy, and the helpers each case uses. Split in three
# (highness#194): `list --state` reads every workspace on each call, so one file holding every
# case grew quadratic and held the whole suite up.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
col() { printf '%s\n' "$1" | cut -f"$2"; }
st() { bash "$WT" list --state 2>/dev/null | awk -F'\t' -v s="/$1" 'substr($1, length($1) - length(s) + 1) == s'; }
pr() { printf '[{"state":"%s","number":%s,"headRefOid":"%s"}]\n' "$2" "$3" "$4" > "$FX/prs/$(printf '%s' "$1" | tr '/' '_').json"; }
mk() { bash "$WT" create --kind ticket --key "$1" --name "$1 · $2" --base main --branch "task/dev/$1-$2" 2>/dev/null | cut -f1; }

mk_repo; cd "$R"
printf '.claude/\n' > .gitignore && git add .gitignore && git commit -qm ignore && git push -q origin main
mkdir -p .claude/memory && echo main-memory > .claude/memory/project.md
