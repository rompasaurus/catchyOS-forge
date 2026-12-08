#!/usr/bin/env python3
"""Point the emulators that bind one controller *by name* at whichever controller is connected.

PCSX2, DuckStation, RetroArch, shadPS4 and Xenia take "the first controller" by themselves, but
RPCS3 (Device: "PS4 Controller 1") and Dolphin (Device = SDL/0/PS4 Controller) only react to the
exact controller they were set up with - a Steam Controller, Xbox or PS5 pad does nothing. This
looks at the connected controllers through SDL3 (the same library those emulators use, so the
names match) and rewrites that device line. Button layouts stay as they are: SDL names buttons by
position (south/east/..., Guide, Start), which is the same on every controller.

Run before a game starts:
  - ES-DE: from its game-start event script (Windows: ES-DE/scripts/game-start/pad-sync.bat,
    Linux: ~/ES-DE/scripts/game-start/pad-sync.sh)
  - Steam (Windows): shortcuts for those emulators start `pythonw pad-sync.py --run <emulator> <args>`
Started from Steam with Steam Input on, SDL only sees Steam's virtual pad - and that is then
the one written, which is exactly what the emulator will see too.

Usage: pythonw -I pad-sync.py [--esde DIR] [--run EXE ARGS...]     (Linux: python3 -I pad-sync.py)
"""
import ctypes, ctypes.util, os, re, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[1:]
run = []
if "--run" in args:
    i = args.index("--run"); run = args[i + 1:]; args = args[:i]
WIN = os.name == "nt"
if WIN:      # portable install: <dir>/ES-DE/Emulators/..., this script in <dir>/Tools
    ESDE = args[args.index("--esde") + 1] if "--esde" in args else os.path.join(os.path.dirname(HERE), "ES-DE")
    EMU = os.path.join(ESDE, "Emulators")
    LOG = os.path.join(ESDE, "ES-DE", "logs", "pad-sync.log")
    RPCS3_PAD = os.path.join(EMU, "RPCS3", "config", "input_configs", "global", "Default.yml")
    DOLPHIN = os.path.join(EMU, "Dolphin-x64", "User", "Config")
    SDL_LIBS = [os.path.join(EMU, d, "SDL3.dll") for d in ("PCSX2-Qt", "RetroArch-Win64", "duckstation")]
else:        # Linux packages: configs in ~/.config
    HOME = os.path.expanduser("~")
    LOG = os.path.join(HOME, "ES-DE", "logs", "pad-sync.log")
    RPCS3_PAD = os.path.join(HOME, ".config", "rpcs3", "input_configs", "global", "Default.yml")
    DOLPHIN = os.path.join(HOME, ".config", "dolphin-emu")
    SDL_LIBS = [ctypes.util.find_library("SDL3") or "libSDL3.so.0"]
    # Steam Deck (Flatpak emulators): PAD_SYNC_DOLPHIN=<config dir> PAD_SYNC_RPCS3=<Default.yml> PAD_SYNC_SDL=<libSDL3.so>
    DOLPHIN = os.environ.get("PAD_SYNC_DOLPHIN", DOLPHIN)
    RPCS3_PAD = os.environ.get("PAD_SYNC_RPCS3", RPCS3_PAD)
    if os.environ.get("PAD_SYNC_SDL"):
        SDL_LIBS.insert(0, os.environ["PAD_SYNC_SDL"])


def log(msg):
    try:
        os.makedirs(os.path.dirname(LOG), exist_ok=True)
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")
    except OSError:
        pass


def pads():
    """[(name, guid)] of connected gamepads, in SDL order."""
    S = None
    for lib in SDL_LIBS:
        try:
            if WIN:
                if not os.path.isfile(lib):
                    continue
                os.add_dll_directory(os.path.dirname(lib))
            S = ctypes.CDLL(lib); break
        except OSError:
            continue
    if S is None:
        log("SDL3 library not found"); return []

    class GUID(ctypes.Structure):
        _fields_ = [("data", ctypes.c_uint8 * 16)]
    S.SDL_Init.argtypes = [ctypes.c_uint32]; S.SDL_Init.restype = ctypes.c_bool
    S.SDL_GetGamepads.argtypes = [ctypes.POINTER(ctypes.c_int)]; S.SDL_GetGamepads.restype = ctypes.POINTER(ctypes.c_uint32)
    S.SDL_GetGamepadNameForID.argtypes = [ctypes.c_uint32]; S.SDL_GetGamepadNameForID.restype = ctypes.c_char_p
    S.SDL_GetJoystickGUIDForID.argtypes = [ctypes.c_uint32]; S.SDL_GetJoystickGUIDForID.restype = GUID
    S.SDL_GUIDToString.argtypes = [GUID, ctypes.c_char_p, ctypes.c_int]
    S.SDL_free.argtypes = [ctypes.c_void_p]
    if not S.SDL_Init(0x2000):            # SDL_INIT_GAMEPAD
        log("SDL_Init failed"); return []
    found, last, stable = [], -1, 0
    for _ in range(30):                   # wireless pads can take a moment to be enumerated
        S.SDL_PumpEvents()
        n = ctypes.c_int(); ids = S.SDL_GetGamepads(ctypes.byref(n))
        found = []
        for i in range(n.value):
            b = ctypes.create_string_buffer(40); S.SDL_GUIDToString(S.SDL_GetJoystickGUIDForID(ids[i]), b, 40)
            found.append(((S.SDL_GetGamepadNameForID(ids[i]) or b"Gamepad").decode("utf-8", "replace"), b.value.decode()))
        S.SDL_free(ids)
        stable = stable + 1 if len(found) == last else 0
        last = len(found)
        if found and stable >= 3:
            break
        time.sleep(0.03)
    S.SDL_Quit()
    return found


def sub_line(path, pattern, new):
    """Replace the first line matching pattern; True if the file changed."""
    if not os.path.isfile(path):
        return False
    raw = open(path, "rb").read()
    t = raw.decode("utf-8-sig")
    t2 = re.sub(pattern, lambda m: new, t, count=1, flags=re.M)
    if t2 == t:
        return False
    open(path, "wb").write(t2.encode("utf-8"))
    return True


def main():
    found = pads()
    if not found:
        log("no controller connected - configs left as they are"); return
    name, nth = found[0][0], 1            # the first controller is always #1 of its name
    changed = []
    # RPCS3 player 1: SDL handler, device "<name> <n>"
    rp = RPCS3_PAD
    if sub_line(rp, r"^(  Handler: ).*$", "  Handler: SDL") | sub_line(rp, r"^(  Device: ).*$", f"  Device: {name} {nth}"):
        changed.append("RPCS3")
    # Dolphin GameCube pad 1 + hotkeys: SDL/<n-1>/<name>
    for f in ("GCPadNew.ini", "Hotkeys.ini"):
        if sub_line(os.path.join(DOLPHIN, f), r"^Device = .*$", f"Device = SDL/{nth - 1}/{name}"):
            changed.append("Dolphin " + f)
    log(f"controller: {name} ({len(found)} connected) - " + (", ".join(changed) + " updated" if changed else "already set"))


try:
    main()
except Exception as e:      # never stand in the way of the game starting
    log(f"error: {e!r}")
if run:
    sys.exit(subprocess.call(run))
