#!/usr/bin/env bash
# health-images.sh: image SEO/performance audit across your top pages.
# Missing alt text and dimensions, lazy-loading mistakes, heavy PNGs.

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
Usage: health-images.sh DOMAIN [options]

  --pages N         Pages to check from the sitemap (default 10)
  --sitemap URL     Sitemap or index (default https://DOMAIN/sitemap.xml)
  --min-bytes N     Flag PNG/BMP/TIFF images above this size (default 102400)
  --json            Machine-readable output

Rules:
  - alt attribute missing -> flagged (alt="" is fine for decorative images)
  - width/height missing -> layout shift (CLS) risk
  - loading="lazy" on the FIRST image -> error: it is probably the LCP image
  - images after the first two without loading="lazy" -> suggestion
  - PNG/BMP/TIFF over --min-bytes -> consider WebP/AVIF (small logos are fine)
Writes: $SEO_KIT_WORKSPACE/seo/health/images-<date>.json
USAGE
}

DOMAIN="" PAGES=10 SITEMAP="" MIN_BYTES=102400 JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --pages) seo_need_value "$1" $#; PAGES="$2"; shift 2 ;;
    --sitemap) seo_need_value "$1" $#; SITEMAP="$2"; shift 2 ;;
    --min-bytes) seo_need_value "$1" $#; MIN_BYTES="$2"; shift 2 ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *) [ -z "$DOMAIN" ] || seo_die "one domain per run" 2; DOMAIN="$1"; shift ;;
  esac
done
[ -n "$DOMAIN" ] || { usage >&2; exit 2; }
seo_is_uint "$PAGES" && seo_is_uint "$MIN_BYTES" || seo_die "--pages and --min-bytes must be whole numbers" 2
require_bin jq python3
seo_load_env
WS=$(seo_workspace)
DOMAIN=$(seo_domain "$DOMAIN")
SITEMAP="${SITEMAP:-https://$DOMAIN/sitemap.xml}"
seo_mktemp_dir
export SEO_KIT_MAX_REQUESTS=$(( PAGES * 25 + 20 )) SEO_KIT_REQ_COUNT_FILE="$SEO_TMP/requests"

rc=0; seo_sitemap_urls "$SITEMAP" "$PAGES" 10 > "$SEO_TMP/urls" || rc=$?
[ "$rc" = "97" ] && exit 97
if [ "$rc" != "0" ] || [ ! -s "$SEO_TMP/urls" ]; then
  seo_log "No usable sitemap at $SITEMAP. Checking the homepage only."
  echo "https://$DOMAIN/" > "$SEO_TMP/urls"
fi

: > "$SEO_TMP/pages.jsonl"
while IFS= read -r PAGE; do
  [ -n "$PAGE" ] || continue
  rc=0; seo_crawl "$PAGE" "$SEO_TMP/body" "$SEO_TMP/meta" || rc=$?
  [ "$rc" = "97" ] && exit 97
  [ "$rc" = "0" ] && [ "$(jq -r .status "$SEO_TMP/meta")" = "200" ] || {
    jq -cn --arg p "$PAGE" '{page: $p, fetched: false, images: []}' >> "$SEO_TMP/pages.jsonl"; continue; }
  BASE=$(jq -r .effective_url "$SEO_TMP/meta")
  seo_py html_extract.py imgs "$SEO_TMP/body" > "$SEO_TMP/imgs"
  # size check only for raster formats that usually have a better modern option
  : > "$SEO_TMP/sizes"
  jq -r '.[] | .src' "$SEO_TMP/imgs" | while IFS= read -r SRC; do
    case "$(printf '%s' "$SRC" | tr 'A-Z' 'a-z' | sed 's/[?#].*$//')" in
      *.png|*.bmp|*.tif|*.tiff) ;;
      *) continue ;;
    esac
    ABS=$(python3 -I -c 'import sys,urllib.parse as u; print(u.urljoin(sys.argv[1], sys.argv[2]))' "$BASE" "$SRC")
    r=0; seo_crawl -I "$ABS" "$SEO_TMP/hb" "$SEO_TMP/hm" || r=$?
    [ "$r" = "97" ] && exit 97
    [ "$r" = "0" ] || continue
    jq -c --arg s "$SRC" '{src: $s, bytes: (.content_length // null | if type == "string" then tonumber? else . end)}' "$SEO_TMP/hm" >> "$SEO_TMP/sizes"
  done
  jq -cn --arg p "$PAGE" --slurpfile imgs "$SEO_TMP/imgs" --slurpfile sizes "$SEO_TMP/sizes" --argjson min "$MIN_BYTES" '
    ($sizes | map({(.src): .bytes}) | add // {}) as $sz
    | ($imgs[0]) as $list
    | {page: $p, fetched: true,
       images: [ $list | to_entries[] | .key as $i | .value as $im
         | ($sz[$im.src] // null) as $b
         | $im + {index: $i, bytes: $b, issues: (
             (if $im.alt == null then ["missing alt"] else [] end)
             + (if ($im.width == null or $im.height == null) then ["missing width/height"] else [] end)
             + (if $i == 0 and $im.loading == "lazy" then ["lazy-loaded first image (likely LCP): remove loading=lazy"] else [] end)
             + (if $i >= 2 and $im.loading != "lazy" then ["below-the-fold candidate: add loading=lazy"] else [] end)
             + (if $b != null and $b > $min then ["heavy \($b) bytes PNG/BMP/TIFF: consider WebP/AVIF"] else [] end))} ]}' \
    >> "$SEO_TMP/pages.jsonl"
done < "$SEO_TMP/urls"

RESULT=$(jq -s --arg d "$DOMAIN" --arg date "$(seo_today)" '
  def count(f): [.[].images[] | select(.issues | any(f))] | length;
  {date: $date, domain: $d,
   pages: map({page, fetched, image_count: (.images | length), images}),
   summary: {
     pages_checked: length,
     total_images: ([.[].images | length] | add // 0),
     missing_alt: count(. == "missing alt"),
     missing_dimensions: count(. == "missing width/height"),
     lazy_lcp: count(startswith("lazy-loaded first image")),
     missing_lazy: count(startswith("below-the-fold")),
     heavy_legacy_format: count(startswith("heavy "))}}' "$SEO_TMP/pages.jsonl")
seo_write_json "$RESULT" "$WS/seo/health/images-$(seo_today).json"

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi
echo "Image audit: $DOMAIN"
printf '%s' "$RESULT" | jq -r '
  (.pages[] | "  \(.page): \(.image_count) images\(if .fetched then "" else " (could not fetch)" end)",
    (.images[] | select(.issues | length > 0) | "     \(.src): \(.issues | join("; "))")),
  "", "Summary:", (.summary | to_entries[] | "  \(.key): \(.value)")'
echo "  Snapshot: $WS/seo/health/images-$(seo_today).json"
