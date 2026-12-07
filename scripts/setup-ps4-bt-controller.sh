#!/usr/bin/env bash
#
# PS4 (DualShock 4) / PS5 (DualSense) Controller — Bluetooth Reconnect Fix
#
# Problem: After the laptop sleeps or reboots, the controller won't reconnect when
#          the PS button is pressed. The light bar blinks, then gives up. Only
#          "forget device" + re-pair brings it back.
#
#          bluetoothd log shows a connection collision: the controller and the laptop
#          both try to open the HID channel at the same moment:
#            "Refusing input device connect: Operation already in progress (114)"
#            "control_connect_cb() connect to <MAC>: Host is down (112)"
#          and later re-pair attempts are rejected:
#            "control_connect_cb() connect to <MAC>: Permission denied (13)"
#
# Fix:     1. FastConnectable=true      — adapter answers pages immediately, so the
#                                          controller's own connect attempt wins
#          2. JustWorksRepairing=always — a bonded controller can re-pair (Share+PS)
#                                          without "forget device" first
#          3. AutoEnable=true           — adapter powers on at boot/resume
#          4. btusb autosuspend off     — USB BT chips (Intel AX2xx etc.) drop links
#                                          after suspend when autosuspended
#          5. Disable BlueZ's host-side auto-reconnect for the pad (root cause):
#             flip HIDNormallyConnectable to false in BlueZ's cached SDP record so
#             BlueZ stops paging the pad and lets it reconnect itself
#          6. BlueZ 5.88+: run bluetoothd with --noplugin=policy. 5.88's policy plugin
#             opens the HID channels itself 2s after the pad links up, colliding
#             with the pad's own connection (confirmed with bluetoothd debug log)
#          7. Mark every paired PlayStation controller as trusted
#
# Re-run after re-pairing the controller (pairing rewrites BlueZ's cache).
#
# Run with: bash scripts/setup-ps4-bt-controller.sh   (NOT with sudo)
#
set -euo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

log()  { echo -e "${GREEN}[+]${NC} $*"; }
info() { echo -e "${CYAN}[*]${NC} $*"; }
warn() { echo -e "${YELLOW}[!]${NC} $*"; }
err()  { echo -e "${RED}[x]${NC} $*"; }

if [[ $EUID -eq 0 ]]; then
    err "Run this WITHOUT sudo — it asks for your password when needed."
    exit 1
fi

echo -e "${CYAN}"
echo "  ┌──────────────────────────────────────────┐"
echo "  │   PS4 / PS5 Bluetooth Controller Fix      │"
echo "  │   reconnect after sleep / reboot          │"
echo "  │          CachyOS / Arch                   │"
echo "  └──────────────────────────────────────────┘"
echo -e "${NC}"

MAIN_CONF="/etc/bluetooth/main.conf"

# ─── 0. Dependencies ─────────────────────────────────────────────────────────

if ! command -v bluetoothctl &>/dev/null; then
    info "Installing bluez + bluez-utils..."
    sudo pacman -S --needed --noconfirm bluez bluez-utils
fi

if [[ ! -f "$MAIN_CONF" ]]; then
    err "$MAIN_CONF not found — is bluez installed?"
    exit 1
fi

# ─── 1-3. bluez main.conf ────────────────────────────────────────────────────

if [[ ! -f "${MAIN_CONF}.bak-before-ps4fix" ]]; then
    sudo cp "$MAIN_CONF" "${MAIN_CONF}.bak-before-ps4fix"
    log "Backed up $MAIN_CONF → ${MAIN_CONF}.bak-before-ps4fix"
fi

# set_ini <file> <section> <key> <value>
# Replaces the key (commented or not) inside [section], or appends it to the section.
set_ini() {
    sudo python3 -I - "$@" <<'PY'
import sys, re
path, section, key, value = sys.argv[1:5]
lines = open(path).read().split("\n")
out, in_sec, done = [], False, False
for l in lines:
    m = re.match(r"\s*\[(.+)\]\s*$", l)
    if m:
        if in_sec and not done:
            out.append(f"{key} = {value}"); done = True
        in_sec = (m.group(1) == section)
    elif in_sec and not done and re.match(rf"\s*#?\s*{re.escape(key)}\s*=", l):
        out.append(f"{key} = {value}"); done = True; continue
    out.append(l)
if not done:
    if not in_sec:
        out.append(f"[{section}]")
    out.append(f"{key} = {value}")
open(path, "w").write("\n".join(out))
PY
}

info "Configuring bluez ($MAIN_CONF)..."
set_ini "$MAIN_CONF" General FastConnectable true
log "FastConnectable = true      (controller's connect wins the race)"
set_ini "$MAIN_CONF" General JustWorksRepairing always
log "JustWorksRepairing = always (re-pair without 'forget')"
set_ini "$MAIN_CONF" Policy AutoEnable true
log "AutoEnable = true           (adapter on at boot/resume)"

