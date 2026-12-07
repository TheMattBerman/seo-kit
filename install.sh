#!/usr/bin/env bash
# install.sh: install the SEO Kit skills for Claude Code, Codex, or any agent
# that reads SKILL.md folders. Each skill gets its own copy of lib/ so it works
# even when installed alone.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALL_SKILLS="seo-agent seo-forge seo-links seo-health seo-images seo-checklist"
TARGET_BASE="${HOME}/.claude/skills"
CODEX=0
DRY_RUN=0
ONLY=""

usage() {
  cat <<USAGE
Usage: $0 [--target PATH] [--codex] [--only a,b] [--dry-run] [--help]

Install the SEO Kit skills ($ALL_SKILLS).

Options:
  --target PATH   Skills directory (default: ~/.claude/skills)
  --codex         Also install into \${CODEX_HOME:-~/.codex}/skills
  --only LIST     Comma-separated subset, e.g. --only seo-agent,seo-forge
  --dry-run       Show what would happen without copying anything
  -h, --help      Show this help

Each skill lands in <target>/<skill>/ with the shared helpers vendored into
<skill>/scripts/lib/. Other skills in the target are never touched.
Next: ./doctor.sh
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --target) [ $# -ge 2 ] || { echo "--target needs a path" >&2; exit 2; }; TARGET_BASE="$2"; shift 2 ;;
    --codex) CODEX=1; shift ;;
    --only) [ $# -ge 2 ] || { echo "--only needs a list" >&2; exit 2; }; ONLY="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

SKILLS="$ALL_SKILLS"
if [ -n "$ONLY" ]; then
  SKILLS=""
  for s in $(printf '%s' "$ONLY" | tr ',' ' '); do
    case " $ALL_SKILLS " in *" $s "*) SKILLS="$SKILLS $s" ;; *) echo "Unknown skill: $s (choose from: $ALL_SKILLS)" >&2; exit 2 ;; esac
  done
fi

TARGETS="${TARGET_BASE%/}"
if [ "$CODEX" -eq 1 ]; then
  TARGETS="$TARGETS
${CODEX_HOME:-${HOME}/.codex}/skills"
fi

VERSION=$(cat "$SCRIPT_DIR/VERSION" 2>/dev/null || echo dev)
while IFS= read -r BASE; do
  [ -n "$BASE" ] || continue
  echo "Installing SEO Kit $VERSION into: $BASE"
  for s in $SKILLS; do
    DEST="$BASE/$s"
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "[dry-run] rsync -a --delete '$SCRIPT_DIR/skills/$s/' '$DEST/'"
      echo "[dry-run] vendor lib/seo-common.sh lib/html_extract.py lib/seo_util.py -> '$DEST/scripts/lib/'"
      continue
    fi
    mkdir -p "$BASE"
    if command -v rsync >/dev/null 2>&1; then
      rsync -a --delete --exclude '__pycache__/' "$SCRIPT_DIR/skills/$s/" "$DEST/"
    else
      rm -rf "$DEST"
      mkdir -p "$DEST"
      cp -R "$SCRIPT_DIR/skills/$s/." "$DEST/"
    fi
    mkdir -p "$DEST/scripts/lib"
    cp "$SCRIPT_DIR/lib/seo-common.sh" "$SCRIPT_DIR/lib/html_extract.py" "$SCRIPT_DIR/lib/seo_util.py" "$DEST/scripts/lib/"
    chmod +x "$DEST/scripts/lib/"* "$DEST"/scripts/*.sh 2>/dev/null || true
    printf 'seo-kit %s\n' "$VERSION" > "$DEST/.seo-kit"
    echo "  installed $s"
  done
done <<EOF2
$TARGETS
EOF2

if [ "$DRY_RUN" -eq 0 ]; then
  echo ""
  echo "Done. Next:"
  echo "  ./doctor.sh                 # what's configured, what's missing"
  echo "  Tell your agent: \"run the SEO Forge brand interview\""
fi
