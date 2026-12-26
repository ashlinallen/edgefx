-- Stage Wash: a scrolling gel strip and two counter-rotating masks over a fan of rays.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local floor, min, max, sin, cos, abs = math.floor, math.min, math.max, math.sin, math.cos, math.abs
local line, disc, rgb = lcd.drawLine, lcd.drawFilledCircle, lcd.RGB
local T = TUNE and TUNE.stagewash or {rays = 40, scroll = .35, gobo = .5, spread = 2.3, soft = .12}
local period = 200 * math.pi -- 110 and 63 mask turns, 21 pan cycles.
local sourceGap = 25 -- Distance from the virtual source to the last visible row.

local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end

local function palette(s, t)
    local b, a, h = 0x2A4BD7, 0xFF5FA2, 0xFFF1C8
    if t then
        b, a, h = t.primary, t.accent, t.highlight
    end
    s.background = t and shade(t.base, .035) or BLACK
    s.floor = shade(b, .12)
    -- Rows match the three zero-based gel bands. Each runs from center to wing.
    local base, accent, highlight = s.filter[0], s.filter[1], s.filter[2]
    base[1], base[2], base[3] = shade(b, 76, 100), shade(b, 58, 100), shade(b, 40, 100)
    accent[1], accent[2], accent[3] = shade(a, 96, 100), shade(a, 80, 100), shade(a, 64, 100)
    highlight[1], highlight[2], highlight[3] = shade(h, 1), shade(h, .75), shade(h, .5)
end

local function init(w, h, trails, theme)
    local s = {w = w, h = h, half = (w - 1) * .5, len = h * 1.45, filter = {[0] = {}, {}, {}},
        t = 0, timeCarry = 0, off = 0, scrollCarry = 0, pan = 0, gobo = T.gobo}
    palette(s, theme)
    return s
end

-- Carry float32 addition error forward before wrapping either phase.
local function advancePhase(value, step, carry, cycle)
    local delta = step + carry
    local total = value + delta
    return total % cycle, delta - (total - value)
end

local function advance(s, dt, input)
    s.t, s.timeCarry = advancePhase(s.t, dt, s.timeCarry, period)
    local speed = T.scroll + 1.6 * (input and input.rx or 0)
    s.off, s.scrollCarry = advancePhase(s.off, speed * dt, s.scrollCarry, 3)
    local target = (input and input.lx or 0) * .6 + .18 * sin(s.t * .21)
    s.pan = s.pan + (target - s.pan) * min(1, dt * 3)
    s.gobo = max(0, min(1, T.gobo - .5 * (input and input.ry or 0)))
end

local function draw(s, x, y)
    local last = floor(T.rays) - 1
    local half, len, pan, spread = s.half, s.len, s.pan, T.spread
    local filter, off, soft = s.filter, s.off, T.soft
    local bottom = y + s.h - 1
    local gap, solid, dotted = sourceGap, SOLID, DOTTED
    local height = s.h - 1 + gap
    local phaseA, phaseB, threshold = s.t * 1.1, s.t * .63, s.gobo * 1.6 - .9
    line(x, bottom - 17, x + s.w - 1, bottom - 17, SOLID, s.floor)
    for i = 0, last do
        local g = sin(i * .83 + phaseA) + .7 * sin(i * .29 - phaseB)
        if g > threshold then
            local u = i / last
            local wing = u - .5
            local angle = wing * spread + pan
            local dx, rise = sin(angle) * len, cos(angle) * len
            -- A ray must cross the bottom edge before it can reach either side.
            local span = abs(dx)
            if rise > gap and span * gap <= half * rise then
                local start = half + dx * gap / rise
                local stop = rise > height and height / rise or 1
                if span > half then
                    local side = half / span
                    if side < stop then stop = side end
                end
                local gel = (u * 3 + off) % 3
                local band = gel // 1
                local style = gel - band < soft and dotted or solid
                local depth = (wing > .46 or wing < -.46) and 3 or (wing > .36 or wing < -.36) and 2 or 1
                line(x + floor(start + .5), bottom, x + floor(half + dx * stop + .5),
                    y + floor(height - rise * stop + .5), style, filter[band][depth])
            end
        end
    end
    disc(x + floor(half), bottom - 5, 5, s.filter[2][1])
end

return {step = 5, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
