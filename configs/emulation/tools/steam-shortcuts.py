#!/usr/bin/env python3
"""Add ES-DE and the games on the ROM drive to Steam as non-Steam shortcuts.

  * ES-DE itself + one shortcut per game (selection below), launching the game's emulator
    directly with the same command ES-DE would use (system default or per-game alternative
    emulator from gamelist.xml) — so RetroAchievements, configs and saves are identical
  * Steam artwork from the drive's own media: cover -> library capsule, screenshot -> hero,
    marquee -> logo, title screen -> wide capsule (padded to Steam's aspect ratios)
  * one Steam collection per console + "RetroAchievements" for games that have a set.
    The first shortcut tag is the console name RetroAchievements uses, which is how the
    Rcheevo Bridge Millennium plugin shows RA achievements in Steam's own achievement views
  * PS3 folder games / ISOs, PS4 (installed for shadPS4) and Xbox 360 disc folders are
    handled even without a gamelist.xml

Selection (--select):
  none        ES-DE only
  master      games on the master list (_manifest.csv master_list_rank)
  3d+master   every game of the 3D-era systems (--full-systems) + master-list games elsewhere
  ra          only games RetroAchievements awards achievements for (this copy's hash is
              accepted - needs --ra-status), + every game of --keep-systems
--min-rating N (with any selection): only games rated N % or better by the LaunchBox community
(_manifest.csv launchbox_rating, with at least --min-votes votes; else gamelist.xml <rating>).
--keep-systems are exempt (PS3/PS4/Xbox 360 have no ratings or achievements on the drive).
  all         every visible game

Only shortcuts this tool created are replaced (tracked per Steam user in
userdata/<id>/config/windows-forge-shortcuts.json); your own non-Steam shortcuts are kept. Steam must be closed (the PowerShell wrapper handles that).

Usage: python -I steam-shortcuts.py <roms> --esde C:\\Emulation\\ES-DE --steam "C:\\Program Files (x86)\\Steam"
       [--select 3d+master] [--user 12345] [--ps4-games C:\\Emulation\\PS4] [--dry-run] [--remove]
Linux / Steam Deck: python3 -I steam-shortcuts.py ~/ROMs --steam ~/.local/share/Steam
       --systems-dir <ES-DE resources/systems/linux> [--esde-exe ~/Applications/ES-DE.AppImage]
       (ES-DE data defaults to ~/ES-DE; emulators are found with ES-DE's Linux find rules:
       AppImages in ~/Applications, Flatpaks, system packages)
--exclude-systems "ps3 ps4": leave those systems out. --list-files OUT.jsonl (with --dry-run): one
line per selected game {"system", "score", "bytes", "files": [paths relative to <roms>]} with the
ROM, its disc / track files and its artwork - what a copy of the selection needs.
"""
import argparse, base64, binascii, concurrent.futures as cf, csv, glob, html, io, json, os, re, shutil, struct, sys, time
import xml.etree.ElementTree as ET

FULL_SYSTEMS = "gc ps2 ps3 ps4 xbox360 n64 dreamcast psp psx saturn n3ds nds segacd pcenginecd".split()

# ES-DE folder -> (Steam collection / first tag, short label for duplicate names).
# Names are ones the Rcheevo Bridge plugin maps to RetroAchievements consoles.
PLATFORM = {
    "nes": ("Nintendo Entertainment System", "NES"), "snes": ("Super Nintendo", "SNES"),
    "n64": ("Nintendo 64", "N64"), "gb": ("Nintendo Game Boy", "GB"),
    "gbc": ("Nintendo Game Boy Color", "GBC"), "gba": ("Nintendo Game Boy Advance", "GBA"),
    "nds": ("Nintendo DS", "DS"), "n3ds": ("Nintendo 3DS", "3DS"), "gc": ("Nintendo GameCube", "GC"),
    "wii": ("Nintendo Wii", "Wii"), "wiiu": ("Nintendo Wii U", "Wii U"),
    "genesis": ("Sega Genesis", "Genesis"), "mastersystem": ("Sega Master System", "SMS"),
    "gamegear": ("Sega Game Gear", "GG"), "sega32x": ("32X", "32X"), "segacd": ("Sega CD", "Sega CD"),
    "saturn": ("Sega Saturn", "Saturn"), "dreamcast": ("Sega Dreamcast", "DC"),
    "psx": ("Sony PlayStation", "PS1"), "ps2": ("Sony PlayStation 2", "PS2"),
    "psp": ("Sony PlayStation Portable", "PSP"), "ps3": ("Sony PlayStation 3", "PS3"),
    "ps4": ("Sony PlayStation 4", "PS4"), "xbox360": ("Microsoft Xbox 360", "X360"),
    "pcengine": ("NEC PC Engine TurboGrafx 16", "PCE"), "pcenginecd": ("NEC PC Engine TurboGrafx 16 CD", "PCE CD"),
    "atari2600": ("Atari 2600", "2600"), "atari5200": ("Atari 5200", "5200"), "atari7800": ("Atari 7800", "7800"),
    "atarilynx": ("Atari Lynx", "Lynx"), "atarijaguar": ("Atari Jaguar", "Jaguar"),
    "colecovision": ("ColecoVision", "Coleco"), "ngpc": ("Neo Geo Pocket", "NGPC"),
    "neogeo": ("Arcade", "Neo Geo"), "arcade": ("Arcade", "Arcade"), "mame": ("Arcade", "MAME"),
    "mame-mame4all": ("Arcade", "MAME"), "fbneo": ("Arcade", "FBNeo"),
    "amiga": ("Amiga", "Amiga"), "c64": ("Commodore 64", "C64"), "dos": ("DOS", "DOS"),
    "apple2": ("Apple II", "Apple II"), "zxspectrum": ("ZX Spectrum", "ZX"), "scummvm": ("ScummVM", "ScummVM"),
}
MANAGED_TAG = "ES-DE"     # collection holding the ES-DE shortcut itself
RA_COLLECTION = "RetroAchievements"

