#!/usr/bin/env bash
#
# setup-steamdeck.sh — The emulation setup (ES-DE + emulators + RetroAchievements in Steam)
# for the Steam Deck, with the games copied over the network from the PC's shared ROM drive.
#
# SteamOS version of setup-emulation.sh. The differences:
#   - SteamOS's system files are read-only (no pacman): emulators are Flatpaks (RetroArch,
#     PCSX2, Dolphin, Azahar) and the ES-DE AppImage, all under your user
#   - the ROM drive is the PC's Windows share (default //DOOKINTEL/roms = K:\roms), mounted read-only
#   - only systems the Deck runs well are copied, and only the games we also put in Steam on
#     the PC: RetroAchievements-compatible and rated 70 % or better. Small systems first, then
#     the disc systems best-rated first, until the SD card (or internal storage) is full
#   - settings tuned for the Deck's 1280x800 screen (EmuDeck's community defaults)
#   - hotkeys are View (Select) + button: in Game Mode Steam keeps the Steam button and every
#     controller (Deck, PS4/PS5, Xbox) reaches the emulators as a Steam virtual gamepad
#   - RetroAchievements in Steam's own pages through Decky Loader + Achievement Companion
#     (the Deck original of the Rcheevo Bridge plugin used on Windows)
#
# Run in Desktop Mode, in Konsole (NOT with sudo):
#   git clone https://github.com/rompasaurus/catchyOS-forge ~/catchyOS-forge
#   bash ~/catchyOS-forge/scripts/setup-steamdeck.sh
# Safe to re-run: copied games, installed apps and logins are kept; new games are added.
#
# Options:
#   --host NAME|IP        PC sharing the ROM drive (default DOOKINTEL, falls back to 192.168.2.106)
#   --share NAME          Windows share with the games (default roms = the PC's K:\roms;
#                         a share of the whole drive with a roms/ folder inside works too)
#   --user NAME           Windows account for the share (asked if not given)
#   --roms PATH           use an already-mounted roms folder instead of mounting the share
#   --dest sd|internal|PATH   where the games go (default: the SD card if there is one)
#   --select ra-top|ra|all    ra-top (default): RetroAchievements + rated >= 70 %;
#                         ra: every game with achievements; all: every game of the Deck systems
#   --min-rating N        rating cut-off for ra-top (default 70)
#   --reserve GB          space to leave free on the destination (default 20)
#   --gc-rvz / --no-gc-rvz    compress GameCube ISOs to RVZ while copying (~half the size,
#                         achievements still work). Default: only when everything wouldn't fit
#   --persist-mount       also mount the share at every boot (/etc/fstab, waits for the network)
#   --skip-copy           don't copy games (set up / update everything else)
#   --skip-apps           don't install / update apps
#   --no-achievements     don't ask for a RetroAchievements login
#   --no-steam            don't add the games to Steam
#   --no-decky            don't install Decky Loader + Achievement Companion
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

HOST="DOOKINTEL"; HOST_IP="192.168.2.106"; SHARE="roms"; WIN_USER=""; ROMS_ARG=""
DEST_ARG=""; SELECT="ra-top"; MIN_RATING=70; RESERVE_GB=20; GC_RVZ="auto"; PERSIST=0
SKIP_COPY=0; SKIP_APPS=0; NO_RA=0; NO_STEAM=0; NO_DECKY=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --host)            HOST="${2:-}"; HOST_IP=""; shift ;;
        --share)           SHARE="${2:-}"; shift ;;
        --user)            WIN_USER="${2:-}"; shift ;;
        --roms)            ROMS_ARG="${2:-}"; shift ;;
        --dest)            DEST_ARG="${2:-}"; shift ;;
        --select)          SELECT="${2:-}"; shift ;;
        --min-rating)      MIN_RATING="${2:-}"; shift ;;
        --reserve)         RESERVE_GB="${2:-}"; shift ;;
        --gc-rvz)          GC_RVZ=1 ;;
        --no-gc-rvz)       GC_RVZ=0 ;;
        --persist-mount)   PERSIST=1 ;;
        --skip-copy)       SKIP_COPY=1 ;;
        --skip-apps)       SKIP_APPS=1 ;;
        --no-achievements) NO_RA=1 ;;
        --no-steam)        NO_STEAM=1 ;;
        --no-decky)        NO_DECKY=1 ;;
        -h|--help)         sed -n '2,46p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) err "Unknown option: $1"; exit 1 ;;
    esac
    shift
done
case "$SELECT" in ra-top|ra|all) ;; *) err "--select must be ra-top, ra or all"; exit 1 ;; esac

if [[ $EUID -eq 0 ]]; then
    err "Run this WITHOUT sudo — it asks for your password when it needs it."; exit 1
fi

echo -e "${CYAN}"
echo "  ┌──────────────────────────────────────────┐"
echo "  │   Emulation Setup — Steam Deck Edition    │"
echo "  │  ES-DE · RetroArch · PCSX2 · Dolphin · …  │"
echo "  │   games from the PC · achievements in Steam│"
echo "  └──────────────────────────────────────────┘"
echo -e "${NC}"

if ! grep -qi steamos /etc/os-release 2>/dev/null; then
    warn "This isn't SteamOS. On CachyOS / Arch use setup-emulation.sh instead."
    read -rp "Continue anyway? [y/N] " ans; [[ "$ans" =~ ^[Yy]$ ]] || exit 0
