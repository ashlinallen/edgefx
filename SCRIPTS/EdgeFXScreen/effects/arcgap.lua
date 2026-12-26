-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local getTime = context and context.getTime or getTime
local getValue = context and context.getValue or getValue
local getUsage = context and context.getUsage or getUsage
-- ID 98. Arc Gap: each stick is an electrode and a jagged arc is
-- strung between wherever your two thumbs are. Close together it goes fat and
-- the whole screen flashes; far apart it thins, stutters and snaps, leaving
-- each electrode hissing until they come back in range. Hands off it runs as
-- a Jacob's ladder: the arc climbs a pair of rails, stretches, breaks at the
-- top and restrikes at the bottom.
-- Hidden data: the TX battery is the voltage (reach, forks, wildness) and a
-- weak link makes the arc miss. Hold SF for gap, volts and link in print.
-- advance() rolls the arc geometry so a repaint can reuse it. A flash uses
-- the framework's clear colour for one update without another fill.
local floor, min, max, sin, cos, abs, random = math.floor, math.min, math.max, math.sin, math.cos, math.abs, math.random
local line, fill, circle, text, rgb, usage = lcd.drawLine, lcd.drawFilledRectangle, lcd.drawCircle, lcd.drawText, lcd.RGB, getUsage
local font = SMLSIZE or 0
local rowHeight = 17
if lcd.sizeText then
    local ok, _, height = pcall(lcd.sizeText, "M", font)
    if ok and type(height) == "number" and height >= 1 and height <= 64 and height % 1 == 0 then
        rowHeight = max(14, height)
    end
end
local getv = getValue
local N = 16                       -- arc segments
local NF, FS = 3, 4                  -- forks, segments per fork
local NB = 5                       -- brush sparks per electrode when the gap is open
local CLIMB = 2.6                  -- seconds for the ladder arc to climb the rails
-- Cache source IDs for this factory. Private readers and missing fields can use names.
local function source(name)
    local lookup = context and context.getFieldInfo or (not context and getFieldInfo)
    local field = lookup and lookup(name)
    local id = type(field) == "table" and field.id
    return type(id) == "number" and id > 0 and id % 1 == 0 and id or name
end
local sf, tx = source("sf"), source("tx-voltage")
local rqly, rssi = source("RQly"), source("RSSI")
local function reveal()
    return getv and (getv(sf) or 0) > 0
end
-- 0..1 TX battery (2S Li-ion 6.6..8.4 V), nil when the radio doesn't report it
local function txBatt()
    local v = getv and getv(tx) or 0
    if v <= 0 then return nil, 0 end
    return max(0, min(1, (v - 6.6) / 1.8)), v
end
-- 0..100 link quality (ELRS RQly, else RSSI), 0 = no link
local function linkQ()
    if not getv then return 0 end
    local q = getv(rqly) or 0
    if q <= 0 then
        q = getv(rssi) or 0
    end
    return max(0, min(100, q))
end
local function mix(a, target, percent)
    local r, g, b = a >> 16, (a >> 8) & 255, a & 255
    if percent == 0 then return rgb(r, g, b) end
    return rgb(floor(r + ((target >> 16) - r) * percent / 100 + .5),
        floor(g + (((target >> 8) & 255) - g) * percent / 100 + .5),
        floor(b + ((target & 255) - b) * percent / 100 + .5))
end
local function background(s)
    return s.flash and s.flashbg or (s.after and s.glowbg or s.bg)
end
local function palette(s, t)
    local bg, halo, metal = 0x05070D, 0x58B0FF, 0xC8CCD4
    if t then
        halo = t.accent or halo;
        metal = t.highlight or metal
        local b = t.base or bg
        bg = floor((b >> 16) * .10) * 65536 + floor(((b >> 8) & 255) * .10) * 256 + floor((b & 255) * .10)
    end
    local white = t and t.base == 0 and t.accent == 0 and 0 or 0xFFFFFF
    s.bg = mix(bg, bg, 0)
    s.core = white == 0 and s.bg or rgb(255, 255, 255)
    s.halo = mix(halo, bg, 0)
    s.dim = mix(halo, bg, 55)
    s.gink = mix(halo, bg, 72)
    s.metal = mix(metal, bg, 0)
    s.rail = mix(white, bg, 80)
    s.text = mix(white, bg, 20)
    s.flashbg = mix(halo, white, 62)
    s.glowbg = mix(bg, halo, 16)
    s.dark = mix(bg, halo, 25)
    s.background = background(s)
