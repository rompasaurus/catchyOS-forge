# catchyOS-forge

A modular, idempotent system setup framework for **CachyOS** (Arch Linux). One master installer orchestrates 28+ specialized scripts that configure a complete development, gaming, media, and productivity environment.

## Table of Contents

- [Quick Start](#quick-start)
- [Prerequisites](#prerequisites)
- [Usage](#usage)
  - [Interactive Menu](#interactive-menu)
  - [CLI Flags](#cli-flags)
  - [Individual Scripts](#individual-scripts)
- [What Gets Installed](#what-gets-installed)
  - [System Setup](#system-setup)
  - [Software & Security](#software--security)
  - [Hardware & Drivers](#hardware--drivers)
  - [KDE Plasma Customization](#kde-plasma-customization)
  - [Media Tools](#media-tools)
- [Script Reference](#script-reference)
  - [forge.sh — Master Installer](#forgesh--master-installer)
  - [install-essentials.sh — CLI Tools](#install-essentialssh--cli-tools)
  - [install-software.sh — Software Selection](#install-softwaresh--software-selection)
  - [setup-docker.sh — Docker](#setup-dockersh--docker)
  - [setup-jetbrains.sh — JetBrains Toolbox](#setup-jetbrainssh--jetbrains-toolbox)
  - [setup-smb.sh — SMB/CIFS Mounts](#setup-smbsh--smbcifs-mounts)
  - [setup-zshrc.sh — Zsh Configuration](#setup-zshrcsh--zsh-configuration)
  - [setup-tailscale.sh — Tailscale VPN](#setup-tailscalesh--tailscale-vpn)
  - [setup-easy-swipe.sh — Mouse Gestures](#setup-easy-swipesh--mouse-gestures)
  - [setup-touchpad-gestures.sh — Touchpad Gestures](#setup-touchpad-gesturessh--touchpad-gestures)
  - [setup-xbox-bt-controller.sh — Xbox Controller](#setup-xbox-bt-controllersh--xbox-controller)
  - [setup-ps4-bt-controller.sh — PS4/PS5 Controller](#setup-ps4-bt-controllersh--ps4ps5-controller)
  - [setup-emulation.sh — ES-DE + Emulators](#setup-emulationsh--es-de--emulators)
  - [setup-steamdeck.sh — Emulation on the Steam Deck](#setup-steamdecksh--emulation-on-the-steam-deck)
  - [fix-ps3.sh — PS3 Games in RPCS3](#fix-ps3sh--ps3-games-in-rpcs3)
  - [setup-cac.sh — DoD CAC Smart Card](#setup-cacsh--dod-cac-smart-card)
  - [setup-citrix-cac.sh — Citrix VDI + CAC](#setup-citrix-cacsh--citrix-vdi--cac)
  - [setup-claude-code.sh — Claude Code CLI](#setup-claude-codesh--claude-code-cli)
  - [setup-ghostty.sh — Ghostty Terminal](#setup-ghosttysh--ghostty-terminal)
  - [setup-bluray.sh — Blu-ray Playback](#setup-bluraysh--blu-ray-playback)
  - [setup-re-hd-mods.sh — RE HD Remaster Mods](#setup-re-hd-modssh--re-hd-remaster-mods)
  - [setup-re-hd-mods-deck.sh — RE HD Mods (Steam Deck)](#setup-re-hd-mods-decksh--re-hd-mods-steam-deck)
  - [setup-inputactions.sh — KWin Mouse Buttons](#setup-inputactionssh--kwin-mouse-buttons)
  - [setup-mt7927-wifi-bt.sh — MediaTek WiFi 7](#setup-mt7927-wifi-btsh--mediatek-wifi-7)
  - [setup-denon-audio.sh — DENON-AVR Audio Routing](#setup-denon-audiosh--denon-avr-audio-routing)
  - [setup-printer.sh — Samsung Network Printer](#setup-printersh--samsung-network-printer)
  - [setup-tile-gaps.sh — KDE Window Gaps](#setup-tile-gapssh--kde-window-gaps)
  - [patch-taskbar-indicator.sh — Taskbar Patch](#patch-taskbar-indicatorsh--taskbar-patch)
  - [setup-vscode-icon.sh — VS Code Icon](#setup-vscode-iconsh--vs-code-icon)
  - [steam-lan-transfer.sh — Steam LAN Firewall](#steam-lan-transfersh--steam-lan-firewall)
  - [setup-steam-ports.sh — Steam Download Ports](#setup-steam-portssh--steam-download-ports)
  - [fix-bluetooth.sh — Bluetooth Recovery](#fix-bluetoothsh--bluetooth-recovery)
  - [dv-play.sh — Dolby Vision Player/Converter](#dv-playsh--dolby-vision-playerconverter)
  - [dv-convert-gui.sh — Dolby Vision GUI](#dv-convert-guish--dolby-vision-gui)
  - [dv-player.sh — Simple DV Player](#dv-playersh--simple-dv-player)
- [Project Structure](#project-structure)
- [Use Cases](#use-cases)
- [Configuration Files](#configuration-files)
- [Notes](#notes)

---

## Quick Start

```bash
git clone https://github.com/<your-user>/catchyOS-forge.git
cd catchyOS-forge

# Interactive menu
bash forge.sh

# Or install everything at once
bash forge.sh --all
```

## Prerequisites

| Requirement | Details |
|---|---|
| **OS** | CachyOS (Arch-based) |
| **AUR Helper** | `paru` or `yay` (required for AUR packages) |
| **Sudo** | Root access for system-wide installations |
| **Desktop** | KDE Plasma 6 (for taskbar/window gap patches, mouse/touchpad gestures) |
| **Internet** | Required for package downloads and firmware |

## Usage

### Interactive Menu

Run without arguments to get a numbered menu:

```bash
bash forge.sh
```

```
  ╔═══════════════════════════════════════════════╗
  ║            catchyOS-forge                     ║
  ║     CachyOS System Setup & Configuration      ║
  ╚═══════════════════════════════════════════════╝

  ── System Setup ──
   1) Docker Desktop         6) Easy Swipe
   2) JetBrains Toolbox      7) Tailscale
   3) SMB Mounts             8) Taskbar Patch
   4) CLI Essentials         9) Xbox BT Controller
   5) Zsh Config

  ── Software & Security ──
  10) Software Selection    13) Blu-Ray Player
  11) CAC Smart Card        14) RE HD Mods
  12) Claude Code           15) Ghostty Terminal
                            16) Touchpad Gestures

  ── Batch ──
  17) All of the above
   0) Exit
```

### CLI Flags

Automate specific components without the menu:

```bash
bash forge.sh --docker --jetbrains --cli --zsh
```

| Flag | Component |
|---|---|
| `--all` | Install everything |
| `--docker` | Docker Engine + Desktop |
| `--jetbrains` | JetBrains Toolbox |
| `--smb` | SMB share mounts |
| `--cli` | CLI essential tools |
| `--zsh` | Zsh + Oh My Zsh config |
| `--swipe` | Mouse gesture workspace switching |
| `--touchpad` | 3-finger touchpad gestures |
| `--tailscale` | Tailscale VPN |
| `--taskbar` | Taskbar indicator patch |
| `--xbox` | Xbox Bluetooth controller driver |
| `--ps4` | PS4/PS5 Bluetooth controller reconnect fix |
| `--emulation` | ES-DE + all emulators from a ROM drive (not part of `--all`) |
| `--software` | Interactive software selection |
| `--cac` | DoD CAC smart card for Chrome |
| `--claude` | Claude Code CLI |
| `--bluray` | Blu-ray playback setup |
| `--re-mods` | RE HD Remaster mods |
| `--ghostty` | Ghostty terminal + keybind config |
| `--help` | Show help |

### Individual Scripts

Run any script directly:

```bash
bash scripts/setup-docker.sh
bash scripts/setup-tile-gaps.sh --configure
bash scripts/setup-smb.sh --reconfigure
```

---

## What Gets Installed

### System Setup

- **30+ modern CLI tools** replacing coreutils: `bat` (cat), `eza` (ls), `fd` (find), `ripgrep` (grep), `fzf` (fuzzy finder), `zoxide` (cd), `btop` (top), `dust` (du), `duf` (df), `doggo` (dig), `tre` (tree), plus `lazygit`, `lazydocker`, `starship`, `tmux`, `jq`, `git-delta`, and more
- **Zsh** with Oh My Zsh, autosuggestions plugin, custom aliases, and Starship prompt
- **Docker Engine + Desktop** with compose and buildx
- **JetBrains Toolbox** for all JetBrains IDEs
- **Tailscale** VPN mesh networking
- **SMB/CIFS mounts** for network shares via fstab
- **mise** polyglot version manager for Node, Python, Go, Rust, etc.
- **Ghostty** terminal emulator with custom keybindings

### Software & Security

Interactive category-based installer with 10 categories:

| Category | Packages |
|---|---|
| Browsers | Firefox, Brave, Chrome |
| Communication | Discord, Slack, WhatsApp |
| Editors & Terminals | VS Code, Cursor, Kitty, Terminator, Ghostty |
| Languages | Rust, Go, Node.js, .NET, Java 21 |
| Cargo Tools | zellij, gitui, hyperfine, just, bottom, broot, xh, tokei, navi, bandwhich, gping, sd, watchexec, and more |
| Media | Spotify, VLC, MPV, Kodi, MakeMKV, EasyEffects |
| Productivity | Obsidian, Remmina, LibreOffice, Beekeeper Studio |
| Gaming | Steam (with multilib) |
| System | nvtop, cmatrix, figlet, OpenSSH, xrdp, mission-center |
| Dev Tools | GitHub CLI, Claude Code |

### Hardware & Drivers

- **Xbox Bluetooth controller** — xpadneo DKMS driver with ERTM disable and udev rules
- **MediaTek MT7927 WiFi 7** — DKMS driver build from source (WiFi + Bluetooth)
- **DENON-AVR audio** — WirePlumber routing rules for 7.1 surround via HDMI
- **USB smart card readers** — udev rules for HID Global, Identiv, Gemalto, Cherry, Yubico
- **Samsung M288x printer** — CUPS + Avahi auto-discovery with splix driver
- **Bluetooth recovery** — 3-step fix for controllers that disappear after sleep/suspend

### KDE Plasma Customization

- **Taskbar indicator patch** — uniform light gray instead of accent color
- **Window tile gaps** — configurable pixel gaps between tiled windows
- **Mouse button mapping** — Back/Forward buttons to Overview/Desktop Grid via InputActions KWin plugin
- **Mouse workspace swipe** — hold Back + swipe to switch virtual desktops (natural/drag direction)
- **Touchpad gestures** — 3-finger swipe replaces 4-finger for desktop switching, Overview, and Show Desktop
- **VS Code icon** — blue VS Code icon replacing the green Code-OSS icon

### Media Tools

- **Dolby Vision playback** — mpv with HDR tone-mapping for DV content
- **Dolby Vision conversion** — strip DV metadata (keep HDR10) or tone-map to SDR
- **Dolby Vision GUI** — Zenity-based file picker with drag-and-drop conversion
- **Blu-ray playback** — VLC + MakeMKV + AACS decryption + KEYDB

---

## Script Reference

### forge.sh — Master Installer

The entry point. Presents an interactive menu or accepts CLI flags to run individual setup scripts. Handles color-coded logging and error reporting. The `--all` flag runs every script in optimal dependency order.

### install-essentials.sh — CLI Tools

Installs ~30 modern CLI tools from pacman and AUR. Sets up Oh My Zsh with the autosuggestions plugin and installs `mise` (polyglot version manager). All tools are checked before install — safe to run repeatedly.

### install-software.sh — Software Selection

Interactive toggle menu across 10 categories. Select individual packages or entire categories. Handles pacman, AUR, flatpak, cargo, and npm sources. Pass `--all` to install everything non-interactively.

### setup-docker.sh — Docker

Installs Docker Engine, docker-compose, and docker-buildx from pacman. Installs Docker Desktop from AUR with qemu-base backend. Adds your user to the `docker` group and starts the service.

### setup-jetbrains.sh — JetBrains Toolbox

Installs fuse2 and JetBrains Toolbox from AUR, then launches Toolbox so you can install any JetBrains IDE (IntelliJ, WebStorm, PyCharm, CLion, GoLand, Rider, RustRover, etc.).

### setup-smb.sh — SMB/CIFS Mounts

Mounts 9 SMB shares from a `dookintel` server via fstab. Creates `~/.smbcredentials` (mode 600) and mount points under `/mnt/dookintel/`. Uses CIFS 3.0 with NTLMv2 auth and auto-mount on boot. Run with `--reconfigure` to update credentials.

### setup-zshrc.sh — Zsh Configuration

Installs Zsh, Oh My Zsh, and the autosuggestions plugin. Deploys the custom `.zshrc` from `configs/zshrc` (backs up existing config). Changes default shell to Zsh. The config sets up modern aliases (`ls` -> `eza`, `cat` -> `bat`, etc.), fzf integration with bat/eza previews, Starship prompt, and tool initializers for zoxide, direnv, and mise.

### setup-tailscale.sh — Tailscale VPN

Installs Tailscale, enables the systemd socket and service, and prompts you to authenticate with `sudo tailscale up`.

### setup-easy-swipe.sh — Mouse Gestures

Installs a Python-based daemon that maps mouse gestures to workspace actions using natural/drag-style direction:

- **Back + swipe right** — previous virtual desktop
- **Back + swipe left** — next virtual desktop (wraps to first if on last)
- **Back click** — KDE Overview

The daemon uses `python-evdev` to intercept raw input events, creates a UInput virtual mouse for event forwarding, and communicates with KWin via DBus. Automatically detects multiple mice and filters out keyboards/touchpads. Runs as a systemd user service. Requires `input` group membership (logout/login after install).

### setup-touchpad-gestures.sh — Touchpad Gestures

Remaps KDE's default 4-finger touchpad gestures to 3-finger using `libinput-gestures`:

- **3-finger swipe left** — next desktop (natural/drag direction)
- **3-finger swipe right** — previous desktop
- **3-finger swipe up** — KDE Overview (all windows + desktops)
- **3-finger swipe down** — Show Desktop (minimize all)

Installs `libinput-gestures` from AUR, deploys the gesture config, disables KDE's built-in touchpad gestures to avoid conflicts, and creates an autostart entry. Requires `input` group membership (logout/login after install).

### setup-xbox-bt-controller.sh — Xbox Controller

Fixes Xbox One S Bluetooth connectivity by:
1. Disabling Bluetooth ERTM via modprobe
2. Installing the `xpadneo` DKMS driver with kernel headers
3. Creating udev rules for Xbox controller product IDs
4. Reconnecting the controller to re-probe with the new module

### setup-ps4-bt-controller.sh — PS4/PS5 Controller

Fixes a DualShock 4 / DualSense that won't reconnect after sleep, reboot or power-off (light bar blinks, then gives up; only "forget + re-pair" worked).

**Root cause (proven with `btmon`):** on reconnect the pad asks to open its HID control channel (L2CAP PSM 17) about 50 ms *before* link encryption is up. On Secure Simple Pairing (SSP) links the kernel refuses any channel on an unencrypted link (`hci_conn_check_link_mode` in `net/bluetooth/l2cap_core.c`), replying `Connection refused - security block`, then drops the link with `Authentication Failure`. A fresh pairing works because encryption is already up; every later reconnect fails. This is common with third-party/clone DualShock 4s.

The script:
1. **Turns SSP off on the adapter** via `bt-ssp-off.service` (runs after bluetoothd, which turns SSP on) and a `systemd-sleep` hook (re-applies after resume). The kernel then answers "pending" and waits for encryption instead of refusing. Existing pairing keys keep working. Trade-off: *new* classic-Bluetooth pairings (headsets, speakers) use legacy PIN pairing; BLE devices are unaffected.
2. Sets `FastConnectable = true`, `JustWorksRepairing = always` (re-pair with SHARE + PS without "forget device") and `AutoEnable = true` in `/etc/bluetooth/main.conf`
3. Disables `btusb` USB autosuspend (Intel AX2xx and other USB BT chips drop links after suspend)
4. Marks every paired Sony controller as trusted and restarts bluetooth
5. Removes the `no-policy-plugin.conf` drop-in an earlier version of this script installed (it stopped the adapter page-scanning)

Tested on BlueZ 5.87. BlueZ 5.88's policy plugin also auto-opens HID 2 s after a bonded classic device connects, which can collide with the pad; the script warns on 5.88+.

To undo the SSP change: `sudo systemctl disable --now bt-ssp-off.service`, delete `/etc/systemd/system/bt-ssp-off.service`, `/usr/local/bin/bt-ssp-off` and `/usr/lib/systemd/system-sleep/bt-ssp-off`, then restart bluetooth.

Backs up `main.conf` to `main.conf.bak-before-ps4fix` on first run. Idempotent. Run without sudo.

### setup-emulation.sh — ES-DE + Emulators

Sets up a complete emulation machine from a ROM drive laid out as `<drive>/roms/<system>/` (ES-DE `gamelist.xml` + `media/` per system, BIOS in `roms/bios/{system,ps2,3ds}`, saves in `roms/_saves`). Finds the drive automatically under `/run/media/$USER/*/roms` (or `--roms PATH`) and links `~/ROMs` to it, so a different drive with the same layout only needs a re-run.

1. Full system update + RetroArch, ~30 Arch libretro cores, ES-DE, PCSX2, RPCS3, Xenia Edge, Azahar, Dolphin, PPSSPP, BigPEmu, melonDS, MAME and other alternatives (repo + AUR); DuckStation AppImage
2. BIOS into RetroArch, PCSX2 and Azahar; PS3 firmware for RPCS3 from Sony's update server; Azahar mapped to any controller with PS-button hotkeys (`azahar-controls.py`: PS + Options exit, PS + R1/L1 quick save/load, PS + R2 fast-forward, PS + Share swap screens)
3. RetroArch: 76 extra buildbot cores (`configs/emulation/retroarch-cores.txt`), controller autoconfig profiles, Vulkan, CRT/LCD shaders, run-ahead, save import
4. Gamelists on the drive: escapes stray `&` (invalid XML makes ES-DE drop the whole list), strips `[Master list #N]` description prefixes, sets per-system default emulators, hides disc files covered by `.m3u` playlists. Backups in `~/ES-DE/gamelist-backups/`
5. ES-DE: gamelist + artwork links to the drive, Apple II `.m3u` support, 9 themes with an extra-small font option added to Art Book Next and Colorful (Revisited), PS4 controller layout
6. PCSX2 + Dolphin configs (`configs/emulation/`), missing artwork for any game from libretro-thumbnails (also fixes folder-style games like ScummVM `.scummvm` / PS3 `.ps3`, whose art ES-DE looks up under the full folder name), arcade BIOS sets hidden from the list, RetroAchievements login (stores a token only, never the password; hardcore off so save states work)

Controller hotkeys (PS4 layout): **L3+R3** = RetroArch menu / PS2 pause menu / GameCube exit, **PS+Triangle** = menu, **PS+Options** = exit, **PS+R1/L1** = save/load state, **PS+R2** = fast-forward.

Options: `--roms PATH`, `--skip-packages`, `--skip-art`, `--no-achievements`, `--reset-theme`, `--ps4-controller`. Idempotent; existing configs are backed up once as `*.bak-forge`. Run without sudo.

### setup-steamdeck.sh — Emulation on the Steam Deck

The same emulation setup for a Steam Deck (SteamOS), with the games copied over the network from the PC's shared ROM drive. Run it on the Deck in Desktop Mode, in Konsole, without sudo:

```bash
git clone https://github.com/rompasaurus/catchyOS-forge ~/catchyOS-forge
bash ~/catchyOS-forge/scripts/setup-steamdeck.sh
```

1. Mounts the PC's share read-only (`//DOOKINTEL/roms` = `K:oms`, falling back to `192.168.2.106`; asks for the Windows login once and keeps it in `~/.config/forge/` with mode 600). Sets a Deck password first if there is none (sudo needs one)
2. Picks the SD card with the most free space (else internal storage): games go to `<card>/Emulation/roms`, `~/ROMs` links there
3. Apps without touching SteamOS's read-only system: Flatpaks RetroArch, PCSX2, Dolphin, Azahar; the ES-DE Steam Deck AppImage; RetroArch cores from the libretro buildbot, slang shaders, controller profiles
4. Copies the games we also put in Steam on the PC: RetroAchievements-compatible and rated 70 %+, only from systems the Deck runs well (no PS3/PS4/Xbox 360/Wii U/Switch). That's ~3,250 games / ~330 GB. If the card is smaller, cartridge systems go first, then disc games best-rated first. GameCube ISOs are compressed to RVZ (about half the size) when everything wouldn't fit. Resumable `rsync`; re-run to add new games. Gamelists, BIOS and saves come along
5. Deck-tuned settings (EmuDeck's community defaults for 1280×800): PS1 4× with PGXP, N64 ParaLLEl 2×, Dreamcast 1440×1080, PSP 3×, DS 2×, PS2 2×, GameCube 2×, 3DS 2×
6. Hotkeys on **View + button** for every controller (Deck, PS4/PS5, Xbox): in Game Mode Steam keeps the Steam/PS button for itself
7. ES-DE: gamelists + artwork, themes, the same gamelist fixes as `setup-emulation.sh`
8. RetroAchievements login for RetroArch, PCSX2 and Dolphin (token only)
9. RetroAchievements inside Steam: Decky Loader + [Achievement Companion](https://github.com/parvagans/achievement-companion) (connect it once in Game Mode with your RA username and Web API key)
10. Steam library: one shortcut per game with artwork and collections per console + "RetroAchievements" + ES-DE (`steam-shortcuts.py`, the same tool as on Windows)

Hotkeys: **View+Start** quit · **View+R1/L1** save/load state · **View+R2** fast-forward · **View+Y** menu · **L3+R3** RetroArch menu / PS2 pause menu / GameCube exit · 3DS: **View+R3** swap screens.

Options: `--host`, `--share`, `--user`, `--roms PATH` (an already-mounted roms folder), `--dest sd|internal|PATH`, `--select ra-top|ra|all`, `--min-rating N`, `--reserve GB`, `--gc-rvz` / `--no-gc-rvz`, `--persist-mount` (fstab automount), `--skip-copy`, `--skip-apps`, `--no-achievements`, `--no-steam`, `--no-decky`. Safe to re-run.

### setup-cac.sh — DoD CAC Smart Card

Full DoD CAC smart card setup for Chrome and Firefox:
- Installs OpenSC, CCID, PC/SC tools, and NSS utilities
- Creates udev rules for common smart card readers (HID Global, Identiv, Gemalto, Cherry, Yubico, ACR)
- Starts the PC/SC daemon
- Initializes the NSS database at `~/.pki/nssdb`
- Registers the PKCS#11 module
- Downloads and imports DoD root certificates

### setup-citrix-cac.sh — Citrix VDI + CAC

Extends CAC setup for Citrix Workspace:
- Installs Citrix ICA client with all dependencies
- Links system CA certificates into the Citrix keystore
- Downloads DoD certificates and converts PKCS#7 to PEM
- Configures `AuthManConfig.xml` with the PKCS#11 module path
- Enables smart card cryptographic redirection

**Prerequisite:** Run `setup-cac.sh` first.

### setup-claude-code.sh — Claude Code CLI

Installs Node.js/npm if missing, then installs the Claude Code CLI globally via npm. Checks for updates on subsequent runs.

### setup-ghostty.sh — Ghostty Terminal

Installs the Ghostty terminal emulator from AUR and deploys a custom keybind config from `configs/ghostty/config`. Backs up any existing Ghostty config before deploying. Configures:
- Ctrl+1-9 for tab switching
- Ctrl+Shift+[/] for split pane navigation
- Ctrl+Shift+H/J/K/L for directional split navigation
- Ctrl+Shift+W to close a split pane

### setup-bluray.sh — Blu-ray Playback

Sets up Blu-ray disc playback:
- Installs VLC, libbluray, and Java (for BD-J menus)
- Replaces stock libaacs with MakeMKV's libaacs for AACS decryption
- Downloads the KEYDB.cfg key database
- Creates a `bluray-play` wrapper script and desktop launcher
- Adds user to the `optical` group

### setup-re-hd-mods.sh — RE HD Remaster Mods

Automates modding for Resident Evil HD Remaster on Steam:
- Detects game installation across all Steam library paths
- Downloads and installs the latest **GE-Proton** release (with checksum verification)
- Downloads and installs the **Door Skip Plugin** (reduces door animations from 7.6s to ~2.2s)
- Does not disable achievements
- Provides manual instructions for setting Steam launch options

### setup-re-hd-mods-deck.sh — RE HD Mods (Steam Deck)

Steam Deck variant of the RE HD mod installer. Handles Deck-specific paths (including SD card libraries), write permission checks, and provides Game Mode setup instructions.

### setup-inputactions.sh — KWin Mouse Buttons

Installs the InputActions KWin plugin and configures mouse button mappings:
- **Mouse Back (button 8)** — KDE Overview
- **Mouse Forward (button 9)** — Desktop Grid

Requires Wayland.

### setup-mt7927-wifi-bt.sh — MediaTek WiFi 7

Builds and installs the MediaTek MT7927 WiFi 7 + Bluetooth driver via DKMS:
1. Installs build dependencies and kernel headers
2. Clones the driver repository
3. Downloads kernel source and ASUS firmware
4. Patches and compiles the mt76 WiFi and btmtk Bluetooth modules
5. Installs firmware blobs and regenerates initramfs

Supports PCIe WiFi (mt7925e) and USB Bluetooth (MT6639).

### setup-denon-audio.sh — DENON-AVR Audio Routing

Configures audio routing for a DENON-AVR receiver connected via HDMI:
- Installs a routing script to `~/.local/bin/`
- Creates WirePlumber rules for 7.1 surround output
- Creates a desktop launcher and systemd user service for auto-routing on boot
- Sets card profile and moves audio streams via `pactl`/`wpctl`

### setup-printer.sh — Samsung Network Printer

Auto-discovers and configures a Samsung M288x network printer:
- Installs CUPS printing system, Avahi mDNS discovery, and splix Samsung drivers
- Enables CUPS and Avahi systemd services
- Configures mDNS resolution in `nsswitch.conf`
- Scans for the printer via Avahi and CUPS backends
- Auto-selects the best available driver (Samsung-specific or driverless IPP Everywhere)
- Sets the discovered printer as default
- Falls back to manual setup instructions if auto-discovery fails

### setup-tile-gaps.sh — KDE Window Gaps

Installs the tile-gaps KWin script for pixel gaps between tiled windows:
- Configurable base gap (default 16px), inter-window gap (default 16px), and panel padding (default 10px)
- Auto-detects panels per monitor

```bash
bash scripts/setup-tile-gaps.sh              # Install with defaults
bash scripts/setup-tile-gaps.sh --configure  # Change gap values
bash scripts/setup-tile-gaps.sh --uninstall  # Remove
```

### patch-taskbar-indicator.sh — Taskbar Patch

Patches KDE Plasma's taskbar to use a uniform light gray indicator strip instead of the accent color. Extracts `tasks.svgz`, modifies SVG attributes, and installs to the local theme directory. Clears the Plasma SVG cache and restarts plasmashell.

### setup-vscode-icon.sh — VS Code Icon

Replaces the green Code-OSS icon with the official blue VS Code icon. Copies `configs/icons/vscode.svg` to the local icon theme directory and updates the icon cache.

### steam-lan-transfer.sh — Steam LAN Firewall

Opens UFW firewall ports required for Steam LAN game transfers:
- `27031-27036/UDP` — LAN discovery
- `27040/TCP`, `24070/TCP` — LAN game transfer
- `27014-27050/TCP` — Steam downloads

### setup-steam-ports.sh — Steam Download Ports

Opens broader UFW firewall rules for full Steam functionality:
- Allows all traffic from private LAN subnets (`192.168.0.0/16`, `10.0.0.0/8`, `172.16.0.0/12`)
- `27000-27100/UDP` — Steam game traffic and downloads
- `27015-27050/TCP` — Steam client connections
- `3478-4380/UDP` — Steamworks P2P and voice chat
- Outbound HTTP/HTTPS for content delivery

### fix-ps3.sh — PS3 Games in RPCS3

```bash
bash scripts/fix-ps3.sh                 # or --roms /path/to/roms
```

Makes every PS3 game on the ROM drive playable (also run by `setup-emulation.sh`; safe to re-run):

1. **Disc keys** — Redump PS3 disc images (`.iso`) are encrypted and RPCS3 (2026+) boots them only with the disc's key. Each image is matched to its redump.org entry (title + exact size) and its key saved as `<image>.key` in `~/.config/rpcs3/data/redump/` and next to the image
2. **Folder games** — `<Game>.ps3` stubs (holding the serial) are registered in RPCS3's `games.yml`, so ES-DE's "RPCS3 Game Serial" launch finds `<Game>/<serial>/`
3. **Window** — borderless fullscreen, mouse not locked to the game, cursor hidden when idle (Alt+Tab / Super no longer blanks the screen)
4. **Any controller** — RPCS3 and Dolphin only answer the one controller named in their config. An ES-DE game-start script (`~/ES-DE/scripts/game-start/pad-sync.sh` → `pad-sync.py`, SDL3) points them at whichever controller is connected first: PS4, PS5, Xbox or Steam Controller

### More games with RetroAchievements (ROM drive tools)

RetroAchievements only awards achievements for dumps it accepts. These fix copies on the ROM drive (shared with windows-forge; run once from either PC; originals move to `roms/_replaced/`):

```bash
T=configs/emulation/tools
python3 -I $T/apply-ra-patches.py   /path/to/roms --hasher RAHasher --cache ra-gameid-cache.json --apply   # RA's required patches (RAPatches)
python3 -I $T/find-ra-compatible.py /path/to/roms --hasher RAHasher --apply   # swap rejected dumps for accepted ones from the source collection
python3 -I $T/rvz-to-iso.py         /path/to/roms --dolphin-tool dolphin-tool --hasher RAHasher   # GameCube .rvz -> .iso
```

### fix-bluetooth.sh — Bluetooth Recovery

3-step escalation fix for Bluetooth controllers that disappear after sleep/suspend on CachyOS:
1. **Service restart** — restarts the bluetooth systemd service
2. **Module reload** — unloads and reloads the `btusb` kernel module
3. **rfkill power cycle** — blocks and unblocks Bluetooth via rfkill

Checks for a powered controller after each step and exits early on success. Suggests a reboot if all steps fail.

### dv-play.sh — Dolby Vision Player/Converter

Multi-mode tool for Dolby Vision video files:

```bash
dv-play.sh movie.mkv              # Play with mpv HDR tone-mapping
dv-play.sh --convert movie.mkv    # Strip DV layer → HDR10 (fast, lossless)
dv-play.sh --tosdr movie.mkv      # Tone-map → SDR (slow, re-encode with libx265)
dv-play.sh --batch /path/to/dir   # Strip DV from all MKV/MP4 in directory
dv-play.sh --batch-sdr /path/     # Tone-map entire directory to SDR
```

Auto-configures `~/.config/mpv/mpv.conf` with HDR tone-mapping settings (gpu-next, hable tone-mapping, hybrid mode). Requires `mpv` for playback and `ffmpeg` for conversion.

### dv-convert-gui.sh — Dolby Vision GUI

Zenity-based GUI wrapper for `dv-play.sh`. Supports drag-and-drop (pass files as arguments) or opens a file picker dialog. Presents an action menu (play, strip DV, tone-map to SDR) with progress dialogs and desktop notifications.

### dv-player.sh — Simple DV Player

Minimal wrapper that launches `mpv` with HDR tone-mapping flags (`--vo=gpu-next --tone-mapping=hable --tone-mapping-mode=hybrid`). Pass any video file as an argument.

---

## Project Structure

```
catchyOS-forge/
├── forge.sh                            # Master installer (menu + CLI flags)
├── CHEATSHEET.md                       # Quick reference guide
├── CHEATSHEET-PRINTABLE.md             # Printable cheatsheet
├── configs/
│   ├── zshrc                           # Custom Zsh config (aliases, fzf, starship)
│   ├── ghostty/
│   │   └── config                      # Ghostty terminal keybindings
│   └── icons/
│       └── vscode.svg                  # VS Code blue icon
└── scripts/
    ├── install-essentials.sh           # 30+ modern CLI tools
    ├── install-software.sh             # Interactive category-based installer
    ├── setup-docker.sh                 # Docker Engine + Desktop
    ├── setup-jetbrains.sh              # JetBrains Toolbox
    ├── setup-smb.sh                    # SMB/CIFS network mounts
    ├── setup-zshrc.sh                  # Zsh + Oh My Zsh + plugins
    ├── setup-tailscale.sh              # Tailscale VPN
    ├── setup-easy-swipe.sh             # Mouse gesture workspace switching
    ├── setup-touchpad-gestures.sh      # 3-finger touchpad gestures
    ├── setup-xbox-bt-controller.sh     # Xbox BT controller (xpadneo)
    ├── setup-ps4-bt-controller.sh      # PS4/PS5 BT reconnect fix
    ├── setup-emulation.sh              # ES-DE + emulators from a ROM drive
    ├── setup-steamdeck.sh              # the same on a Steam Deck, games from the PC share
    ├── fix-ps3.sh                      # PS3: disc keys, folder games, any controller
    ├── setup-cac.sh                    # DoD CAC smart card
    ├── setup-citrix-cac.sh             # Citrix VDI + CAC passthrough
    ├── setup-claude-code.sh            # Claude Code CLI
    ├── setup-ghostty.sh                # Ghostty terminal + keybind config
    ├── setup-bluray.sh                 # Blu-ray playback (VLC + MakeMKV)
    ├── setup-re-hd-mods.sh            # RE HD Remaster mods
    ├── setup-re-hd-mods-deck.sh        # RE HD mods (Steam Deck)
    ├── setup-inputactions.sh           # KWin mouse button mapping
    ├── setup-mt7927-wifi-bt.sh         # MediaTek MT7927 WiFi 7 driver
    ├── setup-denon-audio.sh            # DENON-AVR 7.1 audio routing
    ├── setup-printer.sh                # Samsung M288x network printer
    ├── setup-tile-gaps.sh              # KDE window tile gaps
    ├── patch-taskbar-indicator.sh      # Taskbar indicator patch
    ├── setup-vscode-icon.sh            # VS Code icon replacement
    ├── steam-lan-transfer.sh           # UFW rules for Steam LAN
    ├── setup-steam-ports.sh            # Steam download/P2P firewall ports
    ├── fix-bluetooth.sh                # Bluetooth controller recovery
    ├── dv-play.sh                      # Dolby Vision player/converter
    ├── dv-convert-gui.sh               # DV conversion GUI (Zenity)
    ├── dv-player.sh                    # Simple mpv DV player wrapper
    └── easy-swipe/
        └── mouse-workspace-swipe.py    # Python daemon for mouse gestures
```

---

## Use Cases

### Fresh CachyOS Install

Run the full setup to go from a bare CachyOS install to a fully configured workstation:

```bash
bash forge.sh --all
```

This installs CLI tools, Zsh, Docker, JetBrains, SMB mounts, Tailscale, gaming controllers, software selection, CAC support, Blu-ray playback, Ghostty, and gesture controls — then prompts you to log out for group changes to take effect.

### Developer Workstation

Set up a development environment with modern tools:

```bash
bash forge.sh --cli --zsh --docker --jetbrains --ghostty
bash scripts/setup-claude-code.sh
```

### Gaming PC

Configure Steam, controllers, and game mods:

```bash
bash forge.sh --xbox --software
bash scripts/setup-re-hd-mods.sh
bash scripts/steam-lan-transfer.sh
bash scripts/setup-steam-ports.sh
```

### Home Theater / Media Center

Set up Blu-ray playback, surround sound, and Dolby Vision:

```bash
bash forge.sh --bluray
bash scripts/setup-denon-audio.sh
bash scripts/dv-play.sh movie.mkv       # Play DV content
bash scripts/dv-play.sh --convert movie.mkv  # Strip DV → HDR10
```

### DoD / Government Workstation

Configure CAC smart card authentication for Chrome, Firefox, and Citrix:

```bash
bash scripts/setup-cac.sh
bash scripts/setup-citrix-cac.sh
```

### KDE Plasma Customization

Tune the desktop appearance and input behavior:

```bash
bash scripts/patch-taskbar-indicator.sh     # Uniform gray taskbar
bash scripts/setup-tile-gaps.sh             # Window gaps
bash scripts/setup-inputactions.sh          # Mouse button → Overview/Grid
bash scripts/setup-easy-swipe.sh            # Mouse back + swipe → desktops
bash scripts/setup-touchpad-gestures.sh     # 3-finger swipe → desktops
bash scripts/setup-vscode-icon.sh           # Blue VS Code icon
```

### Laptop Setup

Configure touchpad gestures and printer:

```bash
bash forge.sh --touchpad --cli --zsh --ghostty
bash scripts/setup-printer.sh
```

### Steam Deck Modding

Install RE HD Remaster mods on a Steam Deck:

```bash
bash scripts/setup-re-hd-mods-deck.sh
```

### Hardware Driver Setup

Fix specific hardware issues:

```bash
bash scripts/setup-xbox-bt-controller.sh   # Xbox BT controller
bash scripts/setup-ps4-bt-controller.sh    # PS4/PS5 BT reconnect fix
bash scripts/setup-emulation.sh            # ES-DE + emulators from a ROM drive
bash scripts/setup-mt7927-wifi-bt.sh        # MediaTek WiFi 7 + BT
bash scripts/fix-bluetooth.sh              # Recover after sleep/suspend
```

---

## Configuration Files

### configs/zshrc

Custom Zsh configuration deployed by `setup-zshrc.sh`:

- **Theme:** robbyrussell (Oh My Zsh)
- **Prompt:** Starship
- **Plugins:** git, zsh-autosuggestions
- **FZF:** uses `fd` for file search, `bat` for preview, `eza` for directory preview
- **Modern aliases:**

| Alias | Replacement |
|---|---|
| `ls`, `ll`, `la`, `lt` | `eza` (with icons, git status, tree) |
| `cat` | `bat` |
| `du` | `dust` |
| `df` | `duf` |
| `find` | `fd` |
| `grep` | `rg` |
| `tree` | `tre` |
| `top` | `btop` |
| `dig` | `doggo` |
| `lg` | `lazygit` |
| `ld` | `lazydocker` |

- **Tool init:** zoxide, fzf, starship, direnv, mise

### configs/ghostty/config

Custom Ghostty terminal keybindings:

| Keybinding | Action |
|---|---|
| `Ctrl+1` through `Ctrl+9` | Switch to tab 1-9 |
| `Ctrl+Shift+[` / `Ctrl+Shift+]` | Previous/next split pane |
| `Ctrl+Shift+H/J/K/L` | Directional split navigation (vim-style) |
| `Ctrl+Shift+W` | Close split pane |

---

## Notes

- All scripts use `set -euo pipefail` and are **idempotent** — safe to run multiple times.
- Color-coded output: green (success), cyan (info), yellow (warning), red (error).
- Some scripts add your user to system groups (`docker`, `input`, `optical`, `lp`). **Log out and back in** after running these for changes to take effect.
- AUR packages require either `paru` or `yay` to be installed first.
- The `.gitignore` excludes `*.bak` files and `.smbcredentials` to prevent committing backups or secrets.
- Gesture scripts (Easy Swipe + Touchpad Gestures) both use **natural/drag direction** — swipe left moves to the next desktop, swipe right moves to the previous desktop.
- The Dolby Vision tools (`dv-play.sh`, `dv-convert-gui.sh`, `dv-player.sh`) can be run standalone without the forge installer.
