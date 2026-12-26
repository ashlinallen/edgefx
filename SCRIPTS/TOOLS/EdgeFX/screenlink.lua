-- EdgeFX palette protocol v2. Slots 8..12 hold base, accent, highlight,
-- model marker and timestamp. The RGB runtime publishes the saved palette.
-- Screen only reads it.
local M = {interval = 50}
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()
local read, write = getShmVar, setShmVar
M.available = type(read) == "function" and type(write) == "function"
-- Paired with EdgeFX Screen/screenlink.lua (read-only reader); slots 1..7 belong to radiotheme.lua.
local BASE, ACCENT, HIGHLIGHT, MODEL, TICK = 8, 9, 10, 11, 12
local marker = 536870912
local floor = math.floor
function M.pack(r, g, b)
    return r * 65536 + g * 256 + b
end
local function validColor(v)
    return type(v) == "number" and v >= 0 and v <= 16777215 and v == floor(v)
end
local function modelMarker(key)
    -- Adding a float key to the marker loses low bits on Lua32.
    key = type(key) == "number" and math.tointeger(key)
    if key and key >= 1 and key <= 16777212 then return marker + key end
end
local ownedM, ownedT, ownedB, ownedA, ownedH
local function ours(m, t, b, a, h)
    if ownedM then return m == ownedM and t == ownedT and b == ownedB and a == ownedA and h == ownedH end
    -- Accept an empty mailbox, or a valid packet bearing our protocol marker
    -- from an earlier runtime instance. This is cooperative, not isolation.
    if m == 0 and t == 0 and b == 0 and a == 0 and h == 0 then return true end
    return type(m) == "number" and m > marker and m <= marker + 16777212 and m == floor(m)
        and time.valid(t)
        and validColor(b) and validColor(a) and validColor(h)
end
local function readPacket()
    return read(MODEL), read(TICK), read(BASE), read(ACCENT), read(HIGHLIGHT)
end
-- EdgeTX callbacks are serial. Track the attempted write without allocating
-- a packet on each heartbeat. A throwing setter may have changed its slot.
local step
local function writePacket(m, t, b, a, h)
    step = 0
    write(MODEL, 0)
    step = 1
    write(BASE, b)
    step = 2
    write(ACCENT, a)
    step = 3
    write(HIGHLIGHT, h)
    step = 4
    write(TICK, t)
    if m ~= 0 then
        step = 5
        write(MODEL, m)
    end
end
local function matches(index, live, old, new)
    return (step <= index and live == old) or (step >= index and live == new)
end
local function rollback(oldM, oldT, oldB, oldA, oldH, m, t, b, a, h)
    local lm, lt, lb, la, lh = readPacket()
    -- Only the failed slot may be either old or new. Leave any other
    -- mismatch alone, even if it looks like a valid protocol packet.
    if lm ~= 0 and (step ~= 5 or lm ~= m) then return end
    if not matches(1, lb, oldB, b) or not matches(2, la, oldA, a)
        or not matches(3, lh, oldH, h) or not matches(4, lt, oldT, t) then return end
    if lm ~= 0 then write(MODEL, 0) end
    if lb ~= oldB then write(BASE, oldB) end
    if la ~= oldA then write(ACCENT, oldA) end
    if lh ~= oldH then write(HIGHLIGHT, oldH) end
    if lt ~= oldT then write(TICK, oldT) end
    if oldM ~= 0 then write(MODEL, oldM) end
end
local function update(m, t, b, a, h, clearMarker)
    local ok, oldM, oldT, oldB, oldA, oldH = pcall(readPacket)
    if not ok then
        M.available = false
        return false
    end
    if clearMarker and oldM ~= clearMarker then return false end
    if not ours(oldM, oldT, oldB, oldA, oldH) then
        if not clearMarker then M.available = false end
        return false
    end
    if not pcall(writePacket, m, t, b, a, h) then
        M.available = false
        pcall(rollback, oldM, oldT, oldB, oldA, oldH, m, t, b, a, h)
        return false
    end
    ownedM, ownedT, ownedB, ownedA, ownedH = m, t, b, a, h
    return true
end
function M.send(key, b, a, h, now)
    local m = modelMarker(key)
    if not M.available or not m then return false end
    if not validColor(b) or not validColor(a) or not validColor(h)
        or not time.valid(now) then
        return false
    end
    return update(m, time.normalize(now), b, a, h)
end
function M.clear(key)
    local m = modelMarker(key)
    if not M.available or not m then return end
    update(0, 0, 0, 0, 0, m)
end
return M
