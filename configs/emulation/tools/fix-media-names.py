#!/usr/bin/env python3
"""Audit ES-DE artwork for every game and fix name mismatches.

ES-DE finds media at  media/<kind>/<subfolders>/<name>.<ext>  where <name> is the
file name WITHOUT extension for files, but the FULL name for directories treated as
games (e.g. "Day of the Tentacle.scummvm", "Demon's Souls (Europe).ps3") — see
Utils::FileSystem::getStem(), which skips directories. Scrapers/other frontends name
those without the extension, so ES-DE shows no art. This copies the media to the name
ES-DE expects (copy, not symlink: exFAT drives can't hold symlinks).

Usage: python3 -I fix-media-names.py <roms_dir> [--apply]
Without --apply: report only. Prints games still missing art per system at the end.
"""
import os, shutil, sys
import xml.etree.ElementTree as ET

ROMS = sys.argv[1]
APPLY = "--apply" in sys.argv
IMG = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg")
VID = (".mp4", ".mkv", ".avi", ".webm", ".mov", ".wmv", ".mpg", ".mpeg")
KINDS = ["covers", "screenshots", "titlescreens", "miximages", "marquees", "3dboxes",
         "backcovers", "fanart", "physicalmedia", "videos"]
ES_SYSTEMS = os.environ.get("ESDE_SYSTEMS_XML", "/usr/share/es-de/resources/systems/linux/es_systems.xml")
CUSTOM = os.environ.get("ESDE_CUSTOM_SYSTEMS_XML", os.path.expanduser("~/ES-DE/custom_systems/es_systems.xml"))

exts = {}
for f in (ES_SYSTEMS, CUSTOM):
    if os.path.exists(f):
        for s in ET.parse(f).getroot().iter("system"):
            exts[s.findtext("name")] = {e.lower() for e in (s.findtext("extension") or "").split()}


def find(mdir, kind, sub, name):
    base = os.path.join(mdir, kind, sub, name)
    for e in (VID if kind == "videos" else IMG):
        if os.path.exists(base + e):
            return base + e
    return None


copied, missing_report = 0, []
for system in sorted(os.listdir(ROMS)):
    sdir = os.path.join(ROMS, system)
    if system.startswith("_") or system == "bios" or system not in exts or not os.path.isdir(sdir):
        continue
    mdir = os.path.join(sdir, "media")
    hidden = set()
    gl = os.path.join(sdir, "gamelist.xml")
    if os.path.isfile(gl):
        for g in ET.parse(gl).getroot():
            if g.findtext("hidden") == "true":
                hidden.add(os.path.normpath(g.findtext("path") or ""))

    # walk games the way ES-DE does: entries with a system extension (files or dirs),
    # descending into plain folders
    games = []
    stack = [""]
    while stack:
        rel = stack.pop()
        for e in sorted(os.listdir(os.path.join(sdir, rel))):
            if e.startswith(".") or (rel == "" and e in ("media", "gamelist.xml")):
                continue
            p = os.path.join(rel, e)
            full = os.path.join(sdir, p)
            ext = os.path.splitext(e)[1].lower()
            if ext in exts[system]:
                games.append((rel, e, os.path.isdir(full)))
            elif os.path.isdir(full):
                stack.append(p)

    missing = []
    for rel, e, is_dir in games:
        if os.path.normpath(os.path.join(rel, e)) in hidden:
            continue
        es_name = e if is_dir else os.path.splitext(e)[0]
        alt = os.path.splitext(e)[0] if is_dir else None
        for kind in KINDS:
            if find(mdir, kind, rel, es_name) or not alt:
                continue
            src = find(mdir, kind, rel, alt)
            if src:
                dst = os.path.join(mdir, kind, rel, es_name + os.path.splitext(src)[1])
                if APPLY:
                    shutil.copy2(src, dst)
                copied += 1
        if not any(find(mdir, k, rel, es_name) or (not APPLY and alt and find(mdir, k, rel, alt))
                   for k in ("covers", "screenshots", "titlescreens", "miximages")):
            missing.append(os.path.join(rel, e))
    if missing:
        missing_report.append((system, len(games), missing))

print(f"{'copied' if APPLY else 'would copy'} {copied} media files to ES-DE folder-game names")
for system, n, miss in missing_report:
    print(f"{system:14} {len(miss):4}/{n:<5} without art  e.g. {miss[:3]}")
print("TOTAL games without any art:", sum(len(m) for _, _, m in missing_report))
