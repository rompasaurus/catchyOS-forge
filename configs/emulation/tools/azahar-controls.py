#!/usr/bin/env python3
"""Map Azahar (3DS) to any controller, with the same hotkeys as the other emulators.

Azahar normally binds one controller by its GUID. With api:controller + maptype:all it reads
SDL's standard GameController buttons from *every* connected controller instead, so PS4, PS5,
Xbox (and the Steam Controller through Steam Input) work without mapping anything.

Layout (positional, like a real 3DS): A = right face button, B = bottom, X = top, Y = left,
L/R = shoulders, ZL/ZR = triggers, Circle Pad = left stick, C-Stick = right stick,
Start = Options/Menu, Select = Share/View. HOME stays on the keyboard (the PS/Xbox button is
the hotkey button). Hotkeys (PS = Xbox / Steam button):
  PS + Options  exit (back to ES-DE / Steam)     PS + R1 / L1  quick save / load
  PS + R2       fast-forward (hold)              PS + Share    swap screens
  PS + Triangle next screen layout

Usage: python -I azahar-controls.py <qt-config.ini> [--hotkey back]    (Azahar must be closed)
  --hotkey back: View/Select is the hotkey button instead (Steam Deck: Steam keeps its own
  button), and View + R3 swaps the screens.
"""
import os, re, sys

INI = sys.argv[1]
HOTKEY_BACK = "--hotkey" in sys.argv and sys.argv[sys.argv.index("--hotkey") + 1:][:1] == ["back"]

# SDL GameController buttons / axes
A, B, X, Y, BACK, GUIDE, START, LS, RS, LB, RB, UP, DOWN, LEFT, RIGHT = range(15)
TRIG_L, TRIG_R = 4, 5


def btn(b):
    return f"api:controller,button:{b},engine:sdl,guid:0,maptype:all,port:0"


def trig(axis):
    return f"api:controller,axis:{axis},direction:+,engine:sdl,guid:0,maptype:all,port:0,threshold:0.5"


def stick(x, y):
    return f"api:controller,axis_x:{x},axis_y:{y},deadzone:0.1,engine:sdl,guid:0,maptype:all,port:0"


BUTTONS = {
    "button_a": btn(B), "button_b": btn(A), "button_x": btn(Y), "button_y": btn(X),
    "button_up": btn(UP), "button_down": btn(DOWN), "button_left": btn(LEFT), "button_right": btn(RIGHT),
    "button_l": btn(LB), "button_r": btn(RB), "button_start": btn(START), "button_select": btn(BACK),
    "button_zl": trig(TRIG_L), "button_zr": trig(TRIG_R),
    "circle_pad": stick(0, 1), "c_stick": stick(2, 3),
}
HOTKEYS = {   # Azahar action -> PS/Guide + button
    "Exit Azahar": btn(START), "Quick Save": btn(RB), "Quick Load": btn(LB),
    "Turbo Mode (Hold)": trig(TRIG_R), "Swap Screens": btn(BACK), "Toggle Screen Layout": btn(Y),
}


def qkey(k):  # QSettings ini key escaping: anything but [A-Za-z0-9_-.] becomes %XX
    return "".join(c if c.isalnum() or c in "_-." else "%%%02X" % ord(c) for c in k)


def q(v):     # QSettings ini: values with commas must be quoted, or they become string lists
    return '"' + v + '"'


def main():
    mod = BACK if HOTKEY_BACK else GUIDE
    if HOTKEY_BACK:
        HOTKEYS["Swap Screens"] = btn(RS)
    raw = open(INI, encoding="utf-8-sig").read() if os.path.isfile(INI) else ""
    nl = "\r\n" if "\r\n" in raw else "\n"
    lines = raw.splitlines()
    sections, order, cur = {}, [], None
    pre = []
    for l in lines:
        m = re.match(r"^\[(.+)\]\s*$", l)
        if m:
            cur = m.group(1)
            if cur not in sections:
                sections[cur] = []; order.append(cur)
        elif cur is None:
            pre.append(l)
        else:
            sections[cur].append(l)

    def set_keys(sec, kv):
        if sec not in sections:
            sections[sec] = []; order.append(sec)
        body = [l for l in sections[sec] if l.strip()]
        for k, v in kv.items():
            pat = re.compile("^" + re.escape(k) + r"\s*=")
            body = [l for l in body if not pat.match(l)]
            body.append(f"{k}={v}")
        sections[sec] = body

    ctrl = {"profile": "0", "profile\\default": "false", "profiles\\size": "1",
            "profiles\\1\\name": "Default", "profiles\\1\\name\\default": "false",
            "profiles\\1\\input_maptype": "0", "profiles\\1\\input_maptype\\default": "false"}
    for k, v in BUTTONS.items():
        ctrl[f"profiles\\1\\{k}"] = q(v)
        ctrl[f"profiles\\1\\{k}\\default"] = "false"
    set_keys("Controls", ctrl)

    # Shortcuts live in [UI] as Shortcuts\<group>\<action>\...; no "really quit?" prompt, so
    # the exit hotkey returns straight to ES-DE / Steam
    ui = {"confirmClose": "false", "confirmClose\\default": "false",
          "hideInactiveMouse": "true", "hideInactiveMouse\\default": "false"}
    for action, second in HOTKEYS.items():
        key = "Shortcuts\\" + qkey("Main Window") + "\\" + qkey(action) + "\\controller_keyseq"
        ui[key] = q(btn(mod) + "||" + second)
        ui[key + "\\default"] = "false"
    set_keys("UI", ui)
    if "Shortcuts" in sections:           # written there by an earlier version of this tool
        order.remove("Shortcuts"); del sections["Shortcuts"]

    out = pre[:]
    for s in order:
        if out and out[-1] != "":
            out.append("")
        out.append(f"[{s}]"); out += sections[s]
    os.makedirs(os.path.dirname(os.path.abspath(INI)), exist_ok=True)
    open(INI, "w", encoding="utf-8", newline="").write(nl.join(out) + nl)
    print(f"Azahar: any controller (3DS layout), {'View' if HOTKEY_BACK else 'PS'}-button hotkeys -> {INI}")


main()
