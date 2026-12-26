-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local clock = context and context.getDateTime or getDateTime
local getTime = context and context.getTime or getTime
local getv = context and context.getValue or getValue
-- ID 82. Snow: slow weight, and a ground that remembers.
-- Flakes in three depths: far are single points, mid are 1px discs, near are
-- 2px discs that sway on their own pendulum. Each flake falls at terminal velocity
-- (it never accelerates), so weight reads as patience. Near flakes that land are
-- added to a 24-column snowpack; the pack is drawn as filled rects (cheap mass)
-- and slowly settles and melts so it never fills the screen. 10 Hz: snow is calm.
-- Scene: tonight's real moon (phase from the radio clock, drawn as it looks, no label),
-- a far hill with a cabin whose one window holds a fire, and a snowman. The fire is the
-- TX battery: full is a bright, lively flicker; as the pack drains the hearth burns
-- down to embers. Hold SF to see the numbers behind it.
-- Sticks: right X = wind, right Y = how hard it snows.
-- Deliberate exception to the "use dt, don't add a clock or poll inputs" guidance: the clock, telemetry and SF are the data.
local floor, min, max, sin, cos, pi, random = math.floor, math.min, math.max, math.sin, math.cos, math.pi, math.random
local line, fill, tri = lcd.drawLine, lcd.drawFilledRectangle, lcd.drawFilledTriangle
local disc, point, text, rgb = lcd.drawFilledCircle, lcd.drawPoint, lcd.drawText, lcd.RGB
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
-- Cache source IDs for this factory. Private readers and missing fields can use names.
local function source(name)
    local lookup = context and context.getFieldInfo or (not context and getFieldInfo)
    local field = lookup and lookup(name)
    local id = type(field) == "table" and field.id
    return type(id) == "number" and id > 0 and id % 1 == 0 and id or name
end
local sf, tx = source("sf"), source("tx-voltage")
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
-- Mirror each scanline about the center. A moon age can span many radio
-- ticks on Lua32, so only refresh the local geometry when the age changes.
local moonRadius = 13
local function updateMoon(s, age)
    if age == s.age then return end
    s.age = age
    local k = cos(age * 2 * pi)
    local left, right = s.moonLeft, s.moonRight
    for j = 0, moonRadius - 1 do
        local hw = (moonRadius * moonRadius - j * j) ^ .5
        local a, b
        if age < .5 then a, b = hw * k, hw else a, b = -hw, -hw * k end
        left[j] = b - a >= .5 and floor(a + .5) or nil
        right[j] = floor(b + .5)
    end
end
local function moon(s, x, y)
    local left, right, lit, abs = s.moonLeft, s.moonRight, s.mlit, math.abs
    disc(x, y, moonRadius, s.mdark)
    for j = 1 - moonRadius, moonRadius - 1 do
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
local D = {count = 96, wind = 10, pile = 2.4, melt = 0.1, scene = 1, moon = 1, snowman = 1}
local T = TUNE and TUNE.snow or D
local COLS = 24
local far, mid, near = 18, 30, 46
local function palette(s, t)
    local b, a, h = 0x7A8CB8, 0xC8DAFF, 0xFFFFFF
    if t then b, a, h = t.primary, t.accent, t.highlight end
    s.ca = a
    s.background = t and shade(t.base, .035) or BLACK
    s.ink[1], s.ink[2], s.ink[3] = shade(b, 58, 100), shade(a, 64, 100), shade(h, 1)
    s.packc = shade(h, .75)
    s.hill = shade(b, .1)
    s.wall = shade(b, .16)
    s.roof = shade(a, 96, 100)
    s.nose = shade(a, 1)
    s.mlit = s.ink[3]
    s.mdark = shade(b, .12)
    s.lab = shade(a, 80, 100)
end
-- Parallel arrays keep the five flake values together by index without
-- allocating a keyed table per flake. Preserve respawn and RNG order.
local function flake(s, i, top)
    s.layer[i] = random() < .35 and 1 or random() < .5 and 2 or 3
    s.x[i] = random() * (s.w + 80) - 40
    s.y[i] = top and random() * s.h or -4
    s.phase[i] = random() * 6.28
    s.sway[i] = .6 + random() * .9
