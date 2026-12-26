-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local getTime = context and context.getTime or getTime
local getDateTime = context and context.getDateTime or getDateTime
local getValue = context and context.getValue or getValue
local usage = context and context.getUsage or getUsage
-- ID 88. Attractor: the Lorenz system as a binary star system.
-- The Lorenz system (sigma 10, beta 8/3) integrated live in 3D with RK4. Its two fixed points are
-- drawn as a binary star (gold and blue, like Albireo); the pen is a comet orbiting them.
--   first light  the comet fires out of the origin (unstable for rho > 1), rho = 14
--   orbit        it spirals into one star, which wears an accretion halo
--   perturb      rho is pushed past 24.74 (the real Hopf threshold) towards T.rhoMax; the stars
--                turn variable (pulsing, DOTTED glints) and the orbit unwinds until the comet
--                jumps to the other star
--   tandem       rho eases back to 28; a second nucleus rides a hair from the first, drawn as
--                one comet, while the DELTA fuse burns up the exponents
--   fragment     the nucleus breaks in two with a debris burst; a marker stays at the breakup
--   capture      rho falls to 14 and each fragment is caught by a star, often not the same one
--   fade         the tails run out and the next comet lights
-- Comets: a teardrop nucleus pointing back along the path (the dust tail is the trail itself),
-- plus an ion tail that points straight AWAY from the nearest star, as real ion tails do, and
-- lengthens at perihelion. Scene: a starfield on the sky sphere that turns with the camera
-- orbit (parallax against the zooming system), and a DOTTED orbital-plane ring.
-- The camera orbits and frames automatically: a close-up of one orbit, then the whole butterfly.
--
-- Hidden data (no labels; hold SF to reveal): the nudge between the nuclei is the link quality
-- (a weak link nudges harder, so they fragment sooner). The first star is the minute's parity.
-- Ornament: rho gauge with the 24.74 tick, sigma/beta, mission clock, camera AZ/EL, nucleus
-- XYZ, phase, the DELTA fuse. Sticks: right X = orbit, right Y = tilt.
--
--  * RK4 uses substeps of at most .02 simulation seconds at default speed.
--  * Re-project the sky every fourth tick, during camera input and on release.
--  * Trails are 3D ring buffers resampled in screen px (T.step). Collinear points are merged
--    as they arrive in 3D. A coarse ghost (DOTTED) holds the wings.
--  * Project trails, ghost, sky and the 12-segment plane ring in advance().
--  * Before the breakup the second nucleus is integrated but not drawn (it is under the first).
--    After it, each trail draws its newest 60%.
--  * Two registration corners, not four. Small zones drop the plane ring and thin the sky.
--  * Reuse projection buffers and SF labels; probe usage every 16 trail lines.
local floor, min, max, sin, cos, pi = math.floor, math.min, math.max, math.sin, math.cos, math.pi
local line, tri, disc, circle, text, rgb = lcd.drawLine, lcd.drawFilledTriangle, lcd.drawFilledCircle, lcd.drawCircle, lcd.drawText, lcd.RGB
local font = SMLSIZE or 0
local rowHeight = 19
if lcd.sizeText then
    local ok, _, height = pcall(lcd.sizeText, "M", font)
    if ok and type(height) == "number" and height >= 1 and height <= 64 and height % 1 == 0 then
        rowHeight = max(14, height)
    end
end
local function shade(p, q, divisor)
    divisor = divisor or 1
    return rgb(floor((p >> 16) * q / divisor + .5), floor(((p >> 8) & 255) * q / divisor + .5),
        floor((p & 255) * q / divisor + .5))
end
-- Keep theme ramp indices. Trails use primary shades 2 and 3.
local function ramp(s, t, b, a, h)
    if t then
        b, a, h = t.primary, t.accent, t.highlight
    end
    s.background = t and shade(t.base, .035) or BLACK
    for i = 2, 3 do s.ink[i] = shade(b, 22 + i * 18, 100) end
    for i = 4, 6 do s.ink[i] = shade(a, 48 + (i - 3) * 16, 100) end
    s.ink[7] = shade(h, .75);
    s.ink[8] = shade(h, 1)
    return b, h
end
local function ax(input, k)
    return input and input[k] or 0
end
-- data layer: real radio state, nil-safe. Hold SF (momentary) to reveal the data behind a scene.
-- Cache source IDs for this factory. Private readers and missing fields can use names.
local function source(name)
    local lookup = context and context.getFieldInfo or (not context and getFieldInfo)
    local field = lookup and lookup(name)
    local id = type(field) == "table" and field.id
    return type(id) == "number" and id > 0 and id % 1 == 0 and id or name
end
local sf = source("sf")
local rqly, rssi = source("RQly"), source("RSSI")
local function reveal()
    return getValue and (getValue(sf) or 0) > 0
end
local function now()
    return getDateTime and getDateTime() or {min = 0, sec = 0}
end
local function ticks(s)
    return getTime and (getTime() & 0xffffffff) or floor(s.t * 100)
end
-- 0..100 link quality (ELRS RQly, else RSSI), 0 = no link
local function linkQ()
    if not getValue then return 0 end
    local q = getValue(rqly) or 0
    if q <= 0 then
        q = getValue(rssi) or 0
    end
    return max(0, min(100, q))
end
local function nudge(q)
    return 10 ^ -(3 + 4 * q / 100)
