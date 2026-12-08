#!/usr/bin/env python3
"""Convert GameCube / Wii .rvz images on the ROM drive to plain .iso.

Dolphin plays both, and its own RetroAchievements support reads RVZ. But Steam's achievement
display (Millennium + Rcheevo Bridge) identifies a game by hashing the file its shortcut
launches, and its hasher can't open RVZ - so GameCube games only show their achievements
in Steam as .iso. For each .rvz this:
  - converts it with DolphinTool (lossless; the ISO is the original disc image)
  - checks the ISO's RA hash against the copy's recorded hash (_manifest.csv ra_hash_of_copy)
  - points gamelist.xml, .m3u playlists and _manifest.csv at the .iso
  - moves the .rvz to <roms>/_replaced/<system>/ (delete that folder once you're happy)

Usage: python -I rvz-to-iso.py <roms> --dolphin-tool DolphinTool.exe --hasher RAHasher.exe [--systems gc wii] [--jobs 3]
"""
import argparse, concurrent.futures as cf, csv, glob, os, re, shutil, subprocess

CONSOLE = {"gc": 16, "wii": 19}
ap = argparse.ArgumentParser()
ap.add_argument("roms"); ap.add_argument("--dolphin-tool", required=True); ap.add_argument("--hasher", required=True)
ap.add_argument("--systems", nargs="*", default=["gc", "wii"]); ap.add_argument("--jobs", type=int, default=3)
a = ap.parse_args()


def ra_hash(console, path):
    out = subprocess.run([a.hasher, str(console), path], capture_output=True, text=True, timeout=600).stdout
    m = re.match(r"\s*([0-9a-f]{32})\b", out)
    return m.group(1) if m else None


def convert(system, rvz, want):
    iso = rvz[:-4] + ".iso"
    tmp = iso + ".part"
    if os.path.exists(tmp):
        os.remove(tmp)
    r = subprocess.run([a.dolphin_tool, "convert", "-i", rvz, "-o", tmp, "-f", "iso"], capture_output=True, text=True)
    if r.returncode != 0 or not os.path.isfile(tmp):
        return rvz, None, f"DolphinTool failed: {(r.stderr or r.stdout).strip()[:200]}"
    h = ra_hash(CONSOLE[system], tmp)
    if want and h != want:
        os.remove(tmp)
        return rvz, None, f"RA hash {h} != recorded {want} - kept the .rvz"
    os.replace(tmp, iso)
    return rvz, iso, h


def main():
    for system in a.systems:
        sdir = os.path.join(a.roms, system)
        if not os.path.isdir(sdir):
            continue
        mf = os.path.join(sdir, "_manifest.csv")
        rows, fields = [], None
        if os.path.isfile(mf):
            with open(mf, encoding="utf-8") as f:
                rd = csv.DictReader(f); fields = rd.fieldnames; rows = list(rd)
        recorded = {r["file"]: (r.get("ra_hash_of_copy") or "").lower() for r in rows}
        rvzs = sorted(glob.glob(os.path.join(glob.escape(sdir), "**", "*.rvz"), recursive=True))
        rvzs = [p for p in rvzs if not os.path.exists(p[:-4] + ".iso")]
        print(f"{system}: {len(rvzs)} .rvz to convert")
        done = {}
        with cf.ThreadPoolExecutor(a.jobs) as ex:
            futs = [ex.submit(convert, system, p, recorded.get(os.path.relpath(p, sdir).replace("\\", "/"), "")) for p in rvzs]
            for fu in cf.as_completed(futs):
                rvz, iso, info = fu.result()
                name = os.path.relpath(rvz, sdir)
                if iso:
                    done[name.replace("\\", "/")] = (os.path.relpath(iso, sdir).replace("\\", "/"), info)
                    print(f"  [+] {name}")
                else:
                    print(f"  [!] {name}: {info}")
        if not done:
            continue
        # gamelist.xml + m3u playlists + manifest -> .iso
        esc = lambda s: s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        gl = os.path.join(sdir, "gamelist.xml")
        if os.path.isfile(gl):
            t = open(gl, encoding="utf-8").read()
            for old, (new, _) in done.items():
                t = t.replace(f"<path>./{esc(old)}</path>", f"<path>./{esc(new)}</path>")
            open(gl, "w", encoding="utf-8").write(t)
        for m3u in glob.glob(os.path.join(glob.escape(sdir), "*.m3u")):
            t = open(m3u, encoding="utf-8").read()
            t2 = re.sub(r"(?im)\.rvz$", ".iso", t)
            if t2 != t:
                open(m3u, "w", encoding="utf-8", newline="").write(t2)
        if rows:
            for r in rows:
                if r["file"] in done:
                    new, h = done[r["file"]]
                    r["file"] = new
                    if h and not r.get("ra_hash_of_copy"):
                        r["ra_hash_of_copy"] = h
            with open(mf, "w", encoding="utf-8", newline="") as f:
                w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(rows)
        for old in done:
            dst = os.path.join(a.roms, "_replaced", system, old)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.move(os.path.join(sdir, old), dst)
        print(f"{system}: {len(done)} converted, .rvz files moved to {os.path.join(a.roms, '_replaced', system)}")


main()
