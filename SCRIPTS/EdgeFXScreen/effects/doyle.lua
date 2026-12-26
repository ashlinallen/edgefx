-- A tangent logarithmic circle packing: 12 circles per ring, alternating
-- angular offset pi/12. Ratio solves tangency to both adjacent-ring neighbors.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, max, sin, cos, sqrt, pi = math.floor, math.min, math.max, math.sin, math.cos, math.sqrt, math.pi
local rgb, circle = lcd.RGB, lcd.drawCircle

local tau = 2 * pi

local function shade(p, q)
    return rgb(floor(floor(p / 65536) * q + .5), floor((floor(p / 256) % 256) * q + .5), floor((p % 256) * q + .5))
end

local function palette(s, t)
    local b, a = 0x76DFCD, 0xCE91F2
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    s.ink[0] = shade(b, .8)
    s.ink[1] = shade(a, .8)
    s.ink[2], s.ink[3] = s.ink[0], s.ink[1]
end

local K, N = 12, 4
local theta = pi / K
local radius = sin(theta)
local q = sqrt((radius * radius - sin(theta * .5) ^ 2) / cos(theta * .5) ^ 2)
local growth = (1 + q) / (1 - q)

local function init(w, h, trails, theme)
    local s = {cx = (w - 1) * .5, cy = (h - 1) * .5, r = min(w, h),
        rotation = 0, rotationCarry = 0, breath = 0, breathCarry = 0,
        ink = {}, x = {}, y = {}}
    palette(s, theme)
    s.u = {}
    s.v = {}
    s.rad = {}
    s.scale = {}
    for j = 0, N - 1 do
        local z = growth ^ (j + 1 - N)
        s.scale[j] = z
        for i = 0, K - 1 do
            local k = j * K + i
            local a = i * tau / K + (j + 1) * theta
            s.u[k], s.v[k] = cos(a) * z, sin(a) * z
        end
    end
    return s
end

-- Carry float32 addition error forward before wrapping each independent phase.
local function phase(angle, step, carry)
    local delta = step + carry
    local nextAngle = angle + delta
    return nextAngle % tau, delta - (nextAngle - angle)
end

local function advance(s, dt, input)
    local cached_scale, cached_u, cached_v, cached_x, cached_y, cached_rad = s.scale, s.u, s.v, s.x, s.y, s.rad
    s.rotation, s.rotationCarry = phase(s.rotation, dt * .24, s.rotationCarry)
    s.breath, s.breathCarry = phase(s.breath, dt * .43, s.breathCarry)
    local a = s.rotation + (input and (input.rx + input.lx * .4) or 0)
    local r = (s.r - 5) * .5 / (1 + radius) * (.86 + .14 * sin(s.breath))
    if input then
        r = r * (1 - .2 * math.abs(input.ry))
    end
    local c, d = cos(a) * r, sin(a) * r
    local cx, cy = s.cx, s.cy
    for j = 0, N - 1 do
        cached_rad[j] = max(1, ((r * cached_scale[j] * radius + .5) // 1))
        for k = j * K, (j + 1) * K - 1 do
            local u, v = cached_u[k], cached_v[k]
            cached_x[k], cached_y[k] = ((cx + u * c - v * d + .5) // 1), ((cy + u * d + v * c + .5) // 1)
        end
    end
end

local function draw(s, x, y)
    local px, py, r, c = s.x, s.y, s.rad, s.ink
    -- A zero-based index gives the ring directly. All twelve circles
    -- share a radius and ink but the guard still runs every sixteen.
    local count = K
    for first = 0, K * N - 1, 16 do
        if usage and usage() >= 75 then return end
        for i = first, first + 15 do
            local ring = i // count
            circle(x + px[i], y + py[i], r[ring], c[ring])
        end
    end
end

return {step = 15, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = palette}
