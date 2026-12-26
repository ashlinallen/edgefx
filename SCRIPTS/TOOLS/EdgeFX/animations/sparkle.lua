-- Sparkle: stable base with brief, independently phased accent events.
-- Deterministic periods and offsets; no per-frame random state or allocation.
local periods, offsets = {}, {}
for i = 0, 19 do
    periods[i] = 3.2 + ((i * 7 + 3) % 11) * .17
    offsets[i] = ((i * 17 + 5) % 23) / 23 * periods[i]
end

return function(context)
    local qr, qg, qb, qp = context.qr, context.qg, context.qb, context.qp

    local hold, decay = .13, .19
    local duration = hold + decay
    local phases = {}
    local function rebase(seconds)
        for i = 0, 19 do
            local cs = math.floor(periods[i] * 100 + .5)
            phases[i] = offsets[i] + (seconds % cs * 100 % cs) / 100
        end
        return 0
    end
    rebase(0)

    return function(j, k, d, t)
        local id = j + k * 10
        local age = (t + phases[id]) % periods[id]
        if age >= duration then return qr[0], qg[0], qb[0], qp[0] end
        if age < hold then return qr[64], qg[64], qb[64], qp[64] end

        local q = 1 - (age - hold) / decay
        local i = 1 + ((63 * q * q + 0.5) // 1)
        return qr[i], qg[i], qb[i], qp[i]
    end, nil, rebase
end
