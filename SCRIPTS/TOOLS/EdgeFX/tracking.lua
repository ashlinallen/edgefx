-- Shared stick geometry for both renderers and the alignment test.
local M = {}
local abs, sqrt, min = math.abs, math.sqrt, math.min
local atan2 = math.atan2 or math.atan
local function source(name)
    local f = getFieldInfo and getFieldInfo(name)
    return type(f) == "table" and f.id or name
end
function M.sources(mode, build)
    if build and build.a and build.mode == mode then
        return build.a, build.v, build.r, build.u
    end
    local requested = mode
    if mode == 0 then
        mode = getStickMode and getStickMode() or 2
    end
    local swapped = mode == 3 or mode == 4
    local rightThrottle = mode == 1 or mode == 3
    local a, v, r, u = source(swapped and "rud" or "ail"), source(rightThrottle and "thr" or "ele"),
        source(swapped and "ail" or "rud"), source(rightThrottle and "ele" or "thr")
    if build then
        build.mode, build.a, build.v, build.r, build.u = requested, a, v, r, u
    end
    return a, v, r, u
end
-- Symmetric 2% axial deadband; rescale the remaining range continuously.
-- The existing 10% radial activation threshold is retained.
function M.axis(x)
    local a = abs(x)
    if a <= 20.48 then return 0 end
    return (x < 0 and -1 or 1) * (a - 20.48) / 1003.52
end
-- Positive offset advances the logical LED index, not necessarily clockwise.
function M.geometry(h, v, offset)
    local m = h * h + v * v
    if m < 0.01 then return 0, 0 end
    return min(1, sqrt(m)), (atan2(v, h) * 1.5915494309189535 + offset) % 10
end
-- One shared immutable table for the active width. Existing renderers keep
-- their table on rebuild; the module does not cache every editor setting.
-- Distance is measured in LED spacings. Width changes sigma, not peak gain.
local cachedWidth, cachedWeights, cachedCutoff
function M.gaussian(width)
    width = width or 100 -- compatibility for direct callers without applyPower
    if width ~= cachedWidth then
        local sigma = width / 100
        local cutoff = min(5.0625, 3 * sigma)
        local weights = {}
        for i = 0, math.ceil(cutoff * 16) do
            weights[i] = math.exp(-0.5 * (i / 16 / sigma) ^ 2)
        end
        cachedWidth, cachedWeights, cachedCutoff = width, weights, cutoff
    end
    return cachedWeights, cachedCutoff
end
return M
