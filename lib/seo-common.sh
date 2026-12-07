# shellcheck shell=bash
# seo-common.sh: shared helpers for every SEO Kit script.
#
# Sourced, never executed. Bash 3.2 compatible (macOS default): no associative
# arrays, no array-reading builtins from bash 4, no GNU-only grep/date flags.
#
# Every network call in the kit goes through http_request() below, so the eval
# suite can serve fixtures instead (SEO_KIT_OFFLINE=1). This file is the only
# place in skills/ and lib/ that runs curl.
#
# Provides:
#   seo_log / seo_warn / seo_die     logging to stderr
#   require_bin BIN...                fail fast on missing tools
#   seo_load_env                      ~/.config/seo-kit/.env then ./.env
#   seo_workspace                     resolve + create the workspace root
#   seo_today / seo_date_offset N     date math (honors SEO_KIT_TODAY)
#   uri_encode STR                    percent-encode via jq @uri
#   seo_sha256                        sha256 of stdin
#   seo_py SCRIPT ARGS...             run a lib/*.py helper with python3 -I
#   http_request ...                  the single curl wrapper (see below)
#   http_json METHOD URL [BODY_FILE] [AUTH]
#   dfs_post ENDPOINT TASK_JSON       DataForSEO with cost cap, cache, ledger
#   dfs_has_creds
#   gsc_backend / gsc_query SITE BODY_JSON
#   seo_rate_limit HOST               polite per-host delay for crawling

SEO_KIT_VERSION="2.0.0"
SEO_KIT_UA="Mozilla/5.0 (compatible; SEOKit/${SEO_KIT_VERSION}; +https://github.com/TheMattBerman/seo-kit)"
SEO_KIT_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DFS_BASE="${DFS_BASE:-https://api.dataforseo.com}"
GSC_API="https://searchconsole.googleapis.com/webmasters/v3"

# One id per top-level script run; child processes inherit it so the DataForSEO
# spend cap covers the whole run, including subshells.
if [ -z "${SEO_KIT_RUN_ID:-}" ]; then
  SEO_KIT_RUN_ID="$$-$(date +%s)"
  export SEO_KIT_RUN_ID
fi

seo_log()  { printf '%s\n' "$*" >&2; }
seo_warn() { printf 'WARN: %s\n' "$*" >&2; }
seo_die()  { # seo_die MESSAGE [EXIT_CODE]
  printf 'ERROR: %s\n' "$1" >&2
  exit "${2:-1}"
}

require_bin() {
  local b missing=""
  for b in "$@"; do
    command -v "$b" >/dev/null 2>&1 || missing="$missing $b"
  done
  if [ -n "$missing" ]; then
    seo_die "missing required tool(s):$missing. Install them and re-run (./doctor.sh lists everything)." 2
  fi
}

# --- env -------------------------------------------------------------------

_seo_perm_check() {
  local f="$1" mode
  mode=$(ls -l "$f" 2>/dev/null | cut -c5-10)
  case "$mode" in
    *r*|*w*) seo_warn "$f is readable by other users. Run: chmod 600 '$f'" ;;
  esac
}

seo_load_env() {
  [ -n "${SEO_KIT_NO_DOTENV:-}" ] && return 0
  local f
  for f in "${HOME:-/nonexistent}/.config/seo-kit/.env" "./.env"; do
    if [ -f "$f" ]; then
      _seo_perm_check "$f"
      set -a
      # shellcheck source=/dev/null
      . "$f"
      set +a
    fi
  done
  return 0
}

# --- workspace -------------------------------------------------------------

# Prints the workspace root and makes sure its standard layout exists.
seo_workspace() {
  local root
  if [ -n "${SEO_KIT_WORKSPACE:-}" ]; then
    root="$SEO_KIT_WORKSPACE"
  else
    root="$PWD/seo-workspace"
  fi
  (
    umask 077
    mkdir -p "$root/brand" "$root/content" "$root/seo/snapshots" \
      "$root/seo/health" "$root/seo/cache/dfs"
  ) || seo_die "cannot create workspace at $root (set SEO_KIT_WORKSPACE to a writable directory)"
  printf '%s\n' "$root"
}

# --- small utilities -------------------------------------------------------

seo_py() { # seo_py helper.py args...
  local script="$1"; shift
  python3 -I "$SEO_KIT_LIB_DIR/$script" "$@"
}

seo_today() {
  if [ -n "${SEO_KIT_TODAY:-}" ]; then
    printf '%s\n' "$SEO_KIT_TODAY"
  else
    date +%Y-%m-%d
  fi
}

# seo_date_offset DAYS [FROM_DATE] -> FROM_DATE minus DAYS (YYYY-MM-DD)
seo_date_offset() {
  seo_py seo_util.py date-offset "${2:-$(seo_today)}" "$1"
}

uri_encode() { jq -rn --arg s "$1" '$s|@uri'; }

seo_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | cut -d' ' -f1
  else
    shasum -a 256 | cut -d' ' -f1
  fi
}

