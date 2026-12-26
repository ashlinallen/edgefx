-- One RGB565 solver for all Base, Accent and Highlight triplets.
-- No settings mutation, native-color writes, file IO or shared-memory access.
local red, green, blue, rims = assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/themecolorsdata.lua", "tx"))()
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local WHITE = 0xFFFFFF
local LOW, HIGH = .175, 1.05 / 4.5 - .05 -- 4.5:1 against both black and white.

-- Offline weighted linear-light channels, quantized as the RGB565 panel.
-- No exponentiation, LUT construction or retained per-palette cache at runtime.
local function lum(c)
    return red[c >> 19] + green[(c >> 10) & 63] + blue[(c >> 3) & 31]
end
local function pack(r, g, b)
    return (r << 16) | (g << 8) | b
end
local function mix(a, b, t, divisor)
    divisor = divisor or 1
    local r, g, v = a >> 16, (a >> 8) & 255, a & 255
    return pack(floor(r + ((b >> 16) - r) * t / divisor + .5),
        floor(g + (((b >> 8) & 255) - g) * t / divisor + .5),
        floor(v + ((b & 255) - v) * t / divisor + .5))
end
local function ratio(c, n, d)
    local half = d // 2
    return pack(((c >> 16) * n + half) // d, (((c >> 8) & 255) * n + half) // d, ((c & 255) * n + half) // d)
end
local function scale(c, t)
    return pack(floor((c >> 16) * t + .5), floor(((c >> 8) & 255) * t + .5), floor((c & 255) * t + .5))
end
-- A panel step can skip the whole text band. Try moving one channel
-- from either endpoint, keeping the smallest change in RGB888. A blue
-- step spans less than the width of the band even at full intensity.
local function repair(c, light, channel, shift, bits, limit, up, best, cost)
    local old = (c >> shift) & 255
    local index = old >> bits
    local rest = light - channel[index]
    local left, right = 0, limit
    if up then left = index + 1 else right = index - 1 end
    if left > right then return best, cost end
    while left < right do
        local mid = (left + right) // 2
        if up then
            if rest + channel[mid] < LOW then left = mid + 1 else right = mid end
        else
            if rest + channel[mid + 1] <= HIGH then left = mid + 1 else right = mid end
        end
    end
    local delta = (up and (left << bits) or (((left + 1) << bits) - 1)) - old
    if abs(delta) >= cost then return best, cost end
    local trial = c + (delta << shift)
    local value = lum(trial)
    if value >= LOW and value <= HIGH then return trial, abs(delta) end
    return best, cost
end
local function adjust(c, up, best, cost)
    local light = lum(c)
    best, cost = repair(c, light, red, 16, 3, 31, up, best, cost)
    best, cost = repair(c, light, green, 8, 2, 63, up, best, cost)
    return repair(c, light, blue, 0, 3, 31, up, best, cost)
end
-- Project along the source hue toward black or white. Start at the
-- actual input so a color already in range survives byte-for-byte.
local function project(c, low)
    local value = lum(c)
    if value >= low and value <= HIGH then return c end
    local threshold = value < low and low or HIGH
    -- Raise value before reducing saturation. Only mix toward white
    -- once the strongest channel is at full intensity.
    if value < low then
        local peak = max(c >> 16, (c >> 8) & 255, c & 255)
        c = peak == 0 and WHITE or ratio(c, 255, peak)
        value = lum(c)
        if value >= low and value <= HIGH then return c end
    end
    local brighten = value < low
    local lo, hi = 0, 1
    for _ = 1, 10 do
        local mid = (lo + hi) / 2
        local test = brighten and mix(c, WHITE, mid) or scale(c, mid)
        if lum(test) < threshold then lo = mid else hi = mid end
    end
    local lower = brighten and mix(c, WHITE, lo) or scale(c, lo)
    local upper = brighten and mix(c, WHITE, hi) or scale(c, hi)
    if lum(lower) >= low and lum(lower) <= HIGH then return lower end
    if lum(upper) <= HIGH then return upper end
    -- Only the narrow text band can be skipped. The slider band is
    -- wider than a simultaneous step in all three channels.
    local best, cost = adjust(lower, true, nil, 256)
    best = adjust(upper, false, best, cost)
    return best
end
local function band(c)
    return project(c, LOW)
end
-- Keep the checked fill below its ceiling or the edit track above its floor.
local function darken(c, threshold, above)
    if lum(c) <= threshold then return c end
    local lo, hi = 0, 1
    for _ = 1, 9 do
        local mid = (lo + hi) / 2
        if lum(scale(c, mid)) <= threshold then
            lo = mid
        else
            hi = mid
        end
    end
    return scale(c, above and hi or lo)
end
local function hue(c)
    local r, g, b = c >> 16, (c >> 8) & 255, c & 255
    local hi, lo = max(r, g, b), min(r, g, b)
    local delta = hi - lo
    if delta == 0 then return 0, 0 end
    local h
    if hi == r then
        h = ((g - b) / delta) % 6
    elseif hi == g then
        h = (b - r) / delta + 2
    else
        h = (r - g) / delta + 4
    end
    return h * 60, delta / hi
end
local function apart(a, b)
    local ah, as = hue(a)
    local bh, bs = hue(b)
    local distance = abs(ah - bh)
    return min(distance, 360 - distance) >= 30 and min(as, bs) >= .15
end
-- Find the closest panel tint to a pale version of the header.
-- Every candidate doubles as timer ink on its three warning backgrounds.
local function timer(primary)
    local peak = max(primary >> 16, (primary >> 8) & 255, primary & 255)
    local target = mix(ratio(primary, 255, peak), WHITE, 85, 100)
    local r, g, b = target >> 16, (target >> 8) & 255, target & 255
    local best, cost = nil, 256 * 256 * 3
    for i = 1, #rims do
        local c = rims[i][1]
        local dr, dg, db = (c >> 16) - r, ((c >> 8) & 255) - g, (c & 255) - b
        local distance = dr * dr + dg * dg + db * db
        if distance < cost then best, cost = rims[i], distance end
    end
    -- Keep warnings warm, shifting away from a red or orange header.
    local h, s = hue(primary)
    local column = 2
    if s >= .15 and (h < 15 or h >= 345) then
        column = 3
    elseif s >= .15 and h < 55 then
        column = 4
    end
    return best[1], best[column]
end
local function derive(base, accent, highlight)
    -- Preserve a small source tint below the first native panel step.
    local peak = max(base >> 16, (base >> 8) & 255, base & 255)
    local ground = peak == 0 and 0 or (peak <= 16 and ratio(base, 18, 100) or ratio(base, 3, peak))
    local primary = band(base == 0 and accent or base)
    local body = band(mix(primary, 0xC8C8C8, 70, 100))
    local focus = base == accent and primary or band(accent)
    if highlight ~= accent and highlight ~= base and not apart(focus, primary) then
        local alternative = band(highlight)
        if apart(alternative, primary) then
            focus = alternative
        end
    end
    local border, warning = timer(primary)
    -- Keep disabled text near neutral. Stronger tints lose page contrast
    -- under simulated red or green vision loss.
    local disabled = band(mix(primary, 0x777777, 98, 100))
    local edit = project(highlight, .10)
    -- EdgeTX changes only the track on ENTER. Compare the actual panel
    -- bits and keep 3:1 against the black page when separating the states.
    if (focus ~ edit) & 0xF8FCF8 == 0 then
        edit = darken(edit, .10, true)
        -- A single green step improves page contrast under red vision
        -- loss. Take it only if the transition still reaches 1.4:1.
        local brighter = edit + 0x000400
        if lum(brighter) + .05 <= (lum(focus) + .05) / 1.4 then edit = brighter end
    end
    return { body, WHITE, mix(primary, ground, 35, 100), primary, border, ground,
        focus, edit, darken(accent, (lum(body) + .05) / 4.5 - .05),
        warning, disabled, ground, WHITE }
end
local lastBase, lastAccent, lastHighlight, lastColors
return function(c)
    local base = pack(c[2], c[3], c[4])
    local accent = pack(c[5], c[6], c[7])
    local highlight = pack(c[8], c[9], c[10])
    if base ~= lastBase or accent ~= lastAccent or highlight ~= lastHighlight then
        lastColors = derive(base, accent, highlight)
        lastBase, lastAccent, lastHighlight = base, accent, highlight
    end
    local result = {}
    for i = 1, 13 do result[i] = lastColors[i] end
    return result
end
