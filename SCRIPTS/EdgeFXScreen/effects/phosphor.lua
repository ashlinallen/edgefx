-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- EdgeTX 2.12 color LCD; geometry is cached between motion updates.
local min, max, sin, cos, abs = math.min, math.max, math.sin, math.cos, math.abs
local tau = 2 * math.pi
local line, rgb, solid = lcd.drawLine, lcd.RGB, SOLID

-- Carry float32 addition error forward before wrapping each clock.
local function advanceClock(t, dt, carry, period)
    local delta = dt + carry
    local total = t + delta
    return total % period, delta - (total - t)
end

-- The idle curve and live trail never coexist. Reuse the same 56 screen
-- points and join neighbours in painter order without copying old samples.
local function draw(s, x, y)
    local px, py, ink, used = s.tx, s.ty, s.ink, s.used
    if used == 0 then
        local phase = 1 + (s.colorTime * 17) // 1
        if x == 0 and y == 0 then
            for i = 1, 55 do
                line(px[i], py[i], px[i + 1], py[i + 1], solid, ink[(i + phase) % 56 // 7])
            end
        else
            for i = 1, 55 do
                line(x + px[i], y + py[i], x + px[i + 1], y + py[i + 1], solid, ink[(i + phase) % 56 // 7])
            end
        end
        line(x + px[56], y + py[56], x + px[1], y + py[1], solid, ink[phase % 56 // 7])
    else
        local j = (s.head - used - 1) % 56 + 1
        local ax, ay = x + px[j], y + py[j]
        if used == 1 then
            line(x + s.markLeft, ay, x + s.markRight, ay, solid, ink[7])
            return
        end
        local prefix = used - 1 - s.repeated
        for i = 1, prefix do
            j = j % 56 + 1
            local bx, by = x + px[j], y + py[j]
            line(ax, ay, bx, by, solid, ink[i // 7])
            ax = bx
            ay = by
        end
        -- A held stick can fill the history with one rounded position.
        -- Keep every sample's line and ink, in the same painter order.
        for i = prefix + 1, used - 1 do
            line(ax, ay, ax, ay, solid, ink[i // 7])
        end
    end
end
local function setPalette(s, t)
    -- Both animation paths select zero-based bands of seven edges.
    local ink = s.ink
    if not t then
        for i = 1, 8 do ink[i - 1] = rgb(5 + i * 6, 20 + i * 29, 8 + i * 9) end
        return
    end
    ink[0] = t.shade(t.primary, 60, 100)
    ink[1] = t.shade(t.primary, 85, 100)
    for i = 3, 6 do ink[i - 1] = t.shade(t.accent, 43 + (i - 3) * 18, 100) end
    ink[6] = t.shade(t.highlight, 75, 100)
    ink[7] = t.shade(t.highlight, 1)
end

local function init(w, h, trails, theme)
    local s = {w = w, h = h, cx = (w - 1) * .5, cy = (h - 1) * .5,
        t = 0, timeCarry = 0, colorTime = 0, colorCarry = 0,
        cos = {}, sin = {}, ink = {}, tx = {}, ty = {},
        head = 1, used = 0, live = 0}
    for i = 0, 55 do
        local a = i * tau / 56;
        s.cos[i + 1] = cos(a * 3);
        s.sin[i + 1] = sin(a * 3);
        s.cos[i + 57] = cos(a * 2);
        s.sin[i + 57] = sin(a * 2);
        s.tx[i + 1] = s.cx;
        s.ty[i + 1] = s.cy
    end
    setPalette(s, theme)
    return s
end

local function advance(s, dt, input)
    local cached_tx, cached_w, cached_ty, cached_cy, cached_h = s.tx, s.w, s.ty, s.cy, s.h
    -- The axes complete 40 and 13 turns in 50 * tau seconds. The ramp
    -- travels 17 full laps in 56 seconds. Both keep running during live input.
    s.t, s.timeCarry = advanceClock(s.t, dt, s.timeCarry, 50 * tau)
    s.colorTime, s.colorCarry = advanceClock(s.colorTime, dt, s.colorCarry, 56)
    local a, b = input and max(-1, min(1, input.rx + .5 * input.lx)) or 0, input and max(-1, min(1, input.ry + .35 * input.ly)) or 0
    if abs(a) + abs(b) > .08 then
        s.live = 2
    elseif dt > 0 then
        local remaining = s.live - dt
        s.live = remaining > .00001 and remaining or 0
    end
    if s.live > 0 then
        local h = s.head;
        local x = s.cx + a * (cached_w - 3) * .48
        if s.used == 0 then
            -- Expand the first marker before rounding its two endpoints.
            s.markLeft, s.markRight = (x - 1 + .5) // 1, (x + 1 + .5) // 1
        end
        cached_tx[h] = (x + .5) // 1
        cached_ty[h] = (cached_cy - b * (cached_h - 3) * .48 + .5) // 1
        -- Count only the trailing edges, including repeated rounded positions
        -- across the wrap. The first sample after idle has no predecessor.
        local previous = (h - 2) % 56 + 1
        if s.used > 0 and cached_tx[previous] == cached_tx[h] and cached_ty[previous] == cached_ty[h] then
            s.repeated = min(55, s.repeated + 1)
        else
            s.repeated = 0
        end
        s.head = h % 56 + 1;
        s.used = min(56, s.used + 1)
    else
        s.used = 0;
        local a, b = s.t * .8, s.t * .26;
        local ca, sa, cb, sb = cos(a), sin(a), cos(b), sin(b)
        local rx, ry = (cached_w - 3) * .48, (cached_h - 3) * .48;
        local si, co, cx, cy = s.sin, s.cos, s.cx, cached_cy
        for i = 1, 56 do
            cached_tx[i] = (cx + rx * (si[i] * ca + co[i] * sa) + .5) // 1
            local j = i + 56
            cached_ty[i] = (cy + ry * (si[j] * cb + co[j] * sb) + .5) // 1
        end
    end
end
return {step = 10, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = setPalette}
