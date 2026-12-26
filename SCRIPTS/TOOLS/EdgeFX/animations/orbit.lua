-- Orbit: opposing base and accent satellites.
return function(context)
    local br, bg, bb = context.br, context.bg, context.bb
    local qr, qg, qb, qp = context.qr, context.qg, context.qb, context.qp
    local abs = math.abs

    -- The two 1.8-unit radii cannot overlap across the five-unit gap between centers.
    return function(j, k, d, t, p)
        local h = (p - j * d) % 10
        local dist = h
        if dist > 5 then dist = 10 - dist end
        if dist < 1.8 then
            local a = 1 - dist / 1.8
            a = a * a * (3 - 2 * a)
            local i = (a * 64 + 0.5) // 1
            return qr[i], qg[i], qb[i], qp[i]
        end
        local other = abs(h - 5)
        if other >= 1.8 then return qr[0], qg[0], qb[0], qp[0] end
        local b = 1 - other / 1.8
        b = b * b * (3 - 2 * b)
        local gain = 1 + 4 * b
        return br * gain, bg * gain, bb * gain
    end
end
