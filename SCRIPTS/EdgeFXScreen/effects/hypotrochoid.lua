-- 8-lobed hypotrochoid: frequencies 3 and -5, with a breathing pen offset.
-- Evaluate only two angles per frame; the rest is cached harmonic projection.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos, pi = math.floor, math.min, math.sin, math.cos, math.pi
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local tau = 2 * pi

local function shade(p, q)
    return rgb(floor(floor(p / 65536) * q + .5), floor(floor(p / 256) % 256 * q + .5), floor(p % 256 * q + .5))
end

local function palette(s, t)
    local b, a = 0x8070F5, 0x53EAC8
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    -- Repeat one seven-segment color pattern across the eight lobes.
    -- Segment seven indexes zero, the dimmest primary shade.
    local ink = s.ink
    ink[0], ink[1] = shade(b, .46 + .18), shade(a, .46 + .18)
    ink[6], ink[2] = shade(b, .46 + .18 * 2), shade(a, .46 + .18 * 2)
    ink[5], ink[3] = shade(b, .46 + .18 * 3), shade(a, .46 + .18 * 3)
    ink[4] = ink[5]
end

local N = 56

local function init(w, h, _, theme)
    local s = {cx = (w - 1) * .5, cy = (h - 1) * .5, r = min(w, h), t = 0, carry = 0, x = {}, y = {}, ink = {}}
    for i = 1, N + 1 do
        s.x[i] = 0
        s.y[i] = 0
    end
    palette(s, theme)
    s.c3 = {}
    s.s3 = {}
    s.c5 = {}
    s.s5 = {}
    for i = 1, N do
        local a = (i - 1) * tau / N
        s.c3[i], s.s3[i], s.c5[i], s.s5[i] = cos(3 * a), sin(3 * a), cos(5 * a), -sin(5 * a)
    end
    return s
end

local function advance(s, dt, input)
    -- Carry float32 addition error across the 34 pen and 21 rotation cycles.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    t = t % (tau * 100)
    s.t = t
    local d = .25 + .18 * sin(t * .34 + (input and input.ry * 2 or 0))
    local r = s.r * .45 / (1 + d)
    local a = t * .21 + (input and (input.rx + input.lx * .4) or 0)
    local c, k = r * cos(a), r * sin(a)
    local dc, dk = d * c, d * k
    local x, y, c3, s3, c5, s5 = s.x, s.y, s.c3, s.s3, s.c5, s.s5
    local cx, cy = s.cx + .5, s.cy + .5
    for i = 1, N do
        local a, b, d, e = c3[i], s3[i], c5[i], s5[i]
        x[i] = ((cx + a * c - b * k + d * dc - e * dk) // 1)
        y[i] = ((cy + b * c + a * k + e * dc + d * dk) // 1)
    end
    x[N + 1], y[N + 1] = x[1], y[1]
end

local function draw(s, x, y)
    local px, py, ink = s.x, s.y, s.ink
    if x == 0 and y == 0 then
        for first = 1, N, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(N, first + 15) do
                line(px[i], py[i], px[i + 1], py[i + 1], solid, ink[i % 7])
            end
        end
    else
        for first = 1, N, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(N, first + 15) do
                line(x + px[i], y + py[i], x + px[i + 1], y + py[i + 1], solid, ink[i % 7])
            end
        end
    end
end

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
