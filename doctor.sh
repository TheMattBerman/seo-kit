#!/usr/bin/env bash
# doctor.sh: what SEO Kit can do on this machine, and what's missing.
# Makes no network calls unless you pass --probe (both probes are free:
# Search Console sites.list and DataForSEO appendix/user_data).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'USAGE'
Usage: ./doctor.sh [--probe] [--json]

  --probe   Also verify credentials with free calls: GSC sites.list and the
            DataForSEO account balance (GET /v3/appendix/user_data)
  --json    Machine-readable output

Checks: bash version, curl/jq/python3, workspace, GSC backend (token, gog,
gcloud ADC), DataForSEO credentials, PageSpeed key, image provider keys.
USAGE
}

PROBE=0 JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --probe) PROBE=1; shift ;;
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

have() { command -v "$1" >/dev/null 2>&1 && echo true || echo false; }
HAVE_JQ=$(have jq); HAVE_PY=$(have python3); HAVE_CURL=$(have curl); HAVE_RSYNC=$(have rsync)
if [ "$HAVE_JQ" != "true" ] || [ "$HAVE_PY" != "true" ]; then
  echo "SEO Kit needs jq and python3 (and curl for live calls). Missing:" >&2
  [ "$HAVE_JQ" = "true" ] || echo "  jq      (macOS: brew install jq   Debian/Ubuntu: apt install jq)" >&2
  [ "$HAVE_PY" = "true" ] || echo "  python3 (macOS: xcode-select --install   Debian/Ubuntu: apt install python3)" >&2
  exit 2
fi

# shellcheck source=lib/seo-common.sh
. "$SCRIPT_DIR/lib/seo-common.sh"
seo_load_env
# shellcheck source=skills/seo-images/scripts/models.sh
. "$SCRIPT_DIR/skills/seo-images/scripts/models.sh"

BASH_OK=$([ "${BASH_VERSINFO[0]}" -gt 3 ] || { [ "${BASH_VERSINFO[0]}" -eq 3 ] && [ "${BASH_VERSINFO[1]}" -ge 2 ]; } && echo true || echo false)

WS_OK=false
WS=$(seo_workspace 2>/dev/null) && touch "$WS/.doctor-write-test" 2>/dev/null && rm -f "$WS/.doctor-write-test" && WS_OK=true
WS="${WS:-${SEO_KIT_WORKSPACE:-$PWD/seo-workspace}}"

GSC_BACKEND=$(gsc_backend)
GSC_PROBE='null'
DFS_CONFIGURED=$(dfs_has_creds && echo true || echo false)
DFS_PROBE='null'

if [ "$PROBE" = "1" ]; then
  if [ "$GSC_BACKEND" = "token" ] || [ "$GSC_BACKEND" = "gcloud" ]; then
    rc=0
    if [ "$GSC_BACKEND" = "token" ]; then TOKEN="${GSC_ACCESS_TOKEN:-}"; else TOKEN=$(_gsc_token gcloud || true); fi
    RESP=$(_GSC_TOKEN="$TOKEN" http_json GET "$GSC_API/sites" "" "bearer:_GSC_TOKEN" 2>/dev/null) || rc=$?
    if [ "$rc" = "0" ]; then
      GSC_PROBE=$(printf '%s' "$RESP" | jq -c '{ok: true, sites: [(.siteEntry // [])[] | .siteUrl]}')
    else
      GSC_PROBE=$(printf '%s' "$RESP" | jq -c --arg rc "$rc" '{ok: false, error: (.error.message // "request failed (rc \($rc))")}' 2>/dev/null \
        || jq -cn --arg rc "$rc" '{ok: false, error: "request failed (rc \($rc))"}')
    fi
  elif [ "$GSC_BACKEND" = "gog" ]; then
    if [ "${SEO_KIT_OFFLINE:-}" = "1" ]; then
      GSC_PROBE='{"ok": false, "error": "offline mode: gog probe skipped"}'
    elif OUT=$("${SEO_KIT_GOG_BIN:-gog}" searchconsole sites list --json 2>/dev/null); then
      GSC_PROBE=$(printf '%s' "$OUT" | jq -c '{ok: true, sites: [(if type == "array" then . else (.siteEntry // .sites // []) end)[] | (.siteUrl? // .)]}' 2>/dev/null || echo '{"ok": true, "sites": []}')
    else
      GSC_PROBE='{"ok": false, "error": "gog searchconsole sites list failed: run gog auth add you@example.com --services webmasters"}'
    fi
  fi
  if [ "$DFS_CONFIGURED" = "true" ]; then
    rc=0; RESP=$(http_json GET "$DFS_BASE/v3/appendix/user_data" "" dfs 2>/dev/null) || rc=$?
    if [ "$rc" = "0" ] && [ "$(printf '%s' "$RESP" | jq -r '.status_code')" = "20000" ]; then
      DFS_PROBE=$(printf '%s' "$RESP" | jq -c '{ok: true, balance_usd: (.tasks[0].result[0].money.balance // null)}')
    else
      DFS_PROBE=$(printf '%s' "$RESP" | jq -c '{ok: false, error: "\(.status_code // "?"): \(.status_message // "request failed")"}' 2>/dev/null \
        || echo '{"ok": false, "error": "request failed"}')
    fi
  fi
fi

