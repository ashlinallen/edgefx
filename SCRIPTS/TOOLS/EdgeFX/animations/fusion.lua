-- Fusion: opposing RGB envelopes with proportional overflow normalization.
return function(context)
    local br, bg, bb, ar, ag, ab, gr, gg, gb = context.br, context.bg, context.bb, context.ar, context.ag, context.ab, context.gr, context.gg, context.gb
    local max = math.max
    local base = context.pack(br * context.brightness, bg * context.brightness, bb * context.brightness)

    return function(j, k, d, t, p)
        local x = j * d
        local h, h2 = (p - x) % 10, (p + x) % 10
        if h > 5 then h = 10 - h end
        if h2 > 5 then h2 = 10 - h2 end

        -- The envelopes can overlap. Add both contributions before scaling.
        local r, g, b = br, bg, bb
        if h < 2.5 then
            local a = 1 - h / 2.5
            r, g, b = r + ar * a, g + ag * a, b + ab * a
        elseif h2 >= 2.5 then
            return br, bg, bb, base
        end
        if h2 < 2.5 then
            local w = 1 - h2 / 2.5
            r, g, b = r + gr * w, g + gg * w, b + gb * w
        end
        local peak = max(r, g, b)
        if peak > 255 then
            local scale = 255 / peak
            return r * scale, g * scale, b * scale
        end
        return r, g, b
    end
end
