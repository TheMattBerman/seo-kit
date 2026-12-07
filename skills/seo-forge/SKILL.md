---
name: seo-forge
description: "SEO content engine. Learns your brand through an interview (including a facts ledger of what you can publish), then writes content that ranks and converts using Puppet Strings, Scroll Traps and Care To Click. Every number traces to a source; a claims linter blocks invented stats. DataForSEO optional."
---

# SEO Forge

Most SEO content is dead on arrival. It ranks for 60 days, gets killed by an AI Overview update, and leaves you with nothing. No authority. No trust. No brand.

SEO Forge is built differently.

It starts by learning who you are. Then it creates content that could only come from you: anchored in your experience, shaped by your voice, structured with psychology frameworks that make people actually read, believe, and act.

Google's AI Overview can summarize any generic article. It can't summarize your story, your client results, or your contrarian take. That's the moat. That's what this builds.

**What makes this different from every other SEO skill:**
- The agent learns your brand before it writes a word
- Every article gets scored against the "Only I Can Write This" test
- Psychology frameworks (Puppet Strings, Scroll Traps, Care To Click) are baked into every section
- Anti-AI-Overview checkpoints throughout the drafting process
- DataForSEO integration for live SERP data (falls back to web search if not configured)
- Voice rules that produce content sounding like a smart human, not a content mill
- A claims rule and linter (`claims-check.sh`), so the specificity comes from real sources instead of invented stats

---

## Claims rule (non-negotiable)

Read this before anything else in this skill. It overrides every example below.

1. **Every number, percentage, dollar figure, date-bound fact, study, survey, quote or customer result in a draft must trace to one of three sources:**
   - (a) `brand/facts.md` in the workspace, cited as `[^fact-id]`;
   - (b) a page the agent actually fetched this session (a `scripts/seo-research.sh` result or your web fetch), cited inline as a link and listed in the draft's frontmatter `sources`;
   - (c) the user, in this conversation (then add it to `facts.md`).
2. **Anything else becomes a placeholder**: `[NEEDS SOURCE: what's missing]` or `[EXPERIENCE ANCHOR: the story to add]`. Placeholders are visible to the user and block publishing until filled.
3. **Never invent** studies, survey sizes, client names, results, quotes or URLs. Not even "for illustration".
4. **Facts marked `public: no` in facts.md stay out of drafts.** `public: anonymized` means no client names.
5. **Third-party quotes** are exact text with a link to where you read them.
6. **Opinions can be stated without hedging. Facts carry their source.** In YMYL topics (health, finance, legal), keep the qualifiers a careful expert would keep, even if they contain "might".
7. **Before calling a draft done, run** `scripts/claims-check.sh <draft.md> --facts <workspace>/brand/facts.md`. Fix every error, or leave it as an explicit placeholder the user has seen.

The examples in this skill show the *shape* of good writing. Their numbers are made up to show the shape; yours must come from the three sources above.

---

## Requirements

- `curl`, `jq`, `python3` (stdlib only), bash 3.2+.
- Optional: `DATAFORSEO_LOGIN` / `DATAFORSEO_PASSWORD` for live SERP, People Also Ask, volume and related keywords (`scripts/seo-research.sh`, a few cents per keyword). Without them, research uses your agent's web search tool.
- Brand files live in `brand/` in the workspace (`$SEO_KIT_WORKSPACE`, default `./seo-workspace`). Drafts go to `content/`.
- Optional: the `seo-images` skill (installed next to this one) for article images.

---

## Three Operating Modes

Before writing a single word, SEO Forge checks your brand context. The mode it chooses shapes everything.

---

### Mode A: First Run Interview

**Triggers when:** No `brand/` directory exists in the workspace, or `voice-profile.md` is empty.

The agent runs a 10-question brand interview (`scripts/seo-interview.sh` prints it). This is the differentiator. Other SEO skills assume you're generic. SEO Forge assumes you're not.

**The interview questions:**

