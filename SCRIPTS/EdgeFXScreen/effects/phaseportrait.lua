-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local getValue = context and context.getValue or getValue
local getUsage = context and context.getUsage or getUsage
-- ID 97. Phase Portrait: every stick axis plotted as position
-- (across) against velocity (up), the way a physics text draws an
-- oscillator. Your thumbs draw their own attractor. Let go and each axis
-- carries on as a spring-damped oscillator from exactly where you left it,
-- spiralling into rest, the way a gimbal's centring spring would. Hands off,
-- the springs get a gentle nudge now and then, so the idle is four slow
-- spirals at four different frequencies.
-- Letting go of a stick leaves a small ring where the spring took over. Trails are screen points prepared in advance; draw only
-- connects them, older segments in dimmer stepped inks, the oldest dotted
-- like a fading phosphor.
-- Hold SF to name the traces and read each axis.
local floor, min, max, sin, cos, abs, random = math.floor, math.min, math.max, math.sin, math.cos, math.abs, math.random
local line, circle, fill, text, rgb, usage = lcd.drawLine, lcd.drawCircle, lcd.drawFilledRectangle, lcd.drawText, lcd.RGB, getUsage
local font = SMLSIZE or 0
local rowHeight = 19
if lcd.sizeText then
    local ok, _, height = pcall(lcd.sizeText, "M", font)
    if ok and type(height) == "number" and height >= 1 and height <= 64 and height % 1 == 0 then
        rowHeight = max(14, height)
    end
end
local getv = getValue
local AX = {"lx", "ly", "rx", "ry"}
local DEFAULT = {0xFFB000, 0x3FD0E0, 0xE0508F, 0x9BE05A}
local PEAK = {220, 255, 150, 185}
local N = 18                       -- trail points per axis, one every second update
local REL = 2                      -- seconds a release mark stays
local W0 = {2.2, 1.6, 2.9, 2.5}       -- spring frequency per axis (rad/s): four speeds
local ZETA = .07                   -- light damping: a slow spiral in
local SHADES = 3                   -- trail inks: new, middle, old
local age = {}
local patterns = {SOLID, SOLID, DOTTED}
for k = 2, N do age[k] = SHADES - floor((k - 2) * SHADES / (N - 1)) end

-- Match sticks.lua's physical axis order, including its Mode 2 fallback.
local function axisNames()
    local readMode = getStickMode
    if context then readMode = context.getStickMode end
    local mode = readMode and readMode() or 2
    local swap = mode == 3 or mode == 4
    local right = mode == 1 or mode == 3
    return {swap and "AIL" or "RUD", right and "ELE" or "THR",
        swap and "RUD" or "AIL", right and "THR" or "ELE"}
end
local lookup = context and context.getFieldInfo or (not context and getFieldInfo)
local field = lookup and lookup("sf")
local id = type(field) == "table" and field.id
local sf = type(id) == "number" and id > 0 and id % 1 == 0 and id or "sf"
local function reveal()
    return getv and (getv(sf) or 0) > 0
end
-- Keep a distinct peak for each axis even with a single shared hue.
-- Lift the other channels slightly for the SF captions on dark backgrounds.
local function tint(p, peak)
    local r, g, b = p >> 16, (p >> 8) & 255, p & 255
    local high = max(r, g, b)
    if high == 0 then return 0 end
    local scale, lift = peak * .6 / high, peak * .4 + .5
    return (floor(r * scale + lift) << 16) | (floor(g * scale + lift) << 8) | floor(b * scale + lift)
end
local function mix(a, b, f)
    local r, g, blue = a >> 16, (a >> 8) & 255, a & 255
    return rgb(floor(r + ((b >> 16) - r) * f + .5),
        floor(g + (((b >> 8) & 255) - g) * f + .5), floor(blue + ((b & 255) - blue) * f + .5))
