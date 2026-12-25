# lower: a text in small letters, Latin, Greek and Cyrillic: ascii_downcase leaves all but a to z as they are, so a
# person's own words would compare unequal over a capital (highness#693). For comparing alone, never for showing.
def lower: explode | map(if (. >= 65 and . <= 90) or (. >= 192 and . <= 222 and . != 215) or (. >= 913 and . <= 939) or (. >= 1040 and . <= 1071) then . + 32
  elif . >= 1024 and . <= 1039 then . + 80 else . end) | implode;
