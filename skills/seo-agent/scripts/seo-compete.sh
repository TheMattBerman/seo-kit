#!/usr/bin/env bash
# seo-compete.sh: competitor keyword gaps via DataForSEO Labs.
#
# Gap mode (default): keywords where the competitor ranks top-N and you don't
# rank at all (domain_intersection with intersections=false).
# Shared mode (--shared): keywords you both rank for, with both positions.
# Writes seo/competitor-gaps.json.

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
Usage: seo-compete.sh --site example.com --competitor rival.com [options]

Options:
  --site DOMAIN          Your domain (default: `site` in seo/config.yaml)
  --competitor DOMAIN    Competitor to analyze (repeatable)
  --all-competitors      Use every competitor listed in seo/config.yaml
  --shared               Keywords you BOTH rank for ("they outrank you" list)
  --limit N              Keywords per competitor (default 30)
  --max-position N       Competitor must rank at or above this (default 20)
  --location-code N      DataForSEO location (default 2840 = United States)
  --language CODE        DataForSEO language (default en)
  --no-cache             Bypass the 24h response cache
  --json                 Machine-readable output
  -h, --help             Show this help

Needs: DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD (about $0.01-0.03 per call).
Writes: $SEO_KIT_WORKSPACE/seo/competitor-gaps.json
USAGE
}

SITE="" COMPETITORS="" ALL=0 SHARED=0 LIMIT=30 MAXPOS=20 LOCATION_CODE="" LANGUAGE="" JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --site) seo_need_value "$1" $#; SITE="$2"; shift 2 ;;
    --competitor) seo_need_value "$1" $#; COMPETITORS="${COMPETITORS}${COMPETITORS:+
}$2"; shift 2 ;;
    --all-competitors) ALL=1; shift ;;
    --shared) SHARED=1; shift ;;
    --limit) seo_need_value "$1" $#; LIMIT="$2"; shift 2 ;;
    --max-position) seo_need_value "$1" $#; MAXPOS="$2"; shift 2 ;;
    --location-code|--location) seo_need_value "$1" $#; LOCATION_CODE="$2"; shift 2 ;;
    --language) seo_need_value "$1" $#; LANGUAGE="$2"; shift 2 ;;
    --no-cache) export SEO_KIT_NO_CACHE=1; shift ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
  esac
done

require_bin jq python3
seo_load_env
WS=$(seo_workspace)
[ -z "$SITE" ] && SITE=$(seo_config_get site | head -1)
if [ -z "$COMPETITORS" ] || [ "$ALL" = "1" ]; then
  CFG=$(seo_config_get competitors)
  if [ "$ALL" = "1" ]; then
    COMPETITORS=$(printf '%s\n%s\n' "$COMPETITORS" "$CFG" | sed '/^$/d')
  elif [ -n "$CFG" ]; then
    COMPETITORS=$(printf '%s\n' "$CFG" | head -1)
  fi
fi
[ -z "$LOCATION_CODE" ] && LOCATION_CODE=$(seo_config_get location_code | head -1)
[ -z "$LANGUAGE" ] && LANGUAGE=$(seo_config_get language_code | head -1)
LOCATION_CODE="${LOCATION_CODE:-2840}"; LANGUAGE="${LANGUAGE:-en}"

[ -n "$SITE" ] || seo_die "needs --site (e.g. --site example.com) or 'site:' in $WS/seo/config.yaml" 2
[ -n "$COMPETITORS" ] || seo_die "needs --competitor rival.com (or a 'competitors:' list in $WS/seo/config.yaml)" 2
for n in "$LIMIT" "$MAXPOS" "$LOCATION_CODE"; do seo_is_uint "$n" || seo_die "--limit, --max-position and --location-code must be whole numbers" 2; done
if ! dfs_has_creds; then
  seo_log "needs DATAFORSEO_LOGIN and DATAFORSEO_PASSWORD: competitor gaps come from DataForSEO Labs."
  seo_log "Without it, ask your agent to search 'site:rival.com' and compare their pages with yours."
  exit 2
fi

SITE=$(seo_domain "$SITE")
COMPETITORS=$(printf '%s\n' "$COMPETITORS" | while IFS= read -r c; do if [ -n "$c" ]; then seo_domain "$c"; echo; fi; done | awk 'NF && !seen[$0]++')
log() { [ "$JSON_MODE" = "1" ] || seo_log "-> $*"; }
MODE=$([ "$SHARED" = "1" ] && echo shared || echo gap)

