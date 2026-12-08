#!/usr/bin/env python3
"""Swap ROM copies that RetroAchievements doesn't accept for a copy it does.

check-ra-versions.py marks copies RA knows but won't award achievements for: "incompatible"
(wrong dump) and "untested" (RA hasn't verified that dump). RA lists the dumps it does accept
for each game (its public hash library). This looks for one of those among the other copies in
the collection the drive was built from (the folder each copy came from, per _manifest.csv,
plus --extra folders), identified by RA's own hash (RAHasher), and with --apply puts it on the
drive in place of the old copy:

  - the compatible file is copied next to the old one (its own No-Intro/Redump name)
  - gamelist.xml: the game's <path> points to it; metadata and media are kept (media files are
    copied to the new name)
  - _manifest.csv: file, ra_hash_of_copy and retroachievements_game_id updated
  - the old copy moves to <roms>/_replaced/<system>/ (nothing is deleted)

Usage: python -I find-ra-compatible.py <roms> --hasher RAHasher.exe [--status ra-versions.csv]
                                       [--extra DIR ...] [--apply]
"""
import argparse, csv, glob, hashlib, json, os, re, shutil, subprocess, sys, tempfile, time, urllib.request, zipfile

CONSOLE = {"nes": 7, "snes": 3, "gb": 4, "gbc": 6, "gba": 5, "genesis": 1, "mastersystem": 11, "gamegear": 15,
           "n64": 2, "psx": 12, "ps2": 21, "psp": 41, "nds": 18, "pcengine": 8, "pcenginecd": 76, "sega32x": 10,
           "segacd": 9, "saturn": 39, "dreamcast": 40, "gc": 16, "atari2600": 25, "atari7800": 51,
           "atarijaguar": 17, "atarilynx": 13, "ngpc": 14, "colecovision": 44, "apple2": 38}
ROM_EXT = {".nes", ".sfc", ".smc", ".gb", ".gbc", ".gba", ".md", ".gen", ".bin", ".sms", ".gg", ".z64", ".n64",
           ".v64", ".iso", ".chd", ".cue", ".cso", ".nds", ".pce", ".32x", ".a26", ".a78", ".j64", ".jag", ".lnx",
           ".ngc", ".ngp", ".col", ".rvz", ".gcm", ".dsk", ".nib", ".zip", ".7z"}

ap = argparse.ArgumentParser()
ap.add_argument("roms"); ap.add_argument("--hasher", required=True)
ap.add_argument("--status", default=None); ap.add_argument("--extra", nargs="*", default=[])
ap.add_argument("--apply", action="store_true")
a = ap.parse_args()
ROMS = a.roms
STATUS = a.status or os.path.join(ROMS, "ra-versions.csv")
UA = {"User-Agent": "windows-forge/1.0 find-ra-compatible"}


def norm(s):
    s = re.sub(r"\s*[\(\[].*$", "", os.path.splitext(os.path.basename(s))[0])
    s = re.sub(r"^(.*), (The|A|An)\b", r"\2 \1", s)
    return re.sub(r"[^a-z0-9]", "", s.lower().replace("&", "and"))


_lib = {}
def library(console):
    """RA hash library: compatible md5 -> game id."""
    if console not in _lib:
        req = urllib.request.Request(f"https://retroachievements.org/dorequest.php?r=hashlibrary&c={console}", headers=UA)
        _lib[console] = {k.lower(): int(v) for k, v in json.load(urllib.request.urlopen(req, timeout=60)).get("MD5List", {}).items()}
        time.sleep(0.5)
    return _lib[console]


def ra_hash(console, path):
    try:
        out = subprocess.run([a.hasher, str(console), path], capture_output=True, text=True, timeout=300).stdout
    except subprocess.TimeoutExpired:
        return None
    m = re.match(r"\s*([0-9a-f]{32})\b", out)
    return m.group(1) if m else None


def hash_candidate(console, path, tmp):
    """RA hash of a file; for .zip/.7z the single ROM inside is extracted first."""
    if path.lower().endswith(".zip") and console != 27:
        try:
            with zipfile.ZipFile(path) as z:
                names = [n for n in z.namelist() if os.path.splitext(n)[1].lower() in ROM_EXT - {".zip", ".7z"}]
                if len(names) != 1:
                    return None, None
                out = os.path.join(tmp, os.path.basename(names[0]))
                with z.open(names[0]) as s, open(out, "wb") as d:
                    shutil.copyfileobj(s, d)
                return ra_hash(console, out), out
        except (zipfile.BadZipFile, OSError):
            return None, None
    return ra_hash(console, path), path


