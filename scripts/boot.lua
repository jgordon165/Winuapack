-- Startup: finds the games, brings up the Win16 layer and runs one of them
-- on the recompiler, or the launcher that lists them all.

local boot = {}

local isWindows = host.platform() == "Windows"
local sep = isWindows and "\\" or "/"
local TITLE = "Entertainment Pack"

local function findCi(dir, name)
    local list = host.list(dir)
    if not list then return nil end
    for _, e in ipairs(list) do
        if e.name:upper() == name then return dir .. sep .. e.name, e end
    end
end

-- A folder with games in it: itself, or a folder inside it (as a zip of
-- them unpacks).
local function hasGames(dir)
    if not dir or not host.stat(dir) then return nil end
    local function direct(d)
        for _, g in ipairs(require("games")) do if findCi(d, g.exe) then return d end end
    end
    if direct(dir) then return dir end
    for _, e in ipairs(host.list(dir) or {}) do
        if e.dir and direct(dir .. sep .. e.name) then return dir .. sep .. e.name end
    end
end

function boot.findData(opt)
    if type(opt) == "string" then return hasGames(opt) end
    local base = host.base_path()
    return hasGames(base .. "data") or hasGames(base:sub(1, -2))
end

-- Reads a file from the data folder: as installed or compressed (X.EX_), or
-- from SYSTEM or a "windows" folder in it (your Windows 3.1 files, if any).
function boot.dataFile(dir, name)
    if not dir then return nil end
    name = name:upper()
    local short = name:sub(1, -2) .. "_"
    local function look(d) return d and (findCi(d, name) or findCi(d, short)) end
    local win = findCi(dir, "WINDOWS")
    local p = look(dir) or look(findCi(dir, "SYSTEM")) or look(win) or look(win and findCi(win, "SYSTEM"))
    return p and host.read(p, true) or nil
end

local function stop(msg)
    host.log(msg)
    if not host.headless then host.message_box(TITLE, msg) end
    return 1
end

function boot.screenScale(w, h, opts, full)
    local k = tonumber(opts.scale)
    if k and k > 0 then return k end
    if full then return math.max(1, math.min(w // 640, h // 480)) end
    return 1
end

function boot.run(opts)
    local sw, sh = 640, 480
    if type(opts.screen) == "string" then
        local w, h = opts.screen:match("^(%d+)x(%d+)$")
        if w then sw, sh = tonumber(w), tonumber(h) end
    end
    -- the games ran on a whole Windows desktop; it is what the window shows
    opts.desktop = true

    local data = boot.findData(opts.data)
    if not data then
        local msg = "No games were found" .. (type(opts.data) == "string" and " in " .. opts.data or "") .. ".\n\n" ..
            "Put your Windows Entertainment Pack files (SKI.EXE, CARDS.DLL, ...) in a folder\n" ..
            "named \"data\" beside this program, or start it with --data <folder>."
        if opts["exit-after"] then host.log(msg); return 0 end
        return stop(msg)
    end

    local program, name = opts.program, nil
    if type(program) == "string" then
        program = program:upper()
        if not program:find("%.") then program = program .. ".EXE" end
        for _, g in ipairs(require("games")) do if g.exe == program then name = g.name end end
        name = name or program
    end
    host.window(sw, sh, name or TITLE)

    local home = type(opts.home) == "string" and opts.home or host.pref_path():gsub("[\\/]$", "")
    host.mkdir(home)
    if opts.fresh then
        local w = findCi(home, "WINDOWS")
        for _, e in ipairs(w and host.list(w) or {}) do
            if not e.dir then host.remove(w .. sep .. e.name) end
        end
    end

    local win16 = require("win16")
    local ok, err = pcall(win16.init, {data = data, home = home, screenW = sw, screenH = sh, opts = opts,
        program = program, name = name or TITLE})
    if not ok then return stop((name or TITLE) .. ": " .. tostring(err)) end
    return win16.run()
end

return boot
