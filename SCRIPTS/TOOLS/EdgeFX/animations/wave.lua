-- Wave: traveling sine envelope across the palette ramp.
return function(context)
    local qr, qg, qb, qp = context.qr, context.qg, context.qb, context.qp
    local sin = math.sin
    local tau = 6.283185307179586
    -- Physical coordinates and direction are fixed for this renderer.
    local right, left, direction = context.coordsR, context.coordsL, context.direction
    local angles = {}
    for i = 0, 9 do
        local r, l = right[i], left[i]
        angles[r] = r * direction * tau / 10
        if r ~= l then angles[l] = l * direction * tau / 10 end
    end

    local phase
    local function prepare(t)
        phase = t * 3
    end

    local function shade(j)
        -- Map the sine directly to palette indices 0 through 64.
        local i = (32 + 32 * sin(angles[j] - phase) + 0.5) // 1
        return qr[i], qg[i], qb[i], qp[i]
    end

    return shade, prepare
end
