-- Parallax Strata. Right X controls travel speed and direction, right Y controls altitude.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local floor, min, sin, abs = math.floor, math.min, math.sin, math.abs
local line, rgb = lcd.drawLine, lcd.RGB

local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end

local function palette(s, t)
    local primary = t and t.primary or 0x4A6CFF
    s.background = t and shade(t.base, .035) or BLACK
    s.ink[1] = shade(primary, 58, 100)
    s.ink[2] = shade(t and t.accent or 0xFF7A4A, 80, 100)
    s.ink[3] = shade(t and t.highlight or 0xFFF0D8, 1)
    s.hatch = shade(primary, 76, 100)
end

local T = TUNE and TUNE.strata or {travel = 60, amp = 1, hatch = 2, seg = 24}
local layers = {
    {sp = .18, y = .40, amp = .16, f = .014, g = .031},
    {sp = .45, y = .58, amp = .20, f = .011, g = .026},
    {sp = 1.0, y = .78, amp = .20, f = .009, g = .021}
}

-- One sample per vertex. A larger custom grid uses the same buffers in
-- consecutive batches rather than growing the scene with the tuning value.
local capacity = 25
local function projectX(s, segments, first, last)
    local samples, columns = s.samples, s.columns
    local width = (s.w - 1) / segments
    for i = 0, last do
        local sx = (first + i) * width
        samples[i], columns[i] = sx, floor(sx + .5)
    end
end

local function init(w, h, trails, theme)
    local s = {w = w, h = h, ink = {}, pos = {0, 0, 0}, carry = {0, 0, 0}, v = 60, alt = 0,
        heights = {{}, {}, {}}, columns = {}, samples = {}}
    local segments = floor(T.seg)
    if segments < capacity then
        projectX(s, segments, 0, segments)
        s.segments = segments
    end
    palette(s, theme)
    return s
end

-- Each layer's f, g and 4.1*f are multiples of .0001 radians per pixel.
-- Wrap in layer coordinates so all three waves complete whole turns together.
local period = 20000 * math.pi
local bound = period * .5
local function advance(s, dt, input)
    local k = min(1, dt * 2)
    local tv = T.travel + 160 * (input and input.rx or 0)
    s.v = s.v + (tv - s.v) * k
    s.alt = s.alt + ((input and input.ry or 0) - s.alt) * k
    s.amp = nil
    local travel, positions, carry = s.v * dt, s.pos, s.carry
    for i = 1, 3 do
        -- Retain float32 rounding error even when a step is smaller than one ULP.
        local delta = travel * layers[i].sp + carry[i]
        local previous = positions[i]
        local pos = previous + delta
        carry[i] = delta - (pos - previous)
        if pos > bound then
            pos = pos - period
        elseif pos < -bound then
            pos = pos + period
        end
        positions[i] = pos
    end
end

local function draw(s, x, y)
    local h, ampScale = s.h, T.amp
    local segments, hatch = floor(T.seg), floor(T.hatch)
    local bottom, hatchInk = y + h - 1, s.hatch
    local columns, samples = s.columns, s.samples
    -- Only local coordinates are reused. Hatching, offsets and all inks
    -- stay live even on a repaint without an intervening advance.
    local same = segments == s.segments
    if same and s.amp == ampScale then
        for li = 1, 3 do
            local heights = s.heights[li]
            local pat, color = li == 3 and SOLID or DOTTED, s.ink[li]
            local spacing = li == 3 and hatch > 0
            local px, py
            for i = 0, segments do
                local xx, yy = x + columns[i], y + heights[i]
                if px then line(px, py, xx, yy, pat, color) end
                if spacing and i % hatch == 0 and yy + 4 <= bottom then
                    line(xx, yy + 4, xx, bottom, DOTTED, hatchInk)
                end
                px, py = xx, yy
            end
        end
        return
    end
    s.segments = nil
    for li = 1, 3 do
        local l = layers[li]
        local off = s.pos[li]
        local by = h * (l.y + s.alt * (.1 * li - .2))
        local amp = h * l.amp * ampScale
        local pat = li == 3 and SOLID or DOTTED
        local c = s.ink[li]
        local f, g, seed = l.f, l.g, li * 1.9
        local seed2, seed3 = seed * 2.3, seed * .7
        local px, py
        local spacing = li == 3 and hatch > 0
        local heights = s.heights[li]
        for first = 0, segments, capacity do
            local last = segments - first
            if last >= capacity then last = capacity - 1 end
            if not same then projectX(s, segments, first, last) end
            -- Hatch indices refer to the whole ridge, including earlier batches.
            local firstHatch = spacing and -first % hatch
            for i = 0, last do
                -- Folding the sine makes sharp peaks and soft valleys.
                local wx = samples[i] + off
                local phase = wx * f
                local r = 1 - abs(sin(phase + seed))
                local q = 1 - abs(sin(wx * g + seed2))
                local ridge = r * r * .75 + q * q * .4 + sin(phase * 4.1 + seed3) * .08 - .45
                local row = floor(by - amp * ridge + .5)
                heights[i] = row
                local xx, yy = x + columns[i], y + row
                if px then line(px, py, xx, yy, pat, c) end
                if spacing and i % hatch == firstHatch and yy + 4 <= bottom then
                    line(xx, yy + 4, xx, bottom, DOTTED, hatchInk)
                end
                px, py = xx, yy
            end
        end
    end
    s.segments = segments < capacity and segments or nil
    s.amp = ampScale
end

return {step = 5, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = palette}
