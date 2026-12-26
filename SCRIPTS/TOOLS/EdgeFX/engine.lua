-- Unified renderer. No LCD or LED side effects; the caller publishes frames.
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()

-- Source lookup and color math
-- ---------------------------------
local function source(n)
    if getFieldInfo then
        local f = getFieldInfo(n)
        if type(f) == "table" and f.id then
            return f.id
        end
    end
    return n
end

local function round(x)
    return floor(x + 0.5)
end

local function smooth(x)
    return x * x * (3 - 2 * x)
end

-- Shader brightness is a whole percent. Divide after multiplying each channel.
local function pack(r, g, b)
    return ((r + 50) // 100) << 16 | ((g + 50) // 100) << 8 | ((b + 50) // 100)
end

local function module(name)
    local chunk = loadScript("/SCRIPTS/TOOLS/EdgeFX/" .. name .. ".lua", "tx")
    if chunk then
        return chunk()
    end
end

local animationFiles = assert(module("patterncatalog")).files

-- Reuse shader factories for the current set of enabled lighting owners.
-- The editor retains these between adjustments; the runtime releases the
-- construction cache as soon as all active renderers have been prepared.
local cachedFactories, cachedHue = {}, nil
local gradientFactory, gradients = nil, {}
local intensityFactory, trackingFactory, geometryFactory
-- Share immutable coordinates within a build; owners keep only their arrays.
local geometries = {}
local shadeTables, usedShades = {}, nil
local usedModes, usedGradients, usedHue

local function clear()
    cachedFactories, cachedHue = {}, nil
    gradientFactory, gradients = nil, {}
    usedModes, usedGradients, usedHue = nil, nil, nil
    shadeTables, usedShades = {}, nil
    geometries = {}
end

local function begin()
    usedModes, usedGradients, usedHue = {}, {}, false
    usedShades = {}
end

local function finish()
    if not usedModes then return end
    for mode in pairs(cachedFactories) do
        if not usedModes[mode] then
            cachedFactories[mode] = nil
        end
    end
    for key in pairs(gradients) do
        if not usedGradients[key] then
            gradients[key] = nil
        end
    end
    for key in pairs(shadeTables) do
        if not usedShades[key] then
            shadeTables[key] = nil
        end
    end
    usedShades = nil
    if not usedHue then
        cachedHue = nil
    end
    if not next(gradients) then
        gradientFactory = nil
    end
    usedModes, usedGradients, usedHue = nil, nil, nil
    geometries = {}
end

-- Share base/accent ramps at matching brightness and intensity curve.
-- Pulse and Sparkle use distinct ramps. Tracked blends also need raw RGB
-- channels alongside packed colors. Rebuilds prune unused tables.
local function shadeKey(c)
    local key = table.concat(c, ":", 2, 7) .. ":" .. c[14]
    if (c[1] == 4 or c[1] == 9) then
        key = key .. ":M" .. c[1]
    end
    if c.intensityCurve then
        key = key .. ":G" .. c.intensityCurve
    end
    if c[11] == 1 and c.blendHighlight then
        key = key .. ":RGB"
    end
    return key
end

local function gradientKey(c)
    return ":" .. table.concat(c, ":", 2, 10)
end

local function usesShades(c)
    local mode = c[1]
    return mode == 2 or mode == 3 or mode == 4 or mode == 5
        or mode == 7 or mode == 9 or mode == 10 or mode == 11
        or mode == 12 or mode == 13 or mode == 16
end

-- Packed-only shaders need no raw channel tables. A shared empty table
-- retains the four-result shader contract without three 65-entry allocations.
local emptyChannels = {}

-- Pulse runs through black between two independent colors. Each half
-- uses the same smoothstep in 32nds. Keep the packed ratio exact on Lua32.
local function pulseChannel(build, base, accent)
    -- Unscaled channels are independent of brightness and the output curve.
    -- The denominator is a power of two and 255 * 32768 fits exactly in float32.
    local key = base * 256 + accent
    if build then
        build.pulse = build.pulse or {}
        if build.pulse[key] then return build.pulse[key] end
    end
    local channel = {[32] = 0.0}
    for d = 1, 32 do
        local q = d * d * (96 - 2 * d) / 32768
        channel[32 - d], channel[32 + d] = base * q, accent * q
    end
    if build then build.pulse[key] = channel end
    return channel
end

local function pulseHalf(qp, step, r, g, b, brightness, curvePack)
    if r == 0 and g == 0 and b == 0 then
        for i = 32 + step, 32 + step * 32, step do qp[i] = 0 end
        return
    end
    local i = 32 + step
    -- Include the whole-percent brightness in the numerator. Even at
    -- 100%, 255 * 32768 * 100 plus half the divisor fits in int32.
    for d = 1, 32 do
        local k = d * d * (96 - 2 * d) * brightness
        if curvePack then
            qp[i] = curvePack(r * k / 3276800, g * k / 3276800, b * k / 3276800)
        else
            qp[i] = ((r * k + 1638400) // 3276800) << 16
                | ((g * k + 1638400) // 3276800) << 8
                | ((b * k + 1638400) // 3276800)
        end
        i = i + step
    end
end

-- Mark cached shader/gradient dependencies of a reused editor renderer.
local function retain(c)
    local mode = c[1]
    if not usedModes or mode == 1 or mode == 20 then return end
    usedModes[mode] = true
    if usesShades(c) then
        usedShades[shadeKey(c)] = true
    end
    if mode == 8 or mode == 15 then
        if c.eventPalette then
            local key = gradientKey(c)
            usedGradients[key] = true
        else
            usedHue = true
        end
    end
end

local function animation(mode, eventPalette)
    if usedModes then
        usedModes[mode] = true
    end
    if (mode == 8 or mode == 15) and not eventPalette then
        usedHue = true
        cachedHue = cachedHue or assert(module("animations/hue"), "Missing EdgeFX Studio hue wheel")
    end
    if not cachedFactories[mode] then
        local name = animationFiles[mode]
        cachedFactories[mode] = assert(module("animations/" .. name), "Missing EdgeFX Studio animation: " .. name)
    end
    return cachedFactories[mode], cachedHue
end

-- Renderer construction and cached configuration
-- ---------------------------------------------------
-- Shared smoothstep index mapping. Only retained by shaders that use easing.
local easing
local function easingTable()
    if not easing then
        easing = {}
        for i = 0, 64 do
            local q = i / 64
            easing[i] = round(64 * q * q * (3 - 2 * q))
        end
    end
    return easing
end

-- Complete prepare() cycles in 1/10000 second units (ticks * speed percent).
-- The moving head (p) has a separate five-second repeat, even for Prism
-- and Angel. Independent emitter and flame clocks supply their own rebase.
local repeats = {
    [8] = 40000, [15] = 600000, [16] = 200000, [19] = 25000,
    [21] = 1000000, [23] = 2500000, [24] = 36000, [25] = 48000,
    [26] = 32000, [27] = 36000, [28] = 20000
}

-- Pulse, Wave, Aurora, Angel and Caustic use integer tenths of a radian
-- per second. All repeat after 20*pi seconds. Reduce in fixed point before
-- converting to float: each multiplier is round(1024^i * 2^32 / (20*pi))
-- modulo 2^32. Lua32 integer wrap gives the signed fraction of a cycle.
local function radiansTime(seconds)
    local phase = (seconds % 1024) * 68356528
        + (seconds // 1024 % 1024) * 1277607483
        - (seconds // 1048576) * 1694962661
    return phase * 1.4629180792671596e-8
end

local function create(c, build)
    if c[1] == 1 or c[1] == 20 or c[14] == 0 then
        return assert(module("static")).create(c, build)
    end
    -- Bind the packer once so linear frames skip the curve lookup.
    local pack, curvePack = pack
    if c.intensityCurve then
        intensityFactory = intensityFactory or assert(module("intensity"))
        curvePack = intensityFactory.create(c.intensityCurve)
        pack = function(r, g, b)
            return curvePack(r / 100, g / 100, b / 100)
        end
    end
    local read = getValue

    -- Keep input validation aligned with static.lua.
    local function stick(id, samples)
        local x = samples and samples[id]
        if x == nil then
            x = read and read(id)
        end
        if type(x) ~= "number" or x ~= x then
            return 0
        end
        if x > 1024 then
            return 1024
        elseif x < -1024 then
            return -1024
        end
        return x
    end
    -- The config array is a stable persisted schema; see config.lua for field IDs.
    local mode, track, mirror = c[1], c[11] == 1, c[12] == 1
    -- Ornaments use fixed physical emitters. Vertical effects use height below.
    if mode == 30 then mirror = false end
    local speed, brightness, tail, dir = c[13] * 0.01, c[14], c[15], c[16] == 1 and 1 or -1

    -- Base is intentionally dimmed to 20%; accent and highlight use full RGB.
    local br, bg, bb = c[2] * 0.20, c[3] * 0.20, c[4] * 0.20
    local ar, ag, ab = c[5], c[6], c[7]
    local gr, gg, gb = c[8], c[9], c[10]

    local interval = 5 -- 20 FPS in 10 ms getTime() ticks.

    -- Zero-based arrays: LEDs 0–9 are the right ring, 10–19 the left ring.
    -- Active slots contain a packed override (including black), or a blend
    -- weight for status/event renderers. False means the animation owns it.
    local blendHighlight = c.blendHighlight
    local colors, weights = {}, nil
    local qr, qg, qb, qp
    if track then
        weights = {}
        for i = 0, 19 do
            colors[i] = 0
            weights[i] = false
        end
    else
        for i = 0, 19 do colors[i] = 0 end
    end
    -- 65 intensity levels; no per-LED color interpolation for the common path.
    if usesShades(c) then
        local key = shadeKey(c)
        if usedShades then
            usedShades[key] = true
        end
        local cached = shadeTables[key]
        if cached then
            qr, qg, qb, qp = cached[1], cached[2], cached[3], cached[4]
        else
            local raw = track and blendHighlight
            qr, qg, qb, qp = emptyChannels, emptyChannels, emptyChannels, {}
            if mode == 4 then
                if raw then
                    qr = pulseChannel(build, c[2], ar)
                    qg = pulseChannel(build, c[3], ag)
                    qb = pulseChannel(build, c[4], ab)
                end
                qp[32] = 0
                pulseHalf(qp, -1, c[2], c[3], c[4], brightness, curvePack)
                pulseHalf(qp, 1, ar, ag, ab, brightness, curvePack)
            else
                if raw then qr, qg, qb = {}, {}, {} end
                local sparkle = mode == 9
                local accentPeak = max(ar, ag, ab)
                -- Work in exact ratios until the final channel conversion. Even
                -- Sparkle fits int32: 255 * 1275 * 63 * 100 + 4016250 < 2^31.
                local peak = accentPeak * 5
                local low = min(peak, max(c[2], c[3], c[4]))
                for i = 0, 64 do
                    local r, g, b, divisor
                    if sparkle and i > 0 then
                        -- Fade the accent from the dim base peak to full intensity.
                        local k = low * 63 + (peak - low) * (i - 1)
                        r, g, b = ar * k, ag * k, ab * k
                        divisor = max(1, peak * 63)
                    else
                        local base, accent = 64 - i, 5 * i
                        r, g, b = c[2] * base + ar * accent, c[3] * base + ag * accent, c[4] * base + ab * accent
                        divisor = 320
                    end
                    if raw then
                        qr[i], qg[i], qb[i] = r / divisor, g / divisor, b / divisor
                    end
                    divisor = divisor * 100
                    if curvePack then
                        qp[i] = curvePack(r * brightness / divisor, g * brightness / divisor, b * brightness / divisor)
                    else
                        local half = divisor // 2
                        qp[i] = ((r * brightness + half) // divisor) << 16
                            | ((g * brightness + half) // divisor) << 8
                            | ((b * brightness + half) // divisor)
                    end
                end
            end
            shadeTables[key] = { qr, qg, qb, qp }
        end
    end
    local gauss, cutoff

    -- Resolve input sources once and retain the physical stick mapping.
    local sa, sv, sr, su, st
    local axis, geometry, rightOffset, leftOffset
    if track then
        trackingFactory = trackingFactory or assert(module("tracking"))
        local tracking = trackingFactory
        gauss, cutoff = tracking.gaussian(c.highlightWidth)
        sa, sv, sr, su = tracking.sources(c[17], build)
        axis, geometry = tracking.axis, tracking.geometry
        rightOffset, leftOffset = (c.rightOffset or 0) / 36, (c.leftOffset or 0) / 36
    end
    if mode == 11 then
        st = source("thr")
    end

    -- Previous stick samples and frame timing.
    local a0, v0, r0, u0, last, uniformColor
    local rightHighlight, leftHighlight, drawTracking
    local percent, period = c[13], repeats[mode]
    local seconds, ticks, baseTime, basePosition = 0, 0, 0, 0
    local rebase
    local uniform = mode == 4
    local uniformRings = mode == 19 or mode == 28
    local coordsR, coordsL, indices, distinct
    if not uniform and not uniformRings then
        -- Continuous shaders use calibrated coordinates. Per-emitter effects
        -- use a cyclic integer permutation, never RGB blending.
        local discrete = mode == 9 or mode == 13 or mode == 30
        local ro, lo = c.rightOffset or 0, c.leftOffset or 0
        local vertical = mode == 27 or mode == 29
        local layout = vertical and mode or (mirror and "M" or "N") .. (discrete and "D" or "C")
        local geometryKey = ro .. ":" .. lo .. ":" .. layout
        local spatial = geometries[geometryKey]
        if not spatial then
            geometryFactory = geometryFactory or assert(module("geometry"))
            local r, l, map, same
            if vertical then
                -- Rain can share a shade across rings. Aura has ring-specific seeds.
                r, l, map, same = geometryFactory.vertical(ro, lo, mode == 27)
            else
                r, l, map, same = geometryFactory.coordinates(ro, lo, mirror, discrete)
            end
            for j = 0, 9 do map[j] = 10 + map[j] end
            spatial = {r, l, map, same}
            geometries[geometryKey] = spatial
        end
        coordsR, coordsL, indices = spatial[1], spatial[2], spatial[3]
        distinct = mode == 9 or mode == 30 or not spatial[4]
    end
    local result

    local function reset()
        last = nil
        if seconds ~= 0 and rebase then rebase(0) end
        seconds, ticks, baseTime, basePosition = 0, 0, 0, 0
        a0 = nil
        r0 = nil
        uniformColor = nil
        result.nextAt = nil
    end

    -- Stick highlight geometry
    -- -----------------------------
    local function ring(base, h, v, offset)
        local amp, angle = geometry(h, v, offset)
        if amp == 0 then
            for j = base, base + 9 do weights[j] = false end
            return false
        end
        local highlighted = false
        for j = 0, 9 do
            local d = abs(angle - j)
            if d > 5 then
                d = 10 - d
            end
            local q = 0
            if d < cutoff then
                -- Interpolate adjacent Gaussian samples for sub-degree adjustment.
                local x = d * 16
                local i = floor(x)
                q = amp * (gauss[i] + (gauss[i + 1] - gauss[i]) * (x - i))
                if q < 0.12 then
                    q = 0
                end
            end
            if q == 0 then
                weights[base + j] = false
            elseif blendHighlight then
                weights[base + j] = q
                highlighted = true
            else
                -- Precompute on stick movement, not on each animation frame.
                weights[base + j] = pack(gr * q * brightness, gg * q * brightness, gb * q * brightness)
                highlighted = true
            end
        end
        return highlighted
    end

    -- Load precisely one animation shader. The hue wheel is optional.
    local factory, hue = animation(mode, c.eventPalette)
    if c.eventPalette and (mode == 8 or mode == 15) then
        local key = gradientKey(c)
        if usedGradients then
            usedGradients[key] = true
        end
        hue = gradients[key]
        if not hue then
            gradientFactory = gradientFactory or assert(module("animations/gradient"))
            hue = gradientFactory(c)
            gradients[key] = hue
        end
    end
    local shade, prepare
    shade, prepare, rebase = factory({
        br = br, bg = bg, bb = bb,
        ar = ar, ag = ag, ab = ab,
        gr = gr, gg = gg, gb = gb,
        tail = tail, qr = qr, qg = qg, qb = qb, qp = qp,
        easing = (mode == 2 or mode == 3) and easingTable() or nil,
        round = round, smooth = smooth, hue = hue, direction = dir,
        pack = pack, brightness = brightness,
        coordsR = coordsR, coordsL = coordsL
    })

    -- Frame scheduling, input sampling and color composition
    -- -----------------------------------------------------------
    local function frame(now, force, samples)
        local elapsed = last and time.elapsed(now, last)
        if elapsed and elapsed < 0 then
            reset()
            elapsed = nil
        end
        if last and not force and not time.due(now, result.nextAt) then
            return false
        end
        if elapsed then
            -- Every 10,000 radio ticks advance by exactly 'percent' shader
            -- seconds. Split large gaps before addition to avoid int32 overflow.
            if elapsed < 10000 - ticks then
                ticks = ticks + elapsed
            else
                local part = ticks + elapsed % 10000
                seconds = seconds + (elapsed // 10000 + part // 10000) * percent
                ticks = part % 10000
                basePosition = seconds % 5 * 10000
                if rebase then
                    baseTime = rebase(seconds)
                elseif period then
                    -- Ten cycles are always a whole number of seconds.
                    -- Reduce before multiplying to stay within int32.
                    baseTime = seconds % (period // 1000) * 10000 % period
                elseif prepare and mode ~= 11 then
                    baseTime = radiansTime(seconds) * 10000
                end
            end
        end
        last = now
        -- Keep a stable time grid even when a Lua callback arrives late.
        -- Skip missed slots; never render a burst of catch-up frames.
        local due = result.nextAt
        if not due then
            result.nextAt = time.add(now, interval)
        elseif time.due(now, due) then
            local lateTicks = time.elapsed(now, due)
            result.nextAt = time.add(now, interval - lateTicks % interval)
        end
        local trackedThrottle
        if track then
            local a, v, r, u = stick(sa, samples), stick(sv, samples), stick(sr, samples), stick(su, samples)
            -- Thrust uses the current vertical sample even below the highlight movement threshold.
            if mode == 11 then trackedThrottle = st == sv and v or u end
            if a0 == nil or abs(a - a0) > 2 or abs(v - v0) > 2 then
                rightHighlight = ring(0, -axis(a), axis(v), rightOffset)
                drawTracking = rightHighlight or leftHighlight
                a0, v0 = a, v
            end
            if r0 == nil or abs(r - r0) > 2 or abs(u - u0) > 2 then
                leftHighlight = ring(10, axis(r), -axis(u), leftOffset)
                drawTracking = rightHighlight or leftHighlight
                r0, u0 = r, u
            end
        end
        local t, p
        if seconds == 0 then
            t = ticks * 0.01 * speed
            p = (t * 6) % 10
        else
            local units = ticks * percent
            t = baseTime + units
            if period then t = t % period end
            t = t / 10000
            p = ((basePosition + units) * 6 % 100000) / 10000
        end
        local common1
        if prepare then
            -- Both paths use stick(), which already bounds the sample to [-1024, 1024].
            local throttle = mode == 11 and ((trackedThrottle or stick(st, samples)) + 1024) / 2048 or nil
            common1 = prepare(t, throttle)
        end
        -- No active highlight means the exact untracked painting path applies;
        -- input sampling and tracking geometry still run at their usual cadence.
        if uniformRings then
            local r, g, b, v = shade(0, 0)
            local r1, g1, b1, v1 = shade(0, 1)
            if not drawTracking then
                for j = 0, 9 do colors[j], colors[j + 10] = v, v1 end
            elseif not blendHighlight then
                for j = 0, 9 do
                    local idx = j + 10
                    colors[j], colors[idx] = weights[j] or v, weights[idx] or v1
                end
            else
                local hr, hg, hb = gr - r, gg - g, gb - b
                local hr1, hg1, hb1 = gr - r1, gg - g1, gb - b1
                for j = 0, 9 do
                    local idx = j + 10
                    local q = weights[j]
                    colors[j] = not q and v or pack(
                        (r + hr * q) * brightness,
                        (g + hg * q) * brightness,
                        (b + hb * q) * brightness
                    )
                    q = weights[idx]
                    colors[idx] = not q and v1 or pack(
                        (r1 + hr1 * q) * brightness,
                        (g1 + hg1 * q) * brightness,
                        (b1 + hb1 * q) * brightness
                    )
                end
            end
        elseif uniform then
            -- Pulse's cosine envelope already lies in [0, 1].
            local i = floor(common1 * 64 + 0.5)
            local v = qp[i]
            if not track then
                if uniformColor == v and not force then
                    return false
                end
                uniformColor = v
                for j = 0, 19 do
                    colors[j] = v
                end
            elseif not drawTracking then
                -- Preserve tracked-frame return semantics even when neutral.
                for j = 0, 19 do colors[j] = v end
            elseif not blendHighlight then
                for j = 0, 19 do
                    colors[j] = weights[j] or v
                end
            else
                local r, g, b = qr[i], qg[i], qb[i]
                local hr, hg, hb = gr - r, gg - g, gb - b
                for j = 0, 19 do
                    local q = weights[j]
                    if not q then
                        colors[j] = v
                    else
                        colors[j] = pack(
                            (r + hr * q) * brightness,
                            (g + hg * q) * brightness,
                            (b + hb * q) * brightness
                        )
                    end
                end
            end
        elseif not drawTracking then
            if distinct then
                for j = 0, 9 do
                    local r, g, b, v = shade(coordsR[j], 0, dir, t, p)
                    colors[j] = v or pack(r * brightness, g * brightness, b * brightness)
                    r, g, b, v = shade(coordsL[j], 1, dir, t, p)
                    colors[indices[j]] = v or pack(r * brightness, g * brightness, b * brightness)
                end
            else
                for j = 0, 9 do
                    local r, g, b, v = shade(coordsR[j], 0, dir, t, p)
                    v = v or pack(r * brightness, g * brightness, b * brightness)
                    colors[j], colors[indices[j]] = v, v
                end
            end
        elseif not blendHighlight then
            if distinct then
                for j = 0, 9 do
                    local idx = indices[j]
                    local right, left = weights[j], weights[idx]
                    if not right then
                        local r, g, b, v = shade(coordsR[j], 0, dir, t, p)
                        right = v or pack(r * brightness, g * brightness, b * brightness)
                    end
                    if not left then
                        local r, g, b, v = shade(coordsL[j], 1, dir, t, p)
                        left = v or pack(r * brightness, g * brightness, b * brightness)
                    end
                    colors[j], colors[idx] = right, left
                end
            else
                for j = 0, 9 do
                    local idx = indices[j]
                    local right, left = weights[j], weights[idx]
                    if not right or not left then
                        local r, g, b, v = shade(coordsR[j], 0, dir, t, p)
                        v = v or pack(r * brightness, g * brightness, b * brightness)
                        right, left = right or v, left or v
                    end
                    colors[j], colors[idx] = right, left
                end
            end
        else
            for j = 0, 9 do
                local r, g, b, v = shade(coordsR[j], 0, dir, t, p)
                local q = weights[j]
                if not q then
                    v = v or pack(r * brightness, g * brightness, b * brightness)
                    colors[j] = v
                else
                    colors[j] = pack(
                        (r + (gr - r) * q) * brightness,
                        (g + (gg - g) * q) * brightness,
                        (b + (gb - b) * q) * brightness
                    )
                end
                if distinct then
                    r, g, b, v = shade(coordsL[j], 1, dir, t, p)
                end
                local idx = indices[j]
                q = weights[idx]
                if not q then
                    colors[idx] = v or pack(r * brightness, g * brightness, b * brightness)
                else
                    colors[idx] = pack(
                        (r + (gr - r) * q) * brightness,
                        (g + (gg - g) * q) * brightness,
                        (b + (gb - b) * q) * brightness
                    )
                end
            end
        end
        return true
    end

    -- Public renderer interface
    -- ------------------------------
    result = {
        frame = frame,
        reset = reset,
        colors = colors,
        interval = interval,
        heartbeat = 100
    }
    return result
end

return { create = create, clear = clear, begin = begin, finish = finish, retain = retain }
