-- Counter-rotating ring segments. Native arcs, with each wrap split explicitly.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, max, sin, cos, pi = math.floor, math.min, math.max, math.sin, math.cos, math.pi
local rgb, line, arc = lcd.RGB, lcd.drawLine, lcd.drawArc
local solid = SOLID
local RINGS = 6
local N = RINGS * 3

local function shade(p, q)
    return rgb(floor(floor(p / 65536) * q + .5), floor((floor(p / 256) % 256) * q + .5), floor((p % 256) * q + .5))
end

local function palette(s, t)
    local primary = shade(t and t.primary or 0x526BD9, 1)
    local accent = shade(t and t.accent or 0x60EADA, 1)
    s.background = t and shade(t.base, .035) or BLACK
    for ring = 0, RINGS - 1 do
        local i = ring * 3 + 1
        local ink = ring % 2 == 0 and primary or accent
        s.ink[i], s.ink[i + 1], s.ink[i + 2] = ink, ink, ink
    end
end

local function init(w, h, trails, theme)
    local s = {cx = w // 2, cy = h // 2, t = 0, timeCarry = 0, ink = {}, radius = {}, start = {}, finish = {}}
    palette(s, theme)
    local size = min(w, h)
    for ring = 0, RINGS - 1 do
        local i = ring * 3 + 1
        local radius = max(1, floor(size * (.10 + ring * .065) + .5))
        s.radius[i], s.radius[i + 1], s.radius[i + 2] = radius, radius, radius
    end
    return s
end

local function advance(s, dt, input)
    local cached_start, cached_finish = s.start, s.finish
    -- Preserve sub-tick travel on Lua32. Both directions complete whole
    -- turns in 30 seconds (two clockwise and three counterclockwise).
    local delta = dt + s.timeCarry
    local elapsed = s.t + delta
    s.timeCarry = delta - (elapsed - s.t)
    s.t = elapsed % 30
    local t = s.t
    if input then
        t = t + input.rx * 2 + input.lx * .5 + input.ry * .8
    end
    for ring = 0, RINGS - 1 do
        local first = ring * 3 + 1
        -- Round once so all three segments stay exactly 120 degrees apart.
        local angle = floor(ring * 23 + t * (ring % 2 == 0 and 24 or -36) + .5)
        local span = 65 + ring * 5
        for i = first, first + 2 do
            local a = angle % 360
            cached_start[i] = a
            cached_finish[i] = a + span
            angle = angle + 120
        end
    end
end

local function draw(s, x, y)
    local cached_radius, cached_start, cached_finish, cached_ink = s.radius, s.start, s.finish, s.ink
    local cx, cy = x + s.cx, y + s.cy
    for first = 1, N, 8 do
        if usage and usage() >= 75 then return end
        for i = first, min(N, first + 7) do
            local r, a, b, c = cached_radius[i], cached_start[i], cached_finish[i], cached_ink[i]
            if arc then
                if b <= 360 then
                    arc(cx, cy, r, a, b, c)
                else
                    arc(cx, cy, r, a, 360, c)
                    arc(cx, cy, r, 0, b - 360, c)
                end
            else
                -- Match EdgeTX's clockwise arcs, with zero at twelve o'clock.
                local u, v = (a - 90) * pi / 180, (b - 90) * pi / 180
                line(floor(cx + r * cos(u) + .5), floor(cy + r * sin(u) + .5),
                    floor(cx + r * cos(v) + .5), floor(cy + r * sin(v) + .5), solid, c)
            end
        end
    end
end

return {step = 12, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = palette}
