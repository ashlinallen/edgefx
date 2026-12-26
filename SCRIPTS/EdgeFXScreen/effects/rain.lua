-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- Matrix-inspired digital rain, using a small ASCII glyph atlas (no assets).
local floor, min, max, random = math.floor, math.min, math.max, math.random
local text, rgb = lcd.drawText, lcd.RGB
local font = SMLSIZE or 0
local glyphs = {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F", "+", "*", "/", "|", "X", "Z"}
local shades = {100, 78, 58, 39, 22}
local function setPalette(s, t)
    s.background = t and t.shade(t.base, .06) or nil
    if t then
        for j = 1, 5 do
            s.colors[j] = t.shade(t.primary, shades[j], 100) + font
            s.colors[j + 5] = t.shade(t.accent, shades[j], 100) + font
        end
    else
        -- Independent mode retains the classic green Matrix look.
        for j = 1, 5 do
            local c = j == 1 and rgb(165, 255, 185) or rgb(0, 30 + (7 - j) * 30, 8 + (7 - j) * 5)
            s.colors[j] = c + font;
            s.colors[j + 5] = c + font
        end
    end
end
local function measure()
    if not lcd.sizeText then return end
    local gw, gh = 1, 1
    for i = 1, #glyphs do
        local a, b = lcd.sizeText(glyphs[i], font)
        if not (a >= 1 and a <= 64 and b >= 1 and b <= 64 and a % 1 == 0 and b % 1 == 0) then return end
        gw = max(gw, a);
        gh = max(gh, b)
    end
    return gw, gh
end
local function init(w, h, _, theme)
    -- Probe the whole atlas once. Leave room for a small-font glyph when
    -- the radio cannot report its metrics, including a failed partial probe.
    local ok, gw, gh = pcall(measure)
    if not ok or not gw then gw, gh = 16, 20 end
    local cw, ch = max(20, gw + 4), max(18, gh + 2)
    local cols = w >= gw and min(32, max(1, floor((w - gw) / cw) + 1)) or 0
    local rows = h >= gh and floor((h - gh) / ch) + 1 or 0
    local s = {cols = {}, windWeights = {}, rows = rows, ch = ch, colors = {}}
    setPalette(s, theme)
    if rows == 0 then return s end
    for i = 1, cols do
        local px = cols == 1 and floor((w - gw) / 2) or floor((i - 1) * (w - gw) / (cols - 1))
        local c = {head = random(-rows, rows), speed = 3 + random() * 5, px = px, ink = (i % 2) * 5}
        c.row = floor(c.head) -- Glyph 1 is the head; glyph j is on row c.row - j + 1.
        c.first, c.last = max(1, c.row - rows + 2), min(5, c.row + 1)
        -- Keep the five glyphs directly in the array part of the column.
        for j = 1, 5 do c[j] = glyphs[random(#glyphs)] end
        s.windWeights[i] = 2 * i / (cols + 1) - 1
        s.cols[i] = c
    end
    return s
end
local function advance(s, dt, input)
    local cached_cols, cached_rows, weights = s.cols, s.rows, s.windWeights
    local wind = input and (input.rx + .3 * input.lx) * .25 or 0
    local gain = input and (1 + .45 * input.ry) or 1
    local limit = cached_rows + 5
    for i = 1, #cached_cols do
        local c = cached_cols[i]
        local old = c.row
        local head = c.head + c.speed * dt * gain * (1 + wind * weights[i])
        if head >= limit then
            head = -random(1, 5)
            c.speed = 3 + random() * 5
        end
        c.head = head
        local row = floor(head)
        if row ~= old then
            c.row = row
            c.first, c.last = max(1, row - cached_rows + 2), min(5, row + 1)
            -- Keep surviving glyphs on their rows. A restart above the screen
            -- still seeds just one new head, even though the row decreases.
            local shift = row - old
            if shift <= 1 then
                c[5], c[4], c[3], c[2] = c[4], c[3], c[2], c[1]
                c[1] = glyphs[random(#glyphs)]
            else
                shift = min(5, shift)
                for j = 5, shift + 1, -1 do c[j] = c[j - shift] end
                for j = shift, 1, -1 do c[j] = glyphs[random(#glyphs)] end
            end
        end
    end
end
local function draw(s, x, y)
    local cached_cols, cached_ch = s.cols, s.ch
    local colors = s.colors
    for i = 1, #cached_cols do
        local c = cached_cols[i];
        local last, first = c.last, c.first
        if last >= first then
            local px = x + c.px
            local py = y + (c.row - last + 1) * cached_ch
            local ink = c.ink
            for j = last, first, -1 do
                text(px, py, c[j], colors[ink + j])
                py = py + cached_ch
            end
        end
    end
end
return {step = 15, init = init, advance = advance, draw = draw, setPalette = setPalette, initSetsPalette = true}
