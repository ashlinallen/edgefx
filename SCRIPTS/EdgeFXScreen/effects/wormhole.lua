-- Eight projected hexagonal rings. Perspective-like expansion uses a
-- bounded quadratic depth parameter rather than a per-point division.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos, pi = math.floor, math.min, math.sin, math.cos, math.pi
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local tau = 2 * pi

local function round(x)
    return floor(x + .5)
end

local function shade(p, q)
    return rgb(round(floor(p / 65536) * q), round((floor(p / 256) % 256) * q), round((p % 256) * q))
end

local function palette(s, t)
    local b, a = 0x6087F2, 0x72E6D7
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    for i = 1, 4 do
        local q = .28 + .18 * i
        s.ink[i] = shade(b, q)
        s.ink[i + 4] = shade(a, q)
    end
end

local N, K = 8, 6

local function init(w, h, _, theme)
    local s = {w = w, h = h, cx = (w - 1) * .5, cy = (h - 1) * .5, t = 0,
        timeCarry = 0, depthTime = 0, depthCarry = 0,
        ink = {}, x = {}, y = {}, role = {}}
    palette(s, theme)
    s.u = {}
    s.v = {}
    for i = 1, K - 1 do
        local a = i * tau / K
        s.u[i], s.v[i] = cos(a), sin(a)
    end
    return s
end

-- Carry the float32 addition error forward before wrapping each clock.
local function advanceClock(t, dt, carry, period)
    local delta = dt + carry
    local total = t + delta
    return total % period, delta - (total - t)
end

local function advance(s, dt, input)
    local w, h, u, v, role = s.w, s.h, s.u, s.v, s.role
    -- In 100 * tau seconds the angles complete 37, 43 and 27 turns.
    -- Ring expansion completes 19 cycles in 50 seconds.
    s.t, s.timeCarry = advanceClock(s.t, dt, s.timeCarry, 100 * tau)
    s.depthTime, s.depthCarry = advanceClock(s.depthTime, dt, s.depthCarry, 50)
    local t = s.t
    local phase = s.depthTime * .38
    local driftX = sin(t * .37 + (input and input.rx * 2 or 0))
    local driftY = cos(t * .43 + (input and input.ry * 2 or 0))
    local px, py = s.x, s.y
    local radiusX, radiusY = (w - 3) * .49, (h - 3) * .49
    local offsetX, offsetY = (w - 3) * .16, (h - 3) * .17
    local rotation, steer = t * .27, input and input.lx or 0
    for j = 0, N - 1 do
        local f = (j / N + phase) % 1
        local z = .075 + .86 * f * f
        local angle = rotation + f * 1.8 + steer
        local c, d = cos(angle), sin(angle)
        local rx, ry = radiusX * z, radiusY * z
        local cx = s.cx + offsetX * (1 - z) * driftX + .5
        local cy = s.cy + offsetY * (1 - z) * driftY + .5
        local x1, y1 = ((cx + rx * c) // 1), ((cy + ry * d) // 1)
        -- Consecutive edges share a vertex. Repeat just the closing vertex.
        local start = j * (K + 1)
        px[start], py[start] = x1, y1
        role[j] = (j % 2 == 1 and 4 or 0) + 1 + min(3, ((f * 4) // 1))
        for i = 1, K - 1 do
            local a, b = u[i], v[i]
            local k = start + i
            px[k] = (cx + rx * (a * c - b * d)) // 1
            py[k] = (cy + ry * (b * c + a * d)) // 1
        end
        px[start + K], py[start + K] = x1, y1
    end
end

-- Flat zero-based edge indices skip one closing vertex per completed ring.
-- Check the budget every 16 lines.
local function draw(s, x, y)
    local px, py, q, c = s.x, s.y, s.role, s.ink
    local sides = K
    if x == 0 and y == 0 then
        for first = 0, N * K - 1, 16 do
            if usage and usage() >= 75 then return end
            for i = first, first + 15 do
                local ring = i // sides
                local k = i + ring
                line(px[k], py[k], px[k + 1], py[k + 1], solid, c[q[ring]])
            end
        end
    else
        for first = 0, N * K - 1, 16 do
            if usage and usage() >= 75 then return end
            for i = first, first + 15 do
                local ring = i // sides
                local k = i + ring
                line(x + px[k], y + py[k], x + px[k + 1], y + py[k + 1], solid, c[q[ring]])
            end
        end
    end
end

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
