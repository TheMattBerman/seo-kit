# SEO Kit Setup Guide

Every key is optional. Start with `./doctor.sh`: it tells you what each missing piece turns off. `./doctor.sh --probe` also verifies your keys with free calls (Search Console sites list, DataForSEO balance).

## 0. Install

```bash
git clone https://github.com/TheMattBerman/seo-kit.git
cd seo-kit
./install.sh            # → ~/.claude/skills (add --codex for ~/.codex/skills too)
./doctor.sh
```

Options: `--target PATH` for another skills directory, `--only seo-agent,seo-forge` for a subset, `--dry-run` to preview. `./uninstall.sh` removes only the kit's own skills.

Requirements: bash 3.2+ (the macOS default is fine), `curl`, `jq`, `python3`. `rsync` for the installer.

## 1. Where keys go

Copy `.env.example` to `~/.config/seo-kit/.env` (or `./.env` in the project you run the agent from) and fill in what you have:

```bash
mkdir -p ~/.config/seo-kit
cp .env.example ~/.config/seo-kit/.env
chmod 600 ~/.config/seo-kit/.env
```

The scripts load `~/.config/seo-kit/.env` first, then `./.env`, and warn if either is readable by other users. Don't put keys in `~/.bashrc`.

Credentials are passed to curl on stdin, never on the command line, so they don't show up in `ps`.

## 2. Where data goes

Everything the scripts write lives in one workspace: `$SEO_KIT_WORKSPACE`, or `./seo-workspace` in the current directory if that's unset. It holds `brand/` (voice, audience, positioning, facts), `seo/` (config, snapshots, health, opportunities, cost ledger, cache) and `content/` (drafts). It's created with private permissions.

Set `SEO_KIT_WORKSPACE` in your `.env` if you want one fixed location.

---

## 3. Google Search Console (free)

Needed for `seo-discover.sh` and `seo-monitor.sh`. There are three ways in; the scripts pick the first one available (override with `SEO_KIT_GSC_BACKEND=token|gog|gcloud`).

### Option A: Access token

Any OAuth access token with the `https://www.googleapis.com/auth/webmasters.readonly` scope:

```bash
GSC_ACCESS_TOKEN=ya29.your-token
```

Tokens expire after about an hour, so this suits CI or a script that mints tokens. For day-to-day use, pick B or C.

### Option B: gog CLI

