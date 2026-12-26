-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- EdgeTX 2.12 color LCD; geometry is cached between motion updates.
local min, sin, cos = math.min, math.sin, math.cos
local line, rgb, solid = lcd.drawLine, lcd.RGB, SOLID
-- At .48, .31 and .22 radians per second the rotations complete 48, 31 and 22 turns together.
local rotationPeriod = 200 * math.pi
local function draw(s, x, y)
    local px, py, first, last, shade, ink = s.x, s.y, s.a, s.z, s.shade, s.ink
    if x == 0 and y == 0 then
        for i = 1, #shade do
            local a, b = first[i], last[i]
            line(px[a], py[a], px[b], py[b], solid, ink[shade[i]])
        end
    else
        for i = 1, #shade do
            local a, b = first[i], last[i]
            line(x + px[a], y + py[a], x + px[b], y + py[b], solid, ink[shade[i]])
        end
    end
end
local function setPalette(s, t)
    s.background = t and t.shade(t.base, .08) or nil
    for i = 2, 8 do s.ink[i] = t and (t.ramp(t, i)) or rgb(15 + i * 14, 32 + i * 25, 75 + i * 22) end
end
local function init(w, h, trails, theme)
    local s = {cx = (w - 1) * .5, cy = (h - 1) * .5, r = min(w, h) * .46, t = 0, carry = 0, shade = {}}
    s.x, s.y, s.d = {}, {}, {}
    -- Hypercube edges in painter order, each changing one sign. The
    -- four bits of (vertex - 1) encode the X, Y, Z and Q signs.
    s.a = {
        1, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 5, 5, 5, 6,
        6, 7, 7, 8, 9, 9, 9, 10, 10, 11, 11, 12, 13, 13, 14, 15
    }
    s.z = {
        2, 3, 5, 9, 4, 6, 10, 4, 7, 11, 8, 12, 6, 7, 13, 8,
        14, 8, 15, 16, 10, 11, 13, 12, 14, 12, 15, 16, 14, 15, 16, 16
    }
    s.ink = {}
    setPalette(s, theme)
    return s
end
local function advance(s, dt, input)
    local cached_x, cached_y, cached_d, cached_a, cached_z = s.x, s.y, s.d, s.a, s.z
    if input then dt = dt * (1 + .65 * input.ly) end
    -- Carry float32 addition error forward before wrapping the rotations.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    s.t = t % rotationPeriod
    local a, b, c = s.t * .48, s.t * .31, s.t * .22
    if input then
        a = a + input.rx * 1.2;
        b = b - input.ry * 1.2;
        c = c + input.lx * .8
    end
    local ca, sa, cb, sb, cc, sc = cos(a), sin(a), cos(b), sin(b), cos(c), sin(c)
    local cx, cy, scale = s.cx, s.cy, s.r * .31 * 4.8
    -- The first eight vertices have q = -1, with x alternating -1 and 1.
    -- Rotate two XQ pairs and four YZ pairs. Their opposites follow by symmetry.
    local left, right = sa - ca, sa + ca
    for first = 1, 8, 2 do
        local y = ((first - 1) & 2) == 0 and -1 or 1
        local z = first <= 4 and -1 or 1
        local rotatedY, rotatedZ = y * cb - z * sb, y * sb + z * cb
        for i = first, first + 1 do
            local x, q
            if i == first then x, q = left, -right else x, q = right, left end
            local px, pz = x * cc - rotatedZ * sc, x * sc + rotatedZ * cc
            local f = 3.8 / (3.8 + q);
            local depth = pz * f
            local g = scale * f / (4.8 + depth)
            cached_x[i], cached_y[i], cached_d[i] = (cx + px * g + .5) // 1, (cy + rotatedY * g + .5) // 1, depth + q * .3
            f = 3.8 / (3.8 - q);
            depth = -pz * f
            g = scale * f / (4.8 + depth)
            local j = 17 - i
            cached_x[j], cached_y[j], cached_d[j] = (cx - px * g + .5) // 1, (cy - rotatedY * g + .5) // 1, depth - q * .3
        end
    end
    -- All four edges at a vertex use its single projected position.
    local shade = s.shade
    -- Rotations preserve length 2, so |z| <= sqrt(4 - q*q) <= 2 - q*q/4.
    -- With this projection each cached depth is in (-2.84, 2.1), giving shades 2..8.
    for i = 1, 32 do
        local a, b = cached_a[i], cached_z[i];
        shade[i] = (5 - (cached_d[a] + cached_d[b]) * .7) // 1
    end
end
return {step = 10, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = setPalette}
