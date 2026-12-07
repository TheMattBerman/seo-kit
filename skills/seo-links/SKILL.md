---
name: seo-links
description: "Backlink opportunity finder. Mines competitor backlinks, finds pages that mention your brand without linking, finds dead links on niche resource pages, audits internal linking, and prospects resource pages. The agent finds targets; you do the outreach."
---

# SEO Links: Backlink Opportunity Finder

Content without links rarely ranks. This skill turns link building from a manual grind into a repeatable, agent-driven list of targets.

Five scripts. Each finds a different type of link opportunity. None of them sends email: the agent finds targets and drafts pitches, a human does the outreach.

---

## Requirements

- `curl`, `jq`, `python3` (stdlib only), bash 3.2+.
- `link-internal.sh` needs nothing else (it crawls your own sitemap).
- The other four use DataForSEO (`DATAFORSEO_LOGIN` / `DATAFORSEO_PASSWORD`):
  - SERP calls (mentions, broken, prospect) are about a cent each.
  - `link-mine.sh` uses the Backlinks API, which must be enabled on your DataForSEO account; it costs roughly $0.02 per request plus a fraction of a cent per row.
- Without DataForSEO, every script except link-internal prints the search queries to run by hand with your agent's web search tool and exits 0.

Crawlers honor robots.txt, wait between requests to the same host (`SEO_KIT_RATE_LIMIT_MS`, default 1000), and stop at a request cap.

---

## Scripts

Scripts live in this skill's `scripts/` folder. Each supports `--help` and `--json`.

### 1. `link-mine.sh`: Competitor Backlink Mining

```bash
scripts/link-mine.sh <competitor-domain> [--limit 50] [--min-rank 100] [--domain your-domain.com] [--json]
```

- Pulls the competitor's dofollow backlinks via the DataForSEO Backlinks API.
- Filters by `--min-rank`, on DataForSEO's own 0-1000 domain rank scale (`dfs_rank`). This is not Ahrefs DR.
- With `--domain`, makes one more call and lists `referring_domains_not_yours`: domains that link to the competitor but not to you. These are your best targets.
- On an API error (for example, Backlinks not enabled on your plan) it prints the reason, the manual search queries, and exits 2.

### 2. `link-mentions.sh`: Unlinked Brand Mentions

```bash
scripts/link-mentions.sh <brand-name> <your-domain> [--depth 30] [--max-pages 20] [--json]
```

- Searches Google (DataForSEO SERP) for your brand, excluding your own site.
- Fetches each result page and checks whether it actually links to your domain.
- Outputs only the **unlinked** pages. Pages that couldn't be fetched are listed separately as `unverified`.

Outreach template:
"Hey, noticed you mentioned [brand] in [article]. Thanks for the shoutout! Would you mind adding a link so your readers can find us? Here's the URL: [link]"

These are usually the easiest links to get, because the author already knows you.

### 3. `link-broken.sh`: Broken Link Building

```bash
scripts/link-broken.sh <niche-keyword> [--limit 10] [--links-per-page 20] [--max-requests 200] [--json]
```

- Finds resource pages for your niche keyword.
- Checks their outbound links.
- Only HTTP 404 and 410 count as **dead**. Timeouts, 403, 429 and 5xx go to `unverified`: check those by hand before pitching.
- `--max-requests` is a hard cap on requests to third-party sites.

Then match each dead link to content you have (or should write) and pitch the replacement. You're doing the site owner a favor, so the ask is natural.

### 4. `link-internal.sh`: Internal Link Audit

```bash
scripts/link-internal.sh <your-domain> [--sitemap URL] [--max-pages 50] [--max-sitemaps 10] [--keep-query] [--json]
```

- Reads your sitemap (sitemap indexes are followed) and crawls up to `--max-pages` pages.
- Normalizes URLs (scheme, host case, trailing slash, fragments, query strings unless `--keep-query`) and resolves relative links.
- Reports **orphans** (no internal links from any other crawled page) and **thin** pages (1-2 inbound links). Self-links don't count.
- A page can only get credit for links from pages that were crawled, so raise `--max-pages` on big sites.

The agent then suggests specific links: "Add a link from [Page A] to [Page B] with anchor text [keyword]".

**Run this every time you publish.** Check which existing pages should link to the new piece, and which pages the new piece should link to.

### 5. `link-prospect.sh`: Resource Page Prospecting

```bash
scripts/link-prospect.sh <niche-keyword> [--limit 20] [--json]
```

- Runs 5 SERP queries: best tools, resources list, top software, alternatives, ultimate guide.
- Outputs the ranking pages (query, rank, title, URL, domain), deduplicated.

The agent then opens the promising ones, checks whether you're already listed, and drafts a pitch.

---

## Weekly Link Building Workflow

```
Monday:    link-internal.sh  → Fix orphan pages, add cross-links
Tuesday:   link-mine.sh      → Pull competitor backlinks, find targets
Wednesday: link-mentions.sh  → Find unlinked mentions, send quick emails
Thursday:  link-broken.sh    → Find broken links, pitch replacements
Friday:    link-prospect.sh  → Find resource pages, submit listings
```

The agent handles discovery and drafts. You (or your team) handle outreach.

---

## How This Connects to the Loop

The SEO Agent discovers keywords and monitors rankings. SEO Forge writes the content. SEO Links gets that content linked to.

The loop becomes: Discover → Write → Link → Monitor → Repeat.
