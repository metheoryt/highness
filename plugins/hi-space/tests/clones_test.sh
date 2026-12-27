#!/usr/bin/env bash
# lib/clones.sh — the clones of a place are fresh when an agent reads them (highness#654).
HERE="$(cd "$(dirname "$0")" && pwd)"
LIB="$HERE/../lib"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
C="$LIB/clones.sh" UP="$SANDBOX/up" CALLS="$SANDBOX/calls" UMB="$SANDBOX/umb"
unset CLAUDE_CODE_ENTRYPOINT GIT_SSH_COMMAND GIT_SSH
STATE="$XDG_STATE_HOME/highness/clones"

# ssh: the network. It writes down each call, then answers from $UP, fails as a dead network does
# ($SANDBOX/down) or hangs until told to go on ($SANDBOX/hang).
cat >"$SHIM/ssh" <<EOF
#!/usr/bin/env bash
for a in "\$@"; do case "\$a" in git@*) host=\${a#*@} ;; esac; cmd=\$a; done
echo "\$host \$cmd" >>"$CALLS"
while [ -e "$SANDBOX/hang" ]; do sleep 0.1; [ -d "$SANDBOX" ] || exit 1; done
[ ! -e "$SANDBOX/down" ] || { echo "ssh: Could not resolve hostname \$host: Name or service not known" >&2; exit 255; }
[ ! -e "$SANDBOX/refuse" ] || { echo "ERROR: Repository not found." >&2; exit 1; }
cd "$UP" && exec bash -c "\$cmd"
EOF
chmod +x "$SHIM/ssh"
calls() { local n; n=$(grep -c . "$CALLS" 2>/dev/null); echo "${n:-0}"; }

git init -q -b main "$UMB"
mkclone() { # <dir under the umbrella> <repo>
  [ -d "$UP/$2.git" ] || {
    git init -q --bare -b main "$UP/$2.git"
    git init -q -b main "$SANDBOX/src/$2"
    (cd "$SANDBOX/src/$2" && echo v1 >f && echo '.env' >.gitignore && git add . && git commit -qm v1 && git push -q "$UP/$2.git" main)
  }
  git clone -q "$UP/$2.git" "$UMB/$1"
  git -C "$UMB/$1" remote set-url origin "git@forge.test:$2.git"
}
push() { (cd "$SANDBOX/src/$1" && echo "$2" >"${3:-f}" && git add -f . && git commit -qm "$2" && git push -q "$UP/$1.git" main); }
# later: an hour passes: the last refresh has run out, and every fetch is old.
later() {
  local r
  for r in "$STATE"/*/result; do [ -f "$r" ] && sed '1s/^[0-9]* [0-9]*/1 1/' "$r" >"$r.t" && mv "$r.t" "$r"; done
  find "$UMB" "$SANDBOX/lone" -name FETCH_HEAD -exec touch -t 202001010000 {} + 2>/dev/null
  : >"$CALLS"
}
snap() { (cd "$1" && find . -type f -exec cksum {} + | sort); }
say() { (cd "$1" && printf '{"session_id":"%s","prompt":"hi"}' "${2:-s1}" | bash "$C" hook); }
quiet() { # wait up to a minute until no pass runs
  local n=0; while ls -d "$STATE"/*/lock >/dev/null 2>&1 && [ $((n += 1)) -lt 600 ]; do sleep 0.1; done
}

mkclone alpha alpha; mkclone beta beta; mkclone spare alpha
printf 'alpha git@forge.test:alpha.git\nbeta git@forge.test:beta.git\n' >"$UMB/repos.txt"
(cd "$UMB" && git add repos.txt && git commit -qm base)

# --- a listed clone that was behind is up to date when the message goes on ---
later; push alpha v2; before=$(snap "$UMB/spare")
out=$(say "$UMB"); rc=$?
assert_eq "behind: the clone is at its trunk before the agent reads it" v2 "$(cat "$UMB/alpha/f")"
assert_eq "behind: nothing to tell" "0|" "$rc|$out"
assert_eq "an unlisted clone is byte for byte as it was" "$before" "$(snap "$UMB/spare")"
assert_eq "each listed clone is asked once" 2 "$(calls)"
push alpha v3
say "$UMB" >/dev/null
assert_eq "not due: no clone is asked" 2 "$(calls)"

# --- the place, from where a session may be ---
git -C "$UMB/alpha" worktree add -q -b work "$SANDBOX/ws" >/dev/null 2>&1
later; say "$SANDBOX/ws" >/dev/null
assert_eq "from a workspace: the clone it was made from is fresh" v3 "$(cat "$UMB/alpha/f")"
assert_eq "from a workspace: its own branch stays" v2 "$(cat "$SANDBOX/ws/f")"
push alpha v4; before=$(snap "$UMB/spare"); later
before=$(snap "$UMB/spare"); say "$UMB/spare" >/dev/null
assert_eq "from an unlisted clone: that one stays" "$before" "$(snap "$UMB/spare")"
assert_eq "from an unlisted clone: the listed ones are fresh" v4 "$(cat "$UMB/alpha/f")"

# --- local work ---
kept() { # <desc> <what the agent is told>
  local b o; later; b=$(snap "$UMB/beta"); push beta "$RANDOM$1"
  o=$(say "$UMB" "$RANDOM")
  assert_eq "$1: byte for byte as it was" "$b" "$(snap "$UMB/beta")"
  assert_contains "$1: named" "$o" "beta ($2)"
}
echo mine >"$UMB/beta/f"; kept "an edit" 'uncommitted changes'
assert_contains "named with its reason once a session" "$(say "$UMB" once)" 'beta (uncommitted'
assert_eq "the same session does not hear it again" '' "$(say "$UMB" once)"
assert_contains "another session does" "$(say "$UMB" twice)" 'beta (uncommitted'
git -C "$UMB/beta" commit -qam mine; kept "a commit of its own" 'commits its remote trunk lacks'
git -C "$UMB/beta" reset -q --hard origin/main
git -C "$UMB/beta" checkout -q -b side; kept "another branch" 'not on its trunk'
git -C "$UMB/beta" checkout -q main
mkdir "$UMB/beta/.git/rebase-apply"; kept "a git am that stopped" 'a merge or rebase under way'; rmdir "$UMB/beta/.git/rebase-apply"
later; echo note >"$UMB/beta/untracked"; push beta v5
assert_eq "an untracked file: nothing to tell" '' "$(say "$UMB")"
assert_eq "an untracked file does not hold the clone back" "v5 note" "$(cat "$UMB/beta/f") $(cat "$UMB/beta/untracked")"
echo secret >"$UMB/beta/.env"; later; push beta theirs .env
assert_contains "an ignored file in the way: named" "$(say "$UMB")" 'beta (cannot be fast-forwarded)'
assert_eq "an ignored file in the way is not overwritten" secret "$(cat "$UMB/beta/.env")"
rm "$UMB/beta/.env"
printf '#!/bin/sh\ntouch "%s/hooked"\n' "$SANDBOX" >"$UMB/alpha/.git/hooks/post-merge"; chmod +x "$UMB/alpha/.git/hooks/post-merge"
later; push alpha v6; say "$UMB" >/dev/null
assert_eq "the clone's own git hooks do not run" "v6 no" "$(cat "$UMB/alpha/f") $([ -e "$SANDBOX/hooked" ] && echo ran || echo no)"

# --- something else refreshes the clones already ---
later; push alpha v7
git -C "$UMB/alpha" fetch -q origin; git -C "$UMB/beta" fetch -q origin; : >"$CALLS"
say "$UMB" >/dev/null
assert_eq "fetched just now by a team's own step: not fetched again" 0 "$(calls)"
assert_eq "…and still fast-forwarded" v7 "$(cat "$UMB/alpha/f")"

# --- two sessions at once ---
later; push alpha v8; : >"$SANDBOX/hang"
say "$UMB" a >"$SANDBOX/a" & a=$!; say "$UMB" b >"$SANDBOX/b" & b=$!
n=0; while [ "$(calls)" -lt 2 ] && [ $((n += 1)) -lt 600 ]; do sleep 0.1; done
kill -0 $a 2>/dev/null && kill -0 $b 2>/dev/null && both=wait || both=gone
rm "$SANDBOX/hang"; wait $a $b
assert_eq "two at once: both wait for the one refresh" wait "$both"
assert_eq "two at once: one refresh" 2 "$(calls)"
assert_eq "two at once: both go on with nothing to tell" "v8" "$(cat "$UMB/alpha/f" "$SANDBOX/a" "$SANDBOX/b")"

# --- no network ---
later; : >"$SANDBOX/down"
out=$(say "$UMB" off); rc=$?
assert_status "no network: the message goes on" 0 "$rc"
assert_contains "no network: the agent is told which clones are old, and how old" "$out" 'alpha (last refreshed '
assert_eq "no network: in one line" 1 "$(printf '%s\n' "$out" | grep -c .)"
n=$(calls); say "$UMB" off2 >"$SANDBOX/o"
assert_eq "no network: the next message does not try again" "$n" "$(calls)"
assert_contains "no network: another session is told all the same" "$(cat "$SANDBOX/o")" 'alpha (last refreshed '
i=0; while [ $((i += 1)) -le 20 ]; do mkclone "many$i" alpha; echo "many$i git@forge.test:alpha.git" >>"$UMB/repos.txt"; done
later; say "$UMB" >/dev/null
[ "$(calls)" -le 8 ] && r=yes || r="no: $(calls) calls"
assert_eq "no network: found once, not once for each of 22 clones" yes "$r"
rm "$SANDBOX/down"; git -C "$UMB" checkout -q repos.txt; later; say "$UMB" off >/dev/null; later; : >"$SANDBOX/down"
assert_contains "back and gone again: the same session is told again" "$(say "$UMB" off)" 'alpha (last'
rm "$SANDBOX/down"

# --- a network that hangs: the wait ends while the pass still runs ---
later; push alpha v9; : >"$SANDBOX/hang"
out=$(HI_CLONES_WAIT=2 say "$UMB" h)
assert_contains "hangs: the message goes on, told so" "$out" 'still being refreshed'
assert_contains "hangs: and told how old the clones are" "$out" 'the oldest: last refreshed '
[ -d "$(ls -d "$STATE"/*/lock 2>/dev/null)" ] && r=runs || r=gone
assert_eq "hangs: the pass outlives the message" runs "$r"
rm "$SANDBOX/hang"; quiet
assert_eq "hangs: and finishes behind it" v9 "$(cat "$UMB/alpha/f")"
later; for d in "$STATE"/*/; do rm -rf "$d/told"; done; : >"$SANDBOX/hang"
# Another session's message starts each refresh, so that it runs for certain when this one asks.
begun() { say "$UMB" "by$RANDOM" >/dev/null & a=$!; n=0; while [ "$(calls)" -lt 1 ] && [ $((n += 1)) -lt 600 ]; do sleep 0.1; done; }
begun; HI_CLONES_WAIT=1 say "$UMB" long >"$SANDBOX/o"; same=$(HI_CLONES_WAIT=1 say "$UMB" long)
rm "$SANDBOX/hang"; wait $a; quiet
sleep 1; later; : >"$SANDBOX/hang"; begun; out=$(HI_CLONES_WAIT=1 say "$UMB" long); rm "$SANDBOX/hang"; wait $a; quiet
assert_eq "one long refresh is told once to a session" "yes|" "$(grep -c 'still being' "$SANDBOX/o" | sed 's/1/yes/')|$same"
assert_contains "…and the next long one again" "$out" 'still being refreshed'
git init -q "$UMB/bare"; echo 'bare x' >>"$UMB/repos.txt"; later; say "$UMB" >/dev/null; later; : >"$SANDBOX/hang"
begun; out=$(HI_CLONES_WAIT=1 say "$UMB" noorigin); rm "$SANDBOX/hang"; wait $a; quiet
assert_contains "a clone with no origin does not hide how old the others are" "$out" 'the oldest: last refreshed '
git -C "$UMB" checkout -q repos.txt; rm -rf "$UMB/bare"
# After a dead network the wait is 10 seconds, whatever longer one is set: the message is through while it still hangs.
later; : >"$SANDBOX/down"; say "$UMB" >/dev/null; later; : >"$SANDBOX/hang"; rm "$SANDBOX/down"
begun; HI_CLONES_WAIT=1 say "$UMB" try >/dev/null; : >"$SANDBOX/down"; rm "$SANDBOX/hang"; wait $a; quiet
assert_eq "a dead network: the end of one more try is no news to a session" '' "$(say "$UMB" try)"
later; : >"$SANDBOX/hang"; rm "$SANDBOX/down"
HI_CLONES_WAIT=600 say "$UMB" again >"$SANDBOX/o" & a=$!
n=0; while kill -0 $a 2>/dev/null && [ $((n += 1)) -lt 600 ]; do sleep 0.1; done
kill -0 $a 2>/dev/null && r=held || r=through
rm "$SANDBOX/hang"; wait $a; quiet
assert_eq "hangs again after a dead network: not held for the whole limit" through "$r"
assert_contains "…and told so" "$(cat "$SANDBOX/o")" 'still being refreshed'
later; mkdir -p "$(ls -d "$STATE"/*/ | sed -n 1p)lock"; for d in "$STATE"/*/lock; do echo 1 >"$d/at"; echo 999999999 >"$d/pid"; done
push alpha v10; say "$UMB" >/dev/null
assert_eq "a dead pass's lock is taken over" v10 "$(cat "$UMB/alpha/f")"
later; for d in "$STATE"/*/; do mkdir "${d}lock"; echo 1 >"${d}lock/at"; echo $$ >"${d}lock/pid"; done
push alpha v10b; say "$UMB" >/dev/null
assert_eq "…and waited for, when its pid is another process's by now" v10b "$(cat "$UMB/alpha/f")"
later; assert_contains "a refresh that could not run: told" "$(TMPDIR=$SANDBOX/none say "$UMB" full)" 'The refresh failed'
later; push alpha new other; : >"$SANDBOX/hang"; HI_CLONES_WAIT=1 say "$UMB" >/dev/null
n=0; while [ "$(calls)" -lt 2 ] && [ $((n += 1)) -lt 600 ]; do sleep 0.1; done
echo mine >"$UMB/alpha/f"; was=$(git -C "$UMB/alpha" rev-parse HEAD); rm "$SANDBOX/hang"; quiet
assert_eq "edited while the refresh ran on: the clone does not move" "$was mine" "$(git -C "$UMB/alpha" rev-parse HEAD) $(cat "$UMB/alpha/f")"
git -C "$UMB/alpha" checkout -q f
later; : >"$SANDBOX/refuse"; echo mine >"$UMB/beta/f"
assert_contains "refused beside local work: both told" "$(say "$UMB" days)" 'Left as they are, for local work or no known trunk: beta ('
assert_eq "still refused: not told again" '' "$(say "$UMB" days)"
for r in "$STATE"/*/result; do awk -F'\t' -v OFS='\t' -v t="$(($(date +%s) - 200000))" 'NR > 1 { $2 = t } 1' "$r" >"$r.t" && mv "$r.t" "$r"; done
out=$(say "$UMB" days)
assert_contains "…until the clones are far older than it was told" "$out" 'alpha (last refreshed 2 days ago'
assert_not_contains "…and a clone with local work is not named again with them" "$out" 'Left as they are'
git -C "$UMB/beta" checkout -q f
rm "$SANDBOX/refuse"
mkclone gamma gamma; echo 'gamma git@forge.test:gamma.git' >>"$UMB/repos.txt"; git -C "$UP/gamma.git" branch -m main trunk
later; assert_contains "a trunk the remote renamed: told, not taken for current" "$(say "$UMB")" 'gamma (last'
git -C "$UMB/gamma" config fetch.prune true; later; say "$UMB" >/dev/null; later
assert_contains "…and still so when git pruned its ref" "$(say "$UMB" pruned)" 'gamma (last'
git -C "$UMB/gamma" commit -q --allow-empty -m mine; later; b=$(snap "$UMB/gamma"); out=$(say "$UMB" pruned2)
assert_contains "…but a commit of its own there is local work: named" "$out" 'gamma (commits'
assert_eq "…and not fetched" "$b" "$(snap "$UMB/gamma")"
git -C "$UMB" checkout -q repos.txt
later; : >"$SANDBOX/refuse"
assert_contains "refused by the remote: told" "$(say "$UMB" r)" 'alpha (last refreshed '
rm "$SANDBOX/refuse"

