-- Four continuous streams, steered by the sticks. Repaint from saved rows.
local context = ...
local nativeLCD = not (context and context.lcd)
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local getUsage = context and context.getUsage or getUsage
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local fill, rgb, usage = lcd.drawFilledRectangle, lcd.RGB, getUsage
local AXES = {"lx", "ly", "rx", "ry"}
local PULSE = {.5, .625, .75, .625, .5, .375}
local D = {every = .28, age = 6} -- Scene seconds per sample; rows per shade step.
local T = TUNE and TUNE.waterfall or D
local function positive(value, fallback)
    return type(value) == "number" and value == value and value > 0 and value < math.huge and value or fallback
end
local every = max(.03, positive(T.every, D.every))
local age = positive(T.age, D.age)
local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end
local function palette(s, t)
    -- The shared theme uses the native LCD. Keep private LCDs and standalone
    -- role tables on the local path along with the built-in colors.
    if nativeLCD and t and t.ramp and t.shade then
        s.background = t.shade(t.base, .035)
        for i = 1, 8 do s.ink[i] = t.ramp(t, i) end
        return
    end
    local b, a, h = 0x1F4FFF, 0x00E0C0, 0xF4FFB0
    if t then
        b, a, h = t.primary, t.accent, t.highlight
    end
    s.background = t and shade(t.base, .035) or BLACK
    for i = 1, 3 do s.ink[i] = shade(b, 22 + i * 18, 100) end
    for i = 4, 6 do s.ink[i] = shade(a, 48 + (i - 3) * 16, 100) end
    s.ink[7] = shade(h, .75)
    s.ink[8] = shade(h, 1)
end
local function init(w, h, trails, theme) -- Each saved row can hold up to one run per bin, so cap both axes.
    local s = {bins = min(32, max(1, floor(w))), rowCount = min(22, max(1, floor(h))),
        acc = 0, head = 0, pulse = 1, spec = {}, ink = {}, edges = {}, rowY = {}, fade = {},
        previous = {}, liveRuns = {n = 0}, rowRuns = {}}
    -- Mirror rounded boundaries so half-pixel ties balance across the screen.
    for b = 0, s.bins // 2 do
        local edge = floor(b * w / s.bins + .5)
        s.edges[b] = edge
        s.edges[s.bins - b] = w - edge
    end
    for r = 0, s.rowCount do s.rowY[r] = floor(r * h / s.rowCount) end
    -- A row only changes brightness at these history positions. Even
    -- fractional age steps can have at most eight visible transitions.
    local last = 0
    for r = 1, s.rowCount - 1 do
        local dim = min(8, floor(r / age))
        if dim > last then
            local n = #s.fade
            s.fade[n + 1], s.fade[n + 2] = r, dim - last
            last = dim
        end
    end
    -- The live band occupies the first row, even in a one-pixel viewport.
    for r = 1, s.rowCount - 1 do s.rowRuns[r] = {n = 0} end
    for b = 1, s.bins do s.spec[b] = 0 end
    palette(s, theme)
    return s
end
-- Cache positive runs only when signal/history changes, never during repaint.
-- Pack one run per Lua32 integer, low bits first: level (4), width (13),
-- then local x. Both dimensions fit even at the 4096-pixel widget limit.
-- Resolve the palette only at draw time.
local function runs(s)
    local out, edges, row = s.liveRuns, s.edges, s.spec
    local n, left, prev = 0, 0, 0
    for b = 1, s.bins do
        local lv = (row[b] * 8 + .5) // 1
        if lv > 8 then lv = 8 end
        row[b] = lv
        if lv ~= prev then
            local edge = edges[b - 1]
            if prev > 0 then
                n = n + 1
                out[n] = (left << 17) | ((edge - left) << 4) | prev
            end
            left, prev = edge, lv
        end
    end
    if prev > 0 then
        n = n + 1
        out[n] = (left << 17) | ((edges[s.bins] - left) << 4) | prev
    end
    for i = n + 1, out.n do out[i] = nil end
    out.n = n