if [ -n "${SEO_KIT_IMAGE_PROVIDER:-}" ]; then IMG_PROVIDER="$SEO_KIT_IMAGE_PROVIDER"
elif [ -n "${OPENAI_API_KEY:-}" ]; then IMG_PROVIDER=openai
elif [ -n "${REPLICATE_API_TOKEN:-}" ]; then IMG_PROVIDER=replicate
else IMG_PROVIDER=none
fi

REPORT=$(jq -n \
  --arg version "$(cat "$SCRIPT_DIR/VERSION" 2>/dev/null || echo dev)" \
  --arg bashv "$BASH_VERSION" --argjson bash_ok "$BASH_OK" \
  --argjson curl "$HAVE_CURL" --argjson jq "$HAVE_JQ" --argjson py "$HAVE_PY" --argjson rsync "$HAVE_RSYNC" \
  --arg ws "$WS" --argjson ws_ok "$WS_OK" \
  --arg gsc "$GSC_BACKEND" --argjson gsc_probe "$GSC_PROBE" \
  --argjson dfs "$DFS_CONFIGURED" --argjson dfs_probe "$DFS_PROBE" --arg cap "${SEO_KIT_MAX_DFS_USD:-1.00}" \
  --argjson psi "$([ -n "${PAGESPEED_API_KEY:-}" ] && echo true || echo false)" \
  --arg img "$IMG_PROVIDER" \
  --argjson oai "$([ -n "${OPENAI_API_KEY:-}" ] && echo true || echo false)" \
  --argjson rep "$([ -n "${REPLICATE_API_TOKEN:-}" ] && echo true || echo false)" \
  --arg os "$SEO_IMG_OPENAI_STANDARD" --arg op "$SEO_IMG_OPENAI_PREMIUM" \
  --arg rs "$SEO_IMG_REPLICATE_STANDARD" --arg rp "$SEO_IMG_REPLICATE_PREMIUM" \
  --argjson probed "$([ "$PROBE" = "1" ] && echo true || echo false)" '
  {
    version: $version, probed: $probed,
    bash: {version: $bashv, ok: $bash_ok},
    deps: {curl: $curl, jq: $jq, python3: $py, rsync: $rsync},
    workspace: {path: $ws, writable: $ws_ok},
    gsc: {backend: $gsc, ready: ($gsc != "none"), probe: $gsc_probe},
    dataforseo: {configured: $dfs, spend_cap_usd: ($cap|tonumber? // $cap),
                  balance_usd: ($dfs_probe.balance_usd // null), probe: $dfs_probe},
    pagespeed: {api_key: $psi},
    images: {provider: $img, openai_key: $oai, replicate_key: $rep,
             models: {openai: {standard: $os, premium: $op}, replicate: {standard: $rs, premium: $rp}}},
    missing: (
      (if $curl then [] else ["curl: needed for every live call"] end)
      + (if $bash_ok then [] else ["bash >= 3.2"] end)
      + (if $ws_ok then [] else ["writable workspace (set SEO_KIT_WORKSPACE)"] end)
      + (if $gsc == "none" then ["GSC auth (gog, gcloud ADC, or GSC_ACCESS_TOKEN): seo-discover and seo-monitor cannot run"] else [] end)
      + (if $dfs then [] else ["DATAFORSEO_LOGIN/DATAFORSEO_PASSWORD: no volumes, expansion, competitor gaps or live link data"] end)
      + (if $psi then [] else ["PAGESPEED_API_KEY (optional): health-speed is rate-limited without it"] end)
      + (if $oai or $rep then [] else ["OPENAI_API_KEY or REPLICATE_API_TOKEN: seo-images can only --dry-run"] end))
  }')

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$REPORT" | jq .; exit 0; fi

printf '%s' "$REPORT" | jq -r '
  def yn(x): if x then "ok " else "-- " end;
  "SEO Kit \(.version) doctor\(if .probed then " (with --probe)" else "" end)",
  "",
  "  \(yn(.bash.ok)) bash \(.bash.version)",
  "  \(yn(.deps.curl)) curl   \(yn(.deps.jq)) jq   \(yn(.deps.python3)) python3   \(yn(.deps.rsync)) rsync (installer only)",
  "  \(yn(.workspace.writable)) workspace: \(.workspace.path)",
  "  \(yn(.gsc.ready)) Google Search Console backend: \(.gsc.backend)"
    + (if .gsc.probe == null then "" elif .gsc.probe.ok then " (probe ok: \(.gsc.probe.sites | length) properties)" else " (probe FAILED: \(.gsc.probe.error))" end),
  "  \(yn(.dataforseo.configured)) DataForSEO credentials (spend cap $\(.dataforseo.spend_cap_usd)/run)"
    + (if .dataforseo.probe == null then "" elif .dataforseo.probe.ok then " (balance $\(.dataforseo.balance_usd))" else " (probe FAILED: \(.dataforseo.probe.error))" end),
  "  \(yn(.pagespeed.api_key)) PageSpeed API key",
  "  \(yn(.images.provider != "none")) image provider: \(.images.provider)",
  "",
  (if (.missing | length) == 0 then "Everything is configured." else "Missing:", (.missing[] | "  - \(.)") end),
  "",
  (if .probed then empty else "Run ./doctor.sh --probe to verify credentials with free calls." end)'
