-- Digital Rain: two falling bands with luminous heads and segmented decay.
-- Periodic spatial envelopes; no random flicker or wrapped-phase scaling.
return function(c)
    local br, bg, bb = c.br, c.bg, c.bb
    local ar, ag, ab = c.ar, c.ag, c.ab
    local gr, gg, gb = c.gr, c.gg, c.gb
    local dr, dg, db = ar - br, ag - bg, ab - bb
    local hr, hg, hb = gr - ar, gg - ag, gb - ab
    local basePacked = c.pack and c.pack(br * c.brightness, bg * c.brightness, bb * c.brightness)
    local smooth = c.smooth
    local phase, secondary
    local function prepare(t)
        phase = (t % 3.6) * (10 / 3.6)
        secondary = phase + 4.6
    end
    -- A short leading edge, concentrated head, then two fading glyph-like
    -- bands.
    -- Separate the short leading highlight from a sustained accent trail.
    -- The secondary stream is accent-only, not another highlight head.
    local function stream(h)
        if h < .45 then
            return 1 + smooth(1 - h / .45)
        elseif h < 1.05 then
            return 1
        elseif h < 1.55 then
            return 1 - .48 * smooth((h - 1.05) / .5)
        elseif h < 2.05 then
            return .52 + .16 * smooth((h - 1.55) / .5)
        elseif h < 3.35 then
            return .68 * smooth(1 - (h - 2.05) / 1.3)
        elseif h > 9.65 then
            return 1 + smooth((h - 9.65) / .35)
        elseif h > 9.25 then
            return smooth((h - 9.25) / .4)
        end
        return 0
    end
    local function shade(height, k, d)
        -- Height increases down the physical gimbal; direction reverses flow.
        local x = height * d
        -- Each band spans 0.75 + 3.35 = 4.1 units. The heads are 4.6 and
        -- 5.4 units apart around the cycle, so only one band can be lit.
        local q = stream((phase - x) % 10)
        if q == 0 then
            q = .76 * stream((secondary - x) % 10)
            if q == 0 then return br, bg, bb, basePacked end
            if q > 1 then q = 1 end
        end
        if q <= 1 then
            return br + dr * q, bg + dg * q, bb + db * q
        end
        q = q - 1
        return ar + hr * q, ag + hg * q, ab + hb * q
    end
    return shade, prepare
end