1. What do you sell? What's the product or service, specifically?
2. Who buys it? Describe your best customer in one paragraph.
3. What do they struggle with before they find you? What's the pain they can actually feel?
4. What makes you different from competitors? Be specific. Not "we're better". What's the actual difference?
5. What's your voice like? Pick one: Direct & blunt / Warm & approachable / Technical & precise / Playful & irreverent / Academic & authoritative
6. Share a sentence or two you've actually written: an email, post, text. Something that sounds like you.
7. What 3 topics could you write about better than anyone else because of real experience you've had?
8. Name 2-3 competitors you respect (or hate).
9. List results, numbers or client stories we're allowed to publish, with the source and whether the client can be named.
10. Anything we must never claim?

**After the interview, the agent auto-generates:**
- `brand/voice-profile.md`
- `brand/audience.md`
- `brand/positioning.md`
- `brand/competitors.md`
- `brand/facts.md`: the facts ledger, one line per publishable fact:

```
- [fact-id] <claim> | source: <url, internal doc, or owner-stated YYYY-MM-DD> | public: yes|anonymized|no
```

Answers to question 10 go at the top of facts.md under `## Never claim`.

The agent shows what was generated, asks if anything's off, then saves. Then proceeds to content creation.

**Why this matters:** Every article after this will carry your brand DNA. The content compounds. A year from now you'll have a library of content that sounds like you, not a content farm.

---

### Mode B: Weekly Refinement

**Triggers when:** Brand context exists AND it's been 7+ days since last refinement (tracked in `brand/learnings.md`).

The agent runs a quick check-in before writing:

> "Quick brand check-in before we write. Takes 2 minutes:"
> - What content performed well recently?
> - Any new products, features, or offers?
> - Questions customers keep asking you?
> - Anything that changed about your audience or positioning?
> - Any new results or numbers we can publish? (They go into facts.md with a source.)

The agent updates brand files, logs the refinement date, and proceeds.

**User can always say "skip".** Content creation never blocks on refinement. The check-in is a prompt, not a gate.

**Why this matters:** Brand context that doesn't update becomes stale. The weekly refinement is what makes SEO Forge compound. The longer you use it, the sharper it gets.

---

### Mode C: Fast Mode (No Interview)

**Triggers when:** User explicitly skips the interview, or just wants content fast with no brand setup.

The agent uses sensible defaults:
- Voice: Direct, conversational, specific. Sounds like a smart friend who knows the topic.
- No brand-specific angles (general authority positioning)
- All psychology frameworks still apply
- Full SERP research still runs
- The claims rule still applies. With no facts.md, every specific result is a placeholder.

At the end, the agent notes:

> "This would hit harder with your brand voice loaded. Run `/seo-forge interview` anytime to set that up."

---

## The Psychology Frameworks

Every article runs through all three. This isn't optional. The frameworks are what make the content convert, not just rank.

---

### Puppet Strings (Why People Care)

Every article targets one primary human drive. This shapes the hook, the framing, the examples, and the CTA.

| Drive | What It Promises |
|-------|-----------------|
| Wealth | Financial freedom, income, options, security |
| Health | Physical wellness, mental health, longevity |
| Status/Access | Recognition, power, exclusive circles |
| Escape | Relief from the grind, pain, boredom |
| Romance | Connection, attraction, belonging |

Fear is NOT a drive. It's an amplifier. "You're losing wealth" hits harder than "gain wealth."

**Before outlining, the agent declares:**

> "Primary drive: Wealth. Fear amplification: Yes, framed as 'your competitors are already doing this.' Here's why this shapes the article..."

This isn't ceremony. It's the decision that makes everything downstream sharper.

**Bad:** An article about "how to increase revenue" that never commits to a primary drive. It mentions money, success, freedom, and stress all at once. The reader feels nothing.

**Good:** An article that commits to Wealth + fear amplification. Every section reinforces a specific financial outcome. The intro costs them something if they don't keep reading.

---

### Scroll Traps (The First 300 Words)

The intro must use at least 2-3 of these techniques. The first 300 words are everything. If they don't stay, the ranking is worthless.

