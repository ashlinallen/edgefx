-- Warp: moving tapered head and opposite highlight with proportional normalization.
return function(context)
    local br, bg, bb = context.br, context.bg, context.bb
    local ar, ag, ab = context.ar, context.ag, context.ab
    local gr, gg, gb = context.gr, context.gg, context.gb
    local tail, max = context.tail, math.max
    local brightness = context.brightness
    local base = context.pack(br * brightness, bg * brightness, bb * brightness)

    return function(j, k, d, t, p)
        local h = (p - j * d) % 10
        -- Fade in ahead of the moving head, then retain the original tail.
        local a
        if h > 9 then
            a = h - 9
        elseif h < tail then
            a = 1 - h / tail
        elseif h <= 4 or h >= 6 then
            return br, bg, bb, base
        else
            a = 0
        end

        local q = a * a
        local r, g, b = br + ar * q, bg + ag * q, bb + ab * q
        -- Longer tails can overlap the opposite highlight.
        if h > 4 and h < 6 then
            local w = h <= 5 and h - 4 or 6 - h
            r, g, b = r + gr * w, g + gg * w, b + gb * w
        end

        -- Limit only overflowing sums; retain their channel ratios.
        local peak = max(r, g, b)
        if peak > 255 then
            local scale = 255 / peak
            return r * scale, g * scale, b * scale
        end
        return r, g, b
    end
end
