#!/usr/bin/env python3
"""Check every game against RetroAchievements and tag the ones that have achievements in ES-DE.

  * hashes each game exactly like RetroArch/PCSX2/Dolphin do (RAHasher = rcheevos)
  * looks the hash up in RA's official hash library, then fetches the achievement count
  * ES-DE tags (with --apply):
      - first line of the description: "RetroAchievements: 115 achievements"
      - custom collection "RetroAchievements" (Collections > RetroAchievements)
  * report: <roms>/_retroachievements.csv  (every game: status, RA game id/title, count)

Usage: python3 -I tag-retroachievements.py <roms_dir> --hasher /path/RAHasher [--apply]
       [--esde ~/ES-DE] [--cache ~/.cache/ra-hashes.json] [--refresh]
Login: RA_USER/RA_TOKEN env, else read from ~/.config/retroarch/retroarch.cfg.
Close ES-DE before --apply (it rewrites gamelists on exit).
"""
import argparse, concurrent.futures as cf, csv, json, os, re, subprocess, sys, time
import threading, urllib.error, urllib.parse, urllib.request
LOCK = threading.Lock()

SYSTEMS = {  # ES-DE folder -> RA console id
    "nes": 7, "snes": 3, "n64": 2, "gb": 4, "gbc": 6, "gba": 5, "nds": 18, "gc": 16,
    "genesis": 1, "mastersystem": 11, "gamegear": 15, "sega32x": 10, "segacd": 9,
    "saturn": 39, "dreamcast": 40, "psx": 12, "ps2": 21, "psp": 41,
    "pcengine": 8, "pcenginecd": 76, "atari2600": 25, "atari5200": 50, "atari7800": 51,
    "atarilynx": 13, "atarijaguar": 17, "colecovision": 44, "ngpc": 14,
    "apple2": 38, "c64": 30, "dos": 26, "amiga": 35, "zxspectrum": 59,
    "arcade": 27, "mame": 27, "mame-mame4all": 27, "fbneo": 27, "neogeo": 27,
}
NO_HASH = {".rvz", ".wbfs", ".gcz", ".ciso"}   # compressed GC/Wii formats RAHasher can't read
API = "https://retroachievements.org/dorequest.php"
UA = "RetroArch/1.22.2 (Linux) tag-retroachievements"
TAG = re.compile(r"^RetroAchievements: (?:\d+ achievements?|yes)\n+")

ap = argparse.ArgumentParser()
ap.add_argument("roms"); ap.add_argument("--hasher", required=True)
ap.add_argument("--apply", action="store_true"); ap.add_argument("--refresh", action="store_true")
ap.add_argument("--esde", default=os.path.expanduser("~/ES-DE"))
ap.add_argument("--cache", default=os.path.expanduser("~/.cache/ra-hashes.json"))
a = ap.parse_args()


def req(params, tries=4):
    data = urllib.parse.urlencode(params).encode()
    for i in range(tries):
        try:
            r = urllib.request.Request(API, data=data, headers={"User-Agent": UA})
            return json.load(urllib.request.urlopen(r, timeout=60))
        except Exception as e:
            if i == tries - 1:
                raise
            time.sleep(2 + 3 * i)


user, token = os.environ.get("RA_USER"), os.environ.get("RA_TOKEN")
if not token:
    cfg = os.path.expanduser("~/.config/retroarch/retroarch.cfg")
    if os.path.exists(cfg):
        t = open(cfg, encoding="utf-8", errors="replace").read()
        m1 = re.search(r'^cheevos_username = "([^"]*)"', t, re.M)
        m2 = re.search(r'^cheevos_token = "([^"]*)"', t, re.M)
        user, token = (m1 and m1.group(1)), (m2 and m2.group(1))
if not (user and token):
    sys.exit("No RetroAchievements login (set RA_USER/RA_TOKEN or log in in RetroArch).")

cache = {"hash": {}, "games": {}}
if os.path.exists(a.cache):
    cache = json.load(open(a.cache))
    cache.setdefault("hash", {}); cache.setdefault("games", {})


def save_cache():
    os.makedirs(os.path.dirname(a.cache), exist_ok=True)
    with LOCK:
        snap = json.dumps(cache)
    open(a.cache + ".tmp", "w").write(snap); os.replace(a.cache + ".tmp", a.cache)


