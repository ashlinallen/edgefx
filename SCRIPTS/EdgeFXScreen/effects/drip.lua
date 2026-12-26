-- Drip (78). Draw all shadows before the slimmer, offset bodies so touching
-- shapes merge. Right Y controls temperature, right X blows falling drops.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local floor, ceil, min, max, sin, abs, random = math.floor, math.ceil, math.min, math.max, math.sin, math.abs, math.random
local line, fill, tri, disc, rgb = lcd.drawLine, lcd.drawFilledRectangle, lcd.drawFilledTriangle, lcd.drawFilledCircle, lcd.RGB
local D = {drips = 10, visc = 0.12, gravity = 420, ceiling = 22, bulb = 1, outline = 1, pool = 1, shine = 1}
local T = TUNE and TUNE.drip or D
local LOBES, PLOBES = 12, 9
local lobePeriod = 20 * math.pi -- 13 upper cycles and 11 lower cycles.

local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end

local function palette(s, t)
    local accent = t and t.accent or 0x7CFF4F
    s.background = t and shade(t.base, .035) or BLACK
    s.body = shade(accent, 80, 100)
    s.deep = shade(accent, .3)
    s.shine = shade(t and t.highlight or 0xEFFFD0, 1)
end

local function inside(x, radius, width)
    if x < radius then return radius end
    if x + radius >= width then return width - 1 - radius end
    return x
end

local function newDrip(w, i, count)
    local d = {x = floor((i - .5) * w / count + (random() - .5) * 16), len = random() * 30,
        m = random() * .6, rate = .5 + random() * .9, hb = 4 + floor(random() * 4), v = 0, rest = 4 + random() * 8}
    -- Leave room for the fully swollen bulb without moving the root as it grows.
    d.x = inside(d.x, max(d.hb, floor((d.hb + 1) * T.bulb * 1.25 + .5)), w)
    return d
end

-- Only the edge lobes move sideways if the spacing exceeds the maximum
-- radius. Narrow widgets must recheck interior lobes as they swell.
local function placeLobes(x, r, n, w, maxRadius)
    x[0], x[n] = r[0], w - 1 - r[n]
    local spacing = w / n
    if spacing < maxRadius + 1 or not x[1] then
        for k = 1, n - 1 do x[k] = inside(floor(k * spacing + .5), r[k], w) end
    end
end

-- Both passes and any intervening repaints use the same local coordinates.
local function project(s)
    local w, h, t = s.w, s.h, s.t
    local upperR, phase = s.upperR, t * 1.3
    for k = 0, LOBES do
        upperR[k] = floor(7 + 3 * sin(phase + k * 1.7) + .5)
    end
    placeLobes(s.upperX, upperR, LOBES, w, 10)
    for i = 1, s.K do
        local d = s.d[i]
        local r = max(2, floor((d.hb + 1) * T.bulb * (1 + .25 * d.m) + .5))
        local length = min(max(0, floor(d.len)), h - 1 - s.top - r)
        local pinch = max(0, (d.m - .72) / .28)
        d.r, d.length = r, length
        d.stem = max(0, length - floor(r * (.4 + 1.6 * pinch)))
        d.neck = pinch > 0 and max(1, floor(2 * d.hb * (1 - pinch) + .5)) or 0
    end
    s.depth = T.pool > 0 and floor(s.pool + .5) or 0
    if s.depth > 0 then
        phase = t * 1.1
        local lowerY, lowerR, depth = s.lowerY, s.lowerR, s.depth
        for k = 0, PLOBES do
            local r = floor(5 + 2 * sin(phase + k * 2.3) + .5)
            -- Preserve the crest when the submerged half would cross the bottom.
            local lift = r >= depth and ceil((r + 1 - depth) / 2) or 0
            r = r - lift
            lowerY[k], lowerR[k] = h - depth - lift, r
        end
        placeLobes(s.lowerX, lowerR, PLOBES, w, 7)
    end
end

local function init(w, h, trails, theme)
    local s = {w = w, h = h, t = 0, timeCarry = 0, d = {}, drops = {}, beads = {}, free = {},
        top = floor(T.ceiling), K = floor(T.drips), pool = 6,
        upperX = {}, upperR = {}, lowerX = {}, lowerY = {}, lowerR = {}}
    for i = 1, s.K do s.d[i] = newDrip(w, i, s.K) end
    palette(s, theme)
    project(s)
    return s
end

