-- Without an explicit context, use the native radio APIs.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local getUsage = context and context.getUsage or getUsage
-- Angel: an original low-poly wireframe interpretation of the Sixth Angel.
-- Six morphing crystalline shards, an independent red core, and a compact
-- precomputed pose library. No telemetry, audio, images or background work.
local floor, min, max, sin, cos, pi = math.floor, math.min, math.max, math.sin, math.cos, math.pi
local line, rgb, solid = lcd.drawLine, lcd.RGB, SOLID
local usage = getUsage
local tau = 2 * pi
-- Offline-generated exact pose coordinates.
local dictionary={1,0,0.5,-0.5,-1,1.5700000000000001,0.089999999999999997,1.1299999999999999,0.28999999999999998,-0.28999999999999998,-1.5700000000000001,-0.089999999999999997,-1.1299999999999999,1.45,0.76000000000000001,0.88,1.04,-0.88,-1.45,-0.76000000000000001,-1.04,0.81000000000000005,0.35999999999999999,0.29999999999999999,0.57999999999999996,-0.29999999999999999,-0.81000000000000005,-0.35999999999999999,-0.57999999999999996,0.41999999999999998,0.13,0.17000000000000001,0.28000000000000003,-0.17000000000000001,-0.41999999999999998,-0.13,-0.28000000000000003,-1.51,-0.53000000000000003,-0.97999999999999998,0.14999999999999999,-0.14999999999999999,1.3076983597145024,-0.75500000000000012,0.45899346400575247,-0.26500000000000001,0.84870489570874985,-0.4900000000000001,0.77370489570874978,-0.61990381056766586,0.92370489570874992,-0.36009618943233435,0.75499999999999967,0.45899346400575253,0.2649999999999999,0.84870489570874996,0.48999999999999977,0.36009618943233396,0.77370489570875001,0.61990381056766553,1.8492166667125034e-16,1.51,6.4906280354809724e-17,0.53000000000000003,1.2001538631644062e-16,0.97999999999999998,0.15000000000000011,-0.14999999999999988,-1.307698359714502,0.75500000000000067,-0.45899346400575236,0.26500000000000024,-0.84870489570874963,0.49000000000000044,-0.77370489570874956,0.61990381056766619,-0.9237048957087497,0.36009618943233468,-1.3076983597145024,-0.45899346400575247,-0.84870489570874985,-0.92370489570874992,-0.77370489570874978,-1.6000000000000001,-0.080000000000000002,-0.64000000000000001,1.5216904260722457,-0.49442719099991594,0.07608452130361229,-0.024721359549995797,0.60867617042889832,-0.19777087639996638,0.49743005245391725,-0.5401512222662217,0.7199222884038794,0.14460946946628889,0.94045640366795724,1.2944271909999159,0.047022820183397859,0.064721359549995791,0.37618256146718287,0.51777087639996633,0.66742867944216389,0.30616818557467596,0.084936443492201863,0.7293735672252567,-0.94045640366795691,1.2944271909999161,-0.047022820183397845,0.064721359549995805,-0.37618256146718276,0.51777087639996644,-0.084936443492201641,-0.66742867944216389,0.30616818557467618,-1.5216904260722459,-0.49442719099991561,-0.07608452130361229,-0.02472135954999578,-0.60867617042889832,-0.19777087639996624,-0.71992228840387928,0.14460946946628908,-0.4974300524539173,-0.54015122226622159,0.32000000000000001,-0.32000000000000001,0.46999999999999997,-0.80000000000000004,0.78000000000000003,-0.38,-0.78000000000000003,-1.23,-0.26000000000000001,0.51000000000000001,-0.71999999999999997,-0.51000000000000001,-0.01999999999999999,0.20500000000000002,0.82000000000000006,0.18419240363951928,0.51500000000000001,0.1615492446330109,-0.18419240363951928,-0.1615492446330109,1.1300000000000001,0.60000000000000009,0.024780504660247653,0.82500000000000007,0.18837708615642043,-0.024780504660247653,-0.18837708615642043,1.4399999999999999,0.90999999999999992,-0.075019384743832698,1.1349999999999998,0.1122367672051222,0.075019384743832698,-0.1122367672051222}
local byte=string.byte
-- Exact dictionary encoding; decode only the two active poses into reused arrays.
local rest="\001\002\002\002\002\002\003\003\002\003\002\003\003\004\002\003\002\004\005\002\002\002\002\002\004\003\002\004\002\004\004\004\002\004\002\003\002\001\002\002\002\002\002\003\003\003\003\002\002\003\004\004\003\002\002\005\002\002\002\002\002\004\003\004\004\002\002\004\004\003\004\002\002\002\001\002\002\002\003\002\003\002\003\003\004\002\003\002\004\003\002\002\005\002\002\002\003\002\004\002\004\004\004\002\004\002\003\004"
local cross="\006\002\002\007\002\002\008\009\002\008\002\009\008\010\002\008\002\010\011\002\002\012\002\002\013\009\002\013\002\010\013\010\002\013\002\009\002\006\002\002\007\002\002\008\009\009\008\002\002\008\010\010\008\002\002\011\002\002\012\002\002\013\009\010\013\002\002\013\010\009\013\002\002\002\006\002\002\007\009\002\008\002\009\008\010\002\008\002\010\008\002\002\011\002\002\012\009\002\013\002\010\013\010\002\013\002\009\013"
local hourglass="\002\014\002\002\015\002\016\017\002\002\017\018\018\017\002\002\017\016\002\019\002\002\020\002\016\021\002\002\021\016\018\021\002\002\021\018\002\022\002\002\023\002\024\025\002\002\025\026\026\025\002\002\025\024\002\027\002\002\028\002\024\029\002\002\029\024\026\029\002\002\029\026\002\030\002\002\031\002\032\033\002\002\033\034\034\033\002\002\033\032\002\035\002\002\036\002\032\037\002\002\037\032\034\037\002\002\037\034"
local ring="\002\038\002\002\039\002\002\040\041\042\040\002\002\040\042\041\040\002\043\044\002\045\046\002\047\048\041\049\050\002\047\048\042\051\052\002\043\053\002\054\055\002\056\057\041\051\058\002\056\057\042\059\060\002\061\062\002\063\064\002\065\066\041\067\066\002\065\066\042\068\066\002\069\070\002\071\072\002\073\074\041\075\076\002\073\074\042\077\078\002\079\044\002\080\046\002\081\048\041\082\052\002\081\048\042\083\050\002"
local star="\002\084\002\002\085\002\002\086\023\028\086\002\002\086\028\023\086\002\087\088\002\089\090\002\091\092\023\093\094\002\091\092\028\095\096\002\097\098\002\099\100\002\101\102\023\103\104\002\101\102\028\105\106\002\107\108\002\109\110\002\111\112\023\113\106\002\111\112\028\114\115\002\116\117\002\118\119\002\120\121\023\122\123\002\120\121\028\124\125\002\002\002\030\002\002\035\126\002\002\002\126\002\127\002\002\002\127\002"
local drill="\002\128\002\002\129\002\130\131\002\002\131\132\132\131\002\002\131\130\002\133\002\002\134\002\135\136\002\002\136\135\137\136\002\002\136\137\002\135\002\002\138\002\024\139\002\002\139\026\026\139\002\002\139\024\002\140\002\002\009\002\141\142\143\143\142\144\144\142\145\145\142\141\002\146\002\002\147\002\148\149\150\150\149\151\151\149\152\152\149\148\002\153\002\002\154\002\155\156\157\157\156\158\158\156\159\159\156\155"
-- Pose sequence: linger in the iconic octahedron, then unfold and recombine.
-- Hold and transform durations are in animation seconds at 100% speed.
local poses = {rest, hourglass, cross, rest, ring, star, rest, drill}
local holds = {3.2, 2.1, 2.6, 2.5, 2.4, 2.8, 2.4, 2.5}
local morphs = {1.15, .85, 1.0, 1.0, .85, 1.05, 1.15, 1.25}
local detail = {0, 1, 1, 0, 1, 1, 0, 1}
local coreScale = {0, 1, 1, 0, 1, 1, 0, .55}
local function setPalette(s, t)
    s.background = t and t.shade(t.base, .08) or nil
    for i = 1, 8 do
        if t then
            local c = t.shade;
            s.colors[i] = c(t.primary, .25 + i * .09375);
            s.colors[i + 8] = c(t.accent, .13 + i * .075)
        else
            s.colors[i] = rgb(floor(15 + i * 12), floor(38 + i * 23), floor(65 + i * 23))
            s.colors[i + 8] = rgb(floor(7 + i * 5), floor(13 + i * 12), floor(25 + i * 23))
        end
    end
    -- Core edges use just two depths after the two eight-shade shard ramps.
    if t then
        s.colors[17], s.colors[18] = t.shade(t.highlight, .625), t.shade(t.highlight, 1)
    else
        s.colors[17], s.colors[18] = rgb(152, 29, 50), rgb(252, 53, 86)
    end
