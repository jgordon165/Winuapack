-- The 80x87: what Microsoft C and Visual Basic-era programs use of it. The
-- registers are Lua doubles (the chip's are 80 bits wide: the last few bits
-- of an extended value are lost, which no game here can see).
--
-- x86.lua turns every D8..DF instruction into one call:
--   H.FPU(op, reg, rm, at)      at = the operand's linear address, or nil
-- (registers) and handles FNSTSW AX itself.

local x87 = {cw = 0x037F, sw = 0, top = 0}
local rb, rw, rd, wb, ww, wd = mem.rb, mem.rw, mem.rd, mem.wb, mem.ww, mem.wd
local st = {[0] = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}
local used = {}
x87.st = st

local INF, NAN = math.huge, 0.0 / 0.0

local function push(v)
    x87.top = (x87.top - 1) & 7
    st[x87.top] = v
    used[x87.top] = true
end
local function pop()
    local v = st[x87.top]
    used[x87.top] = nil
    x87.top = (x87.top + 1) & 7
    return v
end
x87.push, x87.pop = push, pop
function x87.count()
    local n = 0
    for i = 0, 7 do if used[i] then n = n + 1 end end
    return n
end
function x87.reset()
    x87.cw, x87.sw, x87.top = 0x037F, 0, 0
    for i = 0, 7 do used[i] = nil end
end

-- rounding as the control word says: nearest (even), down, up, toward zero
local function round(v)
    if v ~= v or v == INF or v == -INF then return v end
    local mode = (x87.cw >> 10) & 3
    if mode == 1 then return math.floor(v) + 0.0 end
    if mode == 2 then return math.ceil(v) + 0.0 end
    if mode == 3 then return (v >= 0 and math.floor(v) or math.ceil(v)) + 0.0 end
    local f = math.floor(v) + 0.0
    local d = v - f
    if d > 0.5 or (d == 0.5 and f % 2 ~= 0) then f = f + 1 end
    return f
end
x87.round = round

local function toInt(v, bits)
    v = round(v)
    local lim = 2.0 ^ (bits - 1)
    if v ~= v or v >= lim or v < -lim then x87.sw = x87.sw | 1; return math.tointeger(-lim) or math.mininteger end
    return math.tointeger(v)
end

local function load80(at)
    local m = string.unpack("<i8", mem.read(at, 8))
    local se = rw(at + 8)
    local e = se & 0x7FFF
    if m == 0 and e == 0 then return (se & 0x8000 ~= 0) and -0.0 or 0.0 end
    local v
    if e == 0x7FFF then v = (m << 1) == 0 and INF or NAN
    else
        v = ((m >> 11) + 0.0) * 2.0 ^ 11 + (m & 0x7FF)
        local x = e - 16383 - 63
        -- in two steps, so that neither factor overflows
        local h = x // 2
        v = v * 2.0 ^ h * 2.0 ^ (x - h)
    end
    return (se & 0x8000 ~= 0) and -v or v
end
local function store80(at, v)
    local bits = string.unpack("<I8", string.pack("<d", v))
    local s = (bits >> 63) & 1
    local e, f = (bits >> 52) & 0x7FF, bits & 0xFFFFFFFFFFFFF
    local m
    if e == 0 and f == 0 then m = 0
    elseif e == 0x7FF then e, m = 0x7FFF, (1 << 63) | (f << 11)
    elseif e == 0 then
        e = 16383 - 1022
        m = f << 11
        while m > 0 do m = m << 1; e = e - 1 end   -- until the top bit is set
    else e, m = e - 1023 + 16383, (1 << 63) | (f << 11) end
    mem.write(at, string.pack("<I8", m)); ww(at + 8, (s << 15) | e)
end

local function f32(at) return (string.unpack("<f", mem.read(at, 4))) end
local function f64(at) return (string.unpack("<d", mem.read(at, 8))) end
local function i16(at) local v = rw(at); return (v >= 0x8000 and v - 0x10000 or v) + 0.0 end
local function i32(at) return (string.unpack("<i4", mem.read(at, 4))) + 0.0 end

-- condition codes: C0 0x100, C1 0x200, C2 0x400, C3 0x4000
local function compare(a, b)
    local c = 0
    if a ~= a or b ~= b then c = 0x4500 elseif a < b then c = 0x100 elseif a == b then c = 0x4000 end
    x87.sw = (x87.sw & ~0x4700) | c
end
local function div(a, b)
    if b == 0 then x87.sw = x87.sw | 4 end
    return a / b
end
local ARITH = {
    [0] = function(a, b) return a + b end, [1] = function(a, b) return a * b end,
    [4] = function(a, b) return a - b end, [5] = function(a, b) return b - a end,
    [6] = function(a, b) return div(a, b) end, [7] = function(a, b) return div(b, a) end,
}
function x87.status() return (x87.sw & ~0x3800) | (x87.top << 11) end

