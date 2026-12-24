-- The package's shortcuts get the original games' icons. Those can't be in
-- the package, so they're read out of your own copy: when any of the games
-- starts, every shortcut whose game is there is given its icon.
--
-- The icons are saved as .ico files in the app data folder, and a shortcut
-- names its icon by full path (Explorer needs that). Its target is relative,
-- so the package can be unzipped anywhere.

local ne = require("recomp.ne")

local shortcuts = {}

-- The program's own icon (its first) as the bytes of an .ico file: every size
-- and colour depth in the group. nil when it has none.
function shortcuts.ico(bytes, name)
    local m = ne.parse(bytes, name)
    local group = m and m:resourcesOf(14)[1]
    if not group then return nil end
    local dir = m:resourceBytes(group)
    local n = string.unpack("<I2", dir, 5)
    local head, body = {}, {}
    for i = 0, n - 1 do
        local at = 7 + i * 14
        if at + 13 > #dir then break end
        local info, id = dir:sub(at, at + 7), string.unpack("<I2", dir, at + 12)
        local image = m:resource(3, id)
        if image then head[#head + 1] = info; body[#body + 1] = image end
    end
    if #body == 0 then return nil end
    local out, offset = {string.pack("<I2I2I2", 0, 1, #body)}, 6 + 16 * #body
    for i, image in ipairs(body) do
        out[#out + 1] = head[i] .. string.pack("<I4I4", #image, offset)
        offset = offset + #image
    end
    return table.concat(out) .. table.concat(body)
end

-- UTF-8 to the UTF-16 a shortcut holds, and how many units that is
local function wide(s)
    local t = {}
    for _, c in utf8.codes(s) do
        if c < 0x10000 then t[#t + 1] = string.pack("<I2", c)
        else
            c = c - 0x10000
            t[#t + 1] = string.pack("<I2I2", 0xD800 | (c >> 10), 0xDC00 | (c & 0x3FF))
        end
    end
    local w = table.concat(t)
    return w, #w // 2
end

-- A shortcut to a program beside it, as tools/shortcut.py writes them: the full
-- path is a place that doesn't exist, which sends Windows to the relative one.
function shortcuts.lnk(target, name, icon)
    local function text(s) local w, n = wide(s); return string.pack("<I2", n) .. w end
    local function folder(kind, attr, s)
        s = string.pack("<I2I4I4I2", kind, 0, 0, attr) .. s .. "\0"
        return s .. (#s % 2 == 1 and "\0" or "")
    end
    local ids = {"\x1F\x50\xE0\x4F\xD0\x20\xEA\x3A\x69\x10\xA2\xD8\x08\x00\x2B\x30\x30\x9D",
        "\x2FC:\\" .. string.rep("\0", 19), folder(0x31, 0x10, "Winuapack (relative)"),
        folder(0x32, 0x20, target:find("[\x80-\xFF]") and "game.exe" or target)}
    for i, s in ipairs(ids) do ids[i] = string.pack("<I2", #s + 2) .. s end
    local list = table.concat(ids) .. "\0\0"
    return string.pack("<I4", 0x4C) .. "\x01\x14\x02\0\0\0\0\0\xC0\0\0\0\0\0\0\x46" ..
        string.pack("<I4I4", 0x01 | 0x04 | 0x08 | 0x40 | 0x80, 0x20) .. string.rep("\0", 24) ..
        string.pack("<I4i4I4I2I2I4I4", 0, 0, 1, 0, 0, 0, 0) ..
        string.pack("<I2", #list) .. list .. text(name) .. text(".\\" .. target) .. text(icon) .. "\0\0\0\0"
end

-- list: {{name = "SkiFree", bytes = function() -> the original program}, ...}
-- root: the package's folder. Returns how many shortcuts changed.
function shortcuts.update(list, root, home, sep)
    local folder, changed = home .. sep .. "icons", 0
    for _, g in ipairs(list) do
        local lnk = root .. sep .. g.name .. sep .. g.name .. ".lnk"
        local old = host.stat(lnk) and host.read(lnk)
        local ico = folder .. sep .. g.name .. ".ico"
        local target = g.name .. (host.platform() == "Windows" and ".exe" or "")
        local new = shortcuts.lnk(target, g.title or g.name, ico)
        -- Done already: it is ours, or ours as Windows leaves it after use,
        -- with the full path filled in. If the package has moved since, that
        -- path is wrong, and the shortcut is written again.
        local used = old and old:find((wide(ico)), 1, true) and
            old:lower():find((root .. sep .. g.name .. sep .. target):lower(), 1, true)
        if old and not (host.stat(ico) and (old == new or used)) then
            local bytes = g.bytes()
            local icon = bytes and shortcuts.ico(bytes, g.name)
            if icon then
                host.mkdir(folder)
                if host.write(ico, icon) and host.write(lnk, new) then
                    changed = changed + 1
                    host.shell_changed(lnk)
                end
            end
        end
    end
    return changed
end

return shortcuts
