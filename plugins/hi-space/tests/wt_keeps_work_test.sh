#!/usr/bin/env bash
# lib/wt.sh remove-if-safe: a workspace whose branch has landed and whose status is clean stays while something
# in it is nowhere else, or an agent may be in it (highness#728).
. "$(cd "$(dirname "$0")" && pwd)/_wt_sweep.sh"
ris() { out=$(bash "$WT" remove-if-safe "$@" 2>"$SANDBOX/err" </dev/null); rc=$?; }
# keeps <what> <workspace> <code> <words of the reason>
keeps() {
  ris "$2"
  assert_eq "$1: refused, still there" "3 yes" "$rc $(there "$2")"
  assert_eq "$1: the one reason" "$3" "$(printf '%s\n' "$out" | awk -F'\t' '$1 == "unsafe" { print $2 }')"
  assert_contains "$1: says why" "$out" "$4"
}
goes() { ris "$2"; assert_eq "$1: removed" "0 no" "$rc $(there "$2")"; }

# --- what git's status does not show ---------------------------------------------------------
P=$(landed hidden); echo mine >> "$P/hidden.txt"; git -C "$P" update-index --skip-worktree hidden.txt
keeps "an edit under skip-worktree" "$P" hidden "overlook changes in hidden.txt"
git -C "$P" update-index --no-skip-worktree hidden.txt; git -C "$P" checkout -q -- hidden.txt
git -C "$P" update-index --assume-unchanged hidden.txt; echo mine >> "$P/hidden.txt"
keeps "an edit under assume-unchanged" "$P" hidden "overlook changes in hidden.txt"
echo x > "$P/hidden.txt"; goes "the same flag on a file nobody changed" "$P"

P=$(mkw utf); land "$P" 'заметка один.txt'; git -C "$P" update-index --skip-worktree 'заметка один.txt'; echo mine >> "$P/заметка один.txt"
keeps "the same in a file whose name is not ASCII" "$P" hidden "заметка один.txt"; drop "$P"

P=$(landed left); (cd "$P" && git switch -q --detach && echo idea > idea.txt && git add idea.txt && git commit -qm idea && git switch -q work/left)
keeps "a commit left on no branch" "$P" left "is on no branch"
git -C "$P" branch kept "$(sed -n 's/ .*	checkout: moving from [0-9a-f]* to work.*//p' "$R/.git/worktrees/left/logs/HEAD" | tail -1)"
goes "the same commit, on a branch now" "$P"

P=$(landed again); (cd "$P" && echo idea > i.txt && git add i.txt && git commit -qm i && git switch -q -C work/again origin/main)
keeps "a commit on a branch that was started over" "$P" left "is on no branch"; drop "$P"
P=$(landed afar); (cd "$P" && echo idea > i.txt && git add i.txt && git commit -qm i && git switch -q -c other && git switch -q --detach origin/main && git branch -q -D other && git switch -q -C work/afar origin/main)
keeps "a commit on a branch started over from elsewhere" "$P" left "is on no branch"; drop "$P"
P=$(landed amended); (cd "$P" && git switch -q -c aside && echo i > i2.txt && git add i2.txt && git commit -qm i && git switch -q work/amended && git switch -q aside && echo j > i2.txt && git commit -q --amend -am j && git push -q origin HEAD:main && git switch -q work/amended && git branch -q -D aside)
goes "a commit replaced by an amend that landed" "$P"
P=$(landed side); (cd "$P" && git switch -q -c aside && echo idea > i.txt && git add i.txt && git commit -qm i && git switch -q work/side && git branch -q -D aside)
keeps "a commit on a branch deleted since" "$P" left "is on no branch"; drop "$P"

