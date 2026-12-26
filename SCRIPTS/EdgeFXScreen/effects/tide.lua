-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local getDateTime = context and context.getDateTime or getDateTime
local getTime = context and context.getTime or getTime
local getValue = context and context.getValue or getValue
-- ID 85. Tide: the sea is your radio, and nothing says so.
-- Three real channels, each wearing a natural costume:
--   the waterline is the TX battery (full pack = high water; it ebbs as you fly);
--   the weather is the link: a strong link is a calm sea, a fraying link raises a storm
--   (bigger, faster, crossing swells, whitecaps), and no link at all is flat glass,
--   nobody out there;
--   the radio clock drives a stylized sky with a fixed noon solar transit
--   and an estimated lunar phase.
-- Dotted sun shafts by day and moon reflections at night.
-- A buoy rides the swell, tilting with the slope, light blinking.
-- No labels. Hold SF to see the numbers: a tide gauge appears on the right edge.
-- Sticks: right X = current (drift speed), right Y = how far you're looking down.
-- Deliberate exception to the "use dt, don't add a clock or poll inputs" guidance: the clock, telemetry and SF are the data.
local floor, min, max, sin, cos, pi, abs, random = math.floor, math.min, math.max, math.sin, math.cos, math.pi, math.abs, math.random
local line, fill, tri, disc, text, rgb = lcd.drawLine, lcd.drawFilledRectangle, lcd.drawFilledTriangle, lcd.drawFilledCircle, lcd.drawText, lcd.RGB
local font = SMLSIZE or 0
local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end
local function ax(input, k)
    return input and input[k] or 0
end
-- data layer: real radio state, nil-safe. Hold SF (momentary) to reveal the data behind a scene.
local getv, clock = getValue, getDateTime
-- Cache source IDs for this factory. Private readers and missing fields can use names.
local function source(name)
    local lookup = context and context.getFieldInfo or (not context and getFieldInfo)
    local field = lookup and lookup(name)
    local id = type(field) == "table" and field.id
    return type(id) == "number" and id > 0 and id % 1 == 0 and id or name
end
local sf, tx = source("sf"), source("tx-voltage")
local rqly, rssi = source("RQly"), source("RSSI")
local function reveal()
    return getv and (getv(sf) or 0) > 0
end
-- Reuse only the synthetic date. A working clock stays live on every advance.
local function fallbackDate(s)
    if not s.fallbackDate then
        s.fallbackDate = {year = 2026, mon = 1, day = 1, hour = 12, min = 0, sec = 0}
    end
    return s.fallbackDate
end
-- days since J2000.0 from a getDateTime table (local time, so +-half a day)
local function j2k(d)
    local y, m = d.year, d.mon;
    if m <= 2 then
        y = y - 1;
        m = m + 12
    end
    local a = floor(y / 100)
    return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + d.day + 2 - a + floor(a / 4) - 1524.5 - 2451545 + (d.hour + (d.min + (d.sec or 0) / 60) / 60) / 24
end
-- moon age 0..1 (0 new, .5 full) from the 2000-01-06 18:14 UT new moon
local function moonAge(days)
    return ((days - 5.2597) / 29.530588853) % 1
end
-- The age comes from the radio date and time on every advance. Each size
-- gets a fresh state, so a phase is enough to identify the lit scanlines.
local function updateMoon(s, age)
    local left, right, r = s.moonLeft, s.moonRight, s.moonRadius
    local k = cos(age * 2 * pi)
    for j = 0, r - 1 do
        local hw = (r * r - j * j) ^ .5
        local a, b
        if age < .5 then a, b = hw * k, hw else a, b = -hw, -hw * k end
        left[j] = b - a >= .5 and floor(a + .5) or nil
        right[j] = floor(b + .5)
    end
    s.lit = (1 - k) * .5
    s.moonPhase = age
end
local function moon(s, x, y, r)
    local left, right = s.moonLeft, s.moonRight
    disc(x, y, r, s.mdark)
    local lit = s.foam
    for j = 1 - r, r - 1 do
        local i = abs(j)
        if left[i] then line(x + left[i], y + j, x + right[i], y + j, SOLID, lit) end
    end
end
local PHASES = {
    "NEW",
    "WAXING CRESCENT",
    "FIRST QUARTER",
    "WAXING GIBBOUS",
    "FULL",
    "WANING GIBBOUS",
    "LAST QUARTER",
    "WANING CRESCENT"
}
local function phaseName(age)
    return PHASES[floor(age * 8 + .5) % 8 + 1]
