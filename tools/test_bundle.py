"""Checks a bundle made by make_bundle.py: every game's executable starts,
knows which game it is, and finds the original files through the
winuapack.ini at the root, given a relative path or a full one.

usage: test_bundle.py stage/Winuapack [--games <folder with the originals>]

Without --games (CI has none) the folders hold a stand-in file, and what is
checked is that each program looked for its own game in the right place.
"""
import argparse
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time

ap = argparse.ArgumentParser()
ap.add_argument("bundle", type=pathlib.Path)
ap.add_argument("--games", type=pathlib.Path)
a = ap.parse_args()
fails = 0


def run(exe, home):
    r = subprocess.run([str(exe), "--headless", "--home", str(home), "--exit-after", "2500"],
                       capture_output=True, text=True, errors="replace", timeout=120)
    return r.returncode, r.stdout + r.stderr


def check(what, ok, log):
    global fails
    print(("ok   " if ok else "FAIL ") + what)
    if not ok:
        fails += 1
        print(log)


def processes():
    """{pid: path} of the running programs."""
    out = subprocess.run(["powershell", "-NoProfile", "-Command",
                          "Get-Process | Where-Object Path | ForEach-Object { \"$($_.Id)|$($_.Path)\" }"],
                         capture_output=True, text=True).stdout
    return {int(i): pathlib.Path(p) for i, _, p in (line.partition("|") for line in out.splitlines()) if i.isdigit()}


def shortcuts(exes, root):
    """Opens each shortcut as a double-click does. The package was just copied
    to a folder it wasn't made in, so a shortcut only works by its relative
    path. With no games there, each program waits in a message box."""
    for exe in exes:
        before = processes()
        try:
            os.startfile(exe.with_suffix(".lnk"))
            error = ""
        except OSError as e:
            error = str(e)
        started = {}
        for _ in range(10):
            time.sleep(0.3)
            now = processes()
            started = {i: p for i, p in now.items() if i not in before and p.suffix.lower() == ".exe" and
                       p.stem not in ("powershell", "conhost")}
            if any(os.path.samefile(p, exe) for p in started.values() if p.exists()):
                break
        ok = any(p.exists() and os.path.samefile(p, exe) for p in started.values())
        check(f"shortcut: {exe.parent.name}", ok, f"{error}\nstarted: {started}")
        for i, p in started.items():
            if root.name in p.parts:
                subprocess.run(["taskkill", "/F", "/PID", str(i)], capture_output=True)
        if not ok:
            break                       # they are all made the same way


def program_with_icon():
    """A 16-bit Windows program that is nothing but an icon (32x32, 16
    colours, a red square), as the original games aren't available to CI."""
    dib = struct.pack("<IiiHHIIiiII", 40, 32, 64, 1, 4, 0, 640, 0, 0, 0, 0)
    dib += b"".join(struct.pack("<I", 0xFF0000 if i == 1 else 0) for i in range(16)) + b"\x11" * 512 + bytes(128)
    group = struct.pack("<HHHBBBBHHIH", 0, 1, 1, 32, 32, 16, 0, 1, 4, len(dib), 1)
    res = struct.pack("<H", 4)
    first, second = 0x200, 0x200 + (len(dib) + 15) // 16 * 16
    res += struct.pack("<HHI", 0x8003, 1, 0) + struct.pack("<HHHHI", first >> 4, (len(dib) + 15) >> 4, 0, 0x8001, 0)
    res += struct.pack("<HHI", 0x800E, 1, 0) + struct.pack("<HHHHI", second >> 4, (len(group) + 15) >> 4, 0, 0x8001, 0)
    res += struct.pack("<HB", 0, 0)
    at, names = 0x40, 0x40 + len(res)
    resident = b"\x04ICON\0\0\0"
    end = names + len(resident)
    ne = struct.pack("<2sBBHHIHHHHIIHHHHHHHHIHHHBBHHHH", b"NE", 5, 1, end, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                     at, at, names, end, end, 0, 0, 4, 0, 2, 0, 0, 0, 0, 0x30A)
    mz = b"MZ" + bytes(0x3A) + struct.pack("<I", 0x40)
    out = mz + ne + res + resident + bytes(4)
    out += bytes(first - len(out)) + dib
    return out + bytes(second - len(out)) + group


def icon_of(lnk):
    """What Windows itself reads from a shortcut: (target, icon file, icon size)."""
    ps = ("$s = (New-Object -ComObject WScript.Shell).CreateShortcut($env:LNK); $f = $s.IconLocation -replace ',\\d+$',''; "
          "Add-Type -AssemblyName System.Drawing; $i = New-Object System.Drawing.Icon $f; "
          "\"$($s.TargetPath)|$f|$($i.Width)|$($i.ToBitmap().GetPixel(5, 5).Name)\"")
    r = subprocess.run(["powershell", "-NoProfile", "-Command", ps], capture_output=True, text=True,
                       env={**os.environ, "LNK": str(lnk)})
    return r.stdout.strip(), r.stderr


