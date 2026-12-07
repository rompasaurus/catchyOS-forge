#!/usr/bin/env python3
"""Fill missing arcade artwork (covers/screenshots/titlescreens/marquees) from libretro-thumbnails.

Usage: python3 -I fetch-arcade-art.py <roms_dir> <thumbs_list_dir>
  thumbs_list_dir holds <Repo>.list files (git ls-tree output of libretro-thumbnails repos).
Matching uses the DAT name recorded in each system's _manifest.csv (dat_verified_as),
then falls back to the title without parentheticals. Never overwrites existing files.
"""
import csv, os, re, sys, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

ROMS, LISTS = sys.argv[1], sys.argv[2]
REPOS = ["MAME", "FBNeo_-_Arcade_Games", "SNK_-_Neo_Geo"]
KINDS = {"covers": "Named_Boxarts", "screenshots": "Named_Snaps",
         "titlescreens": "Named_Titles", "marquees": "Named_Logos"}
SYSTEMS = ["mame", "fbneo", "arcade", "neogeo", "mame-mame4all"]

def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())

def sanitize(n):
    for ch in '&*/:`<>?\\|"':
        n = n.replace(ch, "_")
    return n

# index: kind -> {exact name: (repo, path)}, kind -> {normalized base title: (repo, path)}
exact, base = {k: {} for k in KINDS.values()}, {k: {} for k in KINDS.values()}
for repo in REPOS:
    p = os.path.join(LISTS, repo + ".list")
    if not os.path.exists(p):
        continue
    for line in open(p, encoding="utf-8"):
        line = line.rstrip("\n")
        folder, _, fn = line.partition("/")
        if folder not in exact or not fn.endswith(".png"):
            continue
        name = fn[:-4]
        exact[folder].setdefault(name, (repo, line))
        base[folder].setdefault(norm(re.sub(r"\s*\(.*$", "", name)), (repo, line))

jobs = []
for s in SYSTEMS:
    man = os.path.join(ROMS, s, "_manifest.csv")
    if not os.path.exists(man):
        continue
    for row in csv.DictReader(open(man, encoding="utf-8")):
        stem = os.path.splitext(row["file"])[0]
        dat = sanitize(row.get("dat_verified_as") or "")
        title = row.get("title") or ""
        for kind, folder in KINDS.items():
            dest = os.path.join(ROMS, s, "media", kind, stem + ".png")
            if os.path.exists(dest):
                continue
            hit = exact[folder].get(dat) if dat else None
            if not hit:
                hit = base[folder].get(norm(re.sub(r"\s*\(.*$", "", dat))) if dat else None
            if not hit and title:
                hit = base[folder].get(norm(re.sub(r"\s*\(.*$", "", sanitize(title))))
            if hit:
                jobs.append((s, kind, dest, hit))

def fetch(job):
    s, kind, dest, (repo, path) = job
    url = f"https://raw.githubusercontent.com/libretro-thumbnails/{repo}/master/{urllib.parse.quote(path)}"
    try:
        data = urllib.request.urlopen(url, timeout=30).read()
        if not data.startswith(b"\x89PNG"):
            return (s, kind, False)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        tmp = dest + ".part"
        with open(tmp, "wb") as f:
            f.write(data)
        os.replace(tmp, dest)
        return (s, kind, True)
    except Exception:
        return (s, kind, False)

print(f"{len(jobs)} images to fetch")
stats = {}
with ThreadPoolExecutor(16) as ex:
    for s, kind, ok in ex.map(fetch, jobs):
        k = (s, kind, ok)
        stats[k] = stats.get(k, 0) + 1
for (s, kind, ok), n in sorted(stats.items()):
    print(f"{s:14} {kind:13} {'ok' if ok else 'FAILED':6} {n}")