# ── 1. games from gamelists (visible ones only) ──────────────────────────────
GAME = re.compile(r"<game\b[^>]*>.*?</game>", re.S)
games = []   # (system, relpath)
for system in sorted(SYSTEMS):
    gl = os.path.join(a.roms, system, "gamelist.xml")
    if not os.path.isfile(gl):
        continue
    for block in GAME.findall(open(gl, encoding="utf-8").read()):
        if "<hidden>true</hidden>" in block:
            continue
        m = re.search(r"<path>(.*?)</path>", block, re.S)
        if m:
            p = m.group(1).strip().replace("&amp;", "&").replace("&apos;", "'").replace("&quot;", '"')
            if os.path.exists(os.path.join(a.roms, system, p)):
                games.append((system, p))
print(f"{len(games)} games in {len({s for s, _ in games})} systems")

# ── 2. hash ──────────────────────────────────────────────────────────────────
def hash_one(sp):
    system, rel = sp
    full = os.path.normpath(os.path.join(a.roms, system, rel))
    if full.lower().endswith(".m3u"):   # RetroArch hashes the first disc of a playlist
        try:
            first = next(l.strip() for l in open(full, encoding="utf-8", errors="replace")
                         if l.strip() and not l.startswith("#"))
            full = os.path.normpath(os.path.join(os.path.dirname(full), first))
        except (StopIteration, OSError):
            return sp, "error"
    if os.path.splitext(full)[1].lower() in NO_HASH:
        return sp, "nohash"
    st = os.stat(full)
    key = f"{system}/{rel}"
    c = cache["hash"].get(key)
    if c and c[1] == st.st_size and c[2] == int(st.st_mtime) and not a.refresh:
        return sp, c[0]
    try:
        out = subprocess.run([a.hasher, str(SYSTEMS[system]), full], capture_output=True,
                             text=True, timeout=600).stdout.strip().splitlines()
        h = out[-1].strip().lower() if out else ""
        h = h if re.fullmatch(r"[0-9a-f]{32}", h) else "error"
    except subprocess.TimeoutExpired:
        h = "error"
    with LOCK:
        cache["hash"][key] = [h, st.st_size, int(st.st_mtime)]
    return sp, h


hashes, t0 = {}, time.time()
with cf.ThreadPoolExecutor(8) as ex:
    for i, (sp, h) in enumerate(ex.map(hash_one, games), 1):
        hashes[sp] = h
        if i % 500 == 0:
            print(f"  hashed {i}/{len(games)} ({time.time() - t0:.0f}s)"); save_cache()
save_cache()

# ── 3. RA lookups ────────────────────────────────────────────────────────────
library, official, titles, n_official = {}, set(), {}, {}
for cid in sorted(set(SYSTEMS[s] for s, _ in games)):
    library[cid] = {k.lower(): v for k, v in req({"r": "hashlibrary", "c": cid}).get("MD5List", {}).items()}
    titles.update({int(k): v for k, v in (req({"r": "gameslist", "c": cid}).get("Response") or {}).items()})
    off = {int(k) for k in (req({"r": "officialgameslist", "c": cid}).get("Response") or {})}
    official |= off; n_official[cid] = len(off)
    print(f"  console {cid:3}: {len(library[cid]):5} known hashes, {len(off):5} games with achievements")

ids = {library[SYSTEMS[s]].get(h) for (s, _), h in hashes.items()} - {None, 0}
todo = sorted(g for g in ids & official if a.refresh or str(g) not in cache["games"])
print(f"{len(ids)} RA games matched, {len(ids & official)} with achievements; "
      f"fetching {len(todo)} achievement counts (1/s, cached)...")


def fetch(gid):   # one request per second; back off on 429
    for wait in (0, 30, 60, 120, 300):
        time.sleep(wait or 1)
        try:
            d = req({"r": "patch", "u": user, "t": token, "g": gid}, tries=1)
        except urllib.error.HTTPError as e:
            if e.code == 429:
                print(f"  rate limited, waiting {wait or 30}s"); continue
            return None
        except Exception:
            return None
        p = d.get("PatchData", {})
        return {"title": p.get("Title", ""), "count": sum(1 for x in p.get("Achievements", []) if x.get("Flags") == 3)}
    return None


for i, gid in enumerate(todo, 1):
    info = fetch(gid)
    if info is None:
        print(f"  stopped fetching counts at {i}/{len(todo)} (re-run later to finish)"); break
    cache["games"][str(gid)] = info
    if i % 100 == 0:
        print(f"  {i}/{len(todo)}"); save_cache()
