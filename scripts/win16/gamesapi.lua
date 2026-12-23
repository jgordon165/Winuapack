-- The Windows functions the games use beyond Program Manager's: found by
-- listing every game's imports (tools/imports.lua).

local api = require("win16.api")
local cpu = require("recomp.cpu")
local x87 = require("recomp.x87")
local gdi = require("win16.gdi")
local handles = require("win16.handles")
local region = require("win16.region")
local kernel = require("win16.kernel")
local user = require("win16.user")
local dosfs = require("win16.dosfs")
local res = require("win16.resources")

local def = api.def
local rw, ww, rd, wd, rb, wb = mem.rw, mem.ww, mem.rd, mem.wd, mem.rb, mem.wb
local s16 = api.s16
local W = user.W

-- ---- KERNEL ---------------------------------------------------------------------------------

def("KERNEL", 21, "GlobalHandle", "w:l", function(sel)
    return kernel.global(sel) and api.mklong(sel, sel) or 0
end)
def("KERNEL", 29, "Yield", ":v", function() require("win16.tasks").yield() end)
def("KERNEL", 36, "GetCurrentTask", "", function() return kernel.task.psp end)
def("KERNEL", 131, "GetDOSEnvironment", ":l", function()
    return rw(kernel.glin(kernel.task.psp) + 0x2C) << 16
end)
def("KERNEL", 170, "AllocCStoDSAlias", "w", function(sel) return cpu.newsel(cpu.selbase(sel), 0xFFFF) end)
def("KERNEL", 177, "PrestoChangoSelector", "w w", function(_, dst) return dst end)
def("KERNEL", 183, "__0000H", "", function() return 0 end)

-- Catch and Throw (setjmp): the stack and the return address
def("KERNEL", 55, "Catch", "p", function(buf, R)
    for i, k in ipairs({"ip", "cs", "sp", "bp", "si", "di", "ds", "ss"}) do ww(buf + i * 2 - 2, R[k]) end
    return 0
end)
def("KERNEL", 56, "Throw", "p w:v", function(buf, code, R)
    for i, k in ipairs({"ip", "cs", "sp", "bp", "si", "di"}) do R[k] = rw(buf + i * 2 - 2) end
    cpu.setseg(R, "ds", rw(buf + 12)); cpu.setseg(R, "ss", rw(buf + 14))
    R.ax = code
end)

-- WIN87EM's one entry point: the function is in BX
def("WIN87EM", 1, "__fpMath", ":v", function(R)
    local f = R.bx
    if f == 0 or f == 1 then x87.reset(); R.ax = 0
    elseif f == 2 or f == 3 then R.ax = 0
    elseif f == 4 then x87.cw = R.ax
    elseif f == 5 then R.ax = x87.cw
    elseif f == 6 then x87.st[x87.top] = x87.round(x87.st[x87.top])
    elseif f == 7 then
        local v = math.tointeger(x87.round(x87.pop())) or 0
        R.ax, R.dx = v & 0xFFFF, (v >> 16) & 0xFFFF
    elseif f == 8 then R.ax = x87.status() & 0xFF; x87.sw = x87.sw & ~0xFF
    elseif f == 9 then R.ax = x87.status()
    elseif f == 10 then R.ax = x87.count()
    elseif f == 11 then R.ax = 1
    else R.ax = 0 end
end)

-- ---- USER -----------------------------------------------------------------------------------

