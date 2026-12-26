-- Exact wall intersections on a rectangle. Fixed circular buffer of impacts.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, max = math.floor, math.min, math.max
local rgb, line, disc = lcd.RGB, lcd.drawLine, lcd.drawFilledCircle
local solid = SOLID

local function shade(p, q)
    return rgb(floor(floor(p / 65536) * q + .5), floor((floor(p / 256) % 256) * q + .5), floor((p % 256) * q + .5))
end

local function palette(s, t)
    local b, a = 0x608EE3, 0x9BEFCA
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    local trail, ray, ball = shade(b, .6), shade(b, 1), shade(a, 1)
    -- The 24 completed segments fade in groups of four from oldest to newest.
    local inks = s.inks
    inks[0], inks[1], inks[2] = trail, trail, trail
    inks[3], inks[4], inks[5] = ray, ray, ball
end

local N = 25
local defaultX, defaultY = .57, .81

local function bounce(s)
    local x, y, vx, vy = s.px, s.py, s.vx, s.vy
    local a = (vx > 0 and 1 - x or -x) / vx
    local b = (vy > 0 and 1 - y or -y) / vy
    local dt = min(a, b)
    x, y = x + vx * dt, y + vy * dt
    -- Numerically coincident corner impacts must reflect both axes. The
    -- tolerance is in normalized travel time (far below one LCD pixel).
    if a - dt <= 1e-7 then
        x = vx > 0 and 1 or 0
        vx = -vx
    end
    if b - dt <= 1e-7 then
        y = vy > 0 and 1 or 0
        vy = -vy
    end
    x, y = max(0, min(1, x)), max(0, min(1, y))
    s.head = s.head % N + 1
    s.x[s.head], s.y[s.head] = ((3 + x * (s.w - 7) + .5) // 1), ((3 + y * (s.h - 7) + .5) // 1)
    s.px, s.py, s.vx, s.vy = x, y, vx, vy
end

local function init(w, h, _, theme)
    local s = {w = w, h = h, x = {}, y = {}, inks = {}}
    palette(s, theme)
    s.px, s.py, s.vx, s.vy = .17, .31, defaultX, defaultY
    s.head = 0
    s.elapsed = 0
    for i = 1, N do
        bounce(s)
    end
    return s
end

local function advance(s, dt, input)
    if input then
        dt = min(1, dt * (1 + .35 * input.lx))
    end
    s.elapsed = s.elapsed + dt
    for i = 1, 6 do
        -- Lua32 tick conversion can land just short of an exact hit.
        -- Resolve it with this input, within one microsecond of the wall.
        if s.elapsed < .18 - 1e-6 then break end
        s.elapsed = s.elapsed - .18
        bounce(s)
        -- A centered stick sample is nil. Steer only the outgoing ray.
        local vx = input and defaultX + .24 * input.rx or defaultX
        local vy = input and defaultY + .24 * input.ry or defaultY
        s.vx = s.vx < 0 and -vx or vx
        s.vy = s.vy < 0 and -vy or vy
    end
    s.elapsed = s.elapsed < 1e-6 and 0 or s.elapsed % .18
end

local function draw(s, x, y)
    local inks, ball, count = s.inks, s.inks[5], N
    local k = s.head % count + 1
    local px, py = s.x, s.y
    for first = 0, count - 2, 16 do
        if usage and usage() >= 75 then return end
        for i = first, min(count - 2, first + 15) do
            local j = k % count + 1
            line(x + px[k], y + py[k], x + px[j], y + py[j], solid, inks[i // 4])
            k = j
        end
    end
    -- Move the ray continuously between the most recent impact and next wall.
    local vx, vy = s.vx, s.vy
    local a = (vx > 0 and 1 - s.px or -s.px) / vx
    local b = (vy > 0 and 1 - s.py or -s.py) / vy
    local f = min(a, b) * s.elapsed / .18
    local xx = ((3 + (s.px + vx * f) * (s.w - 7) + .5) // 1)
    local yy = ((3 + (s.py + vy * f) * (s.h - 7) + .5) // 1)
    line(x + px[k], y + py[k], x + xx, y + yy, solid, ball)
    disc(x + xx, y + yy, 2, ball)
end

return {step = 10, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
