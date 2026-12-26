-- Ember: independently phased heating and cooling of emitters.
-- All renderers from this factory share the same emitter timing.
local periods, offsets = {}, {}
for j = 0, 9 do
    periods[j] = 0.85 + ((j * 7 + 3) % 11) * 0.115
    offsets[j] = ((j * 17 + 5) % 23) / 23
end

return function(context)
    local qr, qg, qb, qp = context.qr, context.qg, context.qb, context.qp
    local phases = {}
    local function rebase(seconds)
        for i = 0, 9 do
            local ms = math.floor(periods[i] * 1000 + .5)
            phases[i] = offsets[i] + (seconds % ms * 1000 % ms) / ms
        end
        return 0
    end
    rebase(0)
    return function(j, k, d, t)
        local age = (t / periods[j] + phases[j]) % 1
        local q
        if age < 0.19 then
            q = age / 0.19
            q = q * q * (3 - 2 * q)
        else
            q = (1 - age) / 0.81
            q = q * q
        end
        local i = (q * 64 + 0.5) // 1
        return qr[i], qg[i], qb[i], qp[i]
    end, nil, rebase
end
