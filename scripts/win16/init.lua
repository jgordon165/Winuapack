-- The Win16 layer: brings up the machine (thunks, scratch memory), the API
-- modules, the file system and the system resources, then loads the game
-- (or the launcher) and runs it.

local cpu = require("recomp.cpu")
local ne = require("recomp.ne")
local loader = require("recomp.loader")
local api = require("win16.api")

local win16 = {}

local state = {}
win16.state = state

-- The system modules whose resources the layer uses, from the Windows 3.1
-- files: icons and cursors (USER.EXE), the window-frame bitmaps (the VGA
-- display driver), and the fonts.
local function loadSystemModule(data, name)
    local boot = require("boot")
    local bytes = boot.dataFile(data, name)
    if not bytes then return nil end
    local m = ne.parse(bytes, name)
    return m
end

function win16.init(cfg)
    state.cfg = cfg
    cpu.THUNK_SEL = cpu.newsel(cpu.lalloc(16), 0xFFFF, true)
    api.initScratch()
    if cfg.opts.trace then api.trace = true end
    if type(cfg.opts.dump) == "string" then cpu.dump = cfg.opts.dump; host.mkdir(cfg.opts.dump) end

    require("win16.signatures")
    local dosfs = require("win16.dosfs")
    dosfs.init(cfg.home, cfg.data)
    require("win16.defaults").dataDir = cfg.data
    require("win16.defaults").install()

    local sys = {}
    sys.user = loadSystemModule(cfg.data, "USER.EXE")
    sys.display = loadSystemModule(cfg.data, "VGA.DRV")
    sys.sysfont = loadSystemModule(cfg.data, "VGASYS.FON")
    sys.sansfont = loadSystemModule(cfg.data, "SSERIFE.FON")
    sys.fixfont = loadSystemModule(cfg.data, "VGAFIX.FON")
    state.sys = sys

    local kernel = require("win16.kernel")
    local gdi = require("win16.gdi")
    gdi.init(cfg.screenW, cfg.screenH, sys)
    require("win16.gdidraw")
    kernel.addResourceModule("DISPLAY", sys.display)
    local user = require("win16.user")
    user.init(cfg, sys)
    require("win16.shell")
    require("win16.keyboard")
    require("win16.gamesapi")
    require("win16.commdlg")
    local sound = require("win16.sound")
    user.onIdle = sound.idle
    user.follow = cfg.opts.follow

    kernel.dataDir = cfg.data
    local boot, tasks = require("boot"), require("win16.tasks")
    if not cfg.program then
        local launcher = require("launcher")
        state.task, state.module = launcher.task()
        tasks.switch(state.task)
        tasks.add(state.task)
        state.task.co = coroutine.create(launcher.run)
        user.setTask(state.task, state.module)
        return
    end
    local program = cfg.program
    state.program = program
    local bytes = boot.dataFile(cfg.data, program)
    if not bytes then error(program .. " is not in " .. cfg.data, 0) end
    local mod, err = ne.parse(bytes, program)
    if not mod then error(program .. ": " .. err, 0) end
    -- the task exists before its imports are resolved: a DLL it imports runs
    -- its LibEntry on the task's stack
    local inst = loader.load(mod, kernel.resolve, {program = true, beforeRelocs = function(inst)
        state.task = kernel.startTask(inst, {path = "C:\\WINDOWS\\" .. program, cmdShow = 1,
            cmdLine = type(cfg.opts.args) == "string" and cfg.opts.args or ""})
        tasks.switch(state.task)
    end})
    host.log(string.format("%s: %d segments, %d imports, %d internal fixups, %d prologues patched", program,
        #mod.segments, inst.stats.imports, inst.stats.internal, inst.stats.prologues or 0))
    tasks.add(state.task)
    user.setTask(state.task, mod)
end

function win16.run()
    local ok, err = pcall(require("win16.tasks").run)
    local user = require("win16.user")
    user.shutdown()
    if not ok then
        if type(err) == "table" and err.exit then return err.exit end
        if type(err) == "table" and err.quit then return err.code or 0 end
        local R = require("win16.kernel").task.R
        local msg = tostring(err) .. string.format("\n(at %04X:%04X)", R.cs, R.ip)
        host.log(state.cfg.name .. " stopped: " .. msg)
        if not host.headless then host.message_box(state.cfg.name, msg) end
        return 1
    end
    return 0
end

return win16
