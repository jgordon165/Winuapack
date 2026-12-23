-- SOUND.DRV (the PC speaker's voices), MMSYSTEM's waves and MCI, and
-- MessageBeep. The host mixes: one wave at a time, as Windows 3.1 played
-- them, over the speaker's notes and the music.

local api = require("win16.api")
local cpu = require("recomp.cpu")
local dosfs = require("win16.dosfs")
local kernel = require("win16.kernel")
local user = require("win16.user")

local def = api.def
local rw, rd, wd, ww = mem.rw, mem.rd, mem.wd, mem.ww
local sound = {log = {}}

local function note(what) if #sound.log < 1000 then sound.log[#sound.log + 1] = what end end

-- ---- the speaker ----------------------------------------------------------------------------

local queue, tempo = {}, 120
local function reset() queue, tempo = {}, 120 end
def("SOUND", 1, "OpenSound", "", function() reset() return 1 end)
def("SOUND", 2, "CloseSound", ":v", function() reset(); if host.tones then host.tones({}) end end)
def("SOUND", 3, "SetVoiceQueueSize", "w w", function() return 0 end)
def("SOUND", 4, "SetVoiceNote", "w w w w", function(_, value, length, dots)
    local ms = 240000 / tempo / math.max(length, 1)
    local add = ms
    for _ = 1, dots & 3 do add = add / 2; ms = ms + add end
    -- note 1 is the lowest C, 0 a rest
    queue[#queue + 1] = value == 0 and 0 or 65.406 * 2 ^ ((value - 1) / 12)
    queue[#queue + 1] = ms
    return 0
end)
def("SOUND", 5, "SetVoiceAccent", "w w w w i", function(_, t) if t >= 32 and t <= 255 then tempo = t end return 0 end)
def("SOUND", 6, "SetVoiceEnvelope", "w w w", function() return 0 end)
def("SOUND", 7, "SetSoundNoise", "w w", function() return 0 end)
def("SOUND", 8, "SetVoiceSound", "w l w", function(_, freq, ticks)
    queue[#queue + 1] = freq / 65536.0
    queue[#queue + 1] = ticks * 1000 / 18.2
    return 0
end)
def("SOUND", 9, "StartSound", "", function()
    note("speaker " .. #queue // 2)
    if host.tones then host.tones(queue) end
    queue = {}
    return 0
end)
def("SOUND", 10, "StopSound", "", function() queue = {}; if host.tones then host.tones({}) end return 0 end)
def("SOUND", 11, "WaitSoundState", "w", function() return 0 end)

-- ---- waves ----------------------------------------------------------------------------------

local function waveFile(name)
    if not name:upper():match("%.%w+$") then name = name .. ".WAV" end
    return dosfs.read(dosfs.full(name)) or dosfs.read(dosfs.windows .. "\\" .. name:match("([^\\/:]+)$"))
end
-- SND_ASYNC 1, SND_NODEFAULT 2, SND_MEMORY 4, SND_LOOP 8, SND_NOSTOP 16
local function play(bytes, flags)
    if not host.wave then return 1 end
    local ms = host.wave(bytes, flags & 8 ~= 0)
    if ms and flags & 1 == 0 and not host.headless then host.sleep(math.min(ms, 4000)) end
    return ms and 1 or 0
end
def("MMSYSTEM", 2, "sndPlaySound", "f w", function(fp, flags)
    if fp == 0 then if host.wave then host.wave(nil) end return 1 end
    local lin = cpu.flat(fp)
    if flags & 4 ~= 0 then
        note("wave memory")
        return play(mem.read(lin, math.min(rd(lin + 4) + 8, 0x200000)), flags)
    end
    local name = mem.cstr(lin)
    local bytes = waveFile(name)
    note("wave " .. name .. (bytes and "" or " (missing)"))
    if not bytes then
        if flags & 2 == 0 then host.beep() end
        return 0
    end
    return play(bytes, flags)
end)
def("MMSYSTEM", 401, "waveOutGetNumDevs", "", function() return 1 end)
def("MMSYSTEM", 201, "midiOutGetNumDevs", "", function() return 1 end)
def("MMSYSTEM", 607, "timeGetTime", ":l", function() return host.ticks() end)

-- waveOut: enough for programs that load a .WAV themselves and play it whole
local waves = {}
def("MMSYSTEM", 404, "waveOutOpen", "p w p l l l", function(ph, _, fmt)
    local h = #waves + 1
    waves[h] = fmt and mem.read(fmt, 16) or ""
    if ph then ww(ph, h) end
    return 0
end)
def("MMSYSTEM", 405, "waveOutClose", "h", function() return 0 end)
local function ok() return 0 end
def("MMSYSTEM", 406, "waveOutPrepareHeader", "h p w", ok)
def("MMSYSTEM", 407, "waveOutUnprepareHeader", "h p w", ok)
def("MMSYSTEM", 408, "waveOutWrite", "h p w", function(h, hdr)
    local data = cpu.flat(rd(hdr))
    local fmt = waves[h]
    if data and fmt and #fmt == 16 then
        local s = mem.read(data, rd(hdr + 4))
        note("waveOut " .. #s)
        play("RIFF" .. string.pack("<I4", 36 + #s) .. "WAVEfmt " .. string.pack("<I4", 16) .. fmt .. "data" ..
            string.pack("<I4", #s) .. s, 1)
    end
    wd(hdr + 16, rd(hdr + 16) | 1)          -- WHDR_DONE
    return 0
end)
def("MMSYSTEM", 412, "waveOutReset", "h", function() if host.wave then host.wave(nil) end return 0 end)

-- mmio: RIFF files read through the DOS layer. MMCKINFO: ckid, cksize,
-- fccType, dwDataOffset, dwFlags
def("MMSYSTEM", 1210, "mmioOpen", "s p l", function(name)
    local h = name and dosfs.open(dosfs.full(name), 0, false)
    return h or 0
end)
def("MMSYSTEM", 1211, "mmioClose", "h w", function(h) dosfs.close(h) return 0 end)
def("MMSYSTEM", 1212, "mmioRead", "h p n:l", function(h, buf, n)
    local s = dosfs.readh(h, n)
    if not s then return 0xFFFFFFFF end
    mem.write(buf, s)
    return #s
end)
def("MMSYSTEM", 1223, "mmioDescend", "h p p w", function(h, ck, parent, flags)
    local want = rd(ck)
    local wantType = rd(ck + 8)
    while true do
        local at = dosfs.seek(h, 0, 1)
        if parent and at >= rd(parent + 12) + rd(parent + 4) then return 265 end
        local s = dosfs.readh(h, 8)
        if not s or #s < 8 then return 265 end      -- MMIOERR_CHUNKNOTFOUND
        local id, size = string.unpack("<I4I4", s)
        local ty = 0
        if id == 0x46464952 or id == 0x5453494C then ty = string.unpack("<I4", dosfs.readh(h, 4)) end
        local hit = flags & 0x70 == 0 or flags & 0x10 ~= 0 and id == want or
            flags & 0x20 ~= 0 and id == 0x46464952 and ty == wantType or flags & 0x40 ~= 0 and id == 0x5453494C and ty == wantType
        if hit then
            wd(ck, id); wd(ck + 4, size); wd(ck + 8, ty); wd(ck + 12, at + 8); wd(ck + 16, 0)
            return 0
        end
        dosfs.seek(h, at + 8 + size + (size & 1), 0)
    end
end)
def("MMSYSTEM", 1224, "mmioAscend", "h p w", function(h, ck)
    local size = rd(ck + 4)
    dosfs.seek(h, rd(ck + 12) + size + (size & 1), 0)
    return 0
end)

-- ---- MCI: MIDI files through the sequencer ---------------------------------------------------

local mci = {next = 1}
local function mciNotify(hwnd, id)
    local w = user.W(hwnd)
    if w then user.post(w, 0x3B9, 1, id) end   -- MM_MCINOTIFY, MCI_NOTIFY_SUCCESSFUL
end
local function mciOpen(file)
    local bytes = dosfs.read(dosfs.full(file)) or dosfs.read(dosfs.windows .. "\\" .. (file:match("([^\\/:]+)$") or file))
    if not bytes then return nil end
    local id = mci.next
    mci.next = id + 1
    mci[id] = {bytes = bytes, file = file}
    return id
end
local function mciPlay(id, hwnd)
    local d = mci[id]
    if not d then return 257 end
    note("music " .. d.file)
    if d.bytes:sub(1, 4) == "MThd" then
        local ms = host.midi(d.bytes)
        d.timer = {hwnd = hwnd, due = host.ticks() + (ms or 0)}
    elseif host.wave then
        d.timer = {hwnd = hwnd, due = host.ticks() + (host.wave(d.bytes, false) or 0)}
    end
    return 0
end
local function mciStop(id)
    local d = mci[id]
    if d then d.timer = nil; host.midi(nil) end
    return 0
end
-- a finished tune tells its window, which starts it again
function sound.idle()
    local now = host.ticks()
    for id = 1, mci.next - 1 do
        local d = mci[id]
        if d and d.timer and now >= d.timer.due then
            local hwnd = d.timer.hwnd
            d.timer = nil
            if hwnd and hwnd ~= 0 then mciNotify(hwnd, id) end
        end
    end
end
-- MCI_OPEN 803h, CLOSE 804h, PLAY 806h, SEEK 807h, STOP 808h, PAUSE 809h, STATUS 814h
def("MMSYSTEM", 701, "mciSendCommand", "w w l p:l", function(id, msg, flags, p)
    if msg == 0x803 then
        local elem = flags & 0x200 ~= 0 and cpu.flat(rd(p + 12))
        local new = elem and mciOpen(mem.cstr(elem))
        if not new then return 275 end
        ww(p + 4, new)
    elseif msg == 0x804 then mciStop(id); mci[id] = nil
    elseif msg == 0x806 then return mciPlay(id, flags & 1 ~= 0 and p and rw(p) or 0)
    elseif msg == 0x808 or msg == 0x809 then return mciStop(id)
    elseif msg == 0x814 and p then
        local item = rd(p + 8)
        local d = mci[id]
        -- MCI_SEQ_STATUS_PORT: the MIDI Mapper; MCI_STATUS_MODE: play or stop
        wd(p + 4, item == 0x4003 and 0xFFFF or item == 4 and (d and d.timer and 526 or 525) or item == 5 and 1 or 0)
    end
    return 0
end)
def("MMSYSTEM", 706, "mciGetErrorString", "l p w", function(_, buf, n) return api.putstr(buf, "MCI error", n) end)
def("MMSYSTEM", 702, "mciSendString", "s p w h:l", function(cmd, ret, n, hwnd)
    cmd = (cmd or ""):lower()
    if ret and n > 0 then api.putstr(ret, "", n) end
    mci.names = mci.names or {}
    local verb, arg = cmd:match("^%s*(%a+)%s+(%S+)")
    if verb == "open" then
        local id = mciOpen(arg)
        if not id then return 275 end
        mci.names[cmd:match("alias%s+(%S+)") or arg] = id
        return 0
    end
    local id = mci.names[arg or ""]
    if verb == "play" then return mciPlay(id or mciOpen(arg) or 0, cmd:find("notify") and hwnd or 0) end
    if verb == "stop" or verb == "close" then return id and mciStop(id) or 0 end
    return 0
end)

def("USER", 104, "MessageBeep", "w:v", function() note("beep"); host.beep() end)

return sound
