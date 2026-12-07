#!/usr/bin/env python3
"""Hide individual disc/disk files that are already covered by an .m3u playlist,
so ES-DE shows each multi-disc game once (the .m3u entry with the metadata).

Usage: python3 -I hide-multidisc-files.py <roms_dir> [--apply]
Without --apply it only reports. Adds <game><path>..</path><hidden>true</hidden></game>
entries to each system's gamelist.xml (backup written next to it as gamelist.xml.pre-hide).
Also hides BIOS archives (neogeo.zip) that sit in arcade folders.
"""
import os, re, sys, shutil
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

ROMS = sys.argv[1]
APPLY = "--apply" in sys.argv
# Arcade BIOS / device sets: MAME needs the files, but they aren't games
BIOS_FILES = {"neogeo.zip", "pgm.zip", "playch10.zip", "skns.zip", "cpzn1.zip", "cpzn2.zip",
              "decocass.zip", "nss.zip", "stvbios.zip", "naomi.zip", "awbios.zip", "cvs.zip",
              "isgsm.zip", "konamigx.zip", "megatech.zip", "megaplay.zip", "segasp.zip",
              "hikaru.zip", "chihiro.zip", "triforce.zip", "coh1000c.zip", "coh1000t.zip",
              "coh3002c.zip", "taitofx1.zip", "tps.zip", "sys573.zip", "hng64.zip"}

total = 0
for system in sorted(os.listdir(ROMS)):
    sdir = os.path.join(ROMS, system)
    gl = os.path.join(sdir, "gamelist.xml")
    if system.startswith("_") or not os.path.isfile(gl):
        continue
    root = ET.parse(gl).getroot()
    listed = {os.path.normpath(e.findtext("path")) for e in root if e.findtext("path")}

    to_hide = set()
    for f in os.listdir(sdir):
        if f.lower().endswith(".m3u"):
            for line in open(os.path.join(sdir, f), encoding="utf-8", errors="replace"):
                line = line.strip().split("|")[0]          # "file|label" syntax
                if line and not line.startswith("#"):
                    ref = os.path.normpath(os.path.join(".", line.replace("\\", "/")))
                    if os.path.exists(os.path.join(sdir, ref)):
                        to_hide.add(ref)
    for b in BIOS_FILES:
        if os.path.exists(os.path.join(sdir, b)):
            to_hide.add(os.path.normpath("./" + b))

    unhidden_bios = [e for e in root if os.path.basename(e.findtext("path") or "") in BIOS_FILES
                     and e.findtext("hidden") != "true"]
    if unhidden_bios and APPLY:
        text = open(gl, encoding="utf-8").read()
        for e in unhidden_bios:
            p = e.findtext("path")
            text = re.sub(r"(<path>" + re.escape(escape(p)) + r"</path>)", r"\1\n    <hidden>true</hidden>", text, count=1)
        open(gl, "w", encoding="utf-8", newline="").write(text)
        ET.parse(gl)
    if unhidden_bios:
        print(f"{system:14} hiding {len(unhidden_bios):4} listed BIOS sets")
        total += len(unhidden_bios)
    new = sorted(p for p in to_hide if p not in listed)
    if not new:
        continue
    total += len(new)
    print(f"{system:14} hiding {len(new):4}  e.g. {new[0]}")
    if APPLY:
        bak = gl + ".pre-hide"
        if not os.path.exists(bak):
            shutil.copy2(gl, bak)
        text = open(gl, encoding="utf-8").read()
        block = "".join(
            f"  <game>\n    <path>./{escape(p[2:] if p.startswith('./') else p)}</path>\n"
            f"    <name>{escape(os.path.splitext(os.path.basename(p))[0])}</name>\n"
            f"    <hidden>true</hidden>\n  </game>\n"
            for p in new)
        idx = text.rfind("</gameList>")
        text = text[:idx] + block + text[idx:]
        open(gl, "w", encoding="utf-8", newline="").write(text)
        ET.parse(gl)  # validate
print(f"TOTAL {total} files {'hidden' if APPLY else 'would be hidden (dry run)'}")