# side <key> <commands>: a commit on branch aside, then the commands; the workspace ends on its own landed branch
side() {
  P=$(landed "$1"); (cd "$P" && git switch -q -c aside && echo i > i.txt && git add i.txt && git commit -qm "i $1" && eval "$2"
    git switch -q "work/$1"; git branch -q -D aside) >/dev/null 2>&1
}
side rebased 'git rebase -q --force-rebase origin/main'
keeps "a finished rebase, its result on a branch deleted since" "$P" left "is on no branch"; drop "$P"
side aborted 'git rebase -q -i --exec false origin/main; git rebase --abort'
keeps "a rebase given up, the branch deleted since" "$P" left "is on no branch"; drop "$P"
side undone 'a=$(git rev-parse HEAD); echo j > i.txt; git commit -q --amend -am j; git branch other; git reset -q --hard "$a"'
keeps "an amend taken back, the branch deleted since" "$P" left "is on no branch"; drop "$P"; git branch -q -D other
P=$(landed remade); (cd "$P" && git switch -q -c aside && echo i > i.txt && git add i.txt && git commit -qm i && git switch -q work/remade && git branch -q -D aside && git branch -q aside origin/main)
keeps "a branch deleted and made again" "$P" left "is on no branch"; drop "$P"; git branch -q -D aside
side replayed 'git switch -q work/replayed; git switch -q aside; GIT_SEQUENCE_EDITOR=: git rebase -q --force-rebase origin/main; git commit -q --allow-empty -m more; git push -q origin HEAD:main'
goes "a commit replaced by a rebase that landed" "$P"
P=$(landed loose); (cd "$P" && git switch -q --detach && echo l > l.txt && git add l.txt && git commit -qm l && c=$(git rev-parse HEAD) && git switch -q work/loose && git switch -q --detach "$c" && echo m > l.txt && git commit -q --amend -am m && git push -q origin HEAD:main && git switch -q work/loose)
goes "a commit on no branch, amended, and that landed" "$P"

P=$(landed swept); (cd "$P" && git switch -q --detach && echo x > x.txt && git add x.txt && git commit -qm x && git rebase -q --force-rebase origin/main work/swept)
keeps "a commit on no branch, left by the rebase of another" "$P" left "is on no branch"; drop "$P"
P=$(landed onto); (cd "$P" && git switch -q -c aside && echo x > x.txt && git add x.txt && git commit -qm x && git switch -q -c next && echo y > y.txt && git add y.txt && GIT_AUTHOR_DATE='2020-01-01T00:00:00Z' git commit -qm y && git rebase -q --onto origin/main aside && git push -q origin HEAD:main && git switch -q work/onto && git branch -q -D aside next)
keeps "a commit a rebase left out" "$P" left "is on no branch"; drop "$P"
# a conflict settled in the rebase changes the patch, so only the author's moment ties the two
P=$(landed settled); (cd "$P" && git switch -q --detach && echo mine > same.txt && git add same.txt && git commit -qm same && c=$(git rev-parse HEAD) && git switch -q work/settled &&
  git switch -q --detach && echo theirs > same.txt && git add same.txt && git commit -qm theirs && git push -q origin HEAD:main && git switch -q --detach "$c" && ! git rebase -q origin/main && echo both > same.txt && git add same.txt && GIT_EDITOR=: git rebase --continue && git push -q origin HEAD:main && git switch -q work/settled) >/dev/null 2>&1
goes "a commit on no branch, rebased over a conflict, and that landed" "$P"

