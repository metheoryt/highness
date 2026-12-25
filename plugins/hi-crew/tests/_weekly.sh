# _weekly.sh: the shared start of the weekly_*_test.sh files (lib/weekly.sh, highness#601). Transcripts are written
# by hand; the model and gh are fakes on PATH: `claude` answers each of the four prompts with a file,
# `gh` keeps issues in files. The rest is the real thing.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
L="$HERE/../lib"; WK="$L/weekly.sh"; R="$L/register.sh"
command -v jq >/dev/null || { echo '  skip: no jq'; exit 0; }
T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
T=$(cd "$T" && pwd -P)
export HIGHNESS_STATE="$T/state" HIGHNESS_CONFIG="$T/config.json" XDG_CONFIG_HOME="$T/xdg" G="$T/gh" FAKE="$T/fake" HI_NOW=2000000000 HI_MEET_DIRS="$T/claude"
export ORCA_TERMINAL_HANDLE=term_a HI_GUARD="$T/none" HI_WT_SH="$T/no-wt.sh" HI_CLAUDE_DIRS="$T/none"
unset CLAUDE_CONFIG_DIR HI_JOB HI_HOLD_HOOK HIGHNESS_NOW ORCA_AGENT_SESSION_ID CLAUDE_CODE_SESSION_ID
fail=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; fail=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1: got [$2] want [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1: [$3] not in [$2]" ;; esac; }
hasnt() { case "$2" in *"$3"*) no "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac; }
finish() { echo; [ "$fail" = 0 ] && echo "$1: all passed" || echo "$1: FAILED"; exit "$fail"; }

mkdir -p "$T/bin" "$T/claude/projects/p"
cat >"$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$G/calls"
[ ! -f "$G/down" ] || { echo 'HTTP 502' >&2; exit 1; }
q=''; repo=''; body=''; title=''; prev=''
for a in "$@"; do case "$prev" in --jq) q=$a ;; -R) repo=$a ;; --body-file) body=$a ;; --title) title=$a ;; esac; prev=$a; done
[ "$body" != - ] || { body=$G/stdin; cat >"$body"; }
file() { echo "$G/$(echo "$1" | tr / _).json"; }
set_() { f=$(file "$repo"); jq --argjson n "$1" "map(if .number == \$n then $2 else . end)" "$f" >"$f.n" && mv "$f.n" "$f"; }
case "$1 $2" in
  api\ *)
    path=''; for a in "$@"; do case "$a" in repos/*) path=${a#repos/} ;; esac; done
    f=$(file "${path%%/issues*}"); [ -f "$f" ] || { echo 'HTTP 404' >&2; exit 1; }
    case "${path#*/issues}" in
      /*) n=${path##*/}; jq -e --argjson n "$n" '.[] | select(.number == $n)' "$f" | if [ -n "$q" ]; then jq -r "$q"; else cat; fi ;;
      *) jq '[.[] | select(.state == "open")]' "$f" ;;
    esac ;;
  'repo view') cat "$G/vis" 2>/dev/null || echo PRIVATE ;;
  'issue comment') cp "$body" "$G/comment-$3" ;;
  'issue reopen') set_ "$3" '.state = "open"' ;;
  'issue create')
    f=$(file "$repo"); n=$(jq '(map(.number) | max // 0) + 1' "$f")
    jq --argjson n "$n" --arg t "$title" --rawfile b "$body" '. + [{number: $n, title: $t, body: $b, state: "open", author_association: "OWNER", labels: [], html_url: "x"}]' "$f" >"$f.n" && mv "$f.n" "$f"
    echo "https://github.com/$repo/issues/$n" ;;