# ─── 4. btusb autosuspend ────────────────────────────────────────────────────

BTUSB_CONF="/etc/modprobe.d/btusb-no-autosuspend.conf"
BTUSB_LINE="options btusb enable_autosuspend=n"
if [[ -f "$BTUSB_CONF" ]] && grep -qF "$BTUSB_LINE" "$BTUSB_CONF"; then
    log "btusb autosuspend already disabled."
else
    echo "$BTUSB_LINE" | sudo tee "$BTUSB_CONF" > /dev/null
    log "btusb autosuspend disabled (full effect after reboot)."
fi
# Apply to the running module too
if [[ -e /sys/module/btusb/parameters/enable_autosuspend ]]; then
    echo N | sudo tee /sys/module/btusb/parameters/enable_autosuspend > /dev/null 2>&1 || true
fi

# ─── 5. Kernel driver ────────────────────────────────────────────────────────

if ! lsmod | grep -q '^hid_playstation'; then
    sudo modprobe hid_playstation 2>/dev/null && log "hid_playstation module loaded." \
        || warn "hid_playstation not loaded (it loads automatically when the controller connects)."
else
    log "hid_playstation driver loaded."
fi

# ─── 6. Find paired PlayStation controllers ──────────────────────────────────
# Sony vendor ID 054C: DS4 v1 05C4, DS4 v2 09CC, DualSense 0CE6, DualSense Edge 0DF2

PS_MACS=()
while read -r _ mac _; do
    [[ -z "$mac" ]] && continue
    if bluetoothctl info "$mac" 2>/dev/null | grep -qiE 'Modalias: usb:v054C|Name: (Wireless Controller|DualSense)'; then
        PS_MACS+=("$mac")
    fi
done < <(bluetoothctl devices Paired 2>/dev/null || bluetoothctl devices 2>/dev/null)

# ─── 7. Stop BlueZ's reconnect-mode paging racing the controller ─────────────
# The controller's SDP record sets HIDNormallyConnectable=true, so BlueZ enters
# "reconnect mode" whenever the pad drops (power off, sleep) and pages it every 30s
# for 3 minutes. An outgoing attempt holds the HID control channel open, so when you
# press PS mid-attempt bluetoothd rejects the pad's own connection with
# "Refusing input device connect: Operation already in progress" (input_device_set_channel
# returns -EALREADY). PlayStation pads always reconnect themselves (PS button), so we flip
# HIDNormallyConnectable (SDP attr 0x020D, bytes 09 02 0D 28 01) to false in BlueZ's cached
# record. reconnect_mode becomes "device": BlueZ waits, the pad connects, no race.
# BlueZ rewrites this cache when the pad is re-paired, so re-run this script after re-pairing.

if [[ ${#PS_MACS[@]} -gt 0 ]]; then
    info "Disabling host-side auto-reconnect for PlayStation controllers..."
    for mac in "${PS_MACS[@]}"; do
        result=$(sudo python3 -I - "$mac" <<'PY'
import glob, re, sys
mac = sys.argv[1].upper()
files = glob.glob(f"/var/lib/bluetooth/*/cache/{mac}")
if not files:
    print("nocache"); sys.exit()
status = "already"
for path in files:
    text = open(path).read()
    new = re.sub(r"(09020[Dd]28)01", r"\g<1>00", text)
    if new != text:
        open(path, "w").write(new)
        status = "patched"
    elif not re.search(r"09020[Dd]2800", text):
        status = "noattr"
print(status)
PY
)
        case "$result" in
            patched) log "$mac: host auto-reconnect disabled (pad reconnects itself)" ;;
            already) log "$mac: host auto-reconnect already disabled" ;;
            noattr)  log "$mac: no NormallyConnectable flag — BlueZ already waits for the pad" ;;
            nocache) warn "$mac: no BlueZ SDP cache yet — connect the pad once, then re-run this script" ;;
            *)       warn "$mac: could not patch SDP cache ($result)" ;;
        esac
    done
fi