fi

ESDE="$HOME/ES-DE"
FORGE="$HOME/.local/share/forge"
APPS="$HOME/Applications"
RA="$HOME/.var/app/org.libretro.RetroArch/config/retroarch"
PCSX2_DIR="$HOME/.var/app/net.pcsx2.PCSX2/config/PCSX2"
DOLPHIN_DIR="$HOME/.var/app/org.DolphinEmu.dolphin-emu/config/dolphin-emu"
AZAHAR_CFG="$HOME/.var/app/org.azahar_emu.Azahar/config/azahar-emu"
AZAHAR_DATA="$HOME/.var/app/org.azahar_emu.Azahar/data/azahar-emu"
# systems the Deck runs well (PS3 / PS4 / Xbox 360 / Wii U / Switch: no)
DECK_SKIP="ps3 ps4 ps5 xbox360 wiiu switch"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$FORGE" "$APPS" "$ESDE"

# sudo needs a password; a new Deck has none
need_sudo() {
    sudo -n true 2>/dev/null && return 0
    if passwd -S "$USER" 2>/dev/null | awk '{print $2}' | grep -q '^NP$'; then
        warn "Your Deck user has no password yet; mounting the share and installing Decky need one."
        info "Choose a password now (you'll need it for sudo from now on):"
        passwd
    fi
    sudo -v
}

# ─── 1. ROM share ────────────────────────────────────────────────────────────
step "1. ROMs from the PC"

SRC=""
if [[ -n "$ROMS_ARG" ]]; then
    SRC="$(realpath "$ROMS_ARG")"
elif [[ $SKIP_COPY -eq 1 ]]; then
    info "Skipped (--skip-copy)."
else
    MNT="/mnt/${SHARE,,}"
    if mountpoint -q "$MNT"; then
        log "Share already mounted: $MNT"
    else
        need_sudo
        if [[ -n "$HOST_IP" ]] && ! getent hosts "$HOST" >/dev/null 2>&1; then
            info "$HOST doesn't resolve on this network - using $HOST_IP"; HOST="$HOST_IP"
        fi
        CRED="$HOME/.config/forge/smb-${SHARE,,}.cred"
        if [[ ! -f "$CRED" ]]; then
            echo "  The PC's shared drive //$HOST/$SHARE needs the Windows account you sign in with"
            echo "  (a Microsoft account: its e-mail address + password). Saved only on this Deck: $CRED"
            [[ -n "$WIN_USER" ]] || read -rp "  Windows user: " WIN_USER
            read -rsp "  Windows password: " WIN_PASS; echo
            mkdir -p "$(dirname "$CRED")"; umask 077
            printf 'username=%s\npassword=%s\n' "$WIN_USER" "$WIN_PASS" > "$CRED"
            umask 022; unset WIN_PASS
        fi
        command -v mount.cifs >/dev/null || [[ -x /usr/bin/mount.cifs || -x /sbin/mount.cifs ]] \
            || warn "mount.cifs not found - if the mount fails, SteamOS is missing cifs-utils"
        sudo mkdir -p "$MNT"
        OPTS="ro,credentials=$CRED,uid=$(id -u),gid=$(id -g),iocharset=utf8,vers=3.0,nofail"
        if ! sudo mount -t cifs "//$HOST/$SHARE" "$MNT" -o "$OPTS"; then
            err "Couldn't mount //$HOST/$SHARE. Check: the PC is on, same network, the share name,"
            err "and the Windows login (delete $CRED to type it again)."; exit 1
        fi
        log "Mounted //$HOST/$SHARE → $MNT (read-only)"
        if [[ $PERSIST -eq 1 ]] && ! grep -q " $MNT cifs " /etc/fstab; then
            echo "//$HOST/$SHARE $MNT cifs $OPTS,_netdev,x-systemd.automount,x-systemd.idle-timeout=600 0 0" \
                | sudo tee -a /etc/fstab >/dev/null
            sudo systemctl daemon-reload
            log "Share mounts automatically from now on (/etc/fstab)"
        fi
    fi
    SRC="$MNT"; [[ -d "$MNT/bios" || ! -d "$MNT/roms" ]] || SRC="$MNT/roms"   # share = roms, or a drive with roms/
fi
if [[ -n "$SRC" && ! -d "$SRC/bios" ]]; then
    err "$SRC doesn't look like the roms folder (no bios/ inside)"; exit 1
fi

# destination: SD card (largest one mounted under /run/media) unless told otherwise
pick_sd() {
    findmnt -rn -o TARGET,FSTYPE 2>/dev/null | awk '$1 ~ /^\/run\/media\// && $2 != "cifs" {print $1}' |
        while read -r m; do echo "$(df -B1 --output=avail "$m" | tail -1) $m"; done | sort -rn | head -1 | cut -d' ' -f2-
}
if [[ -z "$DEST_ARG" && -L "$HOME/ROMs" && -d "$HOME/ROMs" ]]; then
    ROMS="$(readlink -f "$HOME/ROMs")"                  # keep an earlier run's choice
else
    case "${DEST_ARG:-auto}" in
        auto)     BASE="$(pick_sd)"; BASE="${BASE:-$HOME}" ;;
        sd)       BASE="$(pick_sd)"; [[ -n "$BASE" ]] || { err "No SD card found."; exit 1; } ;;
        internal) BASE="$HOME" ;;
        *)        BASE="$DEST_ARG" ;;
    esac
    ROMS="$BASE/Emulation/roms"
