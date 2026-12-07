#!/usr/bin/env python3
"""Find games with no artwork at all and fetch box art / screenshot / title screen
from libretro-thumbnails (GitHub raw), matching on file name, then on gamelist title.
Also hides ZX Spectrum continuation tapes (Side B / Tape 2 ...) that aren't separate
games, so they don't show up as art-less entries.

Usage: python3 -I fetch-missing-art.py <roms_dir> [--apply]
Never overwrites existing media. Needs git (lists repos without downloading them).
"""
import os, re, subprocess, sys, tempfile, urllib.parse, urllib.request
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

ROMS = sys.argv[1]
APPLY = "--apply" in sys.argv
REPOS = {
    "amiga": ["Commodore_-_Amiga"], "atari2600": ["Atari_-_2600"], "atari7800": ["Atari_-_7800"],
    "atarilynx": ["Atari_-_Lynx"], "c64": ["Commodore_-_64"], "colecovision": ["Coleco_-_ColecoVision"],
    "gamegear": ["Sega_-_Game_Gear"], "gb": ["Nintendo_-_Game_Boy"],
    "gba": ["Nintendo_-_Game_Boy_Advance"], "gbc": ["Nintendo_-_Game_Boy_Color"],
    "gc": ["Nintendo_-_GameCube"], "genesis": ["Sega_-_Mega_Drive_-_Genesis"],
    "mastersystem": ["Sega_-_Master_System_-_Mark_III"], "n64": ["Nintendo_-_Nintendo_64"],
    "nds": ["Nintendo_-_Nintendo_DS"], "nes": ["Nintendo_-_Nintendo_Entertainment_System"],
    "ngpc": ["SNK_-_Neo_Geo_Pocket_Color"], "pcengine": ["NEC_-_PC_Engine_-_TurboGrafx_16"],
    "psp": ["Sony_-_PlayStation_Portable"], "psx": ["Sony_-_PlayStation"],
    "ps2": ["Sony_-_PlayStation_2"], "saturn": ["Sega_-_Saturn"], "snes": ["Nintendo_-_Super_Nintendo_Entertainment_System"],
    "dreamcast": ["Sega_-_Dreamcast"], "segacd": ["Sega_-_Mega-CD_-_Sega_CD"], "sega32x": ["Sega_-_32X"],
    "n3ds": ["Nintendo_-_Nintendo_3DS"], "zxspectrum": ["Sinclair_-_ZX_Spectrum"],
    "mame": ["MAME", "FBNeo_-_Arcade_Games"], "fbneo": ["FBNeo_-_Arcade_Games", "MAME"],
    "arcade": ["MAME", "FBNeo_-_Arcade_Games"], "neogeo": ["SNK_-_Neo_Geo"],
}
KINDS = {"covers": "Named_Boxarts", "screenshots": "Named_Snaps", "titlescreens": "Named_Titles"}
IMG = (".png", ".jpg", ".jpeg", ".webp")
ZX_EXTRA = re.compile(r"\((?:[^)]*\b(?:Side B|Side 2|Tape [2-9] of \d)[^)]*)\)", re.I)


def norm(s):
    s = re.sub(r"\s*[\(\[].*$", "", s)                 # drop (USA) [!] ...
    s = re.sub(r"^(.*), (The|A|An)\b", r"\2 \1", s)      # "Legend of Zelda, The" -> "The Legend of Zelda"
    return re.sub(r"[^a-z0-9]", "", s.lower().replace("&", "and"))


def has_art(mdir, name):
    return any(os.path.exists(os.path.join(mdir, k, name + e))
               for k in ("covers", "screenshots", "titlescreens", "miximages") for e in IMG)


lists = {}
def repo_index(repo):
    if repo not in lists:
        d = tempfile.mkdtemp()
        r = subprocess.run(["git", "clone", "-q", "--filter=blob:none", "--no-checkout",
                            f"https://github.com/libretro-thumbnails/{repo}.git", d], capture_output=True)
        files = subprocess.run(["git", "-C", d, "ls-tree", "-r", "--name-only", "HEAD"],
                               capture_output=True, text=True).stdout.splitlines() if r.returncode == 0 else []
        idx = {k: {} for k in KINDS.values()}
        for f in files:
            folder, _, fn = f.partition("/")
            if folder in idx and fn.endswith(".png"):
                idx[folder].setdefault(fn[:-4], f)
                idx[folder].setdefault("~" + norm(fn[:-4]), f)
        lists[repo] = idx
    return lists[repo]


