-- Saturn wireframe with depth-shaded edges.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos, pi = math.floor, math.min, math.sin, math.cos, math.pi
local abs, sqrt = math.abs, math.sqrt
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local tau = 2 * pi

-- Offline mesh. Planet vertices store x, y, z. Each edge joins a[i] to b[i].
local function buildMesh()
    return {
        v = {
            0, 1, 0,
            0, -1, 0,
            0.70710678118654746, 0.70710678118654757, 0,
            0.61237243569579447, 0.70710678118654757, 0.35355339059327368,
            0.35355339059327379, 0.70710678118654757, 0.61237243569579447,
            4.3297802811774658e-17, 0.70710678118654757, 0.70710678118654746,
            -0.35355339059327356, 0.70710678118654757, 0.61237243569579447,
            -0.61237243569579447, 0.70710678118654757, 0.35355339059327368,
            -0.70710678118654746, 0.70710678118654757, 8.6595605623549316e-17,
            -0.61237243569579458, 0.70710678118654757, -0.35355339059327351,
            -0.35355339059327406, 0.70710678118654757, -0.61237243569579425,
            -1.2989340843532398e-16, 0.70710678118654757, -0.70710678118654746,
            0.35355339059327379, 0.70710678118654757, -0.61237243569579447,
            0.61237243569579425, 0.70710678118654757, -0.35355339059327406,
            1, 6.123233995736766e-17, 0,
            0.86602540378443871, 6.123233995736766e-17, 0.49999999999999994,
            0.50000000000000011, 6.123233995736766e-17, 0.8660254037844386,
            6.123233995736766e-17, 6.123233995736766e-17, 1,
            -0.49999999999999978, 6.123233995736766e-17, 0.86602540378443871,
            -0.86602540378443871, 6.123233995736766e-17, 0.49999999999999994,
            -1, 6.123233995736766e-17, 1.2246467991473532e-16,
            -0.86602540378443882, 6.123233995736766e-17, -0.49999999999999972,
            -0.50000000000000044, 6.123233995736766e-17, -0.86602540378443837,
            -1.8369701987210297e-16, 6.123233995736766e-17, -1,
            0.50000000000000011, 6.123233995736766e-17, -0.8660254037844386,
            0.86602540378443837, 6.123233995736766e-17, -0.50000000000000044,
            0.70710678118654757, -0.70710678118654746, 0,
            0.61237243569579458, -0.70710678118654746, 0.35355339059327373,
            0.35355339059327384, -0.70710678118654746, 0.61237243569579458,
            4.329780281177467e-17, -0.70710678118654746, 0.70710678118654757,
            -0.35355339059327362, -0.70710678118654746, 0.61237243569579458,
            -0.61237243569579458, -0.70710678118654746, 0.35355339059327373,
            -0.70710678118654757, -0.70710678118654746, 8.6595605623549341e-17,
            -0.61237243569579469, -0.70710678118654746, -0.35355339059327356,
            -0.35355339059327412, -0.70710678118654746, -0.61237243569579436,
            -1.2989340843532401e-16, -0.70710678118654746, -0.70710678118654757,
            0.35355339059327384, -0.70710678118654746, -0.61237243569579458,
            0.61237243569579436, -0.70710678118654746, -0.35355339059327412
        },
        -- Both rings lie in the XZ plane. Store only x and z.
        ring = {
            1.3400000000000001, 0,
            1.2744157318355058, 0.41408277246242953,
            1.0840827724624296, 0.78763223807191407,
            0.78763223807191407, 1.0840827724624296,
            0.41408277246242958, 1.2744157318355058,
            8.2051335542872668e-17, 1.3400000000000001,
            -0.41408277246242947, 1.274415731835506,
            -0.78763223807191385, 1.0840827724624296,
            -1.0840827724624296, 0.78763223807191418,
            -1.2744157318355058, 0.41408277246242969,
            -1.3400000000000001, 1.6410267108574534e-16,
            -1.274415731835506, -0.41408277246242886,
            -1.0840827724624298, -0.78763223807191385,
            -0.78763223807191418, -1.0840827724624296,
            -0.41408277246242975, -1.2744157318355058,
            -2.4615400662861802e-16, -1.3400000000000001,
            0.4140827724624293, -1.274415731835506,
            0.78763223807191374, -1.0840827724624298,
            1.0840827724624296, -0.7876322380719144,
            1.2744157318355058, -0.41408277246242986,
            1.72, 0,
            1.6358172080276641, 0.53150923032490949,
            1.3915092303249097, 1.0109906339430539,
            1.0109906339430539, 1.3915092303249097,
            0.5315092303249096, 1.6358172080276641,
            1.0531962472667238e-16, 1.72,
            -0.53150923032490938, 1.6358172080276643,
            -1.0109906339430537, 1.3915092303249097,
            -1.3915092303249095, 1.0109906339430539,
            -1.6358172080276641, 0.53150923032490971,
            -1.72, 2.1063924945334475e-16,
            -1.6358172080276645, -0.5315092303249086,
            -1.3915092303249097, -1.0109906339430537,
            -1.0109906339430539, -1.3915092303249095,
            -0.53150923032490982, -1.6358172080276641,
            -3.1595887418001712e-16, -1.72,
            0.53150923032490927, -1.6358172080276643,
            1.0109906339430534, -1.3915092303249097,
            1.3915092303249095, -1.0109906339430541,
            1.6358172080276641, -0.53150923032490993
        },
        a = {
            3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
            13, 14, 1, 1, 1, 1, 1, 1, 15, 16,
            17, 18, 19, 20, 21, 22, 23, 24, 25, 26,
            3, 5, 7, 9, 11, 13, 27, 28, 29, 30,
            31, 32, 33, 34, 35, 36, 37, 38, 15, 17,
            19, 21, 23, 25, 27, 29, 31, 33, 35, 37,
            39, 40, 41, 42, 43, 44, 45, 46, 47, 48,
            49, 50, 51, 52, 53, 54, 55, 56, 57, 58,
            59, 60, 61, 62, 63, 64, 65, 66, 67, 68,
            69, 70, 71, 72, 73, 74, 75, 76, 77, 78
        },
        b = {
            4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
            14, 3, 3, 5, 7, 9, 11, 13, 16, 17,
            18, 19, 20, 21, 22, 23, 24, 25, 26, 15,
            15, 17, 19, 21, 23, 25, 28, 29, 30, 31,
            32, 33, 34, 35, 36, 37, 38, 27, 27, 29,
            31, 33, 35, 37, 2, 2, 2, 2, 2, 2,
            40, 41, 42, 43, 44, 45, 46, 47, 48, 49,
            50, 51, 52, 53, 54, 55, 56, 57, 58, 39,
            60, 61, 62, 63, 64, 65, 66, 67, 68, 69,
            70, 71, 72, 73, 74, 75, 76, 77, 78, 59
        },
        radius = 1.7200000000000002
    }
