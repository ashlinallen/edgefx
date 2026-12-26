-- A real-valued multiplier sweeps across a circular lookup table. Linear
-- interpolation avoids a discontinuous jump between integer multiplication tables.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos, pi = math.floor, math.min, math.sin, math.cos, math.pi
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local tau = 2 * pi
local N = 48

local function round(x)
    return floor(x + .5)
end

local function shade(p, n, d)
    return rgb(round((p >> 16) * n / d), round(((p >> 8) & 255) * n / d), round((p & 255) * n / d))
end

local function palette(s, t)
    local primary = shade(t and t.primary or 0x827AFF, 82, 100)
    local accent = shade(t and t.accent or 0xF67CBD, 82, 100)
    s.background = t and shade(t.base, 35, 1000) or BLACK
    -- Every third chord uses the accent.
    s.ink[0], s.ink[1], s.ink[2] = primary, primary, accent
end

local function init(w, h, trails, theme)
    local s = {phase = 0, carry = 0, ink = {}, x = {}, y = {}, u = {}, v = {}, tx = {}, ty = {}}
    palette(s, theme)
    local cx, cy, r = (w - 1) * .5, (h - 1) * .5, min(w, h)
    -- Reuse each pin index for both ends of its chord. The extra fractional
    -- pin closes interpolation at the wrap.
    for i = 0, N do
        local a = tau * i / N
        local u, v = cx + cos(a) * r * .45, cy + sin(a) * r * .45
        s.u[i], s.v[i] = u, v
        if i < N then s.x[i], s.y[i] = round(u), round(v) end
    end
    -- Pin zero always maps to itself, including for negative multipliers.
    s.tx[0], s.ty[0] = s.x[0], s.y[0]
    return s
end

local function advance(s, dt, input)
    -- Carry float32 addition error forward and wrap only at a full turn.
    local delta = dt * .22 + s.carry
    local phase = s.phase + delta
    s.carry = delta - (phase - s.phase)
    s.phase = phase % tau
    local m = 2.7 + 1.65 * sin(s.phase)
    if input then
        m = m + input.rx * 1.2 + input.lx * .4 + input.ry * .4
    end
    local u, v, tx, ty = s.u, s.v, s.tx, s.ty
    local count = N
    for i = 1, count - 1 do
        local f = i * m % count
        if f >= count then
            f = 0
        end -- rounded negative remainder
        local j = f // 1
        local d, nextPin = f - j, j + 1
        local px, py = u[j], v[j]
        tx[i] = ((px + (u[nextPin] - px) * d + .5) // 1)
        ty[i] = ((py + (v[nextPin] - py) * d + .5) // 1)
    end
end

-- Check the budget every 16 lines.
local function draw(s, x, y)
    local px, py, tx, ty, c = s.x, s.y, s.tx, s.ty, s.ink
    if x == 0 and y == 0 then
        for first = 0, N - 1, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(N - 1, first + 15) do
                line(px[i], py[i], tx[i], ty[i], solid, c[i % 3])
            end
        end
    else
        for first = 0, N - 1, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(N - 1, first + 15) do
                line(x + px[i], y + py[i], x + tx[i], y + ty[i], solid, c[i % 3])
            end
        end
    end
end

return {step = 15, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
