-- Vector balls: morph between a trefoil knot, helix and orbital sphere. Native
-- filled circles with small offset specular disks, depth sorted once per update.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, max, sin, cos, sqrt, pi = math.floor, math.min, math.max, math.sin, math.cos, math.sqrt, math.pi
local rgb, disc = lcd.RGB, lcd.drawFilledCircle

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
    local b, a = 0x9365FF, 0x55F1B8
    if t then
        b, a = t.primary, t.accent
    end
    -- Depth selects levels 2 through 6. The specular dot always uses full brightness.
    for i = 2, 6 do
        s.ink[i] = shade(b, 12 + i * 11, 100)
        s.ink[i + 8] = shade(a, 12 + i * 11, 100)
    end
    s.ink[8], s.ink[16] = shade(b, 1), shade(a, 1)
    s.background = t and shade(t.base, .045) or BLACK
end

-- Reuse the last depth order. When depths tie, use the original ball
-- index so even a large jump has the same painter order as a fresh sort.
local function order(ids, z, n)
    for i = 2, n do
        local id = ids[i]
        local depth = z[id]
        local j = i - 1
        while j >= 1 do
            local other = ids[j]
            local prev = z[other]
            if prev < depth or (prev == depth and other < id) then break end
            ids[j + 1] = other
            j = j - 1
        end
        ids[j + 1] = id
    end
end

local N = 16

local function init(w, h, _, theme)
    local s = {w = w, h = h, cx = (w - 1) * .5, cy = (h - 1) * .5, r = min(w, h), t = 0, n = 0,
        timeCarry = 0, morphTime = 0, morphCarry = 0,
        discX = array(2 * N), discY = array(2 * N),
        radii = array(2 * N), colors = array(2 * N), ink = {}}
    palette(s, theme)
    s.pose = {{}, {}, {}}
    s.x = array(N)
    s.y = array(N)
    s.z = array(N)
    s.ids = {}
    for i = 1, N do
        s.ids[i] = i
        local a = (i - 1) * tau / N
        local k = (i - 1) * 3 + 1
        local r = .65 + .24 * cos(3 * a)
        local p = s.pose[1]
        p[k], p[k + 1], p[k + 2] = r * cos(2 * a), .27 * sin(3 * a), r * sin(2 * a)
        p = s.pose[2]
        p[k], p[k + 1], p[k + 2] = .55 * cos(3 * a), (i - 1) / (N - 1) * 1.7 - .85, .55 * sin(3 * a)
        p = s.pose[3]
        local y = 1 - 2 * (i - .5) / N
        r = sqrt(1 - y * y) * .84
        local g = i * pi * (3 - sqrt(5))
        p[k], p[k + 1], p[k + 2] = r * cos(g), y * .84, r * sin(g)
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
    local cached_pose, cached_r = s.pose, s.r
    -- The rotations complete 54 and 29 turns in 100 * tau seconds.
    -- The three five-second poses repeat independently.
    s.t, s.timeCarry = advanceClock(s.t, dt, s.timeCarry, tau * 100)
    s.morphTime, s.morphCarry = advanceClock(s.morphTime, dt, s.morphCarry, 15)
    local t = s.t
    local phase = s.morphTime / 5
    local j = ((phase) // 1)
    local u = max(0, min(1, (phase - j - .52) / .48))
    u = u * u * (3 - 2 * u)
    if input then
        t = t + input.lx * .6
    end
    local p, q = cached_pose[j + 1], cached_pose[(j + 1) % 3 + 1]
    local a = t * .54 + (input and input.rx or 0)
    local b = t * .29 + (input and input.ry or 0)
    local ca, sa, cb, sb = cos(a), sin(a), cos(b), sin(b)
    local scale = cached_r * .44 * 4
    local px, py, pz, cx, cy = s.x, s.y, s.z, s.cx, s.cy
    local k = 1
    for i = 1, N do
        local x, y, z = p[k], p[k + 1], p[k + 2]
        if u > 0 then
            x = x + (q[k] - x) * u
            y = y + (q[k + 1] - y) * u
            z = z + (q[k + 2] - z) * u
        end
        k = k + 3
        local xx = x * ca + z * sa
        z = z * ca - x * sa
        local yy = y * cb - z * sb
        z = y * sb + z * cb
        local f = scale / (4 - z)
        px[i], py[i], pz[i] = cx + xx * f, cy + yy * f, z
    end
    local ids, w, h, rad = s.ids, s.w, s.h, cached_r
    local dx, dy, radii, colors = s.discX, s.discY, s.radii, s.colors
    order(ids, pz, N)
    local n = 0
    for j = 1, N do
        local i = ids[j]
        local z = pz[i]
        local r = ((rad * (.018 + .009 * (z + 1)) + .5) // 1)
        if r < 1 then
            r = 1
        end
        -- Even the helix tips have radius below 1.013. Blending and
        -- rotation keep every depth within the five prepared shades.
        local k = (4 + z * 2 + .5) // 1
        local role = (i % 8 < 4) and 0 or 8
        local x, y = px[i], py[i]
        local ax, ay = ((x + .5) // 1), ((y + .5) // 1)
        local inside = ax - r >= 0 and ay - r >= 0 and ax + r < w and ay + r < h
        if inside then
            n = n + 1
            dx[n], dy[n], radii[n], colors[n] = ax, ay, r, role + k
        end
        if r >= 3 then
            ax, ay = ((x - r * .26 + .5) // 1), ((y - r * .26 + .5) // 1)
            local rr = ((r * .45 + .5) // 1)
            -- For r >= 3 the rounded highlight and its offset fit inside
            -- the ball's bounding box. Only a clipped ball needs a second test.
            if inside or (ax - rr >= 0 and ay - rr >= 0 and ax + rr < w and ay + rr < h) then
                n = n + 1
                dx[n], dy[n], radii[n], colors[n] = ax, ay, rr, role + 8
            end
        end
    end
    s.n = n
end

-- Eight discs per budget check.
local function draw(s, x, y)
    local dx, dy, radii, colors, ink = s.discX, s.discY, s.radii, s.colors, s.ink
    if x == 0 and y == 0 then
        for first = 1, s.n, 8 do
            if usage and usage() >= 75 then return end
            for i = first, min(s.n, first + 7) do
                disc(dx[i], dy[i], radii[i], ink[colors[i]])
            end
        end
    else
        for first = 1, s.n, 8 do
            if usage and usage() >= 75 then return end
            for i = first, min(s.n, first + 7) do
                disc(x + dx[i], y + dy[i], radii[i], ink[colors[i]])
            end
        end
    end
end

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
