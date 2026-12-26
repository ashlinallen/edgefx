-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
-- EdgeTX 2.12 color LCD; geometry is cached between motion updates.
local floor, min, max, sin, cos, sqrt, abs, random = math.floor, math.min, math.max, math.sin, math.cos, math.sqrt, math.abs, math.random
local tau = 2 * math.pi
local atan, byte, char = math.atan, string.byte, string.char
-- 64 orientations; each cached glyph is only 28 offset bytes.
local headings = 64
local line, rgb, solid = lcd.drawLine, lcd.RGB, SOLID
-- Keep each pose as a center, a reference to its cached glyph and an
-- ink index. Translate the seven segments at draw time, including offsets.
local function draw(s, x, y)
    local poses, ink = s.poses, s.ink
    for i = 1, #poses, 4 do
        local ox, oy = x + poses[i], y + poses[i + 1]
        local k = ink[poses[i + 3]]
        local p1, p2, p3, p4, p5, p6, p7, p8, p9, p10, p11, p12, p13, p14,
            p15, p16, p17, p18, p19, p20, p21, p22, p23, p24, p25, p26, p27, p28 = byte(poses[i + 2], 1, 28)
        line(ox + p1, oy + p2, ox + p3, oy + p4, solid, k)
        line(ox + p5, oy + p6, ox + p7, oy + p8, solid, k)
        line(ox + p9, oy + p10, ox + p11, oy + p12, solid, k)
        line(ox + p13, oy + p14, ox + p15, oy + p16, solid, k)
        line(ox + p17, oy + p18, ox + p19, oy + p20, solid, k)
        line(ox + p21, oy + p22, ox + p23, oy + p24, solid, k)
        line(ox + p25, oy + p26, ox + p27, oy + p28, solid, k)
    end
end
local N = 12
local firstLeft = N // 2 + 1
local function setPalette(s, t)
    for i = 1, 8 do s.ink[i] = t and (t.ramp(t, i)) or rgb(20 + i * 17, 65 + i * 23, 95 + i * 18) end
end
local function init(w, h, _, theme)
    local s = {w = w, h = h, cx = (w - 1) * .5, cy = (h - 1) * .5,
        r = min(w, h) * .46, t = 0, carry = 0, poses = {}}
    s.x = {};
    s.y = {};
    s.vx = {};
    s.vy = {};
    s.ink = {};
    s.phase = {};
    s.cohx = {};
    s.cohy = {};
    s.alx = {};
    s.aly = {};
    s.sepx = {};
    s.sepy = {};
    s.neighbors = {}
    for i = 1, N do
        local a = random() * tau;
        s.x[i] = w * (.2 + random() * .6);
        s.y[i] = h * (.2 + random() * .6);
        s.vx[i] = cos(a) * .2;
        s.vy[i] = sin(a) * .2;
        s.phase[i] = random() * tau;
        s.cohx[i] = 0;
        s.cohy[i] = 0;
        s.alx[i] = 0;
        s.aly[i] = 0;
        s.sepx[i] = 0;
        s.sepy[i] = 0;
        s.neighbors[i] = 0
    end
    -- Allocate only encountered headings; motion and neighborhood calculations remain exact.
    s.glyphs = {}
    setPalette(s, theme)
    return s
end
local function collapsed(x, y, dx, dy)
    return floor(x - dx + .5) == floor(x + dx + .5) and floor(y - dy + .5) == floor(y + dy + .5)
