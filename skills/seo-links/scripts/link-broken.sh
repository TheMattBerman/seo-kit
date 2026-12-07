#!/usr/bin/env bash
# link-broken.sh: dead outbound links on resource pages in your niche
# (broken-link building). Finds resource pages with one DataForSEO SERP call,
# then checks their outbound links politely: robots.txt honored for crawled
# pages, 1 request/second per host, a global request cap.
#
# Only 404 and 410 count as dead. Timeouts, 403, 429 and 5xx are reported as
# "unverified": they are often bot blocks, not broken links.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/lib/seo-common.sh" ]; then
  # shellcheck source=../../../lib/seo-common.sh
  . "$SCRIPT_DIR/lib/seo-common.sh"
else
  # shellcheck source=../../../lib/seo-common.sh
  . "$SCRIPT_DIR/../../../lib/seo-common.sh"
fi

usage() {
  cat <<'USAGE'
Usage: link-broken.sh NICHE_KEYWORD [options]

Options:
  --limit N            Resource pages to scan, the SERP depth (default 10)
  --links-per-page N   Outbound links checked per page (default 20)
  --max-requests N     Hard cap on HTTP requests to third-party sites (default 200)
  --location-code N    DataForSEO location (default 2840)
  --language CODE      Language (default en)
  --json               Machine-readable output
  -h, --help           Show this help

Needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD (one SERP call, about $0.01).
Without them it prints search queries to run by hand and exits 0.
USAGE
}

KEYWORD="" LIMIT=10 PER_PAGE=20 MAX_REQ=200 LOCATION_CODE=2840 LANGUAGE=en JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --limit) seo_need_value "$1" $#; LIMIT="$2"; shift 2 ;;
    --links-per-page) seo_need_value "$1" $#; PER_PAGE="$2"; shift 2 ;;
    --max-requests) seo_need_value "$1" $#; MAX_REQ="$2"; shift 2 ;;
    --location-code) seo_need_value "$1" $#; LOCATION_CODE="$2"; shift 2 ;;
    --language) seo_need_value "$1" $#; LANGUAGE="$2"; shift 2 ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *) [ -z "$KEYWORD" ] || seo_die "one keyword per run (quote multi-word keywords)" 2; KEYWORD="$1"; shift ;;
  esac
done
[ -n "$KEYWORD" ] || { usage >&2; exit 2; }
for n in "$LIMIT" "$PER_PAGE" "$MAX_REQ" "$LOCATION_CODE"; do seo_is_uint "$n" || seo_die "numeric options must be whole numbers" 2; done
require_bin jq python3
seo_load_env

if ! dfs_has_creds; then
  if [ "$JSON_MODE" = "1" ]; then
    jq -n --arg k "$KEYWORD" '{keyword: $k, data_source: "none", reason: "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD",
      manual_queries: ["\($k) resources", "\($k) best tools", "\($k) ultimate guide"]}'
  else
    echo "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD for automatic search. Search these by hand:"
    echo "  1. $KEYWORD resources"
    echo "  2. $KEYWORD best tools"
    echo "  3. $KEYWORD ultimate guide"
    echo "Check each page's outbound links for 404s and offer your page as the replacement."
  fi
  exit 0
fi

seo_mktemp_dir
export SEO_KIT_MAX_REQUESTS="$MAX_REQ" SEO_KIT_REQ_COUNT_FILE="$SEO_TMP/requests"
: > "$SEO_KIT_REQ_COUNT_FILE"