ap = argparse.ArgumentParser()
ap.add_argument("roms")
ap.add_argument("--esde", default="", help="ES-DE install folder (Windows portable install)")
ap.add_argument("--esde-data", default="", help="ES-DE data folder (default: <esde>/ES-DE, Linux ~/ES-DE)")
ap.add_argument("--esde-exe", default="", help="ES-DE program (default: <esde>/ES-DE.exe, Linux ~/Applications/ES-DE*.AppImage)")
ap.add_argument("--systems-dir", default="", help="folder with ES-DE's es_systems.xml + es_find_rules.xml")
ap.add_argument("--exclude-systems", default="", help="systems to leave out")
ap.add_argument("--list-files", default="", help="with --dry-run: write the selected games' files (JSON lines)")
ap.add_argument("--steam", required=True)
ap.add_argument("--select", default="3d+master", choices=["none", "master", "3d+master", "ra", "all"])
ap.add_argument("--min-rating", type=float, default=0, help="minimum review score in percent (0 = off)")
ap.add_argument("--min-votes", type=int, default=10, help="--min-rating: minimum number of ratings")
ap.add_argument("--keep-systems", default="ps3 ps4 ps5 xbox360",
                help="--select ra: systems kept whole (no RetroAchievements support needed)")
ap.add_argument("--full-systems", default=" ".join(FULL_SYSTEMS))
ap.add_argument("--user", action="append", help="Steam userdata id(s); default: every user on this PC")
ap.add_argument("--ps4-games", default="")
ap.add_argument("--ra-status", default="", help="ra-versions.csv from check-ra-versions.py")
ap.add_argument("--no-art", action="store_true")
ap.add_argument("--dry-run", action="store_true")
ap.add_argument("--remove", action="store_true", help="remove every shortcut/collection this tool made")
a = ap.parse_args()

WIN = os.name == "nt"
ROMS = os.path.normpath(os.path.expanduser(a.roms))
ESDE = os.path.normpath(a.esde) if a.esde else ""
if WIN and not ESDE:
    sys.exit("--esde <ES-DE folder> is needed on Windows")
ESDATA = os.path.expanduser(a.esde_data) if a.esde_data else (os.path.join(ESDE, "ES-DE") if WIN else os.path.expanduser("~/ES-DE"))
SYSDIR = os.path.expanduser(a.systems_dir) if a.systems_dir else os.path.join(ESDE, "resources", "systems", "windows" if WIN else "linux")
excluded = set(a.exclude_systems.split())
os.makedirs(ESDATA, exist_ok=True)
full_systems = set(a.full_systems.split())


# ── binary VDF (shortcuts.vdf) ───────────────────────────────────────────────
def vdf_load(data):
    pos = 0

    def cstr():
        nonlocal pos
        end = data.index(b"\x00", pos)
        s = data[pos:end].decode("utf-8", "replace"); pos = end + 1
        return s

    def obj():
        nonlocal pos
        d = {}
        while True:
            t = data[pos]; pos += 1
            if t == 8:
                return d
            k = cstr()
            if t == 0:
                d[k] = obj()
            elif t == 1:
                d[k] = cstr()
            elif t == 2:
                d[k] = struct.unpack_from("<i", data, pos)[0]; pos += 4
            elif t == 7:
                d[k] = struct.unpack_from("<Q", data, pos)[0]; pos += 8
            else:
                raise ValueError(f"unknown VDF type {t} at {pos}")
    if not data:
        return {"shortcuts": {}}
    return obj()


def vdf_dump(d):
    out = bytearray()

    def obj(m):
        for k, v in m.items():
            kb = str(k).encode("utf-8") + b"\x00"
            if isinstance(v, dict):
                out.extend(b"\x00" + kb); obj(v)
            elif isinstance(v, int):
                out.extend(b"\x02" + kb + struct.pack("<i", v))
            else:
                out.extend(b"\x01" + kb + str(v).encode("utf-8") + b"\x00")
        out.extend(b"\x08")
    obj(d)
    out.extend(b"\x08")
    return bytes(out)


def shortcut_appid(exe, name):   # what Steam itself computes for a non-Steam shortcut
    return (binascii.crc32((exe + name).encode("utf-8")) & 0xFFFFFFFF) | 0x80000000


def signed(u):
    return u - (1 << 32) if u >= 1 << 31 else u


# ── ES-DE systems + find rules ───────────────────────────────────────────────
def load_systems():
    systems = {}
    for f in (os.path.join(SYSDIR, "es_systems.xml"),
              os.path.join(ESDATA, "custom_systems", "es_systems.xml")):
        if not os.path.isfile(f):
            continue
        for s in ET.parse(f).getroot().findall("system"):
            systems[s.findtext("name")] = {
                "fullname": s.findtext("fullname"),
                "ext": set((s.findtext("extension") or "").lower().split()),
                "cmds": [(c.get("label") or "", c.text or "") for c in s.findall("command")],
            }
    return systems


