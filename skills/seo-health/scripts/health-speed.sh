#!/usr/bin/env bash
# health-speed.sh: PageSpeed Insights + Core Web Vitals for one URL.
# API errors (quota, bad URL) exit non-zero and never write a snapshot.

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
Usage: health-speed.sh URL [--mobile | --desktop | --both] [--json]

PageSpeed Insights lab scores plus Chrome UX Report field data (LCP, INP,
CLS). Field data may come from the whole origin when the URL has too little
traffic; the output says so (field_data_scope: url | origin | none).

Free. PAGESPEED_API_KEY is optional but avoids tight anonymous rate limits.
Writes: $SEO_KIT_WORKSPACE/seo/health/speed-<date>-<strategy>.json
USAGE
}

URL="" STRATEGIES="mobile desktop" JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --mobile) STRATEGIES="mobile"; shift ;;
    --desktop) STRATEGIES="desktop"; shift ;;
    --both) STRATEGIES="mobile desktop"; shift ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *) [ -z "$URL" ] || seo_die "one URL per run" 2; URL="$1"; shift ;;
  esac
done
[ -n "$URL" ] || { usage >&2; exit 2; }
case "$URL" in http://*|https://*) ;; *) URL="https://$URL" ;; esac
require_bin jq python3
seo_load_env
WS=$(seo_workspace)
[ -n "${PAGESPEED_API_KEY:-}" ] || seo_warn "no PAGESPEED_API_KEY: anonymous PageSpeed quota is small; 429 errors mean add a free key (SETUP.md)."

RESULTS='[]' FAILED=0
for STRATEGY in $STRATEGIES; do
  API="https://www.googleapis.com/pagespeedonline/v5/runPagespeed?url=$(uri_encode "$URL")&strategy=$STRATEGY&category=performance&category=seo&category=accessibility"
  [ "$JSON_MODE" = "1" ] || seo_log "-> PageSpeed ($STRATEGY): $URL"
  rc=0; RESP=$(http_json GET "$API" "" "goog-key:PAGESPEED_API_KEY") || rc=$?
  [ "$rc" = "97" ] && exit 97
  if [ "$rc" != "0" ] || printf '%s' "$RESP" | jq -e '.error' >/dev/null 2>&1; then
    MSG=$(printf '%s' "$RESP" | jq -r '"\(.error.code // "HTTP error"): \(.error.message // "no message")"' 2>/dev/null || echo "network error")
    seo_log "ERROR: PageSpeed API failed for $STRATEGY: $MSG. No snapshot written."
    case "$MSG" in 429*) seo_log "Quota exceeded: add PAGESPEED_API_KEY (free) or wait a minute." ;; esac
    FAILED=1
    continue
  fi
  SNAP=$(printf '%s' "$RESP" | jq --arg s "$STRATEGY" --arg u "$URL" --arg d "$(seo_today)" '
    def pct: if . == null then null else (. * 100 | round) end;
    (.loadingExperience // {}) as $le
    | (if ($le.metrics // null) != null and ($le.origin_fallback // false) == false then "url"
       elif ($le.metrics // null) != null or (.originLoadingExperience.metrics // null) != null then "origin"
       else "none" end) as $scope
    | (if $scope == "url" or (($le.metrics // null) != null) then $le else (.originLoadingExperience // {}) end) as $fd
    | {
      date: $d, strategy: $s, url: $u,
      performance: (.lighthouseResult.categories.performance.score | pct),
      seo: (.lighthouseResult.categories.seo.score | pct),
      accessibility: (.lighthouseResult.categories.accessibility.score | pct),
      field_data_scope: $scope,
      field_overall_category: ($fd.overall_category // null),
      lcp_ms: ($fd.metrics.LARGEST_CONTENTFUL_PAINT_MS.percentile // null),
      inp_ms: ($fd.metrics.INTERACTION_TO_NEXT_PAINT.percentile // null),
      cls: (($fd.metrics.CUMULATIVE_LAYOUT_SHIFT_SCORE.percentile // null) | if . == null then null else . / 100 end),
      lab: {
        fcp_ms: (.lighthouseResult.audits["first-contentful-paint"].numericValue // null | if . then round else . end),
        speed_index_ms: (.lighthouseResult.audits["speed-index"].numericValue // null | if . then round else . end),
        ttfb_ms: (.lighthouseResult.audits["server-response-time"].numericValue // null | if . then round else . end)},
      opportunities: ([.lighthouseResult.audits // {} | to_entries[]
        | select((.value.details.overallSavingsMs // 0) > 0)
        | {title: .value.title, savings_ms: (.value.details.overallSavingsMs | round)}]
        | sort_by(-.savings_ms) | .[0:5])
    }')
  if [ "$(printf '%s' "$SNAP" | jq '.performance')" = "null" ]; then
    seo_log "ERROR: PageSpeed returned no Lighthouse scores for $STRATEGY. No snapshot written."
    FAILED=1; continue
  fi
  OUT="$WS/seo/health/speed-$(seo_today)-$STRATEGY.json"
  seo_write_json "$SNAP" "$OUT"
  RESULTS=$(printf '%s' "$RESULTS" | jq -c --argjson s "$SNAP" --arg f "$OUT" '. + [$s + {snapshot: $f}]')
done

if [ "$JSON_MODE" = "1" ]; then
  printf '%s' "$RESULTS" | jq --argjson f "$FAILED" '{results: ., errors: ($f == 1)}'
else
  printf '%s' "$RESULTS" | jq -r '
    def rate(v; good; poor): if v == null then "no data" elif v <= good then "GOOD" elif v <= poor then "NEEDS WORK" else "POOR" end;
    .[] | "",
    "[\(.strategy)] performance \(.performance)/100, SEO \(.seo)/100, accessibility \(.accessibility)/100",
    "  Field data (\(if .field_data_scope == "origin" then "ORIGIN-LEVEL: whole site, not this URL" elif .field_data_scope == "url" then "this URL" else "none: not enough traffic" end)): \(.field_overall_category // "-")",
    "    LCP \(if .lcp_ms then "\(.lcp_ms / 1000)s" else "-" end)  \(rate(.lcp_ms; 2500; 4000))   (good < 2.5s)",
    "    INP \(if .inp_ms then "\(.inp_ms)ms" else "-" end)  \(rate(.inp_ms; 200; 500))   (good < 200ms)",
    "    CLS \(.cls // "-")  \(rate(.cls; 0.1; 0.25))   (good < 0.1)",
    "  Lab: FCP \(.lab.fcp_ms // "-")ms, Speed Index \(.lab.speed_index_ms // "-")ms, TTFB \(.lab.ttfb_ms // "-")ms",
    "  Top opportunities:", (.opportunities[] | "    - \(.title) (~\(.savings_ms)ms)"),
    "  Snapshot: \(.snapshot)"'
fi
exit "$FAILED"