def("USER", 13, "GetTickCount", ":l", function() return host.ticks() & 0xFFFFFFFF end)
def("USER", 15, "GetCurrentTime", ":l", function() return host.ticks() & 0xFFFFFFFF end)
def("USER", 120, "GetMessageTime", ":l", function() return host.ticks() & 0xFFFFFFFF end)
def("USER", 17, "GetCursorPos", "p:v", function(p) if p then api.setpt(p, user.mouseX, user.mouseY) end end)
def("USER", 70, "SetCursorPos", "i i:v", function(x, y)
    user.mouseX, user.mouseY = x, y
    if host.warp then host.warp(x, y) end
end)
def("USER", 43, "CloseWindow", "h", function(h) local w = W(h); if w then user.showWindow(w, 6) end return 1 end)
def("USER", 44, "OpenIcon", "h", function(h) local w = W(h); if w then user.showWindow(w, 9) end return 1 end)
def("USER", 48, "IsChild", "h h", function(p, c)
    local a, b = W(p), W(c)
    return a and b and a ~= b and user.isDescendant(b, a) or false
end)
def("USER", 50, "FindWindow", "f f", function(cls, title)
    local function s(fp)
        if fp == 0 then return nil end
        if fp >> 16 == 0 then return "#" .. fp end
        return mem.cstr(cpu.flat(fp)):upper()
    end
    cls, title = s(cls), s(title)
    for _, w in ipairs(user.desktop.children) do
        if not w.destroyed and (not cls or w.class.name:upper() == cls) and (not title or w.text:upper() == title) then
            return w.handle
        end
    end
    return 0
end)
def("USER", 67, "GetWindowDC", "h", function(h)
    local w = h == 0 and user.desktop or W(h)
    return w and user.getDC(w, true) or 0
end)
def("USER", 286, "GetDesktopWindow", "", function() return user.desktop.handle end)
-- AdjustWindowRect(rect, style, menu)
local function adjust(p, style, menu, ex)
    local r = api.getrect(p)
    if not r then return end
    local w = {style = style, exstyle = ex or 0}
    local b = user.borderOf(w)
    local top = b
    if (style & 0xC00000) == 0xC00000 then top = top + user.metrics.CYCAPTION - 1 end
    if menu ~= 0 then top = top + user.metrics.CYMENU + 1 end
    api.setrect(p, {r[1] - b, r[2] - top, r[3] + b, r[4] + b})
end
def("USER", 102, "AdjustWindowRect", "p l w:v", adjust)
def("USER", 454, "AdjustWindowRectEx", "p l w l:v", adjust)
def("USER", 403, "UnregisterClass", "r h", function(name)
    user.classes[tostring(name):upper()] = nil
    return 1
end)
def("USER", 404, "GetClassInfo", "h r p", function(_, name, p)
    local c = user.classes[tostring(name):upper()]
    if not c or not p then return 0 end
    ww(p, c.style or 0); wd(p + 2, c.proc or 0); ww(p + 6, c.clsExtra or 0); ww(p + 8, c.wndExtra or 0)
    ww(p + 10, c.inst or 0); ww(p + 12, c.icon or 0); ww(p + 14, c.cursor or 0); ww(p + 16, c.brush or 0)
    wd(p + 18, 0); wd(p + 22, 0)
    return 1
end)
def("USER", 473, "AnsiPrev", "f f:l", function(start, cur) return cur > start and cur - 1 or start end)
def("USER", 222, "GetKeyboardState", "p:v", function(p)
    for i = 0, 255 do
        wb(p + i, (user.keys[i] and 0x80 or 0) | (user.toggles[i] and 1 or 0))
    end
end)
def("USER", 223, "SetKeyboardState", "p:v", function(p)
    for _, k in ipairs({0x14, 0x90, 0x91}) do user.toggles[k] = rb(p + k) & 1 ~= 0 or nil end
end)
def("USER", 241, "CreateDialogParam", "h r h f l", function(inst, name, parent, proc, param)
    return user.createDialogParam(inst, name, parent, proc, param)
end)

-- the clipboard: between the games only
local clip = {}
def("USER", 137, "OpenClipboard", "h", function() return 1 end)
def("USER", 138, "CloseClipboard", "", function() return 1 end)
def("USER", 139, "EmptyClipboard", "", function() clip = {} return 1 end)
def("USER", 141, "SetClipboardData", "w h", function(f, h) clip[f] = h return h end)
def("USER", 142, "GetClipboardData", "w", function(f) return clip[f] or 0 end)
def("USER", 193, "IsClipboardFormatAvailable", "w", function(f) return clip[f] ~= nil end)

-- palettes: the display is VGA's sixteen colours, so there is nothing to realize
def("USER", 282, "SelectPalette", "h h w", function(hdc, h)
    local dc = gdi.dc(hdc)
    if not dc then return 0 end
    local old = dc.palette or gdi.stock(15)
    dc.palette = h
    return old
end)
def("USER", 283, "RealizePalette", "h", function() return 0 end)

