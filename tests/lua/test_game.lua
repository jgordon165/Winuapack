-- Plays one of the games for a few seconds (needs WINUAPACK_DATA): it
-- must open its window, draw something in it, take keys and clicks, open its
-- menu, and close by itself when asked.

local opts = ...
opts.test = nil
local name = opts.program
local failures = 0
local function check(what, ok)
    host.log((ok and "ok   " or "FAIL ") .. name .. ": " .. what)
    if not ok then failures = failures + 1 end
end
local function key(t, vk) return {at = t, ev = {"key", vk, 1, 0, 0}}, {at = t + 40, ev = {"key", vk, 0, 0, 0}} end

local seen = {}
local function main(user)
    for _, c in ipairs(user.desktop.children) do
        if c.visible and not c.owner and not c.destroyed then return c end
    end
end
-- What the window shows: a copy of the screen at each present. A program can
-- draw at any time, with a DC it keeps; it has to reach the window (SkiFree's
-- slope once didn't).
local shown
local present = host.present
host.present = function()
    local w, h = fb.size(0)
    shown = shown or fb.new(w, h)
    fb.bitblt(shown, 0, 0, w, h, 0, 0, 0, 0xCC, 0, 0, 0)
    return present()
end
local steps = {}
local function add(...) for _, s in ipairs({...}) do steps[#steps + 1] = s end end
add({at = 1200, fn = function(user) seen.window = main(user) ~= nil end})
add(key(1300, 0x0D))        -- the name, about or splash dialog some start with
add(key(1800, 0x71))        -- F2: a new game in most
add({at = 2500, ev = {"move", 300, 250}}, {at = 2550, ev = {"down", 300, 250, 1, 1}}, {at = 2600, ev = {"up", 300, 250, 1}})
add(key(2800, 0x25)); add(key(2900, 0x28))
add({at = 3500, fn = function(user)
    local w = main(user)
    if not w then return end
    local r, colors, n = user.clientRect(w), {}, 0
    for y = math.max(r[2], 0), math.min(r[4], 480) - 1, 3 do
        for x = math.max(r[1], 0), math.min(r[3], 640) - 1, 3 do
            local c = fb.pixel(0, x, y)
            if c and not colors[c] then colors[c] = true; n = n + 1 end
        end
    end
    seen.colors = n
end})
for i = 0, 9 do   -- one of these is right after a present, even in a game that never stops drawing
    add({at = 3510 + i * 17, fn = function()
        if not shown or seen.shown then return end
        local w, h = fb.size(0)
        for y = 0, h - 1, 2 do
            for x = 0, w - 1, 2 do if fb.pixel(0, x, y) ~= fb.pixel(shown, x, y) then return end end
        end
        seen.shown = true
    end})
end
for i = 0, 5 do add(key(3700 + i * 300, 0x1B)) end
add({at = 5600, fn = function(user) user.input[#user.input + 1] = {kind = "close"} end})
add(key(6000, 0x0D)); add(key(6300, 0x0D))   -- "really quit?": Yes is the default
for i = 0, 2 do   -- a dialog still in the way: closing again quits all the same
    add({at = 7000 + i * 200, fn = function(user) user.input[#user.input + 1] = {kind = "close"} end})
end
add({at = 9000, fn = function() seen.late = true end})
opts.script = steps
opts["exit-after"] = 9500

local rc = require("boot").run(opts)
check("opened a window", seen.window)
check("drew its picture (" .. tostring(seen.colors) .. " colours)", (seen.colors or 0) >= 3)
check("showed it in the window", seen.shown)
check("ran without an error", rc == 0)
check("closed when asked", not seen.late)
return failures == 0 and 0 or 1
