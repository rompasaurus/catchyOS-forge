#!/usr/bin/env bash
# install-ps4-games.sh <roms_dir> [games_dir]
#
# Installs the PS4 PKGs from <roms>/ps4/<Game>/*.pkg for shadPS4 and ES-DE:
#   base game -> <games>/CUSAxxxxx          update -> <games>/CUSAxxxxx-UPDATE
#   DLC       -> <games>/addcont/CUSAxxxxx/<label>
#   ES-DE     -> <roms>/ps4/<Game>.ps4 (holds the title id, "shadPS4 Game Serial" launch)
#                + cover/screenshot from the game's own icon0.png / pic1.png
#   shadPS4   -> AppImage in ~/Applications, game + DLC folders, fullscreen,
#                L3+R3 quits back to ES-DE
# Safe to re-run: installed games are skipped. Needs ~1x the PKG size free on <games>.
#
# PKGs are extracted with LibOrbisPkg's PkgTool (github.com/maxton/LibOrbisPkg), built from
# source for the installed .NET SDK. The upstream release needs OpenSSL 1.1, and on .NET 6+
# its PFSC reader truncates every compressed 64 KiB block (Stream.Read may return less than
# asked) — both patched here. Without that fix games hang on black screens (corrupt files).
set -euo pipefail

ROMS=${1:?usage: install-ps4-games.sh <roms_dir> [games_dir]}
GAMES=${2:-$HOME/Games/PS4}
PS4=$ROMS/ps4
TOOLS=$HOME/.local/share/emu-tools
PKGTOOL=$TOOLS/pkgtool/PkgTool.Core
export DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1

log()  { echo -e "\033[0;32m[+]\033[0m $*"; }
info() { echo -e "\033[0;36m[*]\033[0m $*"; }
warn() { echo -e "\033[1;33m[!]\033[0m $*"; }

