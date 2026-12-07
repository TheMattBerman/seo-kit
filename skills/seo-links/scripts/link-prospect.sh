#!/usr/bin/env bash
# link-prospect.sh: resource pages, roundups and "best tools" lists in your
# niche that you could get listed on. One DataForSEO SERP call per query.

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
Usage: link-prospect.sh NICHE_KEYWORD [options]

Options:
  --limit N            Results per query, the SERP depth (default 20)
  --location-code N    DataForSEO location (default 2840)
  --language CODE      Language (default en)
  --json               Machine-readable output
  -h, --help           Show this help

Runs 5 queries (best tools, resources list, top software, alternatives,
ultimate guide). Needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD (5 SERP calls,
a few cents). Without them it prints the queries to run by hand and exits 0.
USAGE
}

KEYWORD="" LIMIT=20 LOCATION_CODE=2840 LANGUAGE=en JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --limit) seo_need_value "$1" $#; LIMIT="$2"; shift 2 ;;
    --location-code) seo_need_value "$1" $#; LOCATION_CODE="$2"; shift 2 ;;
    --language) seo_need_value "$1" $#; LANGUAGE="$2"; shift 2 ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *) [ -z "$KEYWORD" ] || seo_die "one keyword per run (quote multi-word keywords)" 2; KEYWORD="$1"; shift ;;
  esac
done
[ -n "$KEYWORD" ] || { usage >&2; exit 2; }
seo_is_uint "$LIMIT" && [ "$LIMIT" -ge 1 ] && [ "$LIMIT" -le 100 ] || seo_die "--limit must be 1-100" 2
require_bin jq python3
seo_load_env

QUERIES=$(printf '%s\n' "$KEYWORD best tools" "$KEYWORD resources list" "$KEYWORD top software" "$KEYWORD alternatives" "$KEYWORD ultimate guide")

if ! dfs_has_creds; then
  if [ "$JSON_MODE" = "1" ]; then
    printf '%s\n' "$QUERIES" | jq -Rn --arg k "$KEYWORD" '{keyword: $k, data_source: "none",
      reason: "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD", manual_queries: [inputs]}'
  else
    echo "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD for automatic search. Run these by hand:"
    printf '%s\n' "$QUERIES" | awk '{print "  " NR ". " $0}'
    echo "Look for pages that curate many links, check whether you're listed, pitch for inclusion."
  fi
  exit 0
fi

ROWS='[]'
while IFS= read -r Q; do
  [ -n "$Q" ] || continue
  [ "$JSON_MODE" = "1" ] || seo_log "-> SERP: $Q"
  TASK=$(jq -cn --arg k "$Q" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" --argjson d "$LIMIT" \
    '{keyword: $k, language_code: $l, location_code: $loc, depth: $d}')
  RESP=$(dfs_post /v3/serp/google/organic/live/advanced "$TASK")
  ROWS=$(printf '%s' "$ROWS" | jq -c --arg q "$Q" --argjson r "$RESP" --argjson lim "$LIMIT" \
    '. + ([($r.tasks[0].result[0].items // [])[] | select(.type == "organic")] | .[0:$lim]
          | map({query: $q, rank: .rank_absolute, title, url, domain}))')
done <<EOF2
$QUERIES
EOF2

RESULT=$(printf '%s' "$ROWS" | jq --arg k "$KEYWORD" '{keyword: $k, data_source: "dataforseo",
  prospects: (unique_by(.url) | sort_by(.rank))}')
if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi
echo "Resource-page prospects for: $KEYWORD"
printf '%s' "$RESULT" | jq -r '.prospects[] | "  [\(.rank)] \(.title)\n      \(.url)   (query: \(.query))"'
echo ""
echo "Next: open each page, confirm it curates outside links, check whether you're listed, then pitch."