end
local function init(w, h, _, theme)
    local N = floor(T.count)
    local s = {w = w, h = h, ink = {}, t = 0, carry = 0, pack = {}, wind = 0,
        drift = {}, drop = {}, rate = .7, cw = w / COLS, N = N, fl = 1, fb = 0,
        x = {}, y = {}, layer = {}, phase = {}, sway = {}, moonLeft = {}, moonRight = {}}
    for i = 1, N do flake(s, i, true) end
    for c=1,COLS do s.pack[c]=6+5*sin(c*.7)+3*sin(c*1.9) end
    palette(s, theme);
    return s
end
local function advance(s,dt,input)
    -- Flake frequencies differ. Carry the Lua32 rounding error without
    -- resetting their phase or changing the radio clock used for telemetry.
    local delta = dt + s.carry
    local total = s.t + delta
    s.carry = delta - (total - s.t)
    s.t = total
    s.wind = s.wind + ((T.wind * sin(s.t * .09) + 45 * ax(input, "rx")) - s.wind) * min(1, dt * .7)
    s.rate = s.rate + ((.6 + .4 * ax(input, "ry")) - s.rate) * min(1, dt)
    local pack, h, cw = s.pack, s.h, s.cw
    local x, y, layers, phase, sway = s.x, s.y, s.layer, s.phase, s.sway
    local t, wind = s.t, s.wind
    local drift, drop = s.drift, s.drop
    -- Vertical speed and wind share one value per depth. Only the sway
    -- depends on the individual flake. Keep dt outside the horizontal sum.
    drift[1], drift[2], drift[3] = wind * (far / near), wind * (mid / near), wind
    drop[1], drop[2], drop[3] = far * dt, mid * dt, near * dt
    s.active = floor(s.N * max(.1, s.rate))
    -- Keep hidden flakes moving in RNG order. Only near flakes touch the pack.
    for i = 1, s.N do
        local layer, sw = layers[i], sway[i]
        local fy = y[i] + drop[layer]
        local fx = x[i] + (drift[layer] + 9 * sw * sin(t * sw + phase[i])) * dt
        x[i], y[i] = fx, fy
        if layer == 3 then
            local c = fx // cw + 1
            local depth = pack[c]
            if fy >= h - (depth or 0) then
                if depth and i <= s.active then
                    pack[c] = min(h * .22, depth + T.pile)
                end
                flake(s, i, false)
            end
        elseif fy > h then
            flake(s, i, false)
        end
    end
    -- Only the battery waits five radio seconds. Keep the hearth flickering.
    local tick = getTime and (getTime() & 0xffffffff) or floor(t * 100)
    local elapsed = s.sampleAt and tick - s.sampleAt
    if not elapsed or elapsed >= 500 or elapsed < 0 then
        s.sampleAt = tick
        s.fb, s.voltage = txBatt()
    end
    local b = s.fb or 1
    s.fl = .55 + .45 * b * (.6 + .4 * sin(t * (3 + 5 * b)) * sin(t * (1.7 + 3 * b) + 1))
    if T.moon > 0 then
        s.date = clock and clock() or fallbackDate(s)
        updateMoon(s, moonAge(j2k(s.date)))
    end
    -- settle: neighbouring columns relax toward each other, then everything melts a little
    local settle, melt = min(1, dt * .6), dt * T.melt
    for c = 1, COLS do
        local depth = pack[c]
        local l, r = pack[c - 1] or depth, pack[c + 1] or depth
        pack[c] = max(2, depth + ((l + r) * .5 - depth) * settle - melt)
    end