end
local function init(w, h, trails, theme)
    local s = {cx = (w - 1) * .5, cy = (h - 1) * .5, r = min(w, h) * .235,
        t = 0, timeCarry = 0, pose = 1, elapsed = 0, poseCarry = 0,
        x = {}, y = {}, z = {}, ink = {}, fade = {},
        coreX = {}, coreY = {}, coreZ = {}, coreInk = {},
        colors = {}, edgeA = {}, edgeB = {}, from = {}, to = {}}
    setPalette(s, theme)
    for i = 1, 36 do
        s.x[i] = 0;
        s.y[i] = 0;
        s.z[i] = 0
    end
    local starts, ends, ink, n = s.edgeA, s.edgeB, s.ink, 1
    for j = 0, 5 do
        local a = j * 6 + 1
        for k = 0, 3 do
            local b = a + 2 + k;
            local c = a + 2 + (k + 1) % 4
            -- Shade each outer edge together with its two detail edges.
            starts[n], starts[n + 1], starts[n + 2] = a, a + 1, b
            ends[n], ends[n + 1], ends[n + 2] = b, b, c
            ink[n], ink[n + 1], ink[n + 2] = 0, 0, 0
            n = n + 3
        end
    end
    for i = 1, 6 do
        s.coreX[i] = 0;
        s.coreY[i] = 0;
        s.coreZ[i] = 0
    end
    return s
