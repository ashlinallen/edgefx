-- Nested pursuit polygons: simultaneous convex combinations preserve bounds.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, sin, cos = math.floor, math.sin, math.cos
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local function round(x)
    return floor(x + .5)
end

local function shade(p, q)
    return rgb(round(floor(p / 65536) * q), round((floor(p / 256) % 256) * q), round((p % 256) * q))
end

local function palette(s, t)
    local b, a = 0xA68AFA, 0x61E8C5
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    -- The innermost polygon is the only one at 46%, and uses the accent.
    s.ink[4] = shade(a, .46)
    for i = 1, 3 do
        local q = .46 + .18 * i
        s.ink[i], s.ink[i + 4] = shade(b, q), shade(a, q)
    end
end

local roles = {3, 7, 3, 6, 2, 6, 1, 5, 1, 4}
local N = #roles
local period = 100 * math.pi -- 11 rotations and 35 nesting cycles.

local function init(w, h, _, theme)
    local s = {w = w, h = h, cx = (w - 1) * .5, cy = (h - 1) * .5, t = 0, carry = 0,
        ink = {}, x = {}, y = {}}
    palette(s, theme)
    return s
end

local function advance(s, dt, input)
    -- Save float32 addition error before wrapping the clock.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    t = t % period
    s.t = t
    local a = t * .22
    if input then
        a = a + input.rx + input.lx * .4
    end
    local ux, uy = cos(a), sin(a)
    local k = .12 + .11 * (.5 + .5 * sin(t * .7))
    if input then
        k = k * (1 + .4 * input.ry)
    end
    local px, py = s.x, s.y
    local rx, ry = (s.w - 3) * .48, (s.h - 3) * .48
    local cx, cy = s.cx + .5, s.cy + .5
    -- Each nesting step preserves quarter-turn symmetry in normalized
    -- space. Scale each axis separately before rounding the four corners.
    for i = 1, 4 * N, 4 do
        local ax, ay, bx, by = rx * ux, ry * uy, rx * uy, ry * ux
        px[i], py[i] = (cx + ax) // 1, (cy + ay) // 1
        px[i + 1], py[i + 1] = (cx - bx) // 1, (cy + by) // 1
        px[i + 2], py[i + 2] = (cx - ax) // 1, (cy - ay) // 1
        px[i + 3], py[i + 3] = (cx + bx) // 1, (cy - by) // 1
        ux, uy = ux + (-uy - ux) * k, uy + (ux - uy) * k
    end
end

-- Join each square's four vertices, checking the budget every 16 edges.
local function draw(s, x, y)
    local px, py, ink = s.x, s.y, s.ink
    for j = 1, N do
        if j % 4 == 1 and usage and usage() >= 75 then return end
        local i = (j - 1) * 4 + 1
        local color = ink[roles[j]]
        local ax, ay = x + px[i], y + py[i]
        local bx, by = x + px[i + 1], y + py[i + 1]
        local cx, cy = x + px[i + 2], y + py[i + 2]
        local dx, dy = x + px[i + 3], y + py[i + 3]
        line(ax, ay, bx, by, solid, color)
        line(bx, by, cx, cy, solid, color)
        line(cx, cy, dx, dy, solid, color)
        line(dx, dy, ax, ay, solid, color)
    end
end

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
