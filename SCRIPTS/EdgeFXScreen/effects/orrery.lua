-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local clock = context and context.getDateTime or getDateTime
local getv = context and context.getValue or getValue
-- Orrery (79). Mean heliocentric orbits from the radio clock plus a simulated
-- day offset. Right X scrubs in either direction, right Y zooms. Hold SF for
-- the date, playback rate and planet names where space permits.
local floor, min, max, sin, cos, pi, abs = math.floor, math.min, math.max, math.sin, math.cos, math.pi, math.abs
local line, disc, circle, point, text, rgb = lcd.drawLine, lcd.drawFilledCircle, lcd.drawCircle, lcd.drawPoint, lcd.drawText, lcd.RGB
local font = SMLSIZE or 0
local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end
-- theme.lua ramp: 1-3 primary, 4-6 accent, 7-8 highlight.
local function ramp(s, t, b, a, h)
    if t then
        b, a, h = t.primary, t.accent, t.highlight
    end
    s.background = t and shade(t.base, .035) or BLACK
    for i = 1, 3 do s.ink[i] = shade(b, 22 + i * 18, 100) end
    for i = 4, 6 do s.ink[i] = shade(a, 48 + (i - 3) * 16, 100) end
    s.ink[7] = shade(h, .75);
    s.ink[8] = shade(h, 1)
    return b, a, h
end
local function ax(input, k)
    return input and input[k] or 0
end
local lookup = context and context.getFieldInfo or (not context and getFieldInfo)
local field = lookup and lookup("sf")
local id = type(field) == "table" and field.id
local sf = type(id) == "number" and id > 0 and id % 1 == 0 and id or "sf"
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
    local day = floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + d.day + 2 - a + floor(a / 4) - 1524
    local fraction = (d.hour + (d.min + (d.sec or 0) / 60) / 60) / 24
    return day - 2451545 - .5 + fraction, day, fraction
end
-- moon age 0..1 (0 new, .5 full) from the 2000-01-06 18:14 UT new moon
local function moonAge(days)
    return ((days - 5.2597) / 29.530588853) % 1
end
local function round(v)
    return floor(v + .5)
end
local D = {rate = 2, sun = 9, align = 0.02, fade = 3, trail = 1, moons = 1}
local T = TUNE and TUNE.orrery or D
-- display radius, size, ink, mean longitude at J2000 (deg), period (days), name
local P = { {r = .15, sz = 3, role = 8, L0 = 252.25, per = 87.969, n = "MERCURY"}, {r = .24, sz = 4, role = 7, L0 = 181.98, per = 224.701, n = "VENUS"},
          {r = .34, sz = 4, role = 4, L0 = 100.46, per = 365.256, n = "EARTH"}, {r = .45, sz = 3, role = 6, L0 = 355.45, per = 686.98, n = "MARS"},
          {r = .65, sz = 7, role = 5, L0 = 34.40, per = 4332.59, n = "JUPITER"}, {r = .86, sz = 5, role = 3, L0 = 49.94, per = 10759.22, n = "SATURN"} }
local GAL = {1.769, 3.551, 7.155, 16.689}
local function palette(s, t)
    local primary, accent, highlight = ramp(s, t, 0x5A6CFF, 0xFFB04A, 0xFFF6E0)
    s.orbit = shade(primary, .2)
    s.halo = shade(accent, .3)
    s.ray = shade(accent, .55)
    for i, p in ipairs(P) do
        -- trails fade the planet's own ink: same source colour and ramp factor, scaled down
        local r = p.role;
        local src = r <= 3 and primary or r <= 6 and accent or highlight
        local f = r <= 3 and 22 + r * 18 or r <= 6 and 48 + (r - 3) * 16 or r == 7 and 75 or 100
        local trail = s.tr[i]
        for k = 1, 4 do trail[k] = shade(src, f * (62 - k * 12), 10000) end
    end
end
local function civil(Z)
    -- Integer form of the Gregorian conversion: in float32 even B-122.1
    -- can round across the year boundary when B is a Julian day number.
    local al = (4 * Z - 7468865) // 146097
    local B = Z + 1 + al - al // 4 + 1524
    local C = (4 * B - 489) // 1461
    local days = B - 1461 * C // 4
    local E = 10000 * days // 306001
    local m = E < 14 and E - 1 or E - 13
    return m > 2 and C - 4716 or C - 4715, m, days - 306001 * E // 10000
