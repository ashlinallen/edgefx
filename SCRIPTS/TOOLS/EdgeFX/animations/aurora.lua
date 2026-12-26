-- Aurora: two moving sine envelopes modulate the palette ramp.
return function(context)
    local qr, qg, qb, qp, round = context.qr, context.qg, context.qb, context.qp, context.round
    local sin = math.sin
    local angles1, angles2 = {}, {}
    for i = 0, 9 do
        local r, l = context.coordsR[i], context.coordsL[i]
        angles1[r], angles1[l] = r * context.direction * 0.63, l * context.direction * 0.63
        angles2[r], angles2[l] = r * 0.39, l * 0.39
    end

    local phase1, phase2
    local function prepare(t)
        phase1 = t * 2
        phase2 = t * 1.2
    end
    local function shade(j)
        local q = (0.5 + 0.5 * sin(angles1[j] - phase1)) * (0.65 + 0.35 * sin(angles2[j] + phase2))
        local i = round(q * 64)
        return qr[i], qg[i], qb[i], qp[i]
    end

    return shade, prepare
end
