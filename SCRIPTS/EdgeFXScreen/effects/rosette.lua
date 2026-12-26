-- Rotating concentric sixfold rosettes. A single matrix rotates all centres.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, max, sin, cos, pi = math.floor, math.min, math.max, math.sin, math.cos, math.pi
local rgb, circle = lcd.RGB, lcd.drawCircle

local tau = 2 * pi
local period = 200 * pi -- 23 full rotations and 60 breathing cycles.

local function round(x)
    return floor(x + .5)
end

local function shade(p, q)
    return rgb(round(floor(p / 65536) * q), round((floor(p / 256) % 256) * q), round((p % 256) * q))
end

local function palette(s, t)
    s.background = t and shade(t.base, .035) or BLACK
    s.ink[0] = shade(t and t.primary or 0x748CF2, .82)
    s.ink[1] = shade(t and t.accent or 0xEEA0D9, .82)
    s.ink[2] = s.ink[0]
end

local last = 3 * 6 - 1

local function init(w, h, trails, theme)
    local size = min(w, h)
    local s = {cx = (w - 1) * .5, cy = (h - 1) * .5, t = 0,
        carry = 0, ink = {}, x = {}, y = {}}
    palette(s, theme)
    s.u = {}
    s.v = {}
    s.radius = {}
    for ring = 0, 2 do
        local angle = ring * pi / 6
        local r = size * (.12 + .105 * ring)
        s.radius[ring] = max(1, round(size * (.10 + .027 * ring)))
        for j = 0, 5 do
            local a = j * tau / 6 + angle
            local i = ring * 6 + j
            s.u[i], s.v[i] = r * cos(a), r * sin(a)
        end
    end
    return s
end

local function advance(s, dt, input)
    local cached_u, cached_v, cached_x, cached_y = s.u, s.v, s.x, s.y
    -- Carry float32 addition error forward before wrapping the shared clock.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    t = t % period
    s.t = t
    local a = t * .23
    local z = .91 + .09 * sin(t * .6)
    if input then
        a = a + input.rx + input.lx * .4
        z = z * (1 - .2 * math.abs(input.ry))
    end
    local c, k = cos(a) * z, sin(a) * z
    local cx, cy = s.cx, s.cy
    for i = 0, last do
        local u, v = cached_u[i], cached_v[i]
        cached_x[i] = ((cx + u * c - v * k + .5) // 1)
        cached_y[i] = ((cy + u * k + v * c + .5) // 1)
    end
end

local function draw(s, x, y)
    -- The six members of each zero-based ring share one radius and ink.
    local px, py, radius, ink = s.x, s.y, s.radius, s.ink
    for first = 0, last, 8 do
        if usage and usage() >= 75 then return end
        for i = first, min(last, first + 7) do
            local ring = i // 6
            circle(x + px[i], y + py[i], radius[ring], ink[ring])
        end
    end
end

return {step = 15, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = palette}
