#!/usr/bin/env bash
# lib/config.sh: repo file over user overlays over the user top level; --user reads the top level only.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
C="$ROOT/lib/config.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
fail=0
check() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got [$2] want [$3]"; fail=1; fi; }
export HIGHNESS_CONFIG="$T/user.json"
cat >"$HIGHNESS_CONFIG" <<'JSON'
{"x": "top", "deny": ["u"],
 "repos": {"acme": {"x": "owner", "deny": ["o"]},
           "acme/shop": {"x": "repo", "deny": ["r"]}}}
JSON
repo() { mkdir -p "$T/$1" && git -C "$T/$1" init -q && git -C "$T/$1" remote add origin "$2"; }
repo shop   'git@github.com:Acme/Shop.git'
repo other  'https://git.example.org/acme/other'
repo ssh    'ssh://git@host:2222/acme/shop.git'
repo mine   'git@github.com:someone/thing.git'
mkdir -p "$T/plain"
g() { (cd "$T/$1" && bash "$C" "${@:2}"); }

check 'owner/repo overlay wins over owner and top'      "$(g shop get .x)"  repo
check 'owner overlay for another repo of the owner'     "$(g other get .x)" owner
check 'ssh:// url with a port parses'                   "$(g ssh get .x)"   repo
check 'no overlay for an unrelated origin'              "$(g mine get .x)"  top
check 'outside a repo: top level'                       "$(g plain get .x)" top
check '--user ignores overlays'                         "$(g shop get --user .x)" top
check 'list adds up overlays then top'                  "$(g shop list .deny | tr '\n' ' ')" 'r o u '
mkdir -p "$T/shop/.claude" && printf '{"x":"team","deny":["t"]}' >"$T/shop/.claude/highness.json"
check 'repo file wins over every overlay'               "$(g shop get .x)"  team
check 'list: repo file first'                           "$(g shop list .deny | tr '\n' ' ')" 't r o u '
check '--personal: overlays, never the repo file'       "$(g shop get --personal .x)" repo
check '--personal list: overlays then top, no repo file' "$(g shop list --personal .deny | tr '\n' ' ')" 'r o u '
check '--personal: the owner overlay'                   "$(g other list --personal .deny | tr '\n' ' ')" 'o u '
check '--personal: no overlay for an unrelated origin'  "$(g mine list --personal .deny | tr '\n' ' ')" 'u '
check '--personal: outside a repo, the top level'       "$(g plain get --personal .x)" top
check '--personal files: the user file only'            "$(g shop files --personal)" "$HIGHNESS_CONFIG"
check '--user list: the top level only'                 "$(g shop list --user .deny | tr '\n' ' ')" 'u '
if g mine get .nothing >/dev/null; then check 'unset key exits 1' set unset; else check 'unset key exits 1' unset unset; fi

# has: a key set to null counts (a person leaving it to the default on purpose); get does not see it.
cat >"$T/user2.json" <<'JSON'
{"crew": {"model": null}, "repos": {"acme": {"crew": {"agent": null}}}}
JSON
h() { (cd "$T/$1" && HIGHNESS_CONFIG="$T/user2.json" bash "$C" has "$2" >/dev/null); }
if h mine .crew.model; then check 'has: a key set to null' yes yes; else check 'has: a key set to null' no yes; fi
if (cd "$T/mine" && HIGHNESS_CONFIG="$T/user2.json" bash "$C" get .crew.model >/dev/null); then check 'get: null reads unset' set unset; else check 'get: null reads unset' unset unset; fi
printf '{"crew": {"on": false, "empty": "", "up": true}, "repos": {"acme": {"crew": {"on": true, "up": false}}}}' >"$T/user3.json"
g3() { (cd "$T/$1" && HIGHNESS_CONFIG="$T/user3.json" bash "$C" get "$2"); }
check 'get: false prints false and exits 0'             "$({ g3 mine .crew.on; echo "rc=$?"; } | tr '\n' ' ')" 'false rc=0 '
check 'get: an owner overlay true wins over a top false' "$(g3 other .crew.on)" true
check 'get: an owner overlay false wins over a top true' "$(g3 other .crew.up)" false
check 'get: an empty string is a value'                 "$({ g3 mine .crew.empty; echo "rc=$?"; } | tr '\n' ' ')" ' rc=0 '
if g3 mine .crew.off >/dev/null; then check 'get: absent next to false reads unset' set unset; else check 'get: absent next to false reads unset' unset unset; fi
if h mine .crew.agent; then check 'has: an absent key' yes no; else check 'has: an absent key' no no; fi
if h other .crew.agent; then check 'has: through an owner overlay' yes yes; else check 'has: through an owner overlay' no yes; fi
if h mine .nothing.deeper; then check 'has: under an absent parent' yes no; else check 'has: under an absent parent' no no; fi
if (cd "$T/other" && HIGHNESS_CONFIG="$T/user2.json" bash "$C" has --personal .crew.agent >/dev/null); then check 'has --personal: through an owner overlay' yes yes; else check 'has --personal: through an owner overlay' no yes; fi
if (cd "$T/other" && HIGHNESS_CONFIG="$T/user2.json" bash "$C" has --user .crew.agent >/dev/null); then check 'has --user: not through an overlay' yes no; else check 'has --user: not through an overlay' no no; fi

