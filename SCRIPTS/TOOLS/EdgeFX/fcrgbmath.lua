local M = {}
local floor, min, max = math.floor, math.min, math.max
local function byte(v)
    return type(v) == "number" and v % 1 == 0 and v >= 0 and v <= 255
end
function M.bytes(a)
    if type(a) ~= "table" then return false end
    for i = 1, #a do
        if not byte(a[i]) then return false end
    end
    return true
end
function M.equal(a, b)
    if not a or not b or #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end
function M.copy(a)
    local b = {}
    for i = 1, #a do b[i] = a[i] end
    return b
end
function M.hsv(a, slot)
    local i = slot * 4 + 1
    return a[i] + a[i + 1] * 256, a[i + 2], a[i + 3]
end
function M.palette(a)
    if not M.bytes(a) or #a ~= 64 then return false end
    for slot = 0, 15 do
        if M.hsv(a, slot) > 359 then return false end
    end
    return true
end
function M.rgb(h, s, v)
    if s == 255 then return v, v, v end
    local low = (s * v) // 256
    local mid = low + ((v - low) * (h % 60)) // 60
    local down = low + ((v - low) * (60 - h % 60)) // 60
    local sector = h // 60
    if sector == 0 then
        return v, mid, low
    elseif sector == 1 then
        return down, v, low
    elseif sector == 2 then
        return low, v, mid
    elseif sector == 3 then
        return low, down, v
    elseif sector == 4 then
        return mid, low, v
    else
        return v, low, down
    end
end
function M.nearest(r, g, b)
    assert(byte(r) and byte(g) and byte(b), "Invalid RGB888 source")
    local high, mid, low, sector, reverse
    if r >= g and g >= b then
        high, mid, low, sector, reverse = r, g, b, 0, false
    elseif g >= r and r >= b then
        high, mid, low, sector, reverse = g, r, b, 1, true
    elseif g >= b and b >= r then
        high, mid, low, sector, reverse = g, b, r, 2, false
    elseif b >= g and g >= r then
        high, mid, low, sector, reverse = b, g, r, 3, true
    elseif b >= r and r >= g then
        high, mid, low, sector, reverse = b, r, g, 4, false
    else
        high, mid, low, sector, reverse = r, b, g, 5, true
    end
    if high == low then return 0, 255, high end
    local best, bh, bs, bv
    local function candidate(v, s, t)
        local h = (sector * 60 + (reverse and 60 - t or t)) % 360
        local rr, gg, bb = M.rgb(h, s, v)
        local d = (rr - r) ^ 2 + (gg - g) ^ 2 + (bb - b) ^ 2
        if not best or d < best or (d == best and (h < bh or (h == bh and (s < bs or (s == bs and v < bv))))) then
            best, bh, bs, bv = d, h, s, v
        end
    end
    local s = min(254, floor(low * 256 / high + 0.5))
    local base = (s * high) // 256
    candidate(high, s, max(0, min(60, floor((mid - base) * 60 / (high - base) + 0.5))))
    local radius = floor(math.sqrt(best))
    -- Any closer RGB must have its high/low channels inside this error radius.
    for v = max(1, high - radius), min(255, high + radius) do
        for l = max(0, low - radius), min(v - 1, low + radius) do
            local sat = (l * 256 + v - 1) // v
            if sat <= 254 and (sat * v) // 256 == l then
                local t = max(0, min(60, ((mid - l) * 60) // (v - l)))
                candidate(v, sat, t)
                if t < 60 then
                    candidate(v, sat, t + 1)
                end
            end
        end
    end
    local gray = floor((r + g + b) / 3 + 0.5)
    candidate(gray, 255, 0)
    -- Preserve RGB tie-breaking, then encode any winning gray like an exact gray.
    return bs == 255 and 0 or bh, bs, bv
end
return M
