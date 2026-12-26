-- Pendulum Wave offsets the swing rate of each bob.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
if type(usage) ~= "function" then usage = nil end
local floor, min, max, sin, cos, pi = math.floor, math.min, math.max, math.sin, math.cos, math.pi
local rgb, line, disc = lcd.RGB, lcd.drawLine, lcd.drawFilledCircle

local period = 80 * pi -- 48 to 59 complete swings per joint cycle.

local function round(v)
    return floor(v + .5)
end

local function shade(p, q)
    return rgb(floor(floor(p / 65536) * q + .5),
        floor((floor(p / 256) % 256) * q + .5), floor((p % 256) * q + .5))
end

local function palette(s, t)
    local profile = context and context.profile
    if profile then
        profile:beginStage("palette")
    end
    local b, a = t and t.primary or 0x8AD1D0, t and t.accent or 0x9E9BE0
    s.rail = shade(b, .25)
    s.rod[0], s.rod[1] = shade(b, .5), shade(a, .5)
    s.bob[0], s.bob[1] = shade(b, 7 / 8), shade(a, 7 / 8)
    s.background = t and shade(t.base, .035) or BLACK
    if profile then
        profile:endStage("palette")
    end
end

local function init(w, h, trails, theme)
    local s = {t = 0, carry = 0, px = {}, py = {}, pivot = {}, anchor = {}, rod = {}, bob = {}}
    palette(s, theme)
    local count = min(12, max(6, floor(w / 6)))
    s.length = min(h * .68, w * .28)
    s.top = round(h * .12)
    s.size = max(1, min(3, floor(min(w, h) * .025)))
    local margin = s.length * .7 + s.size + 1
    local span = w - 1 - 2 * margin
    s.right = round(margin + span)
    local bottom = round(s.top + s.length)
    for i = 1, count do
        -- Project from the fractional pivot. Only the rod anchor is pixel-aligned.
        s.pivot[i] = margin + (i - 1) * span / (count - 1)
        s.anchor[i] = round(s.pivot[i])
        s.px[i] = s.anchor[i]
        s.py[i] = bottom
    end
    return s
end

local function advance(s, dt, input)
    -- One compensated clock keeps the bobs in step across fractional updates.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    t = t % period
    s.t = t
    local amplitude = .55 + (input and input.rx * .1 or 0)
    local px, py, pivot, top, length = s.px, s.py, s.pivot, s.top, s.length
    for i = 1, #pivot do
        local a = amplitude * sin(t * ((47 + i) / 40))
        px[i] = (pivot[i] + length * sin(a) + .5) // 1
        py[i] = (top + length * cos(a) + .5) // 1
    end
end

local function draw(s, x, y)
    if usage and usage() >= 75 then return end
    local top, anchor, px, py = y + s.top, s.anchor, s.px, s.py
    line(x + anchor[1], top, x + s.right, top, SOLID, s.rail)
    local rod, bob = s.rod, s.bob
    for i = 1, #anchor do
        if i % 8 == 0 and usage and usage() >= 75 then return end
        local bx, by = x + px[i], y + py[i]
        local accent = i % 2
        line(x + anchor[i], top, bx, by, SOLID, rod[accent])
        disc(bx, by, s.size, bob[accent])
    end
end

return {step = 10, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