def load_find_rules():
    emus, cores = {}, {}
    for f in (os.path.join(SYSDIR, "es_find_rules.xml"),
              os.path.join(ESDATA, "custom_systems", "es_find_rules.xml")):
        if not os.path.isfile(f):
            continue
        for e in ET.parse(f).getroot():
            rules = [(r.get("type"), [x.text for x in r.findall("entry")]) for r in e.findall("rule")]
            (emus if e.tag == "emulator" else cores)[e.get("name")] = rules
    return emus, cores


SYSTEMS = load_systems()
EMU_RULES, CORE_RULES = load_find_rules()
_emu_cache = {}


def find_emulator(name):
    if name in _emu_cache:
        return _emu_cache[name]
    found = None
    for typ, entries in EMU_RULES.get(name, []):
        for e in entries:
            e = os.path.expanduser(e or "")
            if typ == "staticpath":
                p = e.replace("%ESPATH%", ESDE)
                hits = sorted(glob.glob(p)) if "*" in p else ([p] if os.path.isfile(p) else [])
                if hits:
                    found = os.path.normpath(hits[0]); break
            elif typ == "systempath":
                w = shutil.which(e)
                if w:
                    found = w; break
        if found:
            break
    _emu_cache[name] = found
    return found


def q(p):
    return f'"{p}"'


class Unsupported(Exception):
    pass


def build_command(template, rom, system):
    """ES-DE command template -> (exe, launch options, start dir). Raises Unsupported."""
    t = template.strip()
    startdir = None
    for flag in ("%HIDEWINDOW%", "%RUNINBACKGROUND%", "%ESCAPESPECIALS%", "%PRECOMMAND_"):
        if flag == "%PRECOMMAND_" and flag in t:
            raise Unsupported("precommand")
        t = t.replace(flag, "")
    m = re.search(r"%STARTDIR%=(\"[^\"]*\"|\S+)\s*", t)
    if m:
        startdir = m.group(1); t = t[:m.start()] + t[m.end():]
    gamedir = os.path.dirname(rom)
    base = os.path.splitext(os.path.basename(rom))[0]

    def inject(mm):   # %INJECT%=file : extra args from a file next to the game, if present
        f = mm.group(1).replace("%BASENAME%", base).strip('"')
        f = f if os.path.isabs(f) else os.path.join(gamedir, f)
        return open(f, encoding="utf-8", errors="replace").read().strip() if os.path.isfile(f) else ""
    # Linux commands can start with an injected prefix (%INJECT%=%BASENAME%.esprefix, e.g. env
    # variables for one game): fine when there's no such file, which is the normal case
    m = re.match(r"\s*%INJECT%=(\"[^\"]*\"|\S+)\s*", t)
    if m:
        if inject(m):
            raise Unsupported("per-game command prefix")
        t = t[m.end():]
    m = re.match(r"\s*%EMULATOR_([A-Z0-9_-]+)%\s*(.*)$", t, re.S)
    if not m:
        raise Unsupported("no emulator in command")
    emu = find_emulator(m.group(1))
    if not emu:
        raise Unsupported(f"emulator {m.group(1)} not installed")
    args = m.group(2)
    emudir = os.path.dirname(emu)
    args = re.sub(r"%INJECT%=(\"[^\"]*\"|\S+)", inject, args)

    def core(mm):
        cdir = None
        for typ, entries in CORE_RULES.get(mm.group(1), []):
            for e in entries:
                p = os.path.expanduser(e or "").replace("%EMUPATH%", emudir).replace("%ESPATH%", ESDE)
                if os.path.isdir(p):
                    cdir = p; break
            if cdir:
                break
        if not cdir:
            raise Unsupported("core dir")
        return cdir
    args = re.sub(r"%CORE_([A-Z0-9_-]+)%", core, args)
    # a core path like C:\...\cores\x.dll (Linux: .so) must exist
    for dll in re.findall(r"(\S+_libretro\.(?:dll|so))", args):
        if not os.path.isfile(dll.strip('"')):
            raise Unsupported(f"core {os.path.basename(dll)} missing")
    rep = {
        "%ROM%": q(rom), "%ROMRAW%": rom, "%BASENAME%": base, "%FILENAME%": os.path.basename(rom),
        "%GAMEDIR%": q(gamedir), "%GAMEDIRRAW%": gamedir, "%ROMPATH%": ROMS, "%ROMPATHRAW%": ROMS,
        "%EMUDIR%": q(emudir), "%EMUDIRRAW%": emudir, "%ESPATH%": ESDE,
    }
    for k, v in rep.items():
        args = args.replace(k, v)
    left = re.findall(r"%[A-Z0-9_-]+%", args)
    if left:
        raise Unsupported("variables " + " ".join(left))
    if startdir:
        sd = startdir.replace("%EMUDIR%", emudir).replace("%GAMEDIR%", gamedir).replace("%GAMEENTRYDIR%", gamedir).strip('"')
    else:
        sd = emudir
    args = re.sub(r"\s+", " ", args).strip()
    # RPCS3 / Dolphin bind one controller by name: pad-sync.py points them at the connected one first
    pad_sync = os.path.join(os.path.dirname(ESDE), "Tools", "pad-sync.py")
    pyw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
    if os.path.basename(emu).lower() in ("rpcs3.exe", "dolphin.exe") and os.path.isfile(pad_sync) and os.path.isfile(pyw):
        return pyw, f"-I {q(pad_sync)} --run {q(emu)} {args}", sd
    return emu, args, sd


# ── games ────────────────────────────────────────────────────────────────────
def unxml(s):
    return html.unescape(s or "").strip()