end

local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end

local function palette(s, t)
    local base, accent = 0x9DAFCF, 0x6CE7E0
    if t then base, accent = t.primary, t.accent end
    s.background = t and t.shade(t.base, .065) or nil
    for i = 1, 4 do
        local q = 300 + 175 * i
        s.ink[i] = shade(base, q, 1000)
        s.ink[i + 4] = shade(accent, q, 1000)
    end
    s.ink[9] = s.ink[8]
end

local function init(w, h, _, theme)
    local m = buildMesh()
    -- Screen projects every vertex and edge at dt = 0 before the first paint.
    local s = {mesh = m, cx = (w - 1) * .5, cy = (h - 1) * .5,
        scale = min(w * .46, h * .60), t = 0, timeCarry = 0,
        qw = 1, qx = 0, qy = 0, qz = 0,
        x = {}, y = {}, z = {}, ink = {}, edgeInk = {}}
    palette(s, theme)
    return s
end

-- Rotate about screen axes even after crossing a pole. The near side
-- is at negative Z. Full deflection adds 90 degrees per scene second.
local function steer(s, dt, input)
    local a, b, c = input.ry, -input.rx, -input.lx
    local speed = sqrt(a * a + b * b + c * c)
    if speed == 0 then return end
    local half = speed * dt * (pi / 4)
    local k, d = sin(half) / speed, cos(half)
    a, b, c = a * k, b * k, c * k

    -- Pre-multiply the retained unit quaternion and bound Lua32 drift.
    local w, x, y, z = s.qw, s.qx, s.qy, s.qz
    w, x, y, z = d*w - a*x - b*y - c*z,
        d*x + a*w + b*z - c*y,
        d*y - a*z + b*w + c*x,
        d*z + a*y - b*x + c*w
    local inv = 1 / sqrt(w*w + x*x + y*y + z*z)
    s.qw, s.qx, s.qy, s.qz = w * inv, x * inv, y * inv, z * inv
end

