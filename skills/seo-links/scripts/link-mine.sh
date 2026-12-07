#!/usr/bin/env bash
# link-mine.sh: competitor backlinks worth chasing, via DataForSEO Backlinks.
# With --domain, also lists referring domains that link to the competitor
# but not to you.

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
Usage: link-mine.sh COMPETITOR_DOMAIN [options]

Options:
  --limit N         Backlinks to pull (default 50)
  --min-rank N      Minimum referring-domain rank, DataForSEO 0-1000 scale
                    (default 100). This is dfs_rank, not Ahrefs DR.
  --domain DOMAIN   Your domain: adds referring domains that link to the
                    competitor but not to you (one extra call)
  --no-cache        Bypass the 24h response cache
  --json            Machine-readable output
  -h, --help        Show this help

Needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD with Backlinks API access
(pay-as-you-go: roughly $0.02 per request plus a fraction of a cent per row).
Exit codes: 0 ok, or no credentials (prints manual search queries instead);
2 the Backlinks API refused the request (prints the same fallback queries).
USAGE
}

COMPETITOR="" LIMIT=50 MIN_RANK=100 YOUR_DOMAIN="" JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --limit) seo_need_value "$1" $#; LIMIT="$2"; shift 2 ;;
    --min-rank) seo_need_value "$1" $#; MIN_RANK="$2"; shift 2 ;;
    --domain) seo_need_value "$1" $#; YOUR_DOMAIN="$2"; shift 2 ;;
    --no-cache) export SEO_KIT_NO_CACHE=1; shift ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
    *) [ -z "$COMPETITOR" ] || seo_die "only one competitor per run" 2; COMPETITOR="$1"; shift ;;
  esac
done
[ -n "$COMPETITOR" ] || { usage >&2; exit 2; }
seo_is_uint "$LIMIT" && seo_is_uint "$MIN_RANK" || seo_die "--limit and --min-rank must be whole numbers" 2
require_bin jq python3
seo_load_env
COMPETITOR=$(seo_domain "$COMPETITOR")
[ -n "$YOUR_DOMAIN" ] && YOUR_DOMAIN=$(seo_domain "$YOUR_DOMAIN")

fallback() { # fallback REASON EXIT
  local reason="$1" code="$2"
  if [ "$JSON_MODE" = "1" ]; then
    jq -n --arg c "$COMPETITOR" --arg r "$reason" '{competitor: $c, data_source: "none", reason: $r,
      manual_queries: ["\"\($c)\" resources", "\"\($c)\" best tools", "\"\($c)\" roundup", "\"\($c)\" review", "\"\($c)\" alternative"]}'
  else
    echo "$reason"
    echo "Find sites linking to $COMPETITOR manually (or with your agent's web search):"
    echo "  1. \"$COMPETITOR\" resources"
    echo "  2. \"$COMPETITOR\" best tools"
    echo "  3. \"$COMPETITOR\" roundup"
    echo "  4. \"$COMPETITOR\" review"
    echo "  5. \"$COMPETITOR\" alternative"
  fi
  exit "$code"
}

dfs_has_creds || fallback "needs DATAFORSEO_LOGIN / DATAFORSEO_PASSWORD (with Backlinks API access) for live backlink data." 0

TASK=$(jq -cn --arg t "$COMPETITOR" --argjson limit "$LIMIT" --argjson r "$MIN_RANK" '{
  target: $t, mode: "as_is", limit: $limit, order_by: ["rank,desc"],
  filters: [["dofollow", "=", true], "and", ["domain_from_rank", ">=", $r]]}')
rc=0; RESP=$(dfs_post /v3/backlinks/backlinks/live "$TASK") || rc=$?
[ "$rc" = "0" ] || fallback "DataForSEO Backlinks API request failed (see message above)." 2

LINKS=$(printf '%s' "$RESP" | jq -c '(.tasks[0].result[0].items // []) | map({
  url_from, domain_from, dfs_rank: .domain_from_rank, anchor, url_to, page_from_title, dofollow})')
TOTAL=$(printf '%s' "$RESP" | jq '.tasks[0].result[0].total_count // 0')

NOT_YOURS='null'
if [ -n "$YOUR_DOMAIN" ]; then
  TASK=$(jq -cn --arg t "$YOUR_DOMAIN" '{target: $t, limit: 1000, order_by: ["rank,desc"]}')
  rc=0; MINE=$(dfs_post /v3/backlinks/referring_domains/live "$TASK") || rc=$?
  [ "$rc" = "0" ] || fallback "DataForSEO referring_domains request for $YOUR_DOMAIN failed (see message above)." 2
  NOT_YOURS=$(jq -n --argjson links "$LINKS" --argjson mine "$MINE" '
    ([($mine.tasks[0].result[0].items // [])[] | .domain | ascii_downcase]) as $have
    | [$links[] | .domain_from | ascii_downcase] | unique | map(select(. as $d | $have | index([$d]) | not))')
fi

RESULT=$(jq -n --arg c "$COMPETITOR" --arg y "$YOUR_DOMAIN" --argjson links "$LINKS" --argjson total "$TOTAL" \
  --argjson minr "$MIN_RANK" --argjson ny "$NOT_YOURS" '{
    competitor: $c, your_domain: (if $y == "" then null else $y end), data_source: "dataforseo",
    rank_scale: "dfs_rank (0-1000, DataForSEO domain rank; not Ahrefs DR)", min_rank: $minr,
    total_backlinks_matching: $total, backlinks: $links,
    referring_domains_not_yours: $ny}')

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi
echo "Backlinks to $COMPETITOR (dofollow, dfs_rank >= $MIN_RANK; dfs_rank is DataForSEO's 0-1000 scale)"
printf '%s' "$RESULT" | jq -r '.backlinks[] | "  dfs_rank \(.dfs_rank // "?")  \(.url_from)  anchor: \(.anchor // "none")"'
echo ""
echo "Total matching backlinks: $TOTAL (showing up to $LIMIT)"
if [ -n "$YOUR_DOMAIN" ]; then
  echo ""
  echo "Referring domains linking to $COMPETITOR but not to $YOUR_DOMAIN:"
  printf '%s' "$RESULT" | jq -r '.referring_domains_not_yours[] | "  \(.)"'
fi
