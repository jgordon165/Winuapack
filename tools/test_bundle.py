"""Checks a bundle made by make_bundle.py: every game's executable starts,
knows which game it is, and finds the original files through the
winuapack.ini at the root, given a relative path or a full one.

usage: test_bundle.py stage/Winuapack [--games <folder with the originals>]

Without --games (CI has none) the folders hold a stand-in file, and what is
checked is that each program looked for its own game in the right place.
"""
import argparse
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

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


with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t).resolve()
    root = t / "some folder" / "Winuapack"
    shutil.copytree(a.bundle, root)
    elsewhere = t / "elsewhere" / "My Games"
    elsewhere.mkdir(parents=True)
    ini = root / "winuapack.ini"
    text = ini.read_text()
    exes = {}
    for g in sorted(root.glob("*/game.ini")):
        exe = [f for f in g.parent.iterdir() if f.stem == g.parent.name]
        exes[exe[0]] = re.search(r"program=(\S+)", g.read_text())[1]
    launcher = [f for f in root.iterdir() if f.stem == "Winuapack"][0]

    cases = [("shipped default", "WinGames", root / "WinGames"),
             ("relative, backslashes", "..\\..\\elsewhere\\My Games", elsewhere),
             ("full path", str(elsewhere), elsewhere),
             ("full path, quoted", f'"{elsewhere}"', elsewhere)]
    for i, (label, value, folder) in enumerate(cases):
        ini.write_text(re.sub(r"(?m)^path=.*$", lambda _: "path=" + value, text))
        # with nothing there, the message names the folder and the file to change
        code, log = run(launcher, t / "home")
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
print("bundle: " + ("all passed" if not fails else f"{fails} FAILED"), f"({len(exes)} games)")
sys.exit(1 if fails or not exes else 0)
