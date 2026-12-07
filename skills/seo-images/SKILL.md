---
name: seo-images
description: "Generate article images (hero, social share card, data card, portrait, product shot) from six locked-in visual styles with structured prompts. OpenAI gpt-image-2.6 or Replicate Nano Banana. Dry-run is free; live spend needs explicit confirmation."
argument-hint: '/seo-images "AI agent guide" --style social_card --ratio 16:9'
allowed-tools: Bash, Read, Write, WebFetch
---

# SEO Images: Article Images Without Stock Photo Slop

Generate publication-quality images for blog posts, newsletters and social media using structured style prompts.

**No stock photo slop. No generic AI art. Images that match the quality of your writing.**

## Requirements

- `curl`, `jq`, `python3` (stdlib only), bash 3.2+.
- One image provider key for live generation:
  - `OPENAI_API_KEY` (default provider when set), or
  - `REPLICATE_API_TOKEN`.
- No key? `--dry-run` prints the full prompt for free. Paste it into any image tool.

Put keys in `~/.config/seo-kit/.env` or `./.env` (see `.env.example` in the kit). Run `./doctor.sh` to check.

## Quick Start

```bash
# Social share card
/seo-images "AI agent guide" --style social_card --ratio 16:9

# Founder portrait
/seo-images "founder working late" --style founder_editorial --preset office_morning --ratio 4:5

# Product shot
/seo-images "premium leather wallet on marble" --style product_lifestyle --ratio 1:1

# Data card: the number must come from brand/facts.md
/seo-images "Linear case study" --style dark_data --headline "<YOUR METRIC>" --claim-source <fact-id>
```

## Image Models

| Provider | `standard` (default) | `premium` (`--tier premium`) | Key |
|---|---|---|---|
| `openai` (default when `OPENAI_API_KEY` is set) | `gpt-image-2.6-flare` | `gpt-image-2.6-sunburst` | `OPENAI_API_KEY` |
| `replicate` (default when only `REPLICATE_API_TOKEN` is set) | `google/nano-banana-2.1` | `google/nano-banana-pro` | `REPLICATE_API_TOKEN` |

- Provider order: `--provider`, then `SEO_KIT_IMAGE_PROVIDER`, then OpenAI if its key is set, then Replicate.
- `--model <id>` overrides the tier.
- The table lives in `scripts/models.sh` (`scripts/models.sh --json` prints it).
- Pricing: OpenAI image models are token-priced and Replicate bills per run, so prices change. Check https://openai.com/api/pricing/ and https://replicate.com/pricing.
- The `google/nano-banana-pro` slug is the expected Replicate name; confirm it on replicate.com before the first premium run, or pass `--model`.

## Spend and Safety Rules

- `--dry-run` never calls an API and costs nothing.
- A live run prints what it's about to generate (provider, model, tier, count) and needs `--yes` (or an interactive `y`). Non-interactive runs without `--yes` refuse and exit 3.
- `--variations` is capped at 4.
- Defaults are the cheaper settings: OpenAI `--quality medium`, Replicate `--resolution 1K`.
- The script exits non-zero if any requested image wasn't saved, and never leaves a half-written file.
- Every live result (provider, model, tier, prompt hash, output path, status) is appended to `seo/cost-ledger.jsonl` in the workspace.
- **Numbers in rendered text need a source.** If `--headline` or `--subtext` contains a digit, pass `--claim-source <facts.md id or URL>`, or the script refuses. Use `--unsourced-ok` only for text that isn't a factual claim (a year in a title, a version number).

## How It Works

1. **You provide:** article context, a style and optional preset.
2. **The script builds:** a structured prompt from the style JSON (camera, lighting, color, negative prompts).
3. **The script flattens:** it into a text prompt for the model.
4. **The script calls:** OpenAI (`/v1/images/generations`, or `/v1/images/edits` with a `--reference` file) or Replicate (create, then poll the prediction).
5. **You get:** 1-4 variations at the aspect ratio you asked for.

## The 6 Visual Styles

Full definitions are in `styles/`. Each style has a JSON schema, presets, negative prompts and vertical targeting. `scripts/generate.sh --list-styles` prints them all.

### 1. `founder_editorial`: Cinematic People Photography
Editorial portraits. Real people in real environments, magazine lighting and composition.

**Best for:** about pages, founder stories, team pages, interview headers, author images
**Presets:** `conference_speaker`, `office_morning`, `rooftop_golden`, `street_candid`

### 2. `dark_data`: Data Visualization Cards
Dark glass dashboard cards with bold stats and legible typography.

**Best for:** stat callouts, performance reports, case study headers. Every number on the card must trace to `brand/facts.md` or a fetched source.
**Presets:** `performance_card`, `revenue_card`, `savings_card`, `time_saved_card`

### 3. `product_lifestyle`: Editorial Product Photography
Product shots in lifestyle contexts. The product is the hero; the environment tells the story.

**Best for:** product launches, comparison posts, e-commerce features
**Presets:** `lifestyle_kitchen`, `minimal_marble`, `moody_dark`

