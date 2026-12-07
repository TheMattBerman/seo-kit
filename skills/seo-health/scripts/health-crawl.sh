#!/usr/bin/env bash
# health-crawl.sh: technical crawl audit of the pages in your sitemap.
# Checks robots.txt, sitemap (and sitemap indexes), broken pages, redirect
# chains, missing title/description/canonical, noindex, mixed content and
# duplicate titles. Free; crawls your site at 1 request/second.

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
Usage: health-crawl.sh DOMAIN [--sitemap URL] [--limit N] [--json]

  --sitemap URL   Sitemap or sitemap index (default https://DOMAIN/sitemap.xml)
  --limit N       Pages to check (default 50)
  --json          Machine-readable output

Writes: $SEO_KIT_WORKSPACE/seo/health/crawl-<date>.json
USAGE
}

DOMAIN="" SITEMAP="" LIMIT=50 JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --sitemap) seo_need_value "$1" $#; SITEMAP="$2"; shift 2 ;;
    --limit) seo_need_value "$1" $#; LIMIT="$2"; shift 2 ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *) [ -z "$DOMAIN" ] || seo_die "one domain per run" 2; DOMAIN="$1"; shift ;;
  esac
done
[ -n "$DOMAIN" ] || { usage >&2; exit 2; }
seo_is_uint "$LIMIT" || seo_die "--limit must be a whole number" 2
require_bin jq python3
seo_load_env
WS=$(seo_workspace)
DOMAIN=$(seo_domain "$DOMAIN")
SITEMAP="${SITEMAP:-https://$DOMAIN/sitemap.xml}"
log() { [ "$JSON_MODE" = "1" ] || seo_log "-> $*"; }
seo_mktemp_dir

# robots.txt
log "Checking robots.txt..."
rc=0; seo_crawl "https://$DOMAIN/robots.txt" "$SEO_TMP/robots" "$SEO_TMP/rmeta" || rc=$?
[ "$rc" = "97" ] && exit 97
ROBOTS_STATUS=$(jq -r .status "$SEO_TMP/rmeta" 2>/dev/null || echo 0)
ROBOTS_SITEMAP=false
if [ "$ROBOTS_STATUS" = "200" ] && grep -qi '^[[:space:]]*sitemap:' "$SEO_TMP/robots"; then ROBOTS_SITEMAP=true; fi

# sitemap (follows indexes)
log "Reading sitemap $SITEMAP..."
rc=0; seo_sitemap_urls "$SITEMAP" "$LIMIT" 10 > "$SEO_TMP/urls" 2>"$SEO_TMP/smerr" || rc=$?
[ "$rc" = "97" ] && exit 97
SITEMAP_OK=$([ "$rc" = "0" ] && [ -s "$SEO_TMP/urls" ] && echo true || echo false)
SITEMAP_WARN=$(cat "$SEO_TMP/smerr" 2>/dev/null || true)
[ -n "$SITEMAP_WARN" ] && seo_log "$SITEMAP_WARN"
if [ "$SITEMAP_OK" != "true" ]; then
  seo_log "Sitemap $SITEMAP could not be read or listed no pages. Checking the homepage only."
  echo "https://$DOMAIN/" > "$SEO_TMP/urls"
fi

: > "$SEO_TMP/pages.jsonl"
while IFS= read -r PAGE; do
  [ -n "$PAGE" ] || continue
  rc=0; seo_crawl "$PAGE" "$SEO_TMP/body" "$SEO_TMP/meta" || rc=$?
  [ "$rc" = "97" ] && exit 97
  if [ "$(jq -r .status "$SEO_TMP/meta")" = "200" ]; then
    seo_py html_extract.py meta "$SEO_TMP/body" > "$SEO_TMP/m"
  else
    echo '{}' > "$SEO_TMP/m"
  fi
  jq -c --arg p "$PAGE" --slurpfile m "$SEO_TMP/m" '
    ($m[0]) as $h
    | {page: $p, status, redirects, final_url: .effective_url, x_robots_tag,
       title: ($h.title // null), description: ($h.description // null),
       canonical: ($h.canonical // null), robots: ($h.robots // null),
       mixed_content: ($h.mixed_content // 0)}' "$SEO_TMP/meta" >> "$SEO_TMP/pages.jsonl"
done < "$SEO_TMP/urls"

RESULT=$(jq -s --arg d "$DOMAIN" --arg date "$(seo_today)" --arg sm "$SITEMAP" \
  --argjson rs "$ROBOTS_STATUS" --argjson rsm "$ROBOTS_SITEMAP" --argjson smok "$SITEMAP_OK" '
  map(. + {issues: (
      (if .status != 200 then ["broken (HTTP \(.status))"] else [] end)
      + (if .redirects >= 2 then ["redirect chain (\(.redirects) hops -> \(.final_url))"] elif .redirects == 1 then ["redirects to \(.final_url)"] else [] end)
      + (if .status == 200 and (.title // "") == "" then ["no title"] else [] end)
      + (if .status == 200 and (.description // "") == "" then ["no meta description"] else [] end)
      + (if .status == 200 and (.canonical // "") == "" then ["no canonical"] else [] end)
      + (if ((.robots // "") + " " + (.x_robots_tag // "") | ascii_downcase | test("noindex")) then ["noindex"] else [] end)
      + (if .mixed_content > 0 then ["mixed content (\(.mixed_content) http:// resources)"] else [] end))}) as $pages
  | ($pages | map(select(.status == 200 and (.title // "") != "")) | group_by(.title) | map(select(length > 1) | {title: .[0].title, pages: map(.page)})) as $dups
  | {date: $date, domain: $d, sitemap: $sm,
     robots_txt: {status: $rs, lists_sitemap: $rsm}, sitemap_ok: $smok,
     pages_checked: ($pages | length),
     summary: {
       broken: ($pages | map(select(.status != 200)) | length),
       redirect_chains: ($pages | map(select(.redirects >= 2)) | length),
       missing_title: ($pages | map(select(.status == 200 and (.title // "") == "")) | length),
       missing_description: ($pages | map(select(.status == 200 and (.description // "") == "")) | length),
       missing_canonical: ($pages | map(select(.status == 200 and (.canonical // "") == "")) | length),
       noindex: ($pages | map(select(.issues | any(. == "noindex"))) | length),
       mixed_content: ($pages | map(select(.mixed_content > 0)) | length),
       duplicate_titles: ($dups | length)},
     duplicate_titles: $dups,
     pages: $pages}' "$SEO_TMP/pages.jsonl")

seo_write_json "$RESULT" "$WS/seo/health/crawl-$(seo_today).json"

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi
echo "Crawl health: $DOMAIN"
printf '%s' "$RESULT" | jq -r '
  "  robots.txt: \(if .robots_txt.status == 200 then "found\(if .robots_txt.lists_sitemap then ", lists a sitemap" else ", does NOT list a sitemap" end)" else "missing (HTTP \(.robots_txt.status))" end)",
  "  sitemap: \(if .sitemap_ok then "ok" else "could not be read" end) (\(.sitemap))",
  "",
  (.pages[] | select(.issues | length > 0) | "  \(.page): \(.issues | join("; "))"),
  "",
  "Summary (\(.pages_checked) pages checked):",
  (.summary | to_entries[] | "  \(.key): \(.value)")'
echo "  Snapshot: $WS/seo/health/crawl-$(seo_today).json"
