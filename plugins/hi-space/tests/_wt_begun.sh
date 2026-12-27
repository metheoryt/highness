# _wt_begun.sh — the shared start of the wt_begun*_test.sh files (lib/wt.sh begun, wt-begun.sh); split so they run at once.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_assert.sh"
. "$HERE/_sandbox.sh"
. "$HERE/_wt_fixture.sh"
REG="$HERE/../lib/register.sh"; ST="$XDG_STATE_HOME/highness"; export HIGHNESS_CONFIG="$SANDBOX/user.json"; echo '{}' >"$HIGHNESS_CONFIG"
NOW=$(date +%s); DAY=86400
# begun <days from now> [args]: the search over the repo as it would run then.
begun() { local d=$1; shift; (cd "$R" && HI_NOW=$((NOW + d * DAY)) bash "$WT" begun "$@" 2>&1); }
did() { printf '%s\n' "$1" | awk -F'\t' -v t="$2" 'index($3, t) { print $1 }'; }
reg() { bash "$REG" "$@"; }
found() { reg list | jq -c 'select(.source == "trace")'; }
of() { found | jq -r --arg b "$1" "select(.branch == \$b) | $2"; }
ended() { reg log read --kind decision | jq -r --arg b "$1" 'select(.facts.branch == $b) | "\(.state) \(.result // .by // "person")"' | tail -1; }
pr() { printf '[{"state":"%s","number":%s,"headRefOid":"%s"}]\n' "$2" "$3" "$4" >"$FX/prs/$(printf '%s' "$1" | tr / _).json"; }
# mine <branch> <n> <days from now it was touched> [<head>]: the person's open pull request.
mine() { jq -n --arg b "$1" --argjson n "$2" --argjson t $((NOW + $3 * DAY)) --arg h "${4:-x}" '[{state: "OPEN", number: $n, headRefName: $b, headRefOid: $h, url: "https://github.com/acme/app/pull/\($n)", isCrossRepository: false, updatedAt: ($t | todate)}]' >"$FX/prs/.json"; }
branch() { git -C "$R" checkout -q -b "$1" origin/main; echo "$1" >"$R/$1.txt"; git -C "$R" add .; git -C "$R" commit -qm "$1"; git -C "$R" checkout -q main; }
# squash <branch>: it lands as another commit, and the trunk moves on over the same file.
squash() { git -C "$R" merge -q --squash "$1" >/dev/null; git -C "$R" commit -qm sq; echo on >>"$R/$1.txt"; git -C "$R" commit -qam on; git -C "$R" push -q origin main; }
mk_repo; git -C "$R" config user.email t@t