# An umbrella: a checkout with the team file and a repos.txt listing the clones inside it. A child
# clone with no file of its own takes the umbrella's; one the umbrella does not list takes none.
U="$T/umb"; repo umb 'git@github.com:someone/umb.git'
mkdir -p "$U/.claude" && printf '{"x":"umbrella","deny":["m"]}' >"$U/.claude/highness.json"
printf '# clones\nlisted/ git@github.com:someone/listed.git\r\n\nmine git@github.com:someone/mine2.git\n' >"$U/repos.txt"
repo umb/listed   'git@github.com:someone/listed.git'
repo umb/unlisted 'git@github.com:someone/unlisted.git'
repo umb/mine     'git@github.com:someone/mine2.git'
mkdir -p "$U/listed/src" "$U/mine/.claude" && printf '{"x":"own"}' >"$U/mine/.claude/highness.json"
UP=$(cd "$U" && pwd -P)
check 'umbrella: a listed child clone takes its file'   "$(g umb/listed get .x)" umbrella
check 'umbrella: from a subdirectory of the clone too'  "$(g umb/listed/src get .x)" umbrella
check 'umbrella: files names it'                        "$(g umb/listed files | head -1)" "$UP/.claude/highness.json"
check 'umbrella: root is the umbrella'                  "$(g umb/listed root)" "$UP"
check 'umbrella: an unlisted clone takes none'          "$(g umb/unlisted get .x)" top
if g umb/unlisted root >/dev/null; then check 'umbrella: unlisted root exits 1' 0 1; else check 'umbrella: unlisted root exits 1' 1 1; fi
check "umbrella: a clone's own file wins"               "$(g umb/mine get .x)" own
check 'umbrella: root of a clone with its own file'     "$(g umb/mine root)" "$(cd "$U/mine" && pwd -P)"
check '--user ignores the umbrella file'                "$(g umb/listed get --user .x)" top
check 'umbrella: root itself takes its own file'        "$(g umb get .x)" umbrella
# A linked worktree of the child clone, made elsewhere: its main checkout is the listed clone.
git -C "$U/listed" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$U/listed" worktree add -q "$T/listed-wt" 2>/dev/null
check "umbrella: a worktree of a listed clone takes it" "$(g listed-wt get .x)" umbrella
# umbrella.dir: the listed dirs live under a subdirectory the umbrella's file names.
V="$T/umb2"; repo umb2 'git@github.com:someone/umb2.git'
mkdir -p "$V/.claude" "$V/repos" && printf '{"x":"umbrella2","umbrella":{"dir":"repos/"}}' >"$V/.claude/highness.json"
printf 'api git@github.com:someone/api.git\n' >"$V/repos.txt"
repo umb2/repos/api 'git@github.com:someone/api.git'
repo umb2/api       'git@github.com:someone/api.git'
check 'umbrella.dir: a clone under it takes the file'   "$(g umb2/repos/api get .x)" umbrella2
check 'umbrella.dir: the same name beside it does not'  "$(g umb2/api get .x)" top
# Not a checkout: a plain directory with both files that lists the clone is no umbrella.
mkdir -p "$T/plaindir/.claude" && printf '{"x":"planted"}' >"$T/plaindir/.claude/highness.json"
printf 'kid\n' >"$T/plaindir/repos.txt"; repo plaindir/kid 'git@github.com:someone/kid.git'
check 'umbrella: a plain directory is not one'          "$(g plaindir/kid get .x)" top
# The umbrella's file sits in the repo file's place: it wins over the person's overlay for the clone.
printf '{"x":"top","repos":{"someone/listed":{"x":"overlay"}}}' >"$T/user3.json"
check "umbrella: its file wins over the clone's overlay" "$(cd "$U/listed" && HIGHNESS_CONFIG="$T/user3.json" bash "$C" get .x)" umbrella

