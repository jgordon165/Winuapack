-- Winuapack: runs a Windows Entertainment Pack game on the recompiler, or
-- the launcher that lists them.
--
-- Options:
--   --program <name>    run one game (--program SKI). Without it, the game this
--                       executable is named after (SkiFree.exe), or from
--                       winuapack.exe, the launcher
--   --data <folder>     the games' files (default: "data" beside the program,
--                       or the path= in winuapack.ini, beside the program or
--                       in the folder above it)
--   --config <file>     another winuapack.ini
--   --home <folder>     where the emulated C:\WINDOWS lives (ENTPACK.INI: the
--                       scores and settings). Default: the app data folder.
--   --fresh             start from an empty home (tests)
--   --screen WxH        the size of the Windows desktop (default 640x480)
--   --fullscreen        start full screen (F11 or Alt+Enter switches)
--   --trace             log every Windows call and its caller
--   --test <file.lua>   run a test script instead
--   --exit-after <ms>   quit after that long (tests)
--   --dump <folder>     write each recompiled block's Lua source there

local opts = {}
do
    local a = host.args
    local i = 1
    while i <= #a do
        local k = a[i]
        if k:sub(1, 2) == "--" then
            local name = k:sub(3)
            local v = a[i + 1]
            if v and v:sub(1, 2) ~= "--" and name ~= "headless" and name ~= "fresh" and name ~= "desktop" and name ~= "no-logo" and name ~= "fullscreen" then
                opts[name] = v
                i = i + 1
            else
                opts[name] = true
            end
        end
        i = i + 1
    end
end
OPTS = opts

if opts.test then
    local chunk = assert(loadfile(opts.test))
    return chunk(opts)
end

local boot = require("boot")
return boot.run(opts)
