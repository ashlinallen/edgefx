-- Op Art: synchronized outlines and smaller counter-rotating solid squares.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos = math.floor, math.min, math.sin, math.cos
local rgb, line, tri = lcd.RGB, lcd.drawLine, lcd.drawFilledTriangle
local solid = SOLID

local function shade(p, q)
    return rgb(floor(floor(p / 65536) * q + .5), floor((floor(p / 256) % 256) * q + .5), floor((p % 256) * q + .5))
end

local function palette(s, t)
    s.background = t and shade(t.base, .035) or BLACK
    s.outline = shade(t and t.primary or 0x7D8CE8, 1)
    s.fill = shade(t and t.accent or 0xE4A1D8, 1)
end

local C, R = 5, 3
local period = 40 * math.pi -- 13 outline turns and 18 reverse fill turns.

local function init(w, h, trails, theme)
    local s = {t = 0, carry = 0, u = {}, v = {}, xx = {}, yy = {}, dx = {}, dy = {}, ix = {}, iy = {}}
    palette(s, theme)
    local dx, dy = w / C, h / R
    s.rad = min(dx, dy) * .445
    for j = 1, R do
        for i = 1, C do
            local k = (j - 1) * C + i
            local a = i * .55 + j * .78
            s.u[k], s.v[k] = cos(a), sin(a)
            s.xx[k], s.yy[k] = floor((i - .5) * dx), floor((j - .5) * dy)
        end
    end
    return s
end

local function advance(s, dt, input)
    local cached_u, cached_v, cached_dx, cached_dy, cached_ix, cached_iy = s.u, s.v, s.dx, s.dy, s.ix, s.iy
    -- Carry float32 addition error into the next step before wrapping the clock.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    t = t % period
    s.t = t
    local p = t * .65 + (input and input.rx * 1.6 or 0)
    local q = -t * .90 + (input and input.lx * 1.6 or 0)
    local c, d = cos(p), sin(p)
    local rad = s.rad * (input and (1 - .30 * math.abs(input.ry)) or 1)
    local a, b = c * rad, d * rad
    local inner = s.rad * (input and (.43 + .22 * input.ly) or .43)
    local e, f = cos(q) * inner, sin(q) * inner
    for i = 1, C * R do
        local u, v = cached_u[i], cached_v[i]
        cached_dx[i], cached_dy[i] = ((a * u - b * v + .5) // 1), ((a * v + b * u + .5) // 1)
        cached_ix[i], cached_iy[i] = ((e * u + f * v + .5) // 1), ((f * u - e * v + .5) // 1)
    end
end

local function draw(s, x, y)
    local cached_xx, cached_yy, cached_dx, cached_dy, cached_ix, cached_iy = s.xx, s.yy, s.dx, s.dy, s.ix, s.iy
    local ink, fill = s.outline, s.fill
    for first = 1, C * R, 5 do
        if usage and usage() >= 75 then return end
        for i = first, math.min(C * R, first + 4) do
            local cx, cy = x + cached_xx[i], y + cached_yy[i]
            local a, b = cached_dx[i], cached_dy[i]
            local p, q, u, v = cx + a, cy + b, cx - a, cy - b
            local k, l, m, n = cx - b, cy + a, cx + b, cy - a
            line(p, q, k, l, solid, ink)
            line(k, l, u, v, solid, ink)
            line(u, v, m, n, solid, ink)
            line(m, n, p, q, solid, ink)
            a, b = cached_ix[i], cached_iy[i]
            p, q, u, v = cx + a, cy + b, cx - a, cy - b
            k, l, m, n = cx - b, cy + a, cx + b, cy - a
            tri(p, q, k, l, u, v, fill)
            tri(p, q, u, v, m, n, fill)
        end
    end
end

return {step = 15, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