end
local function tag(x, y, str, c)
    text(x, y, str, c + font)
end
local D = {speed = 0.35, order = 18, rhoMax = 40, after = 40, trail = 34, ghost = 20, step = 7, orbit = 90, plane = 1, grid = 1, ornament = 0}
local T = TUNE and TUNE.attractor or D
local SIG, BET = 10, 8 / 3
local HOPF = 24.74
-- phase lengths in seconds (sweep and lockstep run until their event, with caps)
local IGN, SETL, DRN, EASE = 3, 16, 3, 6
local function palette(s, t)
    local base, highlight = ramp(s, t, 0x3D7BFF, 0xFF6A3D, 0xFFF1C8)
    s.ghostc = shade(base, .34);
    s.grid = shade(base, .16);
    -- sky: three star magnitudes from the highlight, a faint plane ring from the primary
    s.sk1 = shade(highlight, .38);
    s.sk2 = shade(highlight, .62);
    s.sk3 = s.ink[8];
    s.plane = shade(base, .2)
end
local function newPen(n)
    return {x = 0, y = 0, z = 0, X = {}, Y = {}, Z = {}, hd = 0, cnt = 0, cap = n, lx = 0, ly = 0, lz = 0, sx = {}, sy = {}, m = 0, run = 0}
end
local function init(w, h, trails, theme)
    local s = {W = w, H = h, ink = {}, t = 0, timeCarry = 0, cx = floor(w * .5), cy = floor(h * .5), ph = 0, pt = 0, rho = 14,
             k = 0, ou = 0, ov = 0, az = 0, ornament = T.ornament > 0 and w >= 300 and h >= 200}
    -- small zones keep shorter trails: the eye can't use the detail
    local zs = min(w, h) < 160 and .6 or 1
    local n = max(24, floor(T.trail * zs + .5));
    local gn = max(8, floor(T.ghost * zs + .5))
    s.A = newPen(n);
    s.B = newPen(n);
    s.G = newPen(gn)
    s.bb = {0, 0, 0, 0};
    s.rgx, s.rgy, s.rn = {}, {}, 0;
    s.ssx_, s.ssy_ = {}, {}
    -- the sky sphere: fixed directions, Wichmann-Hill so it is the same every boot
    local rs = 4271;
    local function rnd()
        rs = (rs * 171) % 30269;
        return rs / 30269
    end
    local NS = min(w, h) < 120 and 6 or min(w, h) < 160 and 10 or 30
    s.SX, s.SY, s.SZ, s.SM, s.ssx, s.ssy = {}, {}, {}, {}, {}, {}
    for i = 1, NS do
        local zz = rnd() * 2 - 1;
        local a = rnd() * 2 * pi;
        local q = (1 - zz * zz) ^ .5
        s.SX[i], s.SY[i], s.SZ[i] = q * cos(a), q * sin(a), zz
        local m = rnd();
        s.SM[i] = m < .6 and 1 or m < .9 and 2 or 3
    end
    s.ns = 0;
    s.deb = {}
    palette(s, theme);
    return s
end
local function deriv(x, y, z, r)
    return SIG * (y - x), x * (r - z) - y, x * y - BET * z
end
local function rk4(P, r, h)
    local x, y, z = P.x, P.y, P.z
    local a1, a2, a3 = deriv(x, y, z, r)
    local h2 = h * .5
    local b1, b2, b3 = deriv(x + a1 * h2, y + a2 * h2, z + a3 * h2, r)
    local c1, c2, c3 = deriv(x + b1 * h2, y + b2 * h2, z + b3 * h2, r)
    local d1, d2, d3 = deriv(x + c1 * h, y + c2 * h, z + c3 * h, r)
    local h6 = h / 6
    P.x = x + h6 * (a1 + 2 * b1 + 2 * c1 + d1);
    P.y = y + h6 * (a2 + 2 * b2 + 2 * c2 + d2);
    P.z = z + h6 * (a3 + 2 * b3 + 2 * c3 + d3)
end
-- ring buffer push when the pen has moved far enough since the last kept point
-- Collinear points are merged as they arrive, in 3D: a straight line stays straight from any
-- camera angle, so the merge holds for every view and the buffer covers more path per slot.
-- If the last kept point sits within tol of the chord from the one before it to the new
-- point, it is moved forward instead of a new point being added (at most 5 merges per run).
local function push(P, st2, tol2, force)
    local x, y, z = P.x, P.y, P.z
    local dx, dy, dz = x - P.lx, y - P.ly, z - P.lz
    if force or dx * dx + dy * dy + dz * dz >= st2 then
        local X, Y, Z, cap = P.X, P.Y, P.Z, P.cap
        local i = P.hd
        if not force and P.cnt >= 3 and P.run < 5 then
            local j = (i - 2) % cap + 1
            local ax_, ay_, az_ = X[j], Y[j], Z[j]
            local ux, uy, uz = x - ax_, y - ay_, z - az_
            local wx, wy, wz = X[i] - ax_, Y[i] - ay_, Z[i] - az_
            local cx_, cy_, cz_ = wy * uz - wz * uy, wz * ux - wx * uz, wx * uy - wy * ux
            local L2 = ux * ux + uy * uy + uz * uz
            if L2 > 0 and cx_ * cx_ + cy_ * cy_ + cz_ * cz_ <= tol2 * L2 then
                X[i], Y[i], Z[i] = x, y, z;
                P.lx, P.ly, P.lz = x, y, z;
                P.run = P.run + 1
                return
            end
        end
        i = i % cap + 1;
        P.hd = i;
        P.run = 0
        X[i], Y[i], Z[i] = x, y, z;
        P.lx, P.ly, P.lz = x, y, z
        if P.cnt < cap then
            P.cnt = P.cnt + 1
        end
    end
