#!/usr/bin/env python3
"""Offline eval suite for SEO Kit (deterministic, no network, no spend).

Every HTTP call is served from evals/fixtures through lib/seo-common.sh's
offline mode. evals/bin/curl is first on PATH and fails (exit 99) if anything
tries to reach the network directly. Each group prints one PASS/FAIL line;
the exit code is non-zero if any group fails.

Usage: ./evals/run.sh [-v] [GROUP_NUMBER ...]
"""

from __future__ import annotations

import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import traceback
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIX = ROOT / "evals" / "fixtures"
BIN = ROOT / "evals" / "bin"
VERBOSE = False
TMP_ROOT = Path(tempfile.mkdtemp(prefix="seo-kit-evals-"))
SHIM_LOG = TMP_ROOT / "curl-shim.log"
TODAY = "2026-12-07"
MISSES: list = []  # offline requests with no fixture (would have hit the network)

SKILLS = ["seo-agent", "seo-forge", "seo-links", "seo-health", "seo-images", "seo-checklist"]
S = {
    "discover": "skills/seo-agent/scripts/seo-discover.sh",
    "monitor": "skills/seo-agent/scripts/seo-monitor.sh",
    "compete": "skills/seo-agent/scripts/seo-compete.sh",
    "research": "skills/seo-forge/scripts/seo-research.sh",
    "claims": "skills/seo-forge/scripts/claims-check.sh",
    "mine": "skills/seo-links/scripts/link-mine.sh",
    "mentions": "skills/seo-links/scripts/link-mentions.sh",
    "internal": "skills/seo-links/scripts/link-internal.sh",
    "broken": "skills/seo-links/scripts/link-broken.sh",
    "speed": "skills/seo-health/scripts/health-speed.sh",
    "crawl": "skills/seo-health/scripts/health-crawl.sh",
    "images": "skills/seo-health/scripts/health-images.sh",
    "generate": "skills/seo-images/scripts/generate.sh",
    "models": "skills/seo-images/scripts/models.sh",
}
# Built by concatenation so this file doesn't trip the rename check itself.
OLD_NAMES = re.compile("open" + "claw|cl" + "awd", re.I)
PRIVATE_SCAN_SKIP = {".git", ".tmp", "__pycache__"}


class Fail(Exception):
    pass


def check(cond: bool, msg: str) -> None:
    if not cond:
        raise Fail(msg)


class Run:
    """One script invocation in a fresh workspace with its own call log."""

    def __init__(self, args, fmap=None, env=None, ws=None, stdin_text=None, timeout=120):
        self.dir = Path(tempfile.mkdtemp(dir=TMP_ROOT))
        self.ws = Path(ws) if ws else self.dir / "ws"
        self.call_log = self.dir / "calls.jsonl"
        e = base_env(self.dir, self.ws, self.call_log)
        if fmap:
            e["SEO_KIT_FIXTURE_MAP"] = f"maps/{fmap}.json"
        for k, v in (env or {}).items():
            if v is None:
                e.pop(k, None)
            else:
                e[k] = v
        cmd = [str(ROOT / args[0]) if not args[0].startswith("/") and (ROOT / args[0]).exists() else args[0], *args[1:]]
        try:
            p = subprocess.run(cmd, cwd=self.dir, env=e, text=True, capture_output=True,
                               input=stdin_text if stdin_text is not None else "", timeout=timeout)
            self.rc, self.out, self.err = p.returncode, p.stdout, p.stderr
        except FileNotFoundError as exc:
            self.rc, self.out, self.err = 127, "", str(exc)
        except PermissionError as exc:
            self.rc, self.out, self.err = 126, "", str(exc)
        except subprocess.TimeoutExpired:
            self.rc, self.out, self.err = 124, "", f"timeout after {timeout}s"
        if "network blocked" in self.err.lower():
            MISSES.append(f"{' '.join(args)}: " + next(l for l in self.err.splitlines() if "etwork blocked" in l))
        if VERBOSE:
            print(f"    $ {' '.join(args)} -> rc={self.rc}", file=sys.stderr)
            if self.err.strip():
                print("      " + self.err.strip().replace("\n", "\n      ")[:2000], file=sys.stderr)

    def json(self):
        try:
            return json.loads(self.out)
        except Exception:
            raise Fail(f"output is not valid JSON (rc={self.rc}): {self.out[:200]!r} {self.err[-300:]!r}")

    def calls(self):
        if not self.call_log.exists():
            return []
        return [json.loads(line) for line in self.call_log.read_text().splitlines() if line.strip()]

    def ok(self, what):
        check(self.rc == 0, f"{what}: exit {self.rc}: {self.err.strip()[-300:]}")
        check("jq: error" not in self.err, f"{what}: jq error: {self.err[-300:]}")
        return self


