#!/bin/bash
# RetroArch setup (Vulkan, PS-button hotkeys, shaders, run-ahead). Safe to re-run.
# Usage: bash configure-retroarch.sh [roms_dir]
#   - global retroarch.cfg (Vulkan, fullscreen, PipeWire, auto save/resume)
#   - CRT shader on 2D home consoles + arcade, LCD grid on handhelds, none on 3D systems
#   - 1-frame run-ahead (second instance) on light 8/16-bit cores for lower input lag
#   - imports the save files from the USB stick's _saves folder (never overwrites)
set -e
# Overridable for the Steam Deck (Flatpak RetroArch, View button as hotkey):
#   RA_DIR=<retroarch config dir>  SHADER_DIR=<shaders_slang dir>  HOTKEY_BTN=4
RA="${RA_DIR:-$HOME/.config/retroarch}"
SH="${SHADER_DIR:-/usr/share/libretro/shaders/shaders_slang}"
HK="${HOTKEY_BTN:-5}"
CRT="$SH/crt/crt-guest-advanced-fast.slangp"
LCD="$SH/handheld/lcd-grid-v2.slangp"
SAVES_SRC="${1:-$HOME/ROMs}/_saves"   # arg 1 = roms dir on the drive
mkdir -p "$RA"/{saves,states,screenshots,config,cores,system}

# ── global config: set keys without clobbering anything else ─────────
CFG="$RA/retroarch.cfg"; touch "$CFG"
setkey() { # key value
  if grep -q "^$1 = " "$CFG"; then sed -i "s|^$1 = .*|$1 = \"$2\"|" "$CFG"; else echo "$1 = \"$2\"" >> "$CFG"; fi
}
setkey video_driver vulkan
setkey video_fullscreen true
setkey video_windowed_fullscreen true
setkey video_vsync true
setkey video_smooth false
setkey video_shader_enable true
setkey video_shader_dir "$SH"
setkey audio_driver pipewire
setkey audio_latency 64
setkey input_joypad_driver sdl2
setkey input_autodetect_enable true
setkey menu_driver ozone
setkey input_menu_toggle_gamepad_combo 2      # click both sticks (L3+R3) -> menu, no PS needed
                                              # (PS+Triangle below also works)

# ── controller hotkeys (SDL GameController numbering: same on PS4/PS5/Xbox pads) ──
# Hold PS (Xbox: Guide) + button. PS is never used by games, so no conflicts.
setkey input_enable_hotkey_btn "$HK"          # PS / Guide = hotkey modifier (Steam Deck: View)
setkey input_menu_toggle_btn 3                # PS+Triangle -> RetroArch menu
setkey input_exit_emulator_btn 6              # PS+Options  -> quit to ES-DE
setkey input_save_state_btn 10                # PS+R1       -> save state
setkey input_load_state_btn 9                 # PS+L1       -> load state
setkey input_state_slot_increase_btn 14       # PS+Right    -> next state slot
setkey input_state_slot_decrease_btn 13       # PS+Left     -> previous state slot
setkey input_toggle_fast_forward_axis +5      # PS+R2       -> fast-forward on/off
setkey input_pause_toggle_btn 2               # PS+Square   -> pause
if [ "$HK" = 4 ]; then setkey input_screenshot_btn nul   # View is the modifier itself
else setkey input_screenshot_btn 4; fi        # PS+Share    -> screenshot
setkey input_disk_eject_toggle_btn 0          # PS+Cross    -> open/close disc tray
setkey input_disk_next_btn 1                  # PS+Circle   -> next disc (multi-disc games)
setkey input_hotkey_block_delay 5
setkey joypad_autoconfig_dir "$RA/autoconfig"
setkey quit_press_twice false
# Steam's desktop layout turns controller buttons into keys while an emulator window has
# focus (A = Enter, B / Menu = Escape, Y = Space, d-pad = arrows). RetroArch reads the pad
# itself, so those keys must not quit, fast-forward or press Start a second time.
for k in input_exit_emulator input_toggle_fast_forward input_player1_start input_player1_select          input_player1_up input_player1_down input_player1_left input_player1_right          input_player1_gun_start input_player1_gun_select; do setkey "$k" nul; done
setkey pause_nonactive false
setkey savefile_directory "$RA/saves"
setkey savestate_directory "$RA/states"
setkey screenshot_directory "$RA/screenshots"
setkey system_directory "$RA/system"
setkey savestate_auto_save true               # resume exactly where you left off
if [[ -f "$HOME/.local/share/forge-saves/node/config.xml" ]]; then
  setkey savestate_auto_load false
else
  setkey savestate_auto_load true
fi
setkey savestate_thumbnail_enable true
setkey notification_show_autoconfig true
setkey video_font_size 24

# ── per-core shaders & overrides ─────────────────────────────────────
preset() { # core-name preset-path [content-dir]
  local d="$RA/config/$1"; mkdir -p "$d"
  printf '#reference "%s"\n' "$2" > "$d/${3:-$1}.slangp"
}
override() { # core-name "key = value" ...
  local d="$RA/config/$1"; mkdir -p "$d"; local f="$d/$1.cfg"; shift
  : > "$f"; for kv in "$@"; do echo "$kv" >> "$f"; done
}

for c in "Mesen" "Nestopia" "Snes9x" "bsnes" "Genesis Plus GX" "PicoDrive" "Beetle PCE Fast" "Beetle PCE" \
         "Stella" "a5200" "Atari800" "ProSystem" "Virtual Jaguar" "Gearcoleco" "blueMSX" \
         "FinalBurn Neo" "MAME" "MAME 2003-Plus"; do
  preset "$c" "$CRT"
done
# Genesis Plus GX also runs Game Gear -> LCD for that folder only
preset "Genesis Plus GX" "$LCD" gamegear
for c in "Gambatte" "SameBoy" "mGBA" "Handy" "Beetle Lynx" "Beetle NeoPop"; do
  preset "$c" "$LCD"
done

RUNAHEAD=('run_ahead_enabled = "true"' 'run_ahead_frames = "1"' 'run_ahead_secondary_instance = "true"' 'run_ahead_hide_warnings = "true"')
for c in "Mesen" "Nestopia" "Snes9x" "Genesis Plus GX" "PicoDrive" "Beetle PCE Fast" "Gambatte" "mGBA" \
         "Stella" "ProSystem" "Gearcoleco" "Beetle NeoPop" "Handy" "FinalBurn Neo"; do
  override "$c" "${RUNAHEAD[@]}"
done

# ── import saves from the stick (RetroArch keeps saves flat by game name) ──
if [ -d "$SAVES_SRC" ]; then
  n=0
  while IFS= read -r -d '' f; do
    b=$(basename "$f")
    case "$b" in
      *.state) dest="$RA/states/$b" ;;
      *.srm|*.sav|*.rtc) dest="$RA/saves/$b" ;;
      *) continue ;;
    esac
    [ -e "$dest" ] || { cp -p "$f" "$dest"; n=$((n+1)); }
  done < <(find "$SAVES_SRC" -mindepth 2 -type f -print0)
  echo "Imported $n save files"
fi
echo "RetroArch configured: $CFG"
