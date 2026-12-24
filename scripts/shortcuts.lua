-- The package's shortcuts get the original games' icons. Those can't be in
-- the package, so they're read out of your own copy: when any of the games
-- starts, every shortcut whose game is there is given its icon.
--
-- The icons are saved as .ico files in the app data folder, and a shortcut
-- names its icon by full path (Explorer needs that); its target stays
-- relative, so the package can still be moved.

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

-- A shortcut to a path relative to itself (as tools/shortcut.py writes them).
function shortcuts.lnk(relative, name, icon)
    local function text(s) local w, n = wide(s); return string.pack("<I2", n) .. w end
    return string.pack("<I4", 0x4C) .. "\x01\x14\x02\0\0\0\0\0\xC0\0\0\0\0\0\0\x46" ..
        string.pack("<I4I4", 0x04 | 0x08 | 0x40 | 0x80, 0x20) .. string.rep("\0", 24) ..
        string.pack("<I4i4I4I2I2I4I4", 0, 0, 1, 0, 0, 0, 0) ..
        text(name) .. text(relative) .. text(icon) .. "\0\0\0\0"
end

-- list: {{name = "SkiFree", bytes = function() -> the original program}, ...}
-- root: the package's folder. Returns how many shortcuts changed.
function shortcuts.update(list, root, home, sep)
    local folder, changed = home .. sep .. "icons", 0
    for _, g in ipairs(list) do
        local lnk = root .. sep .. g.name .. sep .. g.name .. ".lnk"
        local old = host.stat(lnk) and host.read(lnk)
        local ico = folder .. sep .. g.name .. ".ico"
        -- done already: it names this icon, and the icon is still there
        if old and not (host.stat(ico) and old:find((wide(ico)), 1, true)) then
            local bytes = g.bytes()
            local icon = bytes and shortcuts.ico(bytes, g.name)
            if icon then
                host.mkdir(folder)
                if host.write(ico, icon) and
                    host.write(lnk, shortcuts.lnk("." .. sep .. g.name .. (host.platform() == "Windows" and ".exe" or ""),
                                                  g.title or g.name, ico)) then
                    changed = changed + 1
                    host.shell_changed(lnk)
                end
            end
        end
    end
    return changed
end

return shortcuts