end
-- Signed offsets are biased by 128; supported color LCD dimensions fit in one byte.
local function makeGlyph(h, arm, rotor, cam0, cam1)
    local ux, uy = cos(h * tau / headings), sin(h * tau / headings)
    local sx, sy = -uy, ux;
    local rsx, rsy = sx * rotor, sy * rotor
    local d1x, d1y = (ux + sx) * .70710678, (uy + sy) * .70710678
    local d2x, d2y = (ux - sx) * .70710678, (uy - sy) * .70710678
    local rdx, rdy = d2x * rotor, d2y * rotor
    local x1, y1 = d1x * arm, d1y * arm;
    local x2, y2 = -x1, -y1
    local x3, y3 = d2x * arm, d2y * arm;
    local x4, y4 = -x3, -y3
    -- Only short rotors can round to one point on both axes. Extend the
    -- affected pair along its original direction when caching this heading.
    if rotor < .71 then
        if collapsed(x1, y1, rsx, rsy) then rsx, rsy = rsx * 2, rsy * 2 end
        if collapsed(x3, y3, rdy, -rdx) then rdx, rdy = rdx * 2, rdy * 2 end
    end
    return char(
        floor(x1 + .5) + 128, floor(y1 + .5) + 128, floor(x2 + .5) + 128, floor(y2 + .5) + 128,
        floor(x3 + .5) + 128, floor(y3 + .5) + 128, floor(x4 + .5) + 128, floor(y4 + .5) + 128,
        floor(x1 - rsx + .5) + 128, floor(y1 - rsy + .5) + 128, floor(x1 + rsx + .5) + 128, floor(y1 + rsy + .5) + 128,
        floor(x2 - rsx + .5) + 128, floor(y2 - rsy + .5) + 128, floor(x2 + rsx + .5) + 128, floor(y2 + rsy + .5) + 128,
        floor(x3 - rdy + .5) + 128, floor(y3 + rdx + .5) + 128, floor(x3 + rdy + .5) + 128, floor(y3 - rdx + .5) + 128,
        floor(x4 - rdy + .5) + 128, floor(y4 + rdx + .5) + 128, floor(x4 + rdy + .5) + 128, floor(y4 - rdx + .5) + 128,
        floor(ux * cam0 + .5) + 128, floor(uy * cam0 + .5) + 128, floor(ux * cam1 + .5) + 128, floor(uy * cam1 + .5) + 128
    )
end
local function steering(s, a, b, invr)
    a, b = max(-1, min(1, a)), max(-1, min(1, b))
    local strength = min(1, (abs(a) + abs(b)) * 1.4)
    return s.cx + a * s.w * .40, s.cy - b * s.h * .40, strength * invr * .85