P=$(landed samehour); (cd "$P" && echo a > s.txt && git add s.txt && git commit -qm s && git push -q origin HEAD:main && git switch -q --detach && echo b > s.txt && git commit -q -a --amend --no-edit && git switch -q work/samehour && git switch -q --detach HEAD~1 && git switch -q work/samehour)
keeps "an amend of a landed commit, on no branch" "$P" left "is on no branch"; drop "$P"
P=$(landed again2); (cd "$P" && git switch -q --detach && echo a > r.txt && git add . && git commit -qm r && c=$(git rev-parse HEAD) && echo more > r2.txt && git add . && git commit -q --amend --no-edit && git switch -q work/again2 && git commit -q --allow-empty -m on && GIT_COMMITTER_DATE='2030-01-01T00:00:00Z' git cherry-pick "$c" && git push -q origin HEAD:main) >/dev/null 2>&1
keeps "an amended commit, its original picked again and landed" "$P" left "is on no branch"; drop "$P"
printf '#!/bin/sh\nsed "1s/pick/edit/" "$1" > "$1.n" && mv "$1.n" "$1"\n' > "$SANDBOX/ed"; chmod +x "$SANDBOX/ed"
# given <key>: a rebase of the landed branch's new commit stops on a conflict; $2 runs, and it is given up
given() {
  P=$(landed "$1"); (cd "$P" && echo 1 > "$1.a" && git add . && git commit -qm "${SUBJECT:-a} $1" && echo 1 > "$1.b" && git add . && git commit -qm "b $1" && git push -q origin HEAD:refs/heads/tmp &&
    git switch -q --detach HEAD~2 && echo 2 > "$1.b" && git add . && git commit -qm "c $1" && c=$(git rev-parse HEAD) && git switch -q "work/$1" && ! git rebase -q "$c" && git checkout -q -f && eval "$2"
    git rebase --abort; git push -q origin HEAD:main "$c:refs/heads/c-$1"; git fetch -q) >/dev/null 2>&1
}
P=$(landed lines); (cd "$P" && git switch -q -c l1 && echo 1 > l.a && git add . && git commit -qm "l1" && git switch -q work/lines && echo 1 > l.b && git add . && git commit -qm "l2" && git merge -q --no-edit l1 && git branch -q -D l1 && git switch -q --detach HEAD~2 2>/dev/null; git switch -q work/lines
  printf '#!/bin/sh\nawk "/^pick/ && !n++ { print; print \\"exec echo s > side.txt; git add side.txt; git commit -qm side\\"; next } /^merge/ { print \\"exec false\\" } { print }" "$1" > "$1.n" && mv "$1.n" "$1"\n' > "$SANDBOX/ed2"; chmod +x "$SANDBOX/ed2"
  GIT_SEQUENCE_EDITOR="'$SANDBOX/ed2'" git rebase -q -i --force-rebase --rebase-merges HEAD~1^; git rebase --abort; git push -q origin HEAD:main) >/dev/null 2>&1
keeps "a commit on a side line of a rebase given up" "$P" left "is on no branch"; drop "$P"
given stopped 'echo n > n.txt && git add n.txt && git commit -qm meanwhile'
keeps "a commit made while a rebase stood still, then given up" "$P" left "is on no branch"; drop "$P"
given reworked 'echo more > more.txt && git add more.txt && git commit -q --amend --no-edit'
keeps "work amended into a pick of a rebase given up" "$P" left "is on no branch"; drop "$P"
given repicked 'echo more > more.txt && git add more.txt && git commit -q --amend --no-edit'
(cd "$P" && git switch -q --detach origin/c-repicked && GIT_COMMITTER_DATE='2030-01-01T00:00:00Z' git cherry-pick refs/remotes/origin/tmp~1 && git push -q origin HEAD:refs/heads/picked && git switch -q work/repicked) >/dev/null 2>&1
keeps "the same, its pick made anew without that work" "$P" left "is on no branch"; drop "$P"
given two 'echo A > A.txt && git add A.txt && git commit -qm A && echo B > B.txt && git add B.txt && git commit -qm B && echo B2 > B.txt && git commit -q -a --amend --no-edit'
(cd "$P" && c=$(git reflog --format='%H %gs' | sed -n 's/ commit (amend): B$//p' | sed -n 1p) && git switch -q --detach origin/main && git cherry-pick "$c" && git push -q origin HEAD:main && git switch -q work/two) >/dev/null 2>&1
keeps "the commit below an amended one, in a rebase given up" "$P" left "is on no branch"; drop "$P"
P=$(landed edited); (cd "$P" && echo 1 > e.a && git add . && git commit -qm "a e" && echo 1 > e.b && git add . && git commit -qm "b e" && git switch -q --detach HEAD~2 && echo 2 > e.b && git add . && git commit -qm "c e" && c=$(git rev-parse HEAD) && git switch -q work/edited
  GIT_SEQUENCE_EDITOR="'$SANDBOX/ed'" git rebase -q -i "$c"; echo more > more.txt; git add more.txt; GIT_EDITOR=: git rebase --continue; git rebase --abort; git push -q origin HEAD:main "$c:refs/heads/c-edited"; git fetch -q) >/dev/null 2>&1
