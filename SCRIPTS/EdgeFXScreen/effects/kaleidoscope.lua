-- Reflect a five-segment motif into eight sectors. Only one motif is animated.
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
    local primary = t and t.primary or 0x7FAAF8
    local accent = t and t.accent or 0xEC90D4
    s.background = t and shade(t.base, .035) or BLACK
    -- Each mirrored pair repeats the same ten-line pattern.
    local a, b = shade(primary, .82), shade(primary, 1)
    local c, d = shade(accent, .82), shade(accent, 1)
    local ink = s.ink
    ink[1], ink[2], ink[3], ink[4], ink[5] = a, a, b, a, a
    ink[6], ink[7], ink[8], ink[9], ink[0] = c, c, d, c, c
end

local function init(w, h, trails, theme)
    local s = {rx = w - 3, ry = h - 3, cx = w * .5, cy = h * .5,
        phaseA = 0, carryA = 0, phaseB = 0, carryB = 0,
        ink = {}, x = {}, y = {}}
    palette(s, theme)
    s.c = {}
    s.d = {}
    s.u = {}
    s.v = {}
    for j = 1, 4 do
        local a = (j - 1) * pi / 2
        local c, d = cos(a), sin(a)
        s.c[j], s.d[j] = c, d
        -- Each five-line motif closes at a fixed anchor. Its reflection
        -- uses the same rotation after swapping the local coordinates.
        local u, v = .07, .04
        for k = (j - 1) * 12 + 1, j * 12, 6 do
            local x = (s.cx + s.rx * (u * c - v * d)) // 1
            local y = (s.cy + s.ry * (u * d + v * c)) // 1
            s.x[k], s.y[k], s.x[k + 5], s.y[k + 5] = x, y, x, y
            u, v = v, u
        end
    end
    return s
end

-- Wrap each wave at a full turn and carry float32 addition error into the next step.
local function phase(angle, step, carry)
    local delta = step + carry
    local nextAngle = angle + delta
    return nextAngle % tau, delta - (nextAngle - angle)
end

local function advance(s, dt, input)
    local cached_c, cached_d = s.c, s.d
    s.phaseA, s.carryA = phase(s.phaseA, dt * .63, s.carryA)
    s.phaseB, s.carryB = phase(s.phaseB, dt * .41, s.carryB)
    local a, b = s.phaseA, s.phaseB + 1
    if input then
        a = a + input.rx * 2 + input.lx
        b = b + input.ry * 2
    end
    a, b = .5 + .5 * sin(a), .5 + .5 * sin(b)
    local u, v = s.u, s.v
    u[1], v[1] = .30, .06 + a * .10
    u[2], v[2] = .44, .20 + b * .10
    u[3], v[3] = .30 + a * .09, .31
    u[4], v[4] = .19, .24 + b * .08
    local rx, ry, cx, cy = s.rx, s.ry, s.cx, s.cy
    local px, py = s.x, s.y
    -- A motif and its reflection share the same rotation.
    for j = 1, 4 do
        local c, d = cached_c[j], cached_d[j]
        local n = (j - 1) * 12 + 2
        for i = 1, 4 do
            local xx, yy = u[i], v[i]
            px[n] = (cx + rx * (xx * c - yy * d)) // 1
            py[n] = (cy + ry * (xx * d + yy * c)) // 1
            px[n + 6] = (cx + rx * (yy * c - xx * d)) // 1
            py[n + 6] = (cy + ry * (yy * d + xx * c)) // 1
            n = n + 1
        end
    end
end

-- Check the budget every 16 lines. Skip one closing point per prior sector.
local function draw(s, x, y)
    local px, py, c = s.x, s.y, s.ink
    if x == 0 and y == 0 then
        for first = 1, 40, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(40, first + 15) do
                local k = i + (i - 1) // 5
                line(px[k], py[k], px[k + 1], py[k + 1], solid, c[i % 10])
            end
        end
    else
        for first = 1, 40, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(40, first + 15) do
                local k = i + (i - 1) // 5
                line(x + px[k], y + py[k], x + px[k + 1], y + py[k + 1], solid, c[i % 10])
            end
        end
    end
end

return {step = 15, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
