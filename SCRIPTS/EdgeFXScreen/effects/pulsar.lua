-- Original pulsar-inspired stacked waveforms, not a reproduction of artwork.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, sin, cos = math.floor, math.sin, math.cos
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local function shade(p, q)
    return rgb(floor(floor(p / 65536) * q + .5), floor((floor(p / 256) % 256) * q + .5), floor((p % 256) * q + .5))
end

local function palette(s, t)
    s.background = t and shade(t.base, .035) or BLACK
    local b = shade(t and t.primary or 0x9DAEE4, 1)
    s.ink[1], s.ink[2] = b, b
    s.ink[0] = shade(t and t.accent or 0x84DCCE, 1)
end

local C, R = 9, 7
local rate = 1.2
local period = 2 * math.pi / rate
local halfLife = .35
local responseTime = halfLife / math.log(2)

local function init(w, h, trails, theme)
    local s = {h = h, t = 0, carry = 0, boost = 0, ink = {}, x = {}, y = {},
        u = {}, v = {}, p = {}, q = {}, baseline = {}}
    palette(s, theme)
    for i = 1, C do
        local a = (i - 1) / (C - 1)
        s.x[i] = floor(a * (w - 1) + .5)
        s.u[i], s.v[i] = cos(i * 1.75), sin(i * 1.75)
    end
    for j = 1, R do
        s.baseline[j] = h * (.20 + .72 * (j - 1) / (R - 1))
        s.p[j], s.q[j] = cos(j * .73), sin(j * .73)
    end
    return s
end

local function advance(s, dt, input)
    local cached_p, cached_q, cached_h, cached_u, cached_v, cached_y = s.p, s.q, s.h, s.u, s.v, s.y
    -- Ease the extra speed toward the stick demand. Integrate the exponential
    -- over this step so a push travels the same distance at different FPS.
    local target = input and (input.rx * 2.4 + input.lx * .6) or 0
    local change = (target - s.boost) * (1 - .5 ^ (dt / halfLife))
    s.boost = s.boost + change
    local travel = (1 + target) * dt - change * responseTime
    -- Carry float32 addition error forward before wrapping at one wave cycle.
    local delta = travel + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    s.t = t % period
    local p = s.t * rate
    local c, d = cos(p), sin(p)
    local k = 1
    local gain = input and (1 + .25 * input.ry) or 1
    -- The positive half of the waveform uses one half-amplitude per frame.
    local halfAmplitude = cached_h * .15 * gain * .5
    for j = 1, R do
        local a, b = cached_p[j], cached_q[j]
        local u, v = a * c - b * d, a * d + b * c
        local y0 = s.baseline[j]
        for i = 1, C do
            cached_y[k] = ((y0 - halfAmplitude * (1 + (cached_u[i] * u + cached_v[i] * v)) + .5) // 1)
            k = k + 1
        end
    end
end

-- Each pair of rows contains 16 segments, the existing budget checkpoint.
local function draw(s, x, y)
    local px, py, ink = s.x, s.y, s.ink
    local k = 1
    local fullscreen = x == 0 and y == 0
    for row = 1, R do
        if row % 2 == 1 and usage and usage() >= 75 then return end
        local color = ink[row % 3]
        if fullscreen then
            for i = 1, C - 1 do
                line(px[i], py[k], px[i + 1], py[k + 1], solid, color)
                k = k + 1
            end
        else
            for i = 1, C - 1 do
                line(x + px[i], y + py[k], x + px[i + 1], y + py[k + 1], solid, color)
                k = k + 1
            end
        end
        k = k + 1
    end
end

return {step = 15, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
