"""Builds the all-games package: a folder named after each game, holding the
Winuapack executable under the game's name, and one winuapack.ini at the root
that says where the original files are and which one each executable plays.

usage: make_bundle.py --exe build/Release/winuapack.exe --out stage/Winuapack [--zip dist/x.zip]

The games are scripts/games.lua's. 32-bit programs (win32 = true) aren't
recompiled, so they get no folder.
"""
import argparse
import pathlib
import re
import shutil
import zipfile

from shortcut import shortcut

ROOT = pathlib.Path(__file__).resolve().parent.parent


def games():
    text = (ROOT / "scripts/games.lua").read_text()
    for m in re.finditer(r'\{exe = "([^"]+)", name = "([^"]+)"([^}]*)\}', text):
        if "win32" not in m[3]:
            yield m[1], m[2], re.sub(r"[^A-Za-z0-9 -]", "", m[2])   # Tut's Tomb -> Tuts Tomb


def crlf(src, dst):
    dst.write_bytes(src.read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--exe", required=True, type=pathlib.Path)
    ap.add_argument("--out", required=True, type=pathlib.Path)
    ap.add_argument("--zip", type=pathlib.Path)
    a = ap.parse_args()

    out = a.out
    if out.exists():
        shutil.rmtree(out)
    (out / "WinGames").mkdir(parents=True)
    crlf(ROOT / "bundle/README.txt", out / "README.txt")
    crlf(ROOT / "NOTICE.txt", out / "NOTICE.txt")
    crlf(ROOT / "bundle/WinGames.txt", out / "WinGames/README.txt")
    ext = a.exe.suffix
    ini = (ROOT / "bundle/winuapack.ini").read_text()
    n = 0
    for exe, name, folder in games():
        (out / folder).mkdir()
        shutil.copy2(a.exe, out / folder / f"{folder}{ext}")
        # the first game started gives every shortcut its original icon, from
        # your own files (scripts/shortcuts.lua)
        (out / folder / f"{folder}.lnk").write_bytes(
            shortcut(f".\\{folder}{ext}", name))
        ini += f"{folder}={exe}\n"
        n += 1
    (out / "winuapack.ini").write_bytes(ini.replace("\n", "\r\n").encode())
    if n == 0:
        raise SystemExit("no games in scripts/games.lua")

    # nothing of the originals may end up in a package
    ours = {out / f / f"{f}{ext}" for _, _, f in games()}
    for f in out.rglob("*"):
        if f.suffix.lower() in {".exe", ".dll", ".wav", ".mid", ".dat", ".hlp", ".vbx", ".fon", ".drv"} and f not in ours:
            raise SystemExit(f"game content in the package: {f}")

    if a.zip:
        a.zip.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(a.zip, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            for f in sorted(out.rglob("*")):
                if f.is_file():
                    z.write(f, pathlib.Path(out.name) / f.relative_to(out))
        print(f"{a.zip}: {a.zip.stat().st_size // 1024} KB")
    print(f"{n} games in {out}")


main()
