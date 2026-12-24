-- A stand-in for SkiFree, for tools/test_pointer.py: a 480x480 window on the
-- 640x480 desktop whose program polls for messages and draws a frame whenever
-- none is waiting. Every 50 ms it writes the last mouse position it was sent
-- (in the desktop's coordinates), and so far its clicks, its frames, the moves it
-- heard of and how often the window showed something new.
local opts = ...
opts.test = nil
opts.desktop = true
local out = assert(io.open(os.getenv("POINTER_LOG"), "w"))
host.window(640, 480, "Pointer test")
local home = os.getenv("POINTER_HOME")
host.mkdir(home)
local win16 = require("win16")
local launcher = require("launcher")
local user = require("win16.user")

local function DEFPROC(...) return require("win16.api").byName["USER.DEFWINDOWPROC"].fn(...) end

function launcher.run()
    local mx, my, clicks, frames, moves = -1, -1, 0, 0, 0
    local w
    local function proc(h, m, wp, lp)
        if m == 0x200 then
            local function s16(v) return v >= 0x8000 and v - 0x10000 or v end
            local cx, cy = user.clientOrigin(w)
            mx, my, moves = s16(lp & 0xFFFF) + cx, s16(lp >> 16 & 0xFFFF) + cy, moves + 1
            return 0
        elseif m == 0x201 or m == 0x203 then clicks = clicks + 1; return 0 end
        if m == 0x0F then local v = user.W(h); v.upd = nil; v.erase = false; return 0 end
        return DEFPROC(h, m, wp, lp)
    end
    user.registerClass({name = "Pointer", style = 8, proc = user.luaProc("POINTERPROC", proc), clsExtra = 0,
        wndExtra = 0, inst = 0, icon = 0, cursor = 0, brush = 0})
    w = user.create("Pointer", "Pointer", 0x00CF0000, 80, 0, 480, 480, nil, 0, 0, 0, 0)
    user.showWindow(w, 1)
    local shows, present = 0, host.present
    host.present = function() shows = shows + 1; return present() end
    local due = 0
    while true do
        if user.nextMessage(0, 0, 0, false, false) then
            local m = user.nextMessage(0, 0, 0, true, true)
            if m.msg == 0x12 then return end
            user.translateAndDispatch(m)
        else
            frames = frames + 1
            -- drawn without asking the window layer, as SkiFree does with a
            -- DC it keeps: the change has to be noticed all the same
            fb.clip(nil)
            fb.patblt(0, 100 + frames % 400, 50, 8, 8, 0x5A, 0xFFFFFF)
        end
        if host.ticks() >= due then
            due = host.ticks() + 50
            out:write(string.format("%d %d %d %d %d %d\n", mx, my, clicks, frames, moves, shows))
            out:flush()
        end
    end
end

opts.follow = true
win16.init({data = home, home = home, screenW = 640, screenH = 480, opts = opts, name = "Pointer test"})
return win16.run()