**1. Term Branding**
Name the concept. Give it a proper noun. Named ideas spread.
- Bad: "There's a way to structure your content so it ranks better."
- Good: "The Content Moat strategy has one rule: publish what AI can't summarize."

**2. Embedded Truths**
For opinions and recommendations, remove hedge words. Replace "if" with "when", "maybe" with "the reason why." Facts don't get this treatment: a fact is certain only as far as its source is.
- Bad: "If you use this approach, you might see better results."
- Good: "When you use this approach, here's what actually changes."

**3. Thought Narration**
Say what the reader is thinking right now. Instant trust.
- Bad: Opening paragraph about the topic's history.
- Good: "You're probably wondering if SEO is even worth it in 2026. Fair question."

**4. Pattern Interrupt**
Break the expected flow. Short sentence. Then longer ones. Question left hanging.
- Bad: Paragraph after paragraph of equal-length sentences.
- Good: "Three years. That's how long it took one client to rank for a term their competitors owned." (Only if that's a real story from the interview or facts.md.)

**5. Specificity**
Specific beats vague, **when the specific comes from a source**. If you don't have one, stay qualitative or leave a placeholder.
- Bad: "Many companies have seen results using this strategy."
- Bad (invented): any count, percentage or timeframe that isn't in facts.md, a fetched source, or the user's own words.
- Good: "In the 14 accounts we audited last quarter, 9 had fewer than three internal links pointing at their top pages.[^audit-2026q3]" (the numbers and the footnote come from a facts.md entry)
- Good with no data yet: "Most of the sites we audit have the same gap [NEEDS SOURCE: count from your audit sheet]."

**6. Tribal Signaling**
"If you've ever X, this is for you."
- Bad: Generic opener that could apply to anyone.
- Good: "If you've paid for content that ranked for a few weeks and then disappeared, this is for you."

---

### Care To Click (Persuasion Arc)

Every article follows this emotional progression. Map each section to a stage before drafting.

| Stage | Goal | What It Does |
|-------|------|-------------|
| **Care** | Make them feel the problem | Intro. Twist the knife. Make the cost of ignoring this real. |
| **Believe** | Make them trust you | Sourced data, real results from facts.md, your real experience. |
| **See** | Make them see the path | Examples, case studies, numbered systems. |
| **Want** | Make them want the outcome | Benefits made personal. "Here's what your life looks like after." |
| **Stay** | Make them keep reading | Loop openers. "But here's where it gets interesting." |
| **Click** | Make them act | Native CTA. Closes the loop opened in the intro. |

Short articles cover Care, Believe, and Click. Long-form articles run all six.

**The mapping is shown before drafting:**

> "Care → Click Arc:
> - Care: Open with the cost of bad SEO content (a sourced figure, or keep it qualitative).
> - Believe: A client result from facts.md: timeframe, position, exact keyword.
> - See: The 8-phase process with real examples for each.
> - Want: What their content library looks like 12 months from now.
> - Stay: Loop openers at sections 3, 5, and 7.
> - Click: Free content audit CTA that ties back to the intro."

---

## The "Only I Can Write This" Test

This replaces every generic quality checklist.

**The question:** "What sentence in this article could ONLY come from someone with real experience? If there isn't one, the article will lose to the next person who has one."

Every article must have at least 3 experience anchors: specific stories, numbers, or insights that couldn't be synthesized from other articles on the internet.

**If the brand interview revealed experience areas:** Use them. Pull specifics from the interview answers and facts.md, never from imagination. If a story needs a detail you don't have, leave `[EXPERIENCE ANCHOR: ...]` for the user.

**If no brand context exists:** Flag it:

> "This article needs your personal touch in sections 2 and 5. Here are prompts to help you add your experience:
> - Section 2: What's the worst-performing piece of content you've ever published? What happened?
> - Section 5: What result surprised you most using this approach with a real client or project?"

**Bad experience anchor:** "Many marketers have found that consistency is key."

**Good experience anchor** (an example of the *shape*; yours must come from the interview or facts.md): "I ran this strategy for a spirits brand. Organic traffic went from nothing to [result from facts.md] in [timeframe]. The one change that did it wasn't the keyword strategy. It was adding the founder's actual opinions to every article."

---

## Anti-AI-Overview Strategy

Google's AI Overview can answer any generic query before a user clicks. Your content has to go where AIO can't.

**AIO can't touch:**
- Personal stories and first-hand experience
- Proprietary data or original research
- Contrarian takes with specific reasoning
- Specificity that can't be synthesized (your own audit counts, test results, timelines, from facts.md)
- Interactive elements, tools, templates
- Expert opinions that require judgment calls

**At each major section, the agent checks:**

> "Could Google's AI Overview answer this section from publicly available sources? If yes, go deeper or go personal."

This isn't a box-checking exercise. It's the editorial standard. Any section that AIO could fully answer gets flagged for either deeper specificity or a personal angle.

---

## DataForSEO Integration

When `DATAFORSEO_LOGIN` and `DATAFORSEO_PASSWORD` are set in your environment, the agent pulls live data before writing.

**What it pulls:**
- Top 10 SERP results for the target keyword (titles, URLs, descriptions, estimated word counts)
- People Also Ask questions (all of them; these become mandatory sections)
- Search volume, competition (`LOW`/`MEDIUM`/`HIGH`) and competition index (0-100)
- Featured snippet and AI Overview presence
- Related keywords for the content cluster

**If DataForSEO is not configured:** Falls back to your agent's web search tool for SERP analysis and PAA extraction. Never blocks. Notes the data source at the top.

**Research quality signal:**

> "Research mode: DataForSEO live data" or "Research mode: Web search (DataForSEO not configured)"

Use `scripts/seo-research.sh` to run the data pull independently.

---

## Voice Rules

These apply to ALL content, on top of whatever brand voice is configured. Non-negotiable.

**Never use:**
- Em dashes: use commas, periods, colons, or restructure the sentence
- Corporate speak: leverage, harness, cutting-edge, innovative, revolutionary, game-changer, robust, streamline, facilitate, comprehensive, utilize
- AI-isms: delve, landscape, tapestry, myriad, nuanced, seamless, "in today's fast-paced world", "it's worth noting", "let's dive in"
- Hedge words in opinions: might, perhaps, arguably, it could be said (facts keep the qualifiers their source supports, and YMYL topics keep necessary ones)

**Always use:**
- Contractions (don't, won't, can't; never do not, will not, cannot)
- Short paragraphs (2-3 sentences max)
- Specific numbers **from a source** (facts.md, a fetched page, or the user). No source? Stay qualitative or leave a placeholder.
- Stories over theory ("I ran this for a client" beats "Research shows"), when the story is real

---

## The Full Workflow

```
CHECK MODE → RESEARCH → BRIEF → OUTLINE → DRAFT → HUMANIZE → OPTIMIZE → SCHEMA → REVIEW + CLAIMS CHECK → SAVE
```

---

### Phase 0: Mode Check

Run `scripts/brand-status.sh` (add `--json` for machine output) to determine operating mode:
- No brand context → Mode A (Interview)
- Brand context exists, 7+ days since refinement → Mode B (Quick check-in)
- Brand context exists, recent → Mode C default (skip check-in, proceed)
- User explicitly skipped → Fast Mode

Load brand context by reading these files from `brand/` in the workspace, if they exist: `voice-profile.md`, `audience.md`, `positioning.md`, `competitors.md`, `facts.md`, `keyword-plan.md`, `learnings.md`.

---

### Phase 1: Research

This phase is not optional when web tools are available.

**If DataForSEO is configured:** Run `scripts/seo-research.sh "[keyword]"` to pull live SERP data, PAA, volume, and related keywords.

**If DataForSEO is not configured:** Run web searches for the target keyword. Capture the top 5 results: titles, URLs, content types, structure, angles, gaps.

**Keep a source list.** Every page you fetch and might cite goes into the draft's frontmatter `sources` with `url`, `fetched_at` and what it `supports`. Only cite pages you actually read.

**What to capture:**
- Top 5-10 SERP results: title, URL, content type, apparent word count, unique angles, gaps
- All People Also Ask questions (these become mandatory sections or FAQ entries)
- Featured Snippet format (if present)
- AI Overview presence (if present, note what it covers, because that's what you must go beyond)

**Gap analysis:**
1. What's missing? Questions unanswered, angles unexplored.
2. What's outdated? Old information, deprecated methods.
3. What's generic? Surface-level advice anyone could give.
4. What's the AIO blind spot? What can't the AI Overview synthesize?

---

### Phase 2: Puppet Strings Assignment

Before outlining, declare the psychology:

> "Primary drive: [X]
> Fear amplification: [Yes/No]
> Why this drive fits this keyword: [2-3 sentences]
> How it shapes the article: [Hook will..., Examples will..., CTA will...]"

This isn't ceremony. It determines every creative decision in the draft.

---

### Phase 3: Content Brief

```
Target Keyword: [keyword]
Secondary Keywords: [from PAA + related]
Search Intent: [Informational / Commercial / Transactional]
Content Type: [Pillar Guide / How-To / Comparison / Listicle]
Target Word Count: [based on competitor analysis]
Primary Drive: [Puppet Strings assignment]
Fear Amplification: [Yes/No]
Unique Angle: [what makes our take different, informed by positioning.md]
AIO Blind Spot: [what Google's AI Overview can't cover here]
Care To Click Arc: [mapped]
Experience Anchors Needed: [3 specific areas, and which facts.md entries back them]
PAA Questions to Cover: [list]
Competitor Gaps: [list]
CTA: [what action should readers take]
```

---

### Phase 4: Outline

Structure the outline with the Care To Click arc mapped to sections.

Every outline includes:
- **Hook** (Scroll Traps: at least 2-3 techniques, called out by name)
- **Quick Answer / TL;DR** (for skimmers; also grabs Featured Snippet)
- **H2 sections** mapped to PAA questions
- **Experience anchor callouts** (3+ sections where personal experience is required)
- **AIO checkpoint flags** on sections that risk being generic
- **Loop opener placements** (every 2-3 major sections)
- **FAQ section** (schema-ready format)
- **CTA** (closes the loop opened in the intro)

---

### Phase 5: Draft

Write with voice-profile.md loaded. If no profile exists, use: direct, conversational, specific, opinionated.

**The first paragraph rule:** Answer the search query in the first 2-3 sentences. Don't make them scroll.

- Bad: "In today's competitive digital landscape, brands are increasingly turning to content marketing..."
- Good: "SEO content fails for one reason: it says nothing that only you could say. Here's how to fix that in 8 steps, with examples from real campaigns."

**At each experience anchor callout:** Use a real story or result from the interview or facts.md. If you don't have one, write a placeholder: `[EXPERIENCE ANCHOR: Add your story/result about X here]`. Never fill the gap with an invented one.

**At each AIO checkpoint:** Ask: "Could an AI Overview answer this from public sources?" If yes, go deeper: a sourced data point, a real story, or a clear opinion.

**The "So What?" chain:** For every point made, ask "so what?" until you hit something the reader actually cares about. Write from the bottom of the chain up.

---

### Phase 6: Humanize

Run every draft through this list before moving on.

**Kill on sight:**
- AI words: delve, comprehensive, crucial, leverage, landscape, streamline, robust, utilize, facilitate, unlock, unleash, game-changer, tapestry, myriad, nuanced, seamless
- AI phrases: "In today's fast-paced world", "It's important to note", "Let's dive in", "Without further ado", "This comprehensive guide"
- Hedge words in opinions: might, perhaps, arguably, it could be said, possibly, potentially (keep them where a fact or YMYL topic needs them)
- Em dashes (replace with comma, period, colon, or restructure)

**Inject:**
- Contractions everywhere (don't, won't, isn't)
- Short paragraphs (2-3 sentences max; if you've written 4 in a row, split them)
- Specificity (swap a vague claim for a sourced one from facts.md or research; otherwise keep it qualitative or leave a placeholder)
- Opinions (commit to positions instead of hedging)
- Rhythm variation (short sentence. Then a longer one that develops an idea. Fragment. Question?)

**Scroll Trap audit:**
- Count contrast words (but, except, turns out, instead, however, yet). If zero, the draft is flat.
- Add at least one loop opener per major section: "But here's where it gets weird." / "Turns out." / "And this is the part nobody talks about."
- Confirm Thought Narration at at least one major turning point.

---

### Phase 7: On-Page SEO

- Primary keyword in title (front-loaded), H1, first 100 words, and at least one H2
- Secondary keywords across H2s naturally (don't force them)
- Meta description: under 160 characters, includes primary keyword, has a compelling hook
- Internal links: 4-8 per piece
- External citations: 2-4 for factual claims, each a URL you fetched this session and listed in frontmatter `sources` (`url`, `fetched_at`, `supports`)
- Featured Snippet optimization: match the dominant SERP snippet format

---

### Phase 8: Schema Markup

Generate JSON-LD for every article. Included in the file's YAML frontmatter.

**Article schema:** Always. Includes headline, description, author, dates, publisher, keywords.

**FAQPage schema:** Optional, when the article has a real FAQ section. It helps AI answers parse the Q&A. Google shows FAQ rich results only for a small set of authoritative sites, so don't promise dropdowns.

**HowTo schema:** Optional. Google retired HowTo rich results in 2023; add it only if something else consumes it.

---

### Phase 9: Quality Review

**The "Only I Can Write This" test:**
Run the test on the full draft. Count experience anchors. If fewer than 3, flag the gaps and provide prompts.

**AIO audit:**
Read through every major section. For each one: could an AI Overview fully answer this? If yes, it needs to go deeper.

**Content quality:**
- [ ] Answers title question in first 300 words
- [ ] At least 3 experience anchors (real, specific, from the interview or facts.md)
- [ ] Unique angle present (not just aggregation of existing content)
- [ ] All PAA questions answered
- [ ] SERP gaps addressed
- [ ] Would I bookmark this? Would I share it?

**Voice quality:**
- [ ] No AI-isms
- [ ] No corporate speak
- [ ] No em dashes
- [ ] No hedge words
- [ ] Contractions throughout
- [ ] Short paragraphs
- [ ] Specific numbers, each with a source
- [ ] Reads naturally out loud

**Claims check (required):**

```bash
scripts/claims-check.sh content/<slug>.md --facts brand/facts.md
```

It exits 1 on any error: an unsourced number, study or "according to"; a citation URL missing from frontmatter `sources`; an unknown or `public: no` fact id; a leftover `[NEEDS SOURCE` or `[EXPERIENCE ANCHOR` placeholder. It also warns on em dashes, banned words, a meta description over 160 characters, and a missing `status: draft`.

Fix every error, or leave it as an explicit placeholder and tell the user. Don't say the draft is done while claims-check reports errors the user hasn't seen.

**SEO quality:**
- [ ] Primary keyword in title, H1, first paragraph
- [ ] Secondary keywords in H2s
- [ ] Meta description under 160 characters
- [ ] 4-8 internal links
- [ ] 2-4 external citations, all fetched and listed in `sources`
- [ ] Schema markup generated

---

### Phase 10: Save

**File location:** `content/{keyword-slug}.md` in the workspace.

Create `content/` if it doesn't exist.

**Log the date, keyword and key decisions in:** `brand/learnings.md`

---

## File Output Format

```yaml
---
title: "[Article Title]"
keyword: "[primary keyword]"
secondary_keywords: ["kw1", "kw2", "kw3"]
intent: "[informational|commercial|transactional]"
content_type: "[pillar-guide|how-to|comparison|listicle]"
word_count: [N]
puppet_string: "[primary drive]"
fear_amplification: [true|false]
scroll_traps_used: ["Term Branding", "Embedded Truths", "..."]
experience_anchors: 3
aio_blind_spots: ["...", "..."]
meta_description: "[under 160 chars]"
created: "[YYYY-MM-DD]"
status: "draft"
sources:
  - url: "[a page you fetched]"
    fetched_at: "[YYYY-MM-DD]"
    supports: "[the claim it backs]"
schema: |
  [Article JSON-LD here]
  [FAQPage JSON-LD, if the article has a FAQ section]
---

[Article body here. Facts from facts.md are cited as [^fact-id] with a matching footnote.]
```

---

## How This Connects

SEO Forge is one piece of the kit.

**Input from:**
- **seo-agent**: `seo/opportunities.json` and `seo/competitor-gaps.json` give the target keyword, the cluster and the gaps.
- **Your brand files**: `brand/positioning.md` for the angle, `brand/voice-profile.md` for the voice, `brand/facts.md` for every number.

**Chains to:**
- **seo-images**: hero image and social card for the article.
- **seo-links**: `link-internal.sh` after publishing, to link the new piece in.
- **seo-agent**: monitors rankings for the published article and flags it when it drops or cannibalizes another page.

If you have other skills installed (keyword research, positioning, repurposing into social posts), you can use them alongside; none is required.

---

## Invocation

```
/seo-forge [keyword]
/seo-forge interview          → Force brand interview (Mode A)
/seo-forge status             → Check brand context status (scripts/brand-status.sh)
/seo-forge refresh [keyword]  → Refresh existing article
```

**Examples:**
- `/seo-forge "how to scale a craft beverage brand"`
- `/seo-forge "AI marketing tools for agencies" --intent commercial`
- `/seo-forge interview` (set up brand context before writing)
- `/seo-forge refresh "beverage brand marketing"` (update an existing article)

---

## Implementation Notes

When executing this skill as an agent, follow these rules exactly:

1. **Run the mode check first.** Always check brand context status before doing anything else. The operating mode shapes everything.

2. **Never skip SERP research.** When web tools are available, Phase 1 is mandatory. The differentiation comes from knowing what's already ranking and going further.

3. **Declare Puppet Strings before outlining.** The drive assignment is not flavor text. It determines the hook, the framing, the examples, and the CTA. Show it explicitly.

4. **Map the Care To Click arc before drafting.** Every section should map to a stage. Show the mapping.

5. **Flag experience anchor gaps.** If the draft has fewer than 3 experience anchors, surface it. Don't paper over it with generic content. Give the user specific prompts to fill the gaps.

6. **Run AIO checkpoints on every major section.** Could an AI Overview answer this? If yes, it needs to go deeper or go personal.

7. **Apply the voice rules after every draft phase.** No em dashes. No hedge words in opinions. No AI-isms. Contractions throughout. Specific numbers only with a source.

8. **Run claims-check before saying done.** `scripts/claims-check.sh content/<slug>.md --facts brand/facts.md`. Every error is fixed or left as a placeholder the user has seen.

9. **Save to disk.** The file is the deliverable, not the terminal output. Create directories if needed.

10. **Generate schema markup.** Article JSON-LD for every piece; FAQPage when there's a real FAQ section. Include it in the frontmatter.

11. **Log the refinement date.** After every article, append to `brand/learnings.md` with the date, keyword and key decisions made.

12. **Show brand context working.** When voice-profile.md is loaded, say how it shaped the writing. When positioning.md is loaded, name the angle used.

13. **Offer image generation.** After the draft is complete, ask: *"Want me to generate images for this? I can create a hero image, inline section images, and a social share card."* Use the `seo-images` skill with vertical routing from `../seo-images/styles/verticals.json` (next to this skill when the kit is installed; if seo-images isn't installed, say so and offer `--dry-run` prompts instead). Match the article's vertical (SaaS, DTC, newsletter, AI/tech, agency, finance) to the right style and preset. If the user says yes, run `--dry-run` first, then generate 2-4 images with `--yes` after they confirm: hero (16:9), 1-2 inline images, and a social card (16:9 for OG). Save to the same directory as the article.

14. **Bottom-of-funnel pages.** For competitor alternatives, reviews, "X vs Y" and "best X for Y" pages, follow `references/bofu-pages.md`.

---

## The Test

Before publishing, every article answers yes to all of these:

1. Does it answer the query better than what's currently ranking?
2. Would an expert in this field approve of the accuracy?
3. Would a reader bookmark or share this?
4. Does it sound like a specific person with real experience, not a content mill?
5. Are there at least 3 things in here that couldn't be synthesized from other articles?
6. Could Google's AI Overview fully answer this? (If yes, it needs revision.)
7. Does it pass the voice rules? (No em dashes, no hedge words in opinions, no AI-isms, contractions throughout.)
8. Does it answer ALL People Also Ask questions captured in research?
9. Is schema markup valid and complete?
10. Is it saved to disk with proper frontmatter?
11. Does claims-check pass, or is every failure an explicit placeholder the user has seen?

If any answer is no, revise before calling it done.

---

## Feedback Loop

After saving:

> "How did this land? Shipped as-is, minor edits, or major rewrite?"

- **Shipped as-is** → log to learnings.md under "What Works." Note the drive used, the angle, the content type.
- **Minor edits** → ask what changed, log the insight.
- **Major rewrite** → ask what missed. Suggest updating voice-profile.md or positioning.md for a sharper angle.
- **Haven't used yet** → note it. Check next session.

---

## Image Generation (via seo-images skill)

After writing the article, SEO Forge offers to generate matching images with the `seo-images` skill (6 visual styles plus vertical routing).

### How It Works

1. **Detect the vertical** from the article topic (SaaS, DTC, newsletter, AI/tech, agency, finance).
2. **Load vertical presets** from `../seo-images/styles/verticals.json` (the seo-images skill installed next to this one).
3. **Ask the user** what they want:
   - **Hero image** (16:9): the main article header
   - **Stat card**: one key metric from the article as a `dark_data` card (the metric must be a facts.md entry; pass `--claim-source <fact-id>`)
   - **Editorial portrait**: if the article features a person or founder
   - **Social share card** (16:9): OG image readable at X/LinkedIn thumbnail size
   - **Cinematic scene**: a narrative moment for dramatic editorial pieces
   - **Product shot**: for DTC and e-commerce subjects
4. **Build structured prompts** from the matching style's JSON schema.
5. **Dry-run, confirm, then generate** with OpenAI or Replicate (whichever key is configured).
6. **Save next to the article** with descriptive names.

### Prompt Building

The agent reads the article and extracts:
- **Key metric** → headline for dark_data cards (only a number from facts.md, e.g. `"<YOUR METRIC>"` with `--claim-source <fact-id>`)
- **Subject description** → for founder_editorial portraits
- **Product details** → for product_lifestyle shots
- **Article title** → for social_card headline text
- **Brand colors** → from voice-profile.md if available, otherwise from vertical defaults
- **Mood/tone** → maps article energy to lighting and color grade

Then builds the full structured JSON prompt per the style's schema (camera model, lens, aperture, lighting rig, color grade, negative prompts) and flattens it for the API call.

### Quick Reference

```
Article vertical    → Hero style          → Social card style
─────────────────────────────────────────────────────────────
SaaS/Software       → dark_data           → social_card (neon)
DTC/E-commerce      → product_lifestyle   → social_card (warm)
Newsletter/Creator  → founder_editorial   → social_card (dark bold)
Agency/Marketing    → cinematic_scene     → social_card (gradient)
AI/Automation       → cinematic_scene     → social_card (neon)
Finance/Revenue     → dark_data           → social_card (dark bold)
```

### Requirements

- `OPENAI_API_KEY` or `REPLICATE_API_TOKEN` (without either, `--dry-run` still prints prompts to paste into any image tool).
- The `seo-images` skill installed in the same skills directory as this one.