end
local function reset(P)
    P.hd = 0;
    P.cnt = 0;
    P.m = 0
end
local function copyPen(dst, src)
    for i = 1, src.cap do dst.X[i], dst.Y[i], dst.Z[i] = src.X[i], src.Y[i], src.Z[i] end
    dst.hd, dst.cnt, dst.run = src.hd, src.cnt, src.run;
    dst.lx, dst.ly, dst.lz = src.lx, src.ly, src.lz
end
local function ignite(s)
    local d = now();
    s.mn = d.min
    local sg = (d.min % 2 == 1) and 1 or -1
    local A = s.A
    A.x, A.y, A.z = sg * (.25 + (d.min % 7) * .04), sg * .15, .6 + (d.sec % 10) * .05
    A.lx, A.ly, A.lz = A.x, A.y, A.z
    reset(A);
    reset(s.B);
    reset(s.G);
    push(A, 0, 0, true);
    -- Start every ghost at the origin, including after a previous capture.
    s.G.x, s.G.y, s.G.z = 0, 0, 0
    push(s.G, 0, 0, true)
    s.ph = 1;
    s.pt = 0;
    s.rho = 14;
    s.fork = false
    s.gt, s.lq = ticks(s), linkQ()
    s.eps, s.linkLabel, s.starLabel = nil, nil, nil
    s.mk = nil;
    s.flash = 0;
    s.fx = nil
    s.dl = 0;
    s.dstr, s.tk = nil, nil
    s.mt = 0;
    s.nd = 0
end
local function sstep(u)
    if u < 0 then
        return 0
    elseif u > 1 then
        return 1
    end
    return u * u * (3 - 2 * u)
end
-- project pen P (oldest -> newest, plus the live head) into unscaled screen units
local function project(P, frac, cz, sz, ce, se, b)
    -- The last draw is complete. Reuse its arrays until bake converts them in place.
    local pu, pv = P.sx, P.sy
    local count = floor(P.cnt * frac)
    local cap, start = P.cap, P.hd - count
    local m = count + 1
    local X, Y, Z = P.X, P.Y, P.Z
    local left, right, bottom, top = b[1], b[2], b[3], b[4]
    for j = 1, m do
        local x, y, z
        if j == m then
            x, y, z = P.x, P.y, P.z
        else
            -- At most one ring's worth of history ends at P.hd.
            local i = start + j
            if i < 1 then i = i + cap end
            x, y, z = X[i], Y[i], Z[i]
        end
        local u = x * cz - y * sz;
        local dp = x * sz + y * cz;
        local v = z - 25
        local vy = v * ce - dp * se;
        local dd = dp * ce + v * se
        local pf = 1 / (1 + dd * .006)
        u = u * pf;
        vy = vy * pf;
        pu[j] = u;
        pv[j] = vy
        if u < left then left = u end
        if u > right then right = u end
        if vy < bottom then bottom = vy end
        if vy > top then top = vy end
    end
    b[1], b[2], b[3], b[4] = left, right, bottom, top
    return m
end
local function bake(s, P, m)
    local sx, sy = P.sx, P.sy
    local k, cx, cy, ou, ov = s.k, s.cx, s.cy, s.ou, s.ov
    local W1, H1 = s.W - 1, s.H - 1
    for j = 1, m do
        local X = floor(cx + (sx[j] - ou) * k + .5);
        local Y = floor(cy - (sy[j] - ov) * k + .5)
        -- off-zone points are marked, and segments touching them are skipped
        if X < 0 or X > W1 or Y < 0 or Y > H1 then
            X = -1
        end
        sx[j], sy[j] = X, Y
    end
    P.m = m
end
-- one 3D point to the screen, nil when it falls outside the zone (pad px of margin)
local function pt3(s, x, y, z, pad)
    local u = x * s.cz - y * s.sz;
    local dp = x * s.sz + y * s.cz;
    local v = z - 25
    local vy = v * s.ce - dp * s.se;
    local dd = dp * s.ce + v * s.se
    local pf = 1 / (1 + dd * .006)
    local X = floor(s.cx + (u * pf - s.ou) * s.k + .5);
    local Y = floor(s.cy - (vy * pf - s.ov) * s.k + .5)
    if X < pad or Y < pad or X > s.W - 1 - pad or Y > s.H - 1 - pad then return nil end
    return X, Y
end
local RC, RS = {}, {}
for i = 0, 12 do RC[i], RS[i] = cos(i * pi / 6), sin(i * pi / 6) end
local function incl(s, b, x3, y3, z3)
    local u = x3 * s.cz - y3 * s.sz;
    local dp = x3 * s.sz + y3 * s.cz;
    local v = z3 - 25
    local vy = v * s.ce - dp * s.se;
    local pf = 1 / (1 + (dp * s.ce + v * s.se) * .006)
    u = u * pf;
    vy = vy * pf
    if u < b[1] then
        b[1] = u
    end;
    if u > b[2] then
        b[2] = u
    end
    if vy < b[3] then
        b[3] = vy
    end;
    if vy > b[4] then
        b[4] = vy
    end
