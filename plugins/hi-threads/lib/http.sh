# http.sh — REST calls with the person's credential, shared by tracker.sh and forge.sh. Sourced,
# never run. A credential sits in the person's own config file, top level, keyed by the server's
# host, so a token is only ever sent to the host the person paired it with:
#   "<map>": {"<host>": {"token_command": "...", "token_env": "VAR", "email": "...",
#                        "auth": "basic | bearer", "allow_http": false}}
# token_env is read first, then token_command (its first line).
#
# The sourcing script defines die <exit> <message> and CONFIG (config.sh), and sets:
#   KIND         the server's kind, named in messages
#   CREDS        the config map the credential is in (trackers, forges)
#   BASE_KEY     the config key the base URL came from, named in messages
#   AUTH_SCHEME  how the token is sent: basic, bearer or token; the entry's `auth` (basic or
#                bearer) wins when AUTH_FIXED is empty
# then: set_base <url> · load_auth · http <METHOD> <path> … · check.

BASE=''
HOST=''
AUTH_HEADER=''
AUTH_SECRET=''
AUTH_FIXED=''
CODE=''
RESP=''

# set_base <url> → BASE, HOST (lowercase, with the port when the URL has one).
set_base() {
  BASE=${1%/}
  # A whitelist, not a parse: the host must be the only thing curl could read as one. No user
  # info, query or fragment, so "https://other#@tracker" can never pass for tracker's host.
  printf '%s\n' "$BASE" | grep -E '^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~%/-]*)?$' >/dev/null \
    || die 4 "$BASE_KEY '$BASE' is not a plain http(s) URL (scheme, host, optional port and path only)"
  local rest=${BASE#*://}
  rest=${rest%%/*}
  HOST=$(printf '%s' "$rest" | tr 'A-Z' 'a-z')
}

# The person's credential entry for HOST, from their own file only (--user: never a repo, never
# an overlay chosen by a remote name).
cred() { bash "$CONFIG" get --user ".$CREDS[$(printf '%s' "$HOST" | jq -R .)].$1"; }

# The credential for HOST → AUTH_HEADER.
load_auth() {
  local env cmd token email scheme
  if ! bash "$CONFIG" get --user ".$CREDS[$(printf '%s' "$HOST" | jq -R .)] | objects | \"set\"" >/dev/null 2>&1; then
    die 1 "no credential for $HOST: add \"$CREDS\": {\"$HOST\": {\"token_command\": \"...\"}} to your personal highness config (never to a repo)"
  fi
  case "$BASE" in
    http://*) [ "$(cred allow_http 2>/dev/null)" = true ] \
                || die 4 "$BASE is plain http: the token would travel in clear (set $CREDS.\"$HOST\".allow_http to true to allow it)" ;;
  esac
  token=''
  if env=$(cred token_env); then
    case "$env" in *[!A-Za-z0-9_]*|'') die 4 "$CREDS.\"$HOST\".token_env is not a variable name" ;; esac
    token=$(printenv "$env" 2>/dev/null) || token=''
  fi
  if [ -z "$token" ] && cmd=$(cred token_command); then
    token=$(sh -c "$cmd" 2>/dev/null </dev/null | sed -n 1p) || token=''
  fi
  [ -n "$token" ] || die 1 "no token for $HOST: $CREDS.\"$HOST\" has no token_env that is set and no token_command that prints one"
  scheme=$AUTH_SCHEME
  if [ -z "$AUTH_FIXED" ]; then
    scheme=$(cred auth) || scheme=''
    [ -n "$scheme" ] || scheme=$AUTH_SCHEME
    case "$scheme" in basic|bearer) ;; *) die 4 "$CREDS.\"$HOST\".auth '$scheme' is not basic or bearer" ;; esac
  fi
  case "$scheme" in
    basic)
      email=$(cred email) || die 4 "$CREDS.\"$HOST\".email is required for basic auth"
      AUTH_HEADER="Basic $(printf '%s:%s' "$email" "$token" | base64 | tr -d '\n')" ;;
    bearer) AUTH_HEADER="Bearer $token" ;;
    token) AUTH_HEADER="token $token" ;;
  esac
  AUTH_SECRET=$token
  unset token
}

# http <METHOD> <path> [json-body] [curl args...] → RESP, CODE. The credential travels in a curl
# config on stdin, never in argv, so `ps` never shows it; no redirects are followed, so it never
# leaves HOST.
http() {
  local method=$1 path=$2 body=${3:-} raw
  local -a data=()
  shift 2; [ $# -gt 0 ] && shift
  [ -n "$body" ] && data=(--data-raw "$body")
  raw=$({ printf 'header = "Authorization: %s"\n' "$AUTH_HEADER"
          printf 'header = "Accept: application/json"\n'
          if [ -n "$body" ]; then printf 'header = "Content-Type: application/json"\n'; fi
        } | curl -sS --max-time 60 -K - -X "$method" -w '\n%{http_code}' \
              ${data[@]+"${data[@]}"} "$@" "$BASE/${path#/}" 2>/dev/null) || raw=''
  if [ -z "$raw" ]; then CODE=000; RESP=''; return 0; fi
  CODE=${raw##*$'\n'}; RESP=${raw%$'\n'*}
  case "$CODE" in ''|*[!0-9]*) CODE=000 ;; esac
}

# Exit on anything but 2xx, with the server's own message when it gives one. A server may quote the
# token back in its message (Forgejo does), so the token is cut out of it.
check() {
  local msg
  case "$CODE" in
    2*) return 0 ;;
    000) die 5 "$KIND at $BASE did not answer (network, DNS, TLS or a VPN)" ;;
    401|403) die 2 "$KIND at $BASE rejected the credential for $HOST (HTTP $CODE): renew the token" ;;
    *) msg=$(printf '%s' "$RESP" | jq -r '
         def said: map(select(type == "string" and . != ""));
         # Every field Jira names: one that asks for three says so at once.
         ([(.errorMessages // [])[], ((.errors // {}) | to_entries[] | "\(.key): \(.value)")] | said | join("; ") | gsub("\\s+"; " ")),
          .error_description, .error, .message | select(type == "string" and . != "")' 2>/dev/null | sed -n 1p)
       [ -z "$AUTH_SECRET" ] || msg=${msg//"$AUTH_SECRET"/***}
       die 5 "$KIND at $BASE answered HTTP $CODE: $msg" ;;
  esac
}