def base_env(home: Path, ws: Path, call_log: Path) -> dict:
    keep = {k: os.environ[k] for k in ("LANG", "LC_ALL", "TMPDIR", "TERM") if k in os.environ}
    e = dict(keep)
    e.update({
        "PATH": f"{BIN}:{os.environ.get('PATH', '/usr/bin:/bin')}",
        "HOME": str(home),
        "SEO_KIT_OFFLINE": "1",
        "SEO_KIT_FIXTURES": str(FIX),
        "SEO_KIT_WORKSPACE": str(ws),
        "SEO_KIT_CALL_LOG": str(call_log),
        "SEO_KIT_TODAY": TODAY,
        "SEO_KIT_NO_DOTENV": "1",
        "SEO_KIT_RATE_LIMIT_MS": "0",
        "SEO_KIT_POLL_INTERVAL": "0",
        "SEO_KIT_CURL_SHIM_LOG": str(SHIM_LOG),
        "SEO_KIT_GOG_BIN": "seo-kit-no-gog",
        "SEO_KIT_GCLOUD_BIN": "seo-kit-no-gcloud",
        "DATAFORSEO_LOGIN": "fx-login",
        "DATAFORSEO_PASSWORD": "fx-password",
        "GSC_ACCESS_TOKEN": "fx-token",
    })
    return e


NO_CREDS = {"DATAFORSEO_LOGIN": None, "DATAFORSEO_PASSWORD": None, "GSC_ACCESS_TOKEN": None,
            "OPENAI_API_KEY": None, "REPLICATE_API_TOKEN": None, "PAGESPEED_API_KEY": None}


def tracked_files():
    try:
        out = subprocess.run(["git", "ls-files", "--cached", "--others", "--exclude-standard"],
                             cwd=ROOT, text=True, capture_output=True, check=True).stdout
        return [ROOT / f for f in out.splitlines() if (ROOT / f).is_file()]
    except Exception:
        files = []
        for dp, dns, fns in os.walk(ROOT):
            dns[:] = [d for d in dns if d not in PRIVATE_SCAN_SKIP and d != "seo-workspace"]
            files += [Path(dp) / f for f in fns]
        return files


def shell_scripts():
    return sorted(p for p in tracked_files() if p.suffix == ".sh") + [BIN / "curl"]


def code_files_under(*dirs):
    out = []
    for d in dirs:
        base = ROOT / d
        if base.is_dir():
            out += sorted(p for p in base.rglob("*") if p.is_file() and p.suffix in (".sh", ".py"))
    return out


def read(p: Path) -> str:
    try:
        return p.read_text(encoding="utf-8", errors="replace")
    except Exception:
        return ""


# --------------------------------------------------------------------------
# Groups
# --------------------------------------------------------------------------