end
local function init(w, h, _, theme)
    local s = {w = w, h = h, t = 0, hand = 0, quiet = 9, climb = 0, rest = 0, lit = false, flash = false, wide = 0, after = false, vert = false,
        ax = {}, ay = {}, gx = {}, gy = {}, ghost = false, fk = {}, nf = 0, br = {}, nb = 0,
        lx = 0, ly = 0, rx = 0, ry = 0, gap = 0, volt = 1, volts = 0, link = 0, miss = false}
    for i = 1, N + 1 do s.ax[i], s.ay[i], s.gx[i], s.gy[i] = 0, 0, 0, 0 end
    for i = 1, NF * FS * 4 do s.fk[i] = 0 end
    for i = 1, NB * 2 * 4 do s.br[i] = 0 end
    s.ok = w >= 24 and h >= 16
    s.x0, s.x1, s.y0, s.y1 = 2, w - 3, 2, h - 3
    palette(s, theme)
    return s
end
local function clip(s, x, y)
    x, y = floor(x + .5), floor(y + .5)
    if x < s.x0 then x = s.x0 elseif x > s.x1 then x = s.x1 end
    if y < s.y0 then y = s.y0 elseif y > s.y1 then y = s.y1 end
    return x, y
end
-- one jagged path from a to b by midpoint displacement, into fixed arrays
local function strike(s, ax, ay, bx, by, len, amp)
    local X, Y = s.ax, s.ay
    local dx, dy = bx - ax, by - ay
    local nx, ny = 0, 1
    if len > 0 then
        nx, ny = -dy / len, dx / len
    end
    X[1], Y[1], X[N + 1], Y[N + 1] = ax, ay, bx, by
    local step, d = N, amp
    while step > 1 do
        local half = step // 2
        for i = 1 + half, N + 1, step do
            local o = (random() * 2 - 1) * d
            X[i] = (X[i - half] + X[i + half]) * .5 + nx * o
            Y[i] = (Y[i - half] + Y[i + half]) * .5 + ny * o
        end
        step = half;
        d = d * .60
    end
    -- The two electrodes are already rounded and clipped.
    for i = 2, N do X[i], Y[i] = clip(s, X[i], Y[i]) end
    s.vert = abs(dy) > abs(dx)
end
-- Use radio centiseconds so Speed and sticks cannot shorten the cooldown.
-- Standalone hosts without a clock use scene time.
local function tryFlash(s, striking, now)
    if s.flashAt then
        local elapsed = (now - s.flashAt) & 0xffffffff
        if (elapsed & 0x80000000) ~= 0 then
            s.flashAt = now -- Rebase on clock rewind and wait the full interval.
            return false
        end
        if elapsed < s.coolTicks then return false end
    end
    s.flashAt = now
    s.coolTicks = striking and 50 or max(35, 25 + 50 * random())
    return true
