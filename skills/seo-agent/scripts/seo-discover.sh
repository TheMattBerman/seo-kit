#!/usr/bin/env bash
# seo-discover.sh: keyword discovery from your real Google Search Console data,
# expanded and sized with DataForSEO when configured.
#
# Focuses on the strike zone (positions 5-20), where a supporting article or a
# refresh moves rankings fastest. Writes seo/opportunities.json.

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
Usage: seo-discover.sh --site SITE [options]

Find strike-zone keywords (positions 5-20) in Google Search Console and, with
DataForSEO configured, expand them into new keyword opportunities.

Options:
  --site SITE           GSC property: sc-domain:example.com or https://example.com/
                        (default: `site` in seo/config.yaml)
  --seeds "a,b"         Extra seed keywords for expansion
  --limit N             Opportunities to return (default 20)
  --days N              GSC window length in days, ending 3 days ago (default 28)
  --country CODE        GSC country filter, ISO-3166 alpha-3 like usa, gbr (default: none)
  --location-code N     DataForSEO location (default 2840 = United States)
  --language CODE       DataForSEO language (default en)
  --min-volume N        Ignore expansion keywords below this volume (default 100)
  --dry-run             Pull GSC (free), print planned DataForSEO calls + est. cost, stop
  --no-cache            Bypass the 24h DataForSEO response cache
  --json                Machine-readable output on stdout
  -h, --help            Show this help

Needs: GSC auth (gog, gcloud ADC, or GSC_ACCESS_TOKEN). DataForSEO is optional:
without it the script runs GSC-only and scores by impressions.
Writes: $SEO_KIT_WORKSPACE/seo/opportunities.json
USAGE
}

SITE="" SEEDS="" LIMIT=20 DAYS=28 COUNTRY="" LOCATION_CODE="" LANGUAGE="" MIN_VOLUME=""
JSON_MODE=0 DRY_RUN=0
STRIKE_MIN=5 STRIKE_MAX=20

while [ $# -gt 0 ]; do
  case "$1" in
    --site) seo_need_value "$1" $#; SITE="$2"; shift 2 ;;
    --seeds) seo_need_value "$1" $#; SEEDS="$2"; shift 2 ;;
    --limit) seo_need_value "$1" $#; LIMIT="$2"; shift 2 ;;
    --days) seo_need_value "$1" $#; DAYS="$2"; shift 2 ;;
    --country) seo_need_value "$1" $#; COUNTRY="$2"; shift 2 ;;
    --location-code|--location) seo_need_value "$1" $#; LOCATION_CODE="$2"; shift 2 ;;
    --language) seo_need_value "$1" $#; LANGUAGE="$2"; shift 2 ;;
    --min-volume) seo_need_value "$1" $#; MIN_VOLUME="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --no-cache) export SEO_KIT_NO_CACHE=1; shift ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
  esac
done

require_bin jq python3
seo_load_env
WS=$(seo_workspace)

# config fallbacks (empty config values fall back to defaults)
[ -z "$SITE" ] && SITE=$(seo_config_get site | head -1)
[ -z "$COUNTRY" ] && COUNTRY=$(seo_config_get country | head -1)
[ -z "$LOCATION_CODE" ] && LOCATION_CODE=$(seo_config_get location_code | head -1)
[ -z "$LANGUAGE" ] && LANGUAGE=$(seo_config_get language_code | head -1)
[ -z "$MIN_VOLUME" ] && MIN_VOLUME=$(seo_config_get min_search_volume | head -1)
LOCATION_CODE="${LOCATION_CODE:-2840}"
LANGUAGE="${LANGUAGE:-en}"
MIN_VOLUME="${MIN_VOLUME:-100}"

[ -n "$SITE" ] || seo_die "needs --site (e.g. --site sc-domain:example.com) or 'site:' in $WS/seo/config.yaml" 2
for n in "$LIMIT" "$DAYS" "$LOCATION_CODE" "$MIN_VOLUME"; do
  seo_is_uint "$n" || seo_die "--limit, --days, --location-code and --min-volume must be whole numbers (got '$n')" 2
done

log() { [ "$JSON_MODE" = "1" ] || seo_log "-> $*"; }
NOTICES='[]'
notice() { NOTICES=$(printf '%s' "$NOTICES" | jq -c --arg n "$1" '. + [$n]'); seo_log "NOTE: $1"; }

