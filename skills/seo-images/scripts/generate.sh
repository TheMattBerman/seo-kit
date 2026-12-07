#!/usr/bin/env bash
# seo-images/scripts/generate.sh: build a structured image prompt from a
# style + preset and (optionally) generate it with OpenAI or Replicate.
#
#   --dry-run is free and makes no network calls.
#   Live generation needs --yes (or an interactive "y") after a cost notice.
#   Text rendered into the image that contains a digit needs --claim-source.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/lib/seo-common.sh" ]; then
  # shellcheck source=../../../lib/seo-common.sh
  . "$SCRIPT_DIR/lib/seo-common.sh"
else
  # shellcheck source=../../../lib/seo-common.sh
  . "$SCRIPT_DIR/../../../lib/seo-common.sh"
fi
# shellcheck source=models.sh
. "$SCRIPT_DIR/models.sh"

# bash >= 5.2 would treat "&" in ${var//pat/rep} replacements as the match
shopt -u patsub_replacement 2>/dev/null || true

SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
STYLES_DIR="$SKILL_DIR/styles"
MAX_VARIATIONS=4

usage() {
  cat <<USAGE
seo-images generator

Usage: $(basename "$0") [options]

Prompt:
  --style NAME          founder_editorial | dark_data | product_lifestyle |
                        social_card | warm_lifestyle | cinematic_scene
  --preset NAME         Preset inside the style (see --list-styles)
  --prompt TEXT         Custom prompt (skips style/preset)
  --headline TEXT       Text to render (social_card, dark_data)
  --subtext TEXT        Smaller text under the headline
  --context TEXT        Article context for the prompt
  --claim-source ID     facts.md id or URL backing any number in --headline/--subtext
  --unsourced-ok        Render numbers without a source (you take responsibility)

Output:
  --ratio RATIO         1:1, 16:9, 4:5, 9:16, 3:2, 2:3, 21:9 (default 16:9)
  --format FMT          png | jpg | webp (default png; webp OpenAI only)
  --output PATH         Output file (default ./seo-image-<timestamp>.<fmt>)
  --variations N        1-$MAX_VARIATIONS (default 1)

Model:
  --provider NAME       openai | replicate. Default: \$SEO_KIT_IMAGE_PROVIDER, else
                        openai when OPENAI_API_KEY is set, else replicate
  --tier TIER           standard (default) | premium
                        openai:    $SEO_IMG_OPENAI_STANDARD / $SEO_IMG_OPENAI_PREMIUM
                        replicate: $SEO_IMG_REPLICATE_STANDARD / $SEO_IMG_REPLICATE_PREMIUM
  --model ID            Explicit model id (overrides --tier)
  --quality Q           OpenAI: low | medium | high | auto (default medium)
  --resolution RES      Replicate: 0.5K | 1K | 2K | 4K (default 1K)
  --reference REF       OpenAI: local image file (uses /v1/images/edits)
                        Replicate: image URL
  --search              Replicate: Google Search grounding
  --image-search        Replicate: Google Image Search grounding

Run:
  --dry-run             Print the prompt and settings; no API call, no cost
  --yes                 Confirm live spend non-interactively
  --list-styles         List styles and presets
  -h, --help            Show this help

Pricing: https://openai.com/api/pricing/ and https://replicate.com/pricing
(both token- or per-run priced; the script prints what it is about to run).
USAGE
}

