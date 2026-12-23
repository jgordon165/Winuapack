# Architecture

```
SKI.EXE, CARDS.DLL, ... (NE, 16-bit)          scripts/recomp/
   │  ne.lua ─ segments, relocations, entries, resources, name tables
   │  loader.lua ─ selectors + linear memory, fixups; imports → THUNK:n
   ▼
CS:IP ──► x86.lua: decode a basic block ──► Lua source ──► load() ──► cache
              x87.lua: floating point
   │ far call THUNK:n
   ▼
scripts/win16/  KERNEL · USER · GDI · COMMDLG · SOUND · MMSYSTEM · WIN87EM
   │  callbacks (window and dialog procedures) re-enter the recompiler
   ▼
src/ (C++/SDL2): memory, GDI raster operations, fonts, window, input, audio
```

The recompiler, the loader and most of the Win16 layer are Progman31lua's.
DLLs that come with the games (`CARDS`, `WEPUTIL`, `WEP4UTIL`, `ABOUTWEP`,
`ABOUTTET`) are recompiled like the games themselves.

## What the games needed beyond Program Manager

| | |
|---|---|
| `recomp/x87.lua` | the 80x87. Tetris, Tut's Tomb, Chess, JezzBall, Pool, ScrabOut and Video Poker use it |
| `recomp/ne.lua` | Windows 3.0's `RT_NAMETABLE`: menus, bitmaps and Taipei's `LAYOUT` resources are named only there |
| `recomp/cpu.lua` | runs of selectors for blocks over 64 KB (JezzBall); segment registers follow a block that moves when it grows (Pool) |
| `win16/gamesapi.lua` | about 70 more functions: StretchBlt, DIBs, bitmap bits, cursors, palettes, Catch/Throw, ... |
| `win16/sound.lua`, `src/audio.cpp` | waves, the speaker's voices, MIDI through a small two-operator FM synthesizer |
| `win16/commdlg.lua` | File Open and Save As |
| `win16/builtin.lua` | window-frame pictures and fonts for when there are no Windows 3.1 files |
| `launcher.lua`, `games.lua` | the launcher and its list |

Behaviour that mattered:

- An overlapped window gets its first `WM_SIZE` when it is *shown*, not when
  it is created. ScrabOut makes its colours in between.
- Showing a window brings a `WM_MOUSEMOVE`. SkiFree's loop starts with
  `GetMessage`, and only then polls.
- A `CS_OWNDC` window's DC is kept for good (SkiFree gets its DC before the
  window shows), so DCs recompute their clipping when windows change.
- `WH_CALLWNDPROC` hooks run: the Foundation Classes attach windows with one
  (Pool).
- A black and white bitmap resource stays monochrome.

## Finding what a new program needs

`winuapack --headless --test tools/imports.lua --dir <folder>` lists each
program's imports that the Win16 layer lacks. `--trace` logs every call with
its caller's address.

## One file

`tools/embed.cmake` turns `scripts/` (the Lua and the fonts) into a C++ source
file, so the program is a single executable. `boot.lua` decides what it is:
`--program`, else its own name looked up in `winuapack.ini`'s `[games]`, else
the launcher.
