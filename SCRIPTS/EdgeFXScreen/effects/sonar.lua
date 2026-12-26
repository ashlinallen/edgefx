-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- Sonar (74). Right X controls sweep speed, right Y controls zoom.
-- Each contact keeps just its last hit time for the fading echo.
local floor, min, sin, cos, pi, random, abs = math.floor, math.min, math.sin, math.cos, math.pi, math.random, math.abs
local line, disc, circle, rgb = lcd.drawLine, lcd.drawFilledCircle, lcd.drawCircle, lcd.RGB
local tau = 2 * pi
local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end
-- theme.lua ramp: 1-3 primary, 4-6 accent, 7-8 highlight.
local function palette(s, t)
    local b, a, h = 0x1E8C5A, 0x46FFB0, 0xE6FFF0
    if t then
        b, a, h = t.primary, t.accent, t.highlight
    end
    s.ring = shade(b, .34)
    s.background = t and shade(t.base, .035) or BLACK
    for i = 1, 3 do s.ink[i] = shade(b, 22 + i * 18, 100) end
    for i = 4, 6 do s.ink[i] = shade(a, 48 + (i - 3) * 16, 100) end
    s.ink[7] = shade(h, .75);
    s.ink[8] = shade(h, 1)
end
local function ax(input, k)
    return input and input[k] or 0
end
local D = {contacts = 16, rate = 1.3, fade = 2.2, trail = 4}
local T = TUNE and TUNE.sonar or D

local function init(w, h, _, theme)
    local side = min(w, h)
    local s = {
        ink = {},
        t = 0,
        timeCarry = 0,
        a = 0,
        angleCarry = 0,
        zoom = 1,
        -- Keep contact data dense. Only the live bearing and range, the
        -- origins, two rates and the last crossing are needed per echo.
        b = {}, r = {}, bearing = {}, range = {}, vb = {}, vr = {}, hit = {},
        cx = floor(w * .5),
        cy = floor(h * .5),
        -- Reserve room for a bright three-pixel echo at either edge.
        R = min(floor(side * .47), (side - 1) // 2 - 3)
    }
    local b, r, bearing, range, vb, vr, hit = s.b, s.r, s.bearing, s.range, s.vb, s.vr, s.hit
    s.n = floor(T.contacts)
    for i = 1, s.n do
        local angle, distance = random() * 2 * pi, .18 + .8 * random()
        b[i], r[i], bearing[i], range[i] = angle, distance, angle, distance - .12
        vb[i], vr[i], hit[i] = (random() - .5) * .05, (random() - .5) * .02, -99
    end
    palette(s, theme)
    return s
end
local function advance(s, dt, input)
    local b, r, bearing, range, vb, vr, hit = s.b, s.r, s.bearing, s.range, s.vb, s.vr, s.hit
    local delta = dt + s.timeCarry
    local t = s.t + delta
    s.timeCarry = delta - (t - s.t)
    -- Rebase contact origins and hit times together, preserving echo age.
    if t >= 256 then
        t = t - 256
        for i = 1, s.n do
            bearing[i] = (bearing[i] + vb[i] * 256) % tau
            range[i] = (range[i] + vr[i] * 256) % 1.72
            hit[i] = hit[i] - 256
        end
    end
    s.t = t
    local rate = T.rate * (1 + .9 * ax(input, "rx"))
    local a0 = s.a
    local step = rate * dt + s.angleCarry
    local angle = a0 + step
    s.angleCarry = step - (angle - a0)
    local a = angle % tau
    s.a = a
    s.zoom = s.zoom + ((1 - .45 * ax(input, "ry")) - s.zoom) * min(1, dt * 2)
    for i = 1, s.n do
        local before = (a0 - b[i]) % tau
        local current = (bearing[i] + vb[i] * t) % tau
        b[i] = current
        -- Fold the .86 outward and return legs without accumulating
        -- thousands of individually rounded displacements.
        r[i] = .98 - abs((range[i] + vr[i] * t) % 1.72 - .86)
        -- The beam gains less than half a turn per step. Its relative
        -- angle wraps exactly once per crossing, including through north.
        local after = (a - current) % tau
        if before - after > pi and rate > 0 then
            hit[i] = t
        end
    end
end
local function draw(s, x, y)
    local cx, cy, R, ink = x + s.cx, y + s.cy, s.R, s.ink
    for k = 1, 3 do
        circle(cx, cy, floor(R * k / 3), s.ring)
    end
    line(cx - R, cy, cx + R, cy, DOTTED, s.ring);
    line(cx, cy - R, cx, cy + R, DOTTED, s.ring)
    local nt = floor(T.trail)
    for k = 0, nt - 1 do
        local a = s.a - k * .07
        -- Within the loop nt is positive and k is strictly below nt.
        local level = 8 - floor(k * 7 / nt)
        line(cx, cy, cx + floor(sin(a) * R + .5), cy - floor(cos(a) * R + .5), SOLID, ink[level])
    end
    local b, r, hit = s.b, s.r, s.hit
    local t, fade, zoom = s.t, T.fade, s.zoom
    for i = 1, s.n do
        local age = t - hit[i]
        local lv = 8 - (age * fade) // 1
        if lv >= 1 then
            local rr = r[i] * zoom
            if rr < 1 then
                disc(cx + floor(sin(b[i]) * rr * R + .5), cy - floor(cos(b[i]) * rr * R + .5), lv > 6 and 3 or 2, ink[lv])
            end
        end
    end
end
return {step = 5, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
