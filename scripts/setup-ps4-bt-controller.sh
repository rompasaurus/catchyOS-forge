#!/usr/bin/env bash
#
# PS4 (DualShock 4) / PS5 (DualSense) Controller — Bluetooth Reconnect Fix
#
# Problem: After the laptop sleeps or reboots, the controller won't reconnect when
#          the PS button is pressed. The light bar blinks, then gives up. Only
#          "forget device" + re-pair brings it back.
#
#          Root cause (proven with btmon): on reconnect the pad asks to open its HID
#          control channel (L2CAP PSM 17) ~50 ms BEFORE link encryption is up. For
#          Secure Simple Pairing (SSP) links the kernel refuses any non-SDP channel on an
#          unencrypted link (net/bluetooth/l2cap_core.c, hci_conn_check_link_mode):
#            L2CAP: Connection Response  Result: Connection refused - security block
#            HCI Disconnect  Reason: Authentication Failure
#          A fresh pairing works (encryption is already up), every later reconnect fails.
#          Common with third-party/clone DualShock 4s; genuine pads usually wait.
#
# Fix:     1. SSP off on the adapter    — the kernel then answers "pending" and waits for
#                                          encryption instead of refusing. Existing pairing
#                                          keys keep working. Applied by bt-ssp-off.service
#                                          after bluetoothd starts (it turns SSP on) and by a
#                                          systemd-sleep hook after resume.
#                                          Trade-off: NEW classic-BT pairings (headsets etc.)
#                                          use legacy PIN pairing; BLE devices unaffected.
#          2. FastConnectable=true      — adapter answers pages immediately
#          3. JustWorksRepairing=always — a bonded controller can re-pair (Share+PS)
#                                          without "forget device" first
#          4. AutoEnable=true           — adapter powers on at boot/resume
#          5. btusb autosuspend off     — USB BT chips (Intel AX2xx etc.) drop links
#                                          after suspend when autosuspended
#          6. Mark every paired PlayStation controller as trusted
#
# Undo SSP fix: sudo systemctl disable --now bt-ssp-off.service; sudo rm
#   /etc/systemd/system/bt-ssp-off.service /usr/local/bin/bt-ssp-off
#   /usr/lib/systemd/system-sleep/bt-ssp-off; sudo systemctl restart bluetooth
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

# ─── 7. SSP off: let the kernel wait for encryption (the actual fix) ─────────

# Clean up the earlier (wrong) --noplugin=policy workaround if present — it stopped
# the adapter page-scanning, so the pad could not reach the laptop at all.
if [[ -f /etc/systemd/system/bluetooth.service.d/no-policy-plugin.conf ]]; then
    sudo rm -f /etc/systemd/system/bluetooth.service.d/no-policy-plugin.conf
    log "Removed old no-policy-plugin.conf drop-in."
fi

info "Installing bt-ssp-off (SSP off after bluetooth start and after resume)..."
sudo tee /usr/local/bin/bt-ssp-off > /dev/null <<'SH'
#!/bin/bash
# Turn off Secure Simple Pairing on hci0 (bluetoothd turns it on at adapter init).
# Lets clone DualShock 4s reconnect: kernel waits for encryption instead of refusing.
for i in $(seq 1 20); do btmgmt -i hci0 info >/dev/null 2>&1 && break; sleep 0.5; done
btmgmt -i hci0 info 2>/dev/null | grep 'current settings' | grep -qw ssp || exit 0
btmgmt -i hci0 power off >/dev/null
btmgmt -i hci0 ssp off   >/dev/null
btmgmt -i hci0 power on  >/dev/null
SH
sudo chmod 755 /usr/local/bin/bt-ssp-off
sudo tee /etc/systemd/system/bt-ssp-off.service > /dev/null <<'UNIT'
[Unit]
Description=Disable Bluetooth SSP (PS4 controller reconnect fix, catchyOS-forge)
After=bluetooth.service
Requires=bluetooth.service
PartOf=bluetooth.service

[Service]
Type=oneshot
ExecStartPre=/usr/bin/sleep 2
ExecStart=/usr/local/bin/bt-ssp-off

[Install]
WantedBy=bluetooth.service
UNIT
sudo tee /usr/lib/systemd/system-sleep/bt-ssp-off > /dev/null <<'SH'
#!/bin/sh
[ "$1" = post ] && (sleep 3; /usr/local/bin/bt-ssp-off) &
exit 0
SH
sudo chmod 755 /usr/lib/systemd/system-sleep/bt-ssp-off
sudo systemctl daemon-reload
sudo systemctl enable bt-ssp-off.service > /dev/null 2>&1
log "bt-ssp-off installed."

# ─── 8. BlueZ 5.88 note ──────────────────────────────────────────────────────
# 5.88's policy plugin also opens HID 2s after a bonded classic device links up, which
# can collide with the pad ("Refusing input device connect: Operation already in
# progress"). Tested fine on 5.87; warn on 5.88+ so a regression is easy to spot.
BLUEZ_VER=$(/usr/lib/bluetooth/bluetoothd --version 2>/dev/null || echo 0)
if [[ "$(printf '%s\n' 5.88 "$BLUEZ_VER" | sort -V | head -1)" == "5.88" ]]; then
    warn "BlueZ $BLUEZ_VER: if the pad still drops, its policy plugin may race it."
    echo "     Tested working on 5.87 (downgrade from /var/cache/pacman/pkg + IgnorePkg)."
fi

# ─── 9. Restart bluetooth (bt-ssp-off runs after it) ───────────────────────────

info "Restarting bluetooth service..."
sudo systemctl enable --now bluetooth > /dev/null 2>&1 || true
sudo systemctl restart bluetooth
sudo systemctl start bt-ssp-off.service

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
if btmgmt info 2>/dev/null | grep 'current settings' | grep -qw ssp; then
    echo -e "  ${RED}✗${NC} SSP still on — run: sudo systemctl start bt-ssp-off"
else
    echo -e "  ${GREEN}✓${NC} SSP off (kernel waits for encryption on reconnect)"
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