system_exts = {}
for f in (os.environ.get("ESDE_SYSTEMS_XML", "/usr/share/es-de/resources/systems/linux/es_systems.xml"),
          os.environ.get("ESDE_CUSTOM_SYSTEMS_XML", os.path.expanduser("~/ES-DE/custom_systems/es_systems.xml"))):
    if os.path.exists(f):
        for s in ET.parse(f).getroot().iter("system"):
            system_exts[s.findtext("name")] = {e.lower() for e in (s.findtext("extension") or "").split()}

fetched = hidden = 0
still = []
for system in sorted(os.listdir(ROMS)):
    sdir, gl = os.path.join(ROMS, system), os.path.join(ROMS, system, "gamelist.xml")
    if system.startswith("_") or not os.path.isfile(gl):
        continue
    mdir = os.path.join(sdir, "media")
    root = ET.parse(gl).getroot()
    entries = {os.path.normpath(g.findtext("path") or ""): g for g in root}
    titles = {p: (g.findtext("name") or "") for p, g in entries.items()}
    hidden_paths = {p for p, g in entries.items() if g.findtext("hidden") == "true"}
    from_list = [p for p in entries if p not in hidden_paths and p != "." and root.tag == "gameList"]
    exts = system_exts.get(system, set())
    on_disk = [os.path.normpath(f) for f in os.listdir(sdir)
               if os.path.splitext(f)[1].lower() in exts and not f.startswith(("_", "."))
               and os.path.normpath(f) not in entries and os.path.isfile(os.path.join(sdir, f))]

    # ZX continuation tapes: hide instead of hunting art for them
    if system == "zxspectrum":
        extra = [p for p in on_disk if ZX_EXTRA.search(p)]
        if extra and APPLY:
            text = open(gl, encoding="utf-8").read()
            block = "".join(f"  <game>\n    <path>./{escape(p)}</path>\n    <name>{escape(os.path.splitext(p)[0])}</name>\n"
                            f"    <hidden>true</hidden>\n  </game>\n" for p in extra)
            i = text.rfind("</gameList>")
            open(gl, "w", encoding="utf-8", newline="").write(text[:i] + block + text[i:])
        hidden += len(extra)
        on_disk = [p for p in on_disk if p not in extra]

    for p in from_list + on_disk:
        full = os.path.join(sdir, p)
        if os.path.dirname(p) or not os.path.exists(full):
            continue
        name = p if os.path.isdir(full) else os.path.splitext(p)[0]
        if has_art(mdir, name):
            continue
        got = False
        for repo in REPOS.get(system, []):
            idx = repo_index(repo)
            for kind, folder in KINDS.items():
                if any(os.path.exists(os.path.join(mdir, kind, name + e)) for e in IMG):
                    continue
                stem = os.path.splitext(p)[0]
                hit = (idx[folder].get(stem) or idx[folder].get("~" + norm(stem))
                       or idx[folder].get("~" + norm(titles.get(p, ""))))
                if not hit:
                    continue
                if APPLY:
                    url = f"https://raw.githubusercontent.com/libretro-thumbnails/{repo}/master/{urllib.parse.quote(hit)}"
                    try:
                        data = urllib.request.urlopen(url, timeout=30).read()
                    except Exception:
                        continue
                    if not data.startswith(b"\x89PNG"):
                        continue
                    os.makedirs(os.path.join(mdir, kind), exist_ok=True)
                    open(os.path.join(mdir, kind, name + ".png"), "wb").write(data)
                fetched += 1
                got = True
            if got:
                break
        if not got:
            still.append(f"{system}/{p}")

print(f"hid {hidden} ZX continuation tapes; {'fetched' if APPLY else 'would fetch'} {fetched} images")
print(f"{len(still)} games with no art found anywhere:")
for s in still:
    print("  ", s)
