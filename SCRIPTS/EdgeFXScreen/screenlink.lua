-- EdgeFX palette protocol v2. Slots 8..12 hold base, accent, highlight,
-- model marker and timestamp. The RGB runtime publishes the saved palette.
-- Screen only reads it.
local M = {interval = 50, timeout = 150} -- Centiseconds; expire the palette if publishing stops.
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()
local read = getShmVar
M.available = type(read) == "function"
-- Paired with TOOLS/EdgeFX/screenlink.lua (writer); slots 1..7 belong to radiotheme.lua.
local BASE, ACCENT, HIGHLIGHT, MODEL, TICK = 8, 9, 10, 11, 12
local marker = 536870912
local floor = math.floor
function M.modelKey()
    if not model or not model.getInfo then return 0 end
    local ok, info = pcall(model.getInfo)
    if not ok or type(info) ~= "table" then return 0 end
    local name = info.filename or info.name
    if type(name) ~= "string" or name == "" then return 0 end
    local h = 1
    for i = 1, #name do h = (h * 31 + string.byte(name, i)) % 16777212 end
    return h + 1
end
local function validColor(v)
    return type(v) == "number" and v >= 0 and v <= 16777215 and v == floor(v)
end
local function readPacket(now)
    local m = read(MODEL)
    if m == 0 then return 0 end
    if type(m) ~= "number" or m <= marker then return nil end
    local t = read(TICK)
    if not time.valid(t) or not time.valid(now) then return nil end
    local age = time.elapsed(now, t)
    if age < 0 or age > M.timeout then return nil end
    return m, read(BASE), read(ACCENT), read(HIGHLIGHT)
end
function M.receive(key, now)
    if not M.available or key == 0 then return nil end
    local ok, m, b, a, h = pcall(readPacket, now)
    -- A failed poll clears this widget's palette. Keep the shared reader
    -- available so each widget can retry on its next scheduled poll.
    if not ok or m == nil then return nil end
    -- Only an unset marker warrants waiting for the first publication.
    if m == 0 then return nil, nil, nil, true end
    if key == nil then key = M.modelKey() end
    -- Adding a float key to the marker loses low bits on Lua32.
    key = type(key) == "number" and math.tointeger(key)
    if not key or key < 1 or key > 16777212 or m ~= marker + key then return nil end
    if not validColor(b) or not validColor(a) or not validColor(h) then return nil end
    return b, a, h
end
return M