def source_index(system, man_rows):
    """Every file the drive's copies of this system came from: plain folders, per-game zips and
    members of whole-system archives (path 'archive.zip::member'). -> {norm title: [sources]}"""
    roots = set()
    for r in man_rows.values():
        s = r.get("source", "")
        if "::" in s:
            roots.add(("zip", s.split("::")[0]))
        elif s:
            roots.add(("dir", os.path.dirname(s)))
    idx = {}
    for kind, root in sorted(roots):
        try:
            if kind == "dir":
                names = [os.path.join(root, f) for f in os.listdir(root)]
            else:
                with zipfile.ZipFile(root) as z:
                    names = [root + "::" + n for n in z.namelist() if not n.endswith("/")]
        except (OSError, zipfile.BadZipFile):
            continue
        for p in names:
            if os.path.splitext(p)[1].lower() in ROM_EXT:
                idx.setdefault(norm(p.split("::")[-1]), []).append(p)
    return idx


def fetch(src, tmp):
    """Local path of a source file (members of an archive are extracted to tmp)."""
    if "::" not in src:
        return src
    arc, member = src.split("::", 1)
    out = os.path.join(tmp, os.path.basename(member))
    with zipfile.ZipFile(arc) as z, z.open(member) as s, open(out, "wb") as d:
        shutil.copyfileobj(s, d)
    return out


def main():
    rows = list(csv.DictReader(open(STATUS, encoding="utf-8")))
    bad = [r for r in rows if r["status"] in ("unsupported version", "incompatible", "untested")]
    manifests = {}
    for m in glob.glob(os.path.join(ROMS, "*", "_manifest.csv")):
        sysname = os.path.basename(os.path.dirname(m))
        with open(m, encoding="utf-8") as f:
            manifests[sysname] = {r["file"]: r for r in csv.DictReader(f)}
    indexes, found, tried = {}, [], 0
    tmp = tempfile.mkdtemp(prefix="ra-compat-")
    for r in bad:
        system, file = r["system"], r["file"]
        console = CONSOLE.get(system)
        man = manifests.get(system, {}).get(file)
        if not console or not man:
            continue
        gid = int(man.get("retroachievements_game_id") or 0) or (int(r["ra_game_id"]) % 100_000_000 if r["ra_game_id"].isdigit() else 0)
        want = {h for h, g in library(console).items() if g == gid}
        if not want:
            continue
        if system not in indexes:
            indexes[system] = source_index(system, manifests[system])
        own = man.get("source", "")
        cands = [p for p in indexes[system].get(norm(file), []) if p != own]
        hit = None
        for p in cands:
            tried += 1
            try:
                local = fetch(p, tmp)
                h, real = hash_candidate(console, local, tmp)
            except (OSError, zipfile.BadZipFile):
                continue
            if h and h.lower() in want:
                keep = os.path.join(tmp, "keep-" + os.path.basename(real))
                shutil.copy2(real, keep)
                hit = (p, keep, h); break
        if hit:
            found.append((system, file, gid, hit))
            print(f"  [+] {system:12} {file}  ->  {os.path.basename(hit[0].split('::')[-1])}")
    print(f"\ncompatible copy found for {len(found)} of {len(bad)} games RA doesn't accept as they are "
          f"({tried} other copies hashed)")
    if a.apply and found:
        apply(found, manifests)
    shutil.rmtree(tmp, ignore_errors=True)


def apply(found, manifests):
    for system, old, gid, (src, real, h) in found:
        sdir = os.path.join(ROMS, system)
        new = os.path.basename(real)[len("keep-"):] if os.path.basename(real).startswith("keep-") else os.path.basename(real)
        if os.path.exists(os.path.join(sdir, new)) and os.path.normcase(new) != os.path.normcase(old):
            print(f"  [!] {system}/{new} already exists - skipped"); continue
        shutil.copy2(real, os.path.join(sdir, new))
        # media: <media>/<kind>/<old stem>.* -> <new stem>.*
        os_, ns = os.path.splitext(old)[0], os.path.splitext(new)[0]
        for f in glob.glob(os.path.join(sdir, "media", "*", glob.escape(os_) + ".*")):
            d = os.path.join(os.path.dirname(f), ns + os.path.splitext(f)[1])
            if not os.path.exists(d):
                shutil.copy2(f, d)
        # gamelist path
        gl = os.path.join(sdir, "gamelist.xml")
        t = open(gl, encoding="utf-8").read()
        esc = lambda s: s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        t2 = t.replace(f"<path>./{esc(old)}</path>", f"<path>./{esc(new)}</path>")
        if t2 != t:
            open(gl, "w", encoding="utf-8").write(t2)
        # manifest
        mf = os.path.join(sdir, "_manifest.csv")
        with open(mf, encoding="utf-8") as f:
            rd = csv.DictReader(f); fields = rd.fieldnames; mrows = list(rd)
        for mr in mrows:
            if mr["file"] == old:
                mr.update(file=new, ra_hash_of_copy=h, retroachievements_game_id=str(gid), source=src)
        with open(mf, "w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(mrows)
        # old copy aside
        if os.path.normcase(new) != os.path.normcase(old) and os.path.exists(os.path.join(sdir, old)):
            dst = os.path.join(ROMS, "_replaced", system); os.makedirs(dst, exist_ok=True)
            shutil.move(os.path.join(sdir, old), os.path.join(dst, old))
        print(f"  [+] {system}/{old} -> {new}")


main()
