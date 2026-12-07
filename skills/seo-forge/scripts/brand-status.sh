#!/usr/bin/env bash
# brand-status.sh: which brand-context files exist and which seo-forge mode
# applies (interview / refinement / ready). Local files only; no network.
# (Was seo-check.sh before 2.0. Connection checks moved to ./doctor.sh.)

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
Usage: brand-status.sh [--json]

Inventory $SEO_KIT_WORKSPACE/brand/ and report the seo-forge operating mode:
  interview   voice-profile.md missing or empty
  refinement  7+ days since the last dated entry in learnings.md
  ready       brand context is current
USAGE
}

JSON_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON_MODE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
  esac
done
require_bin jq python3
WS=$(seo_workspace)
BRAND_DIR="$WS/brand"
BRAND_FILES="voice-profile.md audience.md positioning.md competitors.md facts.md learnings.md keyword-plan.md"

FILES_JSON='{}'
for f in $BRAND_FILES; do
  if [ -f "$BRAND_DIR/$f" ]; then
    if [ "$(wc -c < "$BRAND_DIR/$f" | tr -d ' ')" -gt 50 ]; then st=present; else st=empty; fi
  else
    st=missing
  fi
  FILES_JSON=$(printf '%s' "$FILES_JSON" | jq -c --arg f "$f" --arg s "$st" '. + {($f): $s}')
done

LAST_DATE="" DAYS_SINCE=""
if [ -f "$BRAND_DIR/learnings.md" ]; then
  LAST_DATE=$(grep -Eo '[0-9]{4}-[0-9]{2}-[0-9]{2}' "$BRAND_DIR/learnings.md" | sort | tail -1 || true)
  if [ -n "$LAST_DATE" ]; then
    DAYS_SINCE=$(seo_py seo_util.py days-between "$LAST_DATE" "$(seo_today)" 2>/dev/null || echo "")
  fi
fi

HAS_CONTEXT=false
[ "$(printf '%s' "$FILES_JSON" | jq -r '."voice-profile.md"')" = "present" ] && HAS_CONTEXT=true
if [ "$HAS_CONTEXT" = "false" ]; then
  MODE=interview; REASON="voice-profile.md is missing or empty"
elif [ -z "$DAYS_SINCE" ] || [ "$DAYS_SINCE" -ge 7 ]; then
  MODE=refinement; REASON="${DAYS_SINCE:-no} days since last refinement"
  [ -z "$DAYS_SINCE" ] && REASON="no dated refinement in learnings.md"
else
  MODE=ready; REASON="last refinement $DAYS_SINCE days ago"
fi

RESULT=$(jq -n --argjson has "$HAS_CONTEXT" --arg mode "$MODE" --arg reason "$REASON" \
  --arg last "$LAST_DATE" --arg days "$DAYS_SINCE" --arg dir "$BRAND_DIR" --argjson files "$FILES_JSON" '{
    has_brand_context: $has, mode: $mode, mode_reason: $reason,
    last_refinement: (if $last == "" then null else $last end),
    days_since_refinement: ($days | tonumber? // null),
    brand_dir: $dir, files: $files}')

if [ "$JSON_MODE" = "1" ]; then printf '%s\n' "$RESULT" | jq .; exit 0; fi

echo "=== SEO Forge brand context ==="
echo "Brand directory: $BRAND_DIR"
echo "Mode: $MODE ($REASON)"
echo ""
printf '%s' "$FILES_JSON" | jq -r 'to_entries[] | "  \(if .value == "present" then "[x]" elif .value == "empty" then "[ ]" else "[-]" end) \(.key) (\(.value))"'
echo ""
case "$MODE" in
  interview)  echo "Next: run the brand interview (seo-interview.sh) before writing." ;;
  refinement) echo "Next: quick check-in recommended. The user can say 'skip'." ;;
  ready)      echo "Next: brand context is current. Ready to write." ;;
esac
[ "$(printf '%s' "$FILES_JSON" | jq -r '."facts.md"')" = "present" ] || \
  echo "Note: no brand/facts.md yet. Drafts can only use numbers the user gives you in chat or sources you fetch."
