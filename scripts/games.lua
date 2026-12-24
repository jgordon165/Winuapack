-- The games: what the launcher lists. Only programs found in your data
-- folder are shown. follow: steered by where the pointer is, so it hears of it
-- anywhere, not just over its own window. pack: which Entertainment Pack it came in (nil: not one).

return {
    {exe = "GOLF.EXE", name = "Golf", pack = 1},
    {exe = "TP.EXE", name = "Taipei", pack = 1},
    {exe = "TETRIS.EXE", name = "Tetris", pack = 1},
    {exe = "PIPE.EXE", name = "Pipe Dream", pack = 2},
    {exe = "TUTSTOMB.EXE", name = "Tut's Tomb", pack = 2},
    {exe = "LIFEGEN.EXE", name = "LifeGenesis", pack = 3},
    {exe = "SKI.EXE", name = "SkiFree", pack = 3, follow = true},
    {exe = "TETRAVEX.EXE", name = "TetraVex", pack = 3},
    {exe = "TRIPEAKS.EXE", name = "TriPeaks", pack = 3},
    {exe = "BLAKJAK.EXE", name = "Dr. Black Jack", pack = 4},
    {exe = "CHESS.EXE", name = "Chess", pack = 4},
    {exe = "CHIPS.EXE", name = "Chip's Challenge", pack = 4},
    {exe = "JEZZBALL.EXE", name = "JezzBall", pack = 4},
    {exe = "POOL.EXE", name = "Pool"},
    {exe = "SCRABOUT.EXE", name = "ScrabOut"},
    {exe = "VD_POKER.EXE", name = "Video Poker"},
    {exe = "YT.EXE", name = "Ancient Yacht", win32 = true},
}
