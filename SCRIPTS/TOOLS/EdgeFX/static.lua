-- Lightweight Solid / Off renderer. Solid shares stick geometry with the
-- animated engine and polls less often when the sticks are steady.
local floor, abs = math.floor, math.abs
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()

local function pack(r, g, b)
    return floor(r + 0.5) * 65536 + floor(g + 0.5) * 256 + floor(b + 0.5)
end


local intensityFactory, trackingFactory
local function create(c, build)
    local pack = pack
    if c.intensityCurve and c[1] ~= 20 and c[14] > 0 then
        intensityFactory = intensityFactory or assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/intensity.lua", "tx"))()
        pack = intensityFactory.create(c.intensityCurve)
    end
    local read = getValue

    -- Keep input validation aligned with engine.lua; static stays independently lightweight.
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
    local track = c[1] == 1 and c[11] == 1 and c[14] > 0
    local brightness = c[14]
    local br, bg, bb = c[2], c[3], c[4]
    -- Solid is the emergency fallback for missing event shaders. A black
    -- decorative base must not silently turn a notification into blackout.
    if c.eventPalette and c[1] == 1 then
        if br == 0 and bg == 0 and bb == 0 then
            br, bg, bb = c[5], c[6], c[7]
        end
        if br == 0 and bg == 0 and bb == 0 then
            br, bg, bb = c[8], c[9], c[10]
        end
    end
    local gr, gg, gb = c[8], c[9], c[10]
    local solidColor = 0
    if c[1] ~= 20 then
        local divisor = c.eventPalette and 100 or 500
        solidColor = pack(br * brightness / divisor, bg * brightness / divisor, bb * brightness / divisor)
    end
    local interval = track and 5 or 100
    local colors = {}
    for i = 0, 19 do
        colors[i] = 0
    end
    local last, result
    if not track then
        local function reset()
            last = nil
            result.nextAt = nil
        end
        local function frame(now, force)
            local first = not last or time.elapsed(now, last) < 0
            if first then
                for i = 0, 19 do
                    colors[i] = solidColor
                end
            elseif not force then
                return false
            end
            last = now
            result.nextAt = math.huge
            return first or force
        end
        result = { frame = frame, reset = reset, colors = colors, interval = interval, heartbeat = 200 }
        return result
    end
    if not c.eventPalette then
        br, bg, bb = br * .20, bg * .20, bb * .20
    end
    trackingFactory = trackingFactory or assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/tracking.lua", "tx"))()
    local tracking = trackingFactory
    local gauss, cutoff = tracking.gaussian(c.highlightWidth)
    local sa, sv, sr, su = tracking.sources(c[17], build)
    local axis, geometry = tracking.axis, tracking.geometry
    local rightOffset, leftOffset = (c.rightOffset or 0) / 36, (c.leftOffset or 0) / 36
    local a0, v0, r0, u0, quietAt
    local blendHighlight = c.blendHighlight
    local dr, dg, db = gr - br, gg - bg, gb - bb
    local function reset()
        last, a0, r0, quietAt = nil, nil, nil, nil
        result.nextAt = nil
    end

    -- Fuse geometry and painting into one pass; neutral rings need no geometry loop.
    local function ring(base, h, v, offset)
        local amp, angle = geometry(h, v, offset)
        if amp == 0 then
            for j = base, base + 9 do
                colors[j] = solidColor
            end
            return
        end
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
                colors[base + j] = solidColor
            elseif blendHighlight then
                colors[base + j] = pack(
                    (br + dr * q) * brightness / 100,
                    (bg + dg * q) * brightness / 100,
                    (bb + db * q) * brightness / 100
                )
            else
                -- Own the pixel completely: no underlying palette contribution.
                colors[base + j] = pack(gr * q * brightness / 100, gg * q * brightness / 100, gb * q * brightness / 100)
            end
        end
    end

    local function frame(now, force, samples)
        if last and time.elapsed(now, last) < 0 then
            reset()
        end
        -- Crossing the quiet threshold cannot postpone an already scheduled poll.
        if last and not force and not time.due(now, result.nextAt) then
            return false
        end
        last = now
        result.nextAt = time.add(now, interval)
        local a, v, r, u = stick(sa, samples), stick(sv, samples), stick(sr, samples), stick(su, samples)
        local rc = a0 == nil or abs(a - a0) > 2 or abs(v - v0) > 2
        local lc = r0 == nil or abs(r - r0) > 2 or abs(u - u0) > 2
        if rc then
            ring(0, -axis(a), axis(v), rightOffset)
            a0, v0 = a, v
        end
        if lc then
            ring(10, axis(r), -axis(u), leftOffset)
            r0, u0 = r, u
        end
        if rc or lc then
            quietAt = nil
        elseif not quietAt then
            quietAt = now
        end
        if quietAt and time.elapsed(now, quietAt) >= 30 - interval then
            result.nextAt = time.add(now, 10) -- Quiet sticks poll at 10 Hz.
        end
        return rc or lc or force or false
    end

    result = { frame = frame, reset = reset, colors = colors, interval = interval, heartbeat = 100 }
    return result
end

return { create = create }