shopt -s nullglob
pkgs=("$PS4"/*/*.pkg "$PS4"/*.pkg)
if (( ${#pkgs[@]} == 0 )); then info "No PS4 PKGs in $PS4 — nothing to do."; exit 0; fi

# ─── shadPS4 ────────────────────────────────────────────────────────────────
mkdir -p "$HOME/Applications"
if [[ ! -x "$HOME/Applications/Shadps4-sdl.AppImage" ]]; then
    info "Downloading shadPS4..."
    url=$(curl -fsSL https://api.github.com/repos/shadps4-emu/shadPS4/releases/latest \
          | grep -o 'https://[^"]*shadps4-linux-sdl[^"]*\.zip' | head -1)
    t=$(mktemp -d); curl -fsSL -o "$t/s.zip" "$url"; unzip -qo "$t/s.zip" -d "$t"
    install -m755 "$(find "$t" -name 'Shadps4-sdl*.AppImage' | head -1)" "$HOME/Applications/Shadps4-sdl.AppImage"
    rm -rf "$t"; log "shadPS4 -> ~/Applications/Shadps4-sdl.AppImage"
fi

# ─── PkgTool (patched LibOrbisPkg) ──────────────────────────────────────────
if [[ ! -x "$PKGTOOL" ]]; then
    command -v dotnet >/dev/null || { warn "dotnet SDK missing (sudo pacman -S dotnet-sdk) — PS4 skipped"; exit 0; }
    tfm="net$(dotnet --version | cut -d. -f1).0"
    info "Building PkgTool for $tfm..."
    src=$(mktemp -d)
    git clone -q --depth 1 https://github.com/maxton/LibOrbisPkg "$src"
    sed -i "s#<TargetFramework>netcoreapp3.0#<TargetFramework>$tfm#" \
        "$src/LibOrbisPkg.Core/LibOrbisPkg.Core.csproj" "$src/PkgTool.Core/PkgTool.Core.csproj"
    python3 -I - "$src/LibOrbisPkg/PFS/PFSCReader.cs" <<'EOF'
import sys
p = sys.argv[1]; t = open(p).read()
old = "ds.Read(output, 0, hdr.BlockSz);"
new = ("{ int got = 0; while (got < hdr.BlockSz) { int n = ds.Read(output, got, hdr.BlockSz - got);"
       " if (n == 0) break; got += n; } }")
assert old in t, "PFSCReader changed upstream — check the partial-read fix"
open(p, "w").write(t.replace(old, new))
EOF
    dotnet publish "$src/PkgTool.Core/PkgTool.Core.csproj" -c Release -o "$TOOLS/pkgtool" \
        -p:InvariantGlobalization=true >/dev/null
    rm -rf "$src"; log "PkgTool built"
fi

# ─── extract ────────────────────────────────────────────────────────────────
add_sce_sys() {   # copy the PKG's unencrypted metadata entries (param.sfo, icon0.png, ...) into sce_sys
    local pkg=$1 sys=$2 idx name f
    mkdir -p "$sys/trophy"
    "$PKGTOOL" pkg_listentries "$pkg" | awk 'NR>1 && $5 !~ /^[0-9]+$/ {print $4, $5}' |
    while read -r idx name; do
        case "$name" in
            DIGESTS|ENTRY_KEYS|IMAGE_KEY|GENERAL_DIGESTS|METAS|ENTRY_NAMES|PSRESERVED_DAT) continue;;
            TROPHY__TROPHY*_TRP) f="trophy/$(echo "${name#TROPHY__}" | tr 'A-Z' 'a-z' | sed 's/_trp$/.trp/')";;
            PLAYGO_CHUNK_DAT) f=playgo-chunk.dat;; PLAYGO_CHUNK_SHA) f=playgo-chunk.sha;;
            PLAYGO_MANIFEST_XML) f=playgo-manifest.xml;;
            *) f=$(echo "$name" | tr 'A-Z' 'a-z' | sed -E 's/_(sfo|png|dds|dat|xml|sig|json|at9)$/.\1/');;
        esac
        [[ -e "$sys/$f" ]] || "$PKGTOOL" pkg_extractentry "$pkg" "$idx" "$sys/$f" >/dev/null
    done
}

mkdir -p "$GAMES/addcont"
tmp="$GAMES/.extract"
# base games first so updates/DLC find their game
for pass in base other; do
    for pkg in "${pkgs[@]}"; do
        cid=$(dd if="$pkg" bs=1 skip=64 count=36 2>/dev/null | tr -d '\0')
        [[ "$cid" =~ ^[A-Z]{2}[0-9]{4}-([A-Z]{4}[0-9]{5})_00-(.+)$ ]] || { warn "not a PS4 PKG: $pkg"; continue; }
        tid=${BASH_REMATCH[1]}; label=${BASH_REMATCH[2]}
        # content type at 0x77: 0x1a = game, 0x1b = DLC; patches have "gp" category
        ctype=$(dd if="$pkg" bs=1 skip=$((0x77)) count=1 2>/dev/null | od -An -tx1 | tr -d ' ')
        rm -f "$GAMES/.sfo"; "$PKGTOOL" pkg_extractentry "$pkg" \
            "$("$PKGTOOL" pkg_listentries "$pkg" | awk '$NF=="PARAM_SFO"{print $4}')" "$GAMES/.sfo" >/dev/null 2>&1 || true
        cat=$([[ -f "$GAMES/.sfo" ]] && "$PKGTOOL" sfo_listentries "$GAMES/.sfo" | awk -F'= ' '/^CATEGORY /{print $2}')
        if [[ "$ctype" == 1b || "$cat" == ac ]]; then dest="$GAMES/addcont/$tid/$label"; kind=DLC
        elif [[ "$cat" == gp ]]; then dest="$GAMES/$tid-UPDATE"; kind=update
        else dest="$GAMES/$tid"; kind=game; fi
        [[ $pass == base && $kind != game ]] && continue
        [[ $pass == other && $kind == game ]] && continue
        [[ -e "$dest" ]] && continue
        info "Extracting $kind: $(basename "$pkg") ($(du -h "$pkg" | cut -f1))..."
        rm -rf "$tmp"
        "$PKGTOOL" pkg_extract --passcode 00000000000000000000000000000000 "$pkg" "$tmp" >/dev/null
        if [[ -d "$tmp/uroot" ]]; then
            add_sce_sys "$pkg" "$tmp/uroot/sce_sys"
            mkdir -p "$(dirname "$dest")"; mv "$tmp/uroot" "$dest"
        else
            mkdir -p "$dest"   # license-only DLC (unlock key, no files)
        fi
        rm -rf "$tmp"; log "$kind -> $dest"

        # ES-DE entry for base games
        if [[ $kind == game ]]; then
            name=$("$PKGTOOL" sfo_listentries "$dest/sce_sys/param.sfo" | awk -F'= ' '/^TITLE /{print $2}' | sed 's/[™®]//g')
            folder=$(basename "$(dirname "$pkg")"); [[ "$folder" == ps4 ]] && folder=$name
            stub="$PS4/$folder.ps4"
            [[ -f "$stub" ]] || printf '%s' "$tid" > "$stub"
            for k in covers screenshots fanart; do mkdir -p "$PS4/media/$k"; done
            [[ -f "$dest/sce_sys/icon0.png" && ! -f "$PS4/media/covers/$folder.png" ]] && cp "$dest/sce_sys/icon0.png" "$PS4/media/covers/$folder.png"
            if [[ -f "$dest/sce_sys/pic1.png" ]]; then
                [[ -f "$PS4/media/screenshots/$folder.png" ]] || cp "$dest/sce_sys/pic1.png" "$PS4/media/screenshots/$folder.png"
                [[ -f "$PS4/media/fanart/$folder.png" ]] || cp "$dest/sce_sys/pic1.png" "$PS4/media/fanart/$folder.png"
            fi
        fi
    done
done
rm -f "$GAMES/.sfo"

# gamelist: default emulator for the system (entries without metadata still show by file name)
if [[ ! -f "$PS4/gamelist.xml" ]]; then
    printf '<?xml version="1.0"?>\n<gameList>\n  <alternativeEmulator>\n    <label>shadPS4 Game Serial (Standalone)</label>\n  </alternativeEmulator>\n</gameList>\n' > "$PS4/gamelist.xml"
fi

# ─── shadPS4 settings ───────────────────────────────────────────────────────
SD=$HOME/.local/share/shadPS4
if [[ ! -f "$SD/config.json" ]]; then   # first run writes the default config
    timeout 15 "$HOME/Applications/Shadps4-sdl.AppImage" --help >/dev/null 2>&1 || true
    timeout -s KILL 20 "$HOME/Applications/Shadps4-sdl.AppImage" --add-game-folder "$GAMES" >/dev/null 2>&1 || true
fi
if [[ -f "$SD/config.json" ]]; then
    python3 -I - "$SD/config.json" "$GAMES" <<'EOF'
import json, os, sys
p, games = sys.argv[1], sys.argv[2]
d = json.load(open(p)); g = d.setdefault("General", {})
dirs = g.get("install_dirs") or []
if not any(x.get("path") == games for x in dirs):
    dirs.append({"path": games, "enabled": True})
g["install_dirs"] = dirs
g["addon_install_dir"] = os.path.join(games, "addcont")
gpu = d.setdefault("GPU", {}); gpu["full_screen"] = True; gpu["full_screen_mode"] = "Fullscreen (Borderless)"
d.setdefault("Vulkan", {})["pipeline_cache_enabled"] = True
json.dump(d, open(p, "w"), indent=4)
EOF
    log "shadPS4: games in $GAMES, fullscreen"
else
    warn "shadPS4 config.json not created — start shadPS4 once, then re-run"
fi
gi=$SD/input_config/global.ini
if [[ -f "$gi" ]] && ! grep -q '^hotkey_quit = l3, r3' "$gi"; then
    printf 'hotkey_quit = l3, r3\n' >> "$gi"; log "shadPS4: L3+R3 quits to ES-DE"
fi
log "PS4 games installed: $(ls -d "$GAMES"/CUSA?????  2>/dev/null | wc -l)"