end
local function advance(s, dt, input)
    -- Keep the twinkle and glint clock accurate without changing RK4 steps.
    local delta = dt + s.timeCarry
    local elapsed = s.t + delta
    s.timeCarry = delta - (elapsed - s.t)
    s.t = elapsed
    -- Freeze the link sample once it has seeded B. SF can reveal it until reignition.
    if s.ph == 0 then
        ignite(s)
    elseif s.ph <= 3 then
        local g = ticks(s)
        local elapsed = g - s.gt
        if elapsed >= 500 or elapsed < 0 then
            s.gt = g
            local q = linkQ()
            if q ~= s.lq then
                s.lq, s.linkLabel = q, nil
            end
        end
    end
    if dt > .5 then
        dt = .5
    end
    s.pt = s.pt + dt
    local ph, pt = s.ph, s.pt
    -- rho and phase transitions
    local A, B, G = s.A, s.B, s.G
    local rmax = T.rhoMax
    if ph == 1 then
        s.rho = 14;
        if pt >= IGN then
            s.ph = 2;
            s.pt = 0
        end
    elseif ph == 2 then
        s.rho = 14;
        if pt >= T.order then
            s.ph = 3;
            s.pt = 0;
            s.wing = A.x > 0
        end
    elseif ph == 3 then
        s.rho = 14 + (rmax - 14) * sstep(pt / 16)
        if s.rho > HOPF and (A.x > 0) ~= s.wing then
            -- the break: the pen has left its fixed point for the other wing.
            -- nudge the second pen by the link: 1e-7 on a perfect link, 1e-3 with none
            s.ph = 4;
            s.pt = 0;
            s.flash = 1;
            s.fx, s.fy, s.fz = A.x, A.y, A.z
            s.eps = nudge(s.lq)
            s.r0 = s.rho
            B.x, B.y, B.z = A.x + s.eps, A.y, A.z;
            copyPen(B, A)
        elseif pt > 60 then
            A.x = A.x * .5
        end
    elseif ph == 4 then
        s.rho = s.r0 + (28 - s.r0) * sstep(pt / EASE)
    elseif ph == 5 then
        s.rho = 28;
        if pt >= T.after then
            s.ph = 6;
            s.pt = 0;
        end
    elseif ph == 6 then
        s.rho = 28 - 14 * sstep(pt / 6);
        if pt >= SETL then
            s.ph = 7;
            s.pt = 0
        end
    elseif ph == 7 then
        if pt >= DRN then
            ignite(s)
        end
    end
    ph = s.ph
    -- integrate (both pens once the second exists)
    local r = s.rho;
    local sim = T.speed * dt;
    local n = floor(sim / .02) + 1;
    if n > 16 then
        n = 16
    end
    -- resample in screen pixels: T.step px per segment at the current zoom
    local su = s.k > 0 and T.step / s.k or 2
    local h = sim / n;
    local st2 = su * su;
    local gs2 = st2 * 16
    -- merge tolerances in world units: 1.5 px for the tails, 3.5 px for the ghost
    local kk = s.k > 0 and s.k or 4;
    local t2 = (1.5 / kk) ^ 2;
    local g2 = (3.5 / kk) ^ 2
    local two = ph >= 4 and ph <= 7
    if ph ~= 7 then
        for _ = 1, n do
            rk4(A, r, h);
            push(A, st2, t2);
            G.x, G.y, G.z = A.x, A.y, A.z;
            push(G, gs2, g2)
            if two then
                rk4(B, r, h);
                push(B, st2, t2)
            end
        end
    end
    -- separation: the fuse
    if ph == 4 or (two and s.ornament) then
        local dx, dy, dz = A.x - B.x, A.y - B.y, A.z - B.z;
        -- Float32 can erase the nudge even after several RK4 steps. Only retry
        -- coincident trajectories, once per advance, with a larger bounded nudge.
        if ph == 4 and dx == 0 and dy == 0 and dz == 0 then
            s.eps = min(.001, max(.00001, s.eps * 10))
            s.linkLabel = nil
            B.x = A.x + s.eps
            dx = A.x - B.x
        end
        local d = (dx * dx + dy * dy + dz * dz) ^ .5
        s.dl = d
        -- A timed-out tandem still needs the second trail, marker and burst.
        local timeout = ph == 4 and s.pt > 120
        if ph == 4 and not s.fork and (d > .3 or timeout) then
            s.fork = true;
            s.mk = {A.x, A.y, A.z}
        end
        if ph == 4 and (d > 2.5 or timeout) then
            s.ph = 5;
            s.pt = 0;
            s.flash = 1;
            s.fx, s.fy, s.fz = A.x, A.y, A.z
            -- breakup debris: 8 shards thrown in screen space, 1.6 s of life
            s.nd = 8;
            s.dlife = 1.6;
            local hx, hy = A.sx[A.m] or s.cx, A.sy[A.m] or s.cy
            for i = 1, 8 do
                local a = i * .785 + (s.t % 1);
                local v = 18 + (i * 7) % 13;
                s.deb[i] = {hx, hy, cos(a) * v, sin(a) * v}
            end
        end
    end
    -- drain: the trails run out from the tail
    if ph == 7 then
        local f = 1 - sstep(s.pt / DRN)
        local keep = floor(A.cap * f);
        if A.cnt > keep then
            A.cnt = keep
        end
        keep = floor(B.cap * f);
        if B.cnt > keep then
            B.cnt = keep
        end
        keep = floor(G.cap * f);
        if G.cnt > keep then
            G.cnt = keep
        end
    end
    if s.flash > 0 then
        s.flash = max(0, s.flash - dt * 1.2)
    end
    if s.ornament and ph ~= 7 then
        s.mt = s.mt + dt
    end
    -- perihelion: how close the first comet is to its nearest star (0 far .. 1 grazing)
    do
        local C = (BET * (max(1.01, s.rho) - 1)) ^ .5;
        local sg = A.x > 0 and 1 or -1
        local dx, dy, dz = A.x - sg * C, A.y - sg * C, A.z - (s.rho - 1)
        s.peri = max(0, min(1, 1 - ((dx * dx + dy * dy + dz * dz) ^ .5 - 2) / 10))
    end
    if s.nd > 0 then
        s.dlife = s.dlife - dt;
        if s.dlife <= 0 then
            s.nd = 0
        end
        for i = 1, s.nd do
            local d = s.deb[i];
            d[1] = d[1] + d[3] * dt;
            d[2] = d[2] + d[4] * dt
        end
    end
    -- camera: a slow orbit plus the sticks; auto-framing with a lag
    s.az = (s.az + dt * 2 * pi / T.orbit) % (2 * pi)
    local rx, ry = ax(input, "rx"), ax(input, "ry")
    local az = s.az + floor(rx * 16 + .5) * .12;
    local el = .35 + floor(ry * 10 + .5) * .06
    local cz, sz, ce, se = cos(az), sin(az), cos(el), sin(el)
    s.cz, s.sz, s.ce, s.se = cz, sz, ce, se
    -- the sky sphere turns with the camera but never zooms: parallax against the system.
    -- The orbit moves it well under a pixel per tick, so it is re-projected every 4th tick.
    s.sky = (s.sky or 0) + 1
    local steering = rx ~= 0 or ry ~= 0
    if s.sky % 4 == 1 or steering or s.steering then
        s.steering = steering
        local Rs = max(s.W, s.H) * .56;
        local skyX, skyY, skyZ = s.SX, s.SY, s.SZ
        local cx, cy, xmax, ymax = s.cx, s.cy, s.W - 2, s.H - 2
        local ns = 0
        for i = 1, #skyX do
            local X3, Y3, Z3 = skyX[i], skyY[i], skyZ[i]
            local dp = X3 * sz + Y3 * cz
            -- Reject stars behind the camera and outside the vertical bounds first.
            if dp * ce + Z3 * se > -.2 then
                local Y = floor(cy - (Z3 * ce - dp * se) * Rs + .5)
                if Y >= 1 and Y <= ymax then
                    local X = floor(cx + (X3 * cz - Y3 * sz) * Rs + .5)
                    if X >= 1 and X <= xmax then
                        ns = ns + 1
                        s.ssx[ns] = X
                        s.ssy[ns] = Y * 4 + s.SM[i]
                    end
                end
            end
        end
        s.ns = ns
    end
    local b = s.bb
    b[1], b[2], b[3], b[4] = 1e9, -1e9, 1e9, -1e9
    local fr = (two and s.fork) and .6 or 1
    local ma = project(A, fr, cz, sz, ce, se, b)
    local mg = project(G, 1, cz, sz, ce, se, b)
    -- keep the origin and the caught fixed point in frame, so ignition never leaves it
    if ph <= 2 then
        local C = (BET * (s.rho - 1)) ^ .5;
        local sg = A.x > 0 and 1 or -1
        incl(s, b, 0, 0, 0);
        incl(s, b, sg * C, sg * C, s.rho - 1)
    end
    local mb = 0
    if two and s.fork then
        mb = project(B, fr, cz, sz, ce, se, b)
    end
    -- frame: at least 11 units each side of centre, 8% margin
    local cu, cv = (b[1] + b[2]) * .5, (b[3] + b[4]) * .5
    local hu, hv = max(11, (b[2] - b[1]) * .5), max(11, (b[4] - b[3]) * .5)
    local kt = min((s.W * .5 - 6) / hu, (s.H * .5 - 6) / hv) * .92
    if s.k == 0 then
        s.k, s.ou, s.ov = kt, cu, cv
    else
        local e = min(1, dt * 1.1)
        s.k = s.k + (kt - s.k) * e;
        s.ou = s.ou + (cu - s.ou) * e;
        s.ov = s.ov + (cv - s.ov) * e
        s.k = min(s.k, kt * 1.15)
    end
    -- Preserve camera lag until a live head would leave the drawable area.
    -- Five pixels allow for the four-pixel head guard and even-sized viewports.
    if ph ~= 7 then
        local left, bottom = A.sx[ma], A.sy[ma]
        local right, top = left, bottom
        if mb > 0 then
            local u, v = B.sx[mb], B.sy[mb]
            left, right = min(left, u), max(right, u)
            bottom, top = min(bottom, v), max(top, v)
            if (right - left) * s.k > 2 * (s.cx - 5) or (top - bottom) * s.k > 2 * (s.cy - 5) then
                s.k = kt
            end
        end
        local du, dv = (s.cx - 5) / s.k, (s.cy - 5) / s.k
        s.ou = max(right - du, min(left + du, s.ou))
        s.ov = max(top - dv, min(bottom + dv, s.ov))
    end
    bake(s, A, ma)
    bake(s, G, mg)
    if mb > 0 then
        bake(s, B, mb)
    else
        B.m = 0
    end
    -- the orbital-plane ring, projected here (FPS-gated) rather than in draw
    s.rn = 0
    if T.plane > 0 and s.rho > 1 and min(s.W, s.H) >= 120 then
        local Rr = (BET * (s.rho - 1)) ^ .5 * 1.7;
        local rx, ry = s.rgx, s.rgy
        -- Every point shares a height, camera and one-pixel margin.
        local v = (s.rho - 1) - 25
        local vc, vs = v * ce, v * se
        local k, cx, cy, ou, ov = s.k, s.cx, s.cy, s.ou, s.ov
        local xmax, ymax = s.W - 2, s.H - 2
        for i = 0, 12 do
            local x, y = Rr * RC[i], Rr * RS[i]
            local dp = x * sz + y * cz
            local pf = 1 / (1 + (dp * ce + vs) * .006)
            local X = floor(cx + ((x * cz - y * sz) * pf - ou) * k + .5)
            local Y = floor(cy - ((vc - dp * se) * pf - ov) * k + .5)
            if X < 1 or X > xmax or Y < 1 or Y > ymax then X, Y = -1, 0 end
            rx[i + 1], ry[i + 1] = X, Y
        end
        s.rn = 13
    end
    -- readouts, twice a second
    if not s.ornament then return end
    local tk = floor(s.t * 2)
    if tk ~= s.tk then
        s.tk = tk
        s.rstr = string.format("RHO %05.2f", s.rho)
        s.xyz = string.format("X%+05.1f Y%+05.1f Z%05.1f", A.x, A.y, A.z)
        local mt = floor(s.mt);
        s.mstr = string.format(
            "T+%02d:%02d  AZ %03d EL %02d",
            floor(mt / 60) % 100,
            mt % 60,
            floor(az * 57.3) % 360,
            floor(el * 57.3 + .5)
        )
        if two then
            local d = max(1e-12, s.dl);
            s.dlog = math.log(d, 10)
            local e = floor(s.dlog);
            local mnt = d / 10 ^ e
            s.dstr = string.format("DELTA %.1fE%+03d", mnt, e);
        else
            s.dstr = nil
        end
    end