def master_files(system):
    """file names (and m3u stems) that are on the master list."""
    out = set()
    m = os.path.join(ROMS, system, "_manifest.csv")
    if not os.path.isfile(m):
        return out
    for r in csv.DictReader(open(m, encoding="utf-8")):
        if (r.get("master_list_rank") or "").strip():
            f = r.get("file", "")
            out.add(f.lower())
            out.add(re.sub(r"\s*\((disc|disk|cd)\s*\d+\)", "", os.path.splitext(f)[0], flags=re.I).lower())
    return out


def ratings(system):
    """file (lower) -> (score 0..1, votes) from the LaunchBox rating in _manifest.csv."""
    m = os.path.join(ROMS, system, "_manifest.csv")
    out = {}
    if os.path.isfile(m):
        for r in csv.DictReader(open(m, encoding="utf-8")):
            try:
                out[r["file"].lower()] = (float(r.get("launchbox_rating") or 0) / 5, int(float(r.get("votes") or 0)))
            except ValueError:
                pass
    return out


def well_rated(fname, g, rates):
    score, votes = rates.get(fname.lower(), (0, 0))
    if score > 0:
        return score * 100 >= a.min_rating and votes >= a.min_votes
    try:
        return float(g.get("rating") or 0) * 100 >= a.min_rating      # gamelist: 0..1, no vote count
    except ValueError:
        return False


def manifest_titles(system):
    """file (lower) -> title, for games the gamelist only knows by file name (MAME: "mtwins")."""
    m = os.path.join(ROMS, system, "_manifest.csv")
    out = {}
    if os.path.isfile(m):
        for r in csv.DictReader(open(m, encoding="utf-8")):
            if (r.get("title") or "").strip():
                out[r["file"].lower()] = re.sub(r"\s*\[[^\]]*\]\s*$", "", r["title"].strip())
    return out


def ra_ids(system):
    m = os.path.join(ROMS, system, "_manifest.csv")
    out = {}
    if os.path.isfile(m):
        for r in csv.DictReader(open(m, encoding="utf-8")):
            if (r.get("retroachievements_game_id") or "").strip():
                out[r["file"].lower()] = r["retroachievements_game_id"]
    return out


RA_EXTRA = {}     # (system, file lower) -> status from check-ra-versions.py
if a.ra_status and os.path.isfile(a.ra_status):
    for r in csv.DictReader(open(a.ra_status, encoding="utf-8")):
        RA_EXTRA[(r["system"], r["file"].lower())] = r


keep_systems = set(a.keep_systems.split())
if a.select == "ra" and not RA_EXTRA:
    sys.exit("--select ra needs --ra-status <ra-versions.csv> (check-ra-versions.py)")


def has_ra(system, fname, g, raids):
    """Achievements unlock with this copy: check-ra-versions.py's verdict for it, else a set id
    from the manifest / gamelist (m3u playlists: any disc of the set)."""
    x = RA_EXTRA.get((system, fname.lower()))
    if x is not None:
        return x.get("status") == "achievements"
    if fname.lower().endswith(".m3u"):
        stem = os.path.splitext(fname)[0].lower()
        discs = [v for (s, f), v in RA_EXTRA.items() if s == system and f.startswith(stem)]
        if discs:
            return any(v.get("status") == "achievements" for v in discs)
    return bool(raids.get(fname.lower()) or g.get("cheevos"))


def media(system, stem, gl_paths):
    md = os.path.join(ROMS, system, "media")
    res = {}
    for key, folders in (("cover", ["covers", "boxart"]), ("shot", ["screenshots", "fanart"]),
                         ("logo", ["marquees", "wheel"]), ("title", ["titlescreens", "screenshots"])):
        p = gl_paths.get(key)
        if p and os.path.isfile(p):
            res[key] = p; continue
        for f in folders:
            for ext in (".png", ".jpg", ".jpeg", ".webp"):
                c = os.path.join(md, f, stem + ext)
                if os.path.isfile(c):
                    res[key] = c; break
            if key in res:
                break
    return res


def clean_name(stem):
    n = re.sub(r"\s*[\(\[][^\)\]]*[\)\]]", "", stem).strip()
    m = re.match(r"^(.*), (The|A|An)$", n)
    return f"{m.group(2)} {m.group(1)}" if m else n or stem


def gamelist_games(system):
    gl = os.path.join(ROMS, system, "gamelist.xml")
    sysdir = os.path.join(ROMS, system)
    games, default_label = [], None
    if not os.path.isfile(gl):
        return games, None
    text = open(gl, encoding="utf-8", errors="replace").read()
    m = re.search(r"<alternativeEmulator>\s*<label>(.*?)</label>", text, re.S)
    default_label = unxml(m.group(1)) if m else None
    for block in re.findall(r"<game\b[^>]*>.*?</game>", text, re.S):
        if re.search(r"<hidden>\s*true\s*</hidden>", block):
            continue
        inner = re.sub(r"^<game\b[^>]*>|</game>$", "", block.strip())
        g = {k: unxml(v) for k, v in re.findall(r"<(\w+)>(.*?)</\1>", inner, re.S)}
        rel = g.get("path", "")
        full = os.path.normpath(os.path.join(sysdir, rel))
        if not rel or not os.path.exists(full):
            continue
        gl_paths = {}
        for key, tag in (("cover", "image"), ("shot", "screenshot"), ("logo", "marquee"), ("title", "titleshot")):
            if g.get(tag):
                gl_paths[key] = os.path.normpath(os.path.join(sysdir, g[tag]))
        games.append({"system": system, "rom": full, "name": g.get("name") or clean_name(os.path.splitext(os.path.basename(full))[0]),
                      "alt": g.get("altemulator"), "gl_paths": gl_paths,
                      "cheevos": g.get("cheevosId", ""), "rating": g.get("rating", ""),
                      "meta": {k: g[k] for k in ("desc", "developer", "publisher", "releasedate", "genre",
                                                  "players", "rating") if g.get(k)}})
    return games, default_label


