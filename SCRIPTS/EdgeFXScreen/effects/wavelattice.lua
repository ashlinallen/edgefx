-- Separable traveling waves on a fixed lattice; only row and column phases.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, max, sin, cos = math.floor, math.min, math.max, math.sin, math.cos
local rgb, disc = lcd.RGB, lcd.drawFilledCircle
local tau = 2 * math.pi

local function round(x)
    return floor(x + .5)
end

local function shade(p, q)
    return rgb(round(floor(p / 65536) * q), round((floor(p / 256) % 256) * q), round((p % 256) * q))
end

local function palette(s, t)
    local b, a = t and t.primary or 0x786DE0, t and t.accent or 0x65E7C8
    s.background = t and shade(t.base, .035) or BLACK
    for i = 1, 4 do
        local q = .28 + .18 * i
        s.ink[i] = shade(b, q)
        s.ink[i + 4] = shade(a, q)
    end
    -- A quantized level selects both size and ink, including on repaint.
    for j = 0, 32 do
        local band = math.abs(j - 16) // 4
        s.rampInk[j] = s.ink[(j >= 16 and 5 or 1) + (band == 4 and 3 or band)]
    end
end

local C, R = 9, 6

local function init(w, h, trails, theme)
    local s = {colPhase = 0, colCarry = 0, rowPhase = 0, rowCarry = 0,
        ink = {}, x = {}, y = {}, level = {}, u = {}, v = {}, a = {}, b = {},
        wave = {}, rampR = {}, rampInk = {}}
    palette(s, theme)
    local dx, dy = (w - 1) / C, (h - 1) / R
    local maxR = max(1, floor(min(dx, dy) * .25))
    for j = 0, 32 do
        s.rampR[j] = max(1, round(1 + (maxR - 1) * j / 32))
    end
    -- Round each coordinate once, then expand it into the flat draw order.
    for j = 1, C do
        s.u[j], s.v[j] = cos(j * .66), sin(j * .66)
        s.x[j] = round((j - .5) * dx)
    end
    for i = 1, R do
        s.a[i], s.b[i] = cos(i * .9), sin(i * .9)
        local y, row = round((i - .5) * dy), (i - 1) * C
        for j = 1, C do
            s.x[row + j], s.y[row + j] = s.x[j], y
        end
    end
    return s
end

-- Wrap only on full turns and carry float32 addition error into the next step.
local function phase(angle, step, carry)
    local delta = step + carry
    local nextAngle = angle + delta
    return nextAngle % tau, delta - (nextAngle - angle)
end

local function advance(s, dt, input)
    local cached_wave, cached_u, cached_v, cached_a, cached_b = s.wave, s.u, s.v, s.a, s.b
    s.colPhase, s.colCarry = phase(s.colPhase, dt * .9, s.colCarry)
    s.rowPhase, s.rowCarry = phase(s.rowPhase, dt * .67, s.rowCarry)
    local col, row = s.colPhase, -s.rowPhase
    if input then
        local shift = input.lx * .4
        col = col + shift * .9 + input.rx * 2
        row = row - shift * .67 + input.ry * 2
    end
    local c, d = cos(col), sin(col)
    local e, f = cos(row), sin(row)
    for j = 1, C do cached_wave[j] = cached_u[j] * c + cached_v[j] * d end
    local k = 1
    local level = s.level
    for i = 1, R do
        local a = cached_a[i] * e + cached_b[i] * f
        for j = 1, C do
            level[k] = (16 + 8 * (a + cached_wave[j]) + .5) // 1
            k = k + 1
        end
    end
end

local function draw(s, x, y)
    local px, py, radius, ink, levels = s.x, s.y, s.rampR, s.rampInk, s.level
    for first = 1, C * R, 16 do
        if usage and usage() >= 75 then return end
        if x == 0 and y == 0 then
            for i = first, min(C * R, first + 15) do
                local level = levels[i]
                disc(px[i], py[i], radius[level], ink[level])
            end
        else
            for i = first, min(C * R, first + 15) do
                local level = levels[i]
                disc(x + px[i], y + py[i], radius[level], ink[level])
            end
        end
    end
end

return {step = 15, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