end
local function palette(s, t)
    local bg = t and ((t.base >> 3) & 0x1F1F1F) or 0x0E1420
    local white = 0xFFFFFF
    if t and t.base == 0 and t.accent == 0 then white = 0 end
    for a = 1, 4 do
        local o = s.ink[a]
        local ink = DEFAULT[a]
        if t then ink = tint(a % 2 == 1 and t.primary or t.highlight, PEAK[a]) end
        for k = 1, SHADES do o[k] = mix(ink, bg, (k - 1) / SHADES) end
    end
    s.axis = mix(white, bg, .78)
    s.text = mix(white, bg, .15)
    s.background = rgb(bg >> 16, (bg >> 8) & 255, bg & 255)
end
-- plot coordinates: position across, velocity up; velocity is divided by the
-- axis's own frequency so a free oscillation draws a circle, and soft-limited
-- so a hard flick bends toward the edge instead of leaving the screen
local function plot(s, a, x, v)
    local y = v / W0[a]
    y = y / (1 + abs(y) * .25)
    x = max(-1, min(1, x));
    y = max(-1, min(1, y))
    return s.cx + floor(x * s.rx + .5), s.cy - floor(y * s.ry + .5)
end
local function init(w, h, _, theme)
    local s = {w = w, h = h, names = axisNames(), ink = {{}, {}, {}, {}}, x = {}, v = {},
        px = {}, py = {}, hx = {}, hy = {}, trailEnd = {1, 1, 1, 1},
        head = 0, tick = 0, live = false, nudge = 1.5}
    s.cx, s.cy = floor(w * .5), floor(h * .5)
    s.rx, s.ry = max(0, s.cx - 3), max(0, s.cy - 3)
    s.held, s.rel, s.mx, s.my = {false, false, false, false}, {0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}
    -- Seed the entire history at the initial projection to avoid drawing
    -- artificial spokes to the origin while the ring buffer fills.
    for a = 1, 4 do
        local p = random() * 6.28
        s.x[a], s.v[a] = .75 * cos(p), -.75 * W0[a] * sin(p)
        local x, y = plot(s, a, s.x[a], s.v[a])
        s.hx[a], s.hy[a] = x, y
        s.px[a], s.py[a] = {}, {}
        for i = 1, N do s.px[a][i], s.py[a][i] = x, y end
    end
    palette(s, theme)
    return s
end
local function advance(s, dt, input)
    if dt <= 0 then return end
    dt = min(dt, .25)
    -- each axis on its own: off centre it's your hand (position from the
    -- stick, velocity from its motion); centred, it's the spring, carrying on
    -- from wherever your hand let go: x'' = -w^2 x - 2 zeta w x'
    local k = max(1, floor(dt / .02 + .5))
    local h = dt / k
    local response = dt / (.06 + dt)
    s.live = false
    for a = 1, 4 do
        if s.rel[a] > 0 then
            -- Forty Lua32 steps of .05 can leave a sub-microsecond tail.
            local remaining = s.rel[a] - dt
            s.rel[a] = remaining > .00001 and remaining or 0
        end
        local xi = input and input[AX[a]] or 0
        if xi ~= 0 then
            s.live = true
            -- The first stick sample moved from center, not from the idle spring.
            local x, v = 0, 0
            if s.held[a] then x, v = s.x[a], s.v[a] end
            s.held[a] = true
            -- Limit flicks in each axis's plot units before smoothing so a
            -- single fast sample cannot keep the trace pinned to the edge.
            local limit = 1.2 * W0[a]
            local velocity = max(-limit, min(limit, (xi - x) / dt))
            s.v[a] = v + (velocity - v) * response
            s.x[a] = xi
        else
            if s.held[a] then
                -- let go: mark where the spring takes over
                s.held[a] = false
                s.rel[a] = REL
                s.mx[a], s.my[a] = plot(s, a, s.x[a], s.v[a])
            end
            local w, x, v = W0[a], s.x[a], s.v[a]
            local spring, damping = -w * w, 2 * ZETA * w
            for _ = 1, k do
                v = v + (spring * x - damping * v) * h
                x = x + v * h
            end
            -- a hard flick or stacked nudges never swing past the plot: the
            -- spring keeps at most a full-scale circle of energy
            local r = (x * x + (v / w) ^ 2) ^ .5
            if r > 1 then
                x, v = x / r, v / r
            end
            s.x[a], s.v[a] = x, v
        end
    end
    -- hands off: now and then a nudge to one spring, so the idle never stops
    if input then
        s.nudge = 4
    else
        s.nudge = s.nudge - dt
        if s.nudge <= 0 then
            local a = random(1, 4)
            local p = random() * 6.28
            local amp = .45 + .4 * random()
            s.v[a] = s.v[a] + amp * W0[a] * sin(p)
            s.x[a] = max(-1, min(1, s.x[a] + amp * cos(p) * .5))
            s.nudge = 2.5 + 3 * random()
        end
    end
    -- the live head every update, a trail point every second update
    for a = 1, 4 do s.hx[a], s.hy[a] = plot(s, a, s.x[a], s.v[a]) end
    s.tick = s.tick + 1
    if s.tick >= 2 then
        s.tick = 0
        local prev = s.head == 0 and N or s.head
        local head, last = prev % N + 1, s.trailEnd
        s.head = head
        -- Count from the oldest point. Equal points at the newest end add
        -- no strokes, but still occupy slots so earlier segments age normally.
        for a = 1, 4 do
            local px, py, x, y = s.px[a], s.py[a], s.hx[a], s.hy[a]
            if x == px[prev] and y == py[prev] then
                last[a] = max(1, last[a] - 1)
            else
                last[a] = N
            end
            px[head], py[head] = x, y
        end
    end