end
local function advance(s, dt, input)
    -- Screen requests the first projection at dt=0. Later zero steps are inert.
    if not s.ok or dt < 0 or (dt == 0 and s.on ~= nil) then return end
    dt = min(dt, .25)
    s.t = s.t + dt
    local w, h = s.w, s.h
    -- Sample immediately, then every five radio seconds regardless of Speed.
    local now = getTime and (getTime() & 0xffffffff) or floor(s.t * 100)
    local elapsed = s.sampleAt and now - s.sampleAt
    if not elapsed or elapsed >= 500 or elapsed < 0 then
        s.sampleAt = now
        local b, v = txBatt()
        s.volt, s.volts, s.link = b or 1, v, linkQ()
    end
    -- hands on or off: ease between your thumbs and the ladder
    if input then
        s.quiet = 0
    else
        s.quiet = s.quiet + dt
    end
    local goal = s.quiet < 1.5 and 1 or 0
    s.hand = s.hand + (goal - s.hand) * min(1, dt * 5)
    if abs(goal - s.hand) < .01 then
        s.hand = goal
    end
    local k = s.hand
    -- the ladder: two rails in a V, the arc climbing between them
    if k < 1 then
        if s.rest > 0 then
            s.rest = s.rest - dt
        else
            s.climb = s.climb + dt / CLIMB * (.55 + .9 * s.climb)
            if s.climb >= 1 then
                s.climb = 0;
                s.rest = .35;
                s.restrike = true
            end
        end
    end
    local p = s.climb
    local mid = w * .5
    local jy = h * (.88 - .78 * p)
    local jl, jr = mid - w * (.04 + .19 * p), mid + w * (.04 + .19 * p)
    -- your thumbs: each electrode in its own half
    local ilx, ily, irx, iry = 0, 0, 0, 0
    if input then
        ilx, ily, irx, iry = input.lx or 0, input.ly or 0, input.rx or 0, input.ry or 0
    end
    -- Both sticks span the rows that fit the full five-pixel stud.
    local midY, halfY = (s.y0 + s.y1) * .5, (s.y1 - s.y0) * .5
    local tlx, tly = w * (.30 + .20 * ilx), midY - halfY * ily
    local trx, try = w * (.70 + .20 * irx), midY - halfY * iry
    -- Use absolute throttle because the relative axis can saturate mid-sweep.
    if input and input.throttlePosition then
        local scale = halfY * input.gain / 1024
        local target = midY - input.throttlePosition * scale
        local y = s.throttleY or target
        s.throttleY = y + (target - y) * input.response
        s.throttleRight = input.right
        s.parkedY = midY - input.throttle * scale
    elseif input then
        s.throttleY, s.parkedY = nil, nil
    else
        -- The sampler goes quiet inside the startup deadband. Finish the
        -- return to the parked position before easing back onto the ladder.
        s.throttleY = s.parkedY
    end
    if s.throttleY then
        if s.throttleRight then try = s.throttleY else tly = s.throttleY end
    end
    local lx, ly = jl + (tlx - jl) * k, jy + (tly - jy) * k
    local rx, ry = jr + (trx - jr) * k, jy + (try - jy) * k
    lx, ly = clip(s, lx, ly)
    rx, ry = clip(s, rx, ry)
    s.lx, s.ly, s.rx, s.ry = lx, ly, rx, ry
    local gap = ((rx - lx) ^ 2 + (ry - ly) ^ 2) ^ .5
    s.gap = gap
    -- voltage sets the reach; past it the arc snaps, and it needs to come
    -- back well inside before it restrikes
    local reach = w * (.44 + .22 * s.volt)
    local was = s.lit
    if k < .5 then
        s.lit = s.rest <= 0
    elseif s.lit then
        if gap > reach then
            s.lit = false
        end
    elseif gap < reach * .85 then
        s.lit = true
    end
    -- a weak link makes the arc miss now and then
    local q = s.link
    s.miss = s.lit and q > 0 and q < 70 and random() < (70 - q) / 70 * .55
    local on = s.lit and not s.miss
    -- flash: on a strike, and while the electrodes are nearly touching
    local close = 1 - min(1, gap / reach)
    local striking = not was or s.restrike
    local f = on and (striking or (k >= .5 and close > .8)) and tryFlash(s, striking, now)
    s.restrike = false
    s.after, s.flash = s.flash, f
    s.background = background(s)
    -- Retain the previous strike for the dotted ghost by swapping buffers.
    s.ghost = s.on == true
    if s.ghost and on then
        s.ax, s.ay, s.gx, s.gy = s.gx, s.gy, s.ax, s.ay
    end
    s.on = on
    s.nf, s.nb = 0, 0
    if on then
        strike(s, lx, ly, rx, ry, gap, gap * (.13 + .10 * s.volt) + 3)
        s.wide = close > .55 and 2 or (close > .12 and 1 or 0)
        -- forks: short branches off the arc that go nowhere
        local F = s.fk
        local nf = min(NF, floor(1 + 2.4 * s.volt * random() + .5))
        local X, Y = s.ax, s.ay
        for j = 1, nf do
            local i = random(2, N)
            local px, py = X[i], Y[i]
            local ang = random() * 6.283
            local seg = 6 + gap * .05
            for q2 = 1, FS do
                ang = ang + (random() - .5) * 1.6
                local nx2, ny2 = clip(s, px + cos(ang) * seg, py + sin(ang) * seg)
                local o = ((j - 1) * FS + q2 - 1) * 4
                F[o + 1], F[o + 2], F[o + 3], F[o + 4] = px, py, nx2, ny2
                px, py = nx2, ny2
            end
        end
        s.nf = nf
    else
        -- open gap: each electrode hisses toward the other
        local B = s.br
        local ux, uy = 1, 0
        if gap > 0 then
            ux, uy = (rx - lx) / gap, (ry - ly) / gap
        end
        for e = 0, 1 do
            local ex, ey = e == 0 and lx or rx, e == 0 and ly or ry
            local sgn = e == 0 and 1 or -1
            for j = 1, NB do
                local a = (random() - .5) * 2.2
                local ca, sa = cos(a), sin(a)
                local dxx, dyy = (ux * ca - uy * sa) * sgn, (ux * sa + uy * ca) * sgn
                local l = 6 + random() * (14 + 22 * s.volt)
                local o = (e * NB + j - 1) * 4
                B[o + 1], B[o + 2], B[o + 3], B[o + 4] = ex, ey, clip(s, ex + dxx * l, ey + dyy * l)
            end
        end
        s.nb = NB * 2
    end