end
local function advance(s, dt, input)
    -- Carry float32 addition error. The flow and turn waves repeat after
    -- 29, 37 and 83 full turns respectively.
    local delta = dt + s.carry
    local t = s.t + delta
    s.carry = delta - (t - s.t)
    t = t % (tau * 100)
    s.t = t
    local x, y, vx, vy = s.x, s.y, s.vx, s.vy;
    local r = s.r;
    local m = max(3, r * .06)
    local range = r * .48;
    local near = range * .47;
    local range2 = range * range;
    local near2 = near * near
    local invr = 1 / r;
    local tx, ty, steerK = 0, 0, 0
    if input then tx, ty, steerK = steering(s, input.rx, input.ry, invr) end
    local wall = max(m * 2, r * .32);
    local invwall = 1 / wall
    local wx, wy = s.w - 1, s.h - 1;
    local rightWall, bottomWall = wx - wall, wy - wall;
    local rightClamp, bottomClamp = wx - m, wy - m
    -- Slowly changing flow and independent turning bias prevent a static formation.
    local phase = s.phase;
    local turnPhase = t * .83;
    local flowx, flowy = cos(t * .29) * .035, sin(t * .37) * .035
    local Cx, Cy, Alx, Aly, Sx, Sy, counts = s.cohx, s.cohy, s.alx, s.aly, s.sepx, s.sepy, s.neighbors
    local arm = m * .82;
    local rotor = m * .17;
    local cam0 = m * .18;
    local cam1 = m * .58
    local poses, pos = s.poses, 0
    local glyphs = s.glyphs
    -- Each pair is visited once. After processing j > i, all later agents
    -- have already accumulated i's original contribution, so it is safe
    -- to integrate i immediately. Clear each consumed sum for the next tick.
    for i = 1, N do
        local px, py, ux, uy = x[i], y[i], vx[i], vy[i]
        local ax, ay = 0, 0
        if dt ~= 0 then
            local cx, cy, alx, aly, sx, sy, n = Cx[i], Cy[i], Alx[i], Aly[i], Sx[i], Sy[i], counts[i]
            Cx[i], Cy[i], Alx[i], Aly[i], Sx[i], Sy[i], counts[i] = 0, 0, 0, 0, 0, 0, 0
            for j = i + 1, N do
                local dx, dy = x[j] - px, y[j] - py;
                local d = dx * dx + dy * dy
                if d < range2 then
                    cx = cx + dx;
                    cy = cy + dy;
                    alx = alx + vx[j];
                    aly = aly + vy[j];
                    n = n + 1
                    Cx[j] = Cx[j] - dx;
                    Cy[j] = Cy[j] - dy;
                    Alx[j] = Alx[j] + ux;
                    Aly[j] = Aly[j] + uy;
                    counts[j] = counts[j] + 1
                    if d < near2 then
                        local f = 1 - d / near2;
                        local fx, fy = dx * f, dy * f
                        sx = sx - fx;
                        sy = sy - fy;
                        Sx[j] = Sx[j] + fx;
                        Sy[j] = Sy[j] + fy
                    end
                end
            end
            local turn = sin(turnPhase + phase[i]) * .95
            ax, ay = flowx - uy * turn, flowy + ux * turn
            if n > 0 then
                local inv = 1 / n
                local k = inv * invr * .22
                ax = ax + cx * k + (alx * inv - ux) * .42 + sx * invr * 3.2
                ay = ay + cy * k + (aly * inv - uy) * .42 + sy * invr * 3.2
            end
            -- Switch targets halfway through. Nearby copters still flock together.
            if input and i == firstLeft then
                tx, ty, steerK = steering(s, input.lx, input.ly, invr)
            end
            if steerK > 0 then
                ax = ax + (tx - px) * steerK;
                ay = ay + (ty - py) * steerK
            end
            -- Steer away from boundaries before the final hard position clamp.
            if px < wall then
                ax = ax + (wall - px) * invwall * .58
            elseif px > rightWall then
                ax = ax - (px - wx + wall) * invwall * .58
            end
            if py < wall then
                ay = ay + (wall - py) * invwall * .58
            elseif py > bottomWall then
                ay = ay - (py - wy + wall) * invwall * .58
            end
        end
        local a, b = ux + ax * dt, uy + ay * dt
        local speed = sqrt(a * a + b * b)
        local inv
        if speed < .03 then
            -- Keep the last heading at a near-stop. Stored velocities are
            -- initialized at .2 and always clamped to at least .14.
            a, b = ux, uy
            inv = 1 / sqrt(a * a + b * b)
        else
            inv = 1 / speed
        end
        local bounded = speed;
        if bounded < .14 then
            bounded = .14
        elseif bounded > .42 then
            bounded = .42
        end;
        local f = bounded * inv;
        a, b = a * f, b * f
        px, py = px + a * r * dt, py + b * r * dt
        if px < m then
            a = abs(a);
            px = m
        elseif px > rightClamp then
            a = -abs(a);
            px = rightClamp
        end
        if py < m then
            b = abs(b);
            py = m
        elseif py > bottomClamp then
            b = -abs(b);
            py = bottomClamp
        end
        x[i], y[i], vx[i], vy[i] = px, py, a, b
        local c = 1 + ((speed * 15) // 1);
        if c > 8 then
            c = 8
        end
        local h = ((atan(b, a) * headings / tau + .5) // 1) % headings
        local glyph = glyphs[h]
        if not glyph then
            glyph = makeGlyph(h, arm, rotor, cam0, cam1);
            glyphs[h] = glyph
        end
        local ox, oy = (px + .5) // 1 - 128, (py + .5) // 1 - 128
        poses[pos + 1], poses[pos + 2], poses[pos + 3], poses[pos + 4] = ox, oy, glyph, c
        pos = pos + 4
    end
end
return {step = 15, stickSpeed = false, init = init, advance = advance, draw = draw, setPalette = setPalette, initSetsPalette = true}
