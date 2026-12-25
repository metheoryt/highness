# The texts the watch's scripts may say of a ticket (words_test.sh): each string on a line that tells one (SAYS), a
# variable or a command in it as X1, what `${x:+…}` adds as if it were there. One a line.
BEGIN { SQ = "\047"
  SAYS = "^[^#]*(EV_CAUSE=|lost_tell [\"\047]|slept_tell |closeout_once |closeout_again [\"\047]|as_failed \"|pass_stand |crew[.]sh\" stand |WHY=[\"\047]|SAYS=[\"\047]|PLACE=[\"\047]|told=\"|echo [\"\047](it is not among|autostart tried)|rc=2; why=\"|as_unloaded .* person$|what=\"|dlg=|n=[\"\047]|say=|echo [\"\047].*; exit [0-9]|ev_not_told|none [\"\047]|err=[\"\047][a-z]|&& err=[\"\047]|die [\"\047](start|branch|workspace|resume): |printf \047crew: (start|%s): |\\)  *echo [\"\047]|printf \047(its?|an?|the|Orca) |The worker was)" }
# after s[i] = "$": the text it stands for; sets AT behind it.
function value(s, i,   c, d, j, in_) {
  c = substr(s, i + 1, 1)
  if (c == "(" || c == "{") {
    d = 1; for (j = i + 2; j <= length(s) && d > 0; j++) { in_ = substr(s, j, 1); if (in_ == c) d++; else if (in_ == (c == "(" ? ")" : "}")) d-- }
    AT = j; in_ = substr(s, i + 2, j - i - 3)
    if (c == "{" && match(in_, /^[A-Za-z0-9_]+:[+]/)) { in_ = plain(substr(in_, RLENGTH + 1)); AT = j; return in_ }
    return "X1" }
  if (match(substr(s, i + 1), /^([A-Za-z_][A-Za-z0-9_]*|[0-9])/)) { AT = i + 1 + RLENGTH; return "X1" }
  AT = i + 1; return "$" }
function plain(s,   i, r, keep) { for (i = 1; i <= length(s); ) if (substr(s, i, 1) == "$") { r = r value(s, i); i = AT } else r = r substr(s, i++, 1); return r }
function strings(s,   i, c, r) {
  for (i = 1; i <= length(s); ) { c = substr(s, i, 1)
    if (c == SQ) { r = ""; for (i++; i <= length(s) && substr(s, i, 1) != SQ; i++) r = r substr(s, i, 1); i++; print r }
    else if (c == "\"") { r = ""
      for (i++; i <= length(s) && (c = substr(s, i, 1)) != "\""; ) if (c == "\\") { r = r substr(s, i + 1, 1); i += 2 } else if (c == "$") { r = r value(s, i); i = AT } else { r = r c; i++ }
      i++; print r }
    else i++ } }
{ line = held $0; if (line ~ /\\$/) { held = substr(line, 1, length(line) - 1) " "; next } held = ""; if (line ~ SAYS) strings(line) }
