-- Angel: opposed moving accents and a periodic highlight charge.
return function(context)
    local br, bg, bb = context.br, context.bg, context.bb
    local ar, ag, ab = context.ar, context.ag, context.ab
    local gr, gg, gb = context.gr, context.gg, context.gb
    local max, sin = math.max, math.sin
    local pack, brightness = context.pack, context.brightness
    local cr, cg, cb
    local baseR, baseG, baseB, packed

    -- Limit only overflowing sums; retain their channel ratios.
    local function color(q)
        local r, g, b = br + ar * q + cr, bg + ag * q + cg, bb + ab * q + cb
        local peak = max(r, g, b)
        if peak > 255 then
            local scale = 255 / peak
            return r * scale, g * scale, b * scale
        end
        return r, g, b
    end

    local function prepare(t)
        local w = max(0, sin(t * 0.8)) ^ 8
        cr, cg, cb = gr * w, gg * w, gb * w
        baseR, baseG, baseB = color(0)
        packed = pack(baseR * brightness, baseG * brightness, baseB * brightness)
    end

    local function shade(j, k, d, t, p)
        -- Fold the ring to the distance from the nearer of two opposite accents.
        local h = (p - j * d) % 10
        if h > 5 then h = 10 - h end
        if h > 2.5 then h = 5 - h end
        if h >= 1.6 then return baseR, baseG, baseB, packed end
        return color(1 - h / 1.6)
    end
    return shade, prepare
end