end
-- 0..1 TX battery (2S Li-ion 6.6..8.4 V), nil when the radio doesn't report it
local function txBatt()
    local v = getv and getv(tx) or 0
    if v <= 0 then return nil, 0 end
    return max(0, min(1, (v - 6.6) / 1.8)), v
end
-- 0..100 link quality (ELRS RQly, else RSSI), 0 = no link
local function linkQ()
    if not getv then return 0 end
    local q = getv(rqly) or 0
    if q <= 0 then
        q = getv(rssi) or 0
    end
    return max(0, min(100, q))
end
local function measure(str)
    if lcd.sizeText then
        local ok, tw, th = pcall(lcd.sizeText, str, font)
        if ok and type(tw) == "number" and tw > 0 and tw <= #str * 64 and tw % 1 == 0
            and type(th) == "number" and th > 0 and th <= 64 and th % 1 == 0 then return tw, th end
    end
    -- A failed initial probe must still leave room when metrics recover.
    return #str * 8, 19
end
local function tag(s, x, y, dx, dy, str, tw, th)
    if not tw then tw, th = measure(str) end
    if tw <= s.w and th <= s.h then
        text(x + min(dx, s.w - tw), y + min(dy, s.h - th), str, s.foam + font)
    end
end
local D = {swell = 1, drift = 30}
local T = TUNE and TUNE.tide or D
local SEG = 20
local ticks = {"6.6", "7.0", "7.4", "7.8", "8.4"}
local function palette(s, t)
    local b, a, h = 0x2E6BFF, 0x4AE0FF, 0xF2FBFF
    if t then b, a, h = t.primary, t.accent, t.highlight end
    s.ca = a
    s.background = t and shade(t.base, .035) or BLACK
    s.water = shade(b, .3)
    s.deep = shade(b, .18)
    s.abyss = shade(b, .1)
    s.crest = shade(a, 96, 100)
    -- Foam, celestial highlights and gauge text share the full highlight.
    s.foam = shade(h, 1)
    s.shaft = shade(a, 35, 100)
    s.halo = shade(a, .3)
    s.star, s.twinkle = shade(b, 76, 100), shade(h, .75)
    s.mdark = shade(b, .14)
    s.buoy = shade(a, 1)
    s.mast = shade(a, 80, 100)
    s.skyc = s.skyc or {}
    for k = 0, 8 do s.skyc[k] = shade(b, 40 + k * 45, 1000) end
end
local function init(w, h, trails, theme)
    local s = {w = w, h = h, t = 0, x = 0, lvl = .6, storm = 0, glass = 0, wx = {}, wy = {},
        starX = {}, starY = {}, phaseOffset = {}, moonLeft = {}, moonRight = {}}
    -- At maximum storm the crossing waves reach 18 * (.6 + .4 * 1.4) < 21 px.
    -- Reserve this envelope plus space for the buoy below the lowest tide.
    local side = min(w, h)
    s.moonRadius, s.sunRadius = min(10, floor(side / 10)), min(15, floor(side / 8))
    s.phase, s.phaseCarry, s.xCarry = 0, 0, 0
    s.sky, s.skyCarry, s.timeCarry = 0, 0, 0
    local envelope = 21 * max(1, T.swell)
    s.scale = min(1, h / 240, (.24 * h - 4) / envelope, (floor(.22 * h) - 1) / envelope)
    s.travel = max(0, min(40, .24 * h - envelope * s.scale - 4))
    -- The closest voltage ticks span 0.4 V of the 1.8 V range over 30% of h.
    local _, labelHeight = measure(ticks[1])
    s.compact = w < 400 or h < 160 or h // 15 < labelHeight
    s.short = h // 3 < labelHeight
    local sw = w / SEG
    -- Keep unrounded sampling positions separate from the raster endpoints.
    -- The final three samples place the buoy and determine its slope.
    local sample = {}
    for i = 0, SEG - 1 do
        sample[i] = i * sw
        s.wx[i] = floor(sample[i] + .5)
    end
    s.wx[SEG], sample[SEG] = w - 1, w - 1
    local bu = w * .7
    sample[SEG + 1], sample[SEG + 2], sample[SEG + 3] = bu, bu + 6, bu - 6
    s.sample = sample
    for i = 1, 16 do
        s.starX[i] = floor(random() * w)
        s.starY[i] = floor(random() * h * .4)
        s.phaseOffset[i] = random() * 6.28
    end
    palette(s, theme)
    return s
