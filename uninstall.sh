#!/usr/bin/env bash
# uninstall.sh: remove the SEO Kit skills. Only folders the installer created
# (they carry a .seo-kit marker) are removed; other skills are left alone.
set -euo pipefail

ALL_SKILLS="seo-agent seo-forge seo-links seo-health seo-images seo-checklist"
TARGET_BASE="${HOME}/.claude/skills"
CODEX=0
DRY_RUN=0

usage() {
  cat <<USAGE
Usage: $0 [--target PATH] [--codex] [--dry-run] [--help]

Remove the SEO Kit skills ($ALL_SKILLS) from a skills directory.
Your workspace data (seo-workspace/) is never touched.

Options:
  --target PATH   Skills directory (default: ~/.claude/skills)
  --codex         Also remove from \${CODEX_HOME:-~/.codex}/skills
  --dry-run       Show what would be removed
  -h, --help      Show this help
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --target) [ $# -ge 2 ] || { echo "--target needs a path" >&2; exit 2; }; TARGET_BASE="$2"; shift 2 ;;
    --codex) CODEX=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

TARGETS="${TARGET_BASE%/}"
[ "$CODEX" -eq 1 ] && TARGETS="$TARGETS
${CODEX_HOME:-${HOME}/.codex}/skills"

while IFS= read -r BASE; do
  [ -n "$BASE" ] || continue
  for s in $ALL_SKILLS; do
    DEST="$BASE/$s"
    [ -d "$DEST" ] || continue
    if [ ! -f "$DEST/.seo-kit" ]; then
      echo "skip $DEST (no .seo-kit marker: not installed by install.sh)"
      continue
    fi
    if [ "$DRY_RUN" -eq 1 ]; then echo "[dry-run] rm -rf '$DEST'"; else rm -rf "$DEST"; echo "removed $DEST"; fi
  done
done <<EOF2
$TARGETS
EOF2