keeps "work taken into a pick by rebase --continue, then given up" "$P" left "is on no branch"; drop "$P"
P=$(landed byurl); (cd "$P" && echo 1 > u.b && git add . && git commit -qm "b u" && git switch -q --detach HEAD~1 && echo 2 > u.b && git add . && git commit -qm "c u" && git push -q origin 'HEAD:refs/heads/fix(url)' && git switch -q work/byurl
  git pull -q --rebase "file://$UP" 'fix(url)'; git checkout -q -f; echo n > n2.txt; git add n2.txt; git commit -qm meanwhile; git rebase --abort; git push -q origin HEAD:main; git fetch -q) >/dev/null 2>&1
keeps "the same in a pull with a colon and brackets in what it names" "$P" left "is on no branch"; drop "$P"
SUBJECT='fix(abort): a' given titled 'echo n > n.txt && git add n.txt && git commit -qm meanwhile'
keeps "a rebase given up, a step's name in a subject it picked" "$P" left "is on no branch"; drop "$P"
# a conflict settled and more staged with it, then --continue; the next pick conflicts too
P=$(landed mixed); (cd "$P" && echo 1 > m.a && git add . && git commit -qm "a m" && echo 1 > m.b && git add . && git commit -qm "b m" && git switch -q --detach HEAD~2 && echo 2 > m.a && echo 2 > m.b && git add . && git commit -qm "c m" && c=$(git rev-parse HEAD) && git switch -q work/mixed
  git rebase -q "$c"; echo 1 > m.a; echo more > more.txt; git add .; GIT_EDITOR=: git rebase --continue; git rebase --abort; git push -q origin HEAD:main "$c:refs/heads/c-mixed"; git fetch -q) >/dev/null 2>&1
keeps "work staged with a settled conflict, then given up" "$P" left "is on no branch"; drop "$P"
given settled2 'echo "  1" > settled2.a && git commit -q -a --amend --no-edit'
keeps "spaces alone changed in a pick of a rebase given up" "$P" left "is on no branch"; drop "$P"
P=$(landed rooted); (cd "$P" && GIT_SEQUENCE_EDITOR="'$SANDBOX/ed'" git rebase -q -i --root; echo more > more.txt; git add more.txt; git commit -q --amend --no-edit; git rebase --abort) >/dev/null 2>&1
keeps "the first commit of all changed in a rebase given up" "$P" left "is on no branch"; drop "$P"
P=$(landed image); (cd "$P" && printf 'a\000b' > i.bin && git add . && git commit -qm "a i" && echo 1 > i.b && git add . && git commit -qm "b i" && git switch -q --detach HEAD~2 && echo 2 > i.b && git add . && git commit -qm "c i" && c=$(git rev-parse HEAD) && git switch -q work/image
  git rebase -q "$c"; git checkout -q -f; printf 'a\000c' > i.bin; git commit -q -a --amend --no-edit; git rebase --abort; git push -q origin HEAD:main "$c:refs/heads/c-image"; git fetch -q) >/dev/null 2>&1