end
-- Keep the current and the three independent clocks precise on Lua32.
local function step(value, amount, carry, period)
    local delta = amount + carry
    local total = value + delta
    return total % period, delta - (total - value)
end
-- sun/moon: hours 6..18 around transit map across the sky; elevation is a cosine of hour angle
local function body(s, ha)
    local e = cos(ha * 2 * pi / 24)
    return s.w * (.5 + .44 * sin(ha * 2 * pi / 24)), e
end
local function advance(s, dt, input)
    -- The two-second light and the 0.2, 0.9, 1.3 and 2.3 rad/s
    -- sky and reflection motions have different repeat intervals.
    s.t, s.timeCarry = step(s.t, dt, s.timeCarry, 10000)
    s.sky, s.skyCarry = step(s.sky, dt, s.skyCarry, 20 * pi)
    -- Refresh targets every five radio seconds. Ease toward them on every step.
    local tick = getTime and (getTime() & 0xffffffff) or floor(s.t * 100)
    local elapsed = s.sampleAt and tick - s.sampleAt
    if not elapsed or elapsed >= 500 or elapsed < 0 then
        s.sampleAt = tick
        local b, voltage = txBatt()
        local q = linkQ()
        s.voltage, s.quality = voltage, q
        s.targetLevel = b or .55
        s.targetStorm = q > 0 and (1 - q / 100) or 0
        s.targetGlass = q > 0 and 0 or 1
    end
    s.lvl = s.lvl + (s.targetLevel - s.lvl) * min(1, dt * .5)
    s.storm = s.storm + (s.targetStorm - s.storm) * min(1, dt * .3)
    s.glass = s.glass + (s.targetGlass - s.glass) * min(1, dt * .3)
    -- Integrate speed changes. All three frequencies repeat after 40 pi.
    s.phase, s.phaseCarry = step(s.phase, dt * (1 + 1.2 * s.storm), s.phaseCarry, 40 * pi)
    -- The three spatial frequencies are 300, 897 and 100 times .00006.
    local current = T.drift * (1 + 2 * s.storm) + 60 * ax(input, "rx")
    s.x, s.xCarry = step(s.x, current * dt, s.xCarry, 2 * pi / .00006)
    s.look = (s.look or 0) + (ax(input, "ry") - (s.look or 0)) * min(1, dt * 2)
    local swell = T.swell * (2 + 16 * s.storm)
    local amplitude = swell * (1 - .8 * s.glass)
    s.band = (swell + 3) * s.scale
    s.shift = s.look * s.travel
    local base = floor(s.h * (.76 - .3 * s.lvl) - s.shift + .5)
    s.base = base
    -- Share the wave phases across the surface, buoy and slope samples.
    local sample, wy, lowest = s.sample, s.wy, 0
    local x, x2, scale, storm = s.x, s.x * 1.3, s.scale, .4 + s.storm
    local t1, t2, t3, g = s.phase * .9, s.phase * 1.7, s.phase * .25, 2.5 * s.glass
    for i = 0, SEG + 3 do
        local u = sample[i]
        local pos = u + x
        local waves = .6 * sin(.018 * pos - t1)
            + .4 * sin(2.3 * .018 * (u + x2) + t2 + 1) * storm
        local glass = g
        if g ~= 0 then glass = g * sin(.006 * pos - t3) end
        local height = scale * (amplitude * waves + glass)
        if i <= SEG then
            local row = base + floor(height + .5)
            wy[i] = row
            if row > lowest then lowest = row end
        else
            wy[i] = height
        end
    end
    s.lowest = lowest
    s.by = base + wy[SEG + 1]
    s.slope = (wy[SEG + 2] - wy[SEG + 3]) / 12
    local d = clock and clock() or fallbackDate(s)
    s.d = d
    -- Compare both scalar inputs even when a clock reader reuses its table.
    local hr, age = d.hour + d.min / 60 + (d.sec or 0) / 3600, moonAge(j2k(d))
    if s.hr ~= hr or s.age ~= age then
        s.hr, s.age = hr, age
        s.sunX, s.sunElevation = body(s, hr - 12)
        local tm = (12 + age * 24.84) % 24
        s.moonX, s.moonElevation = body(s, ((hr - tm + 12) % 24) - 12)
        if s.moonElevation > -.05 and s.moonPhase ~= age then updateMoon(s, age) end
    end
