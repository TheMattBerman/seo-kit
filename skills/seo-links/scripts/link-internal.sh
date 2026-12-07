#!/usr/bin/env bash
# link-internal.sh: internal-link audit from your sitemap. Finds orphan pages
# (no internal links pointing at them) and thinly linked pages. Free; crawls
# your own site at 1 request/second.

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
Usage: link-internal.sh DOMAIN [options]

Options:
  --sitemap URL       Sitemap or sitemap index (default https://DOMAIN/sitemap.xml)
  --max-pages N       Pages to crawl (default 50)
  --max-sitemaps N    Sitemap files to read when following an index (default 10)
  --keep-query        Treat ?query variants as different pages
  --json              Machine-readable output
  -h, --help          Show this help

Orphans are pages in the crawled set that no other crawled page links to.
Increase --max-pages on big sites: a page can only be credited with links
from pages that were crawled.
USAGE
}

DOMAIN="" SITEMAP="" MAX_PAGES=50 MAX_MAPS=10 KEEP_QUERY="" JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --sitemap) seo_need_value "$1" $#; SITEMAP="$2"; shift 2 ;;
    --max-pages) seo_need_value "$1" $#; MAX_PAGES="$2"; shift 2 ;;
    --max-sitemaps) seo_need_value "$1" $#; MAX_MAPS="$2"; shift 2 ;;
    --keep-query) KEEP_QUERY="--keep-query"; shift ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *) [ -z "$DOMAIN" ] || seo_die "one domain per run" 2; DOMAIN="$1"; shift ;;
  esac
done
[ -n "$DOMAIN" ] || { usage >&2; exit 2; }
seo_is_uint "$MAX_PAGES" && seo_is_uint "$MAX_MAPS" || seo_die "--max-pages and --max-sitemaps must be whole numbers" 2
require_bin jq python3
seo_load_env
DOMAIN=$(seo_domain "$DOMAIN")
SITEMAP="${SITEMAP:-https://$DOMAIN/sitemap.xml}"
log() { [ "$JSON_MODE" = "1" ] || seo_log "-> $*"; }

seo_mktemp_dir
log "Reading sitemap $SITEMAP..."
rc=0; seo_sitemap_urls "$SITEMAP" "$MAX_PAGES" "$MAX_MAPS" > "$SEO_TMP/urls" || rc=$?
[ "$rc" = "97" ] && exit 97
[ "$rc" = "0" ] && [ -s "$SEO_TMP/urls" ] || seo_die "could not read any page URLs from $SITEMAP. Pass the right one with --sitemap URL." 1
log "Crawling $(wc -l < "$SEO_TMP/urls" | tr -d ' ') pages..."

echo '{}' > "$SEO_TMP/graph.json"
FAILED='[]'
while IFS= read -r PAGE; do
  [ -n "$PAGE" ] || continue
  rc=0; seo_crawl "$PAGE" "$SEO_TMP/page" "$SEO_TMP/meta" || rc=$?
  [ "$rc" = "97" ] && exit 97
  status=$(jq -r .status "$SEO_TMP/meta" 2>/dev/null || echo 0)
  if [ "$rc" != "0" ] || [ "$status" != "200" ]; then
    FAILED=$(printf '%s' "$FAILED" | jq -c --arg p "$PAGE" --arg s "$status" '. + [{page: $p, status: ($s|tonumber? // 0)}]')
    links='[]'
  else
    links=$(seo_py html_extract.py links "$(jq -r .effective_url "$SEO_TMP/meta")" "$SEO_TMP/page")
  fi
  jq -c --arg p "$PAGE" --argjson l "$links" '. + {($p): $l}' "$SEO_TMP/graph.json" > "$SEO_TMP/g2" && mv "$SEO_TMP/g2" "$SEO_TMP/graph.json"
done < "$SEO_TMP/urls"

# shellcheck disable=SC2086
GRAPH=$(seo_py seo_util.py graph "$DOMAIN" "$SEO_TMP/graph.json" $KEEP_QUERY)
RESULT=$(printf '%s' "$GRAPH" | jq --arg d "$DOMAIN" --arg s "$SITEMAP" --argjson f "$FAILED" \
  '{domain: $d, sitemap: $s} + . + {fetch_failed: $f}')

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi
echo "Internal link audit: $DOMAIN ($(printf '%s' "$RESULT" | jq .pages_crawled) pages)"
echo ""
echo "ORPHAN PAGES (no internal links from crawled pages):"
printf '%s' "$RESULT" | jq -r 'if (.orphans|length) == 0 then "  none" else .orphans[] | "  \(.)" end'
echo ""
echo "THIN (1-2 inbound internal links):"
printf '%s' "$RESULT" | jq -r 'if (.thin|length) == 0 then "  none" else .thin[] | "  \(.page) (\(.inbound) inbound)" end'
printf '%s' "$RESULT" | jq -r 'if (.fetch_failed|length) > 0 then "\nCould not fetch:", (.fetch_failed[] | "  \(.page) (HTTP \(.status))") else empty end'
echo ""
echo "Next: link to each orphan from 2-3 related pages, using the anchor text you want it to rank for."