end
local HOT = {8, 8, 7, 7, 6}
local PHN = {"FIRST LIGHT", "ORBIT", "PERTURB", "TANDEM", "FRAGMENT", "CAPTURE", "FADE"}
local AINK = {6, 5, 4}
local BINK = {7, 3, 2}
local function trail(s, P, fam, n, x, y)
    local m = P.m;
    if m < 2 then return n end
    local sx, sy, ink = P.sx, P.sy, s.ink
    -- Test both local endpoints before translating the visible segment.
    local px, py = sx[1], sy[1]
    local a1, a2 = floor(m * .4), floor(m * .75)
    local bright, mid, dim = fam[1], fam[2], fam[3]
    local solid, hot = SOLID, m - 5
    for j = 2, m do
        local nx, ny = sx[j], sy[j]
        if nx >= 0 and px >= 0 then
            n = n + 1
            if n % 16 == 0 and usage and usage() >= 75 then return -1 end
            local c = dim
            if j > hot then
                c = HOT[m - j + 1]
            elseif j > a2 then
                c = bright
            elseif j > a1 then
                c = mid
            end
            line(x + px, y + py, x + nx, y + ny, solid, ink[c])
        end
        px, py = nx, ny
    end
    return n
end
local point = lcd.drawPoint
-- a star: core disc and a four-point glint; variable stars pulse and their glints go DOTTED
local function star(x0, y0, core, cr, L, pat, glc)
    if L > 0 then
        line(x0 - cr - L, y0, x0 - cr - 1, y0, pat, glc);
        line(x0 + cr + 1, y0, x0 + cr + L, y0, pat, glc)
        line(x0, y0 - cr - L, x0, y0 - cr - 1, pat, glc);
        line(x0, y0 + cr + 1, x0, y0 + cr + L, pat, glc)
    end
    disc(x0, y0, cr, core)