TASK=$(jq -cn --arg k "$KEYWORD resources" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" --argjson d "$LIMIT" \
  '{keyword: $k, language_code: $l, location_code: $loc, depth: $d}')
SERP=$(dfs_post /v3/serp/google/organic/live/advanced "$TASK")
printf '%s' "$SERP" | jq -r --argjson n "$LIMIT" '[(.tasks[0].result[0].items // [])[] | select(.type == "organic") | .url] | .[0:$n][]' > "$SEO_TMP/pages"

: > "$SEO_TMP/results.jsonl"
CAPPED=0
while IFS= read -r PAGE; do
  [ -n "$PAGE" ] || continue
  [ "$CAPPED" = "1" ] && break
  rc=0; seo_crawl -R "$PAGE" "$SEO_TMP/page" "$SEO_TMP/meta" || rc=$?
  case "$rc" in
    0) ;;
    10) jq -cn --arg p "$PAGE" '{page: $p, skipped: "robots.txt disallows"}' >> "$SEO_TMP/results.jsonl"; continue ;;
    11) CAPPED=1; break ;;
    97) exit 97 ;;
    *) continue ;;
  esac
  [ "$(jq -r .status "$SEO_TMP/meta")" = "200" ] || continue
  PAGE_HOST=$(seo_host "$PAGE")
  seo_py html_extract.py links "$PAGE" "$SEO_TMP/page" \
    | jq -r --arg h "$PAGE_HOST" --argjson n "$PER_PAGE" \
      '[.[] | select((sub("^[a-zA-Z]+://"; "") | sub("[/?#:].*$"; "") | ascii_downcase) != $h)] | .[0:$n][]' > "$SEO_TMP/links"
  while IFS= read -r LINK; do
    [ -n "$LINK" ] || continue
    rc=0; seo_crawl -I "$LINK" "$SEO_TMP/lb" "$SEO_TMP/lm" || rc=$?
    case "$rc" in 0) ;; 11) CAPPED=1; break ;; 97) exit 97 ;; *) continue ;; esac
    code=$(jq -r .status "$SEO_TMP/lm")
    if [ "$code" = "405" ] || [ "$code" = "501" ]; then  # HEAD not allowed: retry with GET
      rc=0; seo_crawl "$LINK" "$SEO_TMP/lb" "$SEO_TMP/lm" || rc=$?
      case "$rc" in 0) code=$(jq -r .status "$SEO_TMP/lm") ;; 11) CAPPED=1; break ;; 97) exit 97 ;; esac
    fi
    case "$code" in
      404|410) verdict=dead ;;
      0|403|429|5??) verdict=unverified ;;
      *) verdict=ok ;;
    esac
    jq -cn --arg p "$PAGE" --arg l "$LINK" --arg c "$code" --arg v "$verdict" \
      '{page: $p, link: $l, status: ($c|tonumber), verdict: $v}' >> "$SEO_TMP/results.jsonl"
  done < "$SEO_TMP/links"
done < "$SEO_TMP/pages"

REQS=$(wc -l < "$SEO_KIT_REQ_COUNT_FILE" | tr -d ' ')
RESULT=$(jq -s --arg k "$KEYWORD" --argjson reqs "$REQS" --argjson max "$MAX_REQ" --argjson capped "$CAPPED" '{
  keyword: $k, data_source: "dataforseo",
  requests_made: $reqs, max_requests: $max, stopped_at_cap: ($capped == 1),
  dead: map(select(.verdict == "dead") | del(.verdict)),
  unverified: map(select(.verdict == "unverified") | del(.verdict)),
  checked_links: map(select(.verdict)) | length,
  skipped_pages: map(select(.skipped))}' "$SEO_TMP/results.jsonl")

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi
echo "Broken-link opportunities for: $KEYWORD"
printf '%s' "$RESULT" | jq -r '.dead[] | "  DEAD (\(.status)) \(.link)\n      on \(.page)"'
printf '%s' "$RESULT" | jq -r '"\nChecked \(.checked_links) links with \(.requests_made) requests (cap \(.max_requests))\(if .stopped_at_cap then ", stopped at the cap" else "" end)."'
printf '%s' "$RESULT" | jq -r 'if (.unverified|length) > 0 then "Unverified (timeouts, 403/429/5xx; often bot blocks, check by hand):", (.unverified[] | "  (\(.status)) \(.link)") else empty end'
echo ""
echo "Next: for each dead link, offer your page as the replacement. Point out the broken link first."