end
-- Clip a dotted line to the same piecewise linear surface as the water triangles.
-- Keep contiguous spans together so passing a wave vertex doesn't restart the dots.
local function waterLine(s, x, y, ax, ay, bx, by, color)
    local low = y + s.lowest
    if ay >= low and by >= low then
        line(ax, ay, bx, by, DOTTED, color)
        return
    end
    local reverse = ax > bx
    if reverse then ax, ay, bx, by = bx, by, ax, ay end
    local dx, dy = max(1, bx - ax), by - ay
    local wx, wy = s.wx, s.wy
    local i = (ax - x) * SEG // s.w
    local u, first = x + wx[i], ax
    -- Signed distance in Y times dx. Positive means under water.
    local gap = (ay - y - wy[i]) * dx + (u - ax) * dy
    for j = i + 1, SEG do
        local v = x + wx[j]
        local nextGap = (ay - y - wy[j]) * dx + (v - ax) * dy
        local last
        if gap < 0 then
            first = nextGap >= 0 and max(ax, u + math.ceil(-gap * (v - u) / (nextGap - gap))) or nil
        elseif nextGap < 0 then
            last = min(bx, u + gap * (v - u) // (gap - nextGap))
        end
        if v >= bx and not last then last = bx end
        if first and last and first <= last then
            -- Round clipped ends toward the water and retain shaft direction.
            local a = ay + math.ceil((first - ax) * dy / dx)
            local b = ay + math.ceil((last - ax) * dy / dx)
            if reverse then line(last, b, first, a, DOTTED, color)
            else line(first, a, last, b, DOTTED, color) end
        end
        if v >= bx then break end
        u, gap = v, nextGap
    end
end
local point = lcd.drawPoint
local function draw(s, x, y)
    local w, h = s.w, s.h
    if not s.d then
        fill(x, y, w, h, s.background)
        return
    end
    local base = s.base
    local A, band = s.band, math.ceil(s.band)
    local right, bottom = x + w - 1, y + h - 1
    -- sky by sun elevation
    local sx, e = s.sunX, s.sunElevation
    local k = floor(max(0, min(8, (e + .15) * 12)) + .5)
    -- Opaque coverage through the start of the water. During strong storms
    -- preserve the former background seam below the 20-pixel sky margin.
    fill(x, y, w, base + min(20, band), s.skyc[k])
    if band > 20 then fill(x, y + base + 20, w, band - 20, s.background) end
    if abs(e) < .25 then
        fill(x, y + base - 14, w, 14, shade(s.ca, .22 * (1 - abs(e) * 4)))
    end
    if e < 0 then
        local px, py, phases = s.starX, s.starY, s.phaseOffset
        local threshold, angle = base - 30, s.sky * 1.3
        for i = 1, #px do
            if py[i] < threshold then
                point(x + px[i], y + py[i], sin(angle + phases[i]) > .6 and s.twinkle or s.star)
            end
        end
    end
    if e > -.05 then
        local r = s.sunRadius
        local sy = min(bottom - r, y + max(r, base - floor(e * base * .8)))
        sx = max(x + r, min(right - r, x + floor(sx)))
        disc(sx, sy, r, s.halo)
        disc(sx, sy, floor(r * 11 / 15), s.foam)
    end
    local mx, me = s.moonX, s.moonElevation
    if me > -.05 then
        local r = s.moonRadius
        mx = max(r, min(w - 1 - r, mx))
        local my = min(bottom - r, y + max(r, base - floor(me * base * .8)))
        moon(s, x + floor(mx), my, r)
    end
    -- water body: deep fills, then the surface band as triangle pairs, then the crest line
    local depth = h - base
    local deep, abyss = min(depth, floor(h * .22)), min(depth, floor(h * .38))
    fill(x, y + base + band, w, deep - band, s.water)
    if deep < abyss then fill(x, y + base + deep, w, abyss - deep, s.deep) end
    if abyss < depth then fill(x, y + base + abyss, w, depth - abyss, s.abyss) end
    local wx, wy = s.wx, s.wy
    local bot = y + base + band
    local x0, y0 = x, y + wy[0]
    for i = 1, SEG do
        local x1, y1 = x + wx[i], y + wy[i]
        tri(x0, y0, x1, y1, x1, bot, s.water);
        tri(x0, y0, x1, bot, x0, bot, s.water)
        x0, y0 = x1, y1
    end
    local foamAbove = s.storm > .35 and base - A * .5 or 0
    x0, y0 = x, y + wy[0]
    for i = 1, SEG do
        local x1, y1 = x + wx[i], y + wy[i]
        line(x0, y0, x1, y1, SOLID, wy[i - 1] < foamAbove and s.foam or s.crest)
        x0, y0 = x1, y1
    end
    if me > .05 and e < 0 then
        -- moon glitter: broken DOTTED dashes on the water under the moon, wider with depth, brighter with phase
        local lit = s.lit
        for r = 1, 7 do
            local gy = y + base + 4 + r * r + floor(A * .3);
            local hw = floor((3 + r * 3) * (.4 + .6 * lit) * (.6 + .4 * sin(s.sky * 2.3 + r * 1.7)) + .5)
            local gx = x + floor(mx + sin(s.sky * .9 + r) * r * 1.5)
            if gy < y + h then
                local left, last = max(x, gx - hw), min(right, gx + hw)
                if left <= last then waterLine(s, x, y, left, gy, last, gy, r < 3 and s.foam or s.crest) end
            end
        end
    end
    if e > 0 then
        local shaftScale = min(1, depth / 50)
        local top, low = y + base + floor(6 * shaftScale), y + h - floor(30 * shaftScale)
        local length = floor(30 + e * 20)
        for i = 1, 4 do
            local sx0 = x + floor((i * .22 - .05) * w + sin(s.sky * .2 + i) * 12)
            if sx0 >= x then
                local startY = sx0 > right and top + floor((low - top) * (sx0 - right) / length + .5) or top
                local sx1 = max(x, sx0 - length)
                local endY = sx1 == x and top + floor((low - top) * (sx0 - x) / length + .5) or low
                waterLine(s, x, y, min(right, sx0), startY, sx1, endY, s.shaft)
            end
        end
    end
    -- the buoy rides the surface; the mast tilts with the local slope
    local bu = w * .7;
    local by, sl = s.by, s.slope
    local bx0, by0 = x + floor(bu), y + floor(by)
    tri(bx0 - 7, by0 + 2, bx0 + 7, by0 + 2, bx0, by0 - 7, s.buoy)
    local tx = max(x + 2, min(right - 2, bx0 + floor(sl * 16 + .5)))
    local ty = max(y + 2, by0 - 18)
    line(bx0, by0 - 6, tx, ty, SOLID, s.mast)
    if (s.t % 2) < .25 then
        disc(tx, ty, 2, s.foam)
    end
    if reveal() then
        -- the tide gauge: where the waterline would sit for 6.6, 7.4 and 8.4 V
        local compact, shift = s.compact, s.shift
        local gx = x + w - (compact and 2 or 34)
        local yE, yF = floor(h * .76 - shift), floor(h * .46 - shift)
        line(gx, y + yF, gx, y + yE, SOLID, s.foam)
        for i, tick in ipairs(ticks) do
            local gy = i == #ticks and yF or floor(h * .76 - shift - (i - 1) * h / 15)
            line(gx - 3, y + gy, gx, y + gy, SOLID, s.foam);
            if not compact then tag(s, x, y, w - 31, gy - 5, tick) end
        end
        local v, q = s.voltage, s.quality
        if compact then
            local short = s.short
            local clock = string.format("%02d:%02d", s.d.hour, s.d.min)
            local link = q > 0 and string.format("%d%%", floor(q)) or "-- %"
            local cw, ch, lw, lh
            if short then
                -- At 64x48, four wide link glyphs can leave room for HHMM only.
                cw, ch = measure(clock)
                lw, lh = measure(link)
                if cw + lw > w then
                    clock = string.format("%02d%02d", s.d.hour, s.d.min)
                    cw, ch = measure(clock)
                end
            end
            tag(s, x, y, short and 0 or 2, 0, clock, cw, ch)
            tag(s, x, y, 2, short and h // 2 or h // 3, v > 0 and string.format("%.2f V", v) or "-- V")
            tag(s, x, y, short and w or 2, short and 0 or 2 * h // 3, link, lw, lh)
            return
        end
        tag(s, x, y, 8, base - 30, v > 0 and string.format("WATERLINE = TX %.2f V", v) or "WATERLINE = TX (no reading)")
        tag(s, x, y, bx0 - x - 40, floor(by) + 12, q > 0 and string.format("SWELL = LINK %d%%", floor(q)) or "GLASS = NO LINK")
        tag(s, x, y, 8, 8,
            string.format("SKY = CLOCK %02d:%02d   SUN %+d deg   MOON %s", s.d.hour, s.d.min, floor(e * 90), phaseName(s.age))
        )
    end
end
return {step = 5, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true, opaque = true}