save_cache()

# ── 4. results ───────────────────────────────────────────────────────────────
result = {}   # (system, rel) -> (status, gid, title, count or None)
for (s, rel), h in hashes.items():
    if not n_official.get(SYSTEMS[s]):
        result[(s, rel)] = ("system has no RA support", "", "", "")
    elif h == "nohash":
        result[(s, rel)] = ("not checked (format)", "", "", "")
    elif h == "error":
        result[(s, rel)] = ("hash error", "", "", "")
    else:
        gid = library[SYSTEMS[s]].get(h)
        if not gid:
            result[(s, rel)] = ("no match", "", "", "")
        elif gid in official:
            g = cache["games"].get(str(gid), {})
            result[(s, rel)] = ("achievements", gid, titles.get(gid, g.get("title", "")), g.get("count"))
        else:
            result[(s, rel)] = ("no achievements yet", gid, titles.get(gid, ""), 0)

with open(os.path.join(a.roms, "_retroachievements.csv"), "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f); w.writerow(["system", "file", "status", "ra_game_id", "ra_title", "achievements"])
    for (s, rel), r in sorted(result.items()):
        w.writerow([s, rel.lstrip("./"), *r])

print(f"\n{'system':14} {'games':>6} {'with RA':>8} {'no match':>9}")
for s in sorted({s for s, _ in result}):
    rs = [r for (ss, _), r in result.items() if ss == s]
    print(f"{s:14} {len(rs):6} {sum(r[0] == 'achievements' for r in rs):8} "
          f"{sum(r[0] == 'no match' for r in rs):9}")
yes = [k for k, r in result.items() if r[0] == "achievements"]
print(f"TOTAL: {len(yes)} of {len(result)} games have achievements")

if not a.apply:
    print("(report only — re-run with --apply to tag ES-DE)")
    sys.exit(0)

# ── 5. tag gamelists + collection ────────────────────────────────────────────
def esc(t):
    return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


tagged = 0
for system in sorted({s for s, _ in result}):
    gl = os.path.join(a.roms, system, "gamelist.xml")
    text = open(gl, encoding="utf-8").read()

    def fix(m):
        global tagged
        block = m.group(0)
        pm = re.search(r"<path>(.*?)</path>", block, re.S)
        if not pm:
            return block
        rel = pm.group(1).strip().replace("&amp;", "&").replace("&apos;", "'").replace("&quot;", '"')
        r = result.get((system, rel))
        if r is None:
            return block
        if r[0] != "achievements":
            line = ""
        elif r[3]:
            line = f"RetroAchievements: {r[3]} achievement{'s' if r[3] != 1 else ''}\n\n"
        else:
            line = "RetroAchievements: yes\n\n"
        dm = re.search(r"<desc>(.*?)</desc>", block, re.S)
        if dm:
            new = TAG.sub("", dm.group(1))
            new = esc(line) + new if line else new
            if new != dm.group(1):
                tagged += bool(line)
                return block[:dm.start(1)] + new + block[dm.end(1):]
            return block
        if line:
            tagged += 1
            return block.replace("</game>", f"  <desc>{esc(line.rstrip())}</desc>\n  </game>", 1)
        return block

    new = GAME.sub(fix, text)
    if new != text:
        open(gl, "w", encoding="utf-8", newline="").write(new)

coll = os.path.join(a.esde, "collections")
os.makedirs(coll, exist_ok=True)
with open(os.path.join(coll, "custom-RetroAchievements.cfg"), "w", encoding="utf-8") as f:
    for s, rel in sorted(yes):
        f.write(f"%ROMPATH%/{s}/{os.path.normpath(rel)}\n")

st = os.path.join(a.esde, "settings", "es_settings.xml")
if os.path.exists(st):
    t = open(st, encoding="utf-8").read()
    m = re.search(r'<string name="CollectionSystemsCustom" value="([^"]*)" />', t)
    cur = [c for c in (m.group(1).split(",") if m else []) if c]
    if "RetroAchievements" not in cur:
        cur.append("RetroAchievements")
        line = f'<string name="CollectionSystemsCustom" value="{",".join(cur)}" />'
        t = t.replace(m.group(0), line) if m else t.rstrip() + "\n" + line + "\n"
        open(st, "w", encoding="utf-8").write(t)
print(f"tagged {tagged} descriptions; collection 'RetroAchievements' = {len(yes)} games")