def folder_games(system, default_label):
    """systems without a gamelist (or folder-style games): PS3, Xbox 360, PS4."""
    sysdir = os.path.join(ROMS, system)
    out = []
    if system == "ps3":
        for d in sorted(os.listdir(sysdir)):
            p = os.path.join(sysdir, d)
            if d.startswith("_") or d == "media" or not os.path.isdir(p):
                continue
            eboot = glob.glob(os.path.join(p, "*", "PS3_GAME", "USRDIR", "EBOOT.BIN")) + \
                    glob.glob(os.path.join(p, "PS3_GAME", "USRDIR", "EBOOT.BIN"))
            isos = sorted(glob.glob(os.path.join(p, "*.iso")))
            if eboot:
                out.append({"system": system, "rom": os.path.normpath(eboot[0]), "name": d, "label": "RPCS3 Directory (Standalone)", "stem": d})
            elif isos:
                out.append({"system": system, "rom": isos[0], "name": d, "label": "RPCS3 ISO (Standalone)", "stem": d})
    elif system == "xbox360":
        for d in sorted(os.listdir(sysdir)):
            p = os.path.join(sysdir, d)
            if d.startswith("_") or d == "media" or not os.path.isdir(p):
                continue
            isos = sorted(glob.glob(os.path.join(p, "*.iso")) + glob.glob(os.path.join(p, "*.xex")))
            if isos:
                out.append({"system": system, "rom": isos[0], "name": d, "label": "Xenia Edge (Standalone)", "stem": d})
    elif system == "ps4" and a.ps4_games:
        for stub in sorted(glob.glob(os.path.join(sysdir, "*.ps4"))):
            tid = open(stub, encoding="utf-8", errors="replace").read().strip()
            eboot = os.path.normpath(os.path.join(a.ps4_games, tid, "eboot.bin"))
            if re.fullmatch(r"[A-Z]{4}\d{5}", tid) and os.path.isfile(eboot):
                stem = os.path.splitext(os.path.basename(stub))[0]
                out.append({"system": system, "rom": eboot, "name": stem, "label": "shadPS4 eboot.bin (Standalone)", "stem": stem})
    for g in out:
        g.setdefault("gl_paths", {}); g.setdefault("alt", None); g.setdefault("cheevos", "")
    return out


DISK = re.compile(r"\((?:Disk|Disc|Side)\s*(\d+)\s*of\s*(\d+)\)", re.I)
INCOMPLETE = []


def incomplete(rom):
    """A lone 'Disk 2 of 4' file, or an .m3u with a missing disk / not starting at disk 1: won't boot."""
    if rom.lower().endswith(".m3u"):
        try:
            disks = [l.strip() for l in open(rom, encoding="utf-8", errors="replace") if l.strip() and not l.startswith("#")]
        except OSError:
            return True
        if not disks or any(not os.path.exists(os.path.join(os.path.dirname(rom), d)) for d in disks):
            return True
        m = DISK.search(disks[0])
        return bool(m and int(m.group(1)) != 1)
    m = DISK.search(os.path.basename(rom))
    return bool(m and int(m.group(2)) > 1)


def collect():
    games, skipped = [], {}
    for system in sorted(os.listdir(ROMS)):
        if system.startswith("_") or system == "bios" or system not in SYSTEMS or system not in PLATFORM \
                or system in excluded:
            continue
        gl_games, default_label = gamelist_games(system)
        if system in ("ps3", "xbox360", "ps4"):
            # ES-DE stubs (<Game>.ps3/.ps4 holding a serial) are covered by the folder scan, which
            # launches the game's files directly
            gl_games = [g for g in gl_games if not g["rom"].lower().endswith((".ps3", ".ps4"))]
            known = {os.path.normcase(g["rom"]) for g in gl_games}
            gl_games += [g for g in folder_games(system, default_label) if os.path.normcase(g["rom"]) not in known]
        if not gl_games:
            continue
        master = master_files(system)
        raids = ra_ids(system)
        rates = ratings(system) if a.min_rating else {}
        mtitles = manifest_titles(system)
        take_all = a.select == "all" or (a.select == "3d+master" and system in full_systems)             or (a.select == "ra" and system in keep_systems)
        cmds = dict(SYSTEMS[system]["cmds"])
        first_label = SYSTEMS[system]["cmds"][0][0] if SYSTEMS[system]["cmds"] else None
        for g in gl_games:
            fname = os.path.basename(g["rom"])
            stem = g.get("stem") or os.path.splitext(fname)[0]
            if not take_all:
                if a.select == "ra":
                    if not has_ra(system, fname, g, raids):
                        skipped[f"{system}: no RetroAchievements for this copy"] = skipped.get(f"{system}: no RetroAchievements for this copy", 0) + 1
                        continue
                elif a.select == "none" or not (fname.lower() in master or stem.lower() in master):
                    continue
            if a.min_rating and system not in keep_systems and not well_rated(fname, g, rates):
                k = f"{system}: rated below {a.min_rating:g} %"
                skipped[k] = skipped.get(k, 0) + 1
                continue
            if system not in ("ps3", "ps4", "xbox360") and incomplete(g["rom"]):
                INCOMPLETE.append((system, os.path.relpath(g["rom"], ROMS)))
                skipped[f"{system}: incomplete multi-disk set"] = skipped.get(f"{system}: incomplete multi-disk set", 0) + 1
                continue
            if g["name"].lower() in (stem.lower(), clean_name(stem).lower()) and mtitles.get(fname.lower()):
                g["name"] = mtitles[fname.lower()]
            label = g.get("label") or g.get("alt") or default_label or first_label
            if label not in cmds:
                label = default_label if default_label in cmds else first_label
            try:
                exe, opts, sd = build_command(cmds[label], g["rom"], system)
            except Unsupported as e:
                skipped[f"{system}: {e}"] = skipped.get(f"{system}: {e}", 0) + 1
                continue
            ra = g.get("cheevos") or raids.get(fname.lower(), "")
            x = RA_EXTRA.get((system, fname.lower()))
            if x and x.get("status") == "achievements" and x.get("ra_game_id"):
                ra = x["ra_game_id"]
            score = rates.get(fname.lower(), (0, 0))[0] if rates else 0
            if not score:
                try:
                    score = float(g.get("rating") or 0)
                except ValueError:
                    score = 0
            g.update(exe=exe, opts=opts, startdir=sd, stem=stem, label=label, ra=ra, score=score,
                     media=media(system, stem, g["gl_paths"]))
            games.append(g)
    return games, skipped