end
local function scene(s, x, y)
    local w, h = s.w, s.h
    if s.age then
        local mx, my = min(w - moonRadius - 1, floor(w * .8)), max(moonRadius, floor(h * .2))
        moon(s, x + mx, y + my)
    end
    if T.scene > 0 then
        -- The cabin sits on the shoulder of the hill.
        local hy = y + floor(h * .7)
        tri(x, hy + 14, x + floor(w * .55), hy - 8, x + w - 1, min(y + h - 1, hy + 20), s.hill)
        fill(x, hy + 14, w, h - floor(h * .7) - 14, s.hill)
        local cx, cy = x + floor(w * .3), hy - 2
        fill(cx, cy, 22, 12, s.wall)
        tri(cx - 4, cy, cx + 26, cy, cx + 11, cy - 10, s.roof)
        fill(cx + 16, cy - 11, 3, 6, s.wall)
        fill(cx + 4, cy + 4, 5, 4, shade(s.ca, s.fl))
    end
end
local function measure(str)
    if lcd.sizeText then
        local ok, w, h = pcall(lcd.sizeText, str, font)
        if ok and type(w) == "number" and w > 0 and w % 1 == 0
            and type(h) == "number" and h > 0 and h % 1 == 0 then return w, h end
    end
    return #str * 8, 19
end
local function xray(s, x, y)
    local w, h, ink = s.w, s.h, s.lab + font
    local v = s.voltage
    local battery = s.fb and string.format("HEARTH = TX %.2f V  %d%%", v, floor(s.fb * 100 + .5))
        or "HEARTH = TX (no reading)"
    local bw, bh = measure(battery)
    if bw > w then
        battery = s.fb and string.format("%.2f V", v) or "TX --"
        bw, bh = measure(battery)
    end
    local bottom = h
    if bw <= w and bh <= h then
        bottom = min(h - bh, floor(h * .7) + 18)
        text(x + min(w - bw, floor(w * .3) - 6), y + bottom, battery, ink)
    end
    if not s.age then return end
    local d = s.date
    local phase = "MOON " .. phaseName(s.age)
    local detail = string.format("AGE %.1f d  LIT %d%%  %04d-%02d-%02d", s.age * 29.53,
        floor((1 - cos(s.age * 2 * pi)) * 50 + .5), d.year, d.mon, d.day)
    local pw, ph = measure(phase)
    local dw, dh = measure(detail)
    if pw > w or ph > bottom then return end
    local showDetail = dw <= w and dh <= bottom - ph
    local left = min(max(0, floor(w * .8) - 165), w - max(pw, showDetail and dw or 0))
    local top = min(floor(h * .2) + 18, bottom - ph - (showDetail and dh or 0))
    text(x + left, y + top, phase, ink)
    if showDetail then
        text(x + left, y + top + ph, detail, ink)
    end
end
local function draw(s,x,y)
    local ink, w, h, cw = s.ink, s.w, s.h, s.cw
    local px, py, layers = s.x, s.y, s.layer
    scene(s,x,y)
    for i = 1, s.active do
        local fx, fy = (px[i] + .5) // 1, (py[i] + .5) // 1
        if fx >= 0 and fx < w and fy >= 0 and fy < h then
            local layer = layers[i]
            -- Taper the last one or two pixels of a flake at the widget edge.
            local r = layer - 1
            if r > 0 and (fx < r or fx >= w - r or fy < r or fy >= h - r) then
                r = min(fx, w - 1 - fx, fy, h - 1 - fy)
            end
            if r == 0 then
                point(x + fx, y + fy, ink[layer])
            else
                disc(x + fx, y + fy, r, ink[layer])
            end
        end
    end
    for c=1,COLS do
        local ph=floor(s.pack[c]+.5);local x0=floor((c-1)*cw+.5)
        fill(x+x0,y+h-ph,floor(c*cw+.5)-x0,ph,s.packc)
    end
    if T.snowman>0 then
        local c = floor(COLS * .72);
        local gx = x + floor((c - .5) * cw);
        local gy = y + h - floor(s.pack[c] + .5)
        disc(gx, gy - 7, 8, s.packc);
        disc(gx, gy - 19, 6, s.packc);
        disc(gx, gy - 28, 4, s.mlit)
        point(gx - 1, gy - 29, s.hill);
        point(gx + 2, gy - 29, s.hill);
        point(gx + 1, gy - 27, s.nose)
    end
    if reveal() then xray(s,x,y) end
end
return {step = 10, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
