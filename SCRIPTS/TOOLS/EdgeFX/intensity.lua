-- Perceptual output curve for uncalibrated RGB LED drive values.
-- Treat the peak of the composed RGB vector as an intensity proxy, not
-- measured luminance. Scale the whole vector by one factor to retain hue.
-- Linear mode bypasses this module entirely. No per-frame exponentiation.
local floor, max, min = math.floor, math.max, math.min
local exponents = { 1, 1.6, 2.2 } -- Vivid, Accurate, Moody
local lastCurve, lastPacker

local function create(curve)
    if lastPacker and lastCurve == curve then return lastPacker end
    local gamma = exponents[curve] or 1
    local factors = { [0] = 0 }
    for i = 1, 255 do
        factors[i] = (i / 255) ^ (gamma - 1)
    end

    local function pack(r, g, b)
        local peak = max(r, g, b)
        if peak <= 0 then return 0 end
        -- One shared scalar, with at most half a drive level of index error.
        -- Inputs are already composed, limited and scaled by brightness.
        local factor = factors[min(255, floor(peak + .5))]
        return floor(r * factor + .5) * 65536
            + floor(g * factor + .5) * 256
            + floor(b * factor + .5)
    end

    -- The module retains only its last constructed curve. Existing renderers
    -- retain their own closures as needed; unused curves can be collected.
    lastCurve, lastPacker = curve, pack
    return pack
end

return { create = create }
