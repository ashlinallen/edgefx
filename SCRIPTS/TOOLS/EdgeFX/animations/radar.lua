-- Radar: moving sweep with a sharp head and decaying tail.
-- Share wake palette indices. Keep the multiplication order for Lua32 rounding.
local decay = {}
for i = 0, 64 do
    local q = 1 - i / 64
    decay[i] = (0.32 * q * q * 64 + 0.5) // 1
end

return function(context)
    local tail, qr, qg, qb, qp = context.tail, context.qr, context.qg, context.qb, context.qp
    return function(j, k, d, t, p)
        local h = (p - j * d) % 10
        local i = 0
        if h < tail then i = decay[(h / tail * 64 + 0.5) // 1] end

        -- Only the beam wraps symmetrically around the sweep head.
        if h > 5 then h = 10 - h end
        if h < 1.25 then
            local beam = ((1 - h / 1.25) * 64 + 0.5) // 1
            if beam > i then i = beam end
        end
        return qr[i], qg[i], qb[i], qp[i]
    end
end