[gog](https://gogcli.sh) is a Google Workspace CLI that handles OAuth for you. The scripts call `gog searchconsole searchanalytics query` directly.

```bash
gog auth credentials ~/path/to/your-oauth-client.json   # a Desktop OAuth client from Google Cloud
gog auth add you@example.com --services webmasters
gog auth list
```

Note: the gog flag names the scripts use come from gog's published command list and haven't been verified against every gog version. If a query fails, run `gog searchconsole searchanalytics query --help` and compare with `gsc_query` in `lib/seo-common.sh`.

### Option C: gcloud Application Default Credentials

```bash
gcloud auth application-default login \
  --scopes=https://www.googleapis.com/auth/webmasters.readonly,https://www.googleapis.com/auth/cloud-platform
```

The scripts run `gcloud auth application-default print-access-token` on each call. The `webmasters.readonly` scope is required; plain `gcloud auth application-default login` without `--scopes` won't work for Search Console.

### Verify

```bash
./doctor.sh --probe
```

It lists the Search Console properties your credentials can see. Use one exactly as listed: `sc-domain:example.com` (domain property) or `https://example.com/` (URL-prefix property).

---

## 4. DataForSEO (optional, pay-as-you-go)

Adds search volumes, keyword expansion, competitor gaps, live SERP research and link data.

1. Sign up at [dataforseo.com](https://dataforseo.com). It's pay-as-you-go with a $50 minimum deposit, not a subscription.
2. Copy your login and **API password** from the dashboard (not your account password).
3. Add them to your `.env`:

```bash
DATAFORSEO_LOGIN=you@example.com
DATAFORSEO_PASSWORD=your-api-password
SEO_KIT_MAX_DFS_USD=1.00
```

Spend controls:
- `SEO_KIT_MAX_DFS_USD` caps each script run (default $1.00). The first call of a run always goes through; later calls are refused once actual spend plus a conservative estimate would pass the cap. `0` disables DataForSEO entirely.
- Every response's `cost` is logged to `seo/cost-ledger.jsonl`.
- Responses are cached for 24 hours (`SEO_KIT_CACHE_TTL_HOURS`); `--no-cache` bypasses it.
- `seo-discover.sh --dry-run` shows the planned calls and estimated cost without spending.

The Backlinks API (used by `link-mine.sh`) must be enabled on your DataForSEO account separately.

### Without DataForSEO

Discover runs on GSC data alone. Research and the link scripts print the searches to run with your agent's own web search tool. Compete needs DataForSEO.

---

## 5. PageSpeed Insights (free, key optional)

`health-speed.sh` works without a key, but the anonymous quota is small and you'll see 429 errors. Get a free key:

1. [Google Cloud Console](https://console.cloud.google.com/) → APIs & Services → enable **PageSpeed Insights API**.
2. Credentials → Create credentials → API key. Restrict it to the PageSpeed Insights API.
3. Add `PAGESPEED_API_KEY=...` to your `.env`.

The key is sent as a header, not in the URL.

---

## 6. Image generation (optional)

For `seo-images`. One of:

```bash
OPENAI_API_KEY=sk-...          # default provider: gpt-image-2.6-flare / gpt-image-2.6-sunburst
REPLICATE_API_TOKEN=r8_...     # google/nano-banana-2.1 / google/nano-banana-pro
```

Both are billed by the provider (OpenAI is token-priced, Replicate per run); see their pricing pages. `--dry-run` is always free, and live runs need `--yes`.

---

## 7. First run

Tell your agent:

1. "Run `./doctor.sh` and tell me what's missing."
2. "Run the SEO Forge brand interview." This writes `brand/voice-profile.md`, `audience.md`, `positioning.md`, `competitors.md` and `facts.md`.
3. "Run SEO discover on sc-domain:yourdomain.com."
4. "Write an SEO article targeting the top opportunity, and run claims-check on it."

---

## 8. Scheduling the weekly loop

The scripts are plain commands with `--json` output that write to the workspace, so any scheduler works.

**Claude Code:** use `/loop` with a prompt such as "run today's step of the SEO weekly loop from AGENTS.md", or a scheduled task for runs while you're away.

**Codex:** create an automation with the same prompt.

**cron** (data collection only, no writing):

```cron
# Monday 07:00: discover + monitor + health, saved to the workspace
0 7 * * 1  cd ~/sites/example && ~/.claude/skills/seo-agent/scripts/seo-monitor.sh --site sc-domain:example.com --json > /dev/null 2>> seo-workspace/cron.log
5 7 * * 1  cd ~/sites/example && ~/.claude/skills/seo-agent/scripts/seo-discover.sh --site sc-domain:example.com --json > /dev/null 2>> seo-workspace/cron.log
10 7 * * 1 cd ~/sites/example && ~/.claude/skills/seo-health/scripts/health-speed.sh https://example.com/ --json > /dev/null 2>> seo-workspace/cron.log
```

Cron can't use an expiring `GSC_ACCESS_TOKEN`; use gog or gcloud there.

A typical week:
- **Monday:** "Run seo-discover and seo-monitor on my site. Send me the report."
- **Wednesday:** "Write one article targeting the top opportunity from Monday's discovery. Run claims-check."
- **Friday:** "Run seo-compete against [competitor domain]. Add new opportunities to my keyword list."

---

## Troubleshooting

**"needs Google Search Console auth"**
No GSC backend is configured. Set one up (section 3), then `./doctor.sh --probe`.

**"GSC API error: ... Check that 'X' is exactly your Search Console property"**
The `--site` value must match a property exactly: `sc-domain:example.com` or `https://example.com/` (with the trailing slash). `./doctor.sh --probe` lists yours. The API only returns verified properties.

**"DataForSEO auth failed"**
Use the API password from the DataForSEO dashboard, not your account login password.

**"DataForSEO balance too low"**
Top up at app.dataforseo.com. `./doctor.sh --probe` shows the balance.

**"DataForSEO says this API isn't enabled on your account"**
Usually the Backlinks API for `link-mine.sh`. Enable it in your DataForSEO plan, or use the manual queries the script prints.

**"DataForSEO spend cap reached"**
The run hit `SEO_KIT_MAX_DFS_USD`. Raise it for this run (`SEO_KIT_MAX_DFS_USD=3 scripts/...`) if you mean to spend more.

**"dropped keyword DataForSEO Google Ads can't accept"**
Google Ads endpoints reject keywords over 80 characters, over 10 words, or with emoji and most symbols. The script drops them and carries on.

**PageSpeed 429**
Add a free `PAGESPEED_API_KEY` (section 5). No snapshot is written for a failed run.

**"refusing to spend without confirmation"**
`generate.sh` needs `--yes` for a live image run. Use `--dry-run` to see the prompt for free.

**Scripts not executable after a manual copy**
Re-run `./install.sh`, which sets the permissions and vendors the shared lib into each skill.
