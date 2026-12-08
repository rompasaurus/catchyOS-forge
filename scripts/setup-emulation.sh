#!/usr/bin/env bash
#
# setup-emulation.sh — Full retro/console emulation setup from a ROM drive.
#
# Expects a drive laid out like:  <drive>/roms/<system>/...   (nes, snes, psx, ps2, ...)
#   <drive>/roms/bios/system   → RetroArch BIOS files
#   <drive>/roms/bios/ps2      → PCSX2 BIOS
#   <drive>/roms/bios/3ds      → Azahar sysdata (aes_keys, boot9, ...)
#   <drive>/roms/_saves        → save files imported into RetroArch (never overwritten)
#   <drive>/roms/<system>/gamelist.xml + media/  → ES-DE metadata and artwork
#
# What it does (safe to re-run; every step skips work that is already done):
#    1. Find the ROM drive (or --roms PATH), enable KDE automount, link ~/ROMs to it
#    2. Full system update + RetroArch, cores, ES-DE and every standalone emulator
#       (repo + AUR), DuckStation AppImage
#    3. BIOS files into RetroArch, PCSX2 and Azahar
#    4. RetroArch: 76 extra buildbot cores, controller autoconfig profiles, Vulkan,
#       CRT/LCD shaders, run-ahead, PS-button hotkeys, L3+R3 menu, save import
#    5. Gamelists on the drive: fix invalid XML (&), strip "[Master list #N]",
#       per-system default emulators, hide disc files covered by .m3u playlists
#    6. ES-DE: gamelist + artwork links to the drive, Apple II .m3u support,
#       9 themes (+ extra-small font option), PS4 controller layout
#    7. PCSX2 + Dolphin configs (PS-button hotkeys, L3+R3 menu/exit, Vulkan, upscaling),
#       PS3 firmware, PS4 pad + per-game fixes for RPCS3
#    8. Artwork: arcade + any game without art from libretro-thumbnails; copies art
#       for folder-style games (ScummVM, PS3 .ps3, ...) to the name ES-DE looks for
#    9. RetroAchievements login (token only; your password is never stored)
#   10. PS4: extracts <roms>/ps4/*/*.pkg (game, update, DLC) to ~/Games/PS4 for shadPS4
#   11. Tags games that have RetroAchievements in ES-DE (description line + collection)
#
# Usage: bash scripts/setup-emulation.sh [options]     (NOT with sudo)
#   --roms PATH           roms folder on the drive (default: auto-detect */roms)
#   --skip-packages       don't install/update packages
#   --skip-art            don't download arcade artwork
#   --no-achievements     don't ask for a RetroAchievements login
#   --reset-theme         re-apply the default theme settings (Art Book Next, x-small)
#   --ps4-controller      also run setup-ps4-bt-controller.sh
#   --skip-ps4            don't install the PS4 PKGs (needs ~1x their size free, ~40 min)
#   --ps4-dir PATH        where PS4 games are installed (default: ~/Games/PS4)
#
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; CYAN='\033[0;36m'; YELLOW='\033[1;33m'; BOLD='\033[1m'; NC='\033[0m'
log()  { echo -e "${GREEN}[+]${NC} $*"; }
info() { echo -e "${CYAN}[*]${NC} $*"; }
warn() { echo -e "${YELLOW}[!]${NC} $*"; }
err()  { echo -e "${RED}[x]${NC} $*"; }
step() { echo -e "\n${BOLD}${CYAN}── $* ──${NC}"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CFG="$SCRIPT_DIR/../configs/emulation"
TOOLS="$CFG/tools"

ROMS_ARG=""; SKIP_PKG=0; SKIP_ART=0; NO_RA=0; RESET_THEME=0; PS4_CTRL=0; SKIP_PS4=0; PS4_DIR="$HOME/Games/PS4"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --roms)            ROMS_ARG="${2:-}"; shift ;;
        --skip-packages)   SKIP_PKG=1 ;;
        --skip-art)        SKIP_ART=1 ;;
        --no-achievements) NO_RA=1 ;;
        --reset-theme)     RESET_THEME=1 ;;
        --ps4-controller)  PS4_CTRL=1 ;;
        --skip-ps4)        SKIP_PS4=1 ;;
        --ps4-dir)         PS4_DIR="${2:-}"; shift ;;
        -h|--help)         sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) err "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