end
local function draw(s, x, y)
    if not s.ok then return end
    local show = reveal() and s.w >= 200 and s.h >= 120
    -- the ladder rails, only while your hands are off
    if s.hand < .5 then
        local w, h, mid = s.w, s.h, s.w * .5
        line(x + floor(mid - w * .04), y + floor(h * .90), x + floor(mid - w * .24), y + floor(h * .06), s.hand > .2 and DOTTED or SOLID, s.rail)
        line(x + floor(mid + w * .04), y + floor(h * .90), x + floor(mid + w * .24), y + floor(h * .06), s.hand > .2 and DOTTED or SOLID, s.rail)
    end
    if s.on then
        local X, Y = s.ax, s.ay
        local ox, oy = s.vert and 1 or 0, s.vert and 0 or 1
        local halo, core = s.flash and s.dark or s.halo, s.flash and s.dark or s.core
        local wide = s.wide
        -- last update's arc, fading: every other point, dotted
        if s.ghost and wide < 1 and not show and not s.flash then
            local GX, GY = s.gx, s.gy
            for i = 1, N - 1, 2 do
                line(x + GX[i], y + GY[i], x + GX[i + 2], y + GY[i + 2], DOTTED, s.gink)
            end
        end
        -- halo either side, then the white core between: 3, 4 or 5 pixels
        -- across as the electrodes close in
        -- a short fat arc needs half the corners, so the close-up costs less
        local st = wide == 2 and 2 or 1
        local lo, hi = wide == 2 and -2 or -1, wide == 0 and 1 or 2
        local xl, yl = x + ox * lo, y + oy * lo
        local xh, yh = x + ox * hi, y + oy * hi
        for i = 1, N, st do
            local ax, ay, bx, by = X[i], Y[i], X[i + st], Y[i + st]
            line(xl + ax, yl + ay, xl + bx, yl + by, SOLID, halo)
            line(xh + ax, yh + ay, xh + bx, yh + by, SOLID, halo)
        end
        if usage and usage() >= 75 then return end
        for k = lo + 1, hi - 1 do
            local u, v = x + ox * k, y + oy * k
            for i = 1, N, st do
                line(u + X[i], v + Y[i], u + X[i + st], v + Y[i + st], SOLID, core)
            end
        end
        local F = s.fk
        for i = 1, s.nf * FS * 4, 4 do
            line(x + F[i], y + F[i + 1], x + F[i + 2], y + F[i + 3], SOLID, halo)
        end
    else
        local B = s.br
        for i = 1, s.nb * 4, 4 do
            line(x + B[i], y + B[i + 1], x + B[i + 2], y + B[i + 3], SOLID, s.halo)
        end
    end
    -- the electrodes: a metal stud with a ring, and a glow ring while it arcs
    local m = s.flash and s.dark or s.metal
    local lx, ly, rx, ry, w, h = s.lx, s.ly, s.rx, s.ry, s.w, s.h
    fill(x + lx - 2, y + ly - 2, 5, 5, m);
    fill(x + rx - 2, y + ry - 2, 5, 5, m)
    if lx >= 7 and ly >= 7 and lx <= w - 8 and ly <= h - 8 then
        circle(x + lx, y + ly, 5, m)
    end
    if rx >= 7 and ry >= 7 and rx <= w - 8 and ry <= h - 8 then
        circle(x + rx, y + ry, 5, m)
    end
    if s.on and not s.flash then
        if lx >= 11 and ly >= 11 and lx <= w - 12 and ly <= h - 12 then
            circle(x + lx, y + ly, 9, s.dim)
        end
        if rx >= 11 and ry >= 11 and rx <= w - 12 and ry <= h - 12 then
            circle(x + rx, y + ry, 9, s.dim)
        end
    end
    if show then
        local c = (s.flash and s.dark or s.text) + font
        text(x + 6, y + 4, string.format("GAP %d  %s", floor(s.gap + .5), s.lit and (s.miss and "MISS" or "ARC") or "OPEN"), c)
        local bottom = y + s.h - rowHeight - 2
        text(x + 6, bottom, s.volts > 0 and string.format("%.1f V", s.volts) or "NO BATT", c)
        text(x + s.w - 70, bottom, s.link > 0 and string.format("LINK %d", floor(s.link)) or "NO RX", c)
    end
end
return {step = 5, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true, opaque = false}
