-- Police: alternating whole-ring signals with smooth intensity envelopes.
return function(context)
    local br, bg, bb = context.br * 5, context.bg * 5, context.bb * 5
    local ar, ag, ab = context.ar, context.ag, context.ab
    local cos, abs = math.cos, math.abs
    local active, r, g, b, packed
    local pack, brightness = context.pack, context.brightness
    -- The sign selects the ring. Both halves fade through black.
    local function prepare(t)
        local q = cos(t * 2.5132741228718345)
        local a = abs(q)
        a = a * a * (3 - 2 * a)
        if q >= 0 then
            active, r, g, b = 0, br * a, bg * a, bb * a
        else
            active, r, g, b = 1, ar * a, ag * a, ab * a
        end
        packed = pack(r * brightness, g * brightness, b * brightness)
    end
    return function(j, k)
        if k == active then return r, g, b, packed end
        return 0, 0, 0, 0
    end, prepare
end
