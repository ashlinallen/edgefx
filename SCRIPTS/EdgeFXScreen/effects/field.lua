-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- EdgeTX 2.12 color LCD; geometry is cached between motion updates.
local min, sin, cos = math.min, math.sin, math.cos
local tau = 2 * math.pi
-- Stretch and spin repeat together after 20 and 11 turns respectively (.55 = 11/20).
local motionPeriod = 20 * tau
local line, rgb, solid = lcd.drawLine, lcd.RGB, SOLID
local function draw(s, x, y)
    local px, py, inks = s.x, s.y, s.ink
    for ring = 1, #s.role do
        local first = (ring - 1) * 9 + 1
        local ink = inks[s.role[ring]]
        if x == 0 and y == 0 then
            for i = first, first + 7 do
                line(px[i], py[i], px[i + 1], py[i + 1], solid, ink)
            end
        else
            local ax, ay = x + px[first], y + py[first]
            for i = first + 1, first + 8 do
                local bx, by = x + px[i], y + py[i]
                line(ax, ay, bx, by, solid, ink)
                ax, ay = bx, by
            end
        end
    end
end
local function setPalette(s, t)
    local ink = s.ink
    if not t then
        for i = 1, 8 do ink[i] = rgb(80 + i * 21, 15 + i * 13, 2 + i * 3) end
        return
    end
    local shade = t.shade
    for i = 1, 3 do ink[i] = shade(t.primary, .35 + i * .2) end
    for i = 4, 6 do ink[i] = shade(t.accent, 50 + (i - 3) * 16, 100) end
    ink[7] = shade(t.highlight, .8)
    ink[8] = shade(t.highlight, 1)
end
local function init(w, h, trails, theme)
    local s = {cx = (w - 1) * .5, cy = (h - 1) * .5, r = min(w, h) * .46,
        t = 0, timeCarry = 0, motionOffset = 0, ink = {}, role = {},
        ux = {}, uy = {}, x = {}, y = {}, rx = {}, ry = {}}
    for i = 1, 54 do s.x[i], s.y[i] = 0, 0 end
    for i = 1, 8 do
        local a = (i - 1) * tau / 8 + tau / 16;
        s.ux[i] = cos(a);
        s.uy[i] = sin(a);
        s.rx[i] = 0;
        s.ry[i] = 0
    end
    setPalette(s, theme)
    return s
end
local function advance(s, dt, input)
    local cached_ux, cached_uy, cached_x, cached_y = s.ux, s.uy, s.x, s.y
    -- An hour is exactly 1,728 pulses. Carry the other two phases across the reset.
    local delta = dt + s.timeCarry
    local elapsed = s.t + delta
    s.timeCarry = delta - (elapsed - s.t)
    if elapsed >= 3600 then
        elapsed = elapsed - 3600
        s.motionOffset = (s.motionOffset + 3600) % motionPeriod
    end
    s.t = elapsed
    local pulse = (elapsed * .48) % 1
    local t = elapsed + s.motionOffset
    local spin = .12 * sin(t * .55) + (input and input.rx * .9 + input.lx * .45 or 0);
    local ca, sa = cos(spin), sin(spin)
    local rx, ry = s.rx, s.ry
    for i = 1, 8 do
        local a, b = cached_ux[i], cached_uy[i];
        rx[i], ry[i] = a * ca - b * sa, a * sa + b * ca
    end
    local cx, cy, n = s.cx, s.cy, 0
    local scale = input and (1 - .32 * math.abs(input.ly)) or 1
    local stretchScale = input and (1 - .35 * math.abs(input.ry)) or 1
    for j = 1, 6 do
        local u = ((j - 1) / 6 + pulse) % 1;
        local r = s.r * (.08 + .88 * u) * scale
        s.role[j] = min(8, 1 + ((1 - u) * 8 // 1))
        local stretch = r * (.9 + .08 * sin(t + j * .3)) * stretchScale
        for i = 1, 8 do
            cached_x[n + i] = (cx + rx[i] * r + .5) // 1
            cached_y[n + i] = (cy + ry[i] * stretch + .5) // 1
        end
        -- Repeat only the closing vertex. Adjacent sides share every other point.
        cached_x[n + 9], cached_y[n + 9] = cached_x[n + 1], cached_y[n + 1]
        n = n + 9
    end
end
return {step = 15, init = init, advance = advance, draw = draw, setPalette = setPalette, initSetsPalette = true}