-- cursors from the program's resources: the mask pair, for the host to show
local cursorCount = 0
local loaded = {}
def("USER", 173, "LoadCursor", "h r", function(inst, name)
    if inst == 0 then return res.cursor(name) end
    local m = kernel.neModule(inst)
    local key = (m and m.name or "?") .. ":" .. tostring(name)
    if loaded[key] then return loaded[key] end
    local group = m and m:resource(12, name)
    if not group or not host.make_cursor then return res.cursor(32512) end
    local id = string.unpack("<I2", group, 6 + 13)
    local data = m:resource(1, id)
    if not data then return res.cursor(32512) end
    -- hot spot, then a monochrome DIB of double height: XOR rows, AND rows
    local hx, hy, hsize, w, h2, _, bpp = string.unpack("<I2I2I4i4i4I2I2", data)
    if bpp ~= 1 or hsize ~= 40 then return res.cursor(32512) end
    local h = h2 // 2
    local stride = ((w + 31) // 32) * 4
    local bits = 5 + hsize + 8
    local xor, andm = {}, {}
    for y = h - 1, 0, -1 do
        xor[#xor + 1] = data:sub(bits + y * stride, bits + y * stride + stride - 1)
        andm[#andm + 1] = data:sub(bits + (h + y) * stride, bits + (h + y) * stride + stride - 1)
    end
    cursorCount = cursorCount + 1
    local cname = "custom" .. cursorCount
    host.make_cursor(cname, w, h, hx, hy, table.concat(xor), table.concat(andm))
    loaded[key] = handles.new({kind = "cursor", name = cname})
    return loaded[key]
end)
def("USER", 71, "ShowCursor", "w", function(show)
    user.cursorCount = (user.cursorCount or 0) + (show ~= 0 and 1 or -1)
    host.cursor(user.cursorCount < 0 and "hide" or "show")
    return user.cursorCount
end)

-- ---- GDI ------------------------------------------------------------------------------------

def("GDI", 6, "SetPolyFillMode", "h i", function(hdc, m)
    local dc = gdi.dc(hdc)
    local old = dc and dc.fillMode or 1
    if dc then dc.fillMode = m end
    return old
end)
def("GDI", 7, "SetStretchBltMode", "h i", function(hdc, m)
    local dc = gdi.dc(hdc)
    local old = dc and dc.stretchMode or 1
    if dc then dc.stretchMode = m end
    return old
end)
def("GDI", 30, "SaveDC", "h", function(hdc)
    local dc = gdi.dc(hdc)
    if not dc then return 0 end
    local copy = {}
    for k, v in pairs(dc) do if k ~= "saved" then copy[k] = v end end
    if dc.map then copy.map = {}; for k, v in pairs(dc.map) do copy.map[k] = v end end
    dc.saved = dc.saved or {}
    dc.saved[#dc.saved + 1] = copy
    return #dc.saved
end)
def("GDI", 39, "RestoreDC", "h i", function(hdc, n)
    local dc = gdi.dc(hdc)
    if not dc or not dc.saved then return 0 end
    if n < 0 then n = #dc.saved + 1 + n end
    local s = dc.saved[n]
    if not s then return 0 end
    local list = dc.saved
    for i = #list, n, -1 do list[i] = nil end
    for k in pairs(dc) do dc[k] = nil end
    for k, v in pairs(s) do dc[k] = v end
    dc.saved = list
    return 1
end)
-- StretchBlt; negative sizes mirror
def("GDI", 35, "StretchBlt", "h i i i i h i i i i l", function(hd, x, y, w, h, hs, sx, sy, sw, sh, rop)
    local d, s = gdi.dc(hd), gdi.dc(hs)
    if not d or not s then return 0 end
    if not gdi.useClip(d) then return 1 end
    local b = handles.get(d.brush)
    local _, _, smono = fb.size(s.surface)
    local _, _, dmono = fb.size(d.surface)
    local bk = (not smono and dmono) and s.bk or d.bk
    if w < 0 and sw < 0 then x, w, sx, sw = x + w, -w, sx + sw, -sw end
    if h < 0 and sh < 0 then y, h, sy, sh = y + h, -h, sy + sh, -sh end
    local brush = gdi.fbBrush(b) or 0
    local r3 = (rop >> 16) & 0xFF
    if w < 0 or h < 0 or sw < 0 or sh < 0 then
        -- a mirrored copy: pixel by pixel into a scratch bitmap first
        local aw, ah, asw, ash = math.abs(w), math.abs(h), math.abs(sw), math.abs(sh)
        local t = fb.new(asw, ash, smono)
        fb.clip(nil)
        for j = 0, ash - 1 do
            for i = 0, asw - 1 do
                local c = fb.pixel(s.surface, s.ox + (sw < 0 and sx - i or sx + i), s.oy + (sh < 0 and sy - j or sy + j))
                if c then fb.pixel(t, w < 0 and asw - 1 - i or i, h < 0 and ash - 1 - j or j, c) end
            end
        end
        gdi.useClip(d)
        fb.stretchblt(d.surface, d.ox + math.min(x, x + w), d.oy + math.min(y, y + h), aw, ah, t, 0, 0, asw, ash,
            r3, brush, d.text, bk)
        fb.free(t)
    else
        fb.stretchblt(d.surface, x + d.ox, y + d.oy, w, h, s.surface, sx + s.ox, sy + s.oy, sw, sh, r3, brush, d.text, bk)
    end
    user.dirty = true
    return 1
end)

-- DIBs on a DC: through a bitmap
local function withDib(info, bits, fn)
    if not info or not bits then return 0 end
    local isz, w, h, bc = gdi.dibInfoSize(info)
    local stride = ((w * bc + 31) // 32) * 4
    local hdr = mem.read(info, isz)
    local size = stride * h
    if rd(info) == 40 and rd(info + 16) ~= 0 and rd(info + 20) ~= 0 then size = rd(info + 20) end
    local id = fb.dib(hdr .. mem.read(bits, size))
    if not id then return 0 end
    fn(id, w, h)
    fb.free(id)
    user.dirty = true
    return h
end
def("GDI", 443, "SetDIBitsToDevice", "h i i w w i i w w p p w", function(hdc, x, y, cx, cy, sx, sy, start, n, bits, info)
    local dc = gdi.dc(hdc)
    if not dc then return 0 end
    return withDib(info, bits, function(id, w, h)
        if gdi.useClip(dc) then
            fb.bitblt(dc.surface, x + dc.ox, y + dc.oy, cx, cy, id, sx, h - sy - cy, 0xCC, 0, 0, 0xFFFFFF)
        end
    end)
end)
def("GDI", 439, "StretchDIBits", "h i i i i i i i i p p w l", function(hdc, x, y, cx, cy, sx, sy, scx, scy, bits, info, _, rop)
    local dc = gdi.dc(hdc)
    if not dc then return 0 end
    return withDib(info, bits, function(id, w, h)
        if gdi.useClip(dc) then
            fb.stretchblt(dc.surface, x + dc.ox, y + dc.oy, cx, cy, id, sx, h - sy - scy, scx, scy, (rop >> 16) & 0xFF, 0, 0, 0xFFFFFF)
        end
    end)
end)
def("GDI", 440, "SetDIBits", "h h w w p p w", function(_, hbm, start, n, bits, info)
    local b = handles.get(hbm, "bitmap")
    if not b then return 0 end
    return withDib(info, bits, function(id, w, h)
        fb.clip(nil)
        fb.bitblt(b.surface, 0, 0, w, h, id, 0, 0, 0xCC, 0, 0, 0xFFFFFF)
    end)
end)
-- GetDIBits: as sixteen colours, bottom up
def("GDI", 441, "GetDIBits", "h h w w p p w", function(_, hbm, start, n, bits, info)
    local b = handles.get(hbm, "bitmap")
    if not b or not info then return 0 end
    local bpp = rw(info + 14)
    if bpp == 0 then bpp = 4 end
    local stride = ((b.w * bpp + 31) // 32) * 4
    wd(info + 20, stride * b.h)
    if bpp <= 4 then
        for i = 0, (1 << bpp) - 1 do wd(info + 40 + i * 4, bpp == 1 and (i * 0xFFFFFF) or gdi.VGA[i]) end
    end
    if not bits then return b.h end
    for y = 0, math.min(n, b.h - start) - 1 do
        local row = {}
        local sy = b.h - 1 - start - y
        if bpp == 4 then
            for x = 0, b.w - 1, 2 do
                local p1 = gdi.nearest16(fb.pixel(b.surface, x, sy) or 0)
                local p2 = x + 1 < b.w and gdi.nearest16(fb.pixel(b.surface, x + 1, sy) or 0) or 0
                row[#row + 1] = string.char((p1 << 4) | p2)
            end
        elseif bpp == 1 then
            for x = 0, b.w - 1, 8 do
                local v = 0
                for k = 0, 7 do
                    if x + k < b.w and (fb.pixel(b.surface, x + k, sy) or 0) == 0xFFFFFF then v = v | (0x80 >> k) end
                end
                row[#row + 1] = string.char(v)
            end
        end
        local s = table.concat(row)
        mem.write(bits + y * stride, s .. string.rep("\0", stride - #s))
    end
    return n
end)
-- device-dependent bits: 4 bits per pixel in one plane (GetObject says so), 1 for mono
def("GDI", 74, "GetBitmapBits", "h l p:l", function(h, count, buf)
    local b = handles.get(h, "bitmap")
    if not b or not buf then return 0 end
    local bpp = b.mono and 1 or 4
    local stride = ((b.w * bpp + 15) // 16) * 2
    local out = {}
    for y = 0, b.h - 1 do
        local row = {}
        for x = 0, b.w - 1, 8 // bpp do
            local v = 0
            if b.mono then
                for k = 0, 7 do if x + k < b.w and fb.pixel(b.surface, x + k, y) == 0xFFFFFF then v = v | (0x80 >> k) end end
            else
                v = (gdi.nearest16(fb.pixel(b.surface, x, y)) << 4) |
                    (x + 1 < b.w and gdi.nearest16(fb.pixel(b.surface, x + 1, y)) or 0)
            end
            row[#row + 1] = string.char(v)
        end
        local s = table.concat(row)
        out[#out + 1] = s .. string.rep("\0", stride - #s)
    end
    local s = table.concat(out):sub(1, count)
    mem.write(buf, s)
    return #s
end)
def("GDI", 106, "SetBitmapBits", "h l p:l", function(h, count, buf)
    local b = handles.get(h, "bitmap")
    if not b or not buf then return 0 end
    local bpp = b.mono and 1 or 4
    local stride = ((b.w * bpp + 15) // 16) * 2
    fb.clip(nil)
    if b.mono then
        fb.bits(b.surface, mem.read(buf, math.min(count, stride * b.h)), stride)
    else
        for y = 0, math.min(b.h, count // stride) - 1 do
            for x = 0, b.w - 1 do
                local v = rb(buf + y * stride + (x >> 1))
                fb.pixel(b.surface, x, y, gdi.VGA[x & 1 == 0 and v >> 4 or v & 15])
            end
        end
    end
    return count
end)
def("GDI", 49, "CreateBitmapIndirect", "p", function(p)
    local w, h, planes, bpp, bits = s16(rw(p + 2)), s16(rw(p + 4)), rb(p + 8), rb(p + 9), rd(p + 10)
    local hb = gdi.newBitmap(w, h, planes == 1 and bpp == 1)
    if bits ~= 0 then
        local stride = rw(p + 6)
        api.byOrd.GDI[106].fn(hb, stride * h * planes, cpu.flat(bits))
    end
    return hb
end)
def("GDI", 50, "CreateBrushIndirect", "p", function(p)
    local style, color, hatch = rw(p), rd(p + 2), rw(p + 6)
    if style == 1 then return gdi.newObj({kind = "brush", null = true}) end
    if style == 2 then return api.byOrd.GDI[58].fn(hatch, color) end
    if style == 3 then return api.byOrd.GDI[60].fn(hatch) end
    return gdi.newBrush(gdi.color(color))
end)
def("GDI", 58, "CreateHatchBrush", "i l", function(style, color)
    local c, pat = gdi.color(color), {}
    for y = 0, 7 do
        for x = 0, 7 do
            local on = (style == 0 or style == 4) and y == 4 or (style == 1 or style == 4) and x == 4
                or (style == 2 or style == 5) and x == y or (style == 3 or style == 5) and x + y == 7
            pat[#pat + 1] = on and c or 0xFFFFFF
        end
    end
    return gdi.newObj({kind = "brush", pattern = pat, color = c})
end)
def("GDI", 67, "DPtoLP", "h p i", function() return 1 end)
def("GDI", 99, "LPtoDP", "h p i", function() return 1 end)
def("GDI", 70, "EnumFonts", "h s f f", function() return 1 end)
def("GDI", 75, "GetBkColor", "h:l", function(h) local dc = gdi.dc(h); return dc and gdi.colorref(dc.bk) or 0 end)
def("GDI", 90, "GetTextColor", "h:l", function(h) local dc = gdi.dc(h); return dc and gdi.colorref(dc.text) or 0 end)
def("GDI", 85, "GetROP2", "h", function(h) local dc = gdi.dc(h); return dc and dc.rop2 or 13 end)
def("GDI", 79, "GetDCOrg", "h:l", function(h) local dc = gdi.dc(h); return dc and api.mklong(dc.ox, dc.oy) or 0 end)
def("GDI", 95, "GetViewportOrg", "h:l", function(h)
    local dc = gdi.dc(h)
    return dc and dc.map and api.mklong(dc.map.vox, dc.map.voy) or 0
end)
def("GDI", 77, "GetClipBox", "h p", function(hdc, p)
    local dc = gdi.dc(hdc)
    if not dc or not p then return 0 end
    local w, h = fb.size(dc.surface)
    local list = dc.clipFn and dc.clipFn(dc) or {{0, 0, w, h}}
    if dc.clipRgn then list = region.intersect(list, region.offset(dc.clipRgn, dc.ox, dc.oy)) end
    if #list == 0 then api.setrect(p, {0, 0, 0, 0}) return 1 end
    local b = {table.unpack(list[1])}
    for _, r in ipairs(list) do
        b[1], b[2] = math.min(b[1], r[1]), math.min(b[2], r[2])
        b[3], b[4] = math.max(b[3], r[3]), math.max(b[4], r[4])
    end
    api.setrect(p, {b[1] - dc.ox, b[2] - dc.oy, b[3] - dc.ox, b[4] - dc.oy})
    return #list == 1 and 2 or 3
end)
def("GDI", 100, "LineDDA", "i i i i f l:v", function(x0, y0, x1, y1, proc, data, R)
    local dx, dy = math.abs(x1 - x0), math.abs(y1 - y0)
    local n = math.max(dx, dy)
    for i = 0, n - 1 do
        local x = x0 + (x1 - x0) * i // n
        local y = y0 + (y1 - y0) * i // n
        cpu.call16(R, proc >> 16, proc & 0xFFFF, {x, y, data >> 16, data & 0xFFFF})
    end
end)
def("GDI", 148, "SetBrushOrg", "h i i:l", function() return 0 end)
def("GDI", 360, "CreatePalette", "p", function(p)
    local e = {}
    for i = 0, rw(p + 2) - 1 do
        local at = p + 4 + i * 4
        e[i] = (rb(at) << 16) | (rb(at + 1) << 8) | rb(at + 2)
    end
    return gdi.newObj({kind = "palette", entries = e})
end)
def("GDI", 28, "RoundRect", "h i i i i i i", function(hdc, x0, y0, x1, y1)
    return api.byOrd.GDI[27].fn(hdc, x0, y0, x1, y1)
end)

def("GDI", 42, "InvertRgn", "h h", function(hdc, hrgn)
    local dc, o = gdi.dc(hdc), handles.get(hrgn, "rgn")
    if not dc or not o or not gdi.useClip(dc) then return 0 end
    for _, r in ipairs(o.rects) do
        fb.patblt(dc.surface, r[1] + dc.ox, r[2] + dc.oy, r[3] - r[1], r[4] - r[2], 0x55, 0)
    end
    return 1
end)