# --- one repository alone ---
git clone -q "$UP/beta.git" "$SANDBOX/lone"; git -C "$SANDBOX/lone" remote set-url origin git@forge.test:beta.git
later; push beta v11
assert_eq "one repository: fresh, silent" "|v11" "$(say "$SANDBOX/lone")|$(cat "$SANDBOX/lone/f")"
later; echo mine >"$SANDBOX/lone/f"
assert_eq "one repository: the person's own work there is no news" "|0" "$(say "$SANDBOX/lone")|$(calls)"

git -C "$SANDBOX/lone" checkout -q f; echo 'x y' >"$SANDBOX/repos.txt"; later; push beta v12; say "$SANDBOX/lone" >/dev/null
assert_eq "a repos.txt above it in a folder that is no checkout: fresh all the same" v12 "$(cat "$SANDBOX/lone/f")"
echo 'elsewhere/alpha git@forge.test:alpha.git' >"$SANDBOX/repos.txt"; later; b=$(snap "$SANDBOX/lone"); say "$SANDBOX/lone" >/dev/null
assert_eq "…but one that a list of clones there leaves out stays" "$b" "$(snap "$SANDBOX/lone")"
printf 'umb\r\n' >"$SANDBOX/repos.txt"; later; say "$SANDBOX/lone" >/dev/null
assert_eq "…a list with no addresses too" "$b" "$(snap "$SANDBOX/lone")"
rm "$SANDBOX/repos.txt"

