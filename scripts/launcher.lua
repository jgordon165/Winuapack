-- The launcher: a window of the games' own icons, as a Program Manager
-- group shows them. Double-click (or Enter) starts one in a window of its
-- own: this program again, with --program.

local cpu = require("recomp.cpu")
local gdi = require("win16.gdi")
local kernel = require("win16.kernel")
local res = require("win16.resources")
local user = require("win16.user")
local ne = require("recomp.ne")

local launcher = {items = {}}
local WM, C = user.WM, user.sysColors
local CW, CH, TOP = 100, 74, 8
local sel = 1
local function DEFPROC(...) return require("win16.api").byName["USER.DEFWINDOWPROC"].fn(...) end

local function cols(w) return math.max((w.cl[3] - w.cl[1]) // CW, 1) end
local function cell(w, i)
    local n = cols(w)
    return ((i - 1) % n) * CW, TOP + ((i - 1) // n) * CH
end

local function paint(w)
    local mark = require("win16.api").mark()
    local dc = gdi.dc(user.getDC(w))
    user.fillRect(dc, {0, 0, w.cl[3], w.cl[4]}, user.sysBrush(user.COLOR.WINDOW))
    dc.font = gdi.stock(12)
    for i, it in ipairs(launcher.items) do
        local x, y = cell(w, i)
        if it.icon then gdi.drawIcon(dc, x + (CW - 32) // 2, y, it.icon) end
        local tw = gdi.textWidth(dc, it.name)
        local tx, ty = x + (CW - tw) // 2, y + 38
        dc.bkMode = 1
        if i == sel then
            user.fillRect(dc, {tx - 3, ty - 1, tx + tw + 3, ty + 14}, user.sysBrush(user.COLOR.ACTIVECAPTION))
            dc.text = C[user.COLOR.CAPTIONTEXT]
        else dc.text = 0 end
        gdi.textOut(dc, tx, ty, it.name)
    end
    require("win16.handles").free(dc.handle)
    require("win16.api").release(mark)
    user.dirty = true
end

function launcher.start(i)
    local it = launcher.items[i]
    if not it then return end
    launcher.last = it.exe
    if host.headless then return end
    if it.win32 then
        if host.platform() == "Windows" then host.launch(it.path, "", user.cfg.data, 1)
        else host.message_box(it.name, it.name .. " is a 32-bit Windows 95 program: it only starts on Windows.") end
        return
    end
    local params = "--program " .. it.exe
    if type(user.cfg.opts.data) == "string" or type(user.cfg.opts.config) == "string" then
        params = params .. (host.platform() == "Windows" and ' --data "' .. user.cfg.data .. '"' or " --data " .. user.cfg.data)
    end
    host.launch(host.exe(), params, "", 1)
end

local function hit(w, lp)
    local x, y = lp & 0xFFFF, lp >> 16
    for i in ipairs(launcher.items) do
        local cx, cy = cell(w, i)
        if x >= cx and x < cx + CW and y >= cy and y < cy + CH - 8 then return i end
    end
end

local function proc(h, msg, wp, lp)
    local w = user.W(h)
    if msg == WM.PAINT then
        w.upd = nil; w.erase = false
        if w.ncdirty then w.ncdirty = false; user.send(w, WM.NCPAINT, 1, 0) end
        paint(w)
        return 0
    elseif msg == WM.LBUTTONDOWN then
        sel = hit(w, lp) or sel
        user.invalidate(w)
    elseif msg == WM.LBUTTONDBLCLK then
        local i = hit(w, lp)
        if i then sel = i; user.invalidate(w); launcher.start(i) end
    elseif msg == WM.KEYDOWN then
        local d = ({[0x25] = -1, [0x27] = 1, [0x26] = -cols(w), [0x28] = cols(w)})[wp]
        if d and launcher.items[sel + d] then sel = sel + d; user.invalidate(w) end
        if wp == 0x0D then launcher.start(sel) end
    elseif msg == WM.DESTROY then user.quit = 0
    else return DEFPROC(h, msg, wp, lp) end
    return 0
end

-- A task for the launcher's window: no program, only a stack.
function launcher.task()
    local base = cpu.lalloc(0x10000)
    local s = cpu.newsel(base, 0xFFFF)
    local mod = {name = "LAUNCHER", segments = {{minalloc = 256, length = 0}}, autoData = 1, sp = 0, stack = 0x4000,
                 heap = 0x1000, cs = 1, ss = 1, ip = 0, resource = function() end, string = function() end}
    return kernel.startTask({module = mod, dgroup = s, sels = {s}, bases = {base}}, {path = "C:\\WINDOWS\\LAUNCHER.EXE"}), mod
end

function launcher.run()
    local boot, data = require("boot"), user.cfg.data
    for _, g in ipairs(require("games")) do
        local bytes = boot.dataFile(data, g.exe)
        if bytes then
            local it = {exe = g.exe, name = g.name, win32 = g.win32}
            local hicon
            if g.win32 then
                it.path = require("win16.dosfs").findCi(data, g.exe)
                local ok, b = pcall(require("win16.pe").iconBytes, bytes, 0, gdi)
                hicon = ok and b and res.newIcon(b) or nil
            else
                local m = ne.parse(bytes, g.exe)
                local r = m and m:resourcesOf(14)[1]
                hicon = r and res.iconFromModule(m, r.id or r.name)
            end
            hicon = hicon and hicon ~= 0 and hicon or res.systemIcon(32512)
            it.icon = hicon and kernel.glin(hicon)
            launcher.items[#launcher.items + 1] = it
        end
    end
    user.registerClass({name = "EntLauncher", style = 8, proc = user.luaProc("LAUNCHERPROC", proc), clsExtra = 0,
        wndExtra = 0, inst = 0, icon = 0, cursor = 0, brush = 0})
    local d = user.desktop
    local w = user.create("EntLauncher", "Entertainment Pack", 0x10CF0000 & ~0x10000000, 20, 20, 5 * CW + 24,
        math.min(d.h - 40, TOP + ((#launcher.items + 4) // 5) * CH + 34), nil, 0, 0, 0, 0)
    launcher.window = w
    user.showWindow(w, 1)
    while true do
        local m = user.nextMessage(0, 0, 0, true, true)
        if m.msg == WM.QUIT then return end
        user.translateAndDispatch(m)
    end
end

return launcher
