-- Triad wireframe with depth-shaded edges.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local floor, min, sin, cos, pi = math.floor, math.min, math.sin, math.cos, math.pi
local rgb, line = lcd.RGB, lcd.drawLine
local solid = SOLID

local tau = 2 * pi

-- All three prisms use the same six local vertices, in the same order.
local function buildMesh()
    return {
        v = {
            3.3677786976552219e-17, .55, -.12,
            -.47631397208144138, -.275, -.12,
            .47631397208144116, -.275, -.12,
            3.3677786976552219e-17, .55, .12,
            -.47631397208144138, -.275, .12,
            .47631397208144116, -.275, .12
        },
        -- Each edge joins a[i] to b[i]. Every third edge joins the faces.
        a = {
            1, 4, 1, 2, 5, 2, 3, 6, 3,
            7, 10, 7, 8, 11, 8, 9, 12, 9,
            13, 16, 13, 14, 17, 14, 15, 18, 15
        },
        b = {
            2, 5, 4, 3, 6, 5, 1, 4, 6,
            8, 11, 10, 9, 12, 11, 7, 10, 12,
            14, 17, 16, 15, 18, 17, 13, 16, 18
        },
        offset = {
            0, 0, 4, 0, 0, 4, 0, 0, 4,
            0, 0, 4, 0, 0, 4, 0, 0, 4,
            0, 0, 4, 0, 0, 4, 0, 0, 4
        },
        radius = 1.53,
        centers = {0, 0.63, -0.55000000000000004, -0.32000000000000001, 0.55000000000000004, -0.32000000000000001}
    }
end

local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end

local function palette(s, t)
    local base, accent = 0xFFD24A, 0xFFF1A0
    if t then base, accent = t.primary, t.accent end
    s.background = t and t.shade(t.base, .065) or nil
    for i = 2, 4 do
        local q = 300 + 175 * i
        s.ink[i] = shade(base, q, 1000)
        s.ink[i + 4] = shade(accent, q, 1000)
    end
end

local function init(w, h, _, theme)
    local m = buildMesh()
    local s = {mesh = m, cx = (w - 1) * .5, cy = (h - 1) * .5,
        scale = min((w - 4) * .52, (h - 4) * .51), t = 0, timeCarry = 0, spinTime = 0, spinCarry = 0,
        x = {}, y = {}, z = {}, ink = {}, edgeInk = {}}
    for i = 1, #m.a do s.edgeInk[i] = 2 end
    for i = 1, 18 do
        s.x[i], s.y[i], s.z[i] = 0, 0, 0
    end
    palette(s, theme)
    return s
end

-- Carry the float32 addition error forward before wrapping each clock.
local function advanceClock(t, dt, carry, period)
    local delta = dt + carry
    local total = t + delta
    return total % period, delta - (total - t)
end

local function advance(s, dt, input)
    -- Yaw and pitch complete 282 and 186 cycles in 600 * tau seconds.
    -- Spin and expansion share an independent eight-second cycle.
    s.t, s.timeCarry = advanceClock(s.t, dt, s.timeCarry, tau * 600)
    s.spinTime, s.spinCarry = advanceClock(s.spinTime, dt, s.spinCarry, 8)
    local t = s.t
    local m = s.mesh
    local yaw, pitch, roll = .25 * sin(t * .47), .14 * sin(t * .31), 0
    local scale = s.scale / m.radius
    if input then
        yaw = yaw + input.rx * .8
        pitch = pitch + input.ry * .6
        roll = roll + input.lx * .6
        -- Fit the bounding sphere for unrestricted interactive rotations.
        scale = min(scale, min(s.cx, s.cy) * .96 / m.radius)
    end
    local ca, sa, cb, sb, cc, sc = cos(yaw), sin(yaw), cos(pitch), sin(pitch), cos(roll), sin(roll)
    local perspective = scale * 4
    local v, radius = m.v, m.radius
    local px, py, pz = s.x, s.y, s.z
    local cx, cy = s.cx, s.cy

    local motion = .5 - .5 * cos(s.spinTime * tau / 8)
    local spin = motion * pi
    local cs, ss = cos(spin), sin(spin)
    local groupScale, centers = 1 + .34 * motion, m.centers
    -- Spin the local vertex once, then translate and project each copy.
    for i = 1, #v, 3 do
        local vx, vy, vz = v[i], v[i + 1], v[i + 2]
        local sx, sz = vx * cs + vz * ss, vz * cs - vx * ss
        local k = (i + 2) // 3
        for center = 1, 5, 2 do
            local x = sx + centers[center] * groupScale
            local y = vy + centers[center + 1] * groupScale
            local z = sz * ca - x * sa
            x = x * ca + sz * sa
            y, z = y * cb - z * sb, y * sb + z * cb
            x, y = x * cc - y * sc, y * cc + x * sc
            local depth = z / radius
            local f = perspective / (4 + depth)
            px[k] = floor(cx + x * f + .5)
            py[k] = floor(cy - y * f + .5)
            pz[k] = depth
            k = k + 6
        end
    end

    local ea, eb, offsets, inks = m.a, m.b, m.offset, s.edgeInk
    -- At full expansion the vertex radius is below .564 + 1.34 * .637.
    -- Dividing by 1.53 keeps depth below .927, so z stays above 2.
    for i = 1, #ea do
        local z = 3 - (pz[ea[i]] + pz[eb[i]]) * .8 + .5
        inks[i] = offsets[i] + (z >= 4 and 4 or z // 1)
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

return {step = 12, init = init, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