-- Drops and splash beads have the same fields. Recycle retired records within
-- this scene, retaining the original reverse update and impact order.
local function spawn(s, list, x, y, vx, vy, r)
    local p = table.remove(s.free) or {}
    p.x, p.y, p.vx, p.vy, p.r = x, y, vx, vy, r
    list[#list + 1] = p
end

local function retire(s, list, i)
    local p = table.remove(list, i)
    -- Retain at most one drop and two splash beads per rope for reuse.
    if #s.free < 3 * s.K then s.free[#s.free + 1] = p end
end

local function advance(s, dt, input)
    local delta = dt + s.timeCarry
    local elapsed = s.t + delta
    s.timeCarry = delta - (elapsed - s.t)
    s.t = elapsed % lobePeriod
    local warm = 1 + .8 * (input and input.ry or 0)
    s.top = floor(T.ceiling)
    -- The widget supplies up to one scene second. Integrate only the spring
    -- in steps of at most 100 ms, keeping growth and release once per update.
    local steps = max(1, ceil(dt * 10))
    local step = dt / steps
    for i = 1, s.K do
        local d = s.d[i]
        if d.v ~= 0 or d.len < d.rest then
            local v, length = d.v, d.len
            for j = 1, steps do
                v = v + ((d.rest - length) * 50 - v * 5) * step
                length = length + v * step
            end
            d.len = length
            d.v = abs(v) < 2 and abs(length - d.rest) < 1 and 0 or v
        end
        d.m = d.m + dt * T.visc * d.rate * warm
        d.len = d.len + dt * (3 + 40 * d.m * d.m) * warm
        if d.m > 1 or d.len > s.h * .55 then
            local r = max(2, floor(d.hb * T.bulb * 1.5 + .5))
            spawn(s, s.drops, d.x, s.top + d.len, 0, d.len * .5, r)
            d.len = d.len * .5
            d.v = -d.len * 4
            d.m = .05 + random() * .15
            d.rest = 4 + random() * 8
        end
    end
    local wind = (input and input.rx or 0) * 60
    local floorY = s.h - s.pool
    local priorBeads = #s.beads
    for i = #s.drops, 1, -1 do
        local p = s.drops[i]
        p.vy = p.vy + T.gravity * dt
        p.y = p.y + p.vy * dt
        p.vx = p.vx + (wind - p.vx) * min(1, dt * 2)
        p.x = inside(p.x + p.vx * dt, p.r, s.w)
        if p.y + p.r > floorY then
            if T.pool > 0 then
                s.pool = min(s.h * .2, s.pool + p.r * .35)
            end
            for k = -1, 1, 2 do
                spawn(s, s.beads, p.x, floorY - 2, k * (30 + random() * 40),
                    -(60 + random() * 60), max(1, floor(p.r * .4)))
            end
            retire(s, s.drops, i)
        else
            p.px, p.py = floor(p.x), floor(p.y)
        end
    end
    -- On shallow pools consecutive impacts can overlap. Keep the newest
    -- splashes within the two-beads-per-rope budget.
    local overflow = #s.beads - 2 * s.K
    for i = #s.beads, 1, -1 do
        local b = s.beads[i]
        -- The impact happened during this update. A full slow frame can
        -- push a newborn bead back through the pool before its first draw.
        local age = i > priorBeads and min(dt, .1) or dt
        b.vy = b.vy + T.gravity * age
        b.x = b.x + b.vx * age
        b.y = b.y + b.vy * age
        -- Several impacts can raise the pool over the whole splash.
        -- On slow frames clear the new surface and its tallest 7 px crest.
        if age < dt and T.pool > 0 then
            b.y = min(b.y, s.h - s.pool - 8)
        end
        if i <= overflow or (b.y > floorY + 2 and b.vy > 0) then
            retire(s, s.beads, i)
        else
            -- Even a one-pixel bead has a one-pixel offset highlight.
            local margin = max(2, b.r)
            b.px, b.py = inside(floor(b.x), margin, s.w), inside(floor(b.y), margin, s.h)
        end
    end
    s.pool = max(4, s.pool - dt * .6)
    project(s)
end

local function draw(s, x, y)
    local top, w, h = s.top, s.w, s.h
    local upperX, upperR = s.upperX, s.upperR
    local lowerX, lowerY, lowerR = s.lowerX, s.lowerY, s.lowerR
    local ol = T.outline > 0
    local rootY, ropes = y + top, s.d
    for pass = ol and 1 or 2, 2 do
        local o = (pass == 1 or not ol) and 0 or -1
        local ox, oy, cy = x + o, y + o, rootY + o
        local shrink = 2 * o
        local c = pass == 1 and s.deep or s.body
        -- The body covers every shadow row except the ceiling's lower edge.
        if pass == 1 then
            fill(x, rootY - 1, w, 1, c)
        else
            fill(x, y, w, top + o, c)
        end
        for k = 0, LOBES do
            disc(ox + upperX[k], cy, upperR[k] + o, c)
        end
        for i = 1, s.K do
            local d = ropes[i]
            local cx = ox + d.x
            if d.stem > 0 then
                fill(cx - d.hb - o, rootY, 2 * (d.hb + o), d.stem + 2, c)
            end
            -- The last one or two pixels of a pinched neck are shadow only.
            local neck = d.neck + shrink
            if neck > 0 and d.length > d.stem then
                fill(cx - d.neck // 2 - o, rootY + d.stem, neck, d.length - d.stem, c)
            end
            disc(cx, cy + d.length, d.r + o, c)
        end
        for _, p in ipairs(s.drops) do
            local px, py = ox + p.px, oy + p.py
            local r = p.r + o
            disc(px, py, r, c)
            tri(px - r + 1, py, px + r - 1, py, px, max(y, py - r * 2 - 1), c)
        end
        for _, b in ipairs(s.beads) do
            disc(ox + b.px, oy + b.py, max(1, b.r + o), c)
        end
        if s.depth > 0 then
            if pass == 2 then fill(x, y + h - s.depth, w, s.depth, c) end
            for k = 0, PLOBES do
                disc(ox + lowerX[k], oy + lowerY[k], lowerR[k] + o, c)
            end
        end
    end
    if T.shine > 0 then
        for i = 1, s.K do
            local d = ropes[i]
            if d.r >= 3 then
                local offset = d.r // 2 + 1
                fill(x + d.x - offset, rootY + d.length - offset, 2, 2, s.shine)
            end
            if d.length > 14 then
                local xx = x + d.x - d.hb + 2
                line(xx, rootY + 4, xx, rootY + floor(d.length * .45), SOLID, s.shine)
            end
        end
        for _, p in ipairs(s.drops) do
            if p.r >= 3 then
                local offset = floor(p.r * .45)
                fill(x + p.px - offset, y + p.py - offset, 2, 2, s.shine)
            end
        end
        local hy = y + floor(top * .45)
        line(x + 6, hy, x + floor(w * .22), hy, SOLID, s.shine)
    end
end
return {step = 5, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = palette}
