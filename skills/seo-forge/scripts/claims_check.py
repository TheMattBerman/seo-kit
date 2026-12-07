#!/usr/bin/env python3
"""claims_check.py: deterministic factual-claims linter for seo-forge drafts.

Called by claims-check.sh (python3 -I). Exit 0 = no errors, 1 = errors,
2 = usage problem.

Errors (block "done"):
  unsourced-claim     a sentence with a number-shaped claim (N%, $N, 10x, 40K,
                      "N companies/clients/...", study, survey, according to)
                      and no inline citation link, [^fact-id] reference, or
                      placeholder
  uncited-url         a claim cites a URL that isn't in frontmatter `sources`
                      (only cite pages you actually fetched)
  bad-link            an inline citation that isn't an http(s) URL
  placeholder         leftover [NEEDS SOURCE ...] / [EXPERIENCE ANCHOR ...]
  bad-source-url      a frontmatter `sources` URL that isn't well-formed
  unknown-fact        [^fact-id] not found in facts.md (with --facts)
  private-fact        [^fact-id] marked `public: no` in facts.md
Warnings:
  em-dash, banned-word, meta-too-long (>160 chars), status-not-draft
"""
import json
import re
import sys

CLAIM_PATTERNS = [
    (re.compile(r"\d+(?:\.\d+)?\s?%"), "percentage"),
    (re.compile(r"\$\s?\d"), "dollar figure"),
    (re.compile(r"\b\d+(?:\.\d+)?(?:k|K|M|B|x)\b"), "scaled number"),
    (re.compile(r"\b\d[\d,]*\s+(?:companies|brands|accounts|clients|customers|users|businesses|"
                r"marketers|teams|sites|websites|founders|agencies|stores|people|respondents)\b", re.I), "count of entities"),
    (re.compile(r"\b(?:study|studies|survey|surveyed|according to|research shows|data shows)\b", re.I), "study/survey reference"),
]
LINK = re.compile(r"\[([^\]]*)\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
FACT_REF = re.compile(r"\[\^([A-Za-z0-9_.-]+)\]")
PLACEHOLDER = re.compile(r"\[(NEEDS SOURCE|EXPERIENCE ANCHOR)\b[^\]]*\]")
URL_OK = re.compile(r"^https?://[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(:\d+)?(/[^\s]*)?$")
BANNED = [
    "leverage", "harness", "cutting-edge", "innovative", "revolutionary", "game-changer", "game changer",
    "robust", "streamline", "facilitate", "comprehensive", "utilize", "delve", "landscape", "tapestry",
    "myriad", "nuanced", "seamless", "unlock", "unleash", "crucial",
    "in today's fast-paced world", "it's worth noting", "it's important to note", "let's dive in",
    "without further ado",
]
SENT_SPLIT = re.compile(r"(?<=[.!?])\s+(?=[A-Z0-9\[\"(*_])")


def parse_frontmatter(lines):
    if not lines or lines[0].strip() != "---":
        return {}, [], 0
    end = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end = i
            break
    if end is None:
        return {}, [], 0
    fm, sources, in_sources = {}, [], False
    for i in range(1, end):
        line = lines[i]
        m = re.match(r"^([A-Za-z_][\w-]*):\s*(.*)$", line)
        if m and not line.startswith((" ", "\t", "-")):
            key, val = m.group(1), m.group(2).strip()
            fm[key] = val.strip("\"'")
            in_sources = key == "sources"
            if in_sources and val.startswith("["):
                for u in re.findall(r"url:\s*[\"']?([^\"',}\s]+)", val):
                    sources.append((u, i + 1))
            continue
        if in_sources:
            for u in re.findall(r"url:\s*[\"']?([^\"',}\s]+)", line):
                sources.append((u, i + 1))
    return fm, sources, end + 1


def load_facts(path):
    facts = {}
    with open(path, encoding="utf-8") as fh:
        for raw in fh:
            m = re.match(r"^\s*-\s*\[([A-Za-z0-9_.-]+)\]\s*(.*)$", raw)
            if not m:
                continue
            fid, rest = m.group(1), m.group(2)
            pub = re.search(r"public:\s*(yes|anonymized|no)", rest, re.I)
            facts[fid] = (pub.group(1).lower() if pub else "unknown")
    return facts


def check(path, facts_path=None):
    text = open(path, encoding="utf-8").read()
    lines = text.splitlines()
    fm, sources, body_start = parse_frontmatter(lines)
    facts = load_facts(facts_path) if facts_path else None
    errors, warnings = [], []

    def err(line, rule, msg, snippet=""):
        errors.append({"line": line, "rule": rule, "message": msg, "text": snippet.strip()[:160]})

    def warn(line, rule, msg, snippet=""):
        warnings.append({"line": line, "rule": rule, "message": msg, "text": snippet.strip()[:160]})

    source_urls = set()
    for url, ln in sources:
        if URL_OK.match(url):
            source_urls.add(url.rstrip("/"))
        else:
            err(ln, "bad-source-url", f"sources URL is not a well-formed http(s) URL: {url}", url)

    if fm.get("status", "").lower() != "draft":
        warn(1, "status-not-draft", "frontmatter should say `status: draft` until a human approves it")
    meta = fm.get("meta_description", "")
    if len(meta) > 160:
        warn(1, "meta-too-long", f"meta_description is {len(meta)} chars (keep it under 160)")

    in_code = False
    for idx in range(body_start, len(lines)):
        ln = idx + 1
        line = lines[idx]
        if line.strip().startswith("```"):
            in_code = not in_code
            continue
        if in_code or not line.strip():
            continue
        if re.match(r"^\s*\[\^[^\]]+\]:", line):  # footnote definition
            continue
        if "—" in line:
            warn(ln, "em-dash", "em dash (voice rules: use a comma, period or colon)", line)
        low = line.lower()
        for word in BANNED:
            if re.search(r"(?<![\w-])" + re.escape(word) + r"(?![\w-])", low):
                warn(ln, "banned-word", f"voice rules ban '{word}'", line)
        for m in PLACEHOLDER.finditer(line):
            err(ln, "placeholder", "placeholder left in draft: not ready to publish until it is filled or cut", m.group(0))
        for sent in SENT_SPLIT.split(line):
            kinds = [label for rx, label in CLAIM_PATTERNS if rx.search(sent)]
            links = [u for _, u in LINK.findall(sent)]
            refs = FACT_REF.findall(sent)
            for u in links:
                if not URL_OK.match(u):
                    err(ln, "bad-link", f"citation link is not an http(s) URL: {u}", sent)
            if facts is not None:
                for r in refs:
                    if r not in facts:
                        err(ln, "unknown-fact", f"[^{r}] is not in facts.md", sent)
                    elif facts[r] == "no":
                        err(ln, "private-fact", f"[^{r}] is marked public: no in facts.md", sent)
            if not kinds:
                continue
            if PLACEHOLDER.search(sent) or refs:
                continue
            good_links = [u for u in links if URL_OK.match(u)]
            if not good_links:
                err(ln, "unsourced-claim",
                    f"{', '.join(kinds)} with no source: add a fetched citation, a [^fact-id] from facts.md, or a [NEEDS SOURCE] placeholder",
                    sent)
                continue
            if source_urls and not any(u.rstrip("/") in source_urls for u in good_links):
                err(ln, "uncited-url", "claim cites a URL that is not in frontmatter `sources` (only cite pages you fetched)", sent)
            elif not source_urls:
                err(ln, "uncited-url", "claim cites a URL but frontmatter `sources` has no valid URLs (only cite pages you fetched)", sent)
    return {"file": path, "ok": not errors, "errors": errors, "warnings": warnings}


def main(argv):
    args = argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print("usage: claims-check.sh DRAFT.md [--facts brand/facts.md] [--json]")
        print(__doc__)
        return 0 if args else 2
    as_json = False
    facts = None
    draft = None
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--json":
            as_json = True
        elif a == "--facts":
            if i + 1 >= len(args):
                print("--facts needs a path", file=sys.stderr)
                return 2
            facts = args[i + 1]
            i += 1
        elif a.startswith("-"):
            print(f"Unknown option: {a}", file=sys.stderr)
            return 2
        elif draft is None:
            draft = a
        else:
            print("only one draft per run", file=sys.stderr)
            return 2
        i += 1
    if draft is None:
        print("usage: claims-check.sh DRAFT.md [--facts brand/facts.md] [--json]", file=sys.stderr)
        return 2
    try:
        res = check(draft, facts)
    except OSError as exc:
        print(f"claims-check: {exc}", file=sys.stderr)
        return 2
    if as_json:
        json.dump(res, sys.stdout, indent=2)
        print()
    else:
        for e in res["errors"]:
            print(f"ERROR  line {e['line']}  {e['rule']}: {e['message']}\n         > {e['text']}")
        for w in res["warnings"]:
            print(f"WARN   line {w['line']}  {w['rule']}: {w['message']}")
        print(f"\n{draft}: {len(res['errors'])} error(s), {len(res['warnings'])} warning(s). "
              + ("OK to hand to the user for review." if res["ok"] else "NOT ready: fix or placeholder every error and show the user."))
    return 0 if res["ok"] else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