-- ST(0) op operand
local function arith(reg, v)
    local t = x87.top
    if reg == 2 then compare(st[t], v)
    elseif reg == 3 then compare(st[t], v); pop()
    else st[t] = ARITH[reg](st[t], v) end
end

local function saveEnv(at)
    ww(at, x87.cw); ww(at + 2, x87.status())
    local tag = 0
    for i = 0, 7 do if not used[i] then tag = tag | (3 << (2 * i)) end end
    ww(at + 4, tag); mem.fill(at + 6, 8, 0)
end
local function loadEnv(at)
    x87.cw, x87.sw = rw(at), rw(at + 2)
    x87.top = (x87.sw >> 11) & 7
    local tag = rw(at + 4)
    for i = 0, 7 do used[i] = (tag >> (2 * i)) & 3 ~= 3 or nil end
end

local MEMORY = {}
MEMORY[0xD8] = function(reg, at) arith(reg, f32(at)) end
MEMORY[0xDC] = function(reg, at) arith(reg, f64(at)) end
MEMORY[0xDA] = function(reg, at) arith(reg, i32(at)) end
MEMORY[0xDE] = function(reg, at) arith(reg, i16(at)) end
local function pack32(v)
    if v == v and math.abs(v) > 3.4028234663852886e38 then v = v > 0 and INF or -INF end
    return string.pack("<f", v)
end
MEMORY[0xD9] = function(reg, at)
    if reg == 0 then push(f32(at))
    elseif reg == 2 then mem.write(at, pack32(st[x87.top]))
    elseif reg == 3 then mem.write(at, pack32(pop()))
    elseif reg == 4 then loadEnv(at)
    elseif reg == 5 then x87.cw = rw(at)
    elseif reg == 6 then saveEnv(at)
    elseif reg == 7 then ww(at, x87.cw) else return true end
end
MEMORY[0xDB] = function(reg, at)
    if reg == 0 then push(i32(at))
    elseif reg == 2 then wd(at, toInt(st[x87.top], 32) & 0xFFFFFFFF)
    elseif reg == 3 then wd(at, toInt(pop(), 32) & 0xFFFFFFFF)
    elseif reg == 5 then push(load80(at))
    elseif reg == 7 then store80(at, pop()) else return true end
end
MEMORY[0xDD] = function(reg, at)
    if reg == 0 then push(f64(at))
    elseif reg == 2 then mem.write(at, string.pack("<d", st[x87.top]))
    elseif reg == 3 then mem.write(at, string.pack("<d", pop()))
    elseif reg == 4 then
        loadEnv(at)
        for i = 0, 7 do st[(x87.top + i) & 7] = load80(at + 14 + 10 * i) end
    elseif reg == 6 then
        saveEnv(at)
        for i = 0, 7 do store80(at + 14 + 10 * i, st[(x87.top + i) & 7]) end
        x87.reset()
    elseif reg == 7 then ww(at, x87.status()) else return true end