list_styles() {
  local f name
  echo "Available styles:"
  for f in "$STYLES_DIR"/*.json; do
    name=$(basename "$f" .json)
    jq -e '.presets | type == "object"' "$f" >/dev/null 2>&1 || continue
    echo ""
    echo "  $name"
    echo "    $(jq -r '.description // ""' "$f")"
    echo "    presets: $(jq -r '.presets | keys | join(", ")' "$f")"
  done
}

STYLE="" PRESET="" PROMPT="" HEADLINE="" SUBTEXT="" CONTEXT="" RATIO="16:9" RESOLUTION="1K"
QUALITY="medium" FORMAT="png" OUTPUT="" REFERENCE="" GOOGLE_SEARCH=false IMAGE_SEARCH=false
VARIATIONS=1 PROVIDER="" TIER="standard" MODEL="" DRY_RUN=0 YES=0 CLAIM_SOURCE="" UNSOURCED_OK=0
while [ $# -gt 0 ]; do
  case "$1" in
    --style) seo_need_value "$1" $#; STYLE="$2"; shift 2 ;;
    --preset) seo_need_value "$1" $#; PRESET="$2"; shift 2 ;;
    --prompt) seo_need_value "$1" $#; PROMPT="$2"; shift 2 ;;
    --headline) seo_need_value "$1" $#; HEADLINE="$2"; shift 2 ;;
    --subtext) seo_need_value "$1" $#; SUBTEXT="$2"; shift 2 ;;
    --context) seo_need_value "$1" $#; CONTEXT="$2"; shift 2 ;;
    --claim-source) seo_need_value "$1" $#; CLAIM_SOURCE="$2"; shift 2 ;;
    --unsourced-ok) UNSOURCED_OK=1; shift ;;
    --ratio) seo_need_value "$1" $#; RATIO="$2"; shift 2 ;;
    --resolution) seo_need_value "$1" $#; RESOLUTION="$2"; shift 2 ;;
    --quality) seo_need_value "$1" $#; QUALITY="$2"; shift 2 ;;
    --format) seo_need_value "$1" $#; FORMAT="$2"; shift 2 ;;
    --output) seo_need_value "$1" $#; OUTPUT="$2"; shift 2 ;;
    --reference) seo_need_value "$1" $#; REFERENCE="$2"; shift 2 ;;
    --search) GOOGLE_SEARCH=true; shift ;;
    --image-search) IMAGE_SEARCH=true; shift ;;
    --variations) seo_need_value "$1" $#; VARIATIONS="$2"; shift 2 ;;
    --provider) seo_need_value "$1" $#; PROVIDER="$2"; shift 2 ;;
    --tier) seo_need_value "$1" $#; TIER="$2"; shift 2 ;;
    --model) seo_need_value "$1" $#; MODEL="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --yes|-y) YES=1; shift ;;
    --list-styles) require_bin jq; list_styles; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) seo_log "Unknown option: $1"; usage >&2; exit 2 ;;
  esac
done
require_bin jq python3
seo_load_env

# --- validate ---------------------------------------------------------------
[ -n "$PROMPT" ] || [ -n "$STYLE" ] || seo_die "needs --style or --prompt (see --help, --list-styles)" 2
seo_is_uint "$VARIATIONS" && [ "$VARIATIONS" -ge 1 ] && [ "$VARIATIONS" -le "$MAX_VARIATIONS" ] \
  || seo_die "--variations must be 1-$MAX_VARIATIONS (got '$VARIATIONS')" 2
case "$TIER" in standard|premium) ;; *) seo_die "--tier must be standard or premium" 2 ;; esac
case "$RATIO" in 1:1|16:9|4:5|9:16|3:2|2:3|21:9) ;; *) seo_die "--ratio must be one of 1:1 16:9 4:5 9:16 3:2 2:3 21:9" 2 ;; esac
case "$QUALITY" in low|medium|high|auto) ;; *) seo_die "--quality must be low, medium, high or auto" 2 ;; esac
case "$RESOLUTION" in 0.5K|1K|2K|4K) ;; *) seo_die "--resolution must be 0.5K, 1K, 2K or 4K" 2 ;; esac
case "$FORMAT" in png|jpg|jpeg|webp) ;; *) seo_die "--format must be png, jpg or webp" 2 ;; esac
[ "$FORMAT" = "jpeg" ] && FORMAT=jpg

# numbers rendered into an image are claims too
if printf '%s %s' "$HEADLINE" "$SUBTEXT" | grep -q '[0-9]'; then
  if [ -z "$CLAIM_SOURCE" ] && [ "$UNSOURCED_OK" != "1" ]; then
    seo_die "--headline/--subtext contain a number. Pass --claim-source <facts.md id or URL> that backs it, or --unsourced-ok if it is not a factual claim." 3
  fi
fi

# provider + model
if [ -z "$PROVIDER" ]; then
  if [ -n "${SEO_KIT_IMAGE_PROVIDER:-}" ]; then PROVIDER="$SEO_KIT_IMAGE_PROVIDER"
  elif [ -n "${OPENAI_API_KEY:-}" ]; then PROVIDER=openai
  elif [ -n "${REPLICATE_API_TOKEN:-}" ]; then PROVIDER=replicate
  else PROVIDER=openai
  fi
fi
case "$PROVIDER" in openai|replicate) ;; *) seo_die "--provider must be openai or replicate" 2 ;; esac
[ -n "$MODEL" ] || MODEL=$(seo_img_model "$PROVIDER" "$TIER")
[ "$PROVIDER" = "replicate" ] && [ "$FORMAT" = "webp" ] && seo_die "Replicate output supports png or jpg" 2

# --- build the prompt ---------------------------------------------------------
if [ -z "$PROMPT" ]; then
  STYLE_FILE="$STYLES_DIR/$STYLE.json"
  case "$STYLE" in */*|.*) STYLE_FILE="" ;; esac
  if [ -z "$STYLE_FILE" ] || [ ! -f "$STYLE_FILE" ]; then
    seo_log "ERROR: style '$STYLE' not found. Available:"
    list_styles >&2
    exit 2
  fi
  BASE_PROMPT=$(jq -r '.base_prompt' "$STYLE_FILE")
  NEGATIVES=$(jq -r '(.schema.negative_prompt // .negative_prompt // []) | join(". ")' "$STYLE_FILE")
  PROMPT="$BASE_PROMPT"
  pv() { jq -r --arg p "$PRESET" "(.presets[\$p] | $1) // \"\" | if type == \"array\" then join(\", \") else tostring end" "$STYLE_FILE"; }

  if [ -n "$PRESET" ]; then
    if ! jq -e --arg p "$PRESET" '.presets | has($p)' "$STYLE_FILE" >/dev/null; then
      seo_log "ERROR: preset '$PRESET' not found in style '$STYLE'. Available presets:"
      jq -r '.presets | keys[] | "  " + .' "$STYLE_FILE" >&2
      exit 2
    fi
    CAMERA=$(pv '.camera.camera_model'); APERTURE=$(pv '.camera.aperture'); LENS=$(pv '.camera.lens')
    SHOT_TYPE=$(pv '.camera.shot_type'); FILM_STOCK=$(pv '.camera.film_stock')
    KEY_LIGHT=$(pv '(.lighting.key_light // .lighting.source)'); FILL_LIGHT=$(pv '.lighting.fill_light')
    GRADE=$(pv '.color_and_style.grade'); OVERALL_STYLE=$(pv '.color_and_style.overall_style')
    DIRECTOR=$(pv '.color_and_style.director_reference'); BG_DESC=$(pv '.background.description')
    CONTENT_DESC=$(pv '.description')
    ENVIRONMENT=$(jq -r --arg p "$PRESET" '(.presets[$p].environment // .presets[$p].scene // {})
      | to_entries | map(.value | if type == "array" then join(", ") elif type == "object" then (to_entries | map(.value | tostring) | join(", ")) else tostring end) | join(". ")' "$STYLE_FILE")

    [ -n "$CAMERA" ] && PROMPT="${PROMPT//\{camera_model\}/$CAMERA}" && PROMPT="${PROMPT//\{camera\}/$CAMERA}"
    [ -n "$ENVIRONMENT" ] && PROMPT="${PROMPT//\{environment_description\}/$ENVIRONMENT}" && PROMPT="${PROMPT//\{scene_description\}/$ENVIRONMENT}"
    [ -n "$KEY_LIGHT" ] && PROMPT="${PROMPT//\{lighting_description\}/$KEY_LIGHT}"
    [ -n "$BG_DESC" ] && PROMPT="${PROMPT//\{background_description\}/$BG_DESC}"
    [ -n "$DIRECTOR" ] && PROMPT="${PROMPT//\{director_reference\}/$DIRECTOR}"
    [ -n "$CONTENT_DESC" ] && PROMPT="${PROMPT//\{content_description\}/$CONTENT_DESC}"
    COLOR_MOOD="${GRADE:-premium dark aesthetic}"
    PROMPT="${PROMPT//\{color_mood\}/$COLOR_MOOD}"
  fi
  [ -n "$HEADLINE" ] && PROMPT="${PROMPT//\{headline\}/$HEADLINE}"
  PROMPT="${PROMPT//\{headline_font\}/bold white sans-serif}"
  PROMPT="${PROMPT//\{subtitle_treatment\}/clean subtitle below}"
  PROMPT="${PROMPT//\{layout_description\}/centered composition}"
  PROMPT="${PROMPT//\{mood\}/cinematic and aspirational}"
  PROMPT="${PROMPT//\{subject_description\}/a person}"
  PROMPT="${PROMPT//\{background_description\}/dark background}"
  # strip unfilled {placeholders} and tidy punctuation
  PROMPT=$(printf '%s' "$PROMPT" | sed 's/{[a-z_]*}//g; s/ of in / /g; s/ in , / /g; s/ of , / /g; s/ on , / /g; s/  */ /g; s/,  *,/,/g; s/^[, ]*//; s/[, ]*$//')

  if [ -n "$PRESET" ]; then
    PARTS=""
    [ -n "$CAMERA" ] && PARTS="$PARTS Shot on $CAMERA"
    [ -n "$APERTURE" ] && PARTS="$PARTS at $APERTURE."
    [ -n "$LENS" ] && PARTS="$PARTS Lens: $LENS."
    [ -n "$SHOT_TYPE" ] && PARTS="$PARTS $SHOT_TYPE framing."
    [ -n "$KEY_LIGHT" ] && PARTS="$PARTS Lighting: $KEY_LIGHT."
    [ -n "$FILL_LIGHT" ] && PARTS="$PARTS Fill: $FILL_LIGHT."
    [ -n "$GRADE" ] && PARTS="$PARTS Color grade: $GRADE."
    [ -n "$FILM_STOCK" ] && PARTS="$PARTS Film stock: $FILM_STOCK."
    [ -n "$OVERALL_STYLE" ] && PARTS="$PARTS Style reference: $OVERALL_STYLE."
    [ -n "$DIRECTOR" ] && PARTS="$PARTS Directed by $DIRECTOR."
    [ -n "$PARTS" ] && PROMPT="$PROMPT.$PARTS"
  fi
  [ -n "$HEADLINE" ] && PROMPT="$PROMPT. Large rendered text reading $HEADLINE."
  [ -n "$SUBTEXT" ] && PROMPT="$PROMPT Below that, smaller text reading $SUBTEXT."
  [ -n "$CONTEXT" ] && PROMPT="$PROMPT Context: $CONTEXT."
  [ -n "$NEGATIVES" ] && PROMPT="$PROMPT. Avoid: $NEGATIVES"
fi
PROMPT=$(printf '%s' "$PROMPT" | tr '\n' ' ' | sed 's/\.\. /. /g')

# OpenAI sizes per ratio (edges in multiples of 16, as in brand-shoot-kit)
case "$RATIO" in
  1:1) SIZE=1024x1024 ;; 4:5) SIZE=1024x1280 ;; 9:16) SIZE=1152x2048 ;; 16:9) SIZE=2048x1152 ;;
  3:2) SIZE=1536x1024 ;; 2:3) SIZE=1024x1536 ;; 21:9) SIZE=2016x864 ;;
