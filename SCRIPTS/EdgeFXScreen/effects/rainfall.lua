-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- ID 81. Rain: three depths of falling streaks.
-- Depth is speed, length, ink and pattern together: far drops are short, slow,
-- DOTTED base; near drops are long, fast, SOLID highlight. Wind leans every streak
-- by its own fall speed, so near rain slants less than far rain relative to its
-- length (true parallax, not one shared angle). Near drops that land throw a two-line
-- splash that lives for three frames. Rarely, lightning: a brief filled
-- flash, then a forked bolt that fades down the ramp. About 100 calls.
-- Fog: two banks of DOTTED rows (a 25% screen, no alpha needed) drift with the wind
-- between the far rain and the near rain, plus a ground mist. When lightning
-- strikes, the fog lights up from inside for the length of the flash.
-- Sticks: right X = wind, right Y = how hard it rains.
local floor, min, max, sin, random = math.floor, math.min, math.max, math.sin, math.random
local line, fill, rgb = lcd.drawLine, lcd.drawFilledRectangle, lcd.RGB
local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end
-- theme.lua ramp: 1-3 primary, 4-6 accent, 7-8 highlight.
local function palette(s, t)
    local b, a, h = 0x3F6FB8, 0x8FC4FF, 0xE8F4FF
    if t then
        b, a, h = t.primary, t.accent, t.highlight
    end
    s.background = t and shade(t.base, .035) or BLACK
    for i = 1, 3 do s.ink[i] = shade(b, 22 + i * 18, 100) end
    for i = 4, 6 do s.ink[i] = shade(a, 48 + (i - 3) * 16, 100) end
    s.ink[7] = shade(h, .75)
    s.ink[8] = shade(h, 1)
    s.flash = shade(b, .55)
    s.fogc = {shade(b, .16), shade(b, .24), shade(b, .34)}
    s.foglit = shade(a, 70, 100)
end
local function ax(input, k)
    return input and input[k] or 0
end
local D = {count = 96, wind = 60, bolt = 20, splash = 14, fog = 0.6}
local T = TUNE and TUNE.rain or D
local LAYER = {
    {v = 260, len = 8, pat = DOTTED, ink = 3},
    {v = 420, len = 16, pat = SOLID, ink = 5},
    {v = 640, len = 28, pat = SOLID, ink = 7}
}
local function drop(w)
    local layer = random() < .45 and 1 or random() < .6 and 2 or 3
    return layer, random() * (w + 120) - 60
end
local function init(w, h, trails, theme)
    local N = floor(T.count)
    local s = {
        w = w, h = h, ink = {}, t = 0, carry = 0, wind = 0, rate = .7, next = 8 + random() * 12, N = N,
        -- Dense particle and splash columns keep spawn and impact free of table allocations.
        layer = {}, x = {}, y = {}, sp = {}, age = {},
        fall = {}, drift = {}, slant = {},
        bank = {
            {x = w * .25, y = floor(h * .38), hw = w * .42, rows = 9, v = .35, ph = 0},
            {x = w * .8, y = floor(h * .64), hw = w * .5, rows = 10, v = .6, ph = 2}
        }
    }
    for _, b in ipairs(s.bank) do b.span = w + 2 * b.hw end
    for i = 1, N do
        s.layer[i], s.x[i] = drop(w)
        s.y[i] = -random() * h
    end
    palette(s, theme)
    return s
