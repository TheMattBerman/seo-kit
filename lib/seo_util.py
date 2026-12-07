#!/usr/bin/env python3
"""seo_util.py: small stdlib helpers for SEO Kit's bash scripts.

Run with `python3 -I`. Things bash 3.2 + BSD tools can't do portably.

Commands:
  date-offset YYYY-MM-DD DAYS        date minus DAYS
  days-between FROM TO               whole days from FROM to TO
  config-get FILE KEY                YAML-subset reader: scalar -> one line,
                                     list -> one item per line, missing -> nothing
  robots ROBOTS_FILE UA URL          prints allow | deny (empty file = allow)
  normalize URL [--keep-query]       canonical comparison key for a URL
  graph DOMAIN PAGES_JSON [--keep-query]
                                     PAGES_JSON = {"page_url": ["link", ...]}
                                     -> inbound/outbound counts, orphans, thin
  b64-to-file JSON_FILE OUT_FILE     write base64 .data[0].b64_json to OUT_FILE
  image-ok FILE                      exit 0 if FILE starts with PNG/JPEG/WebP/GIF bytes
"""
import base64
import datetime as dt
import json
import sys
import urllib.robotparser
from urllib.parse import urlsplit, urlunsplit


def date_offset(day, n):
    d = dt.date.fromisoformat(day) - dt.timedelta(days=int(n))
    return d.isoformat()


def days_between(a, b):
    return (dt.date.fromisoformat(b) - dt.date.fromisoformat(a)).days


def _scalar(v):
    v = v.strip()
    if "#" in v and not v.startswith(("'", '"')):
        v = v.split(" #", 1)[0].strip()
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "'\"":
        v = v[1:-1]
    return v


def config_get(path, key):
    """Tiny YAML subset: top-level `key: value`, `key: [a, b]`, or
    `key:` followed by `  - item` lines. Enough for seo/config.yaml."""
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except OSError:
        return []
    for i, line in enumerate(lines):
        if line.startswith((" ", "\t", "#")) or ":" not in line:
            continue
        k, _, v = line.partition(":")
        if k.strip() != key:
            continue
        v = v.strip()
        if v.startswith("["):
            inner = v.strip("[]")
            return [x for x in (_scalar(p) for p in inner.split(",")) if x]
        if v and not v.startswith("#"):
            s = _scalar(v)
            return [s] if s else []
        items = []
        for nxt in lines[i + 1:]:
            if not nxt.strip() or nxt.strip().startswith("#"):
                continue
            if not nxt.startswith((" ", "\t")):
                break
            st = nxt.strip()
            if st.startswith("- "):
                s = _scalar(st[2:])
                if s:
                    items.append(s)
        return items
    return []


def robots(path, ua, url):
    rp = urllib.robotparser.RobotFileParser()
    try:
        rp.parse(open(path, encoding="utf-8", errors="replace").read().splitlines())
    except OSError:
        return "allow"
    return "allow" if rp.can_fetch(ua, url) else "deny"


def normalize(url, keep_query=False):
    p = urlsplit(url.strip())
    host = (p.hostname or "").lower()
    if host.startswith("www."):
        host = host[4:]
    path = p.path or "/"
    if len(path) > 1 and path.endswith("/"):
        path = path.rstrip("/") or "/"
    query = p.query if keep_query else ""
    return urlunsplit(("https", host, path, query, ""))


def _host_key(domain):
    d = domain.lower().strip()
    for pre in ("https://", "http://", "sc-domain:"):
        if d.startswith(pre):
            d = d[len(pre):]
    d = d.split("/")[0]
    return d[4:] if d.startswith("www.") else d


def graph(domain, pages_path, keep_query=False):
    pages = json.load(open(pages_path, encoding="utf-8"))
    site = _host_key(domain)
    keys = {}
    for page in pages:
        keys.setdefault(normalize(page, keep_query), page)
    inbound = {k: set() for k in keys}
    outbound = {}
    for page, links in pages.items():
        src = normalize(page, keep_query)
        targets = set()
        for link in links:
            if _host_key(urlsplit(link).hostname or "") != site:
                continue
            dst = normalize(link, keep_query)
            if dst == src:
                continue  # self-links don't count
            targets.add(dst)
        outbound[src] = len(targets)
        for dst in targets:
            if dst in inbound:
                inbound[dst].add(src)
    rows = [{"page": k, "inbound": len(inbound[k]), "outbound": outbound.get(k, 0)} for k in keys]
    rows.sort(key=lambda r: (r["inbound"], r["page"]))
    return {
        "pages_crawled": len(keys),
        "orphans": [r["page"] for r in rows if r["inbound"] == 0],
        "thin": [r for r in rows if 0 < r["inbound"] < 3],
        "pages": rows,
    }


def b64_to_file(json_path, out):
    data = json.load(open(json_path, encoding="utf-8"))
    b64 = (data.get("data") or [{}])[0].get("b64_json")
    if not b64:
        return 1
    with open(out, "wb") as fh:
        fh.write(base64.b64decode(b64))
    return 0


def image_ok(path):
    try:
        head = open(path, "rb").read(12)
    except OSError:
        return False
    return (head.startswith(b"\x89PNG") or head.startswith(b"\xff\xd8\xff")
            or head.startswith(b"GIF8") or (head[:4] == b"RIFF" and head[8:12] == b"WEBP"))


def main(argv):
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0 if len(argv) >= 2 else 2
    cmd, a = argv[1], argv[2:]
    kq = "--keep-query" in a
    a = [x for x in a if x != "--keep-query"]
    if cmd == "date-offset" and len(a) == 2:
        print(date_offset(a[0], a[1]))
    elif cmd == "days-between" and len(a) == 2:
        print(days_between(a[0], a[1]))
    elif cmd == "config-get" and len(a) == 2:
        for item in config_get(a[0], a[1]):
            print(item)
    elif cmd == "robots" and len(a) == 3:
        print(robots(*a))
    elif cmd == "normalize" and len(a) == 1:
        print(normalize(a[0], kq))
    elif cmd == "graph" and len(a) == 2:
        json.dump(graph(a[0], a[1], kq), sys.stdout)
        print()
    elif cmd == "b64-to-file" and len(a) == 2:
        return b64_to_file(*a)
    elif cmd == "image-ok" and len(a) == 1:
        return 0 if image_ok(a[0]) else 1
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
