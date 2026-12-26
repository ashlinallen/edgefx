-- Thrust: throttle-driven illuminated extent and intensity.
return function(context)
    local qr, qg, qb, qp = context.qr, context.qg, context.qb, context.qp
    local extent, gain, full

    local function prepare(t, input)
        extent = input * 10
        gain = 0.3 + 0.7 * input
        -- Fully covered LEDs share the current throttle's intensity.
        full = (gain * 64 + 0.5) // 1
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

        local i = full
        if q < 1 then i = (q * gain * 64 + 0.5) // 1 end
        return qr[i], qg[i], qb[i], qp[i]
    end

    return shade, prepare
end
