local floor = math.floor
local rgb = lcd.RGB
local M = {}
function M.shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end
-- Match shade rounding, then measure the color the RGB565 display can show.
local function linear(v, maximum)
    v = floor(v * 255 / maximum + .5) / 255
    if v <= .04045 then return v / 12.92 end
    return ((v + .055) / 1.055) ^ 2.4
end
local function luminance(r, g, b, percent)
    return .2126 * linear(((r * percent + 50) // 100) >> 3, 31)
        + .7152 * linear(((g * percent + 50) // 100) >> 2, 63)
        + .0722 * linear(((b * percent + 50) // 100) >> 3, 31)
end
local PRIMARY_PEAK = 76
local function foreground(p, minimum)
    local r, g, b = p >> 16, (p >> 8) & 255, p & 255
    if luminance(r, g, b, PRIMARY_PEAK) >= minimum then return p end

    -- Raise brightness at the same hue. Only saturated dark colors such
    -- as pure blue need a further tint towards white.
    local scale = 255 / math.max(r, g, b)
    local endR, endG, endB = floor(r * scale + .5), floor(g * scale + .5), floor(b * scale + .5)
    if luminance(endR, endG, endB, PRIMARY_PEAK) < minimum then
        r, g, b = endR, endG, endB
        endR, endG, endB = 255, 255, 255
    end
    -- Eight bisections find the first passing shade among 256 candidates.
    local low, high, best = 0, 256, (endR << 16) | (endG << 8) | endB
    for _ = 1, 8 do
        local mid = (low + high) // 2
        local red = r + ((endR - r) * mid + 128) // 256
        local green = g + ((endG - g) * mid + 128) // 256
        local blue = b + ((endB - b) * mid + 128) // 256
        if luminance(red, green, blue, PRIMARY_PEAK) >= minimum then
            high, best = mid, (red << 16) | (green << 8) | blue
        else
            low = mid
        end
    end
    return best
end
function M.create(b, a)
    local primary = b ~= 0 and b or a
    local accent = a ~= 0 and a or b
    if primary ~= 0 then
        -- 3:1 even at the primary ramp's 76% peak against an 8% Base
        -- clear (Hyperspace, Angel). Leave depth and trail fades intact.
        local background = luminance(b >> 16, (b >> 8) & 255, b & 255, 8)
        local minimum = 3 * (background + .05) - .05
        local same = primary == accent
        primary = foreground(primary, minimum)
        accent = same and primary or foreground(accent, minimum)
    end
    -- Keep both inputs for packet validation and raw Base for backgrounds.
    -- LCD highlight is derived, never the configured LED highlight.
    return {base = b, sourceAccent = a, primary = primary, accent = accent, highlight = accent,
        shade = M.shade, ramp = M.ramp}
end
-- Three discrete roles, shaded within each band, not mixed across hues.
function M.ramp(t, i)
    if i <= 3 then return M.shade(t.primary, 22 + i * 18, 100) end
    if i <= 6 then return M.shade(t.accent, 48 + (i - 3) * 16, 100) end
    return M.shade(t.highlight, i == 7 and .75 or 1)
end
return M
