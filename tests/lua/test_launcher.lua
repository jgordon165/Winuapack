-- The launcher lists the games it finds and starts the one double-clicked.
local opts = ...
opts.test = nil
local launcher
opts.script = {
    {at = 500, fn = function() launcher = require("launcher") end},
    {at = 600, ev = {"move", 70, 60}}, {at = 610, ev = {"down", 70, 60, 1, 1}}, {at = 620, ev = {"up", 70, 60, 1}},
    {at = 700, ev = {"down", 70, 60, 1, 2}}, {at = 710, ev = {"up", 70, 60, 1}},
}
opts["exit-after"] = 1200
local rc = require("boot").run(opts)
local ok = rc == 0 and launcher and #launcher.items > 0 and launcher.last == launcher.items[1].exe
host.log((ok and "ok   " or "FAIL ") .. "launcher: " .. (launcher and #launcher.items or 0) .. " games, started " .. tostring(launcher and launcher.last))
return ok and 0 or 1
