"""Builds the all-games package: a folder for each game with its executable,
the shared engine, and one winuapack.ini at the root that says where the
original game files are.

usage: make_bundle.py --exe build/Release/winuapack.exe --out stage/Winuapack [--zip dist/x.zip]

The games are scripts/games.lua's. 32-bit programs (win32 = true) aren't
recompiled, so they get no folder; the launcher still starts them.
"""
import argparse
import pathlib
import re
import shutil
import zipfile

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
    shutil.copytree(ROOT / "scripts", out / "engine/scripts")
    shutil.copy(ROOT / "NOTICE.txt", out / "engine/NOTICE.txt")
    crlf(ROOT / "bundle/winuapack.ini", out / "winuapack.ini")
    crlf(ROOT / "bundle/README.txt", out / "README.txt")
    crlf(ROOT / "bundle/WinGames.txt", out / "WinGames/README.txt")
    ext = a.exe.suffix
    shutil.copy2(a.exe, out / f"Winuapack{ext}")
    n = 0
    for exe, name, folder in games():
        d = out / folder
        d.mkdir()
        shutil.copy2(a.exe, d / f"{folder}{ext}")
        (d / "game.ini").write_bytes(f"; {name}\r\n[game]\r\nprogram={exe}\r\n".encode())
        n += 1
    if n == 0:
        raise SystemExit("no games in scripts/games.lua")

    # nothing of the originals may end up in a package
    ours = {(out / f"{p}{ext}") for p in ["Winuapack"]} | {out / f / f"{f}{ext}" for _, _, f in games()}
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
