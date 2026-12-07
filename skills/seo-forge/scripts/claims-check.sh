#!/usr/bin/env bash
# claims-check.sh: lint a seo-forge draft for unsourced factual claims.
# Usage: claims-check.sh DRAFT.md [--facts brand/facts.md] [--json]
# Exit 0 = no errors, 1 = errors (fix or placeholder them), 2 = usage.
# Local only; no network. Logic lives in claims_check.py (python3 stdlib).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 -I "$SCRIPT_DIR/claims_check.py" "$@"
