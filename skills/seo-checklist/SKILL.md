---
name: seo-checklist
description: "SEO technical checklist and publishing reference. Meta tags, schema markup, topical authority, internal linking rules, Core Web Vitals targets, image optimization, and optional llms.txt. The agent uses this when publishing content. You can use it to audit existing pages."
---

# SEO Checklist: Technical Publishing Reference

Every piece of content needs the basics done right. This checklist is what the SEO Agent references when publishing, and what you can use to audit any existing page.

Not a skill with scripts. A reference document with the technical details to get right before hitting publish.

---

## Requirements

None. This skill is a reference document; it needs no tools or keys.

---

## What's Covered

See [CHECKLIST.md](./CHECKLIST.md) for the full reference:

- **Meta Tags**: title, description, Open Graph, Twitter Cards. Character limits, formatting rules, examples.
- **Schema Markup**: JSON-LD templates for Article (always), FAQPage (optional), HowTo and Organization. Copy-paste ready.
- **Topical Authority**: hub and spoke model, internal linking rules, topical map planning.
- **Technical Basics**: sitemap, robots.txt, canonical URLs, Core Web Vitals targets.
- **Image Optimization**: compression, formats, alt text, lazy loading, layout shift prevention.
- **URL Structure**: short, descriptive, keyword-rich, no dates.
- **llms.txt (optional)**: cheap to add, but adoption by AI crawlers is unproven. Do it after the basics.

---

## How the Agent Uses This

When SEO Forge generates content, it references this checklist to:

1. Generate proper meta tags within character limits
2. Build JSON-LD schema markup (Article always; FAQPage when the page has a real Q&A section)
3. Structure internal links following hub-and-spoke rules
4. Ensure images have alt text and proper dimensions
5. Create clean, keyword-rich URLs

When SEO Health runs audits, it checks pages against the technical parts of these standards.

---

## How You Use This

Run through the checklist before publishing any page. Or use it to audit existing content:

1. Open CHECKLIST.md
2. Check each section against your page
3. Fix what's missing
4. Publish with confidence

The checklist is the floor, not the ceiling. Every item here is table stakes. The content itself is what wins.
