# words.sh — sourced by crew.sh and prefs.sh: the scripts' own words, as the person reads them (highness#693).
#
# Every file, log and message keeps the English a script wrote, so whatever reads one back has one form. The words are
# put in the person's language (`session.language` in their own file) only where they are shown to them: the inbox's
# listing, its count and `inbox show`, each with --for-person. What a worker writes for them it writes in their language
# itself (worker-spec.md).
#
#   words/<language>.json   [["<the English a script writes>", "<the same in that language>"], …]. In both:
#                             {1}  a part that is not translated: a name, a command, somebody's words
#                                  At the start of a text it is one word.
#                             <1>  a part that is words of ours too, translated in its turn
#                           The first pair that fits a text whole is taken, so a longer one stands before a shorter
#                           one that would also fit. A text no pair fits is shown in English.
#
# A language with no file has its fixed words in English. tests: plugins/hi-crew/tests/words_test.sh, which also fails
# when a pair's English is written nowhere any more, or when the watch says something no pair fits.

# person_language: the language named in the person's own file, on one line; nothing when they named none.
person_language() { bash "$HERE/config.sh" get --user .session.language 2>/dev/null | tr -d '[:cntrl:]' | cut -c1-60; }

# words_load: WORDS, the pairs for `say`; [] for English. Called in the shell that uses it, not in a $(…).
WORDS=''
words_load() {
  local l
  [ -z "$WORDS" ] || return 0
  l=$(person_language | tr 'A-Z' 'a-z')
  case "$l" in ''|*[!a-z]*) ;; *) [ ! -f "$HERE/words/$l.json" ] || WORDS=$(jq -c . "$HERE/words/$l.json") || WORDS='' ;; esac
  [ -n "$WORDS" ] || WORDS='[]'
}

# JQ_LOWER: `lower`, for a program that takes no module.
JQ_LOWER=$(cat "$HERE/lower.jq")

# JQ_SAY: `say`, a text of ours in the person's language; wants --argjson words "$WORDS".
JQ_SAY='def say_holes: [match("\\{[0-9]\\}|<[0-9]>"; "g").string];
  def say_parts: [splits("\\{[0-9]\\}|<[0-9]>")];
  def say: . as $t | if $words == [] or type != "string" or . == "" then . else
    first($words[] | .[0] as $en | .[1] as $to | ($en | say_parts) as $lit
      | select(all($lit[]; . as $l | $t | contains($l))) | ($en | say_holes) as $h
      # Ours is the longest that fits, any other the shortest; one that opens the text is a name, or it would take in
      # words of ours that stand before it.
      | [$t | match("\\A" + ([range($lit | length) as $i | ($lit[$i] | gsub("(?<c>[\\[\\]\\\\.*+?^${}()|])"; "\\\(.c)")),
          ($h[$i] // empty | if startswith("<") then "([\\s\\S]*)" elif $i == 0 and $lit[0] == "" then "(\\S*?)" else "([\\s\\S]*?)" end)] | join("")) + "\\z")][0]
      | select(. != null) | [.captures[].string] as $got
      | (reduce range($h | length) as $i ({}; .[$h[$i]] = ($got[$i] | if $h[$i] | startswith("<") then say else . end))) as $v
      | ($to | say_parts) as $p | ($to | say_holes) as $q
      | [range($p | length) as $i | $p[$i], ($q[$i] // empty | $v[.])] | join("")) // $t end;'

# said_lines: stdin's lines, each a text of ours, in the person's language. After words_load.
said_lines() { if [ "$WORDS" = '[]' ]; then cat; else jq -Rr --argjson words "$WORDS" "$JQ_SAY say"; fi; }