with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t).resolve()
    root = t / "some folder" / "Winuapack"
    shutil.copytree(a.bundle, root)
    elsewhere = t / "elsewhere" / "My Games"
    elsewhere.mkdir(parents=True)
    ini = root / "winuapack.ini"
    text = ini.read_text()
    programs = dict(re.findall(r"(?m)^([^;=\n]+)=(\S+\.EXE)\s*$", text))
    exes = {f: programs[f.parent.name] for f in sorted(root.glob("*/*")) if f.parent.name in programs and f.suffix != ".lnk"}
    check("each folder holds one executable and a shortcut, named after it",
          len(exes) == len(programs) and all(f.stem == f.parent.name and f.with_suffix(".lnk").exists() for f in exes),
          str(list(exes)))
    if sys.platform == "win32":
        shortcuts(exes, root)
    first = next(iter(exes))

    cases = [("shipped default", "WinGames", root / "WinGames"),
             ("relative, backslashes", "..\\..\\elsewhere\\My Games", elsewhere),
             ("full path", str(elsewhere), elsewhere),
             ("full path, quoted", f'"{elsewhere}"', elsewhere)]
    for i, (label, value, folder) in enumerate(cases):
        ini.write_text(re.sub(r"(?m)^path=.*$", lambda _: "path=" + value, text))
        # with nothing there, the message names the folder and the file to change
        code, log = run(first, t / "home")
        check(f"{label}: missing files are explained", str(folder) in log and str(ini) in log, log)
        if a.games:
            shutil.copytree(a.games, folder, dirs_exist_ok=True)
        else:
            (folder / "GOLF.EXE").write_bytes(b"not a program")
        # every game with the default, one with the others
        for exe, program in list(exes.items())[:None if i == 0 else 1]:
            code, log = run(exe, t / "home" / program)
            if a.games:
                ok = code == 0 and f"{program}:" in log and "segments" in log
            elif program == "GOLF.EXE":
                ok = "GOLF.EXE:" in log
            else:
                ok = f"{program} is not in {folder}" in log
            check(f"{label}: {exe.parent.name}", ok, log)
        shutil.rmtree(folder)
        folder.mkdir()
    # one start gives every shortcut its game's own icon
    ini.write_text(text)
    here = root / "WinGames"
    if a.games:
        shutil.copytree(a.games, here, dirs_exist_ok=True)
    else:
        for program in exes.values():
            (here / program).write_bytes(program_with_icon())
    _, log = run(first, t / "home")
    icons = {f: t / "home" / "icons" / f"{f.stem}.ico" for f in exes}
    check("every shortcut gets its game's icon",
          f"shortcuts: {len(exes)} given" in log and all(
              i.read_bytes()[:4] == b"\0\0\1\0" and str(i).encode("utf-16-le") in f.with_suffix(".lnk").read_bytes()
              for f, i in icons.items() if i.exists()) and all(i.exists() for i in icons.values()), log)
    _, log = run(first, t / "home")
    check("... once", "shortcuts:" not in log, log)
    if sys.platform == "win32":
        said, err = icon_of(first.with_suffix(".lnk"))
        check(f"Windows reads that icon ({said})", str(icons[first]).lower() in said.lower() and "|32|" in said, err)
        # used once, Windows fills in the full path; after a move, any game's
        # start mends that
        shortcuts([first], root)
        moved = root.with_name("Moved package")
        root.rename(moved)
        there = moved / first.relative_to(root)
        _, log = run(there, t / "home")
        # (the game opened by its shortcut had the usual home, not this one, so
        # the other shortcuts are due as well)
        old = there.with_suffix(".lnk").read_bytes()
        check("a moved package's shortcuts are mended", "given their game's icon" in log and
              not any(str(first).encode(e) in old for e in ("mbcs", "utf-16-le")), log)
        shortcuts([there], moved)
        moved.rename(root)
    shutil.rmtree(here, ignore_errors=True)
    here.mkdir()
    # which game it is comes from the ini, by the executable's name ...
    ini.write_text(re.sub(r"(?m)^Golf=.*$", "Golf=SKI.EXE", text))
    golf = next(f for f in exes if f.stem == "Golf")
    here = root / "WinGames"
    if a.games:
        shutil.copytree(a.games, here, dirs_exist_ok=True)
    else:
        (here / "GOLF.EXE").write_bytes(b"not a program")
    _, log = run(golf, t / "home")
    check("the ini decides which game an executable plays", "SKI.EXE" in log and "GOLF.EXE" not in log, log)
    # ... from a folder of its own ...
    (here / "Old").mkdir(exist_ok=True)
    src = a.games and next(f for f in a.games.iterdir() if f.name.upper() == "SKI.EXE")
    (here / "Old/SKI.EXE").write_bytes(src.read_bytes() if src else b"not a program")
    ini.write_text(re.sub(r"(?m)^Golf=.*$", lambda _: "Golf=Old\\SKI.EXE", text))
    _, log = run(golf, t / "home")
    check("a game's file in a folder under the path", "SKI.EXE:" in log, log)
    # ... or by the folder's name when the executable was renamed
    ini.write_text(text)
    other = golf.with_name("play" + golf.suffix)
    golf.rename(other)
    _, log = run(other, t / "home")
    check("a renamed executable goes by its folder", "GOLF.EXE:" in log, log)
print("bundle: " + ("all passed" if not fails else f"{fails} FAILED"), f"({len(exes)} games)")
sys.exit(1 if fails or not exes else 0)
