-- Runner: a filling and receding palette ramp.
return function(context)
    local qr, qg, qb, qp = context.qr, context.qg, context.qb, context.qp
    local extent

    local function prepare(t)
        local phase = (t * 7) % 20
        if phase > 10 then phase = 20 - phase end
        extent = phase
    end

    local function shade(j)
        local q = extent - j
        -- An LED crossing zero covers both the start and the end of the fill.
        if j > 9 then
            local start = j - 9
            if extent < start then q = extent
            elseif q <= 0 then q = start
            else q = start + q end
        end
        if q <= 0 then return qr[0], qg[0], qb[0], qp[0] end
        if q >= 1 then return qr[64], qg[64], qb[64], qp[64] end
        local i = (q * 64 + 0.5) // 1
        return qr[i], qg[i], qb[i], qp[i]
    end

    return shade, prepare
end