keeps "a binary file changed in a pick of a rebase given up" "$P" left "is on no branch"; drop "$P"
P=$(landed moved); (cd "$P" && printf '%s\n' 1 2 3 4 5 6 7 8 > o.txt && git add . && git commit -qm base && printf '%s\n' 1 2 3 4 5 6 7 8 new > o.txt && git commit -qam "a o" && echo 1 > o.b && git add . && git commit -qm "b o" && git switch -q --detach HEAD~2 && echo 2 > o.b && git add . && git commit -qm "c o" && c=$(git rev-parse HEAD) && git switch -q work/moved
  git rebase -q "$c"; git checkout -q -f; printf '%s\n' new 1 2 3 4 5 6 7 8 > o.txt; git commit -q -a --amend --no-edit; git rebase --abort; git push -q origin HEAD:main "$c:refs/heads/c-moved"; git fetch -q) >/dev/null 2>&1
keeps "lines put elsewhere in a pick of a rebase given up" "$P" left "is on no branch"; drop "$P"
P=$(landed hollow); (cd "$P" && git commit -q --allow-empty -m "a h" && echo 1 > h.b && git add . && git commit -qm "b h" && git switch -q --detach HEAD~2 && echo 2 > h.b && git add . && git commit -qm "c h" && c=$(git rev-parse HEAD) && git switch -q work/hollow
  git rebase -q "$c"; git rebase --abort; git push -q origin HEAD:main "$c:refs/heads/c-hollow"; git fetch -q) >/dev/null 2>&1
goes "an empty commit picked in a rebase given up" "$P"
given picked 'echo "x" > p.txt && git add p.txt && git commit -qm "feat(start): checkout page"'
(cd "$P" && c=$(git reflog --format='%H %gs' | sed -n 's/ commit: feat(start): checkout page$//p' | sed -n 1p) && git switch -q --detach origin/main && GIT_COMMITTER_DATE='2030-01-01T00:00:00Z' git cherry-pick "$c" && git push -q origin HEAD:main && git switch -q work/picked) >/dev/null 2>&1
goes "a commit from a rebase given up, taken again, and that landed" "$P"
given halfway :; goes "a rebase given up halfway, nothing made in it" "$P"
P=$(landed stale); (cd "$P" && git switch -q --detach && echo s > st.txt && git add st.txt && git commit -qm st && git push -q origin HEAD:main && git update-ref refs/remotes/origin/main HEAD~1 && git switch -q work/stale)
mv "$UP" "$UP.off"; ris "$P"; mv "$UP.off" "$UP"
assert_eq "a left commit, origin silent: not known" "3 unknown" "$rc $(printf '%s\n' "$out" | awk -F'\t' '$1 == "unsafe" { print $2 }')"
goes "a left commit that landed since the last fetch" "$P"

P=$(landed midway); git -C "$P" rev-parse HEAD > "$R/.git/worktrees/midway/MERGE_HEAD"
keeps "a merge under way" "$P" midway "MERGE_HEAD"
drop "$P"

# files another user owns cannot be lost by a removal that cannot delete them: no reason to stay
P=$(landed locked); mkdir -p "$P/node_modules/x"; chmod 500 "$P/node_modules/x"
goes "a folder this user may not write to, with nothing in it" "$P"

# --- submodules: git keeps their repositories in the workspace's record --------------------------
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always
SUB="$SANDBOX/sub"; git init -q -b main "$SUB"; git -C "$SUB" commit -q --allow-empty -m s
git pull -q --ff-only origin main
git submodule add -q "$SUB" sm 2>/dev/null; git commit -qm sm; git push -q origin main
P=$(landed subnone); goes "a submodule nobody checked out" "$P"
P=$(landed subwork); git -C "$P" submodule update -q --init 2>/dev/null
(cd "$P/sm" && git switch -q -c local && git commit -q --allow-empty -m only-here && git switch -q --detach main)
keeps "a submodule with a branch never pushed" "$P" submodule "has a submodule"
c=$(git -C "$P/sm" rev-parse local); assert_eq "… its commit is still there" yes "$(git -C "$P/sm" cat-file -e "$c" && echo yes)"
# in Orca, which looks into submodules itself, it is Orca's refusal that keeps it: never forced
orca_on; printf '%s\n' '{"ok":false,"error":{"code":"weird","message":"submodule work would be lost"}}' > "$FX/rm.json"; echo 1 > "$FX/rm.rc"
reset_log; export FX_RM_KEEP=1; ris "$P"; unset FX_RM_KEEP
assert_eq "orca, a submodule: Orca is asked, and its refusal holds" "1 yes" "$rc $(there "$P")"
assert_contains "orca, a submodule: its words are said" "$(cat "$SANDBOX/err")" "submodule work would be lost"
assert_contains "orca: asked" "$(logged)" "worktree rm"
assert_not_contains "orca: never by force" "$(logged)" "--force"
rm -f "$FX/rm.json" "$FX/rm.rc"; orca_off; drop "$P"

