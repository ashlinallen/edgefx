-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local floor, min, max, random = math.floor, math.min, math.max, math.random
local line, rgb = lcd.drawLine, lcd.RGB
local solid = SOLID

local function bounce(p, v, limit, dt)
    p = p + v * dt
    if p >= 0 and p <= limit then return p, v end
    -- Valid motion needs at most one reflection. Cap unexpected overshoot
    -- so invalid state cannot trap the firmware in a bounce loop.
    for i = 1, 4 do
        if p < 0 then
            p, v = -p, -v
        elseif p > limit then
            p, v = 2 * limit - p, -v
        else
            return p, v
        end
    end
    if p ~= p or p < 0 or p > limit then
        error("Invalid bounce state")
    end
    return p, v
end

local HUES = 96 -- 3.75-degree bins; fewer color conversions, no large LUT.
local function color(hue, v)
    local h = hue * (6 / HUES)
    local sector = floor(h)
    local a = floor(v * (h - sector) + 0.5)
    local b = v - a
    if sector == 0 then return rgb(v, a, 0) end
    if sector == 1 then return rgb(b, v, 0) end
    if sector == 2 then return rgb(0, v, a) end
    if sector == 3 then return rgb(0, b, v) end
    if sector == 4 then return rgb(a, 0, v) end
    return rgb(v, 0, b)
end

local function newShape(n)
    local s = { pos = {}, vel = {}, history = {}, ageHue = {}, ageInk = {}, head = 0, count = 0 }
    for i = 1, n do
        s.history[i] = {0, 0, 0, 0, 0, 0, 0, 0, 0}
        s.ageHue[i], s.ageInk[i] = -1, 0
    end
    return s
end

-- Ring buffers and color caches are reused; no tables created during animation.
local function nextFrame(s, n)
    local head = s.head + 1
    if head > n then
        head = 1
    end
    s.head = head
    if s.count < n then
        s.count = s.count + 1
    end
    local f = s.history[head]
    f[9] = floor(s.hue * HUES)
    return f
end

local function cacheHues(s, n, fade)
    local history, ageHue, ageInk = s.history, s.ageHue, s.ageInk
    local j = s.head
    for age = 1, s.count do
        local hue = history[j][9]
        if ageHue[age] ~= hue then
            ageHue[age] = hue
            ageInk[age] = color(hue, fade[age])
        end
        j = j - 1
        if j == 0 then
            j = n
        end
    end
end

local function initialize(w, width, height, theme)
    w.width, w.height = width, height
    w.steer = min((width - 1) / 480, (height - 1) / 320)
    local scale = min(width / 480, height / 320)
    local hue = random()
    for k = 1, 2 do
        local s = w.shapes[k]
        s.hue = (hue + (k - 1) * 0.5) % 1
        for i = 1, 4 do
            local j = 2 * i - 1
            local right = i == 2 or i == 3
            local bottom = i >= 3
            s.pos[j] = ((right and 0.55 or 0.12) + 0.33 * random()) * (width - 1)
            s.pos[j + 1] = ((bottom and 0.55 or 0.12) + 0.33 * random()) * (height - 1)
            s.vel[j] = (35 + 50 * random()) * scale * (random(0, 1) == 0 and -1 or 1)
            s.vel[j + 1] = (25 + 40 * random()) * scale * (random(0, 1) == 0 and -1 or 1)
        end
        local f = nextFrame(s, w.trails)
        for i = 1, 8 do f[i] = floor(s.pos[i] + .5) end
        if not theme then cacheHues(s, w.trails, w.fade) end
    end
end

local function advance(w, dt, input)
    local xmax, ymax = w.width - 1, w.height - 1
    for k = 1, 2 do
        local s = w.shapes[k]
        local p, v = s.pos, s.vel
        s.hue = (s.hue + dt * 0.035) % 1
        if input then
            local ax, ay = k == 1 and input.lx or input.rx, k == 1 and input.ly or input.ry
            local scale = w.steer
            local low, high = -140 * scale, 140 * scale
            -- From three pixels per side, initial speeds fit the limit
            -- and reflections only reverse them. Coast on centered axes.
            for axis = 1, 2 do
                local demand = axis == 1 and ax or -ay
                if demand ~= 0 or xmax < 2 or ymax < 2 then
                    local change = demand * 160 * scale * dt
                    for i = axis, 8, 2 do
                        local speed = v[i] + change
                        if speed < low then speed = low
                        elseif speed > high then speed = high end
                        v[i] = speed
                    end
                end
            end
        end
        local f = nextFrame(s, w.trails)
        for i = 1, 7, 2 do
            p[i], v[i] = bounce(p[i], v[i], xmax, dt)
            local j = i + 1
            p[j], v[j] = bounce(p[j], v[j], ymax, dt)
            f[i], f[j] = floor(p[i] + .5), floor(p[j] + .5)
        end
        if not w.themed then cacheHues(s, w.trails, w.fade) end
    end
end

local function polygon(f, ink, x, y)
    local x1, y1, x2, y2, x3, y3, x4, y4 = f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8]
    if x ~= 0 then
        x1, x2, x3, x4 = x + x1, x + x2, x + x3, x + x4
    end
    if y ~= 0 then
        y1, y2, y3, y4 = y + y1, y + y2, y + y3, y + y4
    end
    line(x1, y1, x2, y2, solid, ink)
    line(x2, y2, x3, y3, solid, ink)
    line(x3, y3, x4, y4, solid, ink)
    line(x4, y4, x1, y1, solid, ink)
end

local function setPalette(w, t)
    w.themed = t ~= nil
    for k = 1, 2 do
        local s = w.shapes[k]
        if t then
            -- Themed colors depend only on age, even as the history wraps.
            local inks = s.ageInk
            local p = k == 1 and t.primary or t.accent
            for age = 1, w.trails do
                inks[age] = t.shade(p, w.fade[age], 255)
            end
        else
            for age = 1, w.trails do s.ageHue[age] = -1 end
            cacheHues(s, w.trails, w.fade)
        end
    end
end
local function init(width, height, trails, theme)
    trails = max(1, min(12, floor(tonumber(trails) or 6)))
    local w = {trails = trails, shapes = {newShape(trails), newShape(trails)}, fade = {}}
    for age = 0, trails - 1 do
        local b = 1 - 0.88 * age / max(1, trails - 1)
        w.fade[age + 1] = floor(255 * b * b + 0.5)
    end
    initialize(w, width, height, theme)
    if theme then setPalette(w, theme) end
    return w
end
local function draw(w, x, y)
    local a, b, n = w.shapes[1], w.shapes[2], w.trails
    -- Both shapes record one frame per advance and share a ring position.
    local j = a.head - a.count + 1
    if j <= 0 then j = j + n end
    local first, second, ink1, ink2 = a.history, b.history, a.ageInk, b.ageInk
    -- Oldest to newest, interleaved, with no per-line modulus or color conversion.
    for age = a.count, 1, -1 do
        polygon(first[j], ink1[age], x, y)
        polygon(second[j], ink2[age], x, y)
        j = j % n + 1
    end
end
return {step = 15, init = init, advance = advance, draw = draw, setPalette = setPalette, initSetsPalette = true}
