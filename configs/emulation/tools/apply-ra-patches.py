#!/usr/bin/env python3
"""Apply RetroAchievements' required patches to the ROM copies that need one.

Some sets only accept a patched ROM (debug menu or cheat code removed, bug fixes): RA's
"gameid" request answers 1,200,000,000 + game id for those copies ("patch required"). The
patches are published in github.com/RetroAchievements/RAPatches as <game id>-<name>.zip.
For each such copy this downloads the patch, applies it (BPS, with its CRC checks), confirms
the result's RA hash is one RA accepts, then replaces the copy on the drive (same file name,
so gamelist and media stay as they are). The original moves to <roms>/_replaced/<system>/.

Usage: python -I apply-ra-patches.py <roms> --hasher RAHasher.exe [--cache ra-gameid-cache.json] [--apply]
"""
import argparse, csv, glob, io, json, os, re, shutil, subprocess, tempfile, time, urllib.parse, urllib.request, zipfile, zlib

CONSOLE = {"nes": 7, "snes": 3, "gb": 4, "gbc": 6, "gba": 5, "genesis": 1, "mastersystem": 11, "gamegear": 15,
           "n64": 2, "pcengine": 8, "sega32x": 10, "atari2600": 25, "atari7800": 51, "atarilynx": 13, "ngpc": 14,
           "nds": 18, "psx": 12, "psp": 41}
PATCH_BASE = 1_200_000_000
UA = {"User-Agent": "windows-forge/1.0 apply-ra-patches"}

ap = argparse.ArgumentParser()
ap.add_argument("roms"); ap.add_argument("--hasher", required=True)
ap.add_argument("--cache", default=None); ap.add_argument("--apply", action="store_true")
a = ap.parse_args()


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
        return r.read()


def bps_apply(src, patch):
    if patch[:4] != b"BPS1":
        raise ValueError("not a BPS patch")
    if zlib.crc32(patch[:-4]) != int.from_bytes(patch[-4:], "little"):
        raise ValueError("patch file is damaged")
    pos = 4

    def num():
        nonlocal pos
        data, shift = 0, 1
        while True:
            x = patch[pos]; pos += 1
            data += (x & 0x7F) * shift
            if x & 0x80:
                return data
            shift <<= 7
            data += shift
    src_size, dst_size, meta = num(), num(), num()
    pos += meta
    if len(src) != src_size or zlib.crc32(src) != int.from_bytes(patch[-12:-8], "little"):
        raise ValueError("this patch is for another version of the ROM")
    out = bytearray(dst_size)
    o = src_rel = dst_rel = 0
    end = len(patch) - 12
    while pos < end:
        d = num(); cmd, length = d & 3, (d >> 2) + 1
        if cmd == 0:                       # SourceRead
            out[o:o + length] = src[o:o + length]; o += length
        elif cmd == 1:                     # TargetRead
            out[o:o + length] = patch[pos:pos + length]; pos += length; o += length
        else:
            off = num(); off = -(off >> 1) if off & 1 else off >> 1
            if cmd == 2:                   # SourceCopy
                src_rel += off
                out[o:o + length] = src[src_rel:src_rel + length]; src_rel += length; o += length
            else:                          # TargetCopy (may overlap: byte by byte)
                dst_rel += off
                for _ in range(length):
                    out[o] = out[dst_rel]; o += 1; dst_rel += 1
    if zlib.crc32(out) != int.from_bytes(patch[-8:-4], "little"):
        raise ValueError("patched ROM failed its checksum")
    return bytes(out)


def ra_hash(console, path):
    out = subprocess.run([a.hasher, str(console), path], capture_output=True, text=True, timeout=300).stdout
    m = re.match(r"\s*([0-9a-f]{32})\b", out)
    return m.group(1) if m else None


def main():
    cache_f = a.cache or os.path.join(a.roms, "..", "ra-gameid-cache.json")
    cache = json.load(open(cache_f)) if os.path.isfile(cache_f) else {}
    tree = None
    libs, done, tmp = {}, 0, tempfile.mkdtemp(prefix="ra-patch-")
    for mf in sorted(glob.glob(os.path.join(a.roms, "*", "_manifest.csv"))):
        system = os.path.basename(os.path.dirname(mf))
        console = CONSOLE.get(system)
        if not console:
            continue
        with open(mf, encoding="utf-8") as f:
            rd = csv.DictReader(f); fields = rd.fieldnames; rows = list(rd)
        changed = False
        for r in rows:
            g = int(cache.get(r.get("ra_hash_of_copy", ""), 0) or 0)
            if g <= PATCH_BASE:
                continue
            gid = g - PATCH_BASE
            rom = os.path.join(a.roms, system, r["file"])
            if not os.path.isfile(rom):
                continue
            if tree is None:
                tree = json.loads(get("https://api.github.com/repos/RetroAchievements/RAPatches/git/trees/main?recursive=1"))["tree"]
            zips = [t["path"] for t in tree if re.search(rf"/{gid}-[^/]*\.zip$", t["path"])]
            if not zips:
                print(f"  [!] {system}/{r['file']}: no patch for RA game {gid} in RAPatches"); continue
            if console not in libs:
                libs[console] = {k.lower() for k in json.loads(get(
                    f"https://retroachievements.org/dorequest.php?r=hashlibrary&c={console}")).get("MD5List", {})}
            src = open(rom, "rb").read()
            result = None
            for zp in zips:
                z = zipfile.ZipFile(io.BytesIO(get("https://raw.githubusercontent.com/RetroAchievements/RAPatches/main/" + urllib.parse.quote(zp))))
                for n in z.namelist():
                    if not n.lower().endswith(".bps"):
                        continue
                    try:
                        out = bps_apply(src, z.read(n))
                    except ValueError:
                        continue                  # patch for another revision
                    t = os.path.join(tmp, os.path.basename(rom)); open(t, "wb").write(out)
                    h = ra_hash(console, t)
                    if h and h in libs[console]:
                        result = (out, h, n); break
                if result:
                    break
            if not result:
                print(f"  [!] {system}/{r['file']}: no patch in RAPatches fits this copy"); continue
            print(f"  [+] {system}/{r['file']}  <-  {os.path.basename(result[2])}")
            done += 1
            if a.apply:
                aside = os.path.join(a.roms, "_replaced", system); os.makedirs(aside, exist_ok=True)
                if not os.path.exists(os.path.join(aside, r["file"])):
                    shutil.copy2(rom, os.path.join(aside, r["file"]))
                open(rom, "wb").write(result[0])
                r.update(ra_hash_of_copy=result[1], retroachievements_game_id=str(gid)); changed = True
        if changed:
            with open(mf, "w", encoding="utf-8", newline="") as f:
                w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(rows)
        time.sleep(0.1)
    shutil.rmtree(tmp, ignore_errors=True)
    print(f"patched: {done}" + ("" if a.apply else " (dry run - add --apply)"))


main()
