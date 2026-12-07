#!/usr/bin/env bash
# seo-interview.sh: questions for the seo-forge brand interview (first run)
# or weekly check-in. Prints them; the agent asks the user and writes the
# brand files. Local only; no network.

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
Usage: seo-interview.sh [--json] [--mode interview|refinement|ready]

Without --mode the mode comes from brand-status.sh (missing voice profile ->
interview, 7+ days since last refinement -> refinement, else ready).
For a file inventory use brand-status.sh.
USAGE
}

JSON_MODE=0 FORCE_MODE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON_MODE=1; shift ;;
    --mode)
      seo_need_value "$1" $#
      case "$2" in interview|refinement|ready) FORCE_MODE="$2" ;; *) seo_die "--mode must be interview, refinement or ready" 2 ;; esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
  esac
done
require_bin jq python3

STATUS=$("$SCRIPT_DIR/brand-status.sh" --json)
MODE="${FORCE_MODE:-$(printf '%s' "$STATUS" | jq -r .mode)}"
BRAND_DIR=$(printf '%s' "$STATUS" | jq -r .brand_dir)

INTERVIEW='[
  "What do you sell? What is the product or service, specifically? (Not what it does: what it IS.)",
  "Who buys it? Describe your best customer in one paragraph: situation, job, what they are trying to solve.",
  "What do they struggle with before they find you? The pain underneath the surface problem.",
  "What makes you different from competitors? The difference a customer would notice on day one, not \"we are better\".",
  "What is your voice like? Direct & blunt / Warm & approachable / Technical & precise / Playful & irreverent / Academic & authoritative",
  "Share a sentence or two you have actually written (an email, a post, a text). Something that sounds like you.",
  "What 3 topics could you write about better than anyone because of real experience you have had?",
  "Name 2-3 competitors you respect (or cannot stand). Just names is fine.",
  "List results, numbers or client stories we are allowed to publish, with the source and whether the client can be named.",
  "Anything we must never claim?"
]'
REFINEMENT='[
  "What content performed well recently? Even one post or email that beat your usual numbers.",
  "Any new products, features, offers, or changes to what you sell?",
  "What questions are customers asking you lately?",
  "Anything that changed about your audience or how you would describe your ideal customer?",
  "Any new results or numbers we can publish? Give the source and whether the client can be named (goes into facts.md)."
]'
FILES='["brand/voice-profile.md","brand/audience.md","brand/positioning.md","brand/competitors.md","brand/facts.md"]'
FACTS_FORMAT='- [fact-id] <claim> | source: <url, internal doc, or owner-stated YYYY-MM-DD> | public: yes|anonymized|no'

case "$MODE" in
  interview)  QS="$INTERVIEW";  MSG="No brand context yet. Run the brand interview." ;;
  refinement) QS="$REFINEMENT"; MSG="Brand context found but due for a check-in. The user can say skip." ;;
  ready)      QS='[]';          MSG="Brand context is current. Ready to write." ;;
esac

if [ "$JSON_MODE" = "1" ]; then
  jq -n --arg mode "$MODE" --arg msg "$MSG" --argjson qs "$QS" --argjson st "$STATUS" \
    --argjson files "$FILES" --arg ff "$FACTS_FORMAT" '{
      mode: $mode, message: $msg, has_brand_context: $st.has_brand_context,
      last_refinement: $st.last_refinement, days_since_refinement: $st.days_since_refinement,
      questions: $qs,
      output_files: (if $mode == "interview" then $files else [] end),
      facts_format: $ff}'
  exit 0
fi

echo "=== SEO Forge: $MODE ==="
echo "$MSG"
echo ""
printf '%s' "$QS" | jq -r 'to_entries[] | "\(.key + 1). \(.value)\n"'
if [ "$MODE" = "interview" ]; then
  echo "After the interview, write (show the user first):"
  printf '%s' "$FILES" | jq -r --arg d "$BRAND_DIR" '.[] | "  - \($d)/\(sub("^brand/"; ""))"'
  echo ""
  echo "facts.md entry format:"
  echo "  $FACTS_FORMAT"
fi