# --- 1. GSC: top queries ----------------------------------------------------
END_DATE=$(seo_date_offset 3)                      # GSC lags ~2-3 days
START_DATE=$(seo_date_offset $((DAYS - 1)) "$END_DATE")
log "Pulling GSC queries for $SITE ($START_DATE .. $END_DATE)..."

GSC_BODY=$(jq -cn --arg s "$START_DATE" --arg e "$END_DATE" --arg c "$COUNTRY" '
  {startDate: $s, endDate: $e, dimensions: ["query"], rowLimit: 1000}
  + (if $c == "" then {} else {dimensionFilterGroups: [{filters: [{dimension: "country", operator: "equals", expression: ($c | ascii_downcase)}]}]} end)')
GSC=$(gsc_query "$SITE" "$GSC_BODY")

ALL_QUERIES=$(printf '%s' "$GSC" | jq -c '.rows | map({
  keyword: .keys[0],
  position: ((.position * 10 | round) / 10),
  clicks: .clicks, impressions: .impressions, ctr: .ctr})')

STRIKE_ZONE=$(printf '%s' "$ALL_QUERIES" | jq -c --argjson a "$STRIKE_MIN" --argjson b "$STRIKE_MAX" \
  '[.[] | select(.position >= $a and .position <= $b)] | sort_by(.position)')
log "$(printf '%s' "$STRIKE_ZONE" | jq length) strike-zone keywords (positions $STRIKE_MIN-$STRIKE_MAX) out of $(printf '%s' "$ALL_QUERIES" | jq length) queries"

