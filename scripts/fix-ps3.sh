#!/usr/bin/env bash
# fix-ps3.sh — make every PS3 game on the ROM drive playable in RPCS3
#
# Usage: bash scripts/fix-ps3.sh [--roms /path/to/roms]
#
#   1. Disc keys: Redump PS3 disc images (.iso) are encrypted; RPCS3 boots them only with the
#      disc's key. Fetches each image's key from redump.org (matched by title + exact size)
#      into RPCS3's keys folder (~/.config/rpcs3/data/redump/) and next to the image
#   2. Folder games (<Game>.ps3 stub holding a serial + <Game>/<serial>/PS3_GAME): registered
#      in RPCS3's games.yml, so ES-DE's "RPCS3 Game Serial" launch finds them
#   3. RPCS3 window: borderless fullscreen, mouse not locked to the game, cursor hidden when
#      idle (Alt+Tab / Super no longer blanks the screen or traps the mouse)
#   4. Controllers: RPCS3 and Dolphin only answer the one controller named in their config
#      ("PS4 Controller 1"); an ES-DE game-start script now points them at whichever
#      controller is connected — PS4, PS5, Xbox, Steam Controller (pad-sync.py, SDL3)
#
# Safe to re-run. Needs RPCS3 from 2026 or newer for disc images (paru -S rpcs3-bin).

set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; CYAN='\033[0;36m'; YELLOW='\033[1;33m'; BOLD='\033[1m'; NC='\033[0m'
log()  { echo -e "${GREEN}[+]${NC} $*"; }
info() { echo -e "${CYAN}[*]${NC} $*"; }
warn() { echo -e "${YELLOW}[!]${NC} $*"; }
err()  { echo -e "${RED}[x]${NC} $*"; }
step() { echo -e "\n${BOLD}${CYAN}── $* ──${NC}"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLS="$SCRIPT_DIR/../configs/emulation/tools"
RPCS3_CFG="$HOME/.config/rpcs3"
ESDE="$HOME/ES-DE"

ROMS_ARG=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --roms) ROMS_ARG="${2:-}"; shift ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) err "Unknown option: $1"; exit 1 ;;
    esac
    shift
done
[[ $EUID -eq 0 ]] && { err "Run this WITHOUT sudo"; exit 1; }

