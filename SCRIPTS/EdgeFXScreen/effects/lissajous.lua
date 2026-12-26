-- Lissajous: two phase-shifted continuous oscilloscope curves. The immutable
-- sine/cosine basis replaces per-segment trigonometry with phase rotation.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, sin, cos, pi = math.floor, math.sin, math.cos, math.pi
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local tau = 2 * pi

local function array(n)
    local a = {}
    for i = 1, n do a[i] = 0 end
    return a
end

local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end

-- Each curve cycles through six shades, from 45% to full brightness.
local function palette(s, t)
    local b, a = 0xF055B8, 0x49F5B4
    if t then
        b, a = t.primary, t.accent
    end
    for i = 1, 6 do
        s.primary[i] = shade(b, 34 + i * 11, 100)
        s.accent[i] = shade(a, 34 + i * 11, 100)
    end
    s.background = t and shade(t.base, .045) or BLACK
end

local N = 40
local ramp = {}
-- Repeat the same 40-step ramp so a draw can read across either wrap.
for i = 1, N do
    local level = 1 + (i - 1) * 6 // N
    ramp[i], ramp[i + N] = level, level
end

local function init(w, h, _, theme)
    local s = {w = w, h = h, t = 0,
        carry = 0, primary = {}, accent = {}, colorPhase = 0}
    palette(s, theme)
    s.sin3, s.cos3, s.sin4, s.cos4 = {}, {}, {}, {}
    s.x = array(2 * (N + 1))
    s.y = array(2 * (N + 1))
    for i = 1, N do
        local a = (i - 1) * tau / N
        s.sin3[i], s.cos3[i], s.sin4[i], s.cos4[i] = sin(3 * a), cos(3 * a), sin(4 * a), cos(4 * a)
    end
    return s
end

local function advance(s, dt, input)
    -- Carry float32 addition error forward before wrapping the geometry.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    t = t % (tau * 100)
    s.t = t
    local rx, ry = (s.w - 3) * .49, (s.h - 3) * .49
    if input then
        local scale = 1 - .2 * math.abs(input.lx)
        rx, ry = rx * scale, ry * scale
    end
    local x, y, s3, c3, s4, c4 = s.x, s.y, s.sin3, s.cos3, s.sin4, s.cos4
    local cx, cy = s.w * .5, s.h * .5
    -- Both curves share the same basis. Read each sample just once.
    local a, b = t * .42, t * .29
    local c, d = a + .71, b + .48
    if input then
        local u, v = input.rx * 1.6, input.ry * 1.6
        a, b, c, d = a + u, b + v, c + u, d + v
    end
    local ca, sa, cb, sb = rx * cos(a), rx * sin(a), ry * cos(b), ry * sin(b)
    local cc, sc, cd, sd = rx * cos(c), rx * sin(c), ry * cos(d), ry * sin(d)
    local offset = N + 1
    for i = 1, N do
        local j = offset + i
        local u, v, p, q = s3[i], c3[i], s4[i], c4[i]
        x[i] = (cx + u * ca + v * sa) // 1
        y[i] = (cy + p * cb + q * sb) // 1
        x[j] = (cx + u * cc + v * sc) // 1
        y[j] = (cy + p * cd + q * sd) // 1
    end
    x[offset], y[offset] = x[1], y[1]
    x[offset * 2], y[offset * 2] = x[offset + 1], y[offset + 1]
    -- The geometry period does not span a whole number of color cycles.
    s.colorPhase = (s.colorPhase + dt * 13) % N
    s.phase = floor(s.colorPhase)
end

local function draw(s, x, y)
    local px, py = s.x, s.y
    for g = 0, 1 do
        local offset = g * (N + 1)
        local ink = g == 0 and s.primary or s.accent
        local phase = (s.phase + g * 11) % N
        -- Each curve has five complete eight-line guard blocks.
        local rampOffset = phase - offset
        if x == 0 and y == 0 then
            for first = offset + 1, offset + N, 8 do
                if usage and usage() >= 75 then return end
                for j = first, first + 7 do
                    local k = j + 1
                    line(px[j], py[j], px[k], py[k], solid, ink[ramp[rampOffset + j]])
                end
            end
        else
            for first = offset + 1, offset + N, 8 do
                if usage and usage() >= 75 then return end
                for j = first, first + 7 do
                    local k = j + 1
                    line(x + px[j], y + py[j], x + px[k], y + py[k], solid, ink[ramp[rampOffset + j]])
                end
            end
        end
    end
end

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
