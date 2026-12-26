-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- After Dark-style procession of tiny quadcopters, drawn without image assets.
local floor, random = math.floor, math.random
local fill, line, rgb, solid = lcd.drawFilledRectangle, lcd.drawLine, lcd.RGB, SOLID
local function setPalette(s, t)
    if t then
        local c = t.shade
        s.body = c(t.primary, 85, 100)
        s.frame = c(t.primary, 45, 100)
        s.rotor = c(t.accent, 1)
        s.red = c(t.highlight, 65, 100)
        s.green = c(t.highlight, 1)
    else
        s.body = rgb(110, 145, 167)
        s.frame = rgb(62, 82, 100)
        s.rotor = rgb(170, 213, 220)
        s.red = rgb(255, 54, 70)
        s.green = rgb(70, 255, 140)
    end
end
local function init(w, h, trails, theme)
    local scale = w >= 300 and h >= 150 and 2 or 1
    local s = {w = w, h = h, scale = scale, ships = {}, phase = 0}
    setPalette(s, theme)
    for i = 1, 4 do
        s.ships[i] = {
            x = random(0, w - 32 * scale),
            y = random(0, h - 17 * scale),
            v = (22 + random() * 32) * scale * 0.65
        }
    end
    return s
end
local function advance(s, dt, input)
    local cached_ships, cached_h = s.ships, s.h
    local dx, dy = -1, .23
    if input then
        -- Right input replaces the drift. Match full left speed at full right.
        if input.rx > 0 then
            dx = input.rx * (1.75 + .2 * input.lx)
        else
            dx = -1 + .75 * input.rx + .2 * input.lx
        end
        dy = .23 - .8 * input.ry
    end
    s.phase = 1 - s.phase
    local a = s.scale
    local right = s.w - 32 * a
    s.rw = (s.phase == 0 and 11 or 7) * a
    s.d = floor(s.rw / 2)
    for i = 1, #cached_ships do
        local p = cached_ships[i]
        p.x = p.x + p.v * dt * dx
        p.y = p.y + p.v * dt * dy
        if p.y < 0 then
            p.y = 0
        end
        if p.x < 0 or p.x > right or p.y > cached_h - 17 * a then
            p.x = dx > 0 and 0 or right
            p.y = random(0, floor((cached_h - 17 * a) * 0.75))
        end
        p.px, p.py = floor(p.x), floor(p.y)
    end
end
local function draw(s, x, y)
    local cached_ships = s.ships
    local a = s.scale
    local rw, d = s.rw, s.d
    local a3, a6, a7, a8, a12, a13, a17, a24, a25 = 3 * a, 6 * a, 7 * a, 8 * a, 12 * a, 13 * a, 17 * a, 24 * a, 25 * a
    for i = 1, #cached_ships do
        local p = cached_ships[i];
        local px = x + p.px;
        local py = y + p.py
        -- Nine primitives per copter, with shared offsets and no per-motor branches.
        local left, right, top, bottom = px + a6, px + a25, py + a3, py + a13
        line(px + a7, py + 4 * a, px + a24, py + a12, solid, s.frame)
        line(px + a24, py + 4 * a, px + a7, py + a12, solid, s.frame)
        fill(px + a12, py + 5 * a, a8, a7, s.body)
        fill(px + a12, py + 5 * a, a3, a3, s.green)
        fill(px + a17, py + 9 * a, a3, 2 * a, s.red)
        fill(left - d, top, rw, a, s.rotor)
        fill(right - d, top, rw, a, s.rotor)
        fill(left - d, bottom, rw, a, s.rotor)
        fill(right - d, bottom, rw, a, s.rotor)
    end
end
return {step = 15, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = setPalette}
