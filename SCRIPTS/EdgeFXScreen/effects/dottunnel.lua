-- Dot tunnel: 4 depth slices, 12 cached angular points; near dots enlarge.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos, pi = math.floor, math.min, math.sin, math.cos, math.pi
local rgb, disc, point = lcd.RGB, lcd.drawFilledCircle, lcd.drawPoint

local tau = 2 * pi

local function array(n)
    local a = {}
    for i = 1, n do a[i] = 0 end
    return a
end

local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end

-- Color indices are retained in the geometry buffer; a palette change doesn't
-- advance the clock, recreate geometry or require a frame update.
local function palette(s, t)
    local b, a = 0x5161F5, 0x36F6E0
    if t then
        b, a = t.primary, t.accent
    end
    for i = 1, 8 do
        s.ink[i] = shade(b, 12 + i * 11, 100)
        s.ink[i + 8] = shade(a, 12 + i * 11, 100)
    end
    s.background = t and shade(t.base, .045) or BLACK
end

local function init(w, h, trails, theme)
    local s = {w = w, h = h, cx = (w - 1) * .5, cy = (h - 1) * .5, r = min(w, h), t = 0, n = 0,
        timeCarry = 0, x = array(48), y = array(48), radius = array(16), shade = array(48), ink = {}}
    palette(s, theme)
    s.depthPhase = 0
    s.cos, s.sin, s.role = {}, {}, {}
    for i = 1, 12 do
        local a = (i - 1) * tau / 12
        s.cos[i], s.sin[i] = cos(a), sin(a)
        s.role[i] = i % 4 == 0 and 8 or 0
    end
    return s
end

local function advance(s, dt, input)
    local cached_r = s.r
    -- Carry the float32 addition error into the next step, before wrapping.
    local delta = dt + s.timeCarry
    local elapsed = s.t + delta
    s.timeCarry = delta - (elapsed - s.t)
    local t = elapsed % (tau * 100)
    s.t = t
    -- The angular clock wraps after a nonintegral number of depth cycles.
    local frac = (s.depthPhase + dt * .72) % 1
    s.depthPhase = frac
    local co, si, role = s.cos, s.sin, s.role
    local px, py, radius, shade = s.x, s.y, s.radius, s.shade
    local n, w, h = 0, s.w, s.h
    local dx, dy = 0, 0
    if input then
        dx = cached_r * (input.rx * .30 + input.lx * .08)
        dy = cached_r * input.ry * .30
    end
    for j = 4, 1, -1 do
        local z = j - frac
        local scale = cached_r * .72 / (z + .28)
        local a = t * .42 + z * .32
        local ca, sa = cos(a), sin(a)
        local cx = s.cx + cached_r * .16 * sin(t * .65 + z * .42)
        local cy = s.cy + cached_r * .11 * cos(t * .48 + z * .37)
        cx, cy = cx + dx, cy - dy
        -- Scale is positive and z never exceeds four.
        local r = min(3, (scale * .019 + .5) // 1)
        local k = min(8, (9 - z * 2 + .5) // 1)
        -- Distinct depths have distinct levels (two apart before rounding,
        -- only the nearest can reach 8). Store each layer's radius for
        -- both of its inks, so visible dots need only a position and level.
        radius[k], radius[k + 8] = r, r
        local right, bottom = w - r, h - r
        for i = 1, 12 do
            local c, d = co[i], si[i]
            local y = (cy + scale * (c * sa + d * ca) + .5) // 1
            if y >= r and y < bottom then
                local x = (cx + scale * (c * ca - d * sa) + .5) // 1
                if x >= r and x < right then
                    n = n + 1
                    px[n], py[n], shade[n] = x, y, role[i] + k
                end
            end
        end
    end
    s.n = n
end

local function draw(s, x, y)
    local px, py, radius, shade, c = s.x, s.y, s.radius, s.shade, s.ink
    if x == 0 and y == 0 then
        for first = 1, s.n, 8 do
            if usage and usage() >= 75 then return end
            for i = first, min(s.n, first + 7) do
                local level = shade[i]
                local r, k = radius[level], c[level]
                if r == 0 then
                    point(px[i], py[i], k)
                else
                    disc(px[i], py[i], r, k)
                end
            end
        end
    else
        for first = 1, s.n, 8 do
            if usage and usage() >= 75 then return end
            for i = first, min(s.n, first + 7) do
                local level = shade[i]
                local r, k = radius[level], c[level]
                if r == 0 then
                    point(x + px[i], y + py[i], k)
                else
                    disc(x + px[i], y + py[i], r, k)
                end
            end
        end
    end
end

return {step = 10, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