def g1_static():
    """bash -n, shellcheck, bash-3.2 portability, no mangled User-Agent."""
    for f in shell_scripts():
        p = subprocess.run(["bash", "-n", str(f)], capture_output=True, text=True)
        check(p.returncode == 0, f"bash -n {f.relative_to(ROOT)}: {p.stderr.strip()}")
    sc = shutil.which("shellcheck")
    note = ""
    if sc:
        files = [str(f) for f in shell_scripts()]
        p = subprocess.run([sc, "-S", "warning", "-x", *files], cwd=ROOT, capture_output=True, text=True)
        check(p.returncode == 0, "shellcheck -S warning:\n" + p.stdout[-3000:])
    else:
        note = " (shellcheck not installed: skipped)"
    code = code_files_under("skills", "lib")
    check(code, "no scripts found under skills/ or lib/")
    banned = re.compile(r"grep -[a-zA-Z]*P|declare -A|\bmapfile\b|\breadarray\b")
    ua = re.compile(r'SEOKit/[0-9.]+\)"[A-Z]')
    curl = re.compile(r"\bcurl\b")
    for f in code:
        text = read(f)
        for i, line in enumerate(text.splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            check(f.suffix != ".sh" or not banned.search(line), f"bash 3.2-incompatible construct at {f.relative_to(ROOT)}:{i}: {line.strip()}")
            check(not ua.search(line), f"mangled User-Agent at {f.relative_to(ROOT)}:{i}")
            if f.name != "seo-common.sh" and f.suffix == ".sh":
                check(not curl.search(line), f"direct curl outside lib/seo-common.sh at {f.relative_to(ROOT)}:{i}: {line.strip()}")
    return note


def g2_names_frontmatter():
    """No legacy platform names outside CHANGELOG; SKILL.md frontmatter is clean."""
    for f in tracked_files():
        if f.name == "CHANGELOG.md" or ".git" in f.parts:
            continue
        if OLD_NAMES.search(f.name):
            raise Fail(f"legacy name in file name: {f.relative_to(ROOT)}")
        m = OLD_NAMES.search(read(f))
        check(m is None, f"legacy name '{m.group(0) if m else ''}' in {f.relative_to(ROOT)}")
    for s in SKILLS:
        p = ROOT / "skills" / s / "SKILL.md"
        check(p.exists(), f"missing {p.relative_to(ROOT)}")
        text = read(p)
        m = re.match(r"---\n(.*?)\n---\n", text, re.S)
        check(m is not None, f"{s}/SKILL.md has no frontmatter")
        fm = m.group(1)
        check(re.search(r"^name:\s*" + re.escape(s) + r"\s*$", fm, re.M) is not None, f"{s}/SKILL.md: name must be {s}")
        check(re.search(r"^description:\s*\S", fm, re.M) is not None, f"{s}/SKILL.md: missing description")
        check("metadata" not in fm, f"{s}/SKILL.md: frontmatter still has metadata")


def g3_license():
    """LICENSE is MIT and the README links it."""
    lic = ROOT / "LICENSE"
    check(lic.exists(), "LICENSE missing")
    text = read(lic)
    check(text.startswith("MIT License"), "LICENSE does not start with 'MIT License'")
    check("Copyright (c) 2026 Matthew Berman" in text, "LICENSE copyright line")
    check(re.search(r"\]\((\./)?LICENSE\)", read(ROOT / "README.md")) is not None, "README does not link LICENSE")


def g4_cli():
    """--help exits 0 and unknown flags exit non-zero for every script."""
    scripts = sorted(str(p.relative_to(ROOT)) for p in shell_scripts()
                     if p.parent.name != "bin" and "evals" not in p.parts and "lib" not in p.parts)
    check(len(scripts) >= 20, f"expected 20+ scripts, found {len(scripts)}")
    for s in scripts:
        h = Run([s, "--help"])
        check(h.rc == 0, f"{s} --help exited {h.rc}: {h.err.strip()[-200:]}")
        check((h.out + h.err).strip() != "", f"{s} --help printed nothing")
        u = Run([s, "--definitely-not-a-flag"])
        check(u.rc != 0, f"{s} accepted an unknown flag")
        check("unbound variable" not in u.err and "jq: error" not in u.err, f"{s} crashed on unknown flag: {u.err[-200:]}")
    # with no credentials, scripts say what they need instead of crashing
    for args in ([S["discover"], "--site", "sc-domain:example.com"], [S["compete"], "--site", "example.com", "--competitor", "rival.com"],
                 [S["monitor"], "--site", "sc-domain:example.com"]):
        r = Run(args, env=NO_CREDS)
        check(r.rc != 0 and "needs" in r.err.lower(), f"{args[0]} without creds: rc={r.rc} err={r.err[-200:]!r}")
        check("unbound variable" not in r.err and "jq: error" not in r.err, f"{args[0]} crashed without creds")
    for args in ([S["research"], "crm software"], [S["mentions"], "Acme", "acme.com"], [S["broken"], "crm"], [S["mine"], "rival.com"]):
        r = Run(args, env=NO_CREDS)
        check(r.rc in (0, 2), f"{args[0]} without creds exited {r.rc}")
        check("unbound variable" not in r.err and "jq: error" not in r.err, f"{args[0]} crashed without creds: {r.err[-200:]}")


def g5_discover():
    """seo-discover: strike zone, normalized competition, no empty seed, zero-click mode."""
    r = Run([S["discover"], "--site", "sc-domain:example.com", "--json"], "discover").ok("discover")
    d = r.json()
    opps = d.get("opportunities") or []
    check(d.get("strike_zone_count", 0) > 0, "no strike-zone rows")
    check(any(o.get("source") == "gsc_strike_zone" for o in opps), "strike-zone rows missing from opportunities")
    check(all(isinstance(o.get("competition"), (int, float)) and 0 <= o["competition"] <= 1 for o in opps),
          "competition not normalized to 0-1 for every row")
    calls = r.calls()
    seeds_sent = []
    for c in calls:
        for t in (c.get("body") or []) if isinstance(c.get("body"), list) else []:
            if "keyword" in t:
                seeds_sent.append(t["keyword"])
            seeds_sent += t.get("keywords", [])
    check(seeds_sent and all(isinstance(k, str) and k.strip() for k in seeds_sent), f"empty seed sent: {seeds_sent}")
    check((r.ws / "seo" / "opportunities.json").exists(), "opportunities.json not written")
    z = Run([S["discover"], "--site", "sc-domain:example.com", "--json"], "discover-zero-clicks").ok("zero-click")
    zc = z.calls()
    check(not any("keyword_suggestions" in c["url"] or "keywords_for_keywords" in c["url"] for c in zc),
          "zero-click mode still made a DataForSEO expansion call")
    check(z.json().get("notices"), "zero-click mode printed no notice")


def g6_monitor():
    """seo-monitor: (query, page) diff, cannibalization, lost, no phantom moves."""
    r = Run([S["monitor"], "--site", "sc-domain:example.com", "--json"], "monitor").ok("monitor")
    d = r.json()
    moved = {x["query"] for x in d.get("climbing", []) + d.get("dropping", [])}
    check("seo agent" not in moved, "phantom move for a query whose pages didn't change")
    check({"keyword climber"} <= {x["query"] for x in d.get("climbing", [])}, "climber missing")
    check({"keyword dropper"} <= {x["query"] for x in d.get("dropping", [])}, "dropper missing")
    can = d.get("cannibalization", [])
    check(any(x["query"] == "seo agent" and len(x.get("pages", [])) == 2 for x in can), "2-page query not in cannibalization")
    check(any(x["query"] == "lost query" for x in d.get("lost", [])), "dropped query not in lost")
    check(any(x["query"] == "new query" for x in d.get("new_entries", [])), "new query not in new_entries")
    bodies = [c["body"] for c in r.calls()]
    check(len(bodies) == 2 and all("page" in b.get("dimensions", []) for b in bodies), "GSC not queried by (query, page)")
    check(list((r.ws / "seo" / "snapshots").glob("*.json")), "no snapshot written")


def g7_compete():
    """seo-compete: intersections:false, doc-correct filters, target excluded, task errors fail."""
    r = Run([S["compete"], "--site", "example.com", "--competitor", "rival.com", "--json"], "compete").ok("compete")
    d = r.json()
    calls = r.calls()
    di = [c for c in calls if "domain_intersection" in c["url"]]
    check(di, "no domain_intersection call")
    task = di[0]["body"][0]
    check(task.get("intersections") is False, "intersections is not false")
    paths = re.findall(r'"([a-z_]+(?:\.[a-z_]+)+)"', json.dumps(task.get("filters", [])))
    check(paths and all(p.split(".")[0] in ("first_domain_serp_element", "keyword_data") for p in paths),
          f"bad filter paths: {paths}")
    check(d.get("gap_count", 0) > 0, "no gaps found from fixture")
    rel = [x.get("domain") for x in d.get("related_competitors", [])]
    check(rel and "example.com" not in rel, f"related competitors include the target: {rel}")
    e = Run([S["compete"], "--site", "example.com", "--competitor", "rival.com", "--json"], "compete-task-error")
    check(e.rc != 0, "task-level error exited 0")
    check("40501" in e.err or "error" in e.err.lower(), "task-level error printed no message")


def g8_research():
    """seo-research: valid JSON, competition string, related kws despite null volume, safe quoting."""
    r = Run([S["research"], "crm software", "--json"], "research").ok("research")
    d = r.json()
    check(d.get("competition") == "HIGH", f"competition should be the string HIGH, got {d.get('competition')!r}")
    check(len(d.get("related_keywords") or []) > 0, "related keywords empty (null volumes dropped them?)")
    kw = 'crm "best" \\ tools'
    q = Run([S["research"], kw, "--json"], "research").ok("quoted keyword")
    q.json()
    serp = [c for c in q.calls() if "/serp/" in c["url"]]
    check(serp and serp[0]["body"][0]["keyword"] == kw, "keyword with quote and backslash not sent intact")


def _dfs(snippet: str, ws: Path, env=None):
    lib = ROOT / "lib" / "seo-common.sh"
    script = f'. "{lib}"\n{snippet}\n'
    return Run(["bash", "-c", script], "dfs-unit", env=env, ws=ws)


def g9_dfs_post():
    """dfs_post: auth/balance messages, cost ledger, spend cap, cache, Google Ads filter."""
    ws = Path(tempfile.mkdtemp(dir=TMP_ROOT)) / "ws"
    a = _dfs("dfs_post /v3/dataforseo_labs/google/keyword_suggestions/live '{\"keyword\":\"crm\"}' >/dev/null", ws)
    check(a.rc != 0 and "auth" in a.err.lower(), f"40100: rc={a.rc} err={a.err[-200:]!r}")
    b = _dfs("dfs_post /v3/dataforseo_labs/google/related_keywords/live '{\"keyword\":\"crm\"}' >/dev/null", ws)
    check(b.rc != 0 and "balance" in b.err.lower(), f"40200: rc={b.rc} err={b.err[-200:]!r}")
    ledger = ws / "seo" / "cost-ledger.jsonl"
    c = _dfs("dfs_post /v3/serp/google/organic/live/advanced '{\"keyword\":\"crm\"}' >/dev/null", ws)
    c.ok("dfs ok call")
    rows = [json.loads(x) for x in read(ledger).splitlines() if x.strip()]
    check(any(abs(x.get("cost", 0) - 0.002) < 1e-9 for x in rows), f"ledger lacks the response cost: {rows}")
    # cache hit: same request again -> no new HTTP call
    h = _dfs("dfs_post /v3/serp/google/organic/live/advanced '{\"keyword\":\"crm\"}' >/dev/null", ws)
    h.ok("dfs cached call")
    check(len(h.calls()) == 0, "cache hit still made an HTTP call")
    # spend cap: the second call in a run is refused at $0.001
    ws2 = Path(tempfile.mkdtemp(dir=TMP_ROOT)) / "ws"
    cap = _dfs("dfs_post /v3/serp/google/organic/live/advanced '{\"keyword\":\"one\"}' >/dev/null || exit 10\n"
               "dfs_post /v3/serp/google/organic/live/advanced '{\"keyword\":\"two\"}' >/dev/null; echo \"second=$?\"",
               ws2, env={"SEO_KIT_MAX_DFS_USD": "0.001"})
    check("second=2" in cap.out and "cap" in cap.err.lower(), f"cap did not block second call: {cap.out!r} {cap.err[-200:]!r}")
    check(len(cap.calls()) == 1, f"cap: expected 1 HTTP call, got {len(cap.calls())}")
    zero = _dfs("dfs_post /v3/serp/google/organic/live/advanced '{\"keyword\":\"z\"}' >/dev/null; echo \"rc=$?\"",
                Path(tempfile.mkdtemp(dir=TMP_ROOT)) / "ws", env={"SEO_KIT_MAX_DFS_USD": "0"})
    check("rc=2" in zero.out and len(zero.calls()) == 0, "SEO_KIT_MAX_DFS_USD=0 did not block every call")
    # Google Ads keyword filter
    long_kw = "word " * 17 + "end"
    task = json.dumps({"keywords": ["crm software", long_kw, "best crm \U0001F680"]})
    gads = _dfs(f"dfs_post /v3/keywords_data/google_ads/search_volume/live '{task}' >/dev/null",
                Path(tempfile.mkdtemp(dir=TMP_ROOT)) / "ws")
    gads.ok("gads call")
    sent = gads.calls()[0]["body"][0]["keywords"]
    check(sent == ["crm software"], f"Google Ads filter sent {sent}")
    check(gads.err.count("dropped keyword") == 2, "dropped keywords were not logged")


def g10_link_mine():
    """link-mine: API error prints the fallback, documented exit 2, no jq crash."""
    r = Run([S["mine"], "rival.com", "--json"], "link-mine-error")
    check(r.rc == 2, f"expected exit 2, got {r.rc}")
    check("jq: error" not in r.err, "jq compile error")
    check(r.json().get("manual_queries"), "no fallback queries")
    ok = Run([S["mine"], "rival.com", "--domain", "example.com", "--json"], "link-mine").ok("link-mine")
    ok.json()


def g11_mentions():
    """link-mentions: only the unlinked page is returned."""
    r = Run([S["mentions"], "Acme", "acme.com", "--json"], "link-mentions").ok("mentions")
    urls = [x["url"] for x in r.json().get("unlinked", [])]
    check(urls == ["https://unlinked.example/roundup"], f"unlinked = {urls}")


def g12_internal():
    """link-internal: sitemap index expanded, normalized, only the true orphan."""
    r = Run([S["internal"], "example.com", "--json", "--max-pages", "100"], "link-internal").ok("internal")
    d = r.json()
    urls = [c["url"] for c in r.calls()]
    check(any("sitemap-pages.xml" in u for u in urls) and any("sitemap-posts.xml" in u for u in urls), "sitemap index not expanded")
    check(d.get("orphans") == ["https://example.com/orphan"], f"orphans = {d.get('orphans')}")
    pages = [p["page"] for p in d.get("pages", [])]
    check(len(pages) == len(set(pages)), "duplicate pages after normalization")


def g13_broken():
    """link-broken: 404/410 dead, 0/403/5xx unverified, --max-requests honored."""
    r = Run([S["broken"], "crm", "--json"], "link-broken").ok("broken")
    d = r.json()
    dead = {x["link"] for x in d.get("dead", [])}
    unv = {x["status"] for x in d.get("unverified", [])}
    check(dead == {"https://dead.example/a", "https://gone.example/b"}, f"dead = {dead}")
    check({0, 403} <= unv, f"unverified statuses = {unv}")
    check("https://ok.example/e" not in dead, "200 link reported dead")
    c = Run([S["broken"], "crm", "--json", "--max-requests", "3"], "link-broken").ok("broken capped")
    third = [x for x in c.calls() if "dataforseo" not in x["url"]]
    check(len(third) <= 3, f"--max-requests 3 made {len(third)} requests")
    check(c.json().get("stopped_at_cap") is True, "stopped_at_cap not reported")


def g14_speed():
    """health-speed: 429 -> non-zero, no snapshot; success snapshot; origin labelled."""
    e = Run([S["speed"], "https://quota.example", "--mobile", "--json"], "health-speed")
    check(e.rc != 0, "429 exited 0")
    check(not list((e.ws / "seo" / "health").glob("speed-*")) if (e.ws / "seo" / "health").exists() else True,
          "snapshot written for a failed run")
    ok = Run([S["speed"], "https://ok.example", "--mobile", "--json"], "health-speed").ok("speed")
    snap = list((ok.ws / "seo" / "health").glob("speed-*-mobile.json"))
    check(snap, "no snapshot for success")
    data = json.loads(read(snap[0]))
    res = data["results"][0] if "results" in data else data
    check(isinstance(res.get("performance"), (int, float)) and res["performance"] > 1, "scores missing or not 0-100")
    o = Run([S["speed"], "https://origin.example", "--mobile", "--json"], "health-speed").ok("speed origin")
    check(o.json()["results"][0].get("field_data_scope") == "origin", "origin fallback not labelled")


def g15_crawl():
    """health-crawl: redirect chain, reversed-attr meta ok, index followed, count right."""
    r = Run([S["crawl"], "crawl.example", "--json"], "health-crawl").ok("crawl")
    d = r.json()
    check(d["summary"]["redirect_chains"] >= 1, "redirect chain not detected")
    check(d["summary"]["missing_description"] == 0, "attribute-reversed meta flagged as missing")
    check(any("sitemap-1.xml" in c["url"] for c in r.calls()), "sitemap index not followed")
    check(d.get("pages_checked") == 4, f"pages_checked = {d.get('pages_checked')}")
    check(d["summary"]["broken"] == 1, "404 page not reported broken")


def g16_images():
    """health-images: lazy LCP flagged, missing alt counted, zero-image page is 0."""
    r = Run([S["images"], "img.example", "--json"], "health-images").ok("images")
    d = r.json()
    check(d["summary"]["lazy_lcp"] >= 1, "lazy first image not flagged")
    check(d["summary"]["missing_alt"] >= 1, "missing alt not counted")
    zero = [p for p in d["pages"] if p["page"].endswith("/p2")]
    check(zero and zero[0]["image_count"] == 0, f"zero-image page count: {zero}")
    check(d["summary"]["heavy_legacy_format"] == 1, "heavy PNG rule wrong (small logo flagged or big chart missed)")


def g17_generate():
    """generate.sh: tier map, dry-run, spend gate, guards, failure paths, polling."""
    m = Run([S["models"], "--json"]).ok("models")
    tiers = m.json()
    check(tiers["openai"] == {"standard": "gpt-image-2.6-flare", "premium": "gpt-image-2.6-sunburst"}, f"openai tiers {tiers['openai']}")
    check(tiers["replicate"]["standard"] == "google/nano-banana-2.1", "replicate standard tier")
    check(tiers["replicate"]["premium"].startswith("google/nano-banana-pro"), "replicate premium tier")
    g = S["generate"]
    base = [g, "--style", "social_card", "--headline", "Ship weekly"]
    d = Run(base + ["--dry-run"], env={"OPENAI_API_KEY": "fx"}).ok("dry-run")
    check(len(d.calls()) == 0, "dry-run made HTTP calls")
    out = lambda r, n="o.png": r.dir / n  # noqa: E731
    n = Run(base + ["--output", "o.png"], "images-openai", env={"OPENAI_API_KEY": "fx"})
    check(n.rc != 0 and len(n.calls()) == 0 and not out(n).exists(), "live call without --yes was not refused")
    v = Run(base + ["--variations", "9", "--dry-run"])
    check(v.rc != 0, "--variations 9 accepted")
    y = Run(base + ["--output", "o.png", "--yes"], "images-openai", env={"OPENAI_API_KEY": "fx"}).ok("openai")
    check(out(y).exists() and read_bytes(out(y))[:8] == b"\x89PNG\r\n\x1a\n", "openai b64 image not saved")
    rep = {"REPLICATE_API_TOKEN": "fx", "OPENAI_API_KEY": None, "SEO_KIT_POLL_ATTEMPTS": "3"}
    rb = base + ["--provider", "replicate", "--output", "r.png", "--yes"]
    for fmap in ("images-replicate-failed", "images-replicate-402"):
        f = Run(rb, fmap, env=rep)
        check(f.rc != 0, f"{fmap} exited 0")
        check(not out(f, "r.png").exists(), f"{fmap} left an output file")
    p = Run(rb, "images-replicate-poll", env=rep).ok("poll on last attempt")
    check(out(p, "r.png").exists(), "poll success on last attempt not saved")
    check("timed out" not in (p.out + p.err).lower(), "poll success reported as timeout")
    h = Run([g, "--style", "social_card", "--headline", "Grew 40% in a year", "--dry-run"])
    check(h.rc != 0 and "claim-source" in h.err, "number in headline without --claim-source not refused")
    h2 = Run([g, "--style", "social_card", "--headline", "Grew 40% in a year", "--claim-source", "growth-2026", "--dry-run"])
    h2.ok("headline with claim source")
    pr = Run([g, "--style", "social_card", "--preset", "has-hyphen", "--headline", "x", "--dry-run"])
    check("jq: error" not in pr.err and "not found" in pr.err, f"hyphenated preset broke: {pr.err[-200:]}")


def read_bytes(p: Path) -> bytes:
    try:
        return p.read_bytes()
    except Exception:
        return b""


def g18_claims():
    """claims-check: good draft passes, fabricated draft lists each planted violation."""
    facts = str(FIX / "drafts" / "facts.md")
    g = Run([S["claims"], str(FIX / "drafts" / "good.md"), "--facts", facts])
    check(g.rc == 0, f"good.md exit {g.rc}: {g.out[-400:]}")
    b = Run([S["claims"], str(FIX / "drafts" / "fabricated.md"), "--facts", facts, "--json"])
    check(b.rc == 1, f"fabricated.md exit {b.rc}")
    rep = b.json()
    errs = rep.get("errors", [])
    rules = {e["rule"] for e in errs}
    text = json.dumps(errs).lower()
    check("unsourced-claim" in rules and "study" in text, "study claim not flagged")
    check("$" in text, "unsourced dollar figure not flagged")
    check("placeholder" in rules, "leftover placeholder not flagged")
    check({"uncited-url", "unknown-fact"} & rules, "invented citation not flagged")


def g19_doctor():
    """doctor: deps, GSC none, no calls without --probe, balance with --probe."""
    r = Run(["doctor.sh", "--json"], "doctor", env=NO_CREDS).ok("doctor")
    d = r.json()
    check(d["deps"]["jq"] and d["deps"]["python3"], "deps not reported")
    check(d["gsc"]["backend"] == "none", f"gsc backend {d['gsc']['backend']}")
    check(d.get("missing"), "nothing reported missing without creds")
    check(len(r.calls()) == 0, "doctor made calls without --probe")
    c = Run(["doctor.sh", "--json"], "doctor").ok("doctor creds")
    check(len(c.calls()) == 0, "doctor made calls without --probe (creds set)")
    p = Run(["doctor.sh", "--probe", "--json"], "doctor").ok("doctor --probe")
    dp = p.json()
    check(dp["dataforseo"]["balance_usd"] == 42.17, f"balance {dp['dataforseo']['balance_usd']}")
    check(dp["gsc"]["probe"]["ok"] is True, "gsc probe")


def g20_install():
    """install/uninstall: 6 skills with vendored lib, --codex, dry-run, never touch others."""
    tgt = Path(tempfile.mkdtemp(dir=TMP_ROOT)) / "skills"
    dr = Run(["install.sh", "--dry-run", "--target", str(tgt)]).ok("install --dry-run")
    for s in SKILLS:
        check(s in dr.out, f"dry-run doesn't list {s}")
    check("seo-common.sh" in dr.out, "dry-run doesn't mention the vendored lib")
    check(not tgt.exists(), "dry-run created the target")
    codex = Path(tempfile.mkdtemp(dir=TMP_ROOT)) / "codex"
    i = Run(["install.sh", "--target", str(tgt), "--codex"], env={"CODEX_HOME": str(codex)}).ok("install")
    for base in (tgt, codex / "skills"):
        for s in SKILLS:
            check((base / s / "SKILL.md").is_file(), f"{base}/{s}/SKILL.md missing")
            lib = base / s / "scripts" / "lib" / "seo-common.sh"
            check(lib.is_file() and os.stat(lib).st_mode & stat.S_IXUSR, f"{lib} missing or not executable")
    # an installed skill runs standalone (vendored lib)
    inst = Run([str(tgt / "seo-forge" / "scripts" / "claims-check.sh"), str(FIX / "drafts" / "good.md"),
                "--facts", str(FIX / "drafts" / "facts.md")])
    check(inst.rc == 0, f"installed claims-check failed: {inst.err[-200:]}")
    (tgt / "someone-elses-skill").mkdir()
    (tgt / "someone-elses-skill" / "SKILL.md").write_text("x")
    u = Run(["uninstall.sh", "--target", str(tgt)]).ok("uninstall")
    left = sorted(p.name for p in tgt.iterdir())
    check(left == ["someone-elses-skill"], f"after uninstall: {left}")
    del i, u


DOC_ENV = re.compile(r"\b(SEO_KIT_[A-Z0-9_]+|DATAFORSEO_[A-Z]+|GSC_ACCESS_TOKEN|PAGESPEED_API_KEY|OPENAI_API_KEY|REPLICATE_API_TOKEN)\b")
DOC_PATH = re.compile(r"(?<![\w/.-])((?:\./)?(?:skills/[\w.-]+/)?(?:scripts/)?[\w.-]+\.(?:sh|py))\b")


def g21_docs():
    """Docs: referenced scripts exist, env vars are in .env.example, no ~$50/month."""
    docs = [ROOT / "README.md", ROOT / "SETUP.md", ROOT / "AGENTS.md"] + [ROOT / "skills" / s / "SKILL.md" for s in SKILLS]
    env_example = read(ROOT / ".env.example")
    all_scripts = {p.name for p in shell_scripts()} | {p.name for p in code_files_under("skills", "lib", "evals")}
    for d in docs:
        check(d.exists(), f"missing {d.relative_to(ROOT)}")
        text = read(d)
        check("50/month" not in text, f"'50/month' in {d.relative_to(ROOT)}")
        for var in set(DOC_ENV.findall(text)):
            check(var in env_example, f"{var} (in {d.relative_to(ROOT)}) not in .env.example")
        for ref in set(DOC_PATH.findall(text)):
            ref_clean = ref[2:] if ref.startswith("./") else ref
            candidates = [ROOT / ref_clean, d.parent / ref_clean]
            ok = any(c.exists() for c in candidates) or ("/" not in ref_clean and ref_clean in all_scripts)
            check(ok, f"{d.relative_to(ROOT)} references missing script {ref}")


GROUPS = [g1_static, g2_names_frontmatter, g3_license, g4_cli, g5_discover, g6_monitor, g7_compete, g8_research,
          g9_dfs_post, g10_link_mine, g11_mentions, g12_internal, g13_broken, g14_speed, g15_crawl, g16_images,
          g17_generate, g18_claims, g19_doctor, g20_install, g21_docs]


def main(argv):
    global VERBOSE
    if "-v" in argv:
        VERBOSE = True
        argv = [a for a in argv if a != "-v"]
    only = {int(a) for a in argv if a.isdigit()}
    failures = 0
    try:
        for n, fn in enumerate(GROUPS, 1):
            if only and n not in only:
                continue
            name = f"{n:02d} {fn.__doc__.strip().splitlines()[0]}"
            try:
                note = fn()
                print(f"PASS {name}{note or ''}", flush=True)
            except Fail as exc:
                failures += 1
                print(f"FAIL {name}\n     -> {exc}", flush=True)
            except Exception as exc:  # harness or script crash counts as a failure
                failures += 1
                print(f"FAIL {name}\n     -> {type(exc).__name__}: {exc}", flush=True)
                if VERBOSE:
                    traceback.print_exc()
        shim = read(SHIM_LOG).strip()
        if MISSES:
            failures += 1
            print("FAIL network guard: unmocked requests:\n     " + "\n     ".join(MISSES[:10]))
        elif shim:
            failures += 1
            print(f"FAIL network guard: curl shim fired:\n     {shim[:1000]}")
        else:
            print("PASS network guard: no direct curl, no unmocked request")
    finally:
        if not os.environ.get("SEO_KIT_EVALS_KEEP"):
            shutil.rmtree(TMP_ROOT, ignore_errors=True)
    total = len(only) if only else len(GROUPS)
    print(f"\n{total - min(failures, total)}/{total} groups passed" if failures == 0 else f"\n{failures} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
