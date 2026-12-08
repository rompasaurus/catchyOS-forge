#!/usr/bin/env python3
"""Clean up the gamelist.xml files on the ROM drive so ES-DE shows them properly.

  1. Escape stray "&" (invalid XML -> ES-DE silently drops the whole gamelist)
  2. Strip the "[Master list #N]" prefix from <desc>
  3. Set each system's default emulator (<alternativeEmulator>), validated
     against ES-DE's own es_systems.xml so a renamed label is skipped, not broken

Usage: python3 -I fix-gamelists.py <roms_dir> [backup_dir]
Idempotent: files are only rewritten when something changes (backup taken first).
"""
import os, re, shutil, sys
import xml.etree.ElementTree as ET

ROMS = sys.argv[1]
BACKUP = sys.argv[2] if len(sys.argv) > 2 else None
ES_SYSTEMS = os.environ.get("ESDE_SYSTEMS_XML", "/usr/share/es-de/resources/systems/linux/es_systems.xml")

DEFAULT_EMULATOR = {
    "n3ds":        "Azahar (Standalone)",
    "nds":         "melonDS DS",
    "ps2":         "PCSX2 (Standalone)",
    "psx":         "Beetle PSX HW",
    "gc":          "Dolphin (Standalone)",
    "pcengine":    "Beetle PCE FAST",
    "pcenginecd":  "Beetle PCE FAST",
    "atarijaguar": "BigPEmu",
    "ps3":         "RPCS3 Directory (Standalone)",
    "xbox360":     "Xenia Edge (Standalone)",
}

# Overrides: ESDE_DEFAULT_EMULATORS="atarijaguar=BigPEmu (Standalone);xbox360=..." (Windows labels differ)
for item in filter(None, os.environ.get("ESDE_DEFAULT_EMULATORS", "").split(";")):
    k, _, v = item.partition("=")
    if v:
        DEFAULT_EMULATOR[k.strip()] = v.strip()
    else:
        DEFAULT_EMULATOR.pop(k.strip(), None)

labels = {}
if os.path.exists(ES_SYSTEMS):
    for s in ET.parse(ES_SYSTEMS).getroot().iter("system"):
        labels[s.findtext("name")] = {c.get("label") for c in s.iter("command")}

AMP = re.compile(r"&(?!(?:amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)")
MASTER = re.compile(r"(<desc>)\s*\[Master list #\d+\]\s*", re.I)
ALT = re.compile(r"\s*<alternativeEmulator>.*?</alternativeEmulator>", re.S)

stats = {"amp": 0, "master": 0, "alt": 0}
for system in sorted(os.listdir(ROMS)):
    gl = os.path.join(ROMS, system, "gamelist.xml")
    if system.startswith("_") or not os.path.isfile(gl):
        continue
    text = open(gl, encoding="utf-8").read()
    new = text

    try:
        ET.fromstring(new.encode("utf-8"))
    except ET.ParseError:
        new, n = AMP.subn("&amp;", new)
        stats["amp"] += 1 if n else 0

    new, n = MASTER.subn(r"\1", new)
    stats["master"] += n

    want = DEFAULT_EMULATOR.get(system)
    if want and (not labels or want in labels.get(system, set())):
        block = f"\n  <alternativeEmulator>\n    <label>{want}</label>\n  </alternativeEmulator>"
        cur = ALT.search(new)
        if not cur or f"<label>{want}</label>" not in cur.group(0):
            new = ALT.sub("", new)
            new = re.sub(r"(<gameList>)", lambda m: m.group(1) + block, new, count=1)
            stats["alt"] += 1
    elif want:
        print(f"  ! {system}: emulator label '{want}' not in this ES-DE version, left as is")

    if new != text:
        try:
            ET.fromstring(new.encode("utf-8"))
        except ET.ParseError as e:
            print(f"  ! {system}: still invalid XML after fixes ({e}), not written")
            continue
        if BACKUP:
            os.makedirs(BACKUP, exist_ok=True)
            shutil.copy2(gl, os.path.join(BACKUP, f"{system}.gamelist.xml"))
        open(gl, "w", encoding="utf-8", newline="").write(new)

print(f"gamelists: fixed & in {stats['amp']} files, stripped {stats['master']} "
      f"master-list tags, set {stats['alt']} default emulators")
