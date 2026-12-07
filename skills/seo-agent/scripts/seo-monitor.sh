#!/usr/bin/env bash
# seo-monitor.sh: what moved in Google Search Console, period over period.
#
# Pulls two back-to-back windows of equal length (default: the last 7 complete
# days vs the 7 before), keyed by (query, page) so a query ranking with two
# URLs never produces phantom moves. Flags climbers, droppers, new and lost
# rankings, strike-zone keywords and cannibalization.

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
Usage: seo-monitor.sh --site SITE [options]

Compare the latest GSC window with the window right before it.

Options:
  --site SITE             GSC property (default: `site` in seo/config.yaml)
  --days N                Window length in days (default 7). Windows end 3 days
                          ago because GSC data lags.
  --min-impressions N     Noise floor per (query, page) (default 10)
  --min-change N          Position change that counts as a move (default 1)
  --country CODE          GSC country filter (alpha-3, e.g. usa)
  --json                  Machine-readable output
  -h, --help              Show this help

Needs: GSC auth (gog, gcloud ADC, or GSC_ACCESS_TOKEN). Free.
Writes: $SEO_KIT_WORKSPACE/seo/snapshots/<site>-<date>.json
USAGE
}

SITE="" DAYS=7 MIN_IMPR=10 MIN_CHANGE=1 COUNTRY="" JSON_MODE=0
STRIKE_MIN=5 STRIKE_MAX=20
while [ $# -gt 0 ]; do
  case "$1" in
    --site) seo_need_value "$1" $#; SITE="$2"; shift 2 ;;
    --days) seo_need_value "$1" $#; DAYS="$2"; shift 2 ;;
    --min-impressions) seo_need_value "$1" $#; MIN_IMPR="$2"; shift 2 ;;
    --min-change) seo_need_value "$1" $#; MIN_CHANGE="$2"; shift 2 ;;
    --country) seo_need_value "$1" $#; COUNTRY="$2"; shift 2 ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
  esac
done

require_bin jq python3
seo_load_env
WS=$(seo_workspace)
[ -z "$SITE" ] && SITE=$(seo_config_get site | head -1)
[ -z "$COUNTRY" ] && COUNTRY=$(seo_config_get country | head -1)
[ -n "$SITE" ] || seo_die "needs --site (e.g. --site sc-domain:example.com) or 'site:' in $WS/seo/config.yaml" 2
seo_is_uint "$DAYS" && [ "$DAYS" -gt 0 ] || seo_die "--days must be a positive whole number" 2
seo_is_uint "$MIN_IMPR" || seo_die "--min-impressions must be a whole number" 2

log() { [ "$JSON_MODE" = "1" ] || seo_log "-> $*"; }

CUR_END=$(seo_date_offset 3)
CUR_START=$(seo_date_offset $((DAYS - 1)) "$CUR_END")
PREV_END=$(seo_date_offset 1 "$CUR_START")
PREV_START=$(seo_date_offset $((DAYS - 1)) "$PREV_END")

pull() { # pull START END
  local body
  body=$(jq -cn --arg s "$1" --arg e "$2" --arg c "$COUNTRY" '
    {startDate: $s, endDate: $e, dimensions: ["query", "page"], rowLimit: 5000}
    + (if $c == "" then {} else {dimensionFilterGroups: [{filters: [{dimension: "country", operator: "equals", expression: ($c | ascii_downcase)}]}]} end)')
  gsc_query "$SITE" "$body" | jq -c '.rows | map({
    query: .keys[0], page: .keys[1],
    position: ((.position * 10 | round) / 10),
    clicks: .clicks, impressions: .impressions,
    ctr: ((.ctr * 1000 | round) / 10)})'
}

log "Pulling GSC $CUR_START..$CUR_END and $PREV_START..$PREV_END for $SITE..."
CURRENT=$(pull "$CUR_START" "$CUR_END")
PREVIOUS=$(pull "$PREV_START" "$PREV_END")

