---
name: seo-health
description: "Technical SEO checks. PageSpeed and Core Web Vitals (lab and field data), crawl health (broken pages, redirect chains, missing meta, noindex, mixed content), and image audits. Saves dated snapshots so regressions show up week over week."
---

# SEO Health: Technical SEO Monitoring

Rankings don't just depend on content and links. If your site is slow, broken, or has technical issues, Google will rank your competitors instead. This skill catches problems before they cost you traffic.

Three scripts. Run weekly.

---

## Requirements

- `curl`, `jq`, `python3` (stdlib only), bash 3.2+. No paid APIs.
- `PAGESPEED_API_KEY` is optional but recommended: anonymous PageSpeed quota is small, and a 429 means "add a free key" (see SETUP.md).
- The crawl scripts honor robots.txt and wait between requests to the same host (`SEO_KIT_RATE_LIMIT_MS`, default 1000).

Snapshots go to `seo/health/` in the workspace (`$SEO_KIT_WORKSPACE`, default `./seo-workspace`).

---

## Scripts

### 1. `health-speed.sh`: PageSpeed + Core Web Vitals

Uses Google's PageSpeed Insights API (free).

```bash
scripts/health-speed.sh <url> [--mobile | --desktop | --both] [--json]   # default: both
```

**Field data (real users, Chrome UX Report):** LCP, INP, CLS and the overall category. When the URL has too little traffic, Google returns data for the whole origin instead; the output says which (`field_data_scope: url | origin | none`).

**Lab data (Lighthouse):** performance, SEO and accessibility scores (0-100), FCP, Speed Index, TTFB, and the top opportunities with estimated savings.

If the API returns an error (for example 429 rate limit), the script exits non-zero and writes **no** snapshot, so a failed run never looks like a score of 0.

### 2. `health-crawl.sh`: Crawl Health Audit

```bash
scripts/health-crawl.sh <domain> [--sitemap URL] [--limit 50] [--json]
```

Reads the sitemap (indexes are followed) and checks up to `--limit` pages for:
- **Broken pages** (4xx/5xx)
- **Redirect chains** (2+ hops) and sitemap URLs that redirect
- **Missing title, meta description or canonical** (parsed properly, whatever the attribute order)
- **noindex** (meta robots or `X-Robots-Tag` header)
- **Duplicate titles** across pages
- **Mixed content** (http:// resources on https pages)
- **robots.txt**: reachable, and whether it lists your sitemap

Prints the number of pages actually checked. For orphan pages and internal links, use `link-internal.sh` in seo-links.

### 3. `health-images.sh`: Image Optimization Audit

```bash
scripts/health-images.sh <domain> [--pages 10] [--sitemap URL] [--min-bytes 102400] [--json]
```

Rules:
- **Missing alt** is flagged (`alt=""` is fine for decorative images).
- **Missing width/height** is flagged: layout shift (CLS) risk.
- **`loading="lazy"` on the first image** is an error: it is probably the LCP image, and lazy-loading it delays the largest paint.
- **Images after the first two without `loading="lazy"`** get a suggestion.
- **PNG/BMP/TIFF above `--min-bytes`** (checked with a HEAD request) get "consider WebP/AVIF". Small logos and icons are fine as PNG.

Pages with no images report `image_count: 0`.

---

## Weekly Health Check Workflow

```
Monday:  health-speed.sh            → Check Core Web Vitals (mobile + desktop)
         health-crawl.sh            → Find broken links and tech issues
         health-images.sh           → Flag image optimization opportunities
```

Run all three in one go. The agent reads the output, prioritizes fixes, and adds them to your task list. To schedule it, see "Scheduling" in SETUP.md.

---

## Snapshots and Trending

Each script saves a snapshot to `seo/health/` in the workspace:
- `speed-YYYY-MM-DD-<mobile|desktop>.json`: PageSpeed scores over time
- `crawl-YYYY-MM-DD.json`: issue counts over time
- `images-YYYY-MM-DD.json`: image audit results

The agent compares to previous snapshots and flags:
- "LCP got 400ms worse since last week"
- "3 new broken links appeared"
- "You added 12 images without alt text this month"

Trending data is how you catch regressions early.

---

## Thresholds

| Metric | Good | Needs Work | Poor |
|--------|------|-----------|------|
| LCP | < 2.5s | 2.5-4.0s | > 4.0s |
| INP | < 200ms | 200-500ms | > 500ms |
| CLS | < 0.1 | 0.1-0.25 | > 0.25 |
| FCP | < 1.8s | 1.8-3.0s | > 3.0s |
| TTFB | < 800ms | 800-1800ms | > 1800ms |
| Performance Score | 90+ | 50-89 | < 50 |

---

## How This Connects to the Loop

SEO Agent finds keywords. SEO Forge writes content. SEO Links gets backlinks. SEO Health makes sure the technical foundation doesn't undermine all that work.

A page with great content and strong backlinks can still underperform if it is slow, blocked by a stray noindex, or full of broken links. This skill is the foundation everything else sits on.