end
local function inz(X, Y, w, h, p)
    return X >= p and Y >= p and X <= w - 1 - p and Y <= h - 1 - p
end
-- the comet head: teardrop nucleus back along the path, coma ring, ion tail away from the star
local function comet(s, P, x, y, w, h, body, coma, ion, sx_, sy_, big)
    local m = P.m;
    if m < 3 then return end
    local hx, hy = P.sx[m], P.sy[m];
    if hx < 0 or not inz(hx, hy, w, h, 4) then return end
    local j = max(1, m - 3);
    local bx, by = P.sx[j], P.sy[j];
    if bx < 0 then
        bx, by = hx, hy
    end
    local vx, vy = bx - hx, by - hy;
    local L = (vx * vx + vy * vy) ^ .5
    local ink = s.ink;
    local pr = s.peri or 0
    if L > .5 then
        vx, vy = vx / L, vy / L
        local tl = min(22, 6 + L * 1.1 + pr * 8)
        local ax_, ay_ = hx + vx * tl, hy + vy * tl
        if ax_ < 0 then
            ax_ = 0
        elseif ax_ > w - 1 then
            ax_ = w - 1
        end
        if ay_ < 0 then
            ay_ = 0
        elseif ay_ > h - 1 then
            ay_ = h - 1
        end
        local px, py = -vy * 3.2, vx * 3.2
        tri(
            x + floor(hx + px + .5),
            y + floor(hy + py + .5),
            x + floor(hx - px + .5),
            y + floor(hy - py + .5),
            x + floor(ax_ + .5),
            y + floor(ay_ + .5),
            body
        )
    end
    -- ion tail: straight away from the star, longer when grazing
    if sx_ then
        local ix, iy = hx - sx_, hy - sy_;
        local il = (ix * ix + iy * iy) ^ .5
        if il > 1 then
            local tl = 10 + pr * 16;
            local ex, ey = hx + ix / il * tl, hy + iy / il * tl
            ex = max(0, min(w - 1, ex));
            ey = max(0, min(h - 1, ey))
            line(x + hx, y + hy, x + floor(ex + .5), y + floor(ey + .5), DOTTED, ion)
        end
    end
    if big and inz(hx, hy, w, h, 6) then
        circle(x + hx, y + hy, 4 + floor(pr * 2 + .5), coma)
    end
    disc(x + hx, y + hy, 2, ink[8])