end
local function draw(s, x, y)
    local w, h = s.w, s.h
    if w < 8 or h < 8 then return end
    -- the axes: position across, velocity up
    local ax = s.axis
    line(x, y + s.cy, x + w - 1, y + s.cy, DOTTED, ax)
    line(x + s.cx, y, x + s.cx, y + h - 1, DOTTED, ax)
    -- trails, oldest first so the newest sit on top
    local head, count, shadeForAge, pattern = s.head, N, age, patterns
    for a = 1, 4 do
        if usage and usage() >= 75 then return end
        local PX, PY, ink = s.px[a], s.py[a], s.ink[a]
        local i = head % count + 1
        local qx, qy = PX[i], PY[i]
        for k = 2, s.trailEnd[a] do
            i = i % count + 1
            local rx, ry = PX[i], PY[i]
            -- age bucket: the last third of the trail is brightest
            if rx ~= qx or ry ~= qy then
                local shade = shadeForAge[k]
                line(x + qx, y + qy, x + rx, y + ry, pattern[shade], ink[shade])
            end
            qx = rx
            qy = ry
        end
        -- the newest stretch, from the last trail point to where it is now
        local hx, hy = s.hx[a], s.hy[a]
        line(x + qx, y + qy, x + hx, y + hy, SOLID, ink[1])
        if hx > 0 and hy > 0 and hx < w - 2 and hy < h - 2 then
            fill(x + hx - 1, y + hy - 1, 3, 3, ink[1])
        end
    end
    -- release marks: a small ring where each spring took over
    for a = 1, 4 do
        if s.rel[a] > 0 then
            local mx, my = s.mx[a], s.my[a]
            if mx >= 4 and my >= 4 and mx <= w - 5 and my <= h - 5 then
                circle(x + mx, y + my, 4, s.ink[a][s.rel[a] > REL * .5 and 1 or 2])
            end
        end
    end
    if reveal() and w >= 200 and h >= 120 and 5 * rowHeight <= h then
        local pad = min(2, (h - 5 * rowHeight) // 3)
        local c = s.text + font
        text(x + 6, y + 2 * pad, "POSITION >", c)
        text(x + s.cx + 4, y + 2 * pad, "^ VELOCITY", c)
        for a = 1, 4 do
            text(x + 6, y + h - rowHeight * (5 - a) - pad, string.format("%s %+4d%%", s.names[a], floor(s.x[a] * 100 + .5)), s.ink[a][1] + font)
        end
        text(x + w - 84, y + h - rowHeight - pad, s.live and "YOUR HANDS" or "SPRINGS", c)
    end
end
return {step = 5, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true, opaque = false}
