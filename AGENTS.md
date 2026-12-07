# AGENTS.md - SEO Kit

Instructions for any agent (Claude Code, Codex, others) working with this kit, either running the skills or changing the code.

## Skills

### skills/seo-agent: Discovery + Monitoring
**Purpose:** Keyword discovery, ranking monitoring, competitor gap analysis
**Scripts:** seo-discover.sh, seo-monitor.sh, seo-compete.sh
**Data Sources:** Google Search Console (free), DataForSEO (pay-as-you-go, capped per run)
**Schedule:** Weekly (Monday discover + monitor, Friday compete)

### skills/seo-forge: Content Engine
**Purpose:** Brand-voice content with psychology frameworks and a claims rule
**Scripts:** brand-status.sh, seo-interview.sh, seo-research.sh, claims-check.sh
**Modes:** Interview (new brands), Refinement (weekly), Fast (no brand context)
**Output:** Draft articles in markdown with frontmatter (`status: draft`, `sources`)

### skills/seo-links: Backlink Opportunities
**Purpose:** Competitor backlink mining, unlinked mentions, broken link building, internal link audit, resource page prospecting
**Scripts:** link-mine.sh, link-mentions.sh, link-broken.sh, link-internal.sh, link-prospect.sh
**Data Sources:** DataForSEO SERP and Backlinks APIs (optional), web search fallback, direct crawl
**Schedule:** Weekly (one script per day, Mon-Fri)

### skills/seo-health: Technical SEO Monitoring
**Purpose:** PageSpeed audits, Core Web Vitals, crawl health, image optimization
**Scripts:** health-speed.sh, health-crawl.sh, health-images.sh
**Data Sources:** Google PageSpeed Insights API (free), direct crawl
**Schedule:** Weekly (Monday morning)

### skills/seo-images: Article Images
**Purpose:** Hero images, social cards, data cards from six visual styles
**Scripts:** generate.sh, models.sh
**Data Sources:** OpenAI or Replicate (paid; `--dry-run` is free, live runs need `--yes`)

### skills/seo-checklist: Reference
**Purpose:** Technical SEO reference (meta tags, schema, topical authority, optional llms.txt)
**Type:** Reference document, not executable
**Usage:** Agent consults this when publishing or auditing pages

## The Complete Loop

```
1. ./doctor.sh          → What's configured and what's missing (--probe verifies keys, free)
2. seo-interview.sh     → Build brand voice + facts.md (first run)
3. health-speed.sh      → Check site performance baseline
4. health-crawl.sh      → Fix technical issues first
5. seo-discover.sh      → Find keyword opportunities
6. seo-forge SKILL      → Write content targeting top opportunities,
   claims-check.sh        then claims-check every draft before calling it done
7. link-internal.sh     → Add internal links to new + existing content
8. seo-monitor.sh       → Track what ranked, find strike zone pushes and cannibalization
9. link-mine.sh         → Find backlink opportunities
10. link-mentions.sh    → Find unlinked brand mentions
11. seo-compete.sh      → Competitor gap analysis
12. Repeat 5-11 weekly
```

## Data Files

Everything lives in the workspace: `$SEO_KIT_WORKSPACE`, default `./seo-workspace`.

| File | Written by | Purpose |
|------|-----------|---------|
| `brand/voice-profile.md` | interview | Brand voice |
| `brand/audience.md` | interview | Target audience profile |
| `brand/positioning.md` | interview | Competitive positioning |
| `brand/competitors.md` | interview | Competitors |
| `brand/facts.md` | interview, agent | Publishable facts with sources (the only source for numbers besides fetched pages and the user) |
| `brand/learnings.md` | agent | What worked, refinement dates |
| `brand/keyword-plan.md` | agent | Active keyword targets |
| `seo/config.yaml` | you (optional) | site, competitors, country, location_code, language_code |
| `seo/opportunities.json` | seo-discover.sh | Prioritized keyword list |
| `seo/competitor-gaps.json` | seo-compete.sh | Keywords competitors have, you don't |
| `seo/snapshots/<site>-<date>.json` | seo-monitor.sh | Ranking snapshots |
| `seo/health/speed-<date>-<strategy>.json` | health-speed.sh | PageSpeed snapshots |
| `seo/health/crawl-<date>.json` | health-crawl.sh | Crawl health snapshots |
| `seo/health/images-<date>.json` | health-images.sh | Image audit results |
| `seo/cost-ledger.jsonl` | DataForSEO calls, generate.sh | Spend per call |
| `seo/cache/` | shared lib | 24h DataForSEO response cache |
| `content/<slug>.md` | seo-forge | Drafts |

## Rules for agents running the kit

- Drafts only. Never publish or post anything.
- Follow the seo-forge claims rule: no invented numbers, studies, quotes, client results or URLs.
- Paid calls: DataForSEO is capped per run (`SEO_KIT_MAX_DFS_USD`). Image generation needs the user's confirmation before `--yes`.
- StealAds (optional connector): read-only lookups only, as described in seo-forge `references/bofu-pages.md`.

## Rules for agents changing the code

- Runtime is bash 3.2+ with curl, jq and `python3 -I` (stdlib only). No `declare -A`, `mapfile` or `grep -P`.
- Every HTTP call goes through `lib/seo-common.sh` (`http_request`, `http_json`, `dfs_post`, `gsc_query`) so the offline fixtures can serve it. No direct curl in skill scripts.
- Every script supports `--help` and `--json`, rejects unknown flags, writes data to stdout and logs to stderr, and exits non-zero on failure.
- Run `./evals/run.sh` before committing. It is offline and free; CI runs it on Linux and macOS.
