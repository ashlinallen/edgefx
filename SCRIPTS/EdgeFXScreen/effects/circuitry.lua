-- Orthogonal PCB traces with a bounded, stick-controlled bend per lane.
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
    local b, a = 0x298F91, 0x9AF9D7
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    s.odd, s.even = shade(b, .6), shade(b, .8)
    s.pad, s.pulse = shade(b, 1), shade(a, 1)
end

local N = 9

-- The nine lanes repeat three horizontal layouts. A horizontal
-- deflection moves only the bends, a vertical one only the exit rows.
local function geometry(s, rx, ry)
    local w = s.w
    if rx ~= s.bendX then
        local bend, split = s.bend, s.split
        for i = 1, 3 do
            bend[i] = max(4, min(split[i] - 1, (w * (.12 + .09 * (i % 3) + .18 * rx)) // 1))
        end
        s.bendX = rx
    end
    if ry ~= s.bendY then
        -- The 0.42 lane limit keeps adjacent traces separated and pads in bounds.
        local lane = (s.h - 6) / N
        local mix = .22 * (1 - math.abs(ry))
        local odd, even = lane * (-mix - .42 * ry), lane * (mix - .42 * ry)
        local start, finish, sum = s.start, s.finish, s.sum
        for j = 1, N do
            local off = j % 2 == 0 and even or odd
            local row = (3 + (j - .5) * lane + off) // 1
            finish[j] = row
            sum[j] = w - 7 + math.abs(row - start[j])
        end
        s.bendY = ry
    end
end

local function init(w, h, _, theme)
    -- Rounded bends can come within two rows at heights 48-50 and 52-53.
    -- At 51 the five-pixel lane spacing keeps at least three rows between centers.
    local s = {w = w, h = h, phase = 0, dotRadius = (h < 54 and h ~= 51) and 1 or 2}
    palette(s, theme)
    s.bend, s.split, s.start, s.finish = {}, {}, {}, {}
    s.sum, s.sx, s.sy = {}, {}, {}
    for i = 1, 3 do s.split[i] = (w * (.64 + .08 * (i % 3))) // 1 end
    local lane = (h - 6) / N
    for j = 1, N do s.start[j] = (3 + (j - .5) * lane) // 1 end
    geometry(s, 0, 0)
    return s
end

local function advance(s, dt, input)
    local rx = input and input.rx or 0
    local ry = input and input.ry or 0
    if rx ~= s.bendX or ry ~= s.bendY then
        geometry(s, rx, ry)
    end
    -- Keep the original axis weights. Full deflection scales travel to
    -- 30-170% of normal, with left vertical already applied to dt by Screen.
    local rate = 1 + .4 * rx + .2 * ry + .1 * (input and input.lx or 0)
    local phase = (s.phase + dt * .22 * rate) % 1
    s.phase = phase
    local start, finish, bend, split = s.start, s.finish, s.bend, s.split
    local sum, sx, sy, run = s.sum, s.sx, s.sy, s.w - 7
    for j = 1, N do
        local dist = (phase + j * .137) % 1 * sum[j]
        local i = (j - 1) % 3 + 1
        local x1, x2, y0, y1 = bend[i], split[i], start[j], finish[j]
        local first, rise = x1 - 3, sum[j] - run
        -- Preserve the four original interpolation intervals. Combining
        -- the two final straight segments can change Lua32 rounding.
        if dist < first then
            sx[j], sy[j] = (3 + first * (dist / first) + .5) // 1, y0
        else
            dist = dist - first
            if dist < rise then
                -- Keep the interpolated coordinate a float even at the integer clamp.
                sx[j], sy[j] = x1 + 0.0, (y0 + (y1 - y0) * (dist / rise) + .5) // 1
            else
                dist = dist - rise
                local length = x2 - x1
                if dist >= length then
                    dist = dist - length
                    x1, length = x2, s.w - 4 - x2
                end
                sx[j], sy[j] = (x1 + length * (dist / length) + .5) // 1, y1
            end
        end
    end
end

local function draw(s, x, y)
    local bends, splits, starts, finishes = s.bend, s.split, s.start, s.finish
    local sx, sy = s.sx, s.sy
    local odd, even, pad, pulse = s.odd, s.even, s.pad, s.pulse
    local dotRadius, left, right = s.dotRadius, x + 3, x + s.w - 4
    for j = 1, N do
        if usage and (j - 1) % 3 == 0 and usage() >= 75 then return end
        local k = (j - 1) % 3 + 1
        local ink = j % 2 == 0 and even or odd
        local bend, split = x + bends[k], x + splits[k]
        local start, finish = y + starts[j], y + finishes[j]
        line(left, start, bend, start, solid, ink)
        line(bend, start, bend, finish, solid, ink)
        line(bend, finish, split, finish, solid, ink)
        line(split, finish, right, finish, solid, ink)
        disc(left, start, 1, pad)
        disc(x + sx[j], y + sy[j], dotRadius, pulse)
    end
end

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