-- Rotate a column of the idle matrix by the retained quaternion.
local function rotate(s, x, y, z)
    local w, a, b, c = s.qw, s.qx, s.qy, s.qz
    local tx, ty, tz = 2 * (b*z - c*y), 2 * (c*x - a*z), 2 * (a*y - b*x)
    return x + w*tx + b*tz - c*ty,
        y + w*ty + c*tx - a*tz,
        z + w*tz + a*ty - b*tx
end

local function advance(s, dt, input)
    -- Carry float32 addition error before wrapping at a joint yaw/pitch cycle.
    local delta = dt + s.timeCarry
    local elapsed = s.t + delta
    s.timeCarry = delta - (elapsed - s.t)
    local t = elapsed % (tau * 600)
    s.t = t
    local m = s.mesh
    local yaw, pitch, roll = t * .24, .55 + .10 * sin(t * .25), -.32
    if input and dt > 0 then steer(s, dt, input) end
    local ca, sa, cb, sb, cc, sc = cos(yaw), sin(yaw), cos(pitch), sin(pitch), cos(roll), sin(roll)
    local scale = s.scale
    local v, radius = m.v, m.radius
    local px, py, pz = s.x, s.y, s.z
    local cx, cy = s.cx, s.cy

    -- The planet and rings share a single rotation matrix per update.
    local m11 = ca * cc - sa * sb * sc
    local m12 = -cb * sc
    local m13 = sa * cc + ca * sb * sc
    local m21 = ca * sc + sa * sb * cc
    local m22 = cb * cc
    local m23 = sa * sc - ca * sb * cc
    local m31, m32, m33 = -sa * cb, sb, ca * cb
    if s.qx ~= 0 or s.qy ~= 0 or s.qz ~= 0 then
        m11, m21, m31 = rotate(s, m11, m21, m31)
        m12, m22, m32 = rotate(s, m12, m22, m32)
        m13, m23, m33 = rotate(s, m13, m23, m33)

        -- Column two is the ring normal. Fit max |y / (1 + z/4)| on
        -- its unit circle, including after the sticks return to center.
        local height = (sqrt((15/16) * m12 * m12 + m32 * m32) + abs(m22 * m32) / 4)
            / ((15 + m32 * m32) / 16)
        if scale * height > cy then scale = cy / height end
    end
    local perspective = scale / radius * 4
    local k = 0
    for i = 1, #v, 3 do
        local x, y, z = v[i], v[i + 1], v[i + 2]
        local xx = x * m11 + y * m12 + z * m13
        local yy = x * m21 + y * m22 + z * m23
        local depth = (x * m31 + y * m32 + z * m33) / radius
        local f = perspective / (4 + depth)
        k = k + 1
        px[k] = (cx + xx * f + .5) // 1
        py[k] = (cy - yy * f + .5) // 1
        pz[k] = depth
    end

    local ring = m.ring
    for i = 1, #ring, 2 do
        local x, z = ring[i], ring[i + 1]
        local depth = (x * m31 + z * m33) / radius
        local f = perspective / (4 + depth)
        k = k + 1
        px[k] = (cx + (x * m11 + z * m13) * f + .5) // 1
        py[k] = (cy - (x * m21 + z * m23) * f + .5) // 1
        pz[k] = depth
    end

    local ea, eb, inks = m.a, m.b, s.edgeInk
    -- Planet vertices have unit radius, then divide by 1.72. Their
    -- rounded levels fit 2..4. Ring depths span -1..1, so the fifth
    -- level repeats the brightest ring ink at the near edge.
    for i = 1, 60 do
        inks[i] = (3 - (pz[ea[i]] + pz[eb[i]]) * .8 + .5) // 1
    end
    for i = 61, #ea do
        inks[i] = 4 + (3 - (pz[ea[i]] + pz[eb[i]]) * .8 + .5) // 1
    end
end

local function draw(s, x, y)
    local ea, eb = s.mesh.a, s.mesh.b
    local px, py, ink, levels = s.x, s.y, s.ink, s.edgeInk
    if x == 0 and y == 0 then
        for first = 1, #ea, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(#ea, first + 15) do
                local a, b = ea[i], eb[i]
                line(px[a], py[a], px[b], py[b], solid, ink[levels[i]])
            end
        end
    else
        for first = 1, #ea, 16 do
            if usage and usage() >= 75 then return end
            for i = first, min(#ea, first + 15) do
                local a, b = ea[i], eb[i]
                line(x + px[a], y + py[a], x + px[b], y + py[b], solid, ink[levels[i]])
            end
        end
    end
end

return {step = 20, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
