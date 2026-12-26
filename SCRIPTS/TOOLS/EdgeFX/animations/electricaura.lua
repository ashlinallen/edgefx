-- Electric Aura: rapidly rising, ragged golden flame fronts and hot sparks.
-- Height is calibrated physical top=0, bottom=6. Deterministic time sampling.
return function(c)
    local floor, max, min = math.floor, math.max, math.min
    local br, bg, bb = c.br, c.bg, c.bb
    local ar, ag, ab = c.ar, c.ag, c.ab
    local hr, hg, hb = c.gr, c.gg, c.gb
    local dr, dg, db = ar - br, ag - bg, ab - bb
    local sr, sg, sb = hr - ar, hg - ag, hb - ab
    local base = c.pack(br * c.brightness, bg * c.brightness, bb * c.brightness)
    -- Both rings use the same rise and band seed at a given calibrated height.
    local rises, bandSeeds = {}, {}
    for i = 0, 9 do
        local r, l = c.coordsR[i], c.coordsL[i]
        rises[r], rises[l] = (6 - r) * .038, (6 - l) * .038
        bandSeeds[r], bandSeeds[l] = floor(r * 1.7 + .5) * 19, floor(l * 1.7 + .5) * 19
    end
    local frameSeed, seedOffset = nil, 0
    local function rebase(seconds)
        -- Both fronts repeat in 39 * 53 seconds. Keep the independent
        -- 19 Hz seed aligned with the seconds removed from their clock.
        local phase = seconds % 2067
        if phase > 1033 then phase = phase - 2067 end
        seedOffset = (seconds - phase) % 97 * 19
        return phase * 10000
    end
    local function prepare(t)
        frameSeed = (seedOffset + floor(t * 19)) * 37
    end
    local function shade(h, k, d, t)
        local rise = rises[h]
        local age = (t - rise + k * .117) % .39
        local secondary = (t - rise * .78 + k * .163 + .19) % .53
        if age >= .235 and secondary >= .16 then return br, bg, bb, base end

        local seed = (frameSeed + bandSeeds[h] + k * 43) % 97
        if age < .065 and seed % 5 < 2 then
            local z = .30 + .70 * (1 - age / .065)
            return ar + sr * z, ag + sg * z, ab + sb * z
        end
        -- Both fronts share the same positive flicker multiplier.
        local q = 0
        if age < .235 then
            q = 1 - age / .235
            q = q * q
        end
        if secondary < .16 then
            local s = 1 - secondary / .16
            q = max(q, s * s * .65)
        end
        local flicker = .52 + .48 * ((seed * 31) % 97) / 96
        q = min(1, q * flicker * 1.45)
        return br + dr * q, bg + dg * q, bb + db * q
    end
    return shade, prepare, rebase
end
