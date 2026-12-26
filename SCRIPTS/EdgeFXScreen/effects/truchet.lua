-- Truchet tiling: each square has two quarter-circle paths joining edge midpoints.
-- Three straight segments per arc are a deliberately faceted native-line rendering.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos, pi = math.floor, math.min, math.sin, math.cos, math.pi
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local function round(x)
    return floor(x + .5)
end

local function shade(p, q)
    return rgb(round(floor(p / 65536) * q), round((floor(p / 256) % 256) * q), round((p % 256) * q))
end

local function palette(s, t)
    local b, a = 0x806EF2, 0x56DFD7
    if t then
        b, a = t.primary, t.accent
    end
    s.background = t and shade(t.base, .035) or BLACK
    -- Three consecutive lines per arc, with two arcs per tile.
    local p, q = shade(b, 1), shade(a, 1)
    s.ink[1], s.ink[2], s.ink[3] = p, p, p
    s.ink[4], s.ink[5], s.ink[0] = q, q, q
end

local function init(w, h, _, theme)
    local s = {t = 0, carry = 0, ink = {}, x = {}, y = {}}
    palette(s, theme)
    -- Choose a rectangular grid with at most nine square tiles. Maximize
    -- viewport coverage; prefer more tiles when coverage is comparable.
    local score = -1
    for cols = 1, 9 do
        for rows = 1, floor(9 / cols) do
            local d = 2 * floor(min((w - 1) / cols, (h - 1) / rows) * .5)
            local q = d * d * cols * rows / (w * h) + .008 * cols * rows
            if d >= 4 and q > score then
                s.cols, s.rows, s.tile, score = cols, rows, d, q
            end
        end
    end
    s.left = round((w - 1) * .5 - s.tile * s.cols * .5)
    s.top = round((h - 1) * .5 - s.tile * s.rows * .5)
    -- Flipping a tile exchanges the heights of the two arcs. The horizontal
    -- positions and the two sets of heights are fixed at this viewport size.
    local u, v = {}, {}
    local d, k = s.tile, 1
    for i = 0, 3 do
        u[i], v[i] = round(cos(i * pi / 6) * d * .5), round(sin(i * pi / 6) * d * .5)
    end
    for j = 0, s.cols * s.rows - 1 do
        local x = s.left + (j % s.cols) * d
        local y = s.top + (j // s.cols) * d
        for i = 0, 3 do
            s.x[k], s.y[k] = x + u[i], y + v[i]
            s.x[k + 4], s.y[k + 4] = x + d - u[i], y + d - v[i]
            k = k + 1
        end
        k = k + 4
    end
    s.start = {}
    for i = 1, s.cols * s.rows * 6 do
        local arc = (i - 1) // 3
        s.start[i] = i + arc
    end
    return s
end

local function advance(s, dt, input)
    -- 80 seconds comprise 17 repeats of the eight tile patterns.
    local delta = dt + s.carry
    local total = s.t + delta
    s.carry = delta - (total - s.t)
    s.t = total % 80
    local p = floor(s.t * 1.7 + (input and (input.rx * 8 + input.ry * 4 + input.lx * 3) or 0)) % 8
    local old = s.phase
    if p == old then return end
    s.phase = p
    local py = s.y
    for j = 0, s.cols * s.rows - 1 do
        local wasTop = not old or (old - j) % 8 < 4
        if wasTop ~= ((p - j) % 8 < 4) then
            for k = j * 8 + 1, j * 8 + 4 do
                py[k], py[k + 4] = py[k + 4], py[k]
            end
        end
    end
end

-- Each three-line arc uses four points. Budget checks can split an arc.
local function draw(s, x, y)
    local px, py, starts, c = s.x, s.y, s.start, s.ink
    local n = #starts
    if x == 0 and y == 0 then
        for first = 1, n, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(n, first + 15) do
                local k = starts[i]
                line(px[k], py[k], px[k + 1], py[k + 1], solid, c[i % 6])
            end
        end
    else
        for first = 1, n, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(n, first + 15) do
                local k = starts[i]
                line(x + px[k], y + py[k], x + px[k + 1], y + py[k + 1], solid, c[i % 6])
            end
        end
    end
end

return {step = 20, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
