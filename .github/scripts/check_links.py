"""Checks every relative link, image and anchor in the repository's Markdown files.

The guide is split over README.md and docs/, so a renamed heading or a moved file breaks links
that no other check sees. Anchors are computed the way GitHub makes them from headings.

Usage: python3 .github/scripts/check_links.py .
"""
import os
import re
import sys

REPO = os.path.abspath(sys.argv[1])
LINK = re.compile(r"\]\(([^)\s]+)\)|<img[^>]*src=\"([^\"]+)\"")


def slug(text):
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = text.replace("`", "").strip().lower()
    return re.sub(r"[^\w\- ]", "", text).replace(" ", "-")


def anchors(path):
    out, fence = set(), False
    for line in open(path, encoding="utf-8"):
        if line.startswith("```"):
            fence = not fence
        m = re.match(r"(#{1,6}) (.*)", line)
        if m and not fence:
            out.add(slug(m.group(2)))
    return out


bad = 0
for root, dirs, files in os.walk(REPO):
    dirs[:] = [d for d in dirs if d not in (".git", "node_modules")]
    for name in files:
        if not name.endswith(".md"):
            continue
        f = os.path.join(root, name)
        fence = False
        for n, line in enumerate(open(f, encoding="utf-8"), 1):
            if line.startswith("```"):
                fence = not fence
            if fence:
                continue
            for m in LINK.finditer(line):
                t = m.group(1) or m.group(2)
                if re.match(r"[a-z]+:", t):
                    continue
                path, _, anchor = t.partition("#")
                target = os.path.normpath(os.path.join(root, path)) if path else f
                where = f"{os.path.relpath(f, REPO)}:{n}"
                if not os.path.exists(target):
                    print(f"{where}: no such file: {t}")
                    bad += 1
                elif anchor and target.endswith(".md") and anchor not in anchors(target):
                    print(f"{where}: no such anchor: {t}")
                    bad += 1
print(f"{bad} broken links")
sys.exit(1 if bad else 0)