end
MEMORY[0xDF] = function(reg, at)
    if reg == 0 then push(i16(at))
    elseif reg == 2 then ww(at, toInt(st[x87.top], 16) & 0xFFFF)
    elseif reg == 3 then ww(at, toInt(pop(), 16) & 0xFFFF)
    elseif reg == 4 then      -- packed decimal: 18 digits and a sign
        local v = 0.0
        for i = 8, 0, -1 do local b = rb(at + i); v = v * 100 + (b >> 4) * 10 + (b & 15) end
        push(rb(at + 9) & 0x80 ~= 0 and -v or v)
    elseif reg == 5 then push((string.unpack("<i8", mem.read(at, 8))) + 0.0)
    elseif reg == 6 then
        local v = round(pop())
        wb(at + 9, v < 0 and 0x80 or 0)
        v = math.tointeger(math.abs(v)) or 0
        for i = 0, 8 do local d = v % 100; wb(at + i, ((d // 10) << 4) | (d % 10)); v = v // 100 end
    elseif reg == 7 then mem.write(at, string.pack("<i8", toInt(pop(), 64)))
    else return true end
end

local CONST = {[0] = 1.0, math.log(10, 2), 1 / math.log(2), math.pi, math.log(2, 10), math.log(2), 0.0}

local function trunc(v) return v >= 0 and math.floor(v) or math.ceil(v) end

local D9 = {
    [0x20] = function(t) st[t] = -st[t] end,
    [0x21] = function(t) st[t] = math.abs(st[t]) end,
    [0x24] = function(t) compare(st[t], 0.0) end,
    [0x25] = function(t)                                   -- fxam
        local v = st[t]
        local neg = string.pack(">d", v):byte(1) >= 0x80
        local c
        if not used[t] then c = 0x4100 elseif v ~= v then c = 0x100
        elseif v == INF or v == -INF then c = 0x500 elseif v == 0 then c = 0x4000 else c = 0x400 end
        x87.sw = (x87.sw & ~0x4700) | c | (neg and 0x200 or 0)
    end,
    [0x30] = function(t) st[t] = 2.0 ^ st[t] - 1 end,
    [0x31] = function() local x = pop(); local t = x87.top; st[t] = st[t] * math.log(x, 2) end,
    [0x32] = function(t) st[t] = math.tan(st[t]); push(1.0); x87.sw = x87.sw & ~0x400 end,
    [0x33] = function() local x = pop(); local t = x87.top; st[t] = math.atan(st[t], x) end,
    [0x34] = function(t)                                   -- fxtract
        local v = st[t]
        if v == 0 then st[t] = -INF; push(v) return end
        local e = math.floor(math.log(math.abs(v), 2))
        st[t] = e + 0.0
        push(v / 2.0 ^ e)
    end,
    [0x36] = function() x87.top = (x87.top - 1) & 7 end,
    [0x37] = function() x87.top = (x87.top + 1) & 7 end,
    [0x38] = function(t)                                   -- fprem
        local a, b = st[t], st[(t + 1) & 7]
        local q = math.abs(trunc(a / b))
        st[t] = math.fmod(a, b)
        q = math.tointeger(q) or 0
        x87.sw = (x87.sw & ~0x4700) | (q & 1 ~= 0 and 0x200 or 0) | (q & 2 ~= 0 and 0x4000 or 0) | (q & 4 ~= 0 and 0x100 or 0)
    end,
    [0x39] = function() local x = pop(); local t = x87.top; st[t] = st[t] * math.log(x + 1, 2) end,
    [0x3A] = function(t) if st[t] < 0 then x87.sw = x87.sw | 1 end; st[t] = math.sqrt(st[t]) end,
    [0x3B] = function(t) local v = st[t]; st[t] = math.sin(v); push(math.cos(v)); x87.sw = x87.sw & ~0x400 end,
    [0x3C] = function(t) st[t] = round(st[t]) end,
    [0x3D] = function(t) st[t] = st[t] * 2.0 ^ trunc(st[(t + 1) & 7]) end,
    [0x3E] = function(t) st[t] = math.sin(st[t]); x87.sw = x87.sw & ~0x400 end,
    [0x3F] = function(t) st[t] = math.cos(st[t]); x87.sw = x87.sw & ~0x400 end,
}
D9[0x35] = D9[0x38]

local function registers(op, reg, rm)
    local t = x87.top
    local i = (t + rm) & 7
    if op == 0xD8 then arith(reg, st[i])
    elseif op == 0xD9 then
        if reg == 0 then push(st[i])
        elseif reg == 1 then st[t], st[i] = st[i], st[t]; used[i] = true
        elseif reg == 2 then return
        elseif reg == 5 then if rm == 7 then return true end push(CONST[rm])
        else
            local f = D9[(reg << 3) | rm]
            if not f then return true end
            f(t)
        end
    elseif op == 0xDA then
        if reg == 5 and rm == 1 then compare(st[t], st[i]); pop(); pop() else return true end
    elseif op == 0xDB then
        if reg == 4 then
            if rm == 2 then x87.sw = 0 elseif rm == 3 then x87.reset() end   -- fclex, finit
        else return true end
    elseif op == 0xDC or op == 0xDE then
        if op == 0xDE and reg == 3 then compare(st[t], st[(t + 1) & 7]); pop(); pop()
        elseif reg == 2 then compare(st[t], st[i]); if op == 0xDE then pop() end
        elseif reg == 3 then compare(st[t], st[i]); pop()
        else
            -- the reversed forms are the other way round with ST(i) as the destination
            local a, b = st[i], st[t]
            local r
            if reg == 0 then r = a + b elseif reg == 1 then r = a * b
            elseif reg == 4 then r = b - a elseif reg == 5 then r = a - b
            elseif reg == 6 then r = div(b, a) else r = div(a, b) end
            st[i] = r
            if op == 0xDE then pop() end
        end
    elseif op == 0xDD then
        if reg == 0 then used[i] = nil
        elseif reg == 2 then st[i] = st[t]; used[i] = true
        elseif reg == 3 then st[i] = st[t]; used[i] = true; pop()
        elseif reg == 4 then compare(st[t], st[i])
        elseif reg == 5 then compare(st[t], st[i]); pop() else return true end
    else return true end
end

function x87.exec(op, reg, rm, at)
    local bad
    if at then bad = MEMORY[op](reg, at) else bad = registers(op, reg, rm) end
    if bad then error(string.format("x87 instruction %02X /%d %d is not supported", op, reg, rm), 0) end
end

return x87