esac

if [ "$PROVIDER" = "openai" ]; then
  SETTINGS="provider=openai model=$MODEL tier=$TIER size=$SIZE quality=$QUALITY format=$FORMAT variations=$VARIATIONS"
else
  SETTINGS="provider=replicate model=$MODEL tier=$TIER ratio=$RATIO resolution=$RESOLUTION format=$FORMAT variations=$VARIATIONS"
fi
seo_log ""
seo_log "--- Prompt ---"
printf '%s\n' "$PROMPT"
seo_log ""
seo_log "Settings: $SETTINGS"
[ -n "$CLAIM_SOURCE" ] && seo_log "Claim source: $CLAIM_SOURCE"

if [ "$DRY_RUN" = "1" ]; then
  seo_log "[dry run] No API call made. Paste the prompt into any image tool, or re-run with --yes to generate."
  exit 0
fi

# --- live: keys + spend confirmation ----------------------------------------
if [ "$PROVIDER" = "openai" ] && [ -z "${OPENAI_API_KEY:-}" ]; then
  seo_die "needs OPENAI_API_KEY for --provider openai (or set REPLICATE_API_TOKEN and use --provider replicate, or --dry-run)" 2
fi
if [ "$PROVIDER" = "replicate" ] && [ -z "${REPLICATE_API_TOKEN:-}" ]; then
  seo_die "needs REPLICATE_API_TOKEN for --provider replicate (get one at https://replicate.com/account/api-tokens, or use --dry-run)" 2