is_roms_dir() { [[ -d "$1" && -d "$1/bios" ]] && ls "$1"/*/gamelist.xml >/dev/null 2>&1; }
ROMS=""
if [[ -n "$ROMS_ARG" ]]; then
    ROMS="$(realpath "$ROMS_ARG")"
else
    for c in "$HOME"/ROMs /run/media/"$USER"/*/roms /media/"$USER"/*/roms /mnt/*/roms; do
        if is_roms_dir "$c"; then ROMS="$(realpath "$c")"; break; fi
    done
fi
[[ -n "$ROMS" && -d "$ROMS/ps3" ]] || { err "No ROM drive with a ps3/ folder found — pass --roms /path/to/roms"; exit 1; }
log "ROMs: $ROMS"

if ! command -v rpcs3 >/dev/null; then
    err "RPCS3 isn't installed (paru -S rpcs3-bin, or run setup-emulation.sh)"; exit 1
fi
info "RPCS3: $(pacman -Q rpcs3-bin 2>/dev/null || pacman -Q rpcs3 2>/dev/null || echo 'installed') — disc images need a 2026 build; update with: paru -S rpcs3-bin"
if pgrep -x rpcs3 >/dev/null; then warn "RPCS3 is running — close it first so it doesn't overwrite these settings"; fi

# ─── 1. Disc keys ────────────────────────────────────────────────────────────
step "1. Disc keys (encrypted .iso images)"
python3 -I "$TOOLS/ps3-disc-keys.py" "$ROMS" "$RPCS3_CFG/data/redump" --beside

# ─── 2. Folder games -> games.yml ────────────────────────────────────────────
step "2. Folder games"
mkdir -p "$RPCS3_CFG"
python3 -I - "$ROMS/ps3" "$RPCS3_CFG/games.yml" <<'PY'
import os, re, sys
ps3, gy = sys.argv[1], sys.argv[2]
lines = open(gy, encoding="utf-8").read().splitlines() if os.path.isfile(gy) else []
known = {l.split(":", 1)[0] for l in lines if ":" in l}
added = 0
for f in sorted(os.listdir(ps3)):
    if not f.lower().endswith(".ps3") or not os.path.isfile(os.path.join(ps3, f)):
        continue
    serial = open(os.path.join(ps3, f), encoding="utf-8", errors="replace").read().strip()
    d = os.path.join(ps3, f[:-4], serial)
    if re.fullmatch(r"[A-Z]{4}\d{5}", serial) and os.path.isdir(d) and serial not in known:
        lines.append(f"{serial}: {d}/"); added += 1
if added:
    open(gy, "w", encoding="utf-8").write("\n".join(lines) + "\n")
print(f"games.yml: {added} folder games added, {len(known)} already there")
PY

# ─── 3. RPCS3 window: borderless, mouse free ─────────────────────────────────
step "3. RPCS3 fullscreen + mouse"
python3 -I - "$RPCS3_CFG" <<'PY'
import os, re, sys
cfg = sys.argv[1]
gui = os.path.join(cfg, "GuiConfigs", "CurrentSettings.ini")
os.makedirs(os.path.dirname(gui), exist_ok=True)
t = open(gui, encoding="utf-8").read() if os.path.isfile(gui) else ""
if t.endswith("[GSFrame]"):
    t += "\n"
want = {"lockMouseInFullscreen": "false", "hideMouseOnIdle": "true", "hideMouseOnIdleTime": "2000"}
if "[GSFrame]" not in t:
    t = t.rstrip("\n") + ("\n\n" if t else "") + "[GSFrame]\n"
head, _, rest = t.partition("[GSFrame]\n")
sec, nxt, tail = rest.partition("\n[")
for k, v in want.items():
    if re.search(rf"(?m)^{k}=", sec):
        sec = re.sub(rf"(?m)^{k}=.*$", f"{k}={v}", sec)
    else:
        sec = f"{k}={v}\n" + sec
open(gui, "w", encoding="utf-8").write(head + "[GSFrame]\n" + sec + nxt + tail)
y = os.path.join(cfg, "config.yml")
if os.path.isfile(y):
    s = open(y, encoding="utf-8").read()
    s2 = re.sub(r"(?m)^(\s+Exclusive Fullscreen Mode:).*$", r"\1 Disable", s)
    if s2 != s:
        open(y, "w", encoding="utf-8").write(s2)
print("mouse not locked in fullscreen, cursor hidden when idle, borderless fullscreen")
PY

# ─── 4. Controllers ──────────────────────────────────────────────────────────
step "4. Controllers (any pad in RPCS3 / Dolphin)"
if ! ldconfig -p | grep 'libSDL3\.so' >/dev/null; then
    info "Installing SDL3 (used to detect the controller)..."
    sudo pacman -S --needed --noconfirm sdl3
fi
mkdir -p "$ESDE/scripts/game-start"
install -m 644 "$TOOLS/pad-sync.py" "$ESDE/scripts/pad-sync.py"
cat > "$ESDE/scripts/game-start/pad-sync.sh" <<'SH'
#!/usr/bin/env bash
# catchyOS-forge: point RPCS3 / Dolphin at the connected controller (args: rom, name, system, ...)
case "$3" in ps3|gc|wii) python3 -I "$HOME/ES-DE/scripts/pad-sync.py" ;; esac
exit 0
SH
chmod +x "$ESDE/scripts/game-start/pad-sync.sh"
SETTINGS="$ESDE/settings/es_settings.xml"
if [[ -f "$SETTINGS" ]]; then
    pgrep -x es-de >/dev/null && warn "ES-DE is running — quit it first, or it overwrites the setting below on exit"
    python3 -I - "$SETTINGS" <<'PY'
import re, sys
p = sys.argv[1]; t = open(p, encoding="utf-8").read()
line = '<bool name="CustomEventScripts" value="true" />'
pat = re.compile(r'<bool name="CustomEventScripts" value="[^"]*" />')
t = pat.sub(line, t) if pat.search(t) else t.rstrip("\n") + "\n" + line + "\n"
open(p, "w", encoding="utf-8").write(t)
PY
fi
python3 -I "$ESDE/scripts/pad-sync.py" && tail -1 "$ESDE/logs/pad-sync.log" 2>/dev/null || true
log "ES-DE runs pad-sync before every PS3 / GameCube / Wii game"

echo
log "Done. Start PS3 games from ES-DE as usual."
echo "  In a game: PS button = RPCS3 home menu (Exit Game). Alt+Tab / Super leave the game without blanking the screen."
