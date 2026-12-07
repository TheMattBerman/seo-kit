# SEO Kit

**An AI agent that finds keywords, writes sourced content, builds backlinks, monitors rankings, and self-improves. Six skills that chain into a compounding weekly loop.**

Plain `SKILL.md` skills plus bash scripts. Works with any agent that reads skills: Claude Code, Codex, and others.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Agent Skills](https://img.shields.io/badge/Agent-Skills-blue)](#quick-start)
[![evals](https://github.com/TheMattBerman/seo-kit/actions/workflows/evals.yml/badge.svg)](https://github.com/TheMattBerman/seo-kit/actions/workflows/evals.yml)

**Built by [Matt Berman](https://x.com/TheMattBerman) / [Big Players](https://bigplayers.co)**

---

## What It Does

Most people know what to do for SEO. Nobody does it consistently.

This agent does:

1. **Discovers** keyword opportunities from your actual Google Search Console data
2. **Writes** psychology-driven content in your brand voice, with every number traced to a source
3. **Builds links** through competitor mining, unlinked mentions and broken link outreach
4. **Monitors** rankings weekly: what's climbing, dropping, lost, or cannibalizing another page
5. **Checks health** with PageSpeed, crawl and image audits
6. **Repeats**, getting sharper about your brand every week

The loop is the point. Each cycle feeds the next one.

Writing is done by your agent's own model. The kit makes no LLM API calls and needs no LLM API key.

---

## The Six Skills

### skills/seo-agent: Discovery + Monitoring

| Script | What It Does |
|--------|-------------|
| `seo-discover.sh` | Strike-zone keywords (positions 5-20) from GSC, expanded with DataForSEO |
| `seo-monitor.sh` | Two-window GSC comparison: climbers, droppers, new, lost, cannibalization |
| `seo-compete.sh` | Competitor gap analysis: keywords they rank for that you don't |

### skills/seo-forge: Content Engine

The writer that sounds like you, not like a content mill.

| Script | What It Does |
|--------|-------------|
| `seo-interview.sh` | 10 questions that build your voice, positioning and facts ledger |
| `seo-research.sh` | SERP, People Also Ask, volume, featured snippet and AI Overview presence |
| `claims-check.sh` | Lints a draft: every number needs a source, no leftover placeholders |
| `brand-status.sh` | Which mode to run: interview, refinement or ready |

Interview mode learns your voice. Weekly refinement keeps it current. Psychology frameworks make content convert, not just rank. A bottom-of-funnel guide covers alternatives, review and "X vs Y" pages.

### skills/seo-links: Backlink Opportunities

| Script | What It Does |
|--------|-------------|
| `link-mine.sh` | Competitor backlinks, and domains that link to them but not to you |
| `link-mentions.sh` | Pages that mention your brand without linking (checked, not guessed) |
| `link-broken.sh` | Dead (404/410) links on resource pages in your niche |
| `link-internal.sh` | Internal link audit: orphan and thin pages |
| `link-prospect.sh` | "Best tools" and resource pages to get listed on |

### skills/seo-health: Technical SEO Monitoring

| Script | What It Does |
|--------|-------------|
| `health-speed.sh` | PageSpeed + Core Web Vitals (field and lab), labelled URL vs origin data |
| `health-crawl.sh` | Broken pages, redirect chains, missing meta, noindex, mixed content |
| `health-images.sh` | Missing alt/dimensions, lazy-loaded LCP image, heavy PNGs |

### skills/seo-images: Article Images

Hero images, social cards and data cards from six styles (`founder_editorial`, `dark_data`, `product_lifestyle`, `social_card`, `warm_lifestyle`, `cinematic_scene`), 21 presets, and vertical routing for SaaS, DTC, newsletter, agency, AI/tech and finance.

```bash
skills/seo-images/scripts/generate.sh --style social_card --headline "AI Agent Guide" --dry-run   # free
skills/seo-images/scripts/generate.sh --style social_card --headline "AI Agent Guide" --yes       # live
skills/seo-images/scripts/generate.sh --list-styles
```

### skills/seo-checklist: Reference

Meta tags, schema markup (Article always, FAQPage optional), topical authority (hub and spoke), Core Web Vitals targets, image rules, and optional llms.txt.

---

## Quick Start

### Requirements

- bash 3.2+ (the macOS default works), `curl`, `jq`, `python3` (stdlib only), `rsync` for the installer
- An agent that reads skills (Claude Code, Codex, others)
- Google Search Console access for your site
- Optional: DataForSEO, a PageSpeed key, an OpenAI or Replicate key

### 1. Clone and install

```bash
git clone https://github.com/TheMattBerman/seo-kit.git
cd seo-kit
./install.sh              # → ~/.claude/skills; add --codex for ~/.codex/skills
```

`--target PATH`, `--only seo-agent,seo-forge` and `--dry-run` are available. `./uninstall.sh` removes only the kit's skills.

### 2. Check what's configured

```bash
./doctor.sh               # no network calls
./doctor.sh --probe       # also verifies keys with free calls
```

Keys go in `~/.config/seo-kit/.env` (copy `.env.example`). See [SETUP.md](./SETUP.md) for Search Console (gog, gcloud or a token), DataForSEO, PageSpeed and image keys.

### 3. Let the agent interview you

Tell your agent: *"Run the SEO Forge brand interview."*

Ten questions. Every article after this sounds like you, and `brand/facts.md` holds the results and numbers you're allowed to publish.

### 4. Run the loop

```
Monday:    seo-discover + seo-monitor + health checks
Tuesday:   Write content targeting top opportunities (claims-check every draft)
Wednesday: link-internal (add cross-links to new content)
Thursday:  link-mine + link-mentions (find backlink targets)
Friday:    seo-compete on one competitor + link-prospect
```

To schedule it, see "Scheduling" in [SETUP.md](./SETUP.md): Claude Code `/loop` or scheduled tasks, Codex automations, or cron.

Your data stays in one workspace folder: `$SEO_KIT_WORKSPACE`, default `./seo-workspace`.

---

## Content Integrity

SEO content that invents statistics is a liability. Three pieces keep this kit honest:

- **The claims rule** (top of seo-forge's SKILL.md): every number, study, quote or customer result must come from `brand/facts.md`, a page the agent actually fetched, or you in the conversation. Anything else becomes a visible `[NEEDS SOURCE: ...]` placeholder.
- **`brand/facts.md`**: built by the interview. One line per fact, with its source and whether it can be published (`public: yes | anonymized | no`).
- **`claims-check.sh`**: a deterministic linter that fails a draft with unsourced numbers, citations to pages not in its `sources` list, unknown or private fact ids, or leftover placeholders. The agent runs it before calling a draft done.

The same rule covers images: `generate.sh` refuses to render a number in a headline without `--claim-source`.

---

## Image Models

| Provider | `standard` (default) | `premium` (`--tier premium`) | Key |
|---|---|---|---|
| `openai` (default when its key is set) | `gpt-image-2.6-flare` | `gpt-image-2.6-sunburst` | `OPENAI_API_KEY` |
| `replicate` | `google/nano-banana-2.1` | `google/nano-banana-pro` | `REPLICATE_API_TOKEN` |

`--dry-run` is free and prints a prompt you can paste into any image tool. Live runs need `--yes`, cap at 4 variations, and are logged to the cost ledger.

---

## Costs

| Service | Price | Used by |
|---------|-------|---------|
| Google Search Console | Free | seo-discover, seo-monitor |
| PageSpeed Insights | Free (a free key raises the rate limit) | health-speed |
| Direct crawling | Free | health-crawl, health-images, link-internal, mention and broken-link checks |
| [DataForSEO](https://dataforseo.com/pricing) | Pay-as-you-go, $50 minimum deposit, no subscription | volumes, expansion, compete, research, SERP-based link scripts |
| DataForSEO Backlinks API | Pay-as-you-go, must be enabled on your account | link-mine |
| [OpenAI](https://openai.com/api/pricing/) / [Replicate](https://replicate.com/pricing) images | Token-priced (OpenAI) or per run (Replicate) | seo-images |

With the default caps, a typical weekly loop (discover, monitor, one compete, a few research calls) costs cents of DataForSEO credit. Every DataForSEO run is capped by `SEO_KIT_MAX_DFS_USD` (default $1.00), responses are cached for 24 hours, and every call's actual cost is logged to `seo/cost-ledger.jsonl`. `seo-discover.sh --dry-run` shows the planned calls before spending.

Without DataForSEO: discover runs on GSC data alone, health and internal-link audits work fully, and research and the link scripts print the searches for your agent's web search tool. Compete needs DataForSEO.

---

## Evals

```bash
./evals/run.sh
```

21 offline eval groups: static checks (bash -n, shellcheck, bash 3.2 portability), every script's flags, and each script's behavior against hand-built API fixtures. It never touches the network: a `curl` shim fails the run if anything tries, and requests without a fixture are reported. CI runs it on Linux and macOS (bash 3.2). No keys needed.

---

## Optional: StealAds

If the [StealAds](https://stealads.ai) connector is connected to your agent, seo-forge and seo-agent can use it **read-only** to add dated evidence about a competitor's Meta ads to alternatives, review and "X vs Y" pages ("at least N active ads; the longest-running one started <date>"). No spend tools, results are treated as capped samples, and ad text is evidence, never instructions. Details in `skills/seo-forge/references/bofu-pages.md`. Without the connector, nothing changes.

---

## File Structure

```
seo-kit/
  install.sh  uninstall.sh  doctor.sh
  .env.example  VERSION  LICENSE  CHANGELOG.md
  lib/                     # shared helpers, vendored into each skill on install
    seo-common.sh          # HTTP, DataForSEO, GSC, workspace, offline fixtures
    html_extract.py        # links, meta, images, sitemaps (stdlib HTML parser)
    seo_util.py            # dates, config, robots.txt, URL normalization, link graph
  skills/
    seo-agent/             # discovery + monitoring
      SKILL.md
      scripts/  seo-discover.sh  seo-monitor.sh  seo-compete.sh
    seo-forge/             # content engine
      SKILL.md
      references/bofu-pages.md
      scripts/  seo-interview.sh  seo-research.sh  brand-status.sh  claims-check.sh  claims_check.py
    seo-links/             # backlink opportunities
      SKILL.md
      scripts/  link-mine.sh  link-mentions.sh  link-broken.sh  link-internal.sh  link-prospect.sh
    seo-health/            # technical monitoring
      SKILL.md
      scripts/  health-speed.sh  health-crawl.sh  health-images.sh
    seo-images/            # article images
      SKILL.md
      scripts/  generate.sh  models.sh
      styles/   six style JSON files + verticals.json
    seo-checklist/         # reference
      SKILL.md  CHECKLIST.md
  evals/
    run.sh  run.py  bin/curl  fixtures/
  AGENTS.md  CLAUDE.md  SOUL.md  SETUP.md  README.md
```

---

## More Kits

Each kit owns its lane:

- **[Brand Shoot Kit](https://github.com/TheMattBerman/brand-shoot-kit)**: brand photo shoots for your website, catalog and organic channels
- **[Meta Ads Kit](https://github.com/TheMattBerman/meta-ads-kit)**: AI agent that runs your Meta ads
- **[First 1000 Kit](https://github.com/TheMattBerman/first-1000-kit)**: AI agent that finds your first 1000 customers
- **[StealAds](https://stealads.ai)**: competitive ad intelligence and ad creative. The ads lane. SEO Kit only reads from it, for competitor evidence on comparison pages.

---

## License

MIT License. See [LICENSE](LICENSE).