# trusted: only an umbrella the person names under `umbrellas` in their own file (highness#393). Any
# clone can commit a repos.txt, so looking like an umbrella proves nothing.
says() { (cd "$T/$1" && HIGHNESS_CONFIG="$T/trust.json" bash "$C" trusted); }   # <dir>
trust() { # <name> <dir> <umbrellas, JSON> <want exit>
  jq -n --argjson u "$3" '{umbrellas: $u}' >"$T/trust.json"
  says "$2" >/dev/null; check "trusted: $1" "$?" "$4"
}
ln -s "$U" "$T/umb-link"
git -C "$U" add .claude repos.txt
git -C "$U" -c user.email=t@t -c user.name=t commit -q -m init
git -C "$U" worktree add -q "$T/umb-wt" 2>/dev/null
printf 'kid\n' >"$U/mine/repos.txt"   # a clone nested in the umbrella that looks like one itself
trust 'an umbrella not named'          umb          '[]'                      3
trust 'another root named'             umb          "[\"$T/umb2\"]"           3
trust 'the named root'                 umb          "[\"$U\"]"                0
trust 'from a subdirectory of it'      umb/.claude  "[\"$U\"]"                0
trust 'a child clone it lists'         umb/listed   "[\"$U\"]"                0
trust 'a worktree of that child'       listed-wt    "[\"$U\"]"                0
trust 'a trailing slash'               umb          "[\"$U/\"]"               0
trust 'named through a symlink'        umb          "[\"$T/umb-link\"]"       0
trust 'entered through a symlink'      umb-link     "[\"$U\"]"                0
trust 'a missing root before it'       umb          "[\"$T/gone\", \"$U\"]"   0
trust 'a workspace of it'              umb-wt       "[\"$U\"]"                0
trust 'a workspace, nothing named'     umb-wt       '[]'                      3
trust 'only its workspace named'       umb          "[\"$T/umb-wt\"]"         3
trust 'a clone nested in it'           umb/mine     "[\"$U\"]"                3
trust 'a clone beside it'              mine         "[\"$U\"]"                1
trust 'a directory above it named'     umb          "[\"$T\"]"                3
trust 'a relative entry never counts'  umb          '[".", "", "../umb"]'     3
trust 'not a list'                     umb          "\"$U\""                  3
HOME="$T" trust 'a ~ entry'            umb          '["~/umb/"]'              0
# Neither the umbrella's own file nor an overlay, which a remote name picks, can name one.
printf '{"umbrellas":["%s"]}' "$U/mine" >"$U/mine/.claude/highness.json"
trust 'named by its own file'          umb/mine     '[]'                      3
printf '{"repos":{"someone":{"umbrellas":["%s"]}}}' "$U" >"$T/trust.json"
says umb >/dev/null; check 'trusted: named by an overlay' "$?" 3
# A directory whose .git points at the named umbrella's is not one of its workspaces.
mkdir -p "$T/planted/.claude" && printf '{}' >"$T/planted/.claude/highness.json"
printf 'kid\n' >"$T/planted/repos.txt"; printf 'gitdir: %s/.git\n' "$UP" >"$T/planted/.git"
trust 'a planted .git file'            planted      "[\"$U\"]"                3
# Exit 3 says what to add: the main checkout, beside the roots already named, and the file.
jq -n --arg o "$T/umb2" '{umbrellas: [$o]}' >"$T/trust.json"
out=$(says umb-wt)
check 'trusted: exit 3 says it in one line' "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 1
case "$out" in *"\"umbrellas\": [\"$T/umb2\", \"$UP\"]"*) got=yes ;; *) got=$out ;; esac
check 'trusted: exit 3 gives the line, keeping what is named' "$got" yes
case "$out" in *"$T/trust.json"*) got=yes ;; *) got=$out ;; esac
check 'trusted: exit 3 names the file' "$got" yes
rm -f "$T/trust.json"
out=$(HOME=$(cd "$T" && pwd -P) says umb)
case "$out" in *'"umbrellas": ["~/umb"]'*) got=yes ;; *) got=$out ;; esac
check 'trusted: under the home the line is short; no file yet' "$got" yes
# A no, in the same file: from then on it is a clone like any other, with nothing more to say.
jq -n --arg u "$T/umb-link/" '{umbrellas_declined: [$u]}' >"$T/trust.json"
out=$(says umb-wt); check 'trusted: declined: a clone, nothing said' "$?|$out" '1|'
jq -n --arg u "$U" '{umbrellas: [$u], umbrellas_declined: [$u]}' >"$T/trust.json"
says umb >/dev/null; check 'trusted: named and declined: named' "$?" 0
trust 'the named root again'          umb          "[\"$U\"]"                0
check 'trusted: a named root: nothing said' "$(says umb)" ''
# path: a configured file as an absolute path. Under an umbrella a relative one is the umbrella's,
# though the clone has a file of the same name (highness#692).
PF="$T/path.json"; printf '{}' >"$PF"
p() { (cd "$T/$1" && HIGHNESS_CONFIG="$PF" bash "$C" path "$2" 2>/dev/null); }
prc() { p "$1" "$2" >/dev/null; echo $?; }
top_of() { (cd "$T/$1" && git rev-parse --show-toplevel); }
printf '{"docs":{"conventions":"docs/writing.md"}}' >"$U/.claude/highness.json"
mkdir -p "$U/docs" "$U/listed/docs"
echo team >"$U/docs/writing.md"; echo clone >"$U/listed/docs/writing.md"
check "path: from a listed clone, the umbrella's file"  "$(cat "$(p umb/listed .docs.conventions)")" team
check 'path: from a subdirectory of the clone'          "$(p umb/listed/src .docs.conventions)" "$UP/docs/writing.md"
check 'path: from a worktree of the clone'              "$(p listed-wt .docs.conventions)" "$UP/docs/writing.md"
check 'path: from the umbrella itself'                  "$(p umb .docs.conventions)" "$UP/docs/writing.md"
printf '{"repos":{"someone":{"reflect":{"where":"docs/where.md"}}}}' >"$PF"
check "path: the person's overlay takes the same base"  "$(p umb/listed .reflect.where)" "$UP/docs/where.md"
mkdir -p "$U/listed/.claude"
printf '{"docs":{"conventions":"docs/mine.md"}}' >"$U/listed/.claude/highness.local.json"
check "path: a clone's local file takes the same base"  "$(p umb/listed .docs.conventions)" "$UP/docs/mine.md"
rm "$U/listed/.claude/highness.local.json"
printf '{"docs":{"conventions":"own.md"}}' >"$U/mine/.claude/highness.json"
check "path: a clone's own file is relative to it"      "$(p umb/mine .docs.conventions)" "$UP/mine/own.md"
printf '{"a":"rel.md","home":"~/n/x.md","abs":"/n/x.md","drive":"C:/n/x.md","drive2":"C:\\\\n\\\\x.md","empty":""}' >"$PF"
mkdir -p "$T/umb/unlisted/deep"
check 'path: no team file: the git toplevel'            "$(p umb/unlisted/deep .a)" "$(top_of umb/unlisted)/rel.md"
git -C "$U/unlisted" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$U/unlisted" worktree add -q "$T/unlisted-wt" 2>/dev/null
check 'path: no team file: the worktree, not its main'  "$(p unlisted-wt .a)" "$(top_of unlisted-wt)/rel.md"
check 'path: ~/ is the home directory'                  "$(p umb/listed .home)" "$HOME/n/x.md"
check 'path: an absolute path as it is'                 "$(p umb/listed .abs)" /n/x.md
check 'path: a Windows drive path as it is, /'          "$(p umb/listed .drive)" C:/n/x.md
check 'path: a Windows drive path as it is, \'          "$(p umb/listed .drive2)" 'C:\n\x.md'
check 'path: unset exits 1'                             "$(prc umb/listed .nothing)" 1
check 'path: empty exits 1'                             "$(prc umb/listed .empty)" 1
mkdir -p "$T/norepo"
check 'path: relative outside a repo exits 2'           "$(prc norepo .a)" 2

exit $fail
