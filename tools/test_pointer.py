#!/usr/bin/env python3
"""Moves the real pointer over a real window (Windows, or X11 with xdotool
and xwininfo)
and checks that a program which polls for messages, as SkiFree does, hears
where it is and keeps drawing.

    python3 tools/test_pointer.py build/Release/winuapack.exe

Mouse input Windows marks as coming from touch is tried too: remote desktops
and tablets send it, and SDL reports no mouse events for it.
"""
import ctypes, os, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
WINDOWS = os.name == "nt"
TOUCH = 0xFF515780

if WINDOWS:
    from ctypes import wintypes
    u = ctypes.windll.user32

    class MOUSEINPUT(ctypes.Structure):
        _fields_ = [("dx", wintypes.LONG), ("dy", wintypes.LONG), ("data", wintypes.DWORD), ("flags", wintypes.DWORD),
                    ("time", wintypes.DWORD), ("extra", ctypes.c_size_t)]

    class INPUT(ctypes.Structure):
        _fields_ = [("type", wintypes.DWORD), ("mi", MOUSEINPUT)]

    def send(flags, x=0, y=0, extra=0):
        i = INPUT(0, MOUSEINPUT(x, y, 0, flags, 0, extra))
        assert u.SendInput(1, ctypes.byref(i), ctypes.sizeof(i)) == 1, "SendInput failed"

    def move(x, y, extra=0):
        w, h = u.GetSystemMetrics(0), u.GetSystemMetrics(1)
        send(0x8001, (x * 65536 + 32768) // w, (y * 65536 + 32768) // h, extra)

    def click(extra=0):
        send(2, extra=extra)
        time.sleep(0.03)
        send(4, extra=extra)

    def client_rect():
        h = u.FindWindowW(None, "Pointer test")
        if not h: return None
        r, p = wintypes.RECT(), wintypes.POINT(0, 0)
        u.GetClientRect(h, ctypes.byref(r))
        u.ClientToScreen(h, ctypes.byref(p))
        return p.x, p.y, r.right, r.bottom

    def state():
        h = u.FindWindowW(None, "Pointer test")
        p = wintypes.POINT()
        u.GetCursorPos(ctypes.byref(p))
        return f"foreground {u.GetForegroundWindow() == h}, pointer {p.x},{p.y}"
else:
    def xdo(*a): return subprocess.run(["xdotool", *map(str, a)], capture_output=True, text=True).stdout
    # xdotool's own mousemove warps the pointer, which no mouse does
    x11, xtst = ctypes.CDLL("libX11.so.6"), ctypes.CDLL("libXtst.so.6")
    x11.XOpenDisplay.restype = ctypes.c_void_p
    display = ctypes.c_void_p(x11.XOpenDisplay(None))
    def move(x, y, extra=0):
        xtst.XTestFakeMotionEvent(display, -1, x, y, ctypes.c_ulong(0))
        x11.XFlush(display)
    def click(extra=0): xdo("click", 1)
    def state(): return ""
    def client_rect():
        w = xdo("search", "--onlyvisible", "--name", "Pointer test").split()
        if not w: return None
        info = subprocess.run(["xwininfo", "-id", w[-1]], capture_output=True, text=True).stdout
        g = {k.strip(): v.strip() for k, _, v in (l.partition(":") for l in info.splitlines())}
        return (int(g["Absolute upper-left X"]), int(g["Absolute upper-left Y"]), int(g["Width"]), int(g["Height"]))


def main():
    exe, bad = os.path.abspath(sys.argv[1]), []
    tmp = tempfile.mkdtemp()
    log = os.path.join(tmp, "log.txt")
    env = dict(os.environ, POINTER_LOG=log, POINTER_HOME=os.path.join(tmp, "home"), SDL_AUDIODRIVER="dummy")
    env.pop("SDL_VIDEODRIVER", None)
    p = subprocess.Popen([exe, "--test", os.path.join(HERE, "..", "tests", "lua", "pointer_window.lua")], env=env)

    def last():
        with open(log) as f: lines = f.read().split("\n")
        return [int(v) for v in lines[-2].split()]

    def check(what, ok, more=""):
        print(("ok   " if ok else "FAIL ") + what + " " + str(more), flush=True)
        if not ok: bad.append(what)

    try:
        end = time.time() + 20
        while not (client_rect() and os.path.exists(log) and os.path.getsize(log)):
            if time.time() > end or p.poll() is not None: sys.exit("the test window didn't open")
            time.sleep(0.2)
        time.sleep(1)
        X, Y, W, H = client_rect()
        print("window", X, Y, W, H, state(), flush=True)
        at = lambda x, y: (X + x * W // 640, Y + y * H // 480)
        # a click inside gives it the focus, whatever the machine had open
        move(*at(320, 300)); time.sleep(0.2); click(); time.sleep(0.3)
        for how, extra in (("", 0), (" (marked as touch)", TOUCH)):
            if extra and not WINDOWS: continue
            for x, y, where in ((150, 200, "in the window"), (500, 300, "in the window"), (30, 250, "beside its window"),
                                (320, 420, "in the window"), (-60, 200, "outside the program"), (200, 100, "back in the window")):
                move(*at(x, y), extra)
                time.sleep(0.3)
                s = last()
                check(f"hears of the pointer {where}{how}", abs(s[0] - x) <= 1 and abs(s[1] - y) <= 1, f"{x},{y} -> {s} {state()}")
            n = last()[2]
            click(extra); time.sleep(0.3)
            check(f"a click arrives once{how}", last()[2] == n + 1, last())
            f0, m0, s0, t0, i = *last()[3:6], time.time(), 0
            while time.time() - t0 < 2:
                i += 1
                move(*at(200 + i % 200, 300 + i % 7), extra)
                time.sleep(0.001)
            f1, m1, s1 = last()[3:6]
            check(f"keeps drawing while it moves{how}", f1 - f0 >= 60, f"{i} moves sent, {m1 - m0} heard, {f1 - f0} frames in 2 s")
            check(f"shows what it draws{how}", s1 - s0 >= 30, f"{s1 - s0} times")
            check(f"hears of it while it moves{how}", m1 - m0 >= 40)
    finally:
        p.kill()
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