end
local function makeBolt(s)
    local x = s.w * (.2 + .6 * random())
    local y = 0
    local pts = {x, y}
    while y < s.h * .7 do
        x = x + (random() - .5) * 40
        y = y + 12 + random() * 18
        pts[#pts + 1] = x
        pts[#pts + 1] = y
    end
    local k = 4 + 2 * floor(random() * ((#pts / 2) - 3)) - 1
    local fork = {pts[k], pts[k + 1]}
    local fx, fy = pts[k], pts[k + 1]
    for _ = 1, 4 do
        fx = fx + (random() - .3) * 30
        fy = fy + 14 + random() * 12
        fork[#fork + 1] = fx
        fork[#fork + 1] = fy
    end
    return {p = pts, f = fork, age = 0}
end
-- Wind and the two fog waves complete 13, 30 and 39 turns together.
local period = 200 * math.pi
local function advance(s, dt, input)
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    s.t = t % period
    s.wind = s.wind + ((T.wind * sin(s.t * .13) + 220 * ax(input, "rx")) - s.wind) * min(1, dt)
    s.rate = s.rate + ((.65 + .35 * ax(input, "ry")) - s.rate) * min(1, dt)
    local active = floor(s.N * max(.1, s.rate))
    s.active = active
    local wind, h = s.wind, s.h
    local drift = wind * dt
    local layer, px, py, w = s.layer, s.x, s.y, s.w
    -- All drops in a layer share these displacements until impact.
    local fall, offset = s.fall, s.drift
    for i = 1, 3 do
        local v = LAYER[i].v
        fall[i], offset[i] = v * dt, drift * (v / 640)
    end
    local splash, age = s.sp, s.age
    for i = 1, s.N do
        local l = layer[i]
        local y = py[i] + fall[l]
        if y >= h then
            local v = LAYER[l].v
            if l == 3 and i <= active and #splash < T.splash then
                -- The near drop moves at wind speed only until it hits the ground.
                local hit = px[i] + wind * ((h - py[i]) / v)
                local index = #splash + 1
                splash[index], age[index] = hit, 0
            end
            -- Carry remaining time at the new speed. Fold extra crossings into
            -- one cycle so a long step never needs a catch-up loop or extra RNG.
            local depth, x = drop(w)
            local distance = ((y - h) / v * LAYER[depth].v) % (h + 20)
            layer[i], py[i] = depth, distance - 20
            px[i] = x + wind * (distance / 640)
        else
            py[i] = y
            px[i] = px[i] + offset[l]
        end
    end
    for i = #splash, 1, -1 do
        age[i] = age[i] + 1
        if age[i] > 3 then
            table.remove(splash, i)
            table.remove(age, i)
        end
    end
    if s.bolt then
        s.bolt.age = s.bolt.age + dt
        if s.bolt.age > .9 then s.bolt = nil end
    end
    for _, b in ipairs(s.bank) do
        b.x = b.x + (8 + s.wind * .08) * b.v * dt
        if b.x - b.hw > s.w then
            b.x = b.x - b.span
        elseif b.x + b.hw < 0 then
            b.x = b.x + b.span
        end
    end
    s.next = s.next - dt * (.5 + s.rate)
    if s.next <= 0 then
        s.bolt = makeBolt(s)
        s.next = T.bolt * (.5 + random())
    end
end
-- Intersect an integer segment with the local viewport before adding offsets.
-- Only crossing segments need division. Preserve endpoint order for dotted lines.
local function segment(s, x, y, x1, y1, x2, y2, style, color)
    local right, bottom = s.w - 1, s.h - 1
    if x1 < 0 or x2 < 0 or x1 > right or x2 > right or y1 < 0 or y2 < 0 or y1 > bottom or y2 > bottom then
        if x1 < 0 and x2 < 0 or x1 > right and x2 > right
            or y1 < 0 and y2 < 0 or y1 > bottom and y2 > bottom then return end
        local dx, dy = x2 - x1, y2 - y1
        local first, last = 0, 1
        if x1 < 0 then first = -x1 / dx elseif x1 > right then first = (right - x1) / dx end
        if x2 < 0 then last = -x1 / dx elseif x2 > right then last = (right - x1) / dx end
        if y1 < 0 then first = max(first, -y1 / dy) elseif y1 > bottom then first = max(first, (bottom - y1) / dy) end
        if y2 < 0 then last = min(last, -y1 / dy) elseif y2 > bottom then last = min(last, (bottom - y1) / dy) end
        if first > last then return end
        x2, y2 = floor(x1 + dx * last + .5), floor(y1 + dy * last + .5)
        x1, y1 = floor(x1 + dx * first + .5), floor(y1 + dy * first + .5)
    end
    line(x + x1, y + y1, x + x2, y + y2, style, color)
end
local function poly(s, x, y, p, c)
    for i = 1, #p - 3, 2 do
        segment(s, x, y, floor(p[i]), floor(p[i + 1]), floor(p[i + 2]), floor(p[i + 3]), SOLID, c)
    end
end
local function drops(s, x, y, ink, firstLayer, lastLayer)
    local layer, px, py, width, layers, slant = s.layer, s.x, s.y, s.w, LAYER, s.slant
    for i = 1, s.active do
        local l = layer[i]
        if l >= firstLayer and l <= lastLayer and py[i] >= 0 then
            local L = layers[l]
            local x1, y1 = floor(px[i]), floor(py[i])
            local x2, y2 = floor(px[i] - slant[l]), y1 - L.len
            if x1 >= 0 and x1 < width and x2 >= 0 and x2 < width and y2 >= 0 then
                line(x + x1, y + y1, x + x2, y + y2, L.pat, ink[L.ink])
            elseif (x1 >= 0 or x2 >= 0) and (x1 < width or x2 < width) then
                segment(s, x, y, x1, y1, x2, y2, L.pat, ink[L.ink])
            end
        end
    end
end
local function draw(s, x, y)
    local ink, h = s.ink, s.h
    local b = s.bolt
    if b then
        if b.age < .07 then fill(x, y, s.w, h, s.flash) end
        -- advance retires the bolt after .9 seconds, while level 1 is still visible.
        local lv = 8 - floor(b.age * 8)
        poly(s, x, y, b.p, ink[lv])
        poly(s, x, y, b.f, ink[max(1, lv - 2)])
    end
    local slant, wind = s.slant, s.wind
    for i = 1, 3 do
        local layer = LAYER[i]
        slant[i] = wind * layer.len / layer.v
    end
    drops(s, x, y, ink, 1, 2)
    local fog = T.fog
    if fog > 0 then
        local lit = b and b.age < .25
        local w = s.w
        -- each bank is a lens of DOTTED rows; width breathes on a slow sine so the edge never looks cut
        for _, bk in ipairs(s.bank) do
            local ph = bk.ph + s.t * .3
            local baseX, baseY, width = bk.x, bk.y, bk.hw
            local breath, sway, span = ph * 1.3, width * .18, bk.span
            local n = floor(bk.rows * fog + .5)
            local den = n + 1
            for r = -n, n do
                local e = 1 - (r / den) ^ 2
                -- billow: each row's centre and width wander on their own slow sines, so the edge is ragged, not cut
                local hw = width * e * (.7 + .3 * sin(breath + r * .9))
                local cx = baseX + sway * sin(ph + r * .55)
                local ry = baseY + r * 3
                -- A billowing row may cross the seam before or after its bank.
                -- Its width never exceeds span - w, so only one copy can show.
                local left, right = cx - hw, cx + hw
                if left >= w then
                    left, right = left - span, right - span
                elseif right < 0 then
                    left, right = left + span, right + span
                end
                if left < w and right >= 0 and ry >= 0 and ry < h then
                    left = left < 0 and 0 or floor(left)
                    right = right >= w and w - 1 or floor(right)
                    line(x + left, y + ry, x + right, y + ry, DOTTED,
                        lit and s.foglit or s.fogc[e > .7 and 3 or e > .35 and 2 or 1])
                end
            end
        end
        -- ground mist: rows thicken toward the ground
        local m = min(floor(6 * fog + .5), (h + 1) // 3)
        for r = 0, m - 1 do
            local row = y + h - 2 - r * 3
            line(x, row, x + s.w - 1, row, DOTTED, lit and s.foglit or s.fogc[r < 2 and 3 or r < 4 and 2 or 1])
        end
    end
    drops(s, x, y, ink, 3, 3)
    local bottom = h - 1
    for i = 1, #s.sp do
        local age = s.age[i]
        local r = 2 + age * 3
        local px = floor(s.sp[i])
        local lo, hi, top = px - r, px + r, bottom - r
        local color = ink[7 - age]
        -- A splash is symmetric. Clip only when a visible arm crosses the edge.
        if lo >= 0 and hi < s.w and top >= 0 then
            line(x + px, y + bottom, x + lo, y + top, SOLID, color)
            line(x + px, y + bottom, x + hi, y + top, SOLID, color)
        elseif hi >= 0 and lo < s.w then
            segment(s, x, y, px, bottom, lo, top, SOLID, color)
            segment(s, x, y, px, bottom, hi, top, SOLID, color)
        end
    end
end
return {step=5, init=init, advance=advance, draw=draw, setPalette=palette, initSetsPalette=true}
