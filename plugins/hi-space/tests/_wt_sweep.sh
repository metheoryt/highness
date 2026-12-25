# _wt_sweep.sh — the shared start of the wt_sweep*_test.sh files (lib/wt.sh sweep, wt-sweep.sh); split so they run at once.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
export HI_SWEEP_QUIET=0 HI_SWEEP_FRESH=0
ST="$XDG_STATE_HOME/highness"
pr() { printf '[{"state":"%s","number":%s,"headRefOid":"%s"}]\n' "$2" "$3" "$4" > "$FX/prs/$(printf '%s' "$1" | tr '/' '_').json"; }
mkw() { bash "$WT" create --kind work --key "$1" --name "$1" --base origin/main --branch "work/$1" 2>/dev/null | cut -f1; }
# land <workspace> <file>: one commit in it, pushed to the trunk.
land() { (cd "$1" && echo x > "$2" && git add "$2" && git commit -qm "$2" && git pull -q --no-rebase --no-edit origin main && git push -q origin HEAD:main); }
landed() { local p; p=$(mkw "$1"); land "$p" "$1.txt"; printf '%s\n' "$p"; }
sweep() { (cd "$R" && bash "$WT" sweep "$@" 2>/dev/null); }
row() { printf '%s\n' "$1" | awk -F'\t' -v p="$2" '$2 == p'; }
there() { [ -e "$1" ] && echo yes || echo no; }
# age <workspace>: nothing in it, nor its HEAD, moved for years.
age() { local g; g=$(git -C "$1" rev-parse --absolute-git-dir); find "$1" "$g" -exec touch -h -t 202001010000 {} +; }
# stays <what> <workspace> <words of the reason>: the sweep keeps it and says why; then it is dropped by hand.
stays() {
  local r; r=$(row "$(sweep)" "$2")
  assert_eq "$1: stays" stays "$(printf '%s' "$r" | cut -f1)"
  assert_contains "$1: says why" "$(printf '%s' "$r" | cut -f4)" "$3"
  assert_eq "$1: still there" yes "$(there "$2")"
}
drop() { git -C "$R" worktree unlock "$1" 2>/dev/null; git -C "$R" worktree remove --force "$1" >/dev/null 2>&1; }

mk_repo; cd "$R"
printf '.env\nnotes/\nnode_modules/\ntagged/\n' > .gitignore; git add .gitignore; git commit -qm ignore; git push -q origin main
