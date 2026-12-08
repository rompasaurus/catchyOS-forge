#!/usr/bin/env python3
"""Fetch the disc key of every PS3 disc image (.iso) on the ROM drive, so RPCS3 can read it.

Redump PS3 dumps are encrypted. RPCS3 (since 2026) boots them directly, but only with the
disc's key: '<image name>.key' (16 bytes) or '.dkey' (hex) next to the image or in its
"Redump keys" folder (<RPCS3 config>/data/redump/). Redump publishes the key of every disc
it has verified; this finds each image's entry on redump.org by title, confirms it by the
exact image size, and downloads the key.

Usage: python3 -I ps3-disc-keys.py <roms_dir> <keys_dir> [--beside]
  keys_dir   RPCS3's Redump keys folder (always written)
  --beside   also put the key next to the image when the drive is writable, so every PC
             that uses the drive finds it
Keys already present (in keys_dir or next to the image) are not fetched again.
"""
import html, os, re, sys, time, urllib.parse, urllib.request

ROMS, KEYS = sys.argv[1], sys.argv[2]
BESIDE = "--beside" in sys.argv
UA = {"User-Agent": "Mozilla/5.0 (rom-setup ps3-disc-keys)"}


def get(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.geturl(), r.read()


def has_key(iso):
    stem = os.path.splitext(os.path.basename(iso))[0]
    for d in (KEYS, os.path.dirname(iso)):
        for ext in (".key", ".dkey"):
            if os.path.isfile(os.path.join(d, stem + ext)):
                return True
    return False


def candidates(stem):
    """Redump disc ids for this title (quick search of the PS3 list). Redump's search misses some
    full titles (e.g. "inFamous 2"), so it falls back to the first word; the size check decides."""
    title = re.sub(r"\s*[\(\[].*$", "", stem).strip()
    ids = []
    for query in dict.fromkeys([title, title.split(" ")[0]]):
        final, body = get("http://redump.org/discs/system/ps3/quicksearch/" + urllib.parse.quote(query) + "/")
        m = re.search(r"/disc/(\d+)/?$", final)      # a single hit redirects to the disc page
        found = [m.group(1)] if m else re.findall(r'href="/disc/(\d+)/"', body.decode("utf-8", "replace"))
        ids += [i for i in found if i not in ids]
        if ids:
            break
    return ids


def matches(disc_id, iso):
    _, body = get(f"http://redump.org/disc/{disc_id}/")
    text = html.unescape(body.decode("utf-8", "replace"))
    size = os.path.getsize(iso)
    return re.search(rf'size="{size}"|\b{size}\b|\b{size:,}\b', text) is not None


def main():
    isos = []
    for root, _, files in os.walk(os.path.join(ROMS, "ps3")):
        isos += [os.path.join(root, f) for f in files if f.lower().endswith(".iso")]
    todo = [i for i in sorted(isos) if not has_key(i)]
    print(f"PS3 disc images: {len(isos)}, without a key: {len(todo)}")
    if not todo:
        return
    os.makedirs(KEYS, exist_ok=True)
    got = 0
    for iso in todo:
        stem = os.path.splitext(os.path.basename(iso))[0]
        try:
            disc = next((d for d in candidates(stem)[:40] if (time.sleep(0.5) or matches(d, iso))), None)
            if not disc:
                print(f"  [!] {stem}: no Redump entry with this exact image size (not a Redump dump?)")
                continue
            _, key = get(f"http://redump.org/disc/{disc}/key/")
            if len(key) != 16:
                print(f"  [!] {stem}: Redump disc {disc} has no key"); continue
            open(os.path.join(KEYS, stem + ".key"), "wb").write(key)
            if BESIDE:
                try:
                    open(os.path.join(os.path.dirname(iso), stem + ".key"), "wb").write(key)
                except OSError:
                    pass                              # read-only drive: the keys folder is enough
            got += 1
            print(f"  [+] {stem}: key from redump.org/disc/{disc}")
        except Exception as e:
            print(f"  [!] {stem}: {e}")
        time.sleep(1)
    print(f"keys fetched: {got} of {len(todo)}")


main()
