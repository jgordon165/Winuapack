# Winuapack

**The Windows Entertainment Pack games on Lua, running as modern applications.**
Each original 16-bit program (`SKI.EXE`, `CHIPS.EXE`, ...) is *dynamically
recompiled*: its x86 code is translated to Lua one basic block at a time as
it runs, and its calls into Windows are served by a Win16 layer written in
Lua over a small C++ (SDL2) host. Nothing is re-implemented game by game:
the rules, the computer players, the drawing and the high scores are the
originals' own code.

A sister project of [Progman31lua](https://github.com/jgordon165/Progman31lua),
whose recompiler and Win16 layer this grew from,
[Tetrispack](https://github.com/jgordon165/Tetrispack) and
[Solitairepack](https://github.com/jgordon165/Solitairepack).

**No game files are included.** The programs, their DLLs and their sounds are
read at runtime from your own copy. They're git-ignored, and release packages
are checked for them.

## Play

Put your files (the `.EXE`s together with `CARDS.DLL`, `WEPUTIL.DLL`,
`WEP4UTIL.DLL`, `ABOUTWEP.DLL`, `ABOUTTET.DLL`, `CHIPS.DAT`, the `.WAV`s and
`.MID`s) in the `data` folder beside the program and start it. The launcher
shows the games it finds, with their own icons; double-click one, and it opens
in a window of its own.

| Game | From | |
|---|---|---|
| Golf, Taipei, Tetris | Pack 1 | |
| Pipe Dream, Tut's Tomb | Pack 2 | |
| LifeGenesis, SkiFree, TetraVex, TriPeaks | Pack 3 | |
| Chess, Chip's Challenge, Dr. Black Jack, JezzBall | Pack 4 | sound; Chip's music |
| Pool, ScrabOut, Video Poker | shareware | |
| Ancient Yacht (`YT.EXE`) | shareware | a 32-bit Windows 95 program: not recompiled; the launcher starts it as it is, on Windows |

Add a game: one line in `scripts/games.lua`.

## The all-games package

The **release-games** pipeline builds one zip with a folder and an executable
for each game (Actions > release-games > the latest run > Artifacts):

```
Winuapack\
  winuapack.ini          where the original files are, for every game
  Winuapack.exe          the launcher: all the games in one window
  WinGames\              your original files go here
  engine\                what the games share
  Golf\Golf.exe
  SkiFree\SkiFree.exe
  ...
```

`winuapack.ini` is the one place to set the path, relative to the file's own
folder or in full:

```ini
[data]
path=WinGames
; path=..\My Old Games
; path=D:\Games\WinGames
```

Each game looks for `winuapack.ini` beside itself, then in the folder above.
`--config <file>` names another one, and `--data <folder>` overrides it.
`game.ini` in a game's folder says which program it runs. To build the package
yourself:

```
python tools/make_bundle.py --exe build/Release/winuapack.exe --out stage/Winuapack --zip dist/Winuapack.zip
python tools/test_bundle.py stage/Winuapack --games <your files>
```

| Option | |
|---|---|
| `--program <name>` | run one game (`--program SKI`); use it in shortcuts |
| `--data <folder>` | your game files (instead of `winuapack.ini`'s) |
| `--config <file>` | another `winuapack.ini` |
| `--home <folder>` | where scores and settings go (the emulated `C:\WINDOWS`, with `ENTPACK.INI`); default: your app data folder |
| `--screen WxH` | the size of the Windows desktop shown (default 640x480) |
| `--scale N` | enlarge it |
| `--fullscreen` | start full screen (F11 or Alt+Enter switches) |
| `--trace` | log every Windows call the game makes, and from where |

**Your Windows 3.1 files are optional.** Without them the window frames are
drawn by the port and the text uses free X11 bitmap fonts. Put `VGA.DRV`,
`VGASYS.FON`, `SSERIFE.FON`, `VGAFIX.FON` and `USER.EXE` (or the setup disks'
`.DR_`, `.FO_`, `.EX_`) in `data` or `data/windows` for the originals.

## Not there yet

- Windows Help (`F1`, `.HLP` files) and printing.
- 256-colour palettes: the display is VGA's sixteen colours.
- Xbox 360 and other consoles.

## Build

Requires CMake 3.20+ and a C++20 compiler. SDL2 and Lua 5.4 are downloaded
and built automatically.

```
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
ctest --test-dir build -C Release
```

Set the environment variable `WINUAPACK_DATA` to your game folder when
configuring, and the tests also play every game headless: it has to open,
draw, take input and close.

How it works: [docs/architecture.md](docs/architecture.md).
