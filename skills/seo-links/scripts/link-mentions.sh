#!/usr/bin/env bash
# link-mentions.sh: pages that mention your brand but don't link to you.
# Finds candidates with a DataForSEO SERP query ("brand" -site:domain), then
# fetches each page (robots.txt honored, 1 request/second per host) and keeps
# only the ones with no link to your domain.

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
Usage: link-mentions.sh BRAND YOUR_DOMAIN [options]

Options:
  --depth N            SERP results to scan (default 30)
  --max-pages N        Pages to fetch and check (default 20)
  --location-code N    DataForSEO location (default 2840)
  --language CODE      Language (default en)
  --json               Machine-readable output
  -h, --help           Show this help

Needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD (one SERP call, about $0.01).
Without them it prints search queries to run by hand and exits 0.
USAGE
}

BRAND="" DOMAIN="" DEPTH=30 MAX_PAGES=20 LOCATION_CODE=2840 LANGUAGE=en JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --depth) seo_need_value "$1" $#; DEPTH="$2"; shift 2 ;;
    --max-pages) seo_need_value "$1" $#; MAX_PAGES="$2"; shift 2 ;;
    --location-code) seo_need_value "$1" $#; LOCATION_CODE="$2"; shift 2 ;;
    --language) seo_need_value "$1" $#; LANGUAGE="$2"; shift 2 ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *)
      if [ -z "$BRAND" ]; then BRAND="$1"; elif [ -z "$DOMAIN" ]; then DOMAIN="$1"; else seo_die "unexpected argument: $1" 2; fi
      shift ;;
  esac
done
[ -n "$BRAND" ] && [ -n "$DOMAIN" ] || { usage >&2; exit 2; }
for n in "$DEPTH" "$MAX_PAGES" "$LOCATION_CODE"; do seo_is_uint "$n" || seo_die "numeric options must be whole numbers" 2; done
require_bin jq python3
seo_load_env
DOMAIN=$(seo_domain "$DOMAIN")
QUERY="\"$BRAND\" -site:$DOMAIN"

if ! dfs_has_creds; then
  if [ "$JSON_MODE" = "1" ]; then
    jq -n --arg b "$BRAND" --arg d "$DOMAIN" '{brand: $b, domain: $d, data_source: "none",
      reason: "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD",
      manual_queries: ["\"\($b)\" -site:\($d)", "\"\($b)\" review -site:\($d)", "\"\($b)\" alternatives -site:\($d)"]}'
  else
    echo "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD for automatic discovery. Search these by hand:"
    echo "  1. \"$BRAND\" -site:$DOMAIN"
    echo "  2. \"$BRAND\" review -site:$DOMAIN"
    echo "  3. \"$BRAND\" alternatives -site:$DOMAIN"
    echo "Then open each result and check whether it links to $DOMAIN."
  fi
  exit 0
fi

seo_mktemp_dir
TASK=$(jq -cn --arg k "$QUERY" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" --argjson d "$DEPTH" \
  '{keyword: $k, language_code: $l, location_code: $loc, depth: $d}')
SERP=$(dfs_post /v3/serp/google/organic/live/advanced "$TASK")
printf '%s' "$SERP" | jq -r '[(.tasks[0].result[0].items // [])[] | select(.type == "organic")] | .[] | [.url, (.title // ""), (.rank_absolute|tostring)] | @tsv' \
  | head -n "$MAX_PAGES" > "$SEO_TMP/candidates.tsv"

: > "$SEO_TMP/rows.jsonl"
while IFS="$(printf '\t')" read -r url title rank; do
  [ -n "$url" ] || continue
  status="unverified" reason=""
  rc=0; seo_crawl -R "$url" "$SEO_TMP/page" "$SEO_TMP/meta" || rc=$?
  case "$rc" in
    0)
      code=$(jq -r .status "$SEO_TMP/meta")
      if [ "$code" = "200" ]; then
        if seo_py html_extract.py links "$url" "$SEO_TMP/page" | jq -e --arg d "$DOMAIN" \
            'any(.[]; (sub("^[a-zA-Z]+://"; "") | sub("[/?#:].*$"; "") | ascii_downcase) as $h | $h == $d or ($h | endswith("." + $d)))' >/dev/null; then
          status="linked"
        else
          status="unlinked"
        fi
      else
        reason="HTTP $code"
      fi ;;
    10) reason="robots.txt disallows fetching" ;;
    97) exit 97 ;;
    *) reason="fetch failed" ;;
  esac
  jq -cn --arg u "$url" --arg t "$title" --arg r "$rank" --arg s "$status" --arg why "$reason" \
    '{url: $u, title: $t, rank: ($r|tonumber? // null), status: $s, reason: (if $why == "" then null else $why end)}' >> "$SEO_TMP/rows.jsonl"
done < "$SEO_TMP/candidates.tsv"

RESULT=$(jq -s --arg b "$BRAND" --arg d "$DOMAIN" --arg q "$QUERY" '{
  brand: $b, domain: $d, query: $q, data_source: "dataforseo",
  checked: length,
  unlinked: map(select(.status == "unlinked") | del(.status, .reason)),
  linked_count: (map(select(.status == "linked")) | length),
  unverified: map(select(.status == "unverified") | del(.status))}' "$SEO_TMP/rows.jsonl")

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi
echo "Unlinked mentions of \"$BRAND\" (pages that mention you without linking to $DOMAIN):"
printf '%s' "$RESULT" | jq -r '.unlinked[] | "  [\(.rank)] \(.title)\n      \(.url)"'
printf '%s' "$RESULT" | jq -r '"\nChecked \(.checked) pages: \(.unlinked|length) unlinked, \(.linked_count) already link to you, \(.unverified|length) could not be checked."'
printf '%s' "$RESULT" | jq -r '.unverified[] | "  unverified (\(.reason)): \(.url)"'
echo ""
echo "Outreach: thank them for the mention and ask for a link to the page they referenced."
