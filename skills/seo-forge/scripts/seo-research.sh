#!/usr/bin/env bash
# seo-research.sh: SERP, People Also Ask, volume and related keywords for one
# target keyword, from DataForSEO. Without credentials it prints a fallback
# plan for the agent's web search tool and exits 0 (documented degrade).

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
Usage: seo-research.sh "target keyword" [options]

Options:
  --location-code N   DataForSEO location (default 2840 = United States;
                      2826 = United Kingdom, 2036 = Australia)
  --language CODE     Language code (default en)
  --paa-depth N       Expand People Also Ask N levels (0-4, default 0 = no
                      extra cost)
  --no-cache          Bypass the 24h response cache
  --json              Machine-readable output
  -h, --help          Show this help

Needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD for live data (3 calls, roughly
$0.08-0.2). Without them, prints a web-search fallback plan and exits 0.
USAGE
}

KEYWORD="" LOCATION_CODE=2840 LANGUAGE=en PAA_DEPTH=0 JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --location-code|--location) seo_need_value "$1" $#; LOCATION_CODE="$2"; shift 2 ;;
    --language|--lang) seo_need_value "$1" $#; LANGUAGE="$2"; shift 2 ;;
    --paa-depth) seo_need_value "$1" $#; PAA_DEPTH="$2"; shift 2 ;;
    --no-cache) export SEO_KIT_NO_CACHE=1; shift ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; [ $# -gt 0 ] && { KEYWORD="$1"; shift; } ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *)
      [ -z "$KEYWORD" ] || seo_die "only one keyword per run (got '$KEYWORD' and '$1'); quote multi-word keywords" 2
      KEYWORD="$1"; shift ;;
  esac
done

[ -n "$KEYWORD" ] || { usage >&2; exit 2; }
seo_is_uint "$LOCATION_CODE" || seo_die "--location-code must be a number" 2
case "$PAA_DEPTH" in 0|1|2|3|4) ;; *) seo_die "--paa-depth must be 0-4" 2 ;; esac
require_bin jq python3
seo_load_env

TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

if ! dfs_has_creds; then
  if [ "$JSON_MODE" = "1" ]; then
    jq -n --arg k "$KEYWORD" --arg t "$TIMESTAMP" '{
      keyword: $k, timestamp: $t, data_source: "none",
      note: "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD for live data. Use your agent web search tool for SERP analysis instead.",
      serp_results: [], paa_questions: [], featured_snippet: null, ai_overview: {present: null, references: []},
      search_volume: null, competition: null, competition_index: null, cpc: null, related_keywords: []}'
  else
    echo "=== SEO Research: $KEYWORD ==="
    echo "Data source: none (needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD for live data)"
    echo ""
    echo "Fallback with your agent's web search tool:"
    echo "  - Search: $KEYWORD"
    echo "  - Capture the top 5-10 organic results (title, URL, format, angle)"
    echo "  - Capture People Also Ask questions"
    echo "  - Note featured snippet format and whether an AI Overview appears"
  fi
  exit 0
fi

COMMON=$(jq -cn --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" '{language_code: $l, location_code: $loc}')

SERP_TASK=$(printf '%s' "$COMMON" | jq -c --arg k "$KEYWORD" --argjson d "$PAA_DEPTH" \
  '. + {keyword: $k, depth: 10} + (if $d > 0 then {people_also_ask_click_depth: $d} else {} end)')
SERP=$(dfs_post /v3/serp/google/organic/live/advanced "$SERP_TASK")

KW_TASK=$(printf '%s' "$COMMON" | jq -c --arg k "$KEYWORD" '. + {keywords: [$k]}')
NOTES='[]'
rc=0; VOLUME=$(dfs_post /v3/keywords_data/google_ads/search_volume/live "$KW_TASK") || rc=$?
if [ "$rc" = "6" ]; then
  VOLUME='{}'; RELATED='{}'
  NOTES='["Keyword has characters Google Ads data does not accept (quotes, symbols, emoji) or is over 80 chars / 10 words: volume and related keywords skipped. SERP data is still live."]'
elif [ "$rc" != "0" ]; then
  exit "$rc"
else
  RELATED=$(dfs_post /v3/keywords_data/google_ads/keywords_for_keywords/live "$KW_TASK")
fi

RESULT=$(jq -n --arg k "$KEYWORD" --arg t "$TIMESTAMP" --argjson loc "$LOCATION_CODE" --arg lang "$LANGUAGE" \
  --argjson serp "$SERP" --argjson vol "$VOLUME" --argjson rel "$RELATED" --argjson notes "$NOTES" '
  ($serp.tasks[0].result[0].items // []) as $items
  | ($vol.tasks[0].result[0] // {}) as $v
  | {
    keyword: $k, timestamp: $t, location_code: $loc, language_code: $lang,
    data_source: "dataforseo_live", notices: $notes,
    serp_results: [ $items[] | select(.type == "organic") | {position: .rank_absolute, title, url, description, domain} ][0:10],
    paa_questions: [ $items[] | select(.type == "people_also_ask") | .items[]? | .title // empty ],
    featured_snippet: ([ $items[] | select(.type == "featured_snippet") | {url, title, domain} ] | first // null),
    ai_overview: {
      present: any($items[]; .type == "ai_overview"),
      references: [ $items[] | select(.type == "ai_overview") | .references[]? | .url ] },
    serp_features: ($serp.tasks[0].result[0].item_types // []),
    search_volume: ($v.search_volume // null),
    competition: ($v.competition // null),
    competition_index: ($v.competition_index // null),
    cpc: ($v.cpc // null),
    related_keywords: ([ ($rel.tasks[0].result // [])[] | {keyword, search_volume, competition} ]
      | sort_by(-(.search_volume // 0)) | .[0:20])
  }')

if [ "$JSON_MODE" = "1" ]; then
  printf '%s\n' "$RESULT" | jq .
  exit 0
fi

echo "=== SEO Research: $KEYWORD ==="
echo "Data source: DataForSEO (live)   location: $LOCATION_CODE   language: $LANGUAGE"
echo ""
echo "--- SERP (top 10 organic) ---"
printf '%s' "$RESULT" | jq -r '.serp_results[] | "\(.position). \(.title)\n   \(.url)\n   \(.description // "(no description)")\n"'
echo "--- SERP features ---"
printf '%s' "$RESULT" | jq -r '"Featured snippet: \(.featured_snippet.url // "none")",
  "AI Overview: \(if .ai_overview.present then "yes (cites \(.ai_overview.references | length) URLs)" else "no" end)",
  "Features: \(.serp_features | join(", "))"'
echo ""
echo "--- People Also Ask ---"
printf '%s' "$RESULT" | jq -r 'if (.paa_questions | length) == 0 then "none captured" else .paa_questions[] | "- \(.)" end'
echo ""
echo "--- Search data ---"
printf '%s' "$RESULT" | jq -r '"Monthly volume: \(.search_volume // "unknown")",
  "Competition (paid): \(.competition // "unknown") (index \(.competition_index // "?"))",
  "CPC: \(.cpc // "?")"'
echo ""
echo "--- Related keywords ---"
printf '%s' "$RESULT" | jq -r '.related_keywords[] | "\(.keyword) (\(.search_volume // "?")/mo)"'
