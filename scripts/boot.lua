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

-- ---- the configuration ------------------------------------------------------------
-- winuapack.ini, beside the program or in the folder above it, is shared by
-- every game of the package. It says where the original files are, and which
-- of them each executable plays:
--
--   [data]
--   path=WinGames
--   [games]
--   SkiFree=SKI.EXE
--
-- A relative path= starts from the folder winuapack.ini is in; a game's file
-- starts from path=. Either can be a full path instead. An executable finds
-- its line by its own name (SkiFree.exe), or else its folder's.

boot.CONFIG = "winuapack.ini"

local function iniValue(text, section, key)
    local sec
    for line in (text:gsub("^\239\187\191", "") .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local s = line:match("^%s*%[%s*(.-)%s*%]")
        if s then sec = s:lower()
        elseif sec == section and not line:match("^%s*[;#]") then
            local k, v = line:match("^%s*([^=]-)%s*=%s*(.-)%s*$")
            if k and k:lower() == key then
                v = v:match('^"(.*)"$') or v
                return v ~= "" and v or nil
            end
        end
    end
end
boot.iniValue = iniValue

local function parentOf(dir) return dir:match("^(.*)[\\/][^\\/]+$") end

-- A path from the configuration as a full one; relative ones start at dir.
function boot.resolvePath(path, dir)
    if not isWindows then path = path:gsub("\\", "/") end
    local absolute = path:match("^[\\/]") or path:match("^%a:[\\/]")
    if not absolute then
        path = path:gsub("^%.[\\/]+", "")
        while path:match("^%.%.[\\/]") or path == ".." do   -- so messages show a plain path
            local up = parentOf(dir)
            if not up or up == "" then break end
            dir, path = up, path:sub(4)
        end
        path = (path == "" or path == ".") and dir or dir .. sep .. path
    end
    if #path > 3 then path = path:gsub("[\\/]+$", "") end
    return path
end

-- The configuration in force: {file=, data= (full path)}, or nil.
function boot.readConfig(opt)
    local file, dir
    if type(opt) == "string" then
        file, dir = opt, parentOf(opt) or "."
    else
        local base = host.base_path():gsub("[\\/]+$", "")
        for _, d in ipairs({base, parentOf(base) or base}) do
            if host.stat(d .. sep .. boot.CONFIG) then file, dir = d .. sep .. boot.CONFIG, d; break end
        end
    end
    local text = file and host.read(file)
    if not text then return nil end
    local path = iniValue(text, "data", "path")
    return {file = file, dir = dir, text = text, data = path and boot.resolvePath(path, dir)}
end

-- A game's original file, from its line in the configuration: its folder and name.
local function gameFile(value, dataDir)
    if not value:find("[\\/]") then return dataDir, value:upper() end
    local file = boot.resolvePath(value, dataDir)
    return parentOf(file), file:match("([^\\/]+)$"):upper()
end

-- Gives the package's shortcuts the original games' icons.
local function dressShortcuts(cfg, data, home)
    local list, sec = {}, nil
    for line in cfg.text:gmatch("[^\r\n]+") do
        sec = line:match("^%s*%[%s*(.-)%s*%]") or sec
        local name, value = line:match("^%s*([^=;#%[]-)%s*=%s*(.-)%s*$")
        if name and sec and sec:lower() == "games" and value ~= "" and not name:find("[\\/:]") then
            local title
            for _, g in ipairs(require("games")) do if g.exe == value:upper() then title = g.name end end
            list[#list + 1] = {name = name, title = title, bytes = function()
                local dir, file = gameFile(value:match('^"(.*)"$') or value, data)
                return dir and boot.dataFile(dir, file)
            end}
        end
    end
    local n = require("shortcuts").update(list, cfg.dir, home, sep)
    if n > 0 then host.log("shortcuts: " .. n .. " given their game's icon") end
end

-- The game this executable is, from its own name (or its folder's, when it
-- has been renamed): the original program's file from the configuration's
-- [games], or from the built-in list. nil for winuapack.exe itself.
function boot.ownGame(cfg)
    local exe = host.exe():gsub("\\", "/")
    local stem = (exe:match("([^/]+)$") or ""):gsub("%.[Ee][Xx][Ee]$", "")
    if stem:lower() == "winuapack" then return nil end
    local function plain(s) return (s:lower():gsub("[^%w]", "")) end
    for _, name in ipairs({stem, exe:match("([^/]+)/[^/]+$") or ""}) do
        local v = cfg and iniValue(cfg.text, "games", name:lower())
        if v then return v end
        for _, g in ipairs(require("games")) do
            if plain(g.name) == plain(name) or plain(g.exe:gsub("%.EXE$", "")) == plain(name) then return g.exe end
        end
    end
end

-- The folder with the games: --data, else the configuration's, else "data"
-- beside the program. Returns it (nil when there are none), the folder
-- looked in, and the configuration file that named it.
function boot.findData(opt, cfg)
    if type(opt) == "string" then return hasGames(opt), opt end
    if cfg and cfg.data then return hasGames(cfg.data), cfg.data, cfg.file end
    local base = host.base_path()
    return hasGames(base .. "data") or hasGames(base:sub(1, -2)), base .. "data"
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

    local cfg = boot.readConfig(opts.config)
    if type(opts.program) ~= "string" then opts.program = boot.ownGame(cfg) end
    local data, looked, config = boot.findData(opts.data, cfg)
    local shared = data
    -- a game's line can lead to a folder of its own (SkiFree=Ski\SKI.EXE)
    if type(opts.program) == "string" and opts.program:find("[\\/]") then
        local file = boot.resolvePath(opts.program, looked)
        looked = parentOf(file) or looked
        data = findCi(looked, file:match("([^\\/]+)$"):upper()) and looked or nil
        opts.program = file:match("([^\\/]+)$")
    end
    if not data then
        local msg = "No games were found in\n" .. looked .. "\n\n" ..
            "Put your Windows Entertainment Pack files (SKI.EXE, CARDS.DLL, ...) there" ..
            (config and ",\nor change path= in\n" .. config or ", or start\nthis program with --data <folder>.")
        if opts["exit-after"] then host.log(msg); return 0 end
        return stop(msg)
    end

    local program, name = opts.program, nil
    if type(program) == "string" then
        program = program:upper()
        if not program:find("%.") then program = program .. ".EXE" end
        for _, g in ipairs(require("games")) do if g.exe == program then name = g.name; opts.follow = g.follow end end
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

    if cfg and shared then
        local ok, err = pcall(dressShortcuts, cfg, shared, home)
        if not ok then host.log("shortcuts: " .. tostring(err)) end   -- never in a game's way
    end

    local win16 = require("win16")
    local ok, err = pcall(win16.init, {data = data, home = home, screenW = sw, screenH = sh, opts = opts,
        program = program, name = name or TITLE})
    if not ok then return stop((name or TITLE) .. ": " .. tostring(err)) end
    return win16.run()
end

return boot
