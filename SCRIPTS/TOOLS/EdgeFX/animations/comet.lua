-- Comet: moving accent head with squared, tapered tail.
return function(context)
    local tail, qr, qg, qb, qp, round = context.tail, context.qr, context.qg, context.qb, context.qp, context.round
    local max = math.max

    local easing = context.easing

    local function shade(j, k, d, t, p)
        local h = (p - j * d) % 10
        -- One LED of forward falloff removes the discontinuity at wraparound.
        local q = h > 9 and h - 9 or max(0, 1 - h / tail)
        q = q * q
        local i = easing[round(q * 64)]
        return qr[i], qg[i], qb[i], qp[i]
    end

    return shade
end