# ── artwork ──────────────────────────────────────────────────────────────────
try:
    from PIL import Image, ImageFilter
except ImportError:          # python -I skips the user site-packages, where pip --user puts Pillow
    import site
    sys.path.append(site.getusersitepackages())
    try:
        from PIL import Image, ImageFilter
    except ImportError:
        Image = None


def fit(src, size, dst, mode="pad"):
    """Write src into size (w,h): 'pad' = whole image on a blurred backdrop, 'cover' = crop to fill."""
    if Image is None:
        shutil.copyfile(src, dst); return
    with Image.open(src) as im:
        im = im.convert("RGBA")
        W, H = size
        if mode == "cover":
            s = max(W / im.width, H / im.height)
            r = im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS)
            l, t = (r.width - W) // 2, (r.height - H) // 2
            r.crop((l, t, l + W, t + H)).convert("RGB").save(dst, "PNG"); return
        s = max(W / im.width, H / im.height)
        bg = im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.BILINEAR)
        l, t = (bg.width - W) // 2, (bg.height - H) // 2
        bg = bg.crop((l, t, l + W, t + H)).filter(ImageFilter.GaussianBlur(24)).convert("RGB")
        bg = Image.blend(bg, Image.new("RGB", (W, H), (0, 0, 0)), 0.45)
        s = min(W / im.width, H / im.height)
        fg = im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS)
        bg.paste(fg, ((W - fg.width) // 2, (H - fg.height) // 2), fg)
        bg.save(dst, "PNG")


def art_jobs(grid, appid, m):
    jobs = []
    if m.get("cover"):
        jobs.append((m["cover"], (600, 900), f"{appid}p.png", "pad"))
    wide = m.get("title") or m.get("shot") or m.get("cover")
    if wide:
        jobs.append((wide, (920, 430), f"{appid}.png", "pad"))
    hero = m.get("shot") or m.get("title")
    if hero:
        jobs.append((hero, (1920, 620), f"{appid}_hero.png", "cover"))
    if m.get("logo"):
        jobs.append((m["logo"], None, f"{appid}_logo.png", "copy"))
    return [(src, size, os.path.join(grid, name), mode) for src, size, name, mode in jobs
            if not (os.path.isfile(os.path.join(grid, name)) and
                    os.path.getmtime(os.path.join(grid, name)) >= os.path.getmtime(src))]


def render(job):
    src, size, dst, mode = job
    try:
        if mode != "copy":
            fit(src, size, dst, mode)
        elif Image is not None:
            with Image.open(src) as im:
                im.save(dst, "PNG")
        else:
            shutil.copyfile(src, dst)
    except Exception as e:   # broken image on the drive: skip, keep going
        print(f"  [!] art {os.path.basename(src)}: {e}")
        try:
            os.remove(dst)
        except OSError:
            pass


# ── Steam collections (cloud storage namespace, same format Steam ROM Manager uses) ──
def coll_id(name):
    return "wf-" + base64.urlsafe_b64encode(name.encode("utf-8")).decode().rstrip("=")


def write_collections(user_dir, wanted, old_ids):
    cs = os.path.join(user_dir, "config", "cloudstorage")
    os.makedirs(cs, exist_ok=True)
    ns = "1"
    nsf = os.path.join(cs, "cloud-storage-namespaces.json")
    for f in glob.glob(os.path.join(cs, "cloud-storage-namespace-*.json")):
        if f.endswith(".modified.json"):
            continue
        try:
            if '"user-collections.' in open(f, encoding="utf-8").read():
                ns = re.search(r"namespace-(\d+)\.json$", f).group(1); break
        except OSError:
            pass
    path = os.path.join(cs, f"cloud-storage-namespace-{ns}.json")
    data = json.load(open(path, encoding="utf-8")) if os.path.isfile(path) else []
    if not os.path.isfile(nsf):
        json.dump([[int(ns), "0"]], open(nsf, "w"))
    now = int(time.time())
    idx = {k: i for i, (k, _) in enumerate(data)}
    want_ids = set()
    for name, appids in wanted.items():
        cid = coll_id(name); key = f"user-collections.{cid}"; want_ids.add(cid)
        val = {"id": cid, "name": name, "added": sorted(appids), "removed": []}
        entry = {"key": key, "timestamp": now, "value": json.dumps(val, separators=(",", ":")),
                 "version": str(now), "conflictResolutionMethod": "custom", "strMethodId": "union-collections"}
        if key in idx:
            data[idx[key]] = [key, entry]
        else:
            data.append([key, entry])
    for cid in old_ids - want_ids:      # collections from an earlier run that are now empty
        key = f"user-collections.{cid}"
        if key in idx:
            data[idx[key]] = [key, {"key": key, "timestamp": now, "is_deleted": True, "version": str(now)}]
    tmp = path + ".tmp"
    json.dump(data, open(tmp, "w", encoding="utf-8"), separators=(",", ":"))
    os.replace(tmp, path)
    return want_ids


# ── main ─────────────────────────────────────────────────────────────────────
steam = os.path.normpath(a.steam)
users = a.user or [d for d in os.listdir(os.path.join(steam, "userdata")) if d.isdigit() and d != "0"]

games, skipped = ([], {}) if a.remove else collect()
if a.esde_exe:
    esde_exe = os.path.expanduser(a.esde_exe)
elif WIN:
    esde_exe = os.path.join(ESDE, "ES-DE.exe")
else:
    esde_exe = (sorted(glob.glob(os.path.expanduser("~/Applications/ES-DE*.AppImage"))) or [""])[0]

# two versions of one game on one console (MAME parent + clone, two revisions): keep one -
# the one with achievements, else the parent / shortest file name
same = {}
for g in games:
    same.setdefault((g["system"], g["name"].lower()), []).append(g)
drop = set()
for d in same.values():
    d.sort(key=lambda g: (not g["ra"], len(g["stem"]), g["stem"]))
    drop.update(id(g) for g in d[1:])
games = [g for g in games if id(g) not in drop]

# names must be unique (appid = crc(exe+name)); add the console to the same game on several consoles
seen = {}
for g in games:
    seen.setdefault(g["name"].lower(), []).append(g)
for dup in seen.values():
    if len(dup) > 1:
        for g in dup:
            g["name"] = f"{g['name']} ({PLATFORM[g['system']][1]})"

entries = []
if not a.remove and os.path.isfile(esde_exe):
    entries.append({"name": "ES-DE", "exe": esde_exe, "opts": "", "startdir": ESDE or os.path.dirname(esde_exe),
                    "tags": [MANAGED_TAG], "media": {}, "icon": esde_exe if WIN else ""})
for g in games:
    tags = [PLATFORM[g["system"]][0]]
    if g["ra"]:
        tags.append(RA_COLLECTION)
    entries.append({"name": g["name"], "exe": g["exe"], "opts": g["opts"], "startdir": g["startdir"],
                    "tags": tags, "media": g["media"], "icon": g["media"].get("cover", "")})

by_system = {}
for g in games:
    by_system[g["system"]] = by_system.get(g["system"], 0) + 1
print(f"{len(games)} games selected ({a.select}) in {len(by_system)} systems:")
print("  " + ", ".join(f"{s} {n}" for s, n in sorted(by_system.items())))
print(f"  with RetroAchievements: {sum(1 for g in games if g['ra'])}")
for k, n in sorted(skipped.items()):
    print(f"  [!] skipped {n}: {k}")
if INCOMPLETE:
    rep = os.path.join(ESDATA, "incomplete-multidisk.txt")
    with open(rep, "w", encoding="utf-8") as f:
        f.write("Games whose disk set on the ROM drive is incomplete (missing disks / no disk 1).\n"
                "They can't boot, so they are not added to Steam. Re-collect the missing disks.\n\n")
        f.writelines(f"{s}\t{p}\n" for s, p in INCOMPLETE)
    print(f"  list of incomplete multi-disk games: {rep}")

# ES-DE's Steam game id: the desktop shortcut starts ES-DE through Steam (steam://rungameid/<id>),
# so Steam Input hands ES-DE - and the emulators it starts - every controller as a gamepad.
# Started directly, the Steam Controller only sends Steam's desktop keyboard/mouse emulation.
if not a.remove and not a.dry_run and os.path.isfile(esde_exe):
    esde_id = shortcut_appid(q(esde_exe), "ES-DE")
    with open(os.path.join(ESDATA, "steam-esde-gameid.txt"), "w") as f:
        f.write(str((esde_id << 32) | 0x02000000))

# game-page data index for the Steam "Forge Game Pages" plugin (steam-game-pages.py builds the pages)
if not a.remove:
    pages = {}
    for g in games:
        appid = shortcut_appid(q(g["exe"]), g["name"])
        pages[str(appid)] = {"name": g["name"], "system": g["system"], "platform": PLATFORM[g["system"]][0],
                             "rom": g["rom"], "ra": g["ra"], "meta": g.get("meta", {}),
                             "media": {k: v for k, v in g["media"].items() if v}}
    with open(os.path.join(ESDATA, "steam-pages-index.json"), "w", encoding="utf-8") as f:
        json.dump(pages, f, ensure_ascii=False)

def game_files(rom):
    """the ROM plus the files it needs: .m3u discs, .cue / .gdi tracks"""
    out, base = [rom], os.path.dirname(rom)
    ext = os.path.splitext(rom)[1].lower()
    try:
        if ext == ".m3u":
            for line in open(rom, encoding="utf-8", errors="replace"):
                line = line.strip()
                if line and not line.startswith("#"):
                    out += game_files(os.path.join(base, line))
        elif ext == ".cue":
            for f in re.findall(r'FILE\s+"([^"]+)"', open(rom, encoding="utf-8", errors="replace").read()):
                out.append(os.path.join(base, f))
        elif ext == ".gdi":
            for line in open(rom, encoding="utf-8", errors="replace").read().splitlines()[1:]:
                p = re.findall(r'"[^"]+"|\S+', line)
                if len(p) >= 5:
                    out.append(os.path.join(base, p[4].strip('"')))
    except OSError:
        pass
    return out


if a.list_files:
    media_idx = {}

    def media_files(system, stem):
        md = os.path.join(ROMS, system, "media")
        if system not in media_idx:
            media_idx[system] = {}
            for kind in (os.listdir(md) if os.path.isdir(md) else []):
                kd = os.path.join(md, kind)
                if os.path.isdir(kd):
                    for f in os.listdir(kd):
                        media_idx[system].setdefault(os.path.splitext(f)[0].lower(), []).append(os.path.join(kd, f))
        return media_idx[system].get(stem.lower(), [])

    with open(os.path.expanduser(a.list_files), "w", encoding="utf-8") as out:
        for g in games:
            sysdir = os.path.join(ROMS, g["system"])
            first = os.path.relpath(g["rom"], sysdir).split(os.sep)[0]
            top = os.path.join(sysdir, first)           # the game's file, or its folder (PS3, ScummVM ...)
            files = game_files(top) if top == g["rom"] else [top]
            files += media_files(g["system"], os.path.splitext(first)[0]) + media_files(g["system"], first)
            size, rel = 0, []
            for f in dict.fromkeys(files):
                if os.path.isdir(f):
                    for r, _, fs in os.walk(f):
                        size += sum(os.path.getsize(os.path.join(r, x)) for x in fs)
                elif os.path.isfile(f):
                    size += os.path.getsize(f)
                else:
                    continue
                rel.append(os.path.relpath(f, ROMS).replace(os.sep, "/"))
            out.write(json.dumps({"system": g["system"], "score": g.get("score", 0), "bytes": size,
                                  "name": g["name"], "files": rel}, ensure_ascii=False) + "\n")
    print(f"  file list: {a.list_files}")

if a.dry_run:
    for e in entries[:12]:
        print(f"  {e['name']!r}: {q(e['exe'])} {e['opts']}  tags={e['tags']}")
    sys.exit(0)

for uid in users:
    udir = os.path.join(steam, "userdata", uid)
    cfg = os.path.join(udir, "config")
    os.makedirs(cfg, exist_ok=True)
    sc_path = os.path.join(cfg, "shortcuts.vdf")
    raw = open(sc_path, "rb").read() if os.path.isfile(sc_path) else b""
    if raw and not os.path.isfile(sc_path + ".bak-forge"):
        shutil.copyfile(sc_path, sc_path + ".bak-forge")
    vdf = vdf_load(raw)
    state_f = os.path.join(cfg, "windows-forge-shortcuts.json")
    ust = json.load(open(state_f)) if os.path.isfile(state_f) else {"appids": [], "collections": []}
    mine = set(ust["appids"])
    kept = [s for s in vdf.get("shortcuts", {}).values() if (s.get("appid", 0) & 0xFFFFFFFF) not in mine]

    grid = os.path.join(cfg, "grid")
    os.makedirs(grid, exist_ok=True)
    new, appids, colls, jobs = [], [], {}, []
    for e in entries:
        exe_q = q(e["exe"])
        appid = shortcut_appid(exe_q, e["name"])
        appids.append(appid)
        tags = {str(i): t for i, t in enumerate(e["tags"])}
        new.append({"appid": signed(appid), "AppName": e["name"], "Exe": exe_q, "StartDir": q(e["startdir"]),
                    "icon": e["icon"], "ShortcutPath": "", "LaunchOptions": e["opts"], "IsHidden": 0,
                    "AllowDesktopConfig": 1, "AllowOverlay": 1, "OpenVR": 0, "Devkit": 0, "DevkitGameID": "",
                    "DevkitOverrideAppID": 0, "LastPlayTime": 0, "FlatpakAppID": "", "tags": tags})
        for t in e["tags"]:
            colls.setdefault(t, set()).add(appid)
        if not a.no_art and e["media"]:
            jobs += art_jobs(grid, appid, e["media"])
    if jobs:   # Pillow releases the GIL while resizing/blurring: threads use every core
        print(f"  rendering {len(jobs)} artwork images...", flush=True)
        with cf.ThreadPoolExecutor(max(4, os.cpu_count() or 4)) as ex:
            list(ex.map(render, jobs))

    # drop art of shortcuts we no longer make
    for old in mine - set(appids):
        for f in glob.glob(os.path.join(grid, f"{old}*")):
            if re.match(rf"{old}(p|_hero|_logo)?\.(png|jpg)$", os.path.basename(f)):
                os.remove(f)

    all_sc = kept + new
    vdf_out = {"shortcuts": {str(i): s for i, s in enumerate(all_sc)}}
    tmp = sc_path + ".tmp"
    open(tmp, "wb").write(vdf_dump(vdf_out))
    os.replace(tmp, sc_path)
    cids = write_collections(udir, colls, set(ust.get("collections", [])))
    json.dump({"appids": appids, "collections": sorted(cids)}, open(state_f, "w"), indent=1)
    print(f"Steam user {uid}: {len(new)} shortcuts written ({len(kept)} of your own kept), "
          f"{len(colls)} collections")

