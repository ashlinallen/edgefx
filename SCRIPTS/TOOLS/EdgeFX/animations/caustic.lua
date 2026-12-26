-- Caustic: overlapping chromatic wave envelopes.
return function(c)
    local max, sin = math.max, math.sin
    local br, bg, bb = c.br, c.bg, c.bb
    local ar, ag, ab, gr, gg, gb = c.ar, c.ag, c.ab, c.gr, c.gg, c.gb
    local angles2, angles3 = {}, {}
    for i = 0, 9 do
        local r, l = c.coordsR[i], c.coordsL[i]
        local x = r * c.direction * .6283185307179586
        angles2[r], angles3[r] = x * 2, x * 3
        x = l * c.direction * .6283185307179586
        angles2[l], angles3[l] = x * 2, x * 3
    end
    local phase1, phase2
    local function prepare(t)
        phase1, phase2 = t * 2.1, t * 1.4
    end
    local function shade(j)
        local a = .5 + .5 * sin(angles2[j] - phase1)
        local w = .5 + .5 * sin(angles3[j] + phase2)
        -- Narrow intersecting wave crests, with a low-duty background.
        a, w = a * a * a, w * w * w
        -- Base gain is always one here. Preserve channel addition order and
        -- proportional overflow correction without a second shader call.
        local r, g, b = br + ar * a + gr * w,
            bg + ag * a + gg * w, bb + ab * a + gb * w
        local peak = max(r, g, b)
        if peak > 255 then
            local scale = 255 / peak
            return r * scale, g * scale, b * scale
        end
        return r, g, b
    end
    return shade, prepare
end