esac
EOF
# claude: the reply is $FAKE/<faults|rules|ideas|sheet>, with no `sheet` file what the jq program $FAKE/weigh makes of the lines, else all of them; in it @word stands for the name (`n`) of the shape or
# case of the input that has the word.
cat >"$T/bin/claude" <<'EOF'
#!/usr/bin/env bash
case "$*" in *'which faults'*|*'faults keep hitting'*) k=faults ;; *'no longer pay'*) k=rules ;; *'you weigh them'*) k=sheet ;; *) k=ideas ;; esac
cat >"$FAKE/$k.in"; printf '%s\n' "$@" >"$FAKE/$k.args"; echo "$k" >>"$FAKE/calls"
[ ! -f "$FAKE/down" ] || { echo 'no such model' >&2; exit 1; }
if [ -f "$FAKE/$k" ]; then r=$(cat "$FAKE/$k")
else r=$(sed -n 's/^{"n"/&/p' "$FAKE/$k.in" | jq -cs "$(cat "$FAKE/weigh" 2>/dev/null || echo '{lines: map({is: .n, worth: "worth it: \(.n)"})}')"); fi
for w in $(printf '%s' "$r" | grep -o '@[a-z]*' | sort -u); do
  n=$(grep '^{"n":' "$FAKE/$k.in" | grep -- "${w#@}" | sed -n 's/^{"n":"\([a-z0-9]*\)".*/\1/p' | sed -n 1p)
  r=${r//$w/${n:-none}}
done
jq -nc --arg r "$r" '{type: "result", is_error: false, result: $r, total_cost_usd: 0.5, usage: {input_tokens: 1000, output_tokens: 10}}'
EOF
chmod +x "$T/bin/gh" "$T/bin/claude"; export PATH="$T/bin:$PATH"

# A project: an umbrella of one clone, and a directory that is none of it.
mkdir -p "$T/um"; printf 'api https://github.com/acme/api\n' >"$T/um/repos.txt"
for d in um um/api other; do git init -q "$T/$d"; git -C "$T/$d" remote add origin "https://github.com/acme/${d##*/}.git"; done
git -C "$T/um/api" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
none() { echo '{"faults": [], "ease": []}' >"$FAKE/faults"; echo '{"drops": []}' >"$FAKE/rules"; echo '{"ideas": [], "dropped": []}' >"$FAKE/ideas"; }
reset() {
  rm -rf "${T:?}/state" "${T:?}/fake" "${T:?}/gh" "$T"/claude/projects/p/*; mkdir -p "$FAKE" "$G"
  echo '[]' >"$G/acme_api.json"; echo '{}' >"$HIGHNESS_CONFIG"; none; HI_NOW=2000000000
}
at() { jq -nr --argjson t "$((HI_NOW - ${1:-1} * 86400))" '$t | todate'; }
P=0
# failed <session> <cwd> <message> [<call id>] [<days ago>] [<command>]: a session with one failed call
failed() {
  P=$((P + 1))
  jq -nc --arg c "$2" --arg m "$3" --arg i "${4:-call$P}" --arg at "$(at "${5:-1}")" --arg cmd "${6:-do it}" '
    {type: "assistant", cwd: $c, timestamp: $at, message: {content: [{type: "tool_use", id: $i, name: "Bash", input: {command: $cmd}}]}},
    {type: "user", cwd: $c, timestamp: $at, message: {content: [{type: "tool_result", tool_use_id: $i, is_error: true, content: $m}]}}' >>"$T/claude/projects/p/$1.jsonl"
}
# typed <session> <cwd> <words>
typed() { jq -nc --arg c "$2" --arg p "$3" --arg at "$(at 1)" '{type: "user", cwd: $c, timestamp: $at, origin: {kind: "human"}, message: {role: "user", content: $p}}' >>"$T/claude/projects/p/$1.jsonl"; }
fault() { jq -nc --arg o "$1" --arg h "${2:-tool}" --arg d "${3:-}" --arg t "${4:-The gate refuses the plain command}" '{of: ($o | split(" ")), title: $t, cause: "The instruction still names the plain command.", change: "Name the wrapper instead.", how: $h, displaces: (if $d == "" then null else $d end), repo: "acme/api"}'; }
shut() { jq --arg a "$1" --arg r "${2:-completed}" '.[0] += {state: "closed", closed_at: $a, state_reason: $r}' "$G/acme_api.json" >"$G/n" && mv "$G/n" "$G/acme_api.json"; }
faults() { jq -cs '{faults: ., ease: []}' >"$FAKE/faults"; }
run() { bash "$WK" run "$@" "$T/um" 2>&1; }
logged() { bash "$R" log read | jq -c "select(.crew == \"$1\")"; }
issues() { jq -r "${1:-length}" "$G/acme_api.json"; }
WS=/gone/workspaces/api
cd "$T/um" || exit 1   # not in a worker's workspace, where an answer is refused
reset