# --- 2. seeds: --seeds + top clicked queries, deduped, no empties ----------
SEEDS_JSON=$(jq -cn --arg s "$SEEDS" --argjson q "$ALL_QUERIES" '
  ($s | split(",") | map(gsub("^\\s+|\\s+$"; "")))
  + ($q | map(select(.clicks > 0)) | sort_by(-.clicks) | .[0:10] | map(.keyword))
  | map(select(. != null and . != ""))
  | reduce .[] as $k ([]; if index([$k]) then . else . + [$k] end)
  | .[0:10]')
SEED_COUNT=$(printf '%s' "$SEEDS_JSON" | jq length)

# competition string -> 0..1 (LOW .2, MEDIUM .5, HIGH .8, unknown .5)
NORM_COMP='def norm_comp: if type == "number" then . elif . == "LOW" then 0.2 elif . == "MEDIUM" then 0.5 elif . == "HIGH" then 0.8 else 0.5 end;'

VOLUME_DATA='[]'
EXPANSION_CALLS=0
if dfs_has_creds; then
  if [ "$SEED_COUNT" -eq 0 ]; then
    notice "No seeds: GSC has no clicked queries yet and no --seeds were given. Skipping DataForSEO keyword expansion. Add --seeds \"topic one,topic two\" to expand."
  fi
  STRIKE_KWS=$(printf '%s' "$STRIKE_ZONE" | jq -c 'map(.keyword)')
  if [ "$DRY_RUN" = "1" ]; then
    EXPANSIONS=$(( SEED_COUNT < 3 ? SEED_COUNT : 3 ))
    PLAN=$(jq -cn --argjson seeds "$SEEDS_JSON" --argjson e "$EXPANSIONS" --argjson sk "$STRIKE_KWS" '
      [ (range(0; $e) as $i | {endpoint: "/v3/dataforseo_labs/google/keyword_suggestions/live", seed: $seeds[$i], est_usd: 0.03}) ]
      + (if ($seeds|length) > 0 then [{endpoint: "/v3/keywords_data/google_ads/keywords_for_keywords/live", seeds: $seeds, est_usd: 0.1}] else [] end)
      + (if ($seeds|length) > 0 or ($sk|length) > 0 then [{endpoint: "/v3/keywords_data/google_ads/search_volume/live", keywords: "up to 200 candidates + strike zone", est_usd: 0.1}] else [] end)')
    jq -n --arg site "$SITE" --argjson plan "$PLAN" --argjson seeds "$SEEDS_JSON" --argjson notices "$NOTICES" \
      --arg cap "${SEO_KIT_MAX_DFS_USD:-1.00}" \
      '{dry_run: true, site: $site, seeds: $seeds, planned_calls: $plan,
        estimated_max_usd: ($plan | map(.est_usd) | add // 0), spend_cap_usd: ($cap|tonumber), notices: $notices}'
    exit 0
  fi

  CANDIDATES='[]'
  if [ "$SEED_COUNT" -gt 0 ]; then
    log "Expanding up to 3 seeds via DataForSEO keyword_suggestions..."
    i=0
    while [ "$i" -lt "$SEED_COUNT" ] && [ "$i" -lt 3 ]; do
      SEED=$(printf '%s' "$SEEDS_JSON" | jq -r --argjson i "$i" '.[$i]')
      TASK=$(jq -cn --arg k "$SEED" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" \
        '{keyword: $k, language_code: $l, location_code: $loc, limit: 50, include_serp_info: false, include_seed_keyword: true}')
      RESP=$(dfs_post /v3/dataforseo_labs/google/keyword_suggestions/live "$TASK")
      CANDIDATES=$(printf '%s' "$CANDIDATES" | jq -c --argjson r "$RESP" '. + [($r.tasks[0].result[0].items // [])[] | .keyword]')
      EXPANSION_CALLS=$((EXPANSION_CALLS + 1))
      i=$((i + 1))
    done

    log "Finding related keywords (keywords_for_keywords)..."
    TASK=$(jq -cn --argjson k "$SEEDS_JSON" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" \
      '{keywords: $k, language_code: $l, location_code: $loc}')
    RESP=$(dfs_post /v3/keywords_data/google_ads/keywords_for_keywords/live "$TASK")
    CANDIDATES=$(printf '%s' "$CANDIDATES" | jq -c --argjson r "$RESP" '. + [($r.tasks[0].result // [])[] | .keyword]')
    EXPANSION_CALLS=$((EXPANSION_CALLS + 1))
  fi

  # volumes for candidates + strike-zone keywords (sizes the strike zone too)
  VOL_KWS=$(printf '%s' "$CANDIDATES" | jq -c --argjson sk "$STRIKE_KWS" \
    '($sk + .) | map(select(. != null and . != "")) | reduce .[] as $k ([]; if index([$k]) then . else . + [$k] end) | .[0:200]')
  if [ "$(printf '%s' "$VOL_KWS" | jq length)" -gt 0 ]; then
    log "Fetching search volumes for $(printf '%s' "$VOL_KWS" | jq length) keywords..."
    TASK=$(jq -cn --argjson k "$VOL_KWS" --arg l "$LANGUAGE" --argjson loc "$LOCATION_CODE" \
      '{keywords: $k, language_code: $l, location_code: $loc}')
    RESP=$(dfs_post /v3/keywords_data/google_ads/search_volume/live "$TASK")
    VOLUME_DATA=$(printf '%s' "$RESP" | jq -c "$NORM_COMP"'
      (.tasks[0].result // []) | map({
        keyword: .keyword,
        search_volume: .search_volume,
        competition_level: .competition,
        competition: (.competition | norm_comp),
        competition_index: .competition_index,
        cpc: .cpc})')
  fi
else
  notice "DataForSEO not configured: GSC-only mode (no volumes, no expansion). Strike-zone keywords are scored by impressions. Set DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD for full results."
  if [ "$DRY_RUN" = "1" ]; then
    jq -n --arg site "$SITE" --argjson notices "$NOTICES" '{dry_run: true, site: $site, planned_calls: [], estimated_max_usd: 0, notices: $notices}'
    exit 0
  fi
fi

# --- 3. score -----------------------------------------------------------------
# opportunity_score = volume/100 * (1 - competition) * position_bonus
#   position bonus: strike zone 2.0, not ranking 1.0, already top-4 0.3
# Strike-zone rows without volume data are scored by impressions/10.
FINAL=$(jq -cn --argjson q "$ALL_QUERIES" --argjson sz "$STRIKE_ZONE" --argjson vol "$VOLUME_DATA" \
  --argjson minv "$MIN_VOLUME" --argjson a "$STRIKE_MIN" --argjson b "$STRIKE_MAX" --argjson limit "$LIMIT" "$NORM_COMP"'
  ($q | map({(.keyword): .}) | add // {}) as $pos
  | ($vol | map({(.keyword): .}) | add // {}) as $v
  | def score(vol; comp; bonus): ((((vol // 0) / 100) * (1 - comp) * bonus) * 10 | round) / 10;
  ($sz | map(. as $g | ($v[$g.keyword] // null) as $x | {
      keyword: $g.keyword,
      current_position: $g.position,
      clicks: $g.clicks,
      impressions: $g.impressions,
      search_volume: ($x.search_volume // null),
      competition_level: ($x.competition_level // null),
      competition: (($x.competition_level // null) | norm_comp),
      cpc: ($x.cpc // null),
      opportunity_score: (if ($x.search_volume // null) != null
                          then score($x.search_volume; (($x.competition_level // null) | norm_comp); 2.0)
                          else (($g.impressions / 10) | round) end),
      source: "gsc_strike_zone"})) as $strike
  | ($vol
      | map(select(($pos[.keyword] // null) == null or (($pos[.keyword].position) < $a or ($pos[.keyword].position) > $b)))
      | map(select((.search_volume // 0) >= $minv))
      | map(. as $x | ($pos[$x.keyword].position // null) as $p | {
          keyword: $x.keyword,
          current_position: $p,
          clicks: ($pos[$x.keyword].clicks // null),
          impressions: ($pos[$x.keyword].impressions // null),
          search_volume: $x.search_volume,
          competition_level: $x.competition_level,
          competition: $x.competition,
          cpc: $x.cpc,
          opportunity_score: score($x.search_volume; $x.competition; (if $p == null then 1.0 elif $p < $a then 0.3 else 1.0 end)),
          source: "dataforseo"})) as $new
  | ($strike + $new) | unique_by(.keyword) | sort_by(-.opportunity_score) | .[0:$limit]')

RESULT=$(jq -n --arg site "$SITE" --arg date "$(seo_today)" --arg s "$START_DATE" --arg e "$END_DATE" \
  --argjson seeds "$SEEDS_JSON" --argjson notices "$NOTICES" --argjson opps "$FINAL" \
  --argjson total "$(printf '%s' "$ALL_QUERIES" | jq length)" --argjson sz "$(printf '%s' "$STRIKE_ZONE" | jq length)" \
  --arg dfs "$(dfs_has_creds && echo yes || echo no)" '{
    site: $site, date: $date, window: {start: $s, end: $e},
    data_sources: (["gsc"] + (if $dfs == "yes" then ["dataforseo"] else [] end)),
    total_queries: $total, strike_zone_count: $sz,
    seeds: $seeds, notices: $notices, opportunities: $opps}')
seo_write_json "$RESULT" "$WS/seo/opportunities.json"

if [ "$JSON_MODE" = "1" ]; then
  printf '%s\n' "$RESULT" | jq .
  exit 0
fi

echo ""
echo "SEO DISCOVERY  $(seo_today)   site: $SITE   window: $START_DATE..$END_DATE"
echo ""
printf "  %-2s %-38s %6s %8s %6s %7s\n" "" "KEYWORD" "POS" "VOLUME" "COMP" "SCORE"
printf '%s' "$FINAL" | jq -r '.[] | [.keyword, (.current_position // "new" | tostring),
    (.search_volume // "?" | tostring), (.competition_level // "?" | tostring), (.opportunity_score | tostring)] | @tsv' |
while IFS="$(printf '\t')" read -r kw pos vol comp score; do
  mark=" "
  case "$pos" in new) ;; *) if awk -v p="$pos" -v a="$STRIKE_MIN" -v b="$STRIKE_MAX" 'BEGIN{exit !(p>=a && p<=b)}'; then mark="*"; fi ;; esac
  printf "  %-2s %-38.38s %6s %8s %6s %7s\n" "$mark" "$kw" "$pos" "$vol" "$comp" "$score"
done
echo ""
echo "  * = strike zone (positions $STRIKE_MIN-$STRIKE_MAX)"
printf '%s' "$NOTICES" | jq -r '.[] | "  note: \(.)"'
echo "  Saved: $WS/seo/opportunities.json"
echo "  Next: pick the top opportunity and run the seo-forge skill on it."
