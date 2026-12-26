-- Monoeye: scanning sensor over armor, with colored shoulder markers.
-- The eye oscillates across the forward arc, with no discontinuity at turnarounds.
return function(c)
    local min, max, abs, sin, pi = math.min, math.max, math.abs, math.sin, math.pi
    local br, bg, bb = c.br * 2.5, c.bg * 2.5, c.bb * 2.5
    local ar, ag, ab, gr, gg, gb = c.ar, c.ag, c.ab, c.gr, c.gg, c.gb
    local basePacked = c.pack and c.pack(br * c.brightness, bg * c.brightness, bb * c.brightness)
    local smooth = c.smooth
    local head, marker
    local function prepare(t)
        local phase = (t % 3.2) / 3.2 * 2 * pi
        local x = sin(phase)
        head = 2.65 * x
        marker = smooth(max(0, (abs(x) - .68) / .32))
    end
    local center = 2.5 -- orient forward sweep upward instead of rightward
    local shoulderA, shoulderB = (4.4 + center) % 10, (5.6 + center) % 10
    -- Marker intensity varies with the scan, but calibrated positions are fixed.
    local weights = {}
    local function weight(j)
        local distance = min(abs(j - shoulderA), abs(j - shoulderB))
        if distance >= 1.1 then return 0 end
        return smooth(1 - distance / 1.1)
    end
    for i = 0, 9 do
        local r, l = c.coordsR[i], c.coordsL[i]
        weights[r], weights[l] = weight(r), weight(l)
    end

    local function shade(j)
        local distance = abs((j - center - head + 5) % 10 - 5)
        local eye = 0
        if distance < 1.65 then eye = smooth(1 - distance / 1.65) end
        local q = marker * weights[j]
        if eye == 0 and q == 0 then return br, bg, bb, basePacked end
        local r, g, b = ar, ag, ab
        if eye >= q then
            q, r, g, b = eye, gr, gg, gb
        end
        -- The core and marker cannot both exceed .5; their hue handoffs are dark.
        if q <= .5 then
            local f = smooth(1 - 2 * q)
            return br * f, bg * f, bb * f
        end
        local f = smooth(2 * q - 1)
        return r * f, g * f, b * f
    end
    return shade, prepare
end
