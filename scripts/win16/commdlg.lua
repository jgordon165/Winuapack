-- COMMDLG: the File Open and Save As dialogs, over the games' own folder
-- (C:\WINDOWS here). Printing isn't available, so PrintDlg says cancelled.

local api = require("win16.api")
local cpu = require("recomp.cpu")
local dosfs = require("win16.dosfs")
local user = require("win16.user")
local dialog = require("win16.dialog")

local def = api.def
local rw, rd, ww, wd = mem.rw, mem.rd, mem.ww, mem.wd
local WS_CV = 0x50000000
local LB = {ADD = 0x401, RESET = 0x405, GETSEL = 0x409}

local function str(fp) local l = cpu.flat(fp); return l and mem.cstr(l) or nil end

-- "Name\0*.ext;*.ex2\0...\0\0": pattern n (from 1)
local function pattern(fp, n)
    local l = cpu.flat(fp)
    if not l then return "*.*" end
    for _ = 1, 20 do
        local name = mem.cstr(l)
        if name == "" then break end
        l = l + #name + 1
        local pat = mem.cstr(l)
        l = l + #pat + 1
        n = n - 1
        if n <= 0 then return pat end
    end
    return "*.*"
end

local st
local function fill(d)
    local list = dialog.item(d.handle, 11)
    user.send(list, LB.RESET, 0, 0)
    st.names = {}
    local seen = {}
    for pat in st.pattern:gmatch("[^;]+") do
        for _, e in ipairs(dosfs.find(dosfs.full(pat:gsub("%s", "")))) do
            if not e.dir and not seen[e.name:upper()] then
                seen[e.name:upper()] = true
                st.names[#st.names + 1] = e.name:lower()
            end
        end
    end
    table.sort(st.names)
    for _, n in ipairs(st.names) do
        local mark = api.mark()
        user.send(list, LB.ADD, 0, (api.str(n)))
        api.release(mark)
    end
end

local function accept(d)
    local name = (dialog.item(d.handle, 10).text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return end
    if name:find("[%*%?]") then st.pattern = name; fill(d); return end
    if st.defExt and not name:match("%.[^\\]*$") then name = name .. "." .. st.defExt end
    local full = dosfs.full(name)
    if not st.save and not dosfs.exists(full) then
        user.messageBox(d, name .. "\nCannot find this file.", "Open", 0x30)
        return
    end
    if st.save and st.flags & 2 ~= 0 and dosfs.exists(full) then
        if user.messageBox(d, name .. " already exists.\nReplace it?", "Save As", 0x34) ~= 6 then return end
    end
    st.result = full
    d.ended, d.result = true, 1
end

local function proc(h, msg, wp, lp)
    local d = user.W(h)
    if msg == user.WM.INITDIALOG then
        fill(d)
        return 1
    elseif msg == user.WM.COMMAND then
        if wp == 1 then accept(d); return 1 end
        if wp == 2 then d.ended, d.result = true, 0; return 1 end
        if wp == 11 then
            local code = lp >> 16
            local i = user.send(dialog.item(h, 11), LB.GETSEL, 0, 0)
            local name = st.names[(i & 0xFFFF) + 1]
            if name and (code == 1 or code == 2) then
                user.send(dialog.item(h, 10), user.WM.SETTEXT, 0, 0)
                local mark = api.mark()
                user.send(dialog.item(h, 10), user.WM.SETTEXT, 0, (api.str(name)))
                api.release(mark)
                if code == 2 then accept(d) end
            end
            return 1
        end
    end
    return 0
end

local function fileDialog(p, save)
    if not p then return 0 end
    local file = str(rd(p + 24)) or ""
    st = {save = save, flags = rd(p + 48), defExt = str(rd(p + 56)), names = {},
          pattern = pattern(rd(p + 8), math.max(rd(p + 20), 1))}
    if st.defExt == "" then st.defExt = nil end
    local title = str(rd(p + 44)) or (save and "Save As" or "Open")
    local t = {style = 0x90C800C0, x = 30, y = 20, cx = 190, cy = 122, class = "", caption = title, points = 8, face = "Helv",
        items = {
            {x = 6, y = 6, cx = 110, cy = 9, id = 0xFFFF, style = WS_CV, class = "STATIC", text = "File &Name:"},
            {x = 6, y = 17, cx = 120, cy = 12, id = 10, style = WS_CV | 0x810080, class = "EDIT",
             text = file ~= "" and file or st.pattern},
            {x = 6, y = 33, cx = 120, cy = 82, id = 11, style = WS_CV | 0xA10001, class = "LISTBOX", text = ""},
            {x = 136, y = 6, cx = 46, cy = 14, id = 1, style = WS_CV | 0x10001, class = "BUTTON", text = "OK"},
            {x = 136, y = 24, cx = 46, cy = 14, id = 2, style = WS_CV | 0x10000, class = "BUTTON", text = "Cancel"},
        }}
    local owner = user.W(rw(p + 4))
    if owner then owner = user.topLevel(owner) end
    local d = dialog.create(t, owner, (api.farproc("COMMDLGFILE", "h w w l:l", proc)), 0, 0)
    if not d or dialog.runModal(d, owner) ~= 1 or not st.result then return 0 end
    local out, max = cpu.flat(rd(p + 24)), rd(p + 28)
    api.putstr(out, st.result, max)
    local base = st.result:match("([^\\]+)$") or st.result
    ww(p + 52, #st.result - #base)
    local ext = base:find("%.[^%.]*$")
    ww(p + 54, ext and #st.result - #base + ext or 0)
    local tl = cpu.flat(rd(p + 32))
    if tl then api.putstr(tl, base, rd(p + 36)) end
    return 1
end

def("COMMDLG", 1, "GetOpenFileName", "p", function(p) return fileDialog(p, false) end)
def("COMMDLG", 2, "GetSaveFileName", "p", function(p) return fileDialog(p, true) end)
def("COMMDLG", 5, "ChooseColor", "p", function() return 0 end)
def("COMMDLG", 15, "ChooseFont", "p", function() return 0 end)
def("COMMDLG", 20, "PrintDlg", "p", function() return 0 end)
def("COMMDLG", 26, "CommDlgExtendedError", ":l", function() return 0 end)
def("COMMDLG", 27, "GetFileTitle", "s p w", function(name, buf, n)
    api.putstr(buf, (name or ""):match("([^\\:]*)$"), n)
    return 0
end)
