-- SkiFree and the mouse (needs WINUAPACK_DATA): the slope keeps moving under
-- a stream of mouse reports, and the skier turns to the pointer wherever it is.
local opts = ...
opts.test = nil
local cpu = require("recomp.cpu")
local failures = 0
local function check(what, ok)
    host.log((ok and "ok   " or "FAIL ") .. what)
    if not ok then failures = failures + 1 end
end

-- 34FBh draws a frame; the skier is the object at DS:0B8Eh, its pose at +0Eh
local frames, ds = 0, nil
cpu.blockTrace = function(_, ip, R) if ip == 0x34FB then frames = frames + 1; ds = R.dsb end end
local presents, present = 0, host.present
host.present = function() presents = presents + 1; return present() end
local function pose() return mem.rw(ds + mem.rw(ds + 0xB8E) + 0xE) end

local steps = {{at = 800, ev = {"key", 0x28, 1, 0, 0}}, {at = 840, ev = {"key", 0x28, 0, 0, 0}}}
local function add(s) steps[#steps + 1] = s end
-- poses: 3 left, 0 straight down, 6 right
for i, p in ipairs({{100, 300, 3, "in the window, left"}, {320, 460, 0, "in the window, below"}, {540, 260, 6, "in the window, right"},
                    {30, 300, 3, "left of the window"}, {625, 260, 6, "right of the window"}, {-200, 400, 3, "outside the program, left"},
                    {530, 40, 6, "over the score box"}}) do
    local at = 900 + i * 200
    add({at = at - 100, ev = {"move", 320, 460}})
    add({at = at, ev = {"move", p[1], p[2]}})
    add({at = at + 80, fn = function() check("turns to the pointer " .. p[4] .. " (" .. pose() .. ")", pose() == p[3]) end})
end
add({at = 2500, fn = function() frames, presents = 0, 0 end})
for i = 0, 999 do add({at = 2500 + i, ev = {"move", 250 + i % 140, 440}}) end
add({at = 3500, fn = function() check("keeps drawing while the mouse moves (" .. frames .. " frames in a second)", frames >= 40)
    check("and shows it (" .. presents .. " times)", presents >= 20) end})
opts.script = steps
opts["exit-after"] = 3700
local rc = require("boot").run(opts)
check("ran without an error", rc == 0)
return failures == 0 and 0 or 1
