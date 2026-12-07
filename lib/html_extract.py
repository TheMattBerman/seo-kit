#!/usr/bin/env python3
"""html_extract.py: stdlib-only HTML / sitemap parsing for SEO Kit.

Run with `python3 -I` (isolated mode). Replaces the old Perl-regex grep parsing,
which needed GNU grep and broke on attribute order.

Commands (all print JSON to stdout):
  links BASE_URL HTML_FILE   absolute http(s) links, resolved against BASE_URL
  meta HTML_FILE             title, description, canonical, robots,
                             mixed_content (http:// subresources on the page)
  imgs HTML_FILE             [{src, alt, width, height, loading, fetchpriority}]
  sitemap XML_FILE           {type: urlset|sitemapindex|unknown, locs: [...]}
"""
import json
import re
import sys
from html.parser import HTMLParser
from urllib.parse import urljoin, urldefrag


class _Collector(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.links = []
        self.imgs = []
        self.title = None
        self._in_title = False
        self._title_buf = []
        self.meta = {}
        self.canonical = None
        self.mixed = 0
        self.base_href = None

    def handle_starttag(self, tag, attrs):
        a = {k.lower(): (v if v is not None else "") for k, v in attrs}
        if tag == "a" and "href" in a:
            self.links.append(a["href"])
        elif tag == "base" and a.get("href") and self.base_href is None:
            self.base_href = a["href"]
        elif tag == "title" and self.title is None:
            self._in_title = True
        elif tag == "meta":
            name = (a.get("name") or a.get("property") or "").strip().lower()
            if name and name not in self.meta:
                self.meta[name] = a.get("content", "")
        elif tag == "link":
            rels = (a.get("rel") or "").lower().split()
            if "canonical" in rels and self.canonical is None:
                self.canonical = a.get("href", "")
            if "stylesheet" in rels and a.get("href", "").startswith("http://"):
                self.mixed += 1
        if tag == "img":
            self.imgs.append({
                "src": a.get("src") or a.get("data-src") or "",
                "alt": a.get("alt") if "alt" in a else None,
                "width": a.get("width") or None,
                "height": a.get("height") or None,
                "loading": (a.get("loading") or "").lower() or None,
                "fetchpriority": (a.get("fetchpriority") or "").lower() or None,
            })
        if tag in ("img", "script", "iframe", "video", "audio", "source") and a.get("src", "").startswith("http://"):
            self.mixed += 1

    def handle_endtag(self, tag):
        if tag == "title" and self._in_title:
            self._in_title = False
            self.title = "".join(self._title_buf).strip()

    def handle_data(self, data):
        if self._in_title:
            self._title_buf.append(data)


def _parse(path):
    with open(path, "rb") as fh:
        raw = fh.read()
    text = raw.decode("utf-8", errors="replace")
    c = _Collector()
    try:
        c.feed(text)
        c.close()
    except Exception:  # malformed HTML: keep whatever was collected
        pass
    return c


def cmd_links(base, path):
    c = _parse(path)
    base = urljoin(base, c.base_href) if c.base_href else base
    out, seen = [], set()
    for href in c.links:
        href = href.strip()
        if not href or href.startswith("#"):
            continue
        low = href.lower()
        if low.startswith(("javascript:", "mailto:", "tel:", "data:")):
            continue
        absu = urldefrag(urljoin(base, href))[0]
        if not absu.lower().startswith(("http://", "https://")):
            continue
        if absu not in seen:
            seen.add(absu)
            out.append(absu)
    return out


def cmd_meta(path):
    c = _parse(path)
    return {
        "title": c.title if c.title else None,
        "description": c.meta.get("description") or None,
        "canonical": c.canonical or None,
        "robots": c.meta.get("robots") or None,
        "mixed_content": c.mixed,
    }


def cmd_imgs(path):
    return _parse(path).imgs


def cmd_sitemap(path):
    with open(path, "rb") as fh:
        text = fh.read().decode("utf-8", errors="replace")
    head = text[:2000].lower()
    if "<sitemapindex" in head:
        kind = "sitemapindex"
    elif "<urlset" in head:
        kind = "urlset"
    else:
        kind = "unknown"
    locs = [m.strip() for m in re.findall(r"<loc>\s*(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?\s*</loc>", text, re.S | re.I)]
    locs = [l.replace("&amp;", "&") for l in locs if l]
    return {"type": kind, "locs": locs}


def main(argv):
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0 if len(argv) >= 2 else 2
    cmd, args = argv[1], argv[2:]
    try:
        if cmd == "links" and len(args) == 2:
            res = cmd_links(args[0], args[1])
        elif cmd == "meta" and len(args) == 1:
            res = cmd_meta(args[0])
        elif cmd == "imgs" and len(args) == 1:
            res = cmd_imgs(args[0])
        elif cmd == "sitemap" and len(args) == 1:
            res = cmd_sitemap(args[0])
        else:
            print("usage: html_extract.py links BASE FILE | meta FILE | imgs FILE | sitemap FILE", file=sys.stderr)
            return 2
    except OSError as exc:
        print(f"html_extract: {exc}", file=sys.stderr)
        return 1
    json.dump(res, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