# ─── 8. BlueZ 5.88+ regression: policy plugin pre-empts the pad ──────────────
# BlueZ 5.88 added a "grace timer" to plugins/policy.c: 2s after any bonded BR/EDR
# device links up, if no *audio* profile is connected, it calls
# btd_device_connect_services() and opens the HID channels itself. A DualShock 4 opens
# its own HID channels at about the same moment, so bluetoothd refuses the pad
# ("Refusing input device connect: Operation already in progress") and drops the link.
# Debug log of the failure:
#   policy_connect_cb() Bonded BREDR ACL connected for .../dev_<MAC>
#   input_device_connect()                      <- policy grace timer, ~2s later
#   connect_event_cb() Incoming connection from <MAC> on PSM 19
#   connect_event_cb() Refusing input device connect: Operation already in progress (114)
# Not present in 5.86/5.87; unchanged in upstream master. Fix: run bluetoothd without
# the policy plugin. That plugin only auto-connects classic-BT *audio* profiles
# (headphones/speakers) and handles AutoEnable; BLE mice/keyboards/Xbox pads and the
# adapter's power state (restored by KDE) are unaffected.

DROPIN_DIR="/etc/systemd/system/bluetooth.service.d"
DROPIN="$DROPIN_DIR/no-policy-plugin.conf"
BLUEZ_VER=$(/usr/lib/bluetooth/bluetoothd --version 2>/dev/null || echo 0)
if [[ "$(printf '%s\n' 5.88 "$BLUEZ_VER" | sort -V | head -1)" == "5.88" ]]; then
    if [[ -f "$DROPIN" ]]; then
        log "bluetoothd already runs without the policy plugin (BlueZ $BLUEZ_VER)."
    else
        info "BlueZ $BLUEZ_VER: disabling the policy plugin (5.88 grace-timer regression)..."
        sudo mkdir -p "$DROPIN_DIR"
        sudo tee "$DROPIN" > /dev/null <<'UNIT'
# Added by catchyOS-forge setup-ps4-bt-controller.sh
# BlueZ 5.88+ policy plugin auto-connects HID 2s after a bonded BR/EDR link comes up,
# racing PlayStation controllers that open their own HID channels. Remove this file
# and run `sudo systemctl daemon-reload && sudo systemctl restart bluetooth` to undo.
[Service]
ExecStart=
ExecStart=/usr/lib/bluetooth/bluetoothd --noplugin=policy
UNIT
        sudo systemctl daemon-reload
        log "bluetoothd will run with --noplugin=policy"
    fi
else
    log "BlueZ $BLUEZ_VER predates the 5.88 policy regression — plugin left enabled."
fi

# ─── 9. Restart bluetooth (reloads cache + config) ───────────────────────────

info "Restarting bluetooth service..."
sudo systemctl enable --now bluetooth > /dev/null 2>&1 || true
sudo systemctl restart bluetooth
sleep 3

# ─── 10. Trust paired PlayStation controllers ─────────────────────────────────

if [[ ${#PS_MACS[@]} -eq 0 ]]; then
    warn "No paired PlayStation controller found."
    echo "     Pair it once: hold SHARE + PS until the light bar flashes rapidly, then"
    echo "     bluetoothctl → scan on → pair <MAC> → trust <MAC> → connect <MAC>"
else
    for mac in "${PS_MACS[@]}"; do
        bluetoothctl trust "$mac" > /dev/null 2>&1 || true
        log "Trusted controller $mac"
    done
fi

# ─── 11. Verify ───────────────────────────────────────────────────────────────

echo ""
info "Verification:"
for k in FastConnectable JustWorksRepairing AutoEnable; do
    if grep -qE "^${k}\s*=" "$MAIN_CONF"; then
        echo -e "  ${GREEN}✓${NC} $(grep -E "^${k}\s*=" "$MAIN_CONF")"
    else
        echo -e "  ${RED}✗${NC} ${k} not set"
    fi
done
[[ -f "$BTUSB_CONF" ]] && echo -e "  ${GREEN}✓${NC} btusb autosuspend disabled"
if systemctl show bluetooth -p ExecStart 2>/dev/null | grep -q 'noplugin=policy'; then
    echo -e "  ${GREEN}✓${NC} bluetoothd running without policy plugin (5.88 race fix)"
fi
if bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then
    echo -e "  ${GREEN}✓${NC} Bluetooth adapter powered on"
else
    echo -e "  ${YELLOW}✗${NC} Bluetooth adapter not powered — try: bash scripts/fix-bluetooth.sh"
fi
for mac in "${PS_MACS[@]}"; do
    if bluetoothctl info "$mac" | grep -q "Connected: yes"; then
        echo -e "  ${GREEN}✓${NC} Controller $mac connected"
    else
        echo -e "  ${YELLOW}·${NC} Controller $mac not connected — press the PS button"
    fi
done

echo ""
log "Done. Press the PS button to reconnect."
echo "  • After sleep/reboot: just press PS — no more forget + re-pair."
echo "  • If it ever does lose the pairing: hold SHARE + PS (light flashes fast);"
echo "    it re-pairs on its own now, no 'forget device' needed."
echo "  • Don't pair this controller to a PS4 in between — it only remembers one host."
echo ""