# Is $1 a non-negative integer?
seo_is_uint() { case "$1" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac; }

# seo_need_value FLAG "$#": used by arg parsers to reject a flag with no value.
seo_need_value() {
  [ "$2" -ge 2 ] || seo_die "$1 needs a value (see --help)" 2
}

seo_epoch_ms() { python3 -I -c 'import time;print(int(time.time()*1000))'; }

# Polite crawling: wait SEO_KIT_RATE_LIMIT_MS (default 1000) between requests
# to the same host. State lives in a per-run temp dir, so it is bash-3.2 safe.
seo_rate_limit() {
  local host="$1" delay="${SEO_KIT_RATE_LIMIT_MS:-1000}" dir f last now wait_ms
  [ "$delay" = "0" ] && return 0
  dir="${TMPDIR:-/tmp}/seo-kit-rate-$SEO_KIT_RUN_ID"
  mkdir -p "$dir"
  f="$dir/$(printf '%s' "$host" | tr -c 'A-Za-z0-9.-' '_')"
  now=$(seo_epoch_ms)
  if [ -f "$f" ]; then
    last=$(cat "$f")
    wait_ms=$(( last + delay - now ))
    if [ "$wait_ms" -gt 0 ]; then
      sleep "$(awk -v m="$wait_ms" 'BEGIN{printf "%.3f", m/1000}')"
      now=$(seo_epoch_ms)
    fi
  fi
  printf '%s' "$now" > "$f"
}

# --- HTTP ------------------------------------------------------------------
#
# http_request [options] URL
#   -X METHOD        default GET
#   -d BODY_FILE     request body (sent as-is)
#   -F name=value    multipart form field (value may be @file)
#   -S name=value    multipart form field sent as a literal string
#   -H "Name: val"   extra header (repeatable)
#   -a AUTH          dfs | bearer:ENVVAR | goog-key:ENVVAR (secrets never hit argv)
#   -L               follow redirects
#   -I               HEAD request
#   -t SECONDS       max time (default 60)
#   -o OUT_FILE      response body (required)
#   -m META_FILE     JSON: status, redirects, effective_url, content_type,
#                    content_length, x_robots_tag, error (required)
#
# Returns 0 when a response (any status) or a transport failure was recorded
# (transport failure = status 0). Returns 97 when offline mode has no fixture,
# 2 on bad usage. Never prints the body.