end
local function advance(s, dt, input)
    -- Vary the blocks at the history cadence, even with no stick input.
    s.acc = s.acc + max(0, dt)
    local sample = s.acc >= every
    if sample then
        s.acc = s.acc % every
        s.pulse = s.pulse % #PULSE + 1
    end
    local bins, previous = s.bins, s.previous
    if not input and not sample and previous[1] == 0 and previous[2] == 0
        and previous[3] == 0 and previous[4] == 0 then return end
    local changed = sample
    for i = 1, 4 do
        local value = input and input[AXES[i]] or 0
        if type(value) ~= "number" or value ~= value then
            value = 0
        elseif value >= 1 then
            value = 1
        elseif value <= -1 then
            value = -1
        end
        if previous[i] ~= value then
            previous[i] = value
            changed = true
        end
    end
    if changed then
        local idle, spec = PULSE[s.pulse], s.spec
        for b = 1, bins do spec[b] = 0 end
        for i = 1, 4 do
            -- Each axis travels from edge to edge of its own quarter.
            local amount = abs(previous[i])
            if amount == 0 and bins == 32 then
                -- At rest the peak is two bins wide on each side. Bin centers
                -- at distances .5 and 1.5 receive 3/4 and 1/4 of the pulse.
                local b = i * 8 - 4
                local inner, outer = idle * .75, idle * .25
                spec[b - 1] = spec[b - 1] + outer
                spec[b] = spec[b] + inner
                spec[b + 1] = spec[b + 1] + inner
                spec[b + 2] = spec[b + 2] + outer
            else
                local peak = (i - .5) * bins / 4 + previous[i] * bins / 8
                -- Blend the narrow idle pulse into the original full-stick peak.
                local level = idle + (1 - idle) * amount
                local width = max(1, bins * (1 / 16 + (.12 - 1 / 16) * amount))
                -- Bin centers are at b - .5. Round the support outward to
                -- include both boundary candidates even on float32 ties.
                local first = max(1, floor(peak - width + .5))
                local last = min(bins, math.ceil(peak + width + .5))
                for b = first, last do
                    local strength = 1 - abs((b - .5) - peak) / width
                    if strength > 0 then spec[b] = spec[b] + level * strength end
                end
            end
        end
        runs(s)
    end
    -- One bounded history commit per advance; live values appear immediately
    -- in the top band while the existing history scrolls at its fixed interval.
    if sample and s.rowCount > 1 then
        local rows, count, fades = s.rowRuns, s.rowCount - 1, s.fade
        local head = s.head % count + 1
        s.head = head
        local out, live = rows[head], s.liveRuns
        for i = 1, live.n do out[i] = live[i] end
        for i = live.n + 1, out.n do out[i] = nil end
        out.n = live.n
        -- Adjust only rows crossing a shade step. Discard dark runs once.
        for i = 1, #fades, 2 do
            local row = rows[(head - fades[i]) % count + 1]
            local step, n = fades[i + 1], 0
            for j = 1, row.n do
                local code = row[j]
                if (code & 15) > step then
                    n = n + 1
                    row[n] = code - step
                end
            end
            for j = n + 1, row.n do row[j] = nil end
            row.n = n
        end
    end
end
local function draw(s, x, y)
    local ink, history, rowY = s.ink, s.rowCount - 1, s.rowY
    local rows, head = s.rowRuns, s.head
    for r = 0, history do -- Band 0 is live; band 1 is the latest saved row.
        if usage and r % 4 == 0 and usage() >= 75 then return end
        local row = r == 0 and s.liveRuns or rows[(head - r) % history + 1]
        -- rowCount never exceeds the pixel height, even at one pixel.
        local top = rowY[r]
        local yy, height = y + top, rowY[r + 1] - top
        if x == 0 then
            for i = 1, row.n do
                local code = row[i]
                fill(code >> 17, yy, (code >> 4) & 8191, height, ink[code & 15])
            end
        else
            for i = 1, row.n do
                local code = row[i]
                fill(x + (code >> 17), yy, (code >> 4) & 8191, height, ink[code & 15])
            end
        end
    end
end
return {step = 10, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = palette}