# --- written after the checks: git refuses, for nothing is forced ----------------------------------
P=$(landed late); printf '#!/bin/sh\necho late > late.txt\n' > "$SANDBOX/td"
export HI_WT_TEARDOWN="$SANDBOX/td"; ris "$P"; export HI_WT_TEARDOWN="$STUB/teardown"
assert_eq "a file written after the checks: not removed" "1 late" "$rc $(cat "$P/late.txt" 2>/dev/null)"; drop "$P"
P=$(landed lateign); printf '#!/bin/sh\necho late > .env\n' > "$SANDBOX/td"
export HI_WT_TEARDOWN="$SANDBOX/td"; ris "$P"; export HI_WT_TEARDOWN="$STUB/teardown"
assert_eq "an ignored file written during the teardown: not removed" "1 late" "$rc $(cat "$P/.env" 2>/dev/null)"; drop "$P"

P=$(landed joined); mkdir -p "$ST/sessions"; now=$(date +%s)
busy() { printf 'working\t%s\t-\t%s\t-\t-\t%s\t%s\t-\ts-1\t-\n' "$now" "$now" "$$" "$1"; }
busy "$P" > "$ST/sessions/s-1"; keeps "a Claude session at work there, in no Orca" "$P" busy "busy"; rm "$ST/sessions/s-1"
printf '#!/bin/sh\ncp "%s" "%s"\n' "$SANDBOX/s-1" "$ST/sessions/s-1" > "$SANDBOX/td"; busy "$P" > "$SANDBOX/s-1"
export HI_WT_TEARDOWN="$SANDBOX/td"; ris "$P"; export HI_WT_TEARDOWN="$STUB/teardown"
assert_eq "a session that begins during the teardown: not removed" "1 yes" "$rc $(there "$P")"; rm "$ST/sessions/s-1"
printf '#!/bin/sh\necho joined > "%s"\n' "$FX/tmux-windows" > "$SANDBOX/td"
export HI_WT_TEARDOWN="$SANDBOX/td"; ris "$P"; export HI_WT_TEARDOWN="$STUB/teardown"
assert_eq "a tmux window of its name opened during the teardown: not removed" "1 yes" "$rc $(there "$P")"; rm "$FX/tmux-windows"
goes "nobody there any more" "$P"

# --- an agent that may be there -----------------------------------------------------------------------
P=$(landed silent); orca_on; export FX_RM_PATH="$P"
printf '{"ok":false}\n' > "$FX/terms.json"
keeps "Orca does not list its terminals" "$P" agent-unknown "Orca did not say"
rm "$FX/terms.json"; printf '{"ok":false}\n' > "$FX/ps.json"
keeps "Orca does not list its chats" "$P" agent-unknown "Orca did not say"
rm "$FX/ps.json"; rm "$FX/status.json"
keeps "Orca is installed and does not answer" "$P" agent-unknown "Orca"
orca_on; printf '{"ok":true,"result":{"terminals":[{"handle":"h5","connected":true,"writable":true,"worktreePath":"%s","title":"t","agentIdentity":"claude","tabId":"T","leafId":"L"}]}}' "$P" > "$FX/terms.json"
printf '{"ok":true,"result":{"worktrees":[{"path":"%s","agents":[{"paneKey":"T:L","programStatus":{"state":"working"}}]}]}}' "$P" > "$FX/ps.json"
FX_ORCA_ONLY="$SANDBOX/none" keeps "an agent works in one Orca gave no id for" "$P" busy "busy"
rm "$FX/terms.json" "$FX/ps.json" "$FX/status.json"
assert_eq "list --state says the same" "no agent-unknown" "$(bash "$WT" list --state 2>/dev/null | awk -F'\t' -v p="$P" '$1 == p { print $17, $18 }')"
orca_on; goes "Orca answers and nobody is there" "$P"
unset FX_RM_PATH; orca_off