end
local function draw(s, x, y)
    if s.ph == 0 or not s.cz then return end
    local ink = s.ink;
    local w, h = s.W, s.H;
    local ph = s.ph;
    local big = w >= 300 and h >= 200
    -- sky: stars on the sphere, a few twinkling through the highlight ramp
    local tw = floor(s.t * 3)
    for i = 1, s.ns do
        local Y = s.ssy[i];
        local m = Y % 4;
        Y = (Y - m) / 4
        local c = m == 3 and s.sk3 or m == 2 and s.sk2 or s.sk1
        if m >= 2 and (i + tw) % 7 == 0 then
            c = ink[7]
        end
        point(x + s.ssx[i], y + Y, c)
    end
    -- frame: corner brackets
    if T.grid > 0 and w >= 120 then
        -- two registration corners, diagonal, like crop marks
        local g = s.grid;
        local m, L = 6, 10;
        local r_, b_ = x + w - 1 - m, y + h - 1 - m
        line(x + m, y + m, x + m + L, y + m, SOLID, g);
        line(x + m, y + m, x + m, y + m + L, SOLID, g)
        line(r_, b_, r_ - L, b_, SOLID, g);
        line(r_, b_, r_, b_ - L, SOLID, g)
    end
    local r = s.rho;
    local n = 0
    local C = r > 1 and (BET * (r - 1)) ^ .5 or 0
    -- the orbital plane: a DOTTED ring through the binary's plane
    if T.plane > 0 and s.rn > 0 then
        local rx, ry = s.rgx, s.rgy
        local px, py = rx[1], ry[1]
        local plane, dotted = s.plane, DOTTED
        for i = 2, 13 do
            local nx, ny = rx[i], ry[i]
            if px >= 0 and nx >= 0 then
                line(x + px, y + py, x + nx, y + ny, dotted, plane)
                n = n + 1
            end
            px, py = nx, ny
        end
    end
    -- the binary: gold (plus) and blue (minus). Stable = steady; past 24.74 = variable
    local stable = r < HOPF;
    local ssx, ssy = s.ssx_, s.ssy_;
    ssx[1], ssx[2] = nil, nil
    if r > 1 then
        local pat = stable and SOLID or DOTTED
        for sg = -1, 1, 2 do
            local X, Y = pt3(s, sg * C, sg * C, r - 1, 12)
            if X then
                local k = sg > 0 and 1 or 2;
                ssx[k], ssy[k] = X, Y
                local core = sg > 0 and ink[8] or ink[3];
                local glc = sg > 0 and ink[7] or ink[2]
                local cr = big and 3 or 2;
                local L = big and 6 or 4
                if not stable then
                    local pu = sin(s.t * 5 + sg);
                    cr = cr + (pu > .3 and 1 or pu < -.5 and -1 or 0);
                    L = L - 2 + floor((pu + 1) * 2)
                end
                if ph == 1 then
                    cr = 1;
                    L = 2
                end
                -- accretion halo on the star that holds the comet
                local caught = (ph == 2 or ph == 6) and (s.A.x > 0) == (sg > 0)
                if (caught or (ph == 6 and s.fork and (s.B.x > 0) == (sg > 0))) and inz(X, Y, w, h, 8) then
                    circle(x + X, y + Y, 6, glc)
                end
                star(x + X, y + Y, core, cr, L, pat, glc)
            end
        end
    end
    -- origin: where every comet is born
    local OX, OY = pt3(s, 0, 0, 0, 10)
    if OX then
        point(x + OX, y + OY, s.grid)
    end
    -- ghost: the shape of the wings, coarse and DOTTED
    local G = s.G
    if G.m > 1 then
        local sx, sy = G.sx, G.sy;
        local gc, dotted = s.ghostc, DOTTED
        local px, py = sx[1], sy[1]
        for j = 2, G.m - 1 do
            local nx, ny = sx[j], sy[j]
            if px >= 0 and nx >= 0 then
                n = n + 1
                if n % 16 == 0 and usage and usage() >= 75 then return end
                line(x + px, y + py, x + nx, y + ny, dotted, gc)
            end
            px, py = nx, ny
        end
    end
    -- the comets' dust tails: the second underneath, the first on top
    if s.B.m > 1 then
        n = trail(s, s.B, BINK, n, x, y);
        if n < 0 then return end
    end
    n = trail(s, s.A, AINK, n, x, y);
    if n < 0 then return end
    -- heads, each with its ion tail pointed away from its nearer star
    if ph ~= 7 then
        for i = 1, 2 do
            local P = i == 1 and s.A or s.B
            if P.m > 0 and (i == 1 or s.fork) then
                local k = P.x > 0 and 1 or 2
                if i == 1 then
                    comet(s, P, x, y, w, h, ink[7], ink[5], ink[6], ssx[k], ssy[k], big)
                else
                    comet(s, P, x, y, w, h, ink[3], ink[2], ink[3], ssx[k], ssy[k], big)
                end
            end
        end
    end
    -- breakup debris
    if s.nd > 0 then
        local c = s.dlife > .8 and ink[8] or ink[6]
        for i = 1, s.nd do
            local d = s.deb[i];
            local X, Y = floor(d[1] + .5), floor(d[2] + .5)
            if inz(X, Y, w, h, 2) then
                line(x + X, y + Y, x + X - floor(d[3] * .06 + .5), y + Y - floor(d[4] * .06 + .5), SOLID, c)
            end
        end
    end
    -- where they parted
    if s.mk and ph >= 4 and ph <= 6 then
        local X, Y = pt3(s, s.mk[1], s.mk[2], s.mk[3], 5)
        if X then
            X, Y = x + X, y + Y;
            line(X - 3, Y, X, Y - 3, SOLID, ink[7]);
            line(X, Y - 3, X + 3, Y, SOLID, ink[7]);
            line(X + 3, Y, X, Y + 3, SOLID, ink[7]);
            line(X, Y + 3, X - 3, Y, SOLID, ink[7])
        end
    end
    -- flashes: ignite at the origin, the break and the split where the pen was
    if s.flash > 0 and s.fx then
        local X, Y = pt3(s, s.fx, s.fy, s.fz, 0)
        local R = floor((1 - s.flash) * min(w, h) * .22 + .5) + 2
        if X and X - R >= 0 and Y - R >= 0 and X + R <= w - 1 and Y + R <= h - 1 then
            circle(x + X, y + Y, R, ink[s.flash > .5 and 8 or 6])
        end
    end
    if ph == 1 and OX then
        local R = floor(s.pt / IGN * min(w, h) * .18 + .5) + 2
        if OX - R >= 0 and OY - R >= 0 and OX + R <= w - 1 and OY + R <= h - 1 then
            circle(x + OX, y + OY, R, ink[7])
        end
    end
    -- ornament: rho gauge, constants, readouts
    if s.ornament then
        local gx, gy, gw = x + 14, y + h - 14, 110
        line(gx, gy, gx + gw, gy, SOLID, ink[2])
        local tx = gx + floor(HOPF / 45 * gw + .5);
        line(tx, gy - 4, tx, gy, SOLID, ink[7])
        local nx = gx + floor(min(45, r) / 45 * gw + .5);
        line(nx, gy - 7, nx, gy - 1, SOLID, r > HOPF and ink[8] or ink[5])
        tag(gx, gy - 18, s.rstr or "", r > HOPF and ink[7] or ink[3])
        tag(tx - 10, gy + 1, "24.74", ink[2])
        tag(x + 14, y + 12, "SIGMA 10  BETA 8/3", ink[2])
        tag(x + 14, y + 22, s.mstr or "", ink[2])
        tag(x + w - 150, y + 12, s.xyz or "", ink[3])
        tag(x + w - 80, y + h - 16, PHN[ph], ph == 5 and ink[8] or ink[2])
        if s.dstr then
            -- the fuse: log10 of the separation from 1e-8 to 1e+1
            local fw = 86;
            local fx = x + w - 14 - fw;
            local fy = y + h - 30
            local f = max(0, min(1, (s.dlog + 8) / 9))
            line(fx, fy, fx + fw, fy, DOTTED, ink[2])
            if f > 0 then
                line(fx, fy, fx + floor(f * fw + .5), fy, SOLID, f > .9 and ink[8] or ink[6])
            end
            tag(fx, fy - 12, s.dstr, ink[3])
        end
    end
    if w >= 300 and h >= 2 * rowHeight and reveal() then
        if not s.linkLabel then
            local eps = s.eps or nudge(s.lq)
            s.linkLabel = string.format("NUDGE = LINK %d%%  (%.2E)", floor(s.lq + .5), eps)
        end
        if not s.starLabel then
            s.starLabel = string.format("FIRST STAR = MINUTE %02d (%s)", s.mn,
                s.mn % 2 == 1 and "ODD = GOLD" or "EVEN = BLUE")
        end
        local ty = y + min(34, h - 2 * rowHeight)
        tag(x + 14, ty, s.linkLabel, ink[8])
        tag(x + 14, ty + rowHeight, s.starLabel, ink[8])
    end
end
return {step = 5, init = init, initSetsPalette = true, advance = advance, draw = draw, setPalette = palette}