_seo_call_log() { # _seo_call_log METHOD URL BODY_FILE STATUS OFFLINE ROUTE FORMS
  [ -z "${SEO_KIT_CALL_LOG:-}" ] && return 0
  local body=""
  if [ -n "$3" ] && [ -f "$3" ]; then body=$(cat "$3"); fi
  jq -cn --arg m "$1" --arg u "$2" --arg b "$body" --arg s "$4" \
    --arg off "$5" --arg r "$6" --arg f "$7" \
    '{ts: (now|floor), method: $m, url: $u,
      body: ($b | if . == "" then null else (fromjson? // .) end),
      form: ($f | if . == "" then null else split("\n") end),
      status: ($s|tonumber? // 0), offline: ($off == "1"),
      route: ($r | if . == "" then null else (tonumber? // .) end)}' \
    >> "$SEO_KIT_CALL_LOG"
}

# Offline fixture resolution. Writes OUT/META like a real call.
_seo_offline_fixture() { # METHOD URL BODY_FILE OUT META FORMS
  local method="$1" url="$2" bodyf="$3" out="$4" meta="$5" forms="$6"
  local fx="${SEO_KIT_FIXTURES:-}" body="" host hash map route count file
  [ -n "$fx" ] || { seo_log "OFFLINE: SEO_KIT_FIXTURES is not set; network blocked for $method $url"; return 97; }
  [ -n "$bodyf" ] && [ -f "$bodyf" ] && body=$(cat "$bodyf")

  # 1) content-addressed fixture: <host>/<sha256(method url body)>.json
  host=$(printf '%s' "$url" | sed -E 's#^[a-zA-Z]+://##; s#[/?].*$##')
  hash=$(printf '%s %s %s' "$method" "$url" "$body" | seo_sha256)
  if [ -f "$fx/$host/$hash.json" ]; then
    cp "$fx/$host/$hash.json" "$out"
    jq -cn --arg u "$url" '{status:200, redirects:0, effective_url:$u, content_type:"application/json", content_length:null, x_robots_tag:null, error:null}' > "$meta"
    _seo_call_log "$method" "$url" "$bodyf" 200 1 "hash:$hash" "$forms"
    return 0
  fi

  # 2) routing table (first match wins)
  map="${SEO_KIT_FIXTURE_MAP:-match.json}"
  case "$map" in /*) ;; *) map="$fx/$map" ;; esac
  if [ ! -f "$map" ]; then
    seo_log "OFFLINE: no fixture for $method $url (looked for $fx/$host/$hash.json; no routing table at $map). Network blocked."
    return 97
  fi
  route=$(jq -c --arg m "$method" --arg u "$url" --arg b "$body" '
    def ok($r):
      (($r.method // null) == null or $r.method == $m)
      and (($r.url // null) == null or $r.url == $u)
      and (($r.url_prefix // null) == null or ($u | startswith($r.url_prefix)))
      and (($r.url_regex // null) == null or ($u | test($r.url_regex)))
      and (($r.body_contains // []) | all(. as $s | $b | contains($s)));
    [.routes | to_entries[] | select(ok(.value))] | first // empty
    | {idx: .key} + .value' "$map")
  if [ -z "$route" ]; then
    seo_log "OFFLINE: no fixture route matches $method $url in $map (host dir $fx/$host/$hash.json also missing). Network blocked."
    return 97
  fi
  local idx; idx=$(printf '%s' "$route" | jq -r '.idx')
  # sequences: "files": [a, b, c] serve one per call, sticking on the last
  count=0
  if [ -n "${SEO_KIT_CALL_LOG:-}" ] && [ -f "$SEO_KIT_CALL_LOG" ]; then
    count=$(jq -s --arg r "$idx" '[.[] | select((.route|tostring) == $r)] | length' "$SEO_KIT_CALL_LOG")
  fi
  local resp
  resp=$(printf '%s' "$route" | jq -c --argjson n "$count" '
    if .responses then {headers: (.headers // {})} + (.responses[[$n, (.responses|length) - 1] | min]) else . end')
  file=$(printf '%s' "$resp" | jq -r '.file // empty')
  if [ -n "$file" ]; then
    [ -f "$fx/$file" ] || { seo_log "OFFLINE: fixture file $fx/$file is missing"; return 97; }
    cp "$fx/$file" "$out"
  else
    printf '%s' "$resp" | jq -j 'if has("body") then (.body | if type == "string" then . else tojson end) else "" end' > "$out"
  fi
  local status
  status=$(printf '%s' "$resp" | jq -r '.status // 200')
  printf '%s' "$resp" | jq -c --arg u "$url" '{
      status: (.status // 200),
      redirects: (.redirects // 0),
      effective_url: (.effective_url // $u),
      content_type: (.headers["content-type"] // null),
      content_length: (.headers["content-length"] // null),
      x_robots_tag: (.headers["x-robots-tag"] // null),
      error: (if (.status // 200) == 0 then "transport failure (fixture)" else null end)}' > "$meta"
  _seo_call_log "$method" "$url" "$bodyf" "$status" 1 "$idx" "$forms"
  return 0
}

_seo_curl_quote() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

http_request() {
  local method="GET" bodyf="" auth="" follow=0 head=0 tmo=60 out="" meta="" url=""
  local headers="" forms=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -X) method="$2"; shift 2 ;;
      -d) bodyf="$2"; shift 2 ;;
      -F) forms="${forms}${forms:+
}F:$2"; shift 2 ;;
      -S) forms="${forms}${forms:+
}S:$2"; shift 2 ;;
      -H) headers="${headers}${headers:+
}$2"; shift 2 ;;
      -a) auth="$2"; shift 2 ;;
      -L) follow=1; shift ;;
      -I) head=1; method="HEAD"; shift ;;
      -t) tmo="$2"; shift 2 ;;
      -o) out="$2"; shift 2 ;;
      -m) meta="$2"; shift 2 ;;
      -*) seo_log "http_request: unknown option $1"; return 2 ;;
      *) url="$1"; shift ;;
    esac
  done
  [ -n "$url" ] && [ -n "$out" ] && [ -n "$meta" ] || { seo_log "http_request: need URL, -o and -m"; return 2; }

  if [ "${SEO_KIT_OFFLINE:-}" = "1" ]; then
    _seo_offline_fixture "$method" "$url" "$bodyf" "$out" "$meta" "$forms"
    return $?
  fi

  # Credentials and auth headers go through a curl config on stdin (-K -),
  # never argv, so they don't show up in `ps`.
  local cfg="" v
  case "$auth" in
    "") ;;
    dfs)
      [ -n "${DATAFORSEO_LOGIN:-}" ] && [ -n "${DATAFORSEO_PASSWORD:-}" ] || { seo_log "needs DATAFORSEO_LOGIN and DATAFORSEO_PASSWORD"; return 2; }
      cfg="user = \"$(_seo_curl_quote "$DATAFORSEO_LOGIN:$DATAFORSEO_PASSWORD")\"" ;;
    bearer:*)
      v="${auth#bearer:}"; v=$(eval "printf '%s' \"\${$v:-}\"")
      cfg="header = \"Authorization: Bearer $(_seo_curl_quote "$v")\"" ;;
    goog-key:*)
      v="${auth#goog-key:}"; v=$(eval "printf '%s' \"\${$v:-}\"")
      [ -n "$v" ] && cfg="header = \"X-goog-api-key: $(_seo_curl_quote "$v")\"" ;;
    *) seo_log "http_request: unknown auth $auth"; return 2 ;;
  esac

  local hdrf wout rc=0
  hdrf=$(mktemp "${TMPDIR:-/tmp}/seo-kit-hdr.XXXXXX")
  set -- -sS --max-time "$tmo" -A "$SEO_KIT_UA" -o "$out" -D "$hdrf" \
    -w '%{http_code} %{num_redirects} %{url_effective}'
  if [ "$head" = "1" ]; then set -- "$@" -I; else set -- "$@" -X "$method"; fi
  [ "$follow" = "1" ] && set -- "$@" -L --max-redirs 10
  [ -n "$bodyf" ] && set -- "$@" --data-binary "@$bodyf"
  if [ -n "$headers" ]; then
    while IFS= read -r v; do [ -n "$v" ] && set -- "$@" -H "$v"; done <<EOF
$headers
EOF
  fi
  if [ -n "$forms" ]; then
    while IFS= read -r v; do
      case "$v" in
        F:*) set -- "$@" -F "${v#F:}" ;;
        S:*) set -- "$@" --form-string "${v#S:}" ;;
      esac
    done <<EOF
$forms
EOF
  fi
  if [ -n "$cfg" ]; then
    wout=$(printf '%s\n' "$cfg" | curl -K - "$@" "$url" 2>"$hdrf.err") || rc=$?
  else
    wout=$(curl "$@" "$url" 2>"$hdrf.err") || rc=$?
  fi
  [ -f "$out" ] || : > "$out"
  local status redirects eff err=""
  status=$(printf '%s' "$wout" | cut -d' ' -f1)
  redirects=$(printf '%s' "$wout" | cut -d' ' -f2)
  eff=$(printf '%s' "$wout" | cut -d' ' -f3-)
  seo_is_uint "$status" || status=0
  seo_is_uint "$redirects" || redirects=0
  if [ "$rc" -ne 0 ]; then err=$(head -c 300 "$hdrf.err"); status=0; fi
  # headers of the final response only
  local ctype clen xrt
  ctype=$(tr -d '\r' < "$hdrf" | awk '/^HTTP\//{v=""} tolower($0) ~ /^content-type:/{sub(/^[^:]*:[ \t]*/,""); v=$0} END{print v}')
  clen=$(tr -d '\r' < "$hdrf" | awk '/^HTTP\//{v=""} tolower($0) ~ /^content-length:/{sub(/^[^:]*:[ \t]*/,""); v=$0} END{print v}')
  xrt=$(tr -d '\r' < "$hdrf" | awk '/^HTTP\//{v=""} tolower($0) ~ /^x-robots-tag:/{sub(/^[^:]*:[ \t]*/,""); v=(v ? v ", " : "") $0} END{print v}')
  jq -cn --argjson s "$status" --argjson r "$redirects" --arg e "$eff" \
    --arg ct "$ctype" --arg cl "$clen" --arg x "$xrt" --arg err "$err" \
    '{status:$s, redirects:$r, effective_url:$e,
      content_type:(if $ct == "" then null else $ct end),
      content_length:(if $cl == "" then null else ($cl|tonumber? // null) end),
      x_robots_tag:(if $x == "" then null else $x end),
      error:(if $err == "" then null else $err end)}' > "$meta"
  rm -f "$hdrf" "$hdrf.err"
  _seo_call_log "$method" "$url" "$bodyf" "$status" 0 "" "$forms"
  return 0
}

# http_json METHOD URL [BODY_FILE] [AUTH] [EXTRA_HEADER]
# Prints the body. Returns 22 for HTTP >= 400 (body still printed), 7 for a
# transport failure, 97 for an offline miss.
http_json() {
  local method="$1" url="$2" bodyf="${3:-}" auth="${4:-}" extra="${5:-}" tmp rc=0
  tmp=$(mktemp "${TMPDIR:-/tmp}/seo-kit-http.XXXXXX")
  set -- -X "$method" -o "$tmp" -m "$tmp.meta" -H "Accept: application/json"
  [ -n "$bodyf" ] && set -- "$@" -d "$bodyf" -H "Content-Type: application/json"
  [ -n "$auth" ] && set -- "$@" -a "$auth"
  [ -n "$extra" ] && set -- "$@" -H "$extra"
  http_request "$@" "$url" || rc=$?
  if [ "$rc" -ne 0 ]; then rm -f "$tmp" "$tmp.meta"; return "$rc"; fi
  local status; status=$(jq -r '.status' "$tmp.meta")
  cat "$tmp"
  if [ "$status" = "0" ]; then
    seo_log "network error calling $url: $(jq -r '.error // "unknown"' "$tmp.meta")"
    rc=7
  elif [ "$status" -ge 400 ]; then
    rc=22
  fi
  rm -f "$tmp" "$tmp.meta"
  return "$rc"
}

# --- DataForSEO ------------------------------------------------------------

dfs_has_creds() { [ -n "${DATAFORSEO_LOGIN:-}" ] && [ -n "${DATAFORSEO_PASSWORD:-}" ]; }

# Conservative per-call estimate in USD, used only for the spend cap.
_dfs_estimate() {
  case "$1" in
    */keywords_data/google_ads/*) echo "0.1" ;;
    */backlinks/*)                echo "0.06" ;;
    */dataforseo_labs/*)          echo "0.03" ;;
    */serp/*)                     echo "0.01" ;;
    *)                            echo "0.05" ;;
  esac
}

_dfs_run_spent() {
  local f="$1"
  if [ -f "$f" ]; then awk '{s+=$1} END{printf "%.6f", s+0}' "$f"; else echo "0"; fi
}

# Google Ads endpoints reject keywords over 80 chars, over 10 words, or with
# emoji / special symbols. Drop them (logging each) instead of failing the task.
_dfs_clean_gads_keywords() { # stdin: task JSON -> stdout: task JSON
  local task; task=$(cat)
  printf '%s' "$task" | jq -r '
    (.keywords // [])[]
    | select((length > 80)
        or ((split(" ") | map(select(. != "")) | length) > 10)
        or test("[^\\p{L}\\p{M}\\p{N} \\-\u0027&.+/#]"))' | while IFS= read -r k; do
      seo_warn "dropped keyword DataForSEO Google Ads can't accept (>80 chars, >10 words, or emoji/symbols): $k"
    done
  printf '%s' "$task" | jq -c '
    if has("keywords") then
      .keywords |= map(select((length <= 80)
        and ((split(" ") | map(select(. != "")) | length) <= 10)
        and (test("[^\\p{L}\\p{M}\\p{N} \\-\u0027&.+/#]") | not)))
    else . end'
}

# Google Ads Live endpoints allow 12 requests/minute per account.
_dfs_gads_throttle() {
  local ws="$1" f now oldest wait
  f="$ws/seo/cache/gads-requests.txt"
  now=$(date +%s)
  touch "$f"
  awk -v n="$now" '$1 > n - 60' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  if [ "$(wc -l < "$f" | tr -d ' ')" -ge 12 ]; then
    oldest=$(sort -n "$f" | head -1)
    wait=$(( oldest + 61 - now ))
    if [ "${SEO_KIT_OFFLINE:-}" != "1" ] && [ "$wait" -gt 0 ]; then
      seo_log "DataForSEO Google Ads limit (12/min): waiting ${wait}s"
      sleep "$wait"
    fi
  fi
  date +%s >> "$f"
}

# dfs_post ENDPOINT TASK_JSON
#   ENDPOINT like /v3/serp/google/organic/live/advanced
#   TASK_JSON is one task object, built with jq by the caller (never by string
#   interpolation). It is wrapped into the [task] array DataForSEO expects.
# Prints the full response on success. On failure prints a human message to
# stderr and returns: 2 no creds / cap reached, 3 API or task error, 4 auth,
# 5 balance, 6 every keyword was filtered out (Google Ads rules), 97 offline miss.
dfs_post() {
  local endpoint="$1" task="$2" ws cache_key cache_file ttl_h rc=0
  dfs_has_creds || { seo_log "needs DATAFORSEO_LOGIN and DATAFORSEO_PASSWORD (see SETUP.md)"; return 2; }
  ws=$(seo_workspace)
  printf '%s' "$task" | jq -e 'type == "object"' >/dev/null 2>&1 || { seo_log "dfs_post: task must be a JSON object"; return 2; }

  case "$endpoint" in
    */keywords_data/google_ads/*)
      task=$(printf '%s' "$task" | _dfs_clean_gads_keywords)
      if printf '%s' "$task" | jq -e 'has("keywords") and (.keywords | length) == 0' >/dev/null; then
        seo_log "no valid keywords left for $endpoint after filtering"; return 6
      fi ;;
  esac

  local payload; payload=$(printf '%s' "$task" | jq -c '[.]')

  # cache
  cache_key=$(printf '%s %s' "$endpoint" "$payload" | seo_sha256)
  cache_file="$ws/seo/cache/dfs/$cache_key.json"
  ttl_h="${SEO_KIT_CACHE_TTL_HOURS:-24}"
  if [ -z "${SEO_KIT_NO_CACHE:-}" ] && [ -f "$cache_file" ]; then
    local age_ok
    age_ok=$(python3 -I -c 'import os,sys,time; print(1 if time.time()-os.path.getmtime(sys.argv[1]) < float(sys.argv[2])*3600 else 0)' "$cache_file" "$ttl_h")
    if [ "$age_ok" = "1" ]; then
      [ "${SEO_KIT_QUIET:-}" = "1" ] || seo_log "cache hit: $endpoint (set --no-cache to refresh)"
      cat "$cache_file"
      return 0
    fi
  fi

  # spend cap (per run). A run's first call is always allowed; later calls are
  # refused when actual spend so far + a conservative estimate would pass it.
  local cap spent est run_file
  cap="${SEO_KIT_MAX_DFS_USD:-1.00}"
  run_file="$ws/seo/cache/run-cost-$SEO_KIT_RUN_ID"
  spent=$(_dfs_run_spent "$run_file")
  est=$(_dfs_estimate "$endpoint")
  if awk -v s="$spent" -v e="$est" -v c="$cap" -v first="$([ -f "$run_file" ] && echo 0 || echo 1)" \
      'BEGIN{ if (c+0 <= 0) exit 0; if (first == 1) exit 1; exit !((s + e) > c) }'; then
    seo_log "DataForSEO spend cap reached: spent \$$spent this run, next call ~\$$est, cap \$$cap (SEO_KIT_MAX_DFS_USD). Refusing $endpoint."
    return 2
  fi

  case "$endpoint" in */keywords_data/google_ads/*) _dfs_gads_throttle "$ws" ;; esac

  local bodyf resp
  bodyf=$(mktemp "${TMPDIR:-/tmp}/seo-kit-dfs.XXXXXX")
  printf '%s' "$payload" > "$bodyf"
  resp=$(http_json POST "$DFS_BASE$endpoint" "$bodyf" dfs) || rc=$?
  rm -f "$bodyf"
  [ "$rc" = "97" ] && return 97

  local top_code top_msg cost
  top_code=$(printf '%s' "$resp" | jq -r '.status_code // empty' 2>/dev/null || true)
  top_msg=$(printf '%s' "$resp" | jq -r '.status_message // empty' 2>/dev/null || true)
  cost=$(printf '%s' "$resp" | jq -r '.cost // 0' 2>/dev/null || echo 0)

  # ledger (any response that carries a cost)
  printf '%s\n' "$cost" >> "$run_file"
  jq -cn --arg ep "$endpoint" --argjson c "${cost:-0}" '{ts: (now|todate), kind: "dataforseo", endpoint: $ep, cost: $c}' \
    >> "$ws/seo/cost-ledger.jsonl"

  case "$top_code" in
    401*) seo_log "DataForSEO auth failed ($top_code: $top_msg). Check DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD (use the API password from the dashboard)."; return 4 ;;
    40200|40210) seo_log "DataForSEO balance too low ($top_code: $top_msg). Top up at https://app.dataforseo.com/ (pay-as-you-go)."; return 5 ;;
  esac
  if [ -z "$top_code" ]; then
    seo_log "DataForSEO returned an unreadable response for $endpoint (HTTP rc=$rc)"; return 3
  fi
  if [ "$top_code" != "20000" ]; then
    seo_log "DataForSEO error $top_code: $top_msg ($endpoint)"; return 3
  fi
  local bad
  bad=$(printf '%s' "$resp" | jq -r '[.tasks[]? | select(.status_code != 20000) | "\(.status_code): \(.status_message)"] | first // empty')
  if [ -n "$bad" ]; then
    case "$bad" in
      401*) seo_log "DataForSEO auth failed (task $bad)"; return 4 ;;
      40200*|40210*) seo_log "DataForSEO balance too low (task $bad)"; return 5 ;;
      40204*) seo_log "DataForSEO says this API isn't enabled on your account (task $bad)"; return 3 ;;
    esac
    seo_log "DataForSEO task error $bad ($endpoint)"; return 3
  fi
  printf '%s' "$resp" > "$cache_file"
  printf '%s' "$resp"
  return 0
}

# --- Google Search Console -------------------------------------------------

# Which backend gsc_query will use: token | gog | gcloud | none
gsc_backend() {
  local b="${SEO_KIT_GSC_BACKEND:-auto}"
  if [ "$b" != "auto" ]; then printf '%s\n' "$b"; return 0; fi
  if [ -n "${GSC_ACCESS_TOKEN:-}" ]; then echo token; return 0; fi
  if command -v "${SEO_KIT_GOG_BIN:-gog}" >/dev/null 2>&1; then echo gog; return 0; fi
  if command -v "${SEO_KIT_GCLOUD_BIN:-gcloud}" >/dev/null 2>&1; then echo gcloud; return 0; fi
  echo none
}

_gsc_token() {
  case "$1" in
    token) printf '%s' "${GSC_ACCESS_TOKEN:-}" ;;
    gcloud)
      if [ "${SEO_KIT_OFFLINE:-}" = "1" ]; then printf 'offline-token'; return 0; fi
      "${SEO_KIT_GCLOUD_BIN:-gcloud}" auth application-default print-access-token 2>/dev/null ;;
  esac
}

_gsc_needs_msg() {
  seo_log "needs Google Search Console auth. Pick one (details in SETUP.md):"
  seo_log "  - gog:    gog auth add you@example.com --services webmasters"
  seo_log "  - gcloud: gcloud auth application-default login --scopes=https://www.googleapis.com/auth/webmasters.readonly,https://www.googleapis.com/auth/cloud-platform"
  seo_log "  - token:  export GSC_ACCESS_TOKEN=<OAuth token with webmasters.readonly>"
  seo_log "Then verify with: ./doctor.sh --probe"
}

# gsc_query SITE BODY_JSON
# BODY_JSON is a searchAnalytics.query request; rowLimit means "total rows
# wanted" (default 5000) and is paginated with startRow. Prints {rows:[...]}.
gsc_query() {
  local site="$1" body="$2" backend total page start=0 all='[]' got rc=0
  backend=$(gsc_backend)
  total=$(printf '%s' "$body" | jq -r '.rowLimit // 5000')
  case "$backend" in
    none) _gsc_needs_msg; return 2 ;;
    gog)
      if [ "${SEO_KIT_OFFLINE:-}" = "1" ]; then seo_log "OFFLINE: gog backend would call the network; blocked"; return 97; fi
      # NOTE: flag names follow gogcli.sh/commands; verify with
      # `gog searchconsole searchanalytics query --help` if this errors.
      local out
      out=$("${SEO_KIT_GOG_BIN:-gog}" searchconsole searchanalytics query \
        --site "$site" \
        --start-date "$(printf '%s' "$body" | jq -r '.startDate')" \
        --end-date "$(printf '%s' "$body" | jq -r '.endDate')" \
        --dimensions "$(printf '%s' "$body" | jq -r '(.dimensions // ["query"]) | join(",")')" \
        --row-limit "$total" --json) || { seo_log "gog searchconsole query failed (is the account authorized for webmasters?)"; return 3; }
      printf '%s' "$out" | jq -c 'if type == "array" then {rows: .} elif has("rows") then {rows: (.rows // [])} else {rows: []} end'
      return 0 ;;
    token|gcloud) ;;
    *) seo_log "unknown SEO_KIT_GSC_BACKEND=$backend (token|gog|gcloud|none)"; return 2 ;;
  esac

  local token; token=$(_gsc_token "$backend")
  if [ -z "$token" ]; then _gsc_needs_msg; return 2; fi
  local enc url bodyf resp
  enc=$(uri_encode "$site")
  url="$GSC_API/sites/$enc/searchAnalytics/query"
  bodyf=$(mktemp "${TMPDIR:-/tmp}/seo-kit-gsc.XXXXXX")
  while :; do
    page=$(( total - start )); [ "$page" -gt 25000 ] && page=25000
    [ "$page" -le 0 ] && break
    printf '%s' "$body" | jq -c --argjson s "$start" --argjson n "$page" '. + {startRow: $s, rowLimit: $n}' > "$bodyf"
    rc=0
    resp=$(_GSC_TOKEN="$token" http_json POST "$url" "$bodyf" "bearer:_GSC_TOKEN") || rc=$?
    if [ "$rc" -ne 0 ]; then
      rm -f "$bodyf"
      [ "$rc" = "97" ] && return 97
      seo_log "GSC API error: $(printf '%s' "$resp" | jq -r '.error.message // "HTTP error"' 2>/dev/null || echo 'HTTP error')"
      seo_log "Check that '$site' is exactly your Search Console property (sc-domain:example.com or https://example.com/)."
      return 3
    fi
    got=$(printf '%s' "$resp" | jq '(.rows // []) | length')
    all=$(printf '%s' "$all" | jq -c --argjson r "$(printf '%s' "$resp" | jq -c '.rows // []')" '. + $r')
    start=$(( start + got ))
    [ "$got" -lt "$page" ] && break
  done
  rm -f "$bodyf"
  printf '%s' "$all" | jq -c '{rows: .}'
}

# --- config, domains, temp files --------------------------------------------

# seo_config_get KEY -> value(s) from $WS/seo/config.yaml (lists: one per line)
seo_config_get() {
  local ws f
  ws=$(seo_workspace)
  f="$ws/seo/config.yaml"
  [ -f "$f" ] || return 0
  seo_py seo_util.py config-get "$f" "$1"
}

# example.com from sc-domain:example.com, https://www.example.com/, etc.
seo_domain() {
  printf '%s' "$1" | sed -E 's#^sc-domain:##; s#^[a-zA-Z]+://##; s#/.*$##; s#^www\.##' | tr 'A-Z' 'a-z'
}

# URL host, lowercased
seo_host() {
  printf '%s' "$1" | sed -E 's#^[a-zA-Z]+://##; s#[/?#].*$##; s#:[0-9]+$##' | tr 'A-Z' 'a-z'
}

# seo_mktemp_dir: a private temp dir removed on exit
seo_mktemp_dir() {
  SEO_TMP=$(mktemp -d "${TMPDIR:-/tmp}/seo-kit.XXXXXX")
  # shellcheck disable=SC2064
  trap "rm -rf '$SEO_TMP' '${TMPDIR:-/tmp}/seo-kit-rate-$SEO_KIT_RUN_ID'" EXIT
}

# seo_robots_allowed URL -> 0 if robots.txt allows SEOKit to fetch URL.
# robots.txt is fetched once per host per run; missing/unreachable = allowed.
seo_robots_allowed() {
  local url="$1" host scheme dir f
  host=$(seo_host "$url")
  scheme=$(printf '%s' "$url" | sed -E 's#://.*##')
  dir="${TMPDIR:-/tmp}/seo-kit-rate-$SEO_KIT_RUN_ID"
  mkdir -p "$dir"
  f="$dir/robots-$(printf '%s' "$host" | tr -c 'A-Za-z0-9.-' '_')"
  if [ ! -f "$f" ]; then
    seo_rate_limit "$host"
    if http_request -L -t 15 -o "$f.body" -m "$f.meta" "$scheme://$host/robots.txt"; then
      if [ "$(jq -r '.status' "$f.meta")" = "200" ]; then mv "$f.body" "$f"; else : > "$f"; fi
    else
      local rc=$?
      [ "$rc" = "97" ] && return 97
      : > "$f"
    fi
    if [ -n "${SEO_KIT_REQ_COUNT_FILE:-}" ]; then echo 1 >> "$SEO_KIT_REQ_COUNT_FILE"; fi
  fi
  [ "$(seo_py seo_util.py robots "$f" SEOKit "$url")" = "allow" ]
}

# seo_sitemap_urls SITEMAP_URL MAX_URLS [MAX_SITEMAPS]
# Prints page URLs, following sitemap indexes (breadth-first) up to
# MAX_SITEMAPS fetched sitemap files. Returns 1 if the first sitemap can't be read.
seo_sitemap_urls() {
  local first="$1" max_urls="$2" max_maps="${3:-10}" queue fetched=0 n=0 sm tmp kind
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/seo-kit-sm.XXXXXX")
  queue="$first"
  while [ -n "$queue" ] && [ "$fetched" -lt "$max_maps" ] && [ "$n" -lt "$max_urls" ]; do
    sm=$(printf '%s\n' "$queue" | head -1)
    queue=$(printf '%s\n' "$queue" | sed '1d')
    fetched=$((fetched + 1))
    seo_rate_limit "$(seo_host "$sm")"
    http_request -L -t 20 -o "$tmp/sm" -m "$tmp/meta" "$sm" || { local rc=$?; rm -rf "$tmp"; return "$rc"; }
    if [ "$(jq -r '.status' "$tmp/meta")" != "200" ]; then
      [ "$fetched" -eq 1 ] && { rm -rf "$tmp"; return 1; }
      continue
    fi
    if [ "$fetched" -eq 1 ] && [ "$(jq -r '.redirects' "$tmp/meta")" != "0" ]; then
      seo_warn "sitemap $sm redirects to $(jq -r '.effective_url' "$tmp/meta"); point robots.txt and Search Console at the final URL"
    fi
    seo_py html_extract.py sitemap "$tmp/sm" > "$tmp/parsed"
    kind=$(jq -r '.type' "$tmp/parsed")
    if [ "$kind" = "sitemapindex" ]; then
      queue=$(printf '%s\n%s\n' "$queue" "$(jq -r '.locs[]' "$tmp/parsed")" | sed '/^$/d')
    else
      jq -r '.locs[]' "$tmp/parsed" | while IFS= read -r u; do printf '%s\n' "$u"; done > "$tmp/urls"
      while IFS= read -r u; do
        [ "$n" -ge "$max_urls" ] && break
        printf '%s\n' "$u"; n=$((n + 1))
      done < "$tmp/urls"
    fi
  done
  rm -rf "$tmp"
  return 0
}

# seo_output_json JSON_STRING FILE: write JSON to FILE (atomically) and report.
seo_write_json() {
  local data="$1" out="$2"
  printf '%s\n' "$data" | jq . > "$out.tmp" && mv "$out.tmp" "$out" || seo_die "could not write $out"
}

# seo_crawl [-I] [-R] URL OUT META
#   Polite fetch for crawling: per-host rate limit, optional robots.txt check
#   (-R), and a global request cap (SEO_KIT_MAX_REQUESTS, counted in
#   SEO_KIT_REQ_COUNT_FILE). Follows redirects.
#   Returns 0 fetched (see META .status), 10 robots.txt disallows,
#   11 request cap reached, 97 offline miss.
seo_crawl() {
  local head="" robots=0 rc=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -I) head="-I"; shift ;;
      -R) robots=1; shift ;;
      *) break ;;
    esac
  done
  local url="$1" out="$2" meta="$3" max="${SEO_KIT_MAX_REQUESTS:-}" cf="${SEO_KIT_REQ_COUNT_FILE:-}"
  _seo_cap_hit() { [ -n "$max" ] && [ -n "$cf" ] && [ -f "$cf" ] && [ "$(wc -l < "$cf" | tr -d ' ')" -ge "$max" ]; }
  _seo_cap_hit && return 11
  if [ "$robots" = "1" ]; then
    seo_robots_allowed "$url" || { rc=$?; [ "$rc" = "97" ] && return 97; return 10; }
    _seo_cap_hit && return 11
  fi
  seo_rate_limit "$(seo_host "$url")"
  [ -n "$cf" ] && echo 1 >> "$cf"
  # shellcheck disable=SC2086
  http_request -L -t 15 $head -o "$out" -m "$meta" "$url"
}
