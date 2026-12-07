# Changelog

## 2.0.0 (2026-12-07)

SEO Kit is now platform-neutral: plain `SKILL.md` skills plus bash scripts for any agent that reads skills (Claude Code, Codex, others). Earlier versions targeted OpenClaw only.

### Added
- `install.sh` / `uninstall.sh`: install all six skills (or `--only` some) into `~/.claude/skills`, `--codex`, or any `--target`. Each skill gets its own copy of the shared lib. Uninstall only removes folders the kit installed.
- `doctor.sh`: deps, workspace, GSC backend, DataForSEO, PageSpeed and image keys. `--probe` verifies keys with free calls (GSC sites list, DataForSEO balance).
- `lib/seo-common.sh` plus `lib/html_extract.py` and `lib/seo_util.py` (python3 stdlib): one HTTP wrapper, DataForSEO and GSC clients, workspace handling, `.env` loading, offline fixtures.
- DataForSEO spend controls: per-run cap (`SEO_KIT_MAX_DFS_USD`, default $1.00), a cost ledger (`seo/cost-ledger.jsonl`) from each response's `cost`, a 24h response cache, and Google Ads keyword filtering and throttling.
- GSC backends: `GSC_ACCESS_TOKEN`, `gog`, or gcloud ADC with the webmasters.readonly scope.
- seo-forge: a claims rule, a facts ledger (`brand/facts.md`, two new interview questions), `claims-check.sh` (deterministic claims linter, required before a draft is done), and `references/bofu-pages.md` for alternatives, review and "X vs Y" pages.
- seo-agent: `seo-monitor.sh` compares two GSC windows by (query, page) and adds `lost` and `cannibalization` buckets. `seo-compete.sh` adds `--shared` and `--all-competitors`. `seo-discover.sh` adds `--dry-run`, `--country`, `--location-code`, `--language`.
- seo-images: OpenAI provider (default when `OPENAI_API_KEY` is set), standard and premium tiers, `--yes` spend confirmation, a 4-variation cap, cost-ledger entries, and a `--claim-source` requirement for numbers rendered in images.
- Optional, read-only StealAds connector guidance for competitor ad evidence on comparison pages.
- Offline eval suite (`./evals/run.sh`, 21 groups, fixtures, a network-blocking curl shim) and a GitHub Actions workflow on Linux and macOS.
- `LICENSE` (MIT), `VERSION`, `.env.example`, `.gitignore`, `CLAUDE.md`.

### Fixed
- GSC calls in discover and monitor (they could not authenticate before).
- `seo-compete.sh`: real keyword gaps (`intersections: false`, correct filter paths and result parsing); task-level errors now fail.
- `seo-research.sh`: competition stays a string, null volumes no longer drop related keywords, keywords with quotes or backslashes are sent intact.
- `link-mine.sh` jq error; `link-mentions.sh` now checks each page and returns only unlinked ones; `link-broken.sh` only counts 404/410 as dead and caps requests; `link-internal.sh` follows sitemap indexes, normalizes URLs and stops reporting false orphans.
- `health-speed.sh` no longer writes a zero-score snapshot on API errors and labels origin-level field data; `health-crawl.sh` detects real redirect chains, noindex and attribute-order-independent meta; `health-images.sh` no longer tells you to lazy-load the LCP image and counts zero-image pages correctly.
- Every script: `--help`, `--json`, strict flag parsing, non-zero exit on failure, bash 3.2 compatible (no `grep -P`, `declare -A`, `mapfile`), credentials passed to curl on stdin instead of argv.
- Docs: six skills (not four), honest DataForSEO pricing (pay-as-you-go, $50 minimum deposit; not "~$50/month"), schema guidance (FAQPage optional, no HowTo rich results), llms.txt presented as optional.

### Removed
- The committed `workspace/` run artifacts.
- The Google AI Studio and fal.ai image options, and real-brand figures in image examples.
- References to skills that aren't part of this kit.

### Migration from 1.x
- **Workspace:** everything now lives in `$SEO_KIT_WORKSPACE` (default `./seo-workspace`): `brand/`, `seo/`, `content/`. The old `CLAWD_WORKSPACE` variable is no longer read; set `SEO_KIT_WORKSPACE` to your old workspace path instead. Move old snapshots from `~/clawd/workspace/seo-agent/snapshots/` to `$SEO_KIT_WORKSPACE/seo/snapshots/` and `~/clawd/workspace/seo-agent/config.yaml` to `$SEO_KIT_WORKSPACE/seo/config.yaml`.
- **Install:** run `./install.sh` instead of copying folders into `~/clawd/skills/`.
- **`seo-check.sh` is gone:** the brand-context check is `seo-forge/scripts/brand-status.sh`; connection checks are `./doctor.sh` (`--probe` to verify keys).
- **Keys:** put them in `~/.config/seo-kit/.env` (see `.env.example`) instead of `~/.bashrc`.
- **Images:** OpenAI (`gpt-image-2.6-flare`) is the default provider when `OPENAI_API_KEY` is set. Replicate's default model changed from `google/nano-banana-2` to `google/nano-banana-2.1`. The `gemini-3.1-flash-image-preview` (Google AI Studio) path was removed; use `--dry-run` and paste the prompt into any tool instead. Live generation now needs `--yes`, and numbers in `--headline`/`--subtext` need `--claim-source`.
- **Slash command:** the image skill is `/seo-images` (was documented as `/seo-image`).

## 1.x

Initial releases: seo-agent, seo-forge, seo-links, seo-health, seo-images and seo-checklist skills for OpenClaw.
