-- Shared gimbal sampler. Read-only, one sample per scheduled motion update.
local M = {}
local abs = math.abs
local read = getValue or function() return nil end
local function source(name)
    local f = getFieldInfo and getFieldInfo(name)
    return type(f) == "table" and f.id or name
end
local function raw(id)
    local v = read(id)
    if type(v) ~= "number" or v ~= v then return nil end
    if v <= -1024 then return -1024 end
    if v >= 1024 then return 1024 end
    return v
end
local function relativeThrottle(s, v)
    -- Arc Gap needs the whole travel, even when the relative axis saturates.
    s.throttlePosition = v or s.throttle
    -- Wait for a valid reference. Later dropouts use the normal release smoothing.
    if v == nil then return 0 end
    if s.throttle == nil then s.throttle = v end
    return v - s.throttle
end
function M.create()
    local mode = getStickMode and getStickMode() or 2
    local swap = mode == 3 or mode == 4
    local right = mode == 1 or mode == 3
    return {lxid = source(swap and "ail" or "rud"), lyid = source(right and "ele" or "thr"),
        rxid = source(swap and "rud" or "ail"), ryid = source(right and "thr" or "ele"),
        right = right, lx = 0, ly = 0, rx = 0, ry = 0}
end
local function smooth(v, rawValue, gain, k)
    local a = abs(rawValue or 0)
    local target = 0
    if a > 40.96 then
        -- Relative throttle can cover twice the normal axis range.
        target = a >= 1024 and gain or (a - 40.96) / 983.04 * gain
        if rawValue < 0 then target = -target end
    elseif v == 0 then
        return 0
    end
    v = v + (target - v) * k
    if target == 0 and abs(v) < .005 then return 0 end
    return v
end
function M.sample(s, mode, sensitivity)
    local lx, ly, rx, ry = raw(s.lxid), raw(s.lyid), raw(s.rxid), raw(s.ryid)
    if s.right then
        ry = relativeThrottle(s, ry)
    else
        ly = relativeThrottle(s, ly)
    end
    local gain = sensitivity * (mode == 1 and .35 or 1)
    local k = mode == 1 and .40 or .80
    s.gain, s.response = gain, k
    -- Keep sampling and updating throttle at rest. Only bypass smoothing
    -- inside the same 4% dead zone once every axis has finished releasing.
    local limit = 40.96
    if s.lx == 0 and s.ly == 0 and s.rx == 0 and s.ry == 0
        and abs(lx or 0) <= limit and abs(ly or 0) <= limit
        and abs(rx or 0) <= limit and abs(ry or 0) <= limit then return nil end
    s.lx = smooth(s.lx, lx, gain, k)
    s.ly = smooth(s.ly, ly, gain, k)
    s.rx = smooth(s.rx, rx, gain, k)
    s.ry = smooth(s.ry, ry, gain, k)
    if s.lx == 0 and s.ly == 0 and s.rx == 0 and s.ry == 0 then return nil end
    return s
end
return M