# --- a review workspace ----------------------------------------------------------------------------------
view() { printf '{"state":"%s","number":%s,"headRefOid":"%s"}\n' "$2" "$1" "$3" > "$FX/prs/view-$1.json"; }
prhead() { # <n> <file>: a new head of pull request n, off the trunk (forced); prints it
  git fetch -q origin; git switch -q --detach origin/main 2>/dev/null; echo "$2" > "$2"; git add "$2"; git commit -qm "$2"
  git push -q -f origin "HEAD:refs/pull/$1/head"; git rev-parse HEAD; git switch -q main; }
review() { bash "$WT" review-head --pr "$1" --base-ref main >/dev/null 2>&1
  bash "$WT" create --kind review --key "$1" --name "review #$1" --detach "$2" 2>"$SANDBOX/err" | cut -f1; }
H=$(prhead 7 r7); P=$(review 7 "$H"); view 7 MERGED "$H"
git -C "$P" commit -q --allow-empty -m 'my fix'; mine=$(git -C "$P" rev-parse HEAD)
keeps "a commit made in a review" "$P" unpushed "$(printf '%s' "$mine" | cut -c1-8)"
H2=$(prhead 7 r7b); q=$(review 7 "$H2")
assert_eq "create does not move a review off its own commit" " $mine" "$q $(git -C "$P" rev-parse HEAD)"
assert_contains "… and says why" "$(cat "$SANDBOX/err")" "on no branch"
git -C "$P" branch my-fix; assert_eq "on a branch now: moved" "$P $H2" "$(review 7 "$H2") $(git -C "$P" rev-parse HEAD)"
view 7 MERGED "$H2"; goes "a review with the commit on a branch" "$P"
# the pull request was pushed over: the old head is nobody's work here
H=$(prhead 8 r8); P=$(review 8 "$H"); H2=$(prhead 8 r8b)
assert_eq "create moves an untouched review to a forced head" "$P $H2" "$(review 8 "$H2") $(git -C "$P" rev-parse HEAD)"
H3=$(prhead 8 r8c); bash "$WT" review-head --pr 8 --base-ref main >/dev/null 2>&1; view 8 CLOSED "$H3"
goes "an untouched review, its pull request forced twice since" "$P"

# --- another workspace whose folder is not there right now ---------------------------------------------
A=$(landed away); (cd "$A" && echo staged > s.txt && git add s.txt); mv "$A" "$SANDBOX/unmounted"
P=$(landed asked); echo x > "$P/new.txt"; keeps "a dirty one" "$P" dirty "uncommitted"
rm "$P/new.txt"; goes "the asked one" "$P"
bash "$WT" remove no-such-name >/dev/null 2>&1
mv "$SANDBOX/unmounted" "$A"
assert_eq "the other's record is kept, its staged file too" s.txt "$(git -C "$A" diff --cached --name-only 2>&1)"
mv "$A" "$SANDBOX/unmounted"; ln -s "${A%/*}" "$SANDBOX/ws-link"; ris "$SANDBOX/ws-link/${A##*/}"
assert_eq "asked for itself by another spelling: gone, and its record with it" "0 " "$rc $(git worktree list | grep -F "/${A##*/} ")"

assert_summary