end
local function init(w, h, _, theme)
    local R = min(w, h) * .5
    local scale = min(1, R / 100)
    local edge = min(w - 1 - w // 2, h - 1 - h // 2)
    local s = {w = w, h = h, ink = {}, t = 0, rate = T.rate, zoom = 1, off = 0,
        cx = w // 2, cy = h // 2, R = R, scale = scale, ang = {}, fire = {}, separation = {},
        radius = {}, tr = {}, size = {}, gal = {}, timeCarry = 0, dayCarry = 0}
    for i, p in ipairs(P) do
        s.size[i] = max(1, round(p.sz * scale))
        s.tr[i] = {}
    end
    s.ring = max(s.size[6] + 1, round((P[6].sz + 4) * scale))
    for k = 1, #GAL do s.gal[k] = round((P[5].sz + 2 + k * 3) * scale) end
    -- Keep zoom on the inner planets when the outer orbits reach the edge.
    s.saturnMax = edge - s.ring
    s.jupiterMax = min(edge - s.gal[#GAL], s.saturnMax - s.ring - s.size[5])
    palette(s, theme)
    return s
end
local function advance(s, dt, input, elapsed)
    -- Retain float32 addition errors independently. Only the solar rays
    -- repeat, after one rotation and fourteen pulses.
    local step = dt + s.timeCarry
    local t = s.t + step
    s.timeCarry = step - (t - s.t)
    s.t = t % (40 * pi)
    s.rate = s.rate + ((T.rate + 40 * ax(input, "rx")) - s.rate) * min(1, dt * 2)
    s.zoom = s.zoom + ((1 + .5 * ax(input, "ry")) - s.zoom) * min(1, dt * 2)
    local delta = dt * s.rate
    local days = delta + s.dayCarry
    local off = s.off + days
    s.dayCarry = days - (off - s.off)
    s.off = off
    if T.rate == 0 and abs(ax(input, "rx")) < .05 then
        local home = s.off * min(1, dt * .8)
        s.off = s.off - home
        delta = delta - home
    end
    -- Screen supplies the actual interval before Speed, stick modulation and the dt cap.
    if elapsed and elapsed > 0 then s.playback = delta / elapsed end
    local d, day, fraction = j2k(clock and clock() or fallbackDate(s))
    d = d + s.off
    local travel = s.days and d - s.days
    s.days, s.civilDay, s.civilFraction = d, day, fraction
    local R = s.R * s.zoom
    for i, p in ipairs(P) do
        s.ang[i] = ((p.L0 + 360 * d / p.per) % 360) * pi / 180
        s.radius[i] = p.r * R
    end
    s.radius[5] = min(s.radius[5], s.jupiterMax)
    s.radius[6] = min(s.radius[6], s.saturnMax)
    s.age = moonAge(d)
    for k = #s.fire, 1, -1 do
        local f = s.fire[k];
        f.age = f.age + dt;
        if f.age > 8 / T.fade then
            table.remove(s.fire, k)
        end
    end
    local angles, separation, align = s.ang, s.separation, T.align
    -- Every pair is visited in the same order, so keep the 15 previous separations dense.
    local key = 0
    for i = 1, #P - 1 do
        local angle = angles[i]
        for j = i + 1, #P do
            local dd = (angle - angles[j] + pi) % (2 * pi) - pi
            key = key + 1
            local prev = separation[key]
            separation[key] = dd
            if not prev or abs(prev) >= align then
                local a
                if abs(dd) < align then
                    a = angles[j]
                elseif prev and prev * dd < 0 and abs(dd - prev) < pi and abs(travel) <= 43 then
                    -- A step covers at most 42 days, less than half a relative
                    -- turn. Ignore opposition wraps and large RTC jumps. Place
                    -- a skipped flash at the crossing, even in reverse.
                    a = angles[j] - travel * (dd / (dd - prev)) * 2 * pi / P[j].per
                end
                if a then s.fire[#s.fire + 1] = {a = a, age = 0} end
            end
        end
    end
end
-- Only the moving endpoint can leave the viewport. Shorten both components
-- by the same fraction to keep the ray pointing through the conjunction.
local function ray(s, cx, cy, dx, dy, ink)
    local k = 1
    if dx < -s.cx then k = -s.cx / dx
    elseif dx >= s.w - s.cx then k = (s.w - 1 - s.cx) / dx end
    if dy < -s.cy then k = min(k, -s.cy / dy)
    elseif dy >= s.h - s.cy then k = min(k, (s.h - 1 - s.cy) / dy) end
    line(cx, cy, cx + round(dx * k), cy + round(dy * k), DOTTED, ink)
end

local function measure(str)
    if lcd.sizeText then
        local ok, w, h = pcall(lcd.sizeText, str, font)
        if ok and type(w) == "number" and w > 0 and w <= #str * 64 and w % 1 == 0
            and type(h) == "number" and h > 0 and h <= 64 and h % 1 == 0 then return w, h end
    end
    return #str * 8, 19
end
local function captions(s, x, y)
    -- Combine the fractional day separately to avoid quarter-day rounding on Lua32.
    local whole, part = math.modf(s.off)
    local yy, mm, dd = civil(s.civilDay + whole + floor(s.civilFraction + part))
    local str
    if s.playback then
        str = string.format("SKY %04d-%02d-%02d   %+.0f d   1 s = %.1f d", yy, mm, dd, s.off, s.playback)
    else
        str = string.format("SKY %04d-%02d-%02d   %+.0f d", yy, mm, dd, s.off)
    end
    local w, h = measure(str)
    local ink = s.ink[5] + font
    if w > s.w or s.h < 100 then
        str = string.format("%04d-%02d-%02d", yy, mm, dd)
        w, h = measure(str)
        if w > s.w then
            str = string.format("%04d%02d%02d", yy, mm, dd)
            w, h = measure(str)
        end
        if w <= s.w and h <= s.h then text(x, y, str, ink) end
        if s.playback then
            str = string.format("%.1f d/s", s.playback)
            local rw, rh = measure(str)
            if rw <= s.w and h + rh <= s.h then text(x, y + h, str, ink) end
        end
        return
    end
    if h > s.h then return end
    local top = min(6, s.h - h)
    text(x + min(8, s.w - w), y + top, str, ink)
    top = top + h
    str = "HELIOCENTRIC, MEAN ORBITS, RADII NOT TO SCALE"
    w, h = measure(str)
    if w <= s.w and top + h <= s.h then
        text(x + min(8, s.w - w), y + top, str, ink)
        top = top + h
    end
    for i, p in ipairs(P) do
        local a, r = s.ang[i], s.radius[i]
        local px, py = s.cx + round(cos(a) * r), s.cy - round(sin(a) * r)
        w, h = measure(p.n)
        local gap = s.size[i] + 3
        local left = px + gap
        if left + w > s.w then left = px - gap - w end
        if left >= 0 and top + h <= s.h then
            text(x + left, y + max(top, min(py - 4, s.h - h)), p.n, ink)
        end
    end
end
local function draw(s, x, y)
    local cx, cy, R, ink = x + s.cx, y + s.cy, s.R * s.zoom, s.ink
    if not s.days then return end
    for _, f in ipairs(s.fire) do
        local lv = 8 - floor(f.age * T.fade)
        if lv >= 1 then
            ray(s, cx, cy, round(cos(f.a) * R * 1.2), -round(sin(f.a) * R * 1.2), ink[lv])
        end
    end
    for i = 1, #P do
        circle(cx, cy, round(s.radius[i]), s.orbit)
    end
    -- the jewel: halo, body, core, and a slow crown of rays that breathe out of phase
    local sr, scale = floor(T.sun), s.scale
    local inner, rayInk = sr + 5, s.ray
    local rotation, pulse = s.t * .05, s.t * .7
    for k = 0, 11 do
        local a = k * pi / 6 + rotation
        local dx, dy = cos(a), sin(a)
        local l = (sr + 6 + 4 * (1 + sin(pulse + k * 1.9))) * scale
        line(
            cx + floor(dx * inner * scale + .5),
            cy + floor(dy * inner * scale + .5),
            cx + floor(dx * l + .5),
            cy + floor(dy * l + .5),
            DOTTED,
            rayInk
        )
    end
    disc(cx, cy, round((sr + 4) * scale), s.halo)
    disc(cx, cy, round((sr + 1) * scale), ink[6])
    disc(cx, cy, round((sr - 2) * scale), ink[8])
    for i, p in ipairs(P) do
        local a, r = s.ang[i], s.radius[i]
        local px, py = cx + floor(cos(a) * r + .5), cy - floor(sin(a) * r + .5)
        if T.trail > 0 then
            -- trail spans a fixed arc length (px), so slow outer planets still leave a mark
            local da, trail = 10 * scale / r, s.tr[i]
            local qx, qy = px, py
            for k = 1, 4 do
                local b = a - da * k;
                local nx, ny = cx + floor(cos(b) * r + .5), cy - floor(sin(b) * r + .5)
                line(qx, qy, nx, ny, SOLID, trail[k]);
                qx, qy = nx, ny
            end
        end
        if i == 6 then
            circle(px, py, s.ring, ink[2])
        end
        disc(px, py, s.size[i], ink[p.role])
        if i == 3 then
            -- the moon sits at its real elongation: new = between Earth and Sun
            local ma = a + pi + s.age * 2 * pi
            disc(px + round(cos(ma) * 10 * scale), py - round(sin(ma) * 10 * scale), 1, ink[8])
        elseif i == 5 and T.moons > 0 then
            for k, pp in ipairs(GAL) do
                local ga = s.days / pp * 2 * pi + k;
                local gr = s.gal[k]
                point(px + floor(cos(ga) * gr + .5), py - floor(sin(ga) * gr + .5), ink[7])
            end
        end
    end
    if reveal() then captions(s, x, y) end
end
return {step = 5, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
