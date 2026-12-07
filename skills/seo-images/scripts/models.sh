#!/usr/bin/env bash
# models.sh: the single source of truth for seo-images model tiers.
# Sourced by generate.sh (and the evals). Run it directly to print the table.
#
#   provider    standard (default)        premium (--tier premium)
#   openai      gpt-image-2.6-flare       gpt-image-2.6-sunburst
#   replicate   google/nano-banana-2.1    google/nano-banana-pro

SEO_IMG_OPENAI_STANDARD="gpt-image-2.6-flare"
SEO_IMG_OPENAI_PREMIUM="gpt-image-2.6-sunburst"
SEO_IMG_REPLICATE_STANDARD="google/nano-banana-2.1"
# Verify on first live use: https://replicate.com/google/nano-banana-pro
SEO_IMG_REPLICATE_PREMIUM="google/nano-banana-pro"

# seo_img_model PROVIDER TIER -> model id (empty for unknown combos)
seo_img_model() {
  case "$1:$2" in
    openai:standard) echo "$SEO_IMG_OPENAI_STANDARD" ;;
    openai:premium) echo "$SEO_IMG_OPENAI_PREMIUM" ;;
    replicate:standard) echo "$SEO_IMG_REPLICATE_STANDARD" ;;
    replicate:premium) echo "$SEO_IMG_REPLICATE_PREMIUM" ;;
    *) return 1 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    ""|--list) ;;
    -h|--help) echo "Usage: models.sh [--list | --json]   print the seo-images model tier table"; exit 0 ;;
    --json)
      printf '{"openai":{"standard":"%s","premium":"%s"},"replicate":{"standard":"%s","premium":"%s"}}\n' \
        "$SEO_IMG_OPENAI_STANDARD" "$SEO_IMG_OPENAI_PREMIUM" "$SEO_IMG_REPLICATE_STANDARD" "$SEO_IMG_REPLICATE_PREMIUM"
      exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  printf '%-10s %-26s %s\n' provider standard premium
  printf '%-10s %-26s %s\n' openai "$SEO_IMG_OPENAI_STANDARD" "$SEO_IMG_OPENAI_PREMIUM"
  printf '%-10s %-26s %s\n' replicate "$SEO_IMG_REPLICATE_STANDARD" "$SEO_IMG_REPLICATE_PREMIUM"
fi
