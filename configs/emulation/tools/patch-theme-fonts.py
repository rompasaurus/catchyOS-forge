#!/usr/bin/env python3
"""Add smaller text-size options to two ES-DE themes so more description/metadata fits.

  art-book-next-es-de      : adds "x-small" (75% of the theme's own "small")
  colorful-revisited-es-de : has no font-size option at all; adds
                             "medium" (original), "small" (85%), "x-small" (72%)

Pick it in ES-DE: Main Menu > UI Settings > Theme Font Size.
Idempotent. Re-run after `git pull` in a theme folder (an update discards the patch;
run `git -C <theme> checkout .` first if the pull complains about local changes).
Usage: python3 -I patch-theme-fonts.py [themes_dir]
"""
import glob, os, re, sys

THEMES = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/ES-DE/themes")
MARK = "<!-- patched: extra font sizes (patch-theme-fonts.py) -->"


def fmt(x):
    return f"{x:.8f}".rstrip("0").rstrip(".")


def scale_nums(s, f):
    return re.sub(r"\d*\.\d+|\d+", lambda m: fmt(float(m.group()) * f), s)


# ── Art Book Next: clone every <fontSize name="small"> block as "x-small" ──────
def patch_artbook(d):
    caps = os.path.join(d, "capabilities.xml")
    t = open(caps).read()
    if "<fontSize>x-small</fontSize>" in t:
        print("art-book-next: already patched")
        return
    t = t.replace("<fontSize>small</fontSize>",
                  "<fontSize>x-small</fontSize>\n   <fontSize>small</fontSize>", 1)
    open(caps, "w").write(t)

    def xsmall(m):
        indent, body = m.group(1), m.group(2)
        def var(v):
            tag, val = v.group(1), v.group(2)
            if tag.endswith("FontSize"):
                val = scale_nums(val, 0.75)
            elif tag in ("systemStatusHeight",):
                val = scale_nums(val, 0.8)
            elif tag == "gamelistSelectedBackgroundMargins":
                val = scale_nums(val, 0.75)
            return f"<{tag}>{val}</{tag}>"
        new = re.sub(r"<(\w+)>([^<]*)</\1>", var, body)
        new = re.sub(r"<!--.*?-->", "", new)
        return (f'{indent}<fontSize name="x-small">{new}</fontSize>\n'
                f'{indent}<fontSize name="small">{body}</fontSize>')

    n = 0
    for f in sorted(glob.glob(os.path.join(d, "aspect-ratio-*.xml"))):
        t = open(f).read()
        t2, k = re.subn(r'([ \t]*)<fontSize name="small">(.*?)</fontSize>', xsmall, t, flags=re.S)
        if k:
            open(f, "w").write(MARK + "\n" + t2 if not t2.startswith(MARK) else t2)
            n += k
    print(f"art-book-next: added x-small to {n} blocks")


# ── Colorful Revisited: turn literal font sizes into per-size variables ─────────
SIZES = [("medium", 1.0), ("small", 0.85), ("x-small", 0.72)]


def patch_colorful(d):
    theme = os.path.join(d, "theme.xml")
    caps = os.path.join(d, "capabilities.xml")
    t = open(theme).read()
    if MARK in t:
        print("colorful-revisited: already patched")
        return
    vals = []

    def repl(m):
        vals.append(m.group(1))
        return f"<fontSize>${{cfFont{len(vals)}}}</fontSize>"
    t = re.sub(r"<fontSize>([\d.]+)</fontSize>", repl, t)
    blocks = []
    for name, f in SIZES:
        vs = "\n".join(f"         <cfFont{i}>{fmt(float(v) * f)}</cfFont{i}>"
                       for i, v in enumerate(vals, 1))
        blocks.append(f'   <fontSize name="{name}">\n      <variables>\n{vs}\n'
                      f'      </variables>\n   </fontSize>')
    # insert right after the opening <theme> tag
    t = re.sub(r"(<theme>[^\n]*\n)", lambda m: m.group(1) + "   " + MARK + "\n" +
               "\n".join(blocks) + "\n", t, count=1)
    open(theme, "w").write(t)

    c = open(caps).read()
    c = c.replace("</themeCapabilities>",
                  "   " + "\n   ".join(f"<fontSize>{n}</fontSize>" for n, _ in SIZES) +
                  "\n\n</themeCapabilities>")
    open(caps, "w").write(c)
    print(f"colorful-revisited: {len(vals)} font sizes now scale with medium/small/x-small")


patch_artbook(os.path.join(THEMES, "art-book-next-es-de"))
patch_colorful(os.path.join(THEMES, "colorful-revisited-es-de"))
