-- Two strands share a phase basis; paired node radii convey depth without sorting.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, max, sin, cos = math.floor, math.min, math.max, math.sin, math.cos
local rgb, line, disc = lcd.RGB, lcd.drawLine, lcd.drawFilledCircle
local solid = SOLID

local function round(x)
    return floor(x + .5)
end

local function shade(p, q)
    return rgb(round(floor(p / 65536) * q), round((floor(p / 256) % 256) * q), round((p % 256) * q))
end

local function palette(s, t)
    local b, a = 0x43D8EB, 0xE779C9
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    s.rung = shade(b, .46)
    s.primaryRear, s.primaryNear = shade(b, .64), shade(b, 1)
    s.accentRear, s.accentNear = shade(a, .64), shade(a, 1)
end

local N = 16
local angularSpeed = 1.4
-- 1.4 = 7/5. Dividing first gives the nearer Lua32 period for a full turn.
local rotationPeriod = math.pi / 7 * 10
local halfLife = .35
local responseTime = halfLife / math.log(2)

local function init(w, h, _, theme)
    local cy = (h - 1) * .5
    local s = {cx = (w - 1) * .5, r = min(w, h), w = w, t = 0, carry = 0, boost = 0,
        primaryX = {}, accentX = {}}
    palette(s, theme)
    s.u = {}
    s.v = {}
    s.rowY = {}
    s.primaryFront = {}
    s.primaryRadius = {}
    s.accentRadius = {}
    for i = 1, N do
        local a = (i - 1) * .62
        s.u[i] = cos(a)
        s.v[i] = sin(a)
        s.rowY[i] = round(cy + ((i - 1) / (N - 1) - .5) * (h - 3) * .91)
    end
    return s
end

local function advance(s, dt, input)
    local u, v, cx, size = s.u, s.v, s.cx, s.r
    local primaryX, accentX, primaryFront = s.primaryX, s.accentX, s.primaryFront
    local primaryRadius, accentRadius = s.primaryRadius, s.accentRadius
    -- Keep the relative stick weights and ease only the extra spin speed.
    -- Integrate over the whole step so the coast travels equally far at any FPS.
    local target = input and (input.rx * 1.6 + input.lx * .6 + input.ry * .8) or 0
    local change = (target - s.boost) * (1 - .5 ^ (dt / halfLife))
    s.boost = s.boost + change
    local travel = (1 + target) * dt - change * responseTime
    -- Preserve fractional travel through forward and reverse turns.
    local step = travel + s.carry
    local total = s.t + step
    s.carry = step - (total - s.t)
    s.t = total % rotationPeriod
    local t = s.t
    local c, k = cos(t * angularSpeed), sin(t * angularSpeed)
    local r = (s.w - 3) * .43
    for i = 1, N do
        local a, b = u[i], v[i]
        local x = a * c - b * k
        local d = b * c + a * k
        primaryX[i] = (cx + x * r + .5) // 1
        accentX[i] = (cx - x * r + .5) // 1
        primaryFront[i] = d >= 0
        primaryRadius[i] = max(1, (size * (.012 + .008 * d) + .5) // 1)
        accentRadius[i] = max(1, (size * (.012 - .008 * d) + .5) // 1)
    end
end

local function draw(s, x, y)
    local primaryX, accentX, rowY = s.primaryX, s.accentX, s.rowY
    local primaryRadius, accentRadius, primaryFront = s.primaryRadius, s.accentRadius, s.primaryFront
    local rung = s.rung
    local primaryRear, primaryNear = s.primaryRear, s.primaryNear
    local accentRear, accentNear = s.accentRear, s.accentNear
    for first = 1, N, 8 do
        if usage and usage() >= 75 then return end
        for i = first, min(N, first + 7) do
            local a, b, yy = x + primaryX[i], x + accentX[i], y + rowY[i]
            line(a, yy, b, yy, solid, rung)
            if primaryFront[i] then
                disc(b, yy, accentRadius[i], accentRear)
                disc(a, yy, primaryRadius[i], primaryNear)
            else
                disc(a, yy, primaryRadius[i], primaryRear)
                disc(b, yy, accentRadius[i], accentNear)
            end
        end
    end
end

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