if [[ $EUID -eq 0 ]]; then
    err "Run this WITHOUT sudo — it asks for your password when needed (paru refuses root)."
    exit 1
fi

echo -e "${CYAN}"
echo "  ┌──────────────────────────────────────────┐"
echo "  │      Emulation Setup (ES-DE + emus)       │"
echo "  │   RetroArch · PCSX2 · Dolphin · RPCS3 …   │"
echo "  │            CachyOS / Arch                 │"
echo "  └──────────────────────────────────────────┘"
echo -e "${NC}"

ESDE="$HOME/ES-DE"
RA="$HOME/.config/retroarch"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# ─── 1. Locate the ROM drive ─────────────────────────────────────────────────
step "1. ROM drive"

is_roms_dir() { [[ -d "$1" && -d "$1/bios" ]] && ls "$1"/*/gamelist.xml >/dev/null 2>&1; }

# KDE: mount USB drives automatically at login/plug-in (the ROMs must be mounted
# before ES-DE starts)
if command -v kwriteconfig6 >/dev/null; then
    for k in AutomountEnabled AutomountOnLogin AutomountOnPlugin; do
        kwriteconfig6 --file kded_device_automounterrc --group General --key "$k" true
    done
    log "KDE automount enabled for removable drives."
fi

ROMS=""
if [[ -n "$ROMS_ARG" ]]; then
    ROMS="$(realpath "$ROMS_ARG")"
    is_roms_dir "$ROMS" || { err "$ROMS doesn't look like a roms folder (needs bios/ and <system>/gamelist.xml)"; exit 1; }
else
    for c in /run/media/"$USER"/*/roms /media/"$USER"/*/roms /mnt/*/roms "$HOME"/ROMs; do
        if is_roms_dir "$c"; then ROMS="$(realpath "$c")"; break; fi
    done
fi
if [[ -z "$ROMS" ]]; then
    err "No ROM drive found. Plug it in (and open it once in Dolphin so it mounts), or pass --roms /path/to/roms"
    exit 1
fi
log "ROMs: $ROMS ($(ls -d "$ROMS"/*/ | grep -vc '/_\|/bios/') system folders)"

if [[ -L "$HOME/ROMs" || ! -e "$HOME/ROMs" ]]; then
    ln -sfn "$ROMS" "$HOME/ROMs"
    log "~/ROMs → $ROMS"
elif [[ "$(realpath "$HOME/ROMs")" != "$ROMS" ]]; then
    warn "~/ROMs is a real folder, not a link — leaving it alone; ES-DE will be pointed at $ROMS"
fi

# ─── 2. Packages ─────────────────────────────────────────────────────────────
step "2. Packages"

if [[ $SKIP_PKG -eq 1 ]]; then
    info "Skipped (--skip-packages)."
else
    if ! command -v paru >/dev/null; then
        info "Installing paru (AUR helper)..."
        sudo pacman -S --needed --noconfirm paru || {
            sudo pacman -S --needed --noconfirm base-devel git
            git clone https://aur.archlinux.org/paru-bin.git "$TMP/paru-bin"
            (cd "$TMP/paru-bin" && makepkg -si --noconfirm)
        }
    fi

    info "Full system update + RetroArch, cores and repo emulators (partial upgrades break Arch)..."
    sudo pacman -Syu --needed --noconfirm \
        git python curl unzip rsync \
        retroarch retroarch-assets-ozone retroarch-assets-xmb retroarch-assets-glui \
        libretro-shaders-slang libretro-core-info \
        libretro-mesen libretro-snes9x libretro-bsnes libretro-bsnes-hd \
        libretro-mgba libretro-gambatte libretro-sameboy \
        libretro-genesis-plus-gx libretro-picodrive libretro-blastem \
        libretro-beetle-pce libretro-beetle-pce-fast libretro-beetle-psx-hw \
        libretro-mupen64plus-next libretro-parallel-n64 \
        libretro-melonds libretro-desmume libretro-flycast \
        libretro-scummvm libretro-dolphin libretro-ppsspp \
        libretro-mame libretro-nestopia libretro-kronos libretro-fbneo-git \
        dolphin-emu ppsspp \
        dotnet-sdk unzip \
        mame mednafen ares-emu scummvm mgba-qt snes9x-gtk stella vice desmume fs-uae fs-uae-launcher

    info "AUR: ES-DE and main standalone emulators..."
    paru -S --needed --noconfirm --skipreview \
        emulationstation-de pcsx2-latest-bin rpcs3-bin xenia-edge-bin aur/azahar

    info "AUR: alternative emulators (a failed build doesn't stop the rest)..."
    paru -S --needed --noconfirm --skipreview \
        bigpemu-bin flycast-bin melonds-bin dosbox-staging-bin blastem-bin rmg-bin gopher64-bin \
        supermodel-bin ymir-bin skyemu-bin \
        amiberry sameboy fuse-emulator atari800 nestopia gearboy geargrafx \
        || warn "Some optional AUR emulators failed to build (ES-DE uses others for those systems)."
fi

# DuckStation: the AUR -bin package fails to build; ES-DE finds the AppImage in ~/Applications
DS="$HOME/Applications/DuckStation-x64.AppImage"
if [[ ! -x "$DS" ]]; then
    info "Downloading DuckStation AppImage..."
    mkdir -p "$HOME/Applications"
    if curl -fL --retry 3 -o "$DS.part" \
        https://github.com/stenzek/duckstation/releases/download/latest/DuckStation-x64.AppImage; then
        mv "$DS.part" "$DS"; chmod +x "$DS"; log "DuckStation → $DS"
    else
        rm -f "$DS.part"; warn "DuckStation download failed (PS1 still works through RetroArch)."
    fi
fi

# ─── 3. BIOS ─────────────────────────────────────────────────────────────────
step "3. BIOS files"

mkdir -p "$RA/system" "$HOME/.config/PCSX2/bios" "$HOME/.local/share/azahar-emu/sysdata"
[[ -d "$ROMS/bios/system" ]] && rsync -a --ignore-existing "$ROMS/bios/system/" "$RA/system/" \
    && log "RetroArch BIOS: $(find "$RA/system" -type f | wc -l) files"
[[ -d "$ROMS/bios/ps2" ]] && rsync -a --ignore-existing "$ROMS/bios/ps2/" "$HOME/.config/PCSX2/bios/" \
    && log "PCSX2 BIOS: $(ls "$HOME/.config/PCSX2/bios" | tr '\n' ' ')"
[[ -d "$ROMS/bios/3ds" ]] && rsync -a --ignore-existing "$ROMS/bios/3ds/" "$HOME/.local/share/azahar-emu/sysdata/" \
    && log "Azahar sysdata: $(ls "$HOME/.local/share/azahar-emu/sysdata" | tr '\n' ' ')"
# Azahar: any controller (SDL GameController buttons from all pads), PS-button hotkeys
python3 -I "$TOOLS/azahar-controls.py" "$HOME/.config/azahar-emu/qt-config.ini"

# ─── 4. RetroArch ────────────────────────────────────────────────────────────
step "4. RetroArch"

# Extra cores that Arch doesn't package (ES-DE looks in ~/.config/retroarch/cores too)
mkdir -p "$RA/cores"
BUILDBOT="https://buildbot.libretro.com/nightly/linux/x86_64/latest"
got=0; failed=()
while read -r core; do
    [[ -z "$core" || -f "$RA/cores/${core}_libretro.so" ]] && continue
    if curl -fsL --retry 2 -o "$TMP/$core.zip" "$BUILDBOT/${core}_libretro.so.zip" \
        && unzip -oq "$TMP/$core.zip" -d "$RA/cores"; then
        got=$((got+1))
    else
        failed+=("$core")
    fi
done < "$CFG/retroarch-cores.txt"
log "Cores: $got downloaded, $(ls "$RA/cores"/*.so 2>/dev/null | wc -l) in $RA/cores"
[[ ${#failed[@]} -gt 0 ]] && warn "Not on buildbot right now: ${failed[*]}"

# Controller autoconfig profiles (Arch's retroarch ships none). Menu-toggle lines are
# stripped so the PS button stays a pure hotkey modifier.
if [[ ! -d "$RA/autoconfig/sdl2" ]]; then
    info "Fetching controller profiles..."
    git clone -q --depth 1 https://github.com/libretro/retroarch-joypad-autoconfig "$TMP/autoconfig"
    mkdir -p "$RA/autoconfig"
    cp -r "$TMP/autoconfig/sdl2" "$TMP/autoconfig/udev" "$RA/autoconfig/"
    find "$RA/autoconfig" -name '*.cfg' -exec sed -i '/^input_menu_toggle_btn/d' {} +
    log "Controller profiles → $RA/autoconfig"
fi

if pgrep -x retroarch >/dev/null; then
    warn "RetroArch is running — it rewrites its config on exit. Close it and re-run to apply settings."
else
    bash "$TOOLS/configure-retroarch.sh" "$ROMS"
fi

# ─── 5. Gamelists on the drive ───────────────────────────────────────────────
step "5. Gamelists"

if pgrep -x es-de >/dev/null; then
    info "Closing ES-DE (it would write its in-memory gamelists back over the fixes)..."
    pkill -TERM -x es-de || true
    for _ in $(seq 20); do pgrep -x es-de >/dev/null || break; sleep 0.5; done
fi
mkdir -p "$ESDE/gamelist-backups"
python3 -I "$TOOLS/fix-gamelists.py" "$ROMS" "$ESDE/gamelist-backups/$(date +%Y%m%d-%H%M%S)"
python3 -I "$TOOLS/hide-multidisc-files.py" "$ROMS" --apply | tail -1

# ─── 6. ES-DE ────────────────────────────────────────────────────────────────
step "6. ES-DE"

mkdir -p "$ESDE"/{gamelists,downloaded_media,custom_systems,themes,settings}

# Gamelists + artwork stay on the drive; ES-DE reaches them through ~/ROMs links,
# so a different drive only needs ~/ROMs re-pointed.
n=0
for d in "$ROMS"/*/; do
    sys="$(basename "$d")"
    [[ "$sys" == _* || "$sys" == bios ]] && continue
    [[ -f "$d/gamelist.xml" ]] || continue
    mkdir -p "$ESDE/gamelists/$sys" "$d/media"
    ln -sfn "$HOME/ROMs/$sys/gamelist.xml" "$ESDE/gamelists/$sys/gamelist.xml"
    ln -sfn "$HOME/ROMs/$sys/media" "$ESDE/downloaded_media/$sys"
    n=$((n+1))
done
log "Linked gamelists + media for $n systems"

cp "$CFG/es-de/custom_systems/es_systems.xml" "$ESDE/custom_systems/es_systems.xml"
cp "$CFG/es-de/custom_systems/es_find_rules.xml" "$ESDE/custom_systems/es_find_rules.xml"
mkdir -p "$ESDE/gamelists/ps4"; [[ -d "$ROMS/ps4" ]] && ln -sfn "$ROMS/ps4/gamelist.xml" "$ESDE/gamelists/ps4/gamelist.xml"
log "Custom systems: Apple II .m3u playlists"

while read -r url; do
    [[ -z "$url" ]] && continue
    name="$(basename "$url" .git)"
    if [[ -d "$ESDE/themes/$name/.git" ]]; then
        git -C "$ESDE/themes/$name" checkout -q -- . 2>/dev/null || true   # drop old font patch
        git -C "$ESDE/themes/$name" pull -q --ff-only || warn "Couldn't update theme $name"
    else
        git clone -q --depth 1 "$url" "$ESDE/themes/$name" || warn "Couldn't download theme $name"
    fi
done < "$CFG/es-de/themes.txt"
python3 -I "$TOOLS/patch-theme-fonts.py" "$ESDE/themes"
log "Themes: $(ls "$ESDE/themes" | wc -l) installed"

# es_settings.xml is a flat list of <bool|int|string name=".." value=".." /> lines
SETTINGS="$ESDE/settings/es_settings.xml"
FIRST_RUN=0; [[ -f "$SETTINGS" ]] || FIRST_RUN=1
es_set() { # type name value
    python3 -I - "$SETTINGS" "$1" "$2" "$3" <<'PY'
import os, re, sys
path, typ, name, val = sys.argv[1:]
t = open(path).read() if os.path.exists(path) else '<?xml version="1.0"?>\n'
line = f'<{typ} name="{name}" value="{val}" />'
pat = re.compile(rf'<\w+ name="{re.escape(name)}" value="[^"]*" />')
t = pat.sub(line, t) if pat.search(t) else t.rstrip("\n") + "\n" + line + "\n"
open(path, "w").write(t)
PY
}
es_set string InputControllerType ps4
[[ "$(realpath "$HOME/ROMs" 2>/dev/null)" == "$ROMS" ]] && es_set string ROMDirectory "" \
    || es_set string ROMDirectory "$ROMS"
if [[ $FIRST_RUN -eq 1 || $RESET_THEME -eq 1 ]]; then
    es_set string Theme art-book-next-es-de
    es_set string ThemeVariant gamelist-list-metadata-screenshot-cover-nh
    es_set string ThemeColorScheme dark-screenshots
    es_set string ThemeFontSize x-small
    log "Theme: Art Book Next, x-small text, list + metadata + screenshot + cover"
else
    info "Keeping your current ES-DE theme (use --reset-theme for the default)."
fi

# ─── 7. Standalone emulators ─────────────────────────────────────────────────
step "7. PCSX2 · Dolphin · RPCS3"

install_cfg() { # template dest — backs up the old file once, keeps a [Achievements] section
    local src="$1" dst="$2"
    mkdir -p "$(dirname "$dst")"
    if [[ -f "$dst" ]] && cmp -s <(sed '/^\[Achievements\]/,$d' "$dst" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}') "$src"; then
        return 0
    fi
    local keep=""
    [[ -f "$dst" ]] && { cp -n "$dst" "$dst.bak-forge"; keep="$(sed -n '/^\[Achievements\]/,$p' "$dst")"; }
    cp "$src" "$dst"
    if [[ -n "$keep" ]]; then printf '\n%s\n' "$keep" >> "$dst"; fi
    log "Config: $dst"
}
install_cfg "$CFG/pcsx2/PCSX2.ini" "$HOME/.config/PCSX2/inis/PCSX2.ini"
for f in Dolphin.ini GFX.ini GCPadNew.ini Hotkeys.ini; do
    install_cfg "$CFG/dolphin/$f" "$HOME/.config/dolphin-emu/$f"
done

if command -v rpcs3 >/dev/null && [[ ! -f "$HOME/.config/rpcs3/dev_flash/vsh/etc/version.txt" ]]; then
    info "Installing PS3 firmware (official Sony download)..."
    pup="$(curl -fs --max-time 30 http://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt \
        | grep -o 'http[^;]*PS3UPDAT\.PUP' | head -1 || true)"
    if [[ -n "$pup" ]] && curl -fL --retry 3 -o "$TMP/PS3UPDAT.PUP" "$pup"; then
        rpcs3 --installfw "$TMP/PS3UPDAT.PUP" >/dev/null 2>&1 || true
    fi
    if [[ -f "$HOME/.config/rpcs3/dev_flash/vsh/etc/version.txt" ]]; then
        log "PS3 firmware installed."
    else
        warn "PS3 firmware not installed — in RPCS3: File > Install Firmware."
    fi
fi

# RPCS3: PS4 pad via SDL as player 1 (without this the pad does nothing);
# per-game fixes (Demon's Souls: Write Color Buffers, else the world renders black)
if command -v rpcs3 >/dev/null; then
    mkdir -p "$HOME/.config/rpcs3/input_configs/global" "$HOME/.config/rpcs3/custom_configs"
    [[ -f "$HOME/.config/rpcs3/input_configs/global/Default.yml" ]] || {
        cp "$CFG/rpcs3/Default.yml" "$HOME/.config/rpcs3/input_configs/global/Default.yml"
        log "RPCS3: PS4 controller mapped (SDL, player 1). PS button opens RPCS3's home menu (exit game)."; }
    cp -n "$CFG"/rpcs3/custom_configs/*.yml "$HOME/.config/rpcs3/custom_configs/"
    # disc keys for encrypted .iso images, folder games, borderless window, any controller
    bash "$SCRIPT_DIR/fix-ps3.sh" --roms "$ROMS" || warn "fix-ps3.sh failed - run it again: bash scripts/fix-ps3.sh"
fi

# ─── 8. Arcade artwork ───────────────────────────────────────────────────────
step "8. Artwork"

if [[ $SKIP_ART -eq 1 ]]; then
    info "Skipped (--skip-art)."
else
    mkdir -p "$TMP/lists"
    for repo in MAME FBNeo_-_Arcade_Games SNK_-_Neo_Geo; do
        git clone -q --filter=blob:none --no-checkout \
            "https://github.com/libretro-thumbnails/$repo.git" "$TMP/thumbs-$repo" \
            && git -C "$TMP/thumbs-$repo" ls-tree -r --name-only HEAD > "$TMP/lists/$repo.list" \
            || warn "Couldn't list libretro-thumbnails/$repo"
    done
    python3 -I "$TOOLS/fetch-arcade-art.py" "$ROMS" "$TMP/lists" | tail -15
    info "Looking up art for every other game that has none..."
    python3 -I "$TOOLS/fetch-missing-art.py" "$ROMS" --apply | tail -20
fi
# ES-DE wants folder-games' art under the full folder name ("X.scummvm.png") — copy it
python3 -I "$TOOLS/fix-media-names.py" "$ROMS" --apply | tail -12

# ─── 9. RetroAchievements ────────────────────────────────────────────────────
step "9. RetroAchievements"

if [[ $NO_RA -eq 1 ]]; then
    info "Skipped (--no-achievements)."
elif grep -qE '^cheevos_token = "[^"]+"' "$RA/retroarch.cfg" 2>/dev/null \
        && grep -q '^cheevos_enable = "true"' "$RA/retroarch.cfg"; then
    log "Already logged in as $(sed -n 's/^cheevos_username = "\(.*\)"/\1/p' "$RA/retroarch.cfg")."
elif [[ ! -t 0 ]]; then
    info "No terminal to ask for a login — re-run interactively to set up achievements."
else
    echo "  Achievements for RetroArch systems, PS2 (PCSX2) and GameCube (Dolphin)."
    echo "  Free account: https://retroachievements.org — leave the username empty to skip."
    read -rp "  RetroAchievements username: " RA_USER
    if [[ -n "$RA_USER" ]]; then
        read -rsp "  Password (not stored, only used to get a login token): " RA_PASS; echo
        resp="$(curl -s -A "catchyOS-forge/1.0" --form-string r=login2 --form-string "u=$RA_USER" \
            --form-string "p=$RA_PASS" https://retroachievements.org/dorequest.php)"
        unset RA_PASS
        RA_JSON="$resp" python3 -I - "$HOME" <<'PY'
import json, os, re, sys
home = sys.argv[1]
d = json.loads(os.environ["RA_JSON"] or "{}")
if not d.get("Success"):
    print("\033[0;31m[x]\033[0m Login failed:", d.get("Error", "no response")); sys.exit(0)
user, tok = d["User"], d["Token"]

p = f"{home}/.config/retroarch/retroarch.cfg"
t = open(p).read() if os.path.exists(p) else ""
for k, v in {"cheevos_enable": "true", "cheevos_username": user, "cheevos_token": tok,
             "cheevos_password": "", "cheevos_hardcore_mode_enable": "false",
             "cheevos_richpresence_enable": "true", "cheevos_badges_enable": "true"}.items():
    line = f'{k} = "{v}"'
    t, n = re.subn(rf"^{k} = .*$", lambda m: line, t, flags=re.M)
    if not n: t += line + "\n"
open(p, "w").write(t)

p = f"{home}/.config/PCSX2/inis/PCSX2.ini"
if os.path.exists(p):
    t = re.sub(r"\n*\[Achievements\]\n(?:[^\[].*\n?)*", "\n", open(p).read()).rstrip("\n")
    t += ("\n\n[Achievements]\nEnabled = true\nChallengeMode = false\nNotifications = true\n"
          f"LeaderboardNotifications = true\nSoundEffects = true\nOverlays = true\n"
          f"Username = {user}\nToken = {tok}\n")
    open(p, "w").write(t)

p = f"{home}/.config/dolphin-emu/RetroAchievements.ini"
os.makedirs(os.path.dirname(p), exist_ok=True)
open(p, "w").write(f"[Achievements]\nEnabled = True\nUsername = {user}\nApiToken = {tok}\n"
                   "HardcoreEnabled = False\nProgressEnabled = True\nBadgesEnabled = True\n")
os.chmod(p, 0o600)
print(f"\033[0;32m[+]\033[0m Logged in as {user} ({d.get('Score', 0)} points) — RetroArch, PCSX2, Dolphin."
      " Hardcore off so save states keep working.")
PY
    fi
fi

# ─── 10. PS4 games ───────────────────────────────────────────────────────────
step "10. PS4 games (shadPS4)"
if [[ $SKIP_PS4 -eq 1 ]]; then
    info "Skipped (--skip-ps4)."
elif compgen -G "$ROMS/ps4/*/*.pkg" >/dev/null || compgen -G "$ROMS/ps4/*.pkg" >/dev/null; then
    need=$(du -sb "$ROMS/ps4" | cut -f1); mkdir -p "$PS4_DIR"
    free=$(df -B1 --output=avail "$PS4_DIR" | tail -1)
    if (( free < need )); then
        warn "PS4: need $((need/1024**3)) GB free in $PS4_DIR, have $((free/1024**3)) GB — skipped"
    else
        bash "$TOOLS/install-ps4-games.sh" "$ROMS" "$PS4_DIR" || warn "PS4 install had errors (see above)"
    fi
else
    info "No PS4 PKGs on the drive."
fi

# ─── 11. Achievement tags in ES-DE ───────────────────────────────────────────
step "11. RetroAchievements tags"
if [[ $NO_RA -eq 1 ]]; then
    info "Skipped (--no-achievements)."
elif ! grep -q '^cheevos_token = "[^"]' "$HOME/.config/retroarch/retroarch.cfg" 2>/dev/null; then
    info "Not logged in to RetroAchievements — skipped."
else
    RAH="$HOME/.local/share/emu-tools/RAHasher"
    if [[ ! -x "$RAH" ]]; then
        info "Building RAHasher (RetroAchievements' own hashing tool)..."
        src=$(mktemp -d)
        git clone -q --depth 1 --recurse-submodules --shallow-submodules \
            https://github.com/RetroAchievements/RALibretro "$src" &&
        make -C "$src" -f Makefile.RAHasher HAVE_CHD=1 -j"$(nproc)" >/dev/null 2>&1 &&
        install -Dm755 "$src/bin64/RAHasher" "$RAH" || warn "RAHasher build failed"
        rm -rf "$src"
    fi
    if [[ -x "$RAH" ]]; then
        info "Checking every game against RetroAchievements (first run ~1 h: counts are fetched at 1/s, then cached)..."
        pgrep -x es-de >/dev/null && { pkill -TERM -x es-de || true; sleep 3; }
        python3 -I "$TOOLS/tag-retroachievements.py" "$ROMS" --hasher "$RAH" --apply | tail -6 \
            || warn "Achievement tagging failed (re-run the script later)"
    fi
fi

# ─── 12. PS4 controller (optional) ───────────────────────────────────────────
if [[ $PS4_CTRL -eq 1 ]]; then
    step "12. PS4 / PS5 Bluetooth controller"
    bash "$SCRIPT_DIR/setup-ps4-bt-controller.sh"
fi

# ─── Done ────────────────────────────────────────────────────────────────────
step "Done"
echo "  Start ES-DE from the app menu (or run: es-de)."
echo ""
echo "  Controller (PS4 layout, same in RetroArch / PCSX2 / Dolphin):"
echo "    Click both sticks (L3+R3) .. RetroArch menu · PS2 pause menu · GameCube: exit"
echo "    PS + Triangle ............. RetroArch menu / PS2 pause menu"
echo "    PS + Options .............. exit game back to ES-DE"
echo "    PS + R1 / PS + L1 ......... save / load state"
echo "    PS + R2 ................... fast-forward"
echo "    PS button (PS3) ........... RPCS3 home menu (exit game)"
echo "    L3+R3 (PS4) ............... quit shadPS4"
echo ""
echo "  One-time manual steps:"
echo "    • Steam running? Settings > Controller > turn off 'Guide button focuses Steam'"
echo "    • PS4 controller drops after sleep: bash scripts/setup-ps4-bt-controller.sh"