fi
if [ -n "$REFERENCE" ]; then
  if [ "$PROVIDER" = "openai" ] && [ ! -f "$REFERENCE" ]; then seo_die "OpenAI --reference must be a local image file" 2; fi
  if [ "$PROVIDER" = "replicate" ]; then case "$REFERENCE" in http://*|https://*) ;; *) seo_die "Replicate --reference must be an image URL" 2 ;; esac; fi
fi

seo_log ""
seo_log "About to generate $VARIATIONS image(s) with $PROVIDER $MODEL ($TIER tier). This is billed to your account."
seo_log "Pricing: $([ "$PROVIDER" = "openai" ] && echo https://openai.com/api/pricing/ || echo https://replicate.com/pricing)"
if [ "$YES" != "1" ]; then
  if [ -t 0 ]; then
    printf 'Generate? [y/N] ' >&2
    read -r answer
    case "$answer" in y|Y|yes|YES) ;; *) seo_die "cancelled, nothing generated" 3 ;; esac
  else
    seo_die "refusing to spend without confirmation: re-run with --yes (or use --dry-run)" 3
  fi
fi

WS=$(seo_workspace)
seo_mktemp_dir
[ -n "$OUTPUT" ] || OUTPUT="./seo-image-$(date +%Y%m%d-%H%M%S).$FORMAT"
mkdir -p "$(dirname "$OUTPUT")"
PROMPT_SHA=$(printf '%s' "$PROMPT" | seo_sha256)