# --- turned off, and what is not a place ---
later; mkdir -p "$UMB/.claude"; echo '{"clones":{"refresh":false}}' >"$UMB/.claude/highness.json"
say "$UMB" >/dev/null; assert_eq "a team turns it off" 0 "$(calls)"
echo '{"clones":{"refresh":true}}' >"$UMB/.claude/highness.local.json"
later; say "$UMB" >/dev/null; assert_eq "…over a local file's yes" 0 "$(calls)"
rm "$UMB/.claude/highness.local.json"
echo '{"clones":{"refresh":true}}' >"$UMB/.claude/highness.json"
mkdir -p "$XDG_CONFIG_HOME/highness"; echo '{"clones":{"refresh":false}}' >"$XDG_CONFIG_HOME/highness/config.json"
later; say "$UMB" >/dev/null; assert_eq "a person turns it off, over the team's yes" 0 "$(calls)"
rm "$XDG_CONFIG_HOME/highness/config.json" "$UMB/.claude/highness.json"
later; CLAUDE_CODE_ENTRYPOINT=sdk-cli say "$UMB" >/dev/null; assert_eq "a headless run refreshes nothing" 0 "$(calls)"
out=$(say "$SANDBOX"); assert_eq "outside any repository: silent" "0|" "$?|$out"
echo "../lone x" >>"$UMB/repos.txt"; later; b=$(snap "$SANDBOX/lone"); out=$(say "$UMB")
assert_contains "a listed clone outside the folder: named" "$out" 'outside this folder'
assert_eq "…and as it was" "$b" "$(snap "$SANDBOX/lone")"

# --- a failure never holds or loses the message ---
cmd=$(jq -r '.hooks.UserPromptSubmit[0].hooks[0].command' "$HERE/../hooks/hooks.json")
P="$SANDBOX/broken"; mkdir -p "$P/lib"; echo 'if then (' >"$P/lib/clones.sh"
out=$(cd "$UMB" && printf '{}' | CLAUDE_PLUGIN_ROOT="$P" bash -c "$cmd" 2>&1); rc=$?
assert_eq "a broken script: exit 0 (2 would drop the message), no output" "0|" "$rc|$out"
later; : >"$SANDBOX/file"; : >"$SANDBOX/hang"
out=$(HIGHNESS_STATE="$SANDBOX/file" say "$UMB"); rc=$?
assert_eq "no place to write: goes on without waiting" "0|" "$rc|$out"
rm "$SANDBOX/hang"

assert_summary
