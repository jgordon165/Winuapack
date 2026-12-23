-- Stand-ins for the Windows 3.1 files this layer would take its looks from,
-- so the games run without them: free X11 bitmap fonts (scripts/fonts) for
-- System, MS Sans Serif and Fixedsys, and window-frame pictures drawn here.
-- With your own VGA.DRV, VGASYS.FON, ... in the data folder, those are used.

local builtin = {}

local K, W, G, S = 0x000000, 0xFFFFFF, 0xC0C0C0, 0x808080

function builtin.fonts()
    local out = {}
    for _, n in ipairs({"system", "sans8", "sans10", "sans12", "sans14", "sans18", "sans24", "fixedsys"}) do
        local d = SCRIPTS and host.read(SCRIPTS .. "/fonts/" .. n .. ".fnt") or host.builtin("fonts/" .. n .. ".fnt")
        if d then out[#out + 1] = d end
    end
    return out
end

local function fill(s, x, y, w, h, c) fb.patblt(s, x, y, w, h, 0xF0, c) end

local function new(w, h, bg)
    local s = fb.new(w, h, false)
    fb.clip(nil)
    fill(s, 0, 0, w, h, bg)
    return {surface = s, w = w, h = h}
end

-- a button face with a raised (or pressed) edge
local function face(w, h, pressed)
    local b = new(w, h, G)
    if pressed then
        fill(b.surface, 0, 0, w, 1, S); fill(b.surface, 0, 0, 1, h, S)
    else
        fill(b.surface, 0, 0, w, 1, W); fill(b.surface, 0, 0, 1, h, W)
        fill(b.surface, 0, h - 1, w, 1, S); fill(b.surface, w - 1, 0, 1, h, S)
        fill(b.surface, 1, h - 2, w - 2, 1, S); fill(b.surface, w - 2, 1, 1, h - 2, S)
    end
    return b
end

-- a triangle pointing up, down, left or right, n rows deep, centred on cx, cy
local function tri(s, cx, cy, dir, n, c)
    for i = 0, n - 1 do
        local half = i
        if dir == "up" then fill(s, cx - half, cy - n // 2 + i, 2 * half + 1, 1, c)
        elseif dir == "down" then fill(s, cx - half, cy + n // 2 - i, 2 * half + 1, 1, c)
        elseif dir == "left" then fill(s, cx - n // 2 + i, cy - half, 1, 2 * half + 1, c)
        else fill(s, cx + n // 2 - i, cy - half, 1, 2 * half + 1, c) end
    end
end

local function sysbox(s, x, w, h, bar)
    local cy = h // 2 - 1
    fill(s, x + (w - bar) // 2 + 1, cy, bar, 3, S)
    fill(s, x + (w - bar) // 2 - 1, cy - 1, bar, 3, K)
    fill(s, x + (w - bar) // 2, cy, bar - 2, 1, W)
end

local make = {}
make[32754] = function()                       -- the system-menu boxes: window, document
    local b = new(36, 18, G)
    sysbox(b.surface, 0, 18, 18, 13)
    sysbox(b.surface, 18, 18, 18, 7)
    return b
end
local function caption(dirs, pressed)
    local b = face(18, 18, pressed)
    local o = pressed and 1 or 0
    if #dirs == 2 then
        tri(b.surface, 8 + o, 5 + o, "up", 4, K); tri(b.surface, 8 + o, 11 + o, "down", 4, K)
    else tri(b.surface, 8 + o, 8 + o, dirs[1], 4, K) end
    return b
end
make[32749] = function() return caption({"down"}) end
make[32746] = function() return caption({"down"}, true) end
make[32748] = function() return caption({"up"}) end
make[32745] = function() return caption({"up"}, true) end
make[32747] = function() return caption({"up", "down"}) end
make[32744] = function() return caption({"up", "down"}, true) end
local function arrow(dir, pressed)
    local b = new(17, 17, K)
    fill(b.surface, 1, 1, 15, 15, G)
    if pressed then
        fill(b.surface, 1, 1, 15, 1, S); fill(b.surface, 1, 1, 1, 15, S)
    else
        fill(b.surface, 1, 1, 14, 1, W); fill(b.surface, 1, 1, 1, 14, W)
        fill(b.surface, 1, 15, 15, 1, S); fill(b.surface, 15, 1, 1, 15, S)
    end
    local o = pressed and 1 or 0
    tri(b.surface, 8 + o, 8 + o, dir, 4, K)
    return b
end
for i, d in ipairs({"up", "down", "right", "left"}) do
    make[32754 - i] = function() return arrow(d) end       -- 32753..32750
    make[32744 - i] = function() return arrow(d, true) end -- 32743..32740
end
make[32738] = function()                       -- the drop-down arrow
    local b = new(17, 17, G)
    tri(b.surface, 8, 7, "down", 4, K)
    fill(b.surface, 5, 11, 7, 1, K)
    return b
end
make[32739] = function() local b = new(7, 9, W); tri(b.surface, 4, 4, "right", 4, K); return b end
make[32760] = function()                       -- the menu check mark
    local b = new(13, 13, W)
    for i = 0, 2 do fill(b.surface, 2 + i, 6 + i, 1, 3, K) end
    for i = 0, 5 do fill(b.surface, 5 + i, 7 - i, 1, 3, K) end
    return b
end
-- check boxes, radio buttons and three-state boxes: off, on, pressed off, pressed on
make[32759] = function()
    local cw, ch = 14, 13
    local b = new(cw * 4, ch * 3, W)
    local s = b.surface
    for col = 0, 3 do
        local x, on, down = col * cw, col % 2 == 1, col >= 2
        for _, y in ipairs({0, ch * 2}) do
            local t = down and 2 or 1
            fill(s, x, y, 13, 13, K)
            fill(s, x + t, y + t, 13 - 2 * t, 13 - 2 * t, y > 0 and G or W)
            if on and y == 0 then
                for i = 1, 11 do fill(s, x + i, y + i, 1, 1, K); fill(s, x + 12 - i, y + i, 1, 1, K) end
            end
        end
        for yy = 0, 12 do
            for xx = 0, 12 do
                local d = ((xx - 6) ^ 2 + (yy - 6) ^ 2) ^ 0.5
                if d <= 6.3 and (d > (down and 4.4 or 5.4) or on and d < 3.3) then fill(s, x + xx, ch + yy, 1, 1, K) end
            end
        end
    end
    return b
end

function builtin.obm(id) return make[id] and make[id]() end

return builtin