ledger() { # ledger OUTPUT STATUS
  jq -cn --arg p "$PROVIDER" --arg m "$MODEL" --arg t "$TIER" --arg h "$PROMPT_SHA" --arg o "$1" --arg s "$2" \
    '{ts: (now|todate), kind: "image", provider: $p, model: $m, tier: $t, prompt_sha256: $h, output: $o, status: $s}' \
    >> "$WS/seo/cost-ledger.jsonl"
}

save_image() { # save_image TMPFILE OUTFILE -> 0 if it is a real image
  if seo_py seo_util.py image-ok "$1"; then mv "$1" "$2"; return 0; fi
  rm -f "$1"; return 1
}

download() { # download URL OUT
  local rc=0
  http_request -L -t 120 -o "$SEO_TMP/dl" -m "$SEO_TMP/dl.meta" "$1" || rc=$?
  [ "$rc" = "0" ] || return 1
  [ "$(jq -r .status "$SEO_TMP/dl.meta")" = "200" ] || { seo_log "download failed: HTTP $(jq -r .status "$SEO_TMP/dl.meta")"; return 1; }
  save_image "$SEO_TMP/dl" "$2" || { seo_log "download was not an image (error page?)"; return 1; }
}

gen_openai() { # gen_openai OUT
  local out="$1" rc=0 resp
  if [ -n "$REFERENCE" ]; then
    http_request -X POST -a bearer:OPENAI_API_KEY -o "$SEO_TMP/resp" -m "$SEO_TMP/resp.meta" \
      -S "model=$MODEL" -S "prompt=$PROMPT" -S "size=$SIZE" -S "quality=$QUALITY" -S "n=1" \
      -F "image[]=@$REFERENCE" https://api.openai.com/v1/images/edits || rc=$?
    [ "$rc" = "0" ] || return 1
    resp=$(cat "$SEO_TMP/resp")
    [ "$(jq -r .status "$SEO_TMP/resp.meta")" -lt 400 ] 2>/dev/null || rc=22
  else
    jq -n --arg m "$MODEL" --arg p "$PROMPT" --arg s "$SIZE" --arg q "$QUALITY" \
      --arg f "$([ "$FORMAT" = "jpg" ] && echo jpeg || echo "$FORMAT")" \
      '{model: $m, prompt: $p, size: $s, quality: $q, n: 1, output_format: $f}' > "$SEO_TMP/body.json"
    resp=$(http_json POST https://api.openai.com/v1/images/generations "$SEO_TMP/body.json" bearer:OPENAI_API_KEY) || rc=$?
  fi
  if [ "$rc" != "0" ]; then
    seo_log "OpenAI error: $(printf '%s' "$resp" | jq -r '.error.message // "HTTP error"' 2>/dev/null || echo 'HTTP error')"
    return 1
  fi
  printf '%s' "$resp" > "$SEO_TMP/resp.json"
  seo_py seo_util.py b64-to-file "$SEO_TMP/resp.json" "$SEO_TMP/img" || { seo_log "OpenAI response had no image data"; return 1; }
  save_image "$SEO_TMP/img" "$out" || { seo_log "OpenAI returned data that is not an image"; return 1; }
}

gen_replicate() { # gen_replicate OUT
  local out="$1" rc=0 resp status id url attempts interval i=0 done_ok=0
  jq -n --arg p "$PROMPT" --arg r "$RATIO" --arg res "$RESOLUTION" --arg f "$FORMAT" \
    --argjson gs "$GOOGLE_SEARCH" --argjson is "$IMAGE_SEARCH" --arg ref "$REFERENCE" \
    '{input: {prompt: $p, aspect_ratio: $r, resolution: $res, output_format: $f,
              google_search: $gs, image_search: $is,
              image_input: (if $ref == "" then [] else [$ref] end)}}' > "$SEO_TMP/body.json"
  resp=$(http_json POST "https://api.replicate.com/v1/models/$MODEL/predictions" "$SEO_TMP/body.json" \
    bearer:REPLICATE_API_TOKEN "Prefer: wait") || rc=$?
  if [ "$rc" != "0" ]; then
    seo_log "Replicate error: $(printf '%s' "$resp" | jq -r '.detail // .title // .error // "HTTP error"' 2>/dev/null || echo 'HTTP error')"
    [ "$rc" = "22" ] && printf '%s' "$resp" | grep -qi 'credit\|billing\|payment' && seo_log "Add credit at https://replicate.com/account/billing"
    return 1
  fi
  status=$(printf '%s' "$resp" | jq -r '.status // "unknown"')
  id=$(printf '%s' "$resp" | jq -r '.id // ""')
  attempts="${SEO_KIT_POLL_ATTEMPTS:-30}"; interval="${SEO_KIT_POLL_INTERVAL:-3}"
  while [ "$status" = "starting" ] || [ "$status" = "processing" ]; do
    [ "$i" -ge "$attempts" ] && break
    i=$((i + 1))
    [ "$interval" != "0" ] && sleep "$interval"
    rc=0; resp=$(http_json GET "https://api.replicate.com/v1/predictions/$id" "" bearer:REPLICATE_API_TOKEN) || rc=$?
    [ "$rc" = "0" ] || { seo_log "Replicate poll failed for prediction $id"; return 1; }
    status=$(printf '%s' "$resp" | jq -r '.status // "unknown"')
    seo_log "  ... $status (poll $i/$attempts)"
  done
  case "$status" in
    succeeded) done_ok=1 ;;
    starting|processing) seo_log "Timed out after $attempts polls. Prediction $id is still running; check https://replicate.com/p/$id"; return 1 ;;
    *) seo_log "Generation $status: $(printf '%s' "$resp" | jq -r '.error // "no details"')"; return 1 ;;
  esac
  [ "$done_ok" = "1" ] || return 1
  url=$(printf '%s' "$resp" | jq -r 'if (.output|type) == "array" then .output[0] else .output end // empty')
  [ -n "$url" ] || { seo_log "Replicate succeeded but returned no output URL"; return 1; }
  download "$url" "$out"
}

FAILS=0
i=1
while [ "$i" -le "$VARIATIONS" ]; do
  if [ "$VARIATIONS" -gt 1 ]; then OUT="${OUTPUT%.*}-v$i.${OUTPUT##*.}"; else OUT="$OUTPUT"; fi
  if "gen_$PROVIDER" "$OUT"; then
    seo_log "Saved: $OUT"
    ledger "$OUT" ok
  else
    rm -f "$OUT.partial"
    FAILS=$((FAILS + 1))
    ledger "$OUT" failed
  fi
  i=$((i + 1))
done

if [ "$FAILS" -gt 0 ]; then
  seo_die "$FAILS of $VARIATIONS image(s) failed (see messages above)" 1
fi
seo_log "Done: $VARIATIONS image(s) generated."