REPORT=$(jq -n --argjson cur "$CURRENT" --argjson prev "$PREVIOUS" \
  --argjson floor "$MIN_IMPR" --argjson mc "$MIN_CHANGE" \
  --argjson a "$STRIKE_MIN" --argjson b "$STRIKE_MAX" '
  def key: "\(.query)\u0001\(.page)";
  ($cur  | map({(key): .}) | add // {}) as $C
  | ($prev | map({(key): .}) | add // {}) as $P
  | ($cur | map(select(.impressions >= $floor))) as $curF
  | [ $curF[] | select($P[key] != null) | . as $r | $P[key] as $p
      | {query, page, old_position: $p.position, new_position: .position,
         change: ((($p.position - .position) * 10 | round) / 10),
         clicks, impressions, in_strike_zone: (.position >= $a and .position <= $b)} ] as $both
  | {
    climbing: ($both | map(select(.change >= $mc)) | sort_by(-.change)),
    dropping: ($both | map(select(.change <= -$mc)) | sort_by(.change)),
    new_entries: [ $curF[] | select($P[key] == null)
      | {query, page, position, clicks, impressions, in_strike_zone: (.position >= $a and .position <= $b)} ]
      | sort_by(.position),
    lost: [ $prev[] | select(.impressions >= $floor) | select($C[key] == null)
      | {query, page, last_position: .position, last_clicks: .clicks, last_impressions: .impressions} ]
      | sort_by(-.last_impressions),
    strike_zone_ready: [ $curF[] | select(.position >= $a and .position <= $b)
      | {query, page, position, prev_position: ($P[key].position // null), clicks, impressions} ]
      | sort_by(.position),
    losing_ground: ($both | map(select(.change <= -$mc and .clicks > 5)) | sort_by(.change)),
    cannibalization: ($cur | map(select(.impressions > 0)) | group_by(.query)
      | map(select(length >= 2)
        | (map(.impressions) | add) as $t
        | {query: .[0].query, total_impressions: $t,
           pages: (sort_by(-.impressions) | map({page, position, clicks, impressions,
             share: ((.impressions / $t * 1000 | round) / 10)}))})
      | map(select(.total_impressions >= $floor))
      | sort_by(-.total_impressions)),
    totals: {current_rows: ($cur|length), previous_rows: ($prev|length),
             current_clicks: ($cur | map(.clicks) | add // 0),
             previous_clicks: ($prev | map(.clicks) | add // 0)}
  }')

SLUG=$(seo_domain "$SITE" | tr -c 'a-z0-9\n' '_' | tr -d '\n')
TODAY=$(seo_today)
SNAP="$WS/seo/snapshots/${SLUG}-${TODAY}.json"
FULL=$(printf '%s' "$REPORT" | jq --arg site "$SITE" --arg d "$TODAY" \
  --arg cs "$CUR_START" --arg ce "$CUR_END" --arg ps "$PREV_START" --arg pe "$PREV_END" \
  --argjson floor "$MIN_IMPR" \
  '{site: $site, date: $d, current_window: {start: $cs, end: $ce}, previous_window: {start: $ps, end: $pe},
    min_impressions: $floor} + .')
seo_write_json "$(printf '%s' "$FULL" | jq --argjson cur "$CURRENT" --argjson prev "$PREVIOUS" '. + {rows: {current: $cur, previous: $prev}}')" "$SNAP"
log "Snapshot saved: $SNAP"

if [ "$JSON_MODE" = "1" ]; then
  printf '%s\n' "$FULL" | jq .
  exit 0
fi

count() { printf '%s' "$FULL" | jq ".$1 | length"; }
echo ""
echo "SEO MONITOR  $SITE"
echo "  $CUR_START..$CUR_END vs $PREV_START..$PREV_END  (noise floor: $MIN_IMPR impressions)"
echo "  climbing $(count climbing) | dropping $(count dropping) | new $(count new_entries) | lost $(count lost) | strike zone $(count strike_zone_ready) | cannibalized $(count cannibalization)"
echo ""
section() { # section TITLE JQ_FILTER
  local out; out=$(printf '%s' "$FULL" | jq -r "$2")
  [ -n "$out" ] || return 0
  echo "  $1"; printf '%s\n' "$out"; echo ""
}
section "CLIMBING" '.climbing[0:10][] | "    \(.query[0:45])  \(.old_position) -> \(.new_position)  (+\(.change))  \(.page)"'
section "STRIKE ZONE (push these)" '.strike_zone_ready[0:15][] | "    \(.query[0:45])  pos \(.position)  \(.clicks) clicks  \(.page)"'
section "LOSING GROUND (had clicks)" '.losing_ground[0:5][] | "    \(.query[0:45])  \(.old_position) -> \(.new_position)  \(.page)"'
section "LOST (ranked last window, gone now)" '.lost[0:10][] | "    \(.query[0:45])  was \(.last_position)  \(.page)"'
section "CANNIBALIZATION (one query, several pages)" '.cannibalization[0:5][] | "    \(.query[0:45])  " + ([.pages[] | "\(.page) \(.share)%"] | join(" | "))'
echo "  Next: write supporting content for strike-zone pages; consolidate cannibalized pages."