ALL_GAPS='[]'
while IFS= read -r COMP; do
  [ -n "$COMP" ] || continue
  log "domain_intersection ($MODE): $COMP vs $SITE..."
  TASK=$(jq -cn --arg t1 "$COMP" --arg t2 "$SITE" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" \
    --argjson limit "$LIMIT" --argjson maxpos "$MAXPOS" --argjson shared "$SHARED" '{
      target1: $t1, target2: $t2, language_code: $l, location_code: $loc,
      intersections: ($shared == 1), limit: $limit,
      filters: [["first_domain_serp_element.rank_absolute", "<=", $maxpos], "and",
                ["keyword_data.keyword_info.search_volume", ">", 0]],
      order_by: ["keyword_data.keyword_info.search_volume,desc"]}')
  RESP=$(dfs_post /v3/dataforseo_labs/google/domain_intersection/live "$TASK")
  GAPS=$(printf '%s' "$RESP" | jq -c --arg comp "$COMP" '
    (.tasks[0].result[0].items // []) | map({
      keyword: .keyword_data.keyword,
      search_volume: (.keyword_data.keyword_info.search_volume // null),
      competition_level: (.keyword_data.keyword_info.competition_level // null),
      cpc: (.keyword_data.keyword_info.cpc // null),
      competitor: $comp,
      competitor_position: (.first_domain_serp_element.rank_absolute // null),
      competitor_url: (.first_domain_serp_element.url // null),
      your_position: (.second_domain_serp_element.rank_absolute // null),
      your_url: (.second_domain_serp_element.url // null)})')
  ALL_GAPS=$(printf '%s' "$ALL_GAPS" | jq -c --argjson g "$GAPS" '. + $g')
done <<EOF
$COMPETITORS
EOF

log "competitors_domain: who else ranks for your keywords..."
TASK=$(jq -cn --arg t "$SITE" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" \
  '{target: $t, language_code: $l, location_code: $loc, limit: 11}')
RESP=$(dfs_post /v3/dataforseo_labs/google/competitors_domain/live "$TASK")
RELATED=$(printf '%s' "$RESP" | jq -c --arg site "$SITE" '
  (.tasks[0].result[0].items // [])
  | map(select((.domain | ascii_downcase | sub("^www\\."; "")) != $site))
  | map({domain, intersections, avg_position: (.avg_position // null)})
  | sort_by(-.intersections) | .[0:10]')

RESULT=$(jq -n --arg site "$SITE" --arg mode "$MODE" --arg date "$(seo_today)" \
  --argjson comps "$(printf '%s\n' "$COMPETITORS" | jq -Rn '[inputs | select(. != "")]')" \
  --argjson gaps "$ALL_GAPS" --argjson rel "$RELATED" '{
    site: $site, competitors: $comps, mode: $mode, date: $date,
    gap_count: ($gaps | length),
    keyword_gaps: ($gaps | sort_by(-(.search_volume // 0))),
    related_competitors: $rel}')
seo_write_json "$RESULT" "$WS/seo/competitor-gaps.json"

if [ "$JSON_MODE" = "1" ]; then
  printf '%s\n' "$RESULT" | jq .
  exit 0
fi

echo ""
echo "COMPETITOR ANALYSIS  $(seo_today)   you: $SITE   mode: $MODE"
echo ""
if [ "$MODE" = "gap" ]; then echo "  KEYWORD GAPS: they rank top $MAXPOS, you don't rank"; else echo "  SHARED KEYWORDS: both rank"; fi
printf "  %-38s %8s %-18s %6s %6s\n" "KEYWORD" "VOLUME" "COMPETITOR" "THEIRS" "YOURS"
printf '%s' "$RESULT" | jq -r '.keyword_gaps[] | [.keyword, (.search_volume // "?" | tostring), .competitor,
    (.competitor_position // "?" | tostring), (.your_position // "-" | tostring)] | @tsv' |
while IFS="$(printf '\t')" read -r kw vol comp theirs yours; do
  printf "  %-38.38s %8s %-18.18s %6s %6s\n" "$kw" "$vol" "$comp" "$theirs" "$yours"
done
echo ""
echo "  OTHER COMPETITORS (by keyword overlap with you):"
printf '%s' "$RELATED" | jq -r '.[] | "    \(.domain): \(.intersections) shared keywords, avg position \(.avg_position // "?")"'
echo ""
echo "  Saved: $WS/seo/competitor-gaps.json"
echo "  Next: seo-discover.sh --seeds \"\$(jq -r '[.keyword_gaps[0:5][].keyword] | join(\",\")' $WS/seo/competitor-gaps.json)\""
