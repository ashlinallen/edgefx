-- Eclipse: moving chromatic occlusion and rim.
return function(c)
    local min, max, abs = math.min, math.max, math.abs
    local br, bg, bb = c.br, c.bg, c.bb
    local ar, ag, ab, gr, gg, gb = c.ar, c.ag, c.ab, c.gr, c.gg, c.gb
    local basePacked = c.pack(br * c.brightness, bg * c.brightness, bb * c.brightness)
    local phase
    local function prepare(t)
        -- Scale time before wrapping; scaling the already wrapped p jumps.
        phase = (t * 2.52) % 10
    end
    return function(j, k, d)
        local h = (phase - j * d) % 10
        local dist = min(h, 10 - h)
        -- The rims span 0.4 to 3.6 and 6.4 to 9.6, one per half-cycle.
        local cr, cg, cb, rim
        if h < 5 then
            cr, cg, cb, rim = ar, ag, ab, abs(h - 2)
        else
            cr, cg, cb, rim = gr, gg, gb, abs(h - 8)
        end
        -- Both cover transitions lie entirely inside the rims.
        if rim >= 1.6 then
            if dist <= .85 then return 0, 0, 0, 0 end
            return br, bg, bb, basePacked
        end
        local cover = min(1, max(0, (dist - .85) / 1.25))
        local a = 1 - rim / 1.6
        a, cover = a * a, cover * cover
        local r, g, b = br * cover + cr * a, bg * cover + cg * a, bb * cover + cb * a
        local peak = max(r, g, b)
        if peak > 255 then
            local scale = 255 / peak
            return r * scale, g * scale, b * scale
        end
        return r, g, b
    end, prepare
end