### 4. `social_card`: Scroll-Stopping Typography
Text-forward cards for OG images, X/LinkedIn posts and newsletter headers. Bold type, high contrast, readable at thumbnail size.

**Best for:** blog share images, social post images, chapter headers
**Presets:** `dark_bold`, `gradient_purple`, `neon_accent`, `warm_editorial`

### 5. `warm_lifestyle`: Bright Editorial Spaces
Warm lifestyle photography. Natural light, earth tones, film-stock look.

**Best for:** wellness, real estate, creator economy, coaching, course promos
**Presets:** `cozy_workspace`, `kitchen_gathering`, `morning_yoga`

### 6. `cinematic_scene`: Movie-Still Narratives
Film-quality scenes with dramatic lighting and deliberate composition.

**Best for:** long-form editorial, feature stories, newsletter covers
**Presets:** `deal_room`, `late_night_office`, `morning_strategy`

## Prompt Architecture

Every style uses this structured JSON format:

```json
{
  "prompt": "the flattened text prompt sent to the model",
  "style_id": "which style template was used",
  "subject": { ... },
  "environment": { ... },
  "camera": {
    "camera_model": "specific camera body (e.g. Leica M11)",
    "lens_focal_length_mm": 50,
    "aperture": "f/1.4",
    "shot_type": "medium_close_up",
    "perspective": "eye_level",
    "depth_of_field": "shallow"
  },
  "lighting": {
    "key_light": "direction, quality, falloff description",
    "fill_light": "source and intensity",
    "rim_light": "position and effect",
    "color_temperature": "warm | neutral | cool | mixed"
  },
  "color_and_style": {
    "palette": ["#hex1", "#hex2", "#hex3"],
    "grade": "specific color grading description",
    "grain": "film grain type and intensity",
    "overall_style": "cultural reference (e.g. 'A24 meets Acne Studios')"
  },
  "output_settings": {
    "aspect_ratio": "16:9",
    "format": "png"
  },
  "negative_prompt": ["array of specific things to avoid"]
}
```

Generic prompts produce generic images. Naming the camera, aperture, film stock, lighting and color grade gives the model the detail it needs.

## Generating Images

### Via the script

```bash
# Always start with a free dry run
scripts/generate.sh --style social_card --headline "The Agent That Never Sleeps" --dry-run

# Data card: the number is backed by a facts.md entry
scripts/generate.sh \
  --style dark_data \
  --context "Case study: how a SaaS team cut onboarding time" \
  --headline "<YOUR METRIC>" \
  --claim-source onboarding-time-2026 \
  --ratio 16:9 \
  --output ./content/images/case-study-hero.png \
  --yes

# Portrait with a preset
scripts/generate.sh \
  --style founder_editorial \
  --preset office_morning \
  --context "Newsletter author headshot" \
  --ratio 4:5 \
  --output ./content/images/author.png \
  --yes

# Premium tier on Replicate
scripts/generate.sh --provider replicate --tier premium \
  --style social_card --headline "AI Agent Guide" --resolution 2K --yes
```

Run `scripts/generate.sh --help` for every option (`--ratio`, `--format`, `--quality`, `--resolution`, `--reference`, `--search`, `--image-search`).

### Via the agent (Claude Code, Codex, any SKILL.md agent)

```
/seo-images for my article "AI Agent Guide": I need a hero image and a social share card
```

The agent:
1. Reads the article.
2. Picks a style for the hero and `social_card` for the share image.
3. Runs `--dry-run` first and shows you the prompts and settings.
4. Generates with `--yes` only after you confirm the spend.
5. Saves both images where you asked.

## Reference Images

For a consistent look across a series, pass a reference:
- OpenAI: `--reference ./path/to/local-image.png` (sent to `/v1/images/edits`).
- Replicate: `--reference https://url-to-image.png` (sent as `image_input`; up to 14 on Nano Banana).

## Prompt Flattening

The structured JSON is for consistency. The model receives a flattened text version; `scripts/generate.sh` does this for you:

```
{
  "subject": {"age": 32, "pose": "leaning on railing"},
  "camera": {"camera_model": "Leica M11", "aperture": "f/1.4"},
  "lighting": {"key_light": "warm sunset from camera-left"}
}

→ "hyper-realistic portrait of a 32-year-old man leaning casually on
   a railing, warm sunset light from camera-left with soft falloff,
   shot on Leica M11 at f/1.4, shallow depth of field..."
```

## Tips

1. **Camera specificity matters.** "Shot on Leica M11 at f/1.4" gives very different results from "professional photography".
2. **Name the color grade.** "Cinematic teal and orange" or "desaturated Portra 400 emulation" gives the model a clear reference.
3. **Negative prompts prevent common failures.** Include "no warped hands" for people and "no illegible text" for typography.
4. **Use reference images** to keep a content series consistent.
5. **Quote the text you want rendered** (`"GROWTH PLAYS"`) and name the type style ("bold white sans-serif").
6. **Don't over-prompt.** Past a few hundred words the model loses focus. Keep the flattened prompt tight.
