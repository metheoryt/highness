#!/usr/bin/env bash
# What is addressed to the person is in their language (lib/words.sh, highness#693): what a worker writes for them, the
# words around it and what the watch writes itself, shown with --for-person. What a script reads, and everything with no
# language set, stays as it was.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_inbox.sh"
L="$HERE/../lib"; R="$L/words/russian.json"
unset HIGHNESS_NOW
ru() { jq -c '.session.language = "Russian"' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"; }
SAY=$(HERE=$L; . "$L/words.sh"; printf '%s' "$JQ_SAY")
say() { jq -rR --argjson words "$(jq -c . "$R")" "$SAY say"; }   # a text a line
# latin <text>: the English words left in it, without commands with their <places>, paths, ids and what a test names as a name.
latin() { printf '%s\n' "$1" | sed -E 's/crew\.sh [a-z-]+( (show|answer|seen|action-show))?( --head)?//g; s/<[^<>]*>//g; s#https?://[^ ]*##g; s#/[A-Za-z][^ ]*##g; s/[a-z]*-?[0-9a-f]{8,}[0-9-]*//g; s/K-[0-9]|--head|HEAD|Orca|Claude|ctx_[a-z]|o\/r#7|values\.md//g' \
  | grep -oE '[A-Za-z]{2,}' | LC_ALL=C sort -u | tr '\n' ' '; }

# --- the table
check 'each pair is two texts with the same holes' "$(jq -r '.[] | select((length != 2) or (map([scan("\\{[0-9]\\}|<[0-9]>")] | sort) | .[0] != .[1])) | .[0]' "$R")" ''
check 'none stands in the way of a later one' "$(jq -r '.[] | select(.[0] | contains("\n") | not) | map(gsub("\\{(?<n>[0-9])\\}|<(?<m>[0-9])>"; "X\(.n // .m)")) | join("\t")' "$R" >"$T/two"
  cut -f1 "$T/two" | say | paste -d '\t' "$T/two" - | awk -F'\t' '$2 != $3 { print $1 }')" ''
check 'and stands there once' "$(jq -r 'map(.[0]) | group_by(.)[] | select(length > 1) | .[0]' "$R")" ''
# The scripts with their quoting taken off, so that a text reads as it is written.
cat "$L"/*.sh | sed -e "s/'\"'\"'/'/g" -e 's/\\"/"/g' -e 's/\\`/`/g' -e "s/\\\\u0027/'/g" >"$T/lib"
# A part stands in them whole, or in at most three pieces where a script puts it together (a plural, a word it picks).
gone=$(jq -r '.[] | .[0] | splits("\\{[0-9]\\}|<[0-9]>|\n") | select(test("[a-z]{3}")) | gsub("^[ ]+|[ ]+$"; "")' "$R" | sort -u | awk '
  NR == FNR { lib = lib $0 "\n"; next }
  { rest = $0; for (n = 0; rest != "" && n < 3; n++) { for (l = length(rest); l > 0 && !index(lib, substr(rest, 1, l)); l--); if (l == 0) break; rest = substr(rest, l + 1) }
    if (rest != "") print }' "$T/lib" -)
check 'nothing in it is written nowhere any more' "$gone" ''

# --- everything the watch may say of a ticket has a pair. Not for the person: plain news, notes, what a worker is told, keys.
cat >"$T/not" <<'EOF'
^(asked|closeout|dialog|hold|pr|unread|tool|slept|waits|skipped|X1X1closeout done) X1
^(cannot tell whether a worker|effort 'X1'|model 'X1'|Orca passes no|no tracker highness reads|whether it carries the label)
^(continue after the|continue, the limit has reset$|the plan's usage limit stopped your last turn|a new Task and Dispatch: |Orca skips its runs |the watch told it to continue$|crew: X1: X1: |the computer (went to sleep|or Orca restarted)|the watch resumed it$|X1: the watch told it to continue$)
^(started by autostart in X1 \(X1\)$|its start was cut off after its worker started; )
^its worker was lost \(X1\) with a question still open
^(branch|workspace): (no temporary file|the root is not|--)
^(no spec file|no temp file|the (root|workspace) is not a directory|this session has no hi-crew Run|someone else holds it|its ticket could not be read; not locked yet)
^(cannot read the state of X1: its|its PR is still open: the issue|its workspace X1 is already gone$|X1 has the issue now: it keeps|X1 is X1, not merged: its|X1 move X1 )
^The worker was (not sent this: its pane|sent this as a new round)
^(tell X1 |the pull request of X1 is X1 already|X1 \(this session asked to hear of it once\)|it serves X1, whose budget|it serves X1 X1, which is|X1, whose budget)
^X1's (session was relaunched, and its|PR is X1)
^[.] Once they have, and it sits idle with no brief
^(groups: |query|s register| )
^(crew\.sh inbox thread X1$|X1: that the message X1 is not delivered could not be kept)
^PR #X1 is X1, but|^its new Dispatch X1X1 is recorded, but [^;]*$|^X1another open ticket|to settle, X1 it now$
EOF
texts() {
  local f; for f in crew lost closeout start pass hold action message answers; do awk -f "$HERE/_watch_texts.awk" "$L/$f.sh"; done
  [ ! -f "$L/promise.sh" ] || awk -f "$HERE/_watch_texts.awk" "$L/promise.sh"
  sed -n '/^run_held_why/,/^}/p' "$L/runs.sh" | sed 's/printf /echo /' | awk -f "$HERE/_watch_texts.awk"
  sed -n '/^_reason_text/,/^}/p' "$L/wt.sh" | awk -f "$HERE/_watch_texts.awk"
}
texts | sed -E -e 's/%s/X1/g' -e 's/\\n$//' -e 's/^crew: (X1|start): //' -e 's/^(start|resume): //' -e 's/^X1: (finished|the watch)/\1/' -e 's/ is keptX1$/ is kept/' | grep -E '[a-zA-Z]+ [a-zA-Z0-9]+ [a-zA-Z0-9]+' | sort -u >"$T/texts"
[ "$(grep -c . "$T/texts")" -gt 100 ] && ok 'the texts of the watch are found' || no "only $(grep -c . "$T/texts") texts found"
check 'each has its pair' "$(say <"$T/texts" | paste -d '\t' "$T/texts" - | awk -F'\t' '$1 == $2 { print $1 }' | grep -vE -f "$T/not")" ''
# Those a script puts together from parts, each part with its pair, still need one that fits them whole: English words left are none of ours.
asked() { (PANES=$1; eval "$(sed -n '/^pane_asked()/,/^}/p' "$L/crew.sh")"; pane_list() { [ -n "$PANES" ] && echo "$PANES"; }; die() { printf '%s\n' "${1#resume: }"; exit 2; }; pane_asked K-1 /w "$2"); }
late() { (eval "$(grep '^take_late()' "$L/crew.sh")"; take_late 'workspace w1, dispatch ctx_a'); }
# ours <name> <text> <words of ours it must hold, or the script no longer says it>
ours() { local s; s=$(echo "$2" | say); case "$2" in *"$3"*) ;; *) no "$1: the script said [$2]"; return ;; esac
  check "$1" "$(latin "$(printf '%s' "$s" | sed 's/{"reopening":null}//; s/dispatch//; s/term_[0-9]//g; s/todo//')")" ''; }
ours 'a terminal Orca never named, and it lists none now' "the watch could not resume it: $(asked '' '[]')" 'does not say now'
ours 'one there since' "the watch could not resume it: $(asked '["term_1","term_2"]' '["term_1"]')" 'has term_2.'
ours 'what was there before is not known' "the watch could not resume it: $(asked '["term_1"]' '"unlisted"')" 'has term_1.'
T1='its worker was stopped and its facts closed; the ticket was left as it was, the workspace /w is kept'
ours 'a ticket another took at the same moment' "could not take the ticket ($(late)): $T1" 'was first'
ours 'one moved back' "could not take the ticket (the lock comment failed: 5; moved back to todo): $T1" 'moved back'
ours 'one that could not be read after' "could not take the ticket (the lock comment failed: 5; the ticket was not read after it either, so whether another machine has the ticket is not known: look at it, it was not given back): $T1" 'not given back'
check 'a new one with none would be seen' "$(echo 'its worker went for a walk' | say)" 'its worker went for a walk'
has 'what a tool said is left as it is' "$(echo 'the watch could not resume it: gh: not logged in, loses' | say)" 'gh: not logged in, loses'

# --- a question, written by the worker in the person's language
fresh
RQ='{"title":"Где хранить разбор","opens":"Разбор где-то хранит то, что прочитал; ваш ответ выберет место.","text":"Разбору нужно место, где он держит данные.","takes":"minute","undoable":true,"depends_on":["o/r#7"],
  "points":[{"question":"Файл или таблица?","options":[{"name":"Файл","loses":"скорость на больших данных","leans_on":"values.md"},{"name":"Таблица","loses":"простоту","leans_on":"no rule: скорость vs простота"}],
  "recommended":"Файл","doubt":"Скорость не измерена.","shows":"Страница открывается медленно."}]}'
echo "$RQ" >"$T/rq.json"; bash "$C" ask K-1 "$T/rq.json" >/dev/null; ID=$(id_of question)
PLAIN=$(box --root "$T/root"; box show "$ID"); PCOUNT=$(count)
check 'no language: --for-person translates nothing, and lists each with its first sentence' "$(box --for-person --root "$T/root" | grep -v '^      Разбор где-то хранит'; box show --for-person "$ID")" "$PLAIN"
check 'nor is a worker told anything of one' "$(bash "$C" ask --help | grep -c 'What the person\|what the person reads')" 0
echo "Do it." >"$T/brief"
SPEC=$(bash "$C" spec --key K-1 --title One --brief-file "$T/brief" --root "$T/root" --no-profile 2>/dev/null); has 'its spec is there' "$SPEC" 'Do it.'; hasnt 'nor in its spec' "$SPEC" 'what the person reads in'; hasnt 'and no mark is left there' "$SPEC" '{{LANGUAGE'
ru
check 'with it, the plain form a script reads is the same' "$(box --root "$T/root"; box show "$ID")" "$PLAIN"
S=$(box show --for-person "$ID"); LIST=$(box --for-person --root "$T/root")
has 'a question: its words' "$S" 'Рекомендация: Файл'; has 'the trade-off' "$S" 'правила нет, выбор: скорость или простота'; has 'and whether it can be undone' "$S" 'Потом это можно отменить.'
check 'no English in it but names and commands' "$(latin "$S")" ''
has 'the listing' "$LIST" 'на подпись (1)'; check 'no English there' "$(latin "$LIST")" ''
check 'the count' "$PCOUNT|$(count)|$(box --count --for-person --root "$T/root")" "📥 1 sign|📥 1 sign|📥 1 на подпись"
has 'what an agent is mailed keeps one form' "$(jq -r '.[0].body' "$T/messages")" 'loses: скорость'
has 'the worker is told, in the form' "$(bash "$C" ask --help)" 'Write what the person reads in Russian'
SPEC2=$(bash "$C" spec --key K-1 --title One --brief-file "$T/brief" --root "$T/root" --no-profile 2>/dev/null); has 'the first sentence too' "$SPEC2" 'the first sentence of each (`opens`)'; has 'and in its spec' "$SPEC2" 'Write what the person reads in Russian'
has 'and again after a compaction' "$(jq -nc --arg c "$T/ws" '{cwd: $c}' | bash "$C" reentry | jq -r .hookSpecificOutput.additionalContext)" 'Write what the person reads in Russian'
check 'which is else the same' "$(printf '%s\n' "$SPEC2" | awk '/^- Write what the person reads in/ { s = 1; next } s && /^  / { next } { s = 0; print }')" "$SPEC"
printf '%s' '{"body":"Файл","points":[{"picked":"ФАЙЛ","reply":"файл, конечно"}]}' >"$T/ra"
bash "$C" inbox answer "$ID" "$T/ra" >/dev/null 2>&1; check 'an option is known by its name whatever its capitals' "$(bash "$C" choices K-1 | jq -r '"\(.picked) \(.as_recommended)"')" 'ФАЙЛ true'

sed 's/no rule: скорость vs /No  rule : скорость vs. /' "$T/rq.json" >"$T/rq2.json"; fresh; ru; bash "$C" ask K-1 "$T/rq2.json" >/dev/null
has 'a trade-off in any form the check takes' "$(box show --for-person "$(id_of question)")" 'правила нет, выбор: скорость или простота'

hasnt 'a call for help is mail to an agent while a chat holds the work' "$SPEC2" 'an escalation'
jq -c '.crew.unattended = true' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"; has 'and is for the person when none does' "$(bash "$C" ask --help)" 'So does an escalation'

# --- a step, a report, a finding's frame, a file that cannot be read
fresh; ru
echo '{"title":"Убрать старую таблицу","opens":"Старая таблица занимает место; ваше согласие её удалит.","text":"Её больше никто не читает.","undoable":false,"depends_on":[]}' >"$T/ri.json"
A=$(bash "$C" action K-1 "$T/step.sh" "$T/ri.json"); S=$(box show --for-person "$A")
has 'a step: what a yes does' "$S" 'после вашего «да»'; has 'that it cannot be undone' "$S" 'НЕЛЬЗЯ отменить'; has 'its check' "$S" 'НЕЗАВИСИМО НЕ ПРОВЕРЕНО'
check 'no English in it but names and commands' "$(latin "$S")" ''
has 'and a script still finds it cannot be undone' "$(box show "$A")" 'It CANNOT be undone afterwards.'
echo '{"title":"Готово","opens":"Разбор готов; он заработает, когда вы его включите.","text":"Разбор переписан.","left":"Включить его на сервере.","undoable":true,"depends_on":[]}' >"$T/rr.json"
bash "$C" inbox report K-1 "$T/rr.json" >/dev/null; S=$(box show --for-person "$(id_of report)")
has 'a report: what it leaves' "$S" 'Осталось вам: Включить'; check 'no English in it but names and commands' "$(latin "$S")" ''
echo broken >"$T/state/crew/inbox/K-1/q-broken.json"; has 'a file that cannot be read' "$(box --for-person --root "$T/root")" 'не читается: '

# --- what stands still
stand() { jq -nc --arg t "$1" --arg b "$2" --arg r "$T/root" '{id: "s-1", kind: "stand", ticket: "K-1", root: $r, at: "2026-01-01T00:00:00Z", folder: "stand", cause: "lost x", where: "/w", depends_on: [], title: $t, text: $b}' >"$T/state/crew/inbox/K-1/s-1.json"; }
W='its worker ended its turn 75 min ago with no report and no question: look whether it is stuck'
stand "K-1: $W" "hi-crew watch: $W on https://x/pull/1"; S=$(box show --for-person s-1)
has 'a stall' "$S" 'K-1: агент остановился 75 мин назад'; has 'its text' "$S" 'Наблюдатель: агент остановился'; check 'no English in it but names and commands' "$(latin "$S")" ''
has 'and in the plain form its own words' "$(box show s-1)" "$W"
W='merged and reported, but the watch could not close it out: its issue could not be read (gh: no access). It is tried again at every look'
stand "K-1: $W" "$W"; has 'one in another, with what a tool said' "$(box show --for-person s-1)" 'K-1: влито, отчёт есть, но наблюдатель не смог закрыть тикет: не удалось прочитать задачу (gh: no access). Он'
stand 'K-1: CI failed on build (the worker does not have it)' 'hi-crew watch: CI failed on build on https://x/pull/1. The worker was not sent this: its pane term_1 waits on a Claude Code dialog. Only the person can answer it, there; once they have, send this on to the worker.'
has 'one its worker was not sent: the place, and why' "$(box show --for-person s-1)" 'Наблюдатель: CI не прошёл на build. Где: https://x/pull/1. Агенту это не отправлено: его вкладка term_1 ждёт ответа на диалог Claude Code. Ответить'
W="merged and reported, but the watch could not close it out: its issue could not be read ($(printf 'gh said no %.0s' $(seq 40))). It is tried again at every look"
jq -c --arg t "K-1: $W" --arg b "hi-crew watch: $W on /w" '.title = $t[:300] | .text = $b' "$T/state/crew/inbox/K-1/s-1.json" >"$T/s" && cp "$T/s" "$T/state/crew/inbox/K-1/s-1.json"
S=$(box show --for-person s-1 | sed -n 1p); check 'a title is no longer than it was kept' "$([ "${#S}" -le 306 ] && echo yes)" yes
has 'a title cut when it was kept' "$S" 'K-1: влито, отчёт есть, но наблюдатель не смог закрыть тикет: не удалось прочитать задачу (gh said no'
W='an unattended start failed: worker-start: gh: no access (its workspace /w/k stays: the same start uses it again while it is clean); not retried (rm /s/tried/K-1 to retry)'
stand "K-1: $W" "$W"; S=$(box show --for-person s-1); has 'a start that failed' "$S" 'K-1: запуск без человека не удался: Orca не запустила агента: gh: no access (рабочее место /w/k остаётся'
check 'no English in it but what the tool said' "$(latin "$S")" 'access gh no rm '
W="the promised start of K-1 will not come: what it waited on has merged, but it is not among the tickets autostart may start (closed, taken, or without its label). Correct that, or take it back: autostart's label off K-1 first, then crew.sh link K-1 inbox '{}'"
stand "K-1: $W" "hi-crew watch: $W on K-1"; has 'a promised start that will not come' "$(box show --for-person s-1)" 'K-1: обещанный запуск K-1 не состоится: то, чего он ждал, влито, но его нет среди тикетов'
# Each cause of a stall, and each other thing a script writes, has a first sentence, in the person's language too.
for c in 'hold x' 'message m' 'unseen c' 'issue u' 'start' 'again' 'begun i' 'unlocked c' 'take c' 'promise k' 'dialog 1' 'tool 1' 'idle 1' 'slept s' 'lost c' 'failed c' 'unclosed c' 'help c' 'people u' 'approval u' 'unapproved b' 'review u' 'closed u' 'ci u' 'bots h' 'unread' 'closeout x' 'action a' 'skipped' ''; do
  jq -c --arg c "$c" '.cause = $c | .about = "Разбор"' "$T/state/crew/inbox/K-1/s-1.json" >"$T/s" && cp "$T/s" "$T/state/crew/inbox/K-1/s-1.json"
  en=$(box show s-1 | sed -n 3p); to=$(box show --for-person s-1 | sed -n 3p)
  case "$en" in *' is '*|*' may '*|*' nobody '*|*' nothing '*|*' until '*|*' waits '*) ;; *) no "[$c] has no first sentence: $en" ;; esac
  case "$c" in hold*) ;; *) case "$en$to" in *'K-1 (Разбор)'*'K-1 (Разбор)'*) ;; *) no "[$c] does not name its ticket: $en" ;; esac ;; esac
  [ -z "$(latin "$to")" ] || no "[$c] in English: $to"
  printf '%s\n' "$en"
done | sort -u >"$T/firsts"; grep FAIL "$T/firsts" && fail=1
first() { jq -c --arg c "$1" '.cause = $c' "$T/state/crew/inbox/K-1/s-1.json" >"$T/s" && cp "$T/s" "$T/state/crew/inbox/K-1/s-1.json"; box show s-1 | sed -n 3p; }
hasnt 'a brief Orca did not see taken is not called the words of the person' "$(first 'unseen c')" 'What you said'
has 'one that may still run is not said to have stopped' "$(first 'failed c')" 'or still run'
jq -c '.title = "K-1: its worker reported with no pull request, and nothing closes the ticket out by itself: done"' "$T/state/crew/inbox/K-1/s-1.json" >"$T/s"; cp "$T/state/crew/inbox/K-1/s-1.json" "$T/s0"; cp "$T/s" "$T/state/crew/inbox/K-1/s-1.json"
hasnt 'nor is a good report that an older version kept as failed' "$(first 'failed c')" 'went wrong'; has 'in their language too' "$(box show --for-person s-1)" 'прислал отчёт, но пул-реквеста у него нет'; cp "$T/s0" "$T/state/crew/inbox/K-1/s-1.json"
jq -c '.ticket = "_watch"' "$T/state/crew/inbox/K-1/s-1.json" >"$T/s"; cp "$T/state/crew/inbox/K-1/s-1.json" "$T/s0"; cp "$T/s" "$T/state/crew/inbox/K-1/s-1.json"
has 'a promised start of a ticket named by a link is not said to be of no ticket' "$(first 'promise k')" 'that ticket, named above'; has 'in their language' "$(box show --for-person s-1)" 'Агент должен был начать работу над тикетом'; cp "$T/s0" "$T/state/crew/inbox/K-1/s-1.json"
has 'the outcome of a step they were asked about' "$(first 'action a')" 'that waited for your yes'
has 'the list has the first sentence under each' "$(box --for-person --root "$T/root" | grep -A1 ' s-1 ')" '      Шаг по K-1 (Разбор), который ждал'
hasnt 'the list a script reads has not' "$(box --root "$T/root")" 'waited for your yes'
check 'what stands still opens by its cause' "$(grep -c . "$T/firsts")" 16
W="its worker was lost (ctx_a); the watch could not resume it: K-1's workspace is gone (/w); close it (crew.sh close K-1), then start it afresh with /hi-crew:start"
stand "K-1: $W" "hi-crew watch: $W on /w"; has 'a worker that could not be resumed, and why' "$(box show --for-person s-1)" "K-1: агент пропал (ctx_a); наблюдатель не смог его продолжить: рабочего места K-1 больше нет (/w); закройте задачу (crew.sh close K-1) и запустите заново"
W="its worker was lost (ctx_a); the watch could not resume it: K-1: whether a worker runs is not known: Orca did not say what runs under run_x; nothing started"
stand "K-1: $W" "$W"; check 'what stands before a name is ours, and what comes after' "$(box show --for-person s-1 | sed -n 1p)" 'K-1: агент пропал (ctx_a); наблюдатель не смог его продолжить: K-1: неизвестно, работает ли агент: Orca не ответила, что работает под run_x; ничего не запущено'
W='its worker was lost (ctx_a); the watch could not resume it: nothing started: run_x moved to another session (tab: Mail), which coordinates it now; to take it here: bash crew.sh run --take run_x, then run the same command again'
stand "K-1: $W" "$W"; has 'a Run another session took' "$(box show --for-person s-1 | sed -n 1p)" 'продолжить: ничего не запущено: run_x теперь ведёт другая сессия (вкладка: Mail); забрать сюда: bash'
W='could not take the ticket (it is in progress under Ann, not you): its worker was stopped and its facts closed; the ticket was left as it was, the workspace /w/k is kept (rm /s/tried/K-1 to let autostart try it again)'
stand "K-1: $W" "$W"; check 'a ticket that could not be taken' "$(latin "$(box show --for-person s-1)")" 'Ann rm '

# --- a finding a script made; a question asked through Orca alone, whose words are the worker's
fresh; ru
HIGHNESS_NOW=2026-03-01T12:00:00Z bash "$L/goal.sh" open build '{"title":"Build","done_criterion":"works","due":"9w","plan":"First the parser."}' >/dev/null
bash "$C" link K-1 build >/dev/null 2>&1
bash "$C" watch >/dev/null 2>&1; bash "$C" watch >/dev/null 2>&1
S=$(box show --for-person "$(id_of finding)"); has 'a finding: what goes wrong, on what, and what a yes does' "$S" 'По цели build (Build) давно нет обычных отчётов'; has 'a finding: what is wrong' "$S" 'цель build: нет отчёта с 2026-03-01'; has 'and what is proposed' "$S" 'Предлагается: сверить план'
check 'no English in it but names and commands' "$(latin "$S")" 'Build answer build no reply yes '
fresh; ru
B='Two of three, to sign, since Monday: loses?'
jq -nc --arg b "$B" --arg r "$T/root" '{id: "o-1", kind: "question", ask: "msg_9", ticket: "K-1", root: $r, at: "2026-01-01T00:00:00Z", folder: "talk", title: $b,
  text: "\($b)\n\n(Asked through Orca alone: its worker did not say whether it can be undone, nor what it rests on.)"}' >"$T/o"; mkdir -p "$T/state/crew/inbox/K-1"; cp "$T/o" "$T/state/crew/inbox/K-1/o-1.json"
S=$(box show --for-person o-1); check 'the words of a worker are left as they are' "$(printf '%s\n' "$S" | sed -n '1p;5p')" "$B
$B"
has 'under a first sentence of ours' "$S" 'Об этом вас спрашивает агент, который работает над K-1'
has 'and the note on them is ours' "$S" '(Задано только через Orca'

# --- a language with no table: the worker writes in it, the fixed words are English
fresh; jq -c '.session.language = "Klingon"' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"
bash "$C" ask K-1 "$T/q.json" >/dev/null; has 'a language with no table: English words' "$(box --for-person --root "$T/root")" 'to sign (1)'
has 'and the worker writes in it' "$(bash "$C" ask --help)" 'reads in Klingon'
jq -c '.session.language = "../../x"' "$HIGHNESS_CONFIG" >"$T/u" && mv "$T/u" "$HIGHNESS_CONFIG"; has 'one that is no name reads no file' "$(box --for-person --root "$T/root" 2>&1)" 'to sign (1)'

[ "$fail" = 0 ] && echo 'words: all passed'
exit $fail