fi
mkdir -p "$ROMS"
if [[ -L "$HOME/ROMs" || ! -e "$HOME/ROMs" ]]; then ln -sfn "$ROMS" "$HOME/ROMs"; fi
log "Games go to $ROMS ($(df -h --output=avail "$ROMS" | tail -1 | tr -d ' ') free) · ~/ROMs → there"

# ─── 2. Apps ─────────────────────────────────────────────────────────────────
step "2. Apps (Flatpak + AppImage, no system changes)"

FLATPAKS=(org.libretro.RetroArch net.pcsx2.PCSX2 org.DolphinEmu.dolphin-emu org.azahar_emu.Azahar)
if [[ $SKIP_APPS -eq 1 ]]; then
    info "Skipped (--skip-apps)."
else
    flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    info "Installing / updating ${FLATPAKS[*]} ..."
    flatpak install --user -y --noninteractive flathub "${FLATPAKS[@]}" >/dev/null
    flatpak update --user -y --noninteractive "${FLATPAKS[@]}" >/dev/null || true
    for app in "${FLATPAKS[@]}"; do
        flatpak override --user --filesystem=host --filesystem=/run/media --filesystem=/mnt "$app"
    done
    log "Flatpaks: RetroArch, PCSX2, Dolphin, Azahar (can read the SD card and the share)"

    url="$(curl -fsL https://es-de.org/ | grep -o 'https://[^"]*ES-DE_x64_SteamDeck\.AppImage' | head -1 || true)"
    url="${url:-https://packages.es-de.org/release/3.5.0/ES-DE_x64_SteamDeck.AppImage}"
    have="$(cat "$FORGE/es-de.url" 2>/dev/null || true)"
    if [[ "$url" != "$have" || ! -x "$APPS/ES-DE.AppImage" ]]; then
        info "Downloading ES-DE ($(basename "$(dirname "$url")"))..."
        curl -fL --retry 3 -o "$APPS/ES-DE.AppImage.part" "$url"
        mv "$APPS/ES-DE.AppImage.part" "$APPS/ES-DE.AppImage"; chmod +x "$APPS/ES-DE.AppImage"
        echo "$url" > "$FORGE/es-de.url"; rm -rf "$FORGE/es-de-systems"
    fi
    log "ES-DE → $APPS/ES-DE.AppImage"
fi

# ES-DE's own system definitions + emulator find rules (inside the AppImage) for the tools
if [[ ! -f "$FORGE/es-de-systems/es_systems.xml" && -x "$APPS/ES-DE.AppImage" ]]; then
    (cd "$TMP" && "$APPS/ES-DE.AppImage" --appimage-extract >/dev/null 2>&1) || true
    f="$(find "$TMP/squashfs-root" -path '*systems/linux/es_systems.xml' 2>/dev/null | head -1)"
    if [[ -n "$f" ]]; then
        mkdir -p "$FORGE/es-de-systems"; cp "$(dirname "$f")"/es_*.xml "$FORGE/es-de-systems/"
    fi
    rm -rf "$TMP/squashfs-root"
fi
[[ -f "$FORGE/es-de-systems/es_systems.xml" ]] || { err "Couldn't read ES-DE's system list from the AppImage"; exit 1; }
export ESDE_SYSTEMS_XML="$FORGE/es-de-systems/es_systems.xml"
export ESDE_CUSTOM_SYSTEMS_XML="$ESDE/custom_systems/es_systems.xml"

# RetroArch cores: every core Arch packages for the desktop setup + the extra list
CORES="mesen snes9x bsnes bsnes_hd_beta mgba gambatte sameboy genesis_plus_gx picodrive blastem
       mednafen_pce mednafen_pce_fast mednafen_psx_hw mupen64plus_next parallel_n64 melonds desmume
       flycast scummvm dolphin ppsspp mame nestopia kronos fbneo $(tr '\n' ' ' < "$CFG/retroarch-cores.txt")"
