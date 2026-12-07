#!/usr/bin/env bash
# Offline eval suite: ./evals/run.sh [-v] [GROUP ...]
# No network, no credentials, no spend. See evals/run.py.
set -euo pipefail
cd "$(dirname "$0")/.."
for b in jq python3; do
  command -v "$b" >/dev/null 2>&1 || { echo "evals need $b" >&2; exit 2; }
done
export SEO_KIT_OFFLINE=1
exec python3 -I evals/run.py "$@"
