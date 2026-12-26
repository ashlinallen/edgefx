-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- Perspective starfield; integer pixel coordinates are cached on motion ticks.
local min, random = math.min, math.random
local line, point, rgb = lcd.drawLine, lcd.drawPoint, lcd.RGB
local solid = SOLID
local function respawn(s, i)
    s.x[i] = (random() * 2 - 1) * s.cx * 1.15
    s.y[i] = (random() * 2 - 1) * s.cy * 1.15
    s.z[i] = 1
    s.ink[i] = nil
end
local function setPalette(s, t)
    for i = 1, 8 do
        local v = 35 + i * 27
        s.colors[i] = t and t.ramp(t, i) or rgb(v, v, min(255, v + 15))
    end
end
local function init(w, h, trails, theme)
    -- Keep world positions and projected endpoints in dense arrays by star.
    local s = {w = w, h = h, cx = (w - 1) * 0.5, cy = (h - 1) * 0.5, colors = {},
        x = {}, y = {}, z = {}, x1 = {}, y1 = {}, x2 = {}, y2 = {}, ink = {}}
    setPalette(s, theme)
    -- Pick visible screen positions first, then undo the perspective projection.
    -- Half a pixel of margin keeps rounding at either edge inside the viewport.
    for i = 1, 40 do
        local x = random() * (w - 1) + 0.5
        local y = random() * (h - 1) + 0.5
        local z = 0.2 + random() * 0.8
        s.x[i], s.y[i], s.z[i] = (x - s.cx) * z, (y - s.cy) * z, z
    end
    return s
end
local function advance(s, dt, input)
    local cx, cy, X, Y, Z = s.cx, s.cy, s.x, s.y, s.z
    local x1, y1, x2, y2, ink = s.x1, s.y1, s.x2, s.y2, s.ink
    local w, h, dz = s.w, s.h, dt * .30
    local sx, sy = 0, 0
    if input then
        -- Screen already applies left-stick speed to dt.
        sx, sy = dt * input.rx * cx * .45, dt * input.ry * cy * .45
    end
    for i = 1, #Z do
        local z = Z[i] - dz
        if z < 0.09 then
            respawn(s, i)
        else
            local px, py = X[i] - sx, Y[i] + sy
            local iz = 1 / z
            local x = (cx + px * iz) // 1
            local y = (cy + py * iz) // 1
            if x < 0 or x >= w or y < 0 or y >= h then
                respawn(s, i)
            else
                X[i], Y[i], Z[i] = px, py, z
                local tailz = iz / (1 + 0.055 * iz)
                local u, v = (cx + px * tailz) // 1, (cy + py * tailz) // 1
                -- A missing tail marks a point. A missing ink marks a recycled star.
                if u == x and v == y then u = nil end
                x1[i], y1[i], x2[i], y2[i] = u, v, x, y
                ink[i] = 1 + (1 - z) * 8 // 1
            end
        end
    end
end
local function draw(s, x, y)
    local x1, y1, x2, y2, ink, colors = s.x1, s.y1, s.x2, s.y2, s.ink, s.colors
    if x == 0 and y == 0 then
        for i = 1, #s.z do
            local k = ink[i]
            if k then
                if not x1[i] then
                    point(x2[i], y2[i], colors[k])
                else
                    line(x1[i], y1[i], x2[i], y2[i], solid, colors[k])
                end
            end
        end
        return
    end
    for i = 1, #s.z do
        local k = ink[i]
        if k then
            if not x1[i] then
                point(x + x2[i], y + y2[i], colors[k])
            else
                line(x + x1[i], y + y1[i], x + x2[i], y + y2[i], solid, colors[k])
            end
        end
    end
end
return {step = 10, init = init, advance = advance, draw = draw, setPalette = setPalette, initSetsPalette = true}
