-- Corona: rotating luminous core and outer chromatic envelope.
return function(c)
    local min, max = math.min, math.max
    local br, bg, bb = c.br, c.bg, c.bb
    local ar, ag, ab, gr, gg, gb = c.ar, c.ag, c.ab, c.gr, c.gg, c.gb
    local basePacked = c.pack and c.pack(br * c.brightness, bg * c.brightness, bb * c.brightness)
    local phase
    local function prepare(t)
        -- Scale time before wrapping; scaling the already wrapped p jumps.
        phase = (t * 3.3) % 10
    end
    return function(j, k, d)
        local h = (phase - j * d) % 10
        local dist = min(h, 10 - h)
        if dist >= 3.4 then return br, bg, bb, basePacked end
        local a = 1 - dist / 3.4
        local w = max(0, 1 - dist / 1.05)
        a, w = a * a, w * w
        local r, g, b = br + ar * a + gr * w,
            bg + ag * a + gg * w, bb + ab * a + gb * w
        local peak = max(r, g, b)
        if peak > 255 then
            local scale = 255 / peak
            return r * scale, g * scale, b * scale
        end
        return r, g, b
    end, prepare
end