end
-- Exact resting octahedron uses only 12 full-length edges.
local octA, octB, coreA, coreB = {}, {}, {}, {}
for i = 1, 6 do
    for j = i + 1, 6 do
        if floor((i - 1) / 2) ~= floor((j - 1) / 2) then
            octA[#octA + 1] = (i - 1) * 6 + 1;
            octB[#octB + 1] = (j - 1) * 6 + 1;
            coreA[#coreA + 1] = i;
            coreB[#coreB + 1] = j
        end
    end
end
local function advance(s, dt, input)
    local cached_coreX, cached_coreY, cached_coreZ, cached_coreInk = s.coreX, s.coreY, s.coreZ, s.coreInk
    -- Carry each clock's float32 addition error before its own wrap.
    local delta = dt + s.timeCarry
    local t = s.t + delta
    s.timeCarry = delta - (t - s.t)
    s.t = t
    if s.t > tau * 100 then
        s.t = s.t - tau * 100
    end
    delta = dt + s.poseCarry
    local pose, elapsed = s.pose, s.elapsed + delta
    s.poseCarry = delta - (elapsed - s.elapsed)
    for i = 1, #poses do
        local duration = holds[pose] + morphs[pose]
        if elapsed < duration then
            break
        end
        elapsed = elapsed - duration
        pose = pose % #poses + 1
    end
    if elapsed ~= elapsed or elapsed < 0 or elapsed >= holds[pose] + morphs[pose] then
        error("Invalid pose elapsed time")
    end
    s.pose, s.elapsed = pose, elapsed
    local nextPose = pose % #poses + 1
    local u = max(0, (elapsed - holds[pose]) / morphs[pose])
    u = u * u * (3 - 2 * u)
    local from, to = s.from, s.to
    if s.decoded ~= pose then
        local b = poses[nextPose]
        if s.decoded and pose == s.decoded % #poses + 1 then
            from, to = to, from;
            s.from, s.to = from, to
        else
            local a = poses[pose]
            for i = 1, 108 do from[i] = dictionary[byte(a, i)] end
        end
        for i = 1, 108 do to[i] = dictionary[byte(b, i)] end
        s.decoded = pose
    end
    local d = detail[pose] + (detail[nextPose] - detail[pose]) * u
    local core = coreScale[pose] + (coreScale[nextPose] - coreScale[pose]) * u
    s.isRest = d == 0
    -- Slow continuous turn with a restrained bank; shapes remain readable.
    local a, b, c = s.t * .36, .24 + .18 * sin(s.t * .31), .11 * sin(s.t * .21)
    if input then
        a = a + input.rx * 1.4;
        b = b - input.ry * 1.0;
        c = c + input.lx * .85
    end
    local ca, sa, cb, sb, cc, sc = cos(a), sin(a), cos(b), sin(b), cos(c), sin(c)
    -- Compose the three rotations once per frame rather than per vertex.
    local m11, m12, m13 = ca * cc - sa * sb * sc, -cb * sc, sa * cc + ca * sb * sc
    local m21, m22, m23 = ca * sc + sa * sb * cc, cb * cc, sa * sc - ca * sb * cc
    local m31, m32, m33 = -sa * cb, sb, ca * cb
    local px, py, pz, inks = s.x, s.y, s.z, s.ink
    local cx, cy, scale = s.cx, s.cy, s.r * 4.6
    local ea, eb = s.edgeA, s.edgeB
    -- Holds do not interpolate. Compose a single rotation and project all vertices.
    local stride = s.isRest and 6 or 1
    if u == 0 then
        for i = 1, 36, stride do
            local k = (i - 1) * 3 + 1
            local x, y, z = from[k], from[k + 1], from[k + 2]
            local depth = m31 * x + m32 * y + m33 * z
            local f = scale / (4.6 + depth)
            px[i], py[i], pz[i] = (cx + (m11 * x + m12 * y + m13 * z) * f + .5) // 1, (cy + (m21 * x + m22 * y + m23 * z) * f + .5) // 1, depth
        end
    else
        for i = 1, 36, stride do
            local k = (i - 1) * 3 + 1
            local x, y, z = from[k], from[k + 1], from[k + 2]
            x = x + (to[k] - x) * u;
            y = y + (to[k + 1] - y) * u;
            z = z + (to[k + 2] - z) * u
            local depth = m31 * x + m32 * y + m33 * z
            local f = scale / (4.6 + depth)
            px[i], py[i], pz[i] = (cx + (m11 * x + m12 * y + m13 * z) * f + .5) // 1, (cy + (m21 * x + m22 * y + m23 * z) * f + .5) // 1, depth
        end
    end
    if s.isRest then
        -- Each edge joins orthogonal unit axes, so |z| is at most sqrt(2).
        for i = 1, 12 do
            local z = pz[octA[i]] + pz[octB[i]]
            inks[i] = (5 - z * 2) // 1
        end
    else
        -- All 48 detail edges follow the same eight-level fade.
        local fade = s.fade
        if d >= .10 and s.detail ~= d then
            for level = 1, 8 do
                local v = (level * d + .5) // 1
                fade[level] = v < 1 and 9 or 8 + v
            end
            s.detail = d
        end
        for i = 1, 72, 3 do
            local corner = pz[eb[i]]
            local shade = (pz[ea[i]] + corner) * 1.7
            -- At rest each outer half ends at the full edge's midpoint.
            -- Its depth times four equals the resting edge's depth sum times two.
            if d < 1 then
                local whole = corner * 4
                shade = whole + (shade - whole) * d
            end
            local level = (5 - shade) // 1
            if level < 1 then
                level = 1
            elseif level > 8 then
                level = 8
            end
            inks[i] = level
            if d < .10 then
                inks[i + 1], inks[i + 2] = 0, 0
            else
                for j = i + 1, i + 2 do
                    local z = pz[ea[j]] + pz[eb[j]]
                    local detailLevel = (5 - z * 1.7) // 1
                    inks[j] = fade[detailLevel] or (detailLevel < 1 and 9 or fade[8])
                end
            end
        end
    end
    s.showCore = core > .08
    if s.showCore then
        local r = (.13 + .024 * sin(s.t * 3.2)) * core
        local a, b, c = m11 * r, m21 * r, m31 * r
        local f, g = scale / (4.6 + c), scale / (4.6 - c)
        cached_coreX[1], cached_coreY[1], cached_coreZ[1] = (cx + a * f + .5) // 1, (cy + b * f + .5) // 1, c
        cached_coreX[2], cached_coreY[2], cached_coreZ[2] = (cx - a * g + .5) // 1, (cy - b * g + .5) // 1, -c
        a, b, c = m12 * r, m22 * r, m32 * r;
        f, g = scale / (4.6 + c), scale / (4.6 - c)
        cached_coreX[3], cached_coreY[3], cached_coreZ[3] = (cx + a * f + .5) // 1, (cy + b * f + .5) // 1, c
        cached_coreX[4], cached_coreY[4], cached_coreZ[4] = (cx - a * g + .5) // 1, (cy - b * g + .5) // 1, -c
        a, b, c = m13 * r, m23 * r, m33 * r;
        f, g = scale / (4.6 + c), scale / (4.6 - c)
        cached_coreX[5], cached_coreY[5], cached_coreZ[5] = (cx + a * f + .5) // 1, (cy + b * f + .5) // 1, c
        cached_coreX[6], cached_coreY[6], cached_coreZ[6] = (cx - a * g + .5) // 1, (cy - b * g + .5) // 1, -c
        for k = 1, 12 do cached_coreInk[k] = cached_coreZ[coreA[k]] + cached_coreZ[coreB[k]] < 0 and 18 or 17 end
    end
end
local function draw(s, x, y)
    local px, py, ink, colors = s.x, s.y, s.ink, s.colors
    local ea, eb = s.edgeA, s.edgeB
    if s.isRest then
        ea, eb = octA, octB
    end
    local count = s.isRest and 12 or 72
    if x == 0 and y == 0 then
        for first = 1, count, 16 do
            if not s.isRest and usage and usage() >= 75 then return end
            for i = first, min(count, first + 15) do
                local level = ink[i]
                if level ~= 0 then
                    local a, b = ea[i], eb[i];
                    line(px[a], py[a], px[b], py[b], solid, colors[level])
                end
            end
        end
    else
        for first = 1, count, 16 do
            if not s.isRest and usage and usage() >= 75 then return end
            for i = first, min(count, first + 15) do
                local level = ink[i]
                if level ~= 0 then
                    local a, b = ea[i], eb[i];
                    line(x + px[a], y + py[a], x + px[b], y + py[b], solid, colors[level])
                end
            end
        end
    end
    if s.showCore then
        local cx, cy, ci = s.coreX, s.coreY, s.coreInk
        if x == 0 and y == 0 then
            for k = 1, 12 do
                local i, j = coreA[k], coreB[k];
                line(cx[i], cy[i], cx[j], cy[j], solid, colors[ci[k]])
            end
        else
            for k = 1, 12 do
                local i, j = coreA[k], coreB[k];
                line(x + cx[i], y + cy[i], x + cx[j], y + cy[j], solid, colors[ci[k]])
            end
        end
    end
end
return {step = 20, init = init, advance = advance, draw = draw, setPalette = setPalette, initSetsPalette = true}