if [[ $SKIP_APPS -eq 0 ]]; then
    mkdir -p "$RA/cores"
    BUILDBOT="https://buildbot.libretro.com/nightly/linux/x86_64/latest"
    got=0; failed=()
    for core in $CORES; do
        [[ -f "$RA/cores/${core}_libretro.so" ]] && continue
        if curl -fsL --retry 2 -o "$TMP/$core.zip" "$BUILDBOT/${core}_libretro.so.zip" &&
           python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$TMP/$core.zip" "$RA/cores"; then
            got=$((got+1))
        else
            failed+=("$core")
        fi
    done
    log "RetroArch cores: $got downloaded, $(ls "$RA/cores"/*.so 2>/dev/null | wc -l) installed"
    [[ ${#failed[@]} -gt 0 ]] && warn "Not on the buildbot right now: ${failed[*]}"
    if [[ ! -d "$RA/shaders/shaders_slang/crt" ]]; then
        info "Fetching RetroArch shaders..."
        mkdir -p "$RA/shaders"
        git clone -q --depth 1 https://github.com/libretro/slang-shaders "$RA/shaders/shaders_slang" || warn "Shader download failed"
    fi
    if [[ ! -d "$RA/autoconfig/sdl2" ]]; then
        git clone -q --depth 1 https://github.com/libretro/retroarch-joypad-autoconfig "$TMP/autoconfig"
        mkdir -p "$RA/autoconfig"; cp -r "$TMP/autoconfig/sdl2" "$TMP/autoconfig/udev" "$RA/autoconfig/"
        find "$RA/autoconfig" -name '*.cfg' -exec sed -i '/^input_menu_toggle_btn/d' {} +
        # the 2015 Steam Controller profile maps A to L2/L3 too - wrong for the new controller
        rm -f "$RA/autoconfig/sdl2/Steam Controller.cfg"
        log "Controller profiles → $RA/autoconfig"
    fi
fi

# ─── 3. Pick + copy the games ────────────────────────────────────────────────
step "3. Games"

SS=(python3 -I "$TOOLS/steam-shortcuts.py")
if [[ -z "$SRC" ]]; then
    info "Skipped."
else
    # what to copy: the same selection as the PC's Steam library (RetroAchievements + rated)
    sel=(--select ra --ra-status "$SRC/ra-versions.csv" --keep-systems "")
    [[ "$SELECT" == "ra-top" ]] && sel+=(--min-rating "$MIN_RATING")
    [[ "$SELECT" == "all" ]] && sel=(--select all)
    [[ -f "$SRC/ra-versions.csv" || "$SELECT" == "all" ]] || {
        err "$SRC/ra-versions.csv is missing (made on the PC by check-ra-versions.py) - use --select all"; exit 1; }
    info "Choosing games (reads every gamelist on the share - a minute or two)..."
    "${SS[@]}" "$SRC" --steam "$HOME/.local/share/Steam" --systems-dir "$FORGE/es-de-systems" \
        --exclude-systems "$DECK_SKIP" "${sel[@]}" --dry-run --no-art --list-files "$TMP/games.jsonl" \
        | sed -n '1,3p'

    free=$(df -B1 --output=avail "$ROMS" | tail -1)
    PLAN="$TMP/plan" GC_RVZ="$GC_RVZ" python3 -I - "$TMP/games.jsonl" "$ROMS" "$free" "$RESERVE_GB" <<'PY'
import json, os, sys
lst, roms, free, reserve = sys.argv[1], sys.argv[2], int(sys.argv[3]), float(sys.argv[4]) * 1024**3
plan, rvz = os.environ["PLAN"], os.environ["GC_RVZ"]
games = [json.loads(l) for l in open(lst, encoding="utf-8")]
DISC = {"gc", "psx", "ps2", "psp", "dreamcast", "saturn", "segacd", "pcenginecd", "n3ds", "wii"}
def have(g):   # bytes already on the Deck (a GameCube ISO converted earlier counts as its RVZ)
    n = 0
    for f in g["files"]:
        p = os.path.join(roms, f)
        if os.path.isfile(p):
            n += os.path.getsize(p)
        elif f.lower().endswith(".iso") and os.path.isfile(p[:-4] + ".rvz"):
            n += int(os.path.getsize(p[:-4] + ".rvz") / 0.55)
    return n
def need(g, comp):
    b = g["bytes"] - have(g)
    if comp and g["system"] == "gc":
        b = int(b * 0.55)              # RVZ (zstd) is roughly half an ISO
    return max(b, 0)
budget = free - reserve
total = sum(need(g, False) for g in games)
comp = rvz == "1" or (rvz == "auto" and total > budget and any(g["system"] == "gc" for g in games))
# cartridge systems first (tiny), then disc games best-rated first, until the space runs out
order = sorted(games, key=lambda g: (g["system"] in DISC, -float(g.get("score") or 0), g["bytes"]))
take, skip, used = [], [], 0
for g in order:
    n = need(g, comp)
    if used + n <= budget:
        take.append(g); used += n
    else:
        skip.append(g)
with open(plan + ".files", "w", encoding="utf-8") as f:
    for g in take:
        for x in g["files"]:
            if not (comp and g["system"] == "gc" and x.lower().endswith(".iso")):
                f.write(x + "\n")
with open(plan + ".gciso", "w", encoding="utf-8") as f:
    for g in take:
        if comp and g["system"] == "gc":
            f.writelines(x + "\n" for x in g["files"] if x.lower().endswith(".iso"))
systems = sorted({g["system"] for g in take})
with open(plan + ".systems", "w") as f:
    f.write("\n".join(systems) + "\n")
gb = lambda b: f"{b / 1024**3:.0f} GB"
print(f"\033[0;32m[+]\033[0m {len(take)} of {len(games)} games, {gb(used)} to copy"
      f"{' (GameCube as RVZ)' if comp else ''}; {gb(free)} free, {gb(reserve)} kept free")
if skip:
    print(f"\033[1;33m[!]\033[0m {len(skip)} lower-rated disc games don't fit ({gb(sum(need(g, comp) for g in skip))}):"
          " a bigger SD card, --reserve, or --min-rating 80 would change that")
PY

    # per-system data the tools need (copied once: afterwards the Deck's copies keep its play
    # history), the BIOS folder and saves
    while read -r s; do
        [[ -z "$s" ]] && continue
        mkdir -p "$ROMS/$s"
        for f in gamelist.xml _manifest.csv; do
            if [[ -f "$SRC/$s/$f" && ! -f "$ROMS/$s/$f" ]]; then cp "$SRC/$s/$f" "$ROMS/$s/$f"; fi
        done
    done < "$TMP/plan.systems"
    for f in ra-versions.csv _retroachievements.csv; do
        if [[ -f "$SRC/$f" && ! -f "$ROMS/$f" ]]; then cp "$SRC/$f" "$ROMS/$f"; fi
    done
    rsync -a "$SRC/bios/" "$ROMS/bios/"
    [[ -d "$SRC/_saves" ]] && rsync -a "$SRC/_saves/" "$ROMS/_saves/"

    info "Copying games (resumes where it stopped if interrupted)..."
    rsync -a -r --partial --info=progress2 --files-from="$TMP/plan.files" "$SRC/" "$ROMS/"
    log "Games copied"

    if [[ -s "$TMP/plan.gciso" ]]; then
        info "GameCube: ISO → RVZ while copying ($(wc -l < "$TMP/plan.gciso") games, a few minutes each)..."
        : > "$TMP/renamed"
        while read -r iso; do
            out="$ROMS/${iso%.*}.rvz"
            if [[ ! -f "$out" ]]; then
                mkdir -p "$(dirname "$out")"
                if flatpak run --command=dolphin-tool org.DolphinEmu.dolphin-emu convert \
                        -i "$SRC/$iso" -o "$out.part" -f rvz -c zstd -l 5 -b 131072 >/dev/null 2>&1; then
                    mv "$out.part" "$out"
                else
                    rm -f "$out.part"; warn "RVZ failed, copying the ISO instead: $iso"
                    rsync -a --partial "$SRC/$iso" "$ROMS/$iso"; continue
                fi
            fi
            printf '%s\t%s\n' "$(basename "$iso")" "$(basename "$out")" >> "$TMP/renamed"
        done < "$TMP/plan.gciso"
        # the gamelist, multi-disc playlists, manifest and RA list name the .iso
        python3 -I - "$ROMS" "$TMP/renamed" <<'PY'
import glob, os, sys
roms, ren = sys.argv[1], [l.rstrip("\n").split("\t") for l in open(sys.argv[2], encoding="utf-8") if "\t" in l]
files = [os.path.join(roms, "gc", f) for f in ("gamelist.xml", "_manifest.csv")] + glob.glob(os.path.join(roms, "gc", "*.m3u"))
files.append(os.path.join(roms, "ra-versions.csv"))
for p in files:
    if os.path.isfile(p):
        t = open(p, encoding="utf-8", errors="replace").read(); o = t
        for a, b in ren:
            t = t.replace(a, b)
        if t != o:
            open(p, "w", encoding="utf-8", newline="").write(t)
print(f"\033[0;32m[+]\033[0m GameCube: {len(ren)} games as RVZ")
PY
    fi
fi

# ─── 4. BIOS ─────────────────────────────────────────────────────────────────
step "4. BIOS files"
B="$ROMS/bios"; [[ -d "$B" ]] || B="${SRC:-}/bios"
if [[ -d "$B" ]]; then
    mkdir -p "$RA/system" "$PCSX2_DIR/bios" "$AZAHAR_DATA/sysdata"
    [[ -d "$B/system" ]] && rsync -a --ignore-existing "$B/system/" "$RA/system/"
    [[ -d "$B/ps2" ]] && rsync -a --ignore-existing "$B/ps2/" "$PCSX2_DIR/bios/"
    [[ -d "$B/3ds" ]] && rsync -a --ignore-existing "$B/3ds/" "$AZAHAR_DATA/sysdata/"
    log "BIOS: RetroArch $(find "$RA/system" -type f | wc -l) files, PCSX2, Azahar"
else
    warn "No bios folder found"
fi

# ─── 5. RetroArch ────────────────────────────────────────────────────────────
step "5. RetroArch"
if pgrep -f 'org.libretro.RetroArch' >/dev/null; then
    warn "RetroArch is running — close it and re-run (it rewrites its config on exit)."
else
    RA_DIR="$RA" SHADER_DIR="$RA/shaders/shaders_slang" HOTKEY_BTN=4 bash "$TOOLS/configure-retroarch.sh" "$ROMS"
    CFGF="$RA/retroarch.cfg"
    setkey() { if grep -q "^$1 = " "$CFGF"; then sed -i "s|^$1 = .*|$1 = \"$2\"|" "$CFGF"; else echo "$1 = \"$2\"" >> "$CFGF"; fi; }
    setkey audio_driver pulse                  # PipeWire's PulseAudio server (the Flatpak has no pipewire driver)
    setkey video_driver vulkan
    setkey libretro_directory "$RA/cores"
    setkey video_font_size 20
    # Deck screen 1280x800 - settings like EmuDeck's: upscale where the GPU keeps 60 fps
    opt() { # core key value
        local f="$RA/config/$1/$1.opt"; mkdir -p "$(dirname "$f")"; touch "$f"
        if grep -q "^$2 = " "$f"; then sed -i "s|^$2 = .*|$2 = \"$3\"|" "$f"; else echo "$2 = \"$3\"" >> "$f"; fi
    }
    opt "Beetle PSX HW" beetle_psx_hw_renderer hardware_vk
    opt "Beetle PSX HW" beetle_psx_hw_internal_resolution 4x
    opt "Beetle PSX HW" beetle_psx_hw_pgxp_mode "memory + CPU"
    opt "Beetle PSX HW" beetle_psx_hw_pgxp_texture enabled
    opt "Beetle PSX HW" beetle_psx_hw_depth 32bpp
    opt "Beetle PSX HW" beetle_psx_hw_dither_mode disabled
    opt "Flycast" reicast_internal_resolution 1440x1080
    opt "Flycast" reicast_anisotropic_filtering 4
    opt "Mupen64Plus-Next" mupen64plus-rdp-plugin parallel
    opt "Mupen64Plus-Next" mupen64plus-parallel-rdp-upscaling 2x
    opt "PPSSPP" ppsspp_internal_resolution 1440x816
    opt "PPSSPP" ppsspp_texture_filtering "Auto max quality"
    opt "PPSSPP" ppsspp_texture_anisotropic_filtering 4x
    opt "melonDS DS" melonds_render_mode opengl
    opt "melonDS DS" melonds_opengl_resolution 2
    opt "melonDS DS" melonds_opengl_better_polygons enabled
    mkdir -p "$RA/config/melonDS DS"; echo 'video_driver = "glcore"' > "$RA/config/melonDS DS/melonDS DS.cfg"
    # 3D cores: no auto frame delay (it starves them: stutter, crackling), smooth scaling
    for c in "Beetle PSX HW" "Flycast" "Mupen64Plus-Next" "PPSSPP"; do
        printf '%s\n' 'video_frame_delay_auto = "false"' 'audio_latency = "96"' 'video_smooth = "true"' \
            > "$RA/config/$c/$c.cfg"
    done
    log "Deck graphics: PS1 4x · N64 2x · Dreamcast 1440x1080 · PSP 3x · DS 2x · View-button hotkeys"
fi

# ─── 6. Gamelists ────────────────────────────────────────────────────────────
step "6. Gamelists"
if pgrep -f ES-DE.AppImage >/dev/null; then pkill -TERM -f ES-DE.AppImage || true; sleep 3; fi
if compgen -G "$ROMS/*/gamelist.xml" >/dev/null; then
    mkdir -p "$ESDE/gamelist-backups"
    ESDE_DEFAULT_EMULATORS="atarijaguar=Virtual Jaguar" \
        python3 -I "$TOOLS/fix-gamelists.py" "$ROMS" "$ESDE/gamelist-backups/$(date +%Y%m%d-%H%M%S)"
    python3 -I "$TOOLS/hide-multidisc-files.py" "$ROMS" --apply | tail -1
else
    info "No gamelists yet (nothing copied)."
fi

# ─── 7. ES-DE ────────────────────────────────────────────────────────────────
step "7. ES-DE"
mkdir -p "$ESDE"/{gamelists,downloaded_media,custom_systems,themes,settings}
n=0
for d in "$ROMS"/*/; do
    sys="$(basename "$d")"
    [[ "$sys" == _* || "$sys" == bios || ! -f "$d/gamelist.xml" ]] && continue
    mkdir -p "$ESDE/gamelists/$sys" "$d/media"
    ln -sfn "$HOME/ROMs/$sys/gamelist.xml" "$ESDE/gamelists/$sys/gamelist.xml"
    ln -sfn "$HOME/ROMs/$sys/media" "$ESDE/downloaded_media/$sys"
    n=$((n+1))
done
log "Linked gamelists + artwork for $n systems"
cp "$CFG/es-de/custom_systems/es_systems.xml" "$CFG/es-de/custom_systems/es_find_rules.xml" "$ESDE/custom_systems/"
while read -r url; do
    [[ -z "$url" ]] && continue
    name="$(basename "$url" .git)"
    if [[ -d "$ESDE/themes/$name/.git" ]]; then
        git -C "$ESDE/themes/$name" checkout -q -- . 2>/dev/null || true
        git -C "$ESDE/themes/$name" pull -q --ff-only || warn "Couldn't update theme $name"
    else
        git clone -q --depth 1 "$url" "$ESDE/themes/$name" || warn "Couldn't download theme $name"
    fi
done < "$CFG/es-de/themes.txt"
python3 -I "$TOOLS/patch-theme-fonts.py" "$ESDE/themes"
SETTINGS="$ESDE/settings/es_settings.xml"; FIRST=0; [[ -f "$SETTINGS" ]] || FIRST=1
es_set() {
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
es_set string ROMDirectory "$HOME/ROMs"
es_set string InputControllerType xbox
if [[ $FIRST -eq 1 ]]; then
    es_set string Theme art-book-next-es-de
    es_set string ThemeVariant gamelist-list-metadata-screenshot-cover-nh
    es_set string ThemeColorScheme dark-screenshots
    es_set string ThemeFontSize small
fi
python3 -I "$TOOLS/fix-media-names.py" "$ROMS" --apply | tail -3
log "ES-DE: themes, ~/ROMs as game folder"

# ─── 8. PCSX2 · Dolphin · Azahar ─────────────────────────────────────────────
step "8. PCSX2 · Dolphin · Azahar"
deckify() { # file: PS-button hotkeys -> View-button hotkeys
    sed -i -e 's|SDL-0/Guide & |SDL-0/Back \& |g' -e '/^Screenshot = SDL-0\/Back & SDL-0\/Back/d' \
           -e 's|@(Guide+|@(Back+|g' -e 's|@(Back+Back)||' "$1"
}
keep_ach() { [[ -f "$1" ]] && sed -n '/^\[Achievements\]/,$p' "$1" || true; }
if ! pgrep -f net.pcsx2.PCSX2 >/dev/null; then
    mkdir -p "$PCSX2_DIR/inis"; ini="$PCSX2_DIR/inis/PCSX2.ini"
    ach="$(keep_ach "$ini")"; [[ -f "$ini" ]] && cp -n "$ini" "$ini.bak-forge"
    cp "$CFG/pcsx2/PCSX2.ini" "$ini"; deckify "$ini"
    sed -i 's/^upscale_multiplier = .*/upscale_multiplier = 2/' "$ini"
    [[ -n "$ach" ]] && printf '\n%s\n' "$ach" >> "$ini"
    log "PCSX2: 2x, View-button hotkeys"
fi
if ! pgrep -f org.DolphinEmu >/dev/null; then
    mkdir -p "$DOLPHIN_DIR"
    for f in Dolphin.ini GFX.ini GCPadNew.ini Hotkeys.ini; do
        [[ -f "$DOLPHIN_DIR/$f" ]] && cp -n "$DOLPHIN_DIR/$f" "$DOLPHIN_DIR/$f.bak-forge"
        cp "$CFG/dolphin/$f" "$DOLPHIN_DIR/$f"
    done
    deckify "$DOLPHIN_DIR/Hotkeys.ini"
    sed -i 's|^Device = SDL/0/.*|Device = SDL/0/Steam Deck Controller|' "$DOLPHIN_DIR/GCPadNew.ini" "$DOLPHIN_DIR/Hotkeys.ini"
    sed -i -e 's/^InternalResolution = .*/InternalResolution = 2/' -e 's/^MSAA = .*/MSAA = 0x00000001/' "$DOLPHIN_DIR/GFX.ini"
    log "Dolphin: 2x (EmuDeck's Deck setting), Deck controls, View-button hotkeys"
fi
if ! pgrep -f org.azahar_emu >/dev/null; then
    python3 -I "$TOOLS/azahar-controls.py" "$AZAHAR_CFG/qt-config.ini" --hotkey back
    python3 -I - "$AZAHAR_CFG/qt-config.ini" <<'PY'
import re, sys
p = sys.argv[1]; t = open(p, encoding="utf-8").read()
for k, v in {"resolution_factor": "2", "graphics_api": "2", "fullscreen": "true"}.items():
    t, n = re.subn(rf"^{k}=.*$", f"{k}={v}", t, flags=re.M)
    t = re.sub(rf"^{k}\\default=.*$", f"{k}\\\\default=false", t, flags=re.M)
    if not n:
        sec = "UI" if k == "fullscreen" else "Renderer"
        t = re.sub(rf"^\[{sec}\]\s*$", f"[{sec}]\n{k}={v}\n{k}\\\\default=false", t, count=1, flags=re.M) \
            if re.search(rf"^\[{sec}\]", t, re.M) else t + f"\n[{sec}]\n{k}={v}\n{k}\\default=false\n"
open(p, "w", encoding="utf-8").write(t)
PY
    log "Azahar (3DS): 2x, Vulkan, fullscreen"
fi
# Dolphin binds one controller by name: point it at the connected one before each GameCube game
mkdir -p "$ESDE/scripts/game-start"
install -m 644 "$TOOLS/pad-sync.py" "$ESDE/scripts/pad-sync.py"
cat > "$ESDE/scripts/game-start/pad-sync.sh" <<SH
#!/bin/bash
# ES-DE game-start event: \$3 = system. Point Dolphin at the controller in use.
case "\$3" in gc|wii) PAD_SYNC_DOLPHIN="$DOLPHIN_DIR" python3 -I "$ESDE/scripts/pad-sync.py" ;; esac
exit 0
SH
chmod +x "$ESDE/scripts/game-start/pad-sync.sh"

# ─── 9. RetroAchievements login ──────────────────────────────────────────────
step "9. RetroAchievements"
if [[ $NO_RA -eq 1 ]]; then
    info "Skipped (--no-achievements)."
elif grep -qE '^cheevos_token = "[^"]+"' "$RA/retroarch.cfg" 2>/dev/null; then
    log "Already logged in as $(sed -n 's/^cheevos_username = "\(.*\)"/\1/p' "$RA/retroarch.cfg")."
else
    echo "  Achievements in RetroArch, PCSX2 and Dolphin. Leave the username empty to skip."
    read -rp "  RetroAchievements username: " RA_USER
    if [[ -n "$RA_USER" ]]; then
        read -rsp "  Password (not stored, only used to get a login token): " RA_PASS; echo
        resp="$(curl -s -A "catchyOS-forge/1.0" --form-string r=login2 --form-string "u=$RA_USER" \
            --form-string "p=$RA_PASS" https://retroachievements.org/dorequest.php)"
        unset RA_PASS
        RA_JSON="$resp" python3 -I - "$RA/retroarch.cfg" "$PCSX2_DIR/inis/PCSX2.ini" "$DOLPHIN_DIR/RetroAchievements.ini" <<'PY'
import json, os, re, sys
ra, pcsx2, dolphin = sys.argv[1:]
d = json.loads(os.environ["RA_JSON"] or "{}")
if not d.get("Success"):
    print("\033[0;31m[x]\033[0m Login failed:", d.get("Error", "no response")); sys.exit(0)
user, tok = d["User"], d["Token"]
t = open(ra).read() if os.path.exists(ra) else ""
for k, v in {"cheevos_enable": "true", "cheevos_username": user, "cheevos_token": tok, "cheevos_password": "",
             "cheevos_hardcore_mode_enable": "false", "cheevos_richpresence_enable": "true",
             "cheevos_badges_enable": "true"}.items():
    line = f'{k} = "{v}"'
    t, n = re.subn(rf"^{k} = .*$", lambda m: line, t, flags=re.M)
    if not n:
        t += line + "\n"
open(ra, "w").write(t)
if os.path.exists(pcsx2):
    t = re.sub(r"\n*\[Achievements\]\n(?:[^\[].*\n?)*", "\n", open(pcsx2).read()).rstrip("\n")
    t += ("\n\n[Achievements]\nEnabled = true\nChallengeMode = false\nNotifications = true\n"
          f"LeaderboardNotifications = true\nSoundEffects = true\nOverlays = true\nUsername = {user}\nToken = {tok}\n")
    open(pcsx2, "w").write(t)
os.makedirs(os.path.dirname(dolphin), exist_ok=True)
open(dolphin, "w").write(f"[Achievements]\nEnabled = True\nUsername = {user}\nApiToken = {tok}\n"
                         "HardcoreEnabled = False\nProgressEnabled = True\nBadgesEnabled = True\n")
os.chmod(dolphin, 0o600)
print(f"\033[0;32m[+]\033[0m Logged in as {user} - RetroArch, PCSX2, Dolphin (hardcore off: save states work).")
PY
    fi
fi

# ─── 10. Decky Loader + Achievement Companion ────────────────────────────────
step "10. RetroAchievements inside Steam (Decky Loader + Achievement Companion)"
if [[ $NO_DECKY -eq 1 ]]; then
    info "Skipped (--no-decky)."
else
    need_sudo
    if [[ ! -d "$HOME/homebrew/services" ]]; then
        info "Installing Decky Loader..."
        curl -fsL -o "$TMP/decky.sh" https://github.com/SteamDeckHomebrew/decky-installer/releases/latest/download/install_release.sh
        sudo bash "$TMP/decky.sh" || warn "Decky Loader install failed (see above)"
    fi
    if [[ -d "$HOME/homebrew/plugins" ]]; then
        zurl="$(curl -fsL https://api.github.com/repos/parvagans/achievement-companion/releases/latest |
                python3 -I -c 'import json,sys; print(next(a["browser_download_url"] for a in json.load(sys.stdin)["assets"] if a["name"].endswith(".zip")))' || true)"
        if [[ -n "$zurl" ]]; then
            curl -fsL -o "$TMP/ac.zip" "$zurl"
            python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$TMP/ac.zip" "$TMP/ac"
            sudo rm -rf "$HOME/homebrew/plugins/achievement-companion"
            sudo cp -r "$TMP/ac/achievement-companion" "$HOME/homebrew/plugins/"
            sudo systemctl restart plugin_loader 2>/dev/null || true
            log "Achievement Companion $(basename "$zurl" .zip | sed 's/achievement-companion-//') installed"
        else
            warn "Couldn't find the Achievement Companion release"
        fi
    fi
fi

# ─── 11. Steam library ───────────────────────────────────────────────────────
step "11. Steam library"
if [[ $NO_STEAM -eq 1 ]]; then
    info "Skipped (--no-steam)."
elif ! compgen -G "$ROMS/*/gamelist.xml" >/dev/null; then
    info "No games on the Deck yet."
else
    if pgrep -x steam >/dev/null; then
        info "Closing Steam (it would overwrite the new shortcuts)..."
        steam -shutdown >/dev/null 2>&1 || true
        for _ in $(seq 60); do pgrep -x steam >/dev/null || break; sleep 1; done
    fi
    # Pillow pads the artwork to Steam's sizes (optional)
    if ! python3 -c 'import PIL' 2>/dev/null; then
        python3 -m pip install --user -q pillow 2>/dev/null \
            || info "Pillow not available - Steam artwork is used as-is (not padded to Steam's sizes)"
    fi
    sel=(--select ra --ra-status "$ROMS/ra-versions.csv" --keep-systems "")
    [[ "$SELECT" == "ra-top" ]] && sel+=(--min-rating "$MIN_RATING")
    [[ "$SELECT" == "all" || ! -f "$ROMS/ra-versions.csv" ]] && sel=(--select all)
    "${SS[@]}" "$ROMS" --steam "$HOME/.local/share/Steam" --systems-dir "$FORGE/es-de-systems" \
        --esde-exe "$APPS/ES-DE.AppImage" --exclude-systems "$DECK_SKIP" "${sel[@]}" | tail -6
fi

# ─── Done ────────────────────────────────────────────────────────────────────
step "Done"
cat <<EOF
  Return to Game Mode. Your games are in the library, one collection per console, plus
  "RetroAchievements" and "ES-DE" (the full front-end with every game on the Deck).

  Hotkeys - every controller, in every emulator (View = the ⧉ button left of the screen):
    View + Start ........ quit the game          View + R1 / L1 .... save / load state
    View + R2 ........... fast-forward           View + Y .......... RetroArch / PS2 menu
    L3 + R3 ............. RetroArch menu / PS2 pause menu / GameCube: exit
    3DS: View + R3 swaps the screens, View + Y changes the layout

  One time, in Game Mode:
    • ... (Quick Access) > Decky > Achievement Companion > connect RetroAchievements:
      your RA username + Web API key (retroachievements.org > Settings > Keys)
    • Steam Deck performance: most systems run at the default; PS2 / GameCube / 3DS
      games that stutter: ... > Performance > enable "Allow Tearing" or lower the emulator's
      internal resolution in its own settings.

  Add more games later: re-run this script (copies only what's new, resumes if interrupted).
EOF
